import Foundation
import IOKit

// MARK: - GPU Performance Statistics from IOKit

struct GPUPerformanceStats {
    var deviceUtilization: Int      // 0-100%
    var rendererUtilization: Int    // 0-100%
    var tilerUtilization: Int       // 0-100%
    var hardwareCopyUtilization: Int
    var inUseSystemMemory: UInt64   // bytes
    var allocatedSystemMemory: UInt64
    var allocatedBytesTotal: UInt64
    var recoveryCount: Int
    var gpuCoreCount: Int
    var gpuName: String
    var timestamp: Date

    var inUseSystemMemoryMB: Double {
        Double(inUseSystemMemory) / 1_048_576.0
    }

    var allocatedSystemMemoryMB: Double {
        Double(allocatedSystemMemory) / 1_048_576.0
    }

    var allocatedBytesTotalMB: Double {
        Double(allocatedBytesTotal) / 1_048_576.0
    }
}

// MARK: - Per-Process GPU Memory Info

struct ProcessGPUInfo: Identifiable {
    let id: Int32  // pid
    let pid: Int32
    let name: String
    let gpuMemoryBytes: UInt64
    let gpuTimeNs: UInt64

    var gpuMemoryMB: Double {
        Double(gpuMemoryBytes) / 1_048_576.0
    }

    var gpuTimeMsFormatted: String {
        let ms = Double(gpuTimeNs) / 1_000_000.0
        if ms > 1000 {
            return String(format: "%.1fs", ms / 1000.0)
        }
        return String(format: "%.1fms", ms)
    }
}

// MARK: - GPU Info Collector

class GPUInfoCollector {

