import Foundation
import IOKit

// MARK: - Data Models

/// GPU performance statistics collected from IOKit's AGXAccelerator driver.
public struct GPUPerformanceStats {
    public let deviceUtilization: Int        // 0–100 %
    public let rendererUtilization: Int      // 0–100 %
    public let tilerUtilization: Int         // 0–100 %
    public let hardwareCopyUtilization: Int  // 0–100 %
    public let inUseSystemMemory: UInt64     // bytes
    public let allocatedSystemMemory: UInt64 // bytes
    public let recoveryCount: Int
    public let timestamp: Date

    public var inUseMemoryMB: Double { Double(inUseSystemMemory) / 1_048_576 }
    public var allocatedMemoryMB: Double { Double(allocatedSystemMemory) / 1_048_576 }
    public var inUseMemoryGB: Double { Double(inUseSystemMemory) / 1_073_741_824 }
}

/// Per-process GPU resource usage.
public struct ProcessGPUInfo: Identifiable {
    public let id: pid_t
    public let pid: pid_t
    public let name: String
    public let gpuMemoryBytes: UInt64
    public let gpuTimeNs: UInt64

    public var gpuMemoryMB: Double { Double(gpuMemoryBytes) / 1_048_576 }

    public var gpuTimeFormatted: String {
        let ms = Double(gpuTimeNs) / 1_000_000
        if ms >= 1_000 { return String(format: "%.1fs", ms / 1_000) }
        return String(format: "%.1fms", ms)
    }
}

// MARK: - Collector

/// Reads GPU performance counters from the Apple Silicon AGX accelerator
/// via IOKit's IORegistry.
public final class GPUInfoCollector {
    private var cachedAccelerator: io_object_t = IO_OBJECT_NULL

    public init() {}

    deinit {
        if cachedAccelerator != IO_OBJECT_NULL {
            IOObjectRelease(cachedAccelerator)
        }
    }

    // MARK: Public

    /// Snapshot current GPU utilization and memory counters.
    public func collectStats() -> GPUPerformanceStats? {
        guard let perf = readPerformanceStatistics() else { return nil }

        return GPUPerformanceStats(
            deviceUtilization:       clampPct(intValue(perf, "Device Utilization %")
                                              ?? intValue(perf, "GPU Activity(%)")
                                              ?? 0),
            rendererUtilization:     clampPct(intValue(perf, "Renderer Utilization %") ?? 0),
            tilerUtilization:        clampPct(intValue(perf, "Tiler Utilization %") ?? 0),
            hardwareCopyUtilization: clampPct(intValue(perf, "Hardware Copy Utilization %") ?? 0),
            inUseSystemMemory:       uint64Value(perf, "In use system memory") ?? 0,
            allocatedSystemMemory:   uint64Value(perf, "Allocated system memory") ?? 0,
            recoveryCount:           intValue(perf, "Recovery Count")
                                     ?? intValue(perf, "recoveryCount") ?? 0,
            timestamp: Date()
        )
    }

    /// List processes currently using the GPU, sorted by memory descending.
    public func collectProcesses(maxCount: Int = 20) -> [ProcessGPUInfo] {
        // First try: read IOGPUClientInfos from the performance dictionary
        if let procs = collectFromClientInfoStrings(), !procs.isEmpty {
            return Array(procs.prefix(maxCount))
        }

        // Fallback: ioreg command
        return Array(collectFromIoreg().prefix(maxCount))
    }

    // MARK: - Accelerator Lookup