    // Fetch aggregate GPU stats from IOKit's AGXAccelerator
    func fetchGPUStats() -> GPUPerformanceStats? {
        var iterator: io_iterator_t = 0
        let matching = IOServiceMatching("AGXAccelerator")

        let result = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator)
        guard result == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }

        let service = IOIteratorNext(iterator)
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        // Get performance statistics dictionary
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = props?.takeRetainedValue() as? [String: Any] else {
            return nil
        }

        // Also read the PerformanceStatistics sub-dictionary
        let perfStats = dict["PerformanceStatistics"] as? [String: Any] ?? dict

        let deviceUtil = perfStats["Device Utilization %"] as? Int
            ?? perfStats["GPU Activity(%)"] as? Int ?? 0
        let rendererUtil = perfStats["Renderer Utilization %"] as? Int ?? 0
        let tilerUtil = perfStats["Tiler Utilization %"] as? Int ?? 0
        let hwCopy = perfStats["Hardware Copy Utilization %"] as? Int ?? 0
        let inUseSysMem = perfStats["In use system memory"] as? UInt64
            ?? (perfStats["In use system memory"] as? Int).map { UInt64($0) } ?? 0
        let allocSysMem = perfStats["Allocated system memory"] as? UInt64
            ?? (perfStats["Allocated system memory"] as? Int).map { UInt64($0) } ?? 0
        let allocTotal = perfStats["allBytesAllocated"] as? UInt64
            ?? (perfStats["allBytesAllocated"] as? Int).map { UInt64($0) } ?? 0
        let recovery = perfStats["Recovery Count"] as? Int ?? 0

        // GPU name and core count
        let gpuName = dict["model"] as? String ?? detectGPUName()
        let coreCount = dict["gpu-core-count"] as? Int ?? detectGPUCoreCount()

        return GPUPerformanceStats(
            deviceUtilization: deviceUtil,
            rendererUtilization: rendererUtil,
            tilerUtilization: tilerUtil,
            hardwareCopyUtilization: hwCopy,
            inUseSystemMemory: inUseSysMem,
            allocatedSystemMemory: allocSysMem,
            allocatedBytesTotal: allocTotal,
            recoveryCount: recovery,
            gpuCoreCount: coreCount,
            gpuName: gpuName,
            timestamp: Date()
        )
    }

    // Fetch per-process GPU info from IOKit GPU client dictionaries
    func fetchProcessGPUUsage() -> [ProcessGPUInfo] {
        var results: [ProcessGPUInfo] = []
        var iterator: io_iterator_t = 0
        let matching = IOServiceMatching("AGXAccelerator")

        let result = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator)
        guard result == KERN_SUCCESS else { return results }
        defer { IOObjectRelease(iterator) }

        let service = IOIteratorNext(iterator)
        guard service != 0 else { return results }
        defer { IOObjectRelease(service) }

        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = props?.takeRetainedValue() as? [String: Any] else {
            return results
        }

        let perfStats = dict["PerformanceStatistics"] as? [String: Any] ?? dict

        // Aggregate per-PID data from IOKit stats keys
        var pidMemory: [Int32: UInt64] = [:]
        var pidGPUTime: [Int32: UInt64] = [:]

        // Look for per-client entries like "PerPIDBytesAllocated", IOGPUClientInfos, etc.
        // The IOAccelerator exposes per-pid info in various ways
        if let ioGPUClients = perfStats["IOGPUClientInfos"] as? [String] {
            // Format: "pid 1234 name: AppName bytesAllocated: 12345 ..."
            for clientStr in ioGPUClients {
                if let info = parseIOGPUClientInfo(clientStr) {
                    pidMemory[info.pid, default: 0] += info.gpuMemoryBytes
                    pidGPUTime[info.pid, default: 0] += info.gpuTimeNs
                }
            }
        }

        // Also check for agxClientInfo or similar
        for (key, value) in perfStats {
            if key.contains("ClientInfo") || key.contains("clientInfo"), let clients = value as? [String] {
                for clientStr in clients {
                    if let info = parseIOGPUClientInfo(clientStr) {
                        if pidMemory[info.pid] == nil {
                            pidMemory[info.pid] = info.gpuMemoryBytes
                            pidGPUTime[info.pid] = info.gpuTimeNs
                        }
                    }
                }
            }
        }

        // If we couldn't get per-process info from IOKit, fall back to ioreg parsing
        if pidMemory.isEmpty {
            let fallback = fetchProcessGPUUsageViaIOReg()
            if !fallback.isEmpty {
                return fallback
            }
        }

        // Build process info list
        let allPids = Set(pidMemory.keys)
        for pid in allPids {
            let name = processName(for: pid) ?? "pid \(pid)"
            let mem = pidMemory[pid] ?? 0
            let time = pidGPUTime[pid] ?? 0
            results.append(ProcessGPUInfo(
                id: pid, pid: pid, name: name,
                gpuMemoryBytes: mem, gpuTimeNs: time
            ))
        }

        return results.sorted { $0.gpuMemoryBytes > $1.gpuMemoryBytes }
    }

    // Parse IOGPUClientInfos string entries
    private func parseIOGPUClientInfo(_ str: String) -> (pid: Int32, gpuMemoryBytes: UInt64, gpuTimeNs: UInt64)? {
        // Typical format: "pid:1234 name:AppName bytes:12345678"
        // or: "1234 AppName 12345678"
        // Formats vary across macOS versions

        var pid: Int32 = 0
        var mem: UInt64 = 0
        var gpuTime: UInt64 = 0

        // Try key:value format
        let components = str.components(separatedBy: " ")
        for component in components {
            let parts = component.split(separator: ":", maxSplits: 1)
            if parts.count == 2 {
                let key = parts[0].lowercased()
                let val = String(parts[1])
                if key == "pid", let p = Int32(val) {
                    pid = p
                } else if key.contains("byte") || key.contains("mem"), let m = UInt64(val) {
                    mem = m
                } else if key.contains("time"), let t = UInt64(val) {
                    gpuTime = t
                }
            }
        }

        // Try plain numeric format if key:value didn't work
        if pid == 0 {
            let nums = str.split(separator: " ").compactMap { Int64(String($0)) }
            if nums.count >= 2 {
                pid = Int32(nums[0])
                mem = UInt64(nums[1])
                if nums.count >= 3 {
                    gpuTime = UInt64(nums[2])
                }
            }
        }

        guard pid > 0 else { return nil }
        return (pid, mem, gpuTime)
    }

    // Fallback: parse ioreg output for per-process GPU memory
    private func fetchProcessGPUUsageViaIOReg() -> [ProcessGPUInfo] {
        var results: [ProcessGPUInfo] = []

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/ioreg")
        task.arguments = ["-r", "-c", "AGXAccelerator", "-d", "2"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice

        do {
            try task.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            guard let output = String(data: data, encoding: .utf8) else { return results }

            // Parse for per-client info
            var pidMemory: [Int32: UInt64] = [:]
            let lines = output.components(separatedBy: "\n")
            for line in lines {
                // Look for lines with pid and memory info
                if line.contains("pid") && (line.contains("byte") || line.contains("Mem")) {
                    let nums = line.split(separator: " ")
                        .compactMap { Int64(String($0).trimmingCharacters(in: .punctuationCharacters)) }
                    if nums.count >= 2 {
                        let pid = Int32(nums[0])
                        let mem = UInt64(abs(nums[1]))
                        if pid > 0 {
                            pidMemory[pid, default: 0] += mem
                        }
                    }
                }
            }

            for (pid, mem) in pidMemory {
                let name = processName(for: pid) ?? "pid \(pid)"
                results.append(ProcessGPUInfo(id: pid, pid: pid, name: name, gpuMemoryBytes: mem, gpuTimeNs: 0))
            }
        } catch {
            // Silent fail
        }

        return results.sorted { $0.gpuMemoryBytes > $1.gpuMemoryBytes }
    }

    // Get the process name for a PID
    private func processName(for pid: Int32) -> String? {
        let bufferSize = Int(MAXPATHLEN)
        var buffer = [CChar](repeating: 0, count: bufferSize)
        let result = proc_pidpath(pid, &buffer, UInt32(bufferSize))
        if result > 0 {
            let path = String(cString: buffer)
            return URL(fileURLWithPath: path).lastPathComponent
        }
        return nil
    }

    private func detectGPUName() -> String {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        task.arguments = ["SPDisplaysDataType", "-json"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice

        do {
            try task.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let displays = json["SPDisplaysDataType"] as? [[String: Any]],
               let first = displays.first,
               let name = first["sppci_model"] as? String {
                return name
            }
        } catch {}
        return "Apple M4 GPU"
    }

    private func detectGPUCoreCount() -> Int {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        task.arguments = ["SPDisplaysDataType", "-json"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice

        do {
            try task.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let displays = json["SPDisplaysDataType"] as? [[String: Any]],
               let first = displays.first,
               let cores = first["sppci_cores"] as? String,
               let count = Int(cores) {
                return count
            }
        } catch {}
        return 10  // M4 default
    }
}

// Bridge to proc_pidpath
@_silgen_name("proc_pidpath")
func proc_pidpath(_ pid: Int32, _ buffer: UnsafeMutableRawPointer, _ bufferSize: UInt32) -> Int32