    private func accelerator() -> io_object_t? {
        // Re-use cached handle if still valid
        if cachedAccelerator != IO_OBJECT_NULL {
            var name = io_name_t()
            if IORegistryEntryGetName(cachedAccelerator, &name) == KERN_SUCCESS {
                return cachedAccelerator
            }
            IOObjectRelease(cachedAccelerator)
            cachedAccelerator = IO_OBJECT_NULL
        }

        // Try the base class name first, then generation-specific names
        let classNames = [
            "AGXAccelerator",
            "AGXAcceleratorG16X",   // M4
            "AGXAcceleratorG15X",   // M3
            "AGXAcceleratorG14X",   // M2
            "AGXAcceleratorG13X",   // M1
        ]

        for cls in classNames {
            var iter: io_iterator_t = 0
            guard IOServiceGetMatchingServices(
                kIOMainPortDefault, IOServiceMatching(cls), &iter
            ) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(iter) }

            let entry = IOIteratorNext(iter)
            if entry != IO_OBJECT_NULL {
                cachedAccelerator = entry
                return entry
            }
        }
        return nil
    }

    // MARK: - PerformanceStatistics

    private func readPerformanceStatistics() -> [String: Any]? {
        guard let accel = accelerator() else { return nil }

        // The stats may be a direct property of the accelerator …
        if let cf = IORegistryEntryCreateCFProperty(
            accel, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0
        ) {
            if let dict = cf.takeRetainedValue() as? [String: Any] {
                return dict
            }
        }

        // … or live on the accelerator's top-level property dict
        var propsRef: Unmanaged<CFMutableDictionary>?
        if IORegistryEntryCreateCFProperties(
            accel, &propsRef, kCFAllocatorDefault, 0
        ) == KERN_SUCCESS, let all = propsRef?.takeRetainedValue() as? [String: Any] {
            if let perf = all["PerformanceStatistics"] as? [String: Any] {
                return perf
            }
            // Some drivers expose stats at the top level
            if all["Device Utilization %"] != nil || all["GPU Activity(%)"] != nil {
                return all
            }
        }

        return nil
    }

    // MARK: - Per-Process (ClientInfos)

    private func collectFromClientInfoStrings() -> [ProcessGPUInfo]? {
        guard let perf = readPerformanceStatistics() else { return nil }

        var pidMem: [pid_t: UInt64] = [:]
        var pidTime: [pid_t: UInt64] = [:]

        // Look for any key containing client-info string arrays
        for (key, value) in perf {
            let lower = key.lowercased()
            guard lower.contains("client") || lower.contains("iogpu"),
                  let clients = value as? [String] else { continue }

            for str in clients {
                guard let parsed = parseClientInfoString(str) else { continue }
                pidMem[parsed.pid, default: 0] += parsed.mem
                pidTime[parsed.pid, default: 0] += parsed.time
            }
        }

        guard !pidMem.isEmpty else { return nil }

        let result: [ProcessGPUInfo] = pidMem.keys.map { pid in
            ProcessGPUInfo(
                id: pid, pid: pid,
                name: processName(for: pid),
                gpuMemoryBytes: pidMem[pid] ?? 0,
                gpuTimeNs: pidTime[pid] ?? 0
            )
        }
        return result.sorted { $0.gpuMemoryBytes > $1.gpuMemoryBytes }
    }

    /// Parse a single IOGPUClientInfo string.
    /// Format varies, common patterns:
    ///   "pid:1234 bytes:56789 time:100"
    ///   "1234 56789 100"
    private func parseClientInfoString(_ str: String) -> (pid: pid_t, mem: UInt64, time: UInt64)? {
        var pid: pid_t = 0
        var mem: UInt64 = 0
        var time: UInt64 = 0

        let tokens = str.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        for token in tokens {
            let parts = token.split(separator: ":", maxSplits: 1)
            if parts.count == 2 {
                let k = parts[0].lowercased()
                let v = String(parts[1])
                if k == "pid", let p = Int32(v) { pid = p }
                else if k.contains("byte") || k.contains("mem"), let m = UInt64(v) { mem += m }
                else if k.contains("time"), let t = UInt64(v) { time += t }
            }
        }

        // Positional fallback
        if pid == 0 {
            let nums = tokens.compactMap { Int64(String($0)) }
            if nums.count >= 2 {
                pid = pid_t(nums[0])
                mem = UInt64(clamping: abs(nums[1]))
                if nums.count >= 3 { time = UInt64(clamping: abs(nums[2])) }
            }
        }

        guard pid > 0 else { return nil }
        return (pid, mem, time)
    }

    // MARK: - ioreg Fallback

    private func collectFromIoreg() -> [ProcessGPUInfo] {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/ioreg")
        proc.arguments = ["-r", "-c", "AGXAccelerator", "-d", "2"]

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice

        do { try proc.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()

        guard let output = String(data: data, encoding: .utf8) else { return [] }

        var pidMem: [pid_t: UInt64] = [:]
        for line in output.components(separatedBy: "\n") {
            let lower = line.lowercased()
            guard lower.contains("pid") && (lower.contains("byte") || lower.contains("mem")) else { continue }
            let nums = line.split(separator: " ").compactMap {
                Int64(String($0).trimmingCharacters(in: .punctuationCharacters))
            }
            if nums.count >= 2, nums[0] > 0 {
                pidMem[pid_t(nums[0]), default: 0] += UInt64(clamping: abs(nums[1]))
            }
        }

        return pidMem.map { (pid, mem) in
            ProcessGPUInfo(id: pid, pid: pid, name: processName(for: pid),
                           gpuMemoryBytes: mem, gpuTimeNs: 0)
        }.sorted { $0.gpuMemoryBytes > $1.gpuMemoryBytes }
    }

    // MARK: - Helpers

    private func processName(for pid: pid_t) -> String {
        let size = Int(MAXPATHLEN)
        var buf = [CChar](repeating: 0, count: size)
        if proc_pidpath(pid, &buf, UInt32(size)) > 0 {
            return URL(fileURLWithPath: String(cString: buf)).lastPathComponent
        }

        // Fallback: ps
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-p", "\(pid)", "-o", "comm="]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            p.waitUntilExit()
            if let name = String(data: pipe.fileHandleForReading.readDataToEndOfFile(),
                                 encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !name.isEmpty {
                return URL(fileURLWithPath: name).lastPathComponent
            }
        } catch {}
        return "pid:\(pid)"
    }

    private func intValue(_ dict: [String: Any], _ key: String) -> Int? {
        if let v = dict[key] as? Int { return v }
        if let v = dict[key] as? NSNumber { return v.intValue }
        return nil
    }

    private func uint64Value(_ dict: [String: Any], _ key: String) -> UInt64? {
        if let v = dict[key] as? UInt64 { return v }
        if let v = dict[key] as? NSNumber { return v.uint64Value }
        return nil
    }

    private func clampPct(_ v: Int) -> Int { max(0, min(v, 100)) }
}

// MARK: - libproc

@_silgen_name("proc_pidpath")
private func proc_pidpath(_ pid: Int32, _ buf: UnsafeMutablePointer<CChar>, _ size: UInt32) -> Int32
