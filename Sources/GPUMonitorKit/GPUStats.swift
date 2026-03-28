import Foundation
import IOKit

// MARK: - GPU Performance Statistics from IOKit

public struct GPUPerformanceStats {
    public var deviceUtilization: Int      // 0-100%
    public var rendererUtilization: Int    // 0-100%
    public var tilerUtilization: Int       // 0-100%
    public var hardwareCopyUtilization: Int
    public var inUseSystemMemory: UInt64   // bytes
    public var allocatedSystemMemory: UInt64
    public var allocatedBytesTotal: UInt64
    public var recoveryCount: Int
    public var gpuCoreCount: Int
    public var gpuName: String
    public var timestamp: Date

    public var inUseSystemMemoryMB: Double {
        Double(inUseSystemMemory) / 1_048_576.0
    }

    public var allocatedSystemMemoryMB: Double {
        Double(allocatedSystemMemory) / 1_048_576.0
    }

    public var allocatedBytesTotalMB: Double {
        Double(allocatedBytesTotal) / 1_048_576.0
    }
}

// MARK: - Per-Process GPU Memory Info

public struct ProcessGPUInfo: Identifiable {
    public let id: Int32  // pid
    public let pid: Int32
    public let name: String
    public let gpuMemoryBytes: UInt64
    public let gpuTimeNs: UInt64

    public var gpuMemoryMB: Double {
        Double(gpuMemoryBytes) / 1_048_576.0
    }

    public var gpuTimeMsFormatted: String {
        let ms = Double(gpuTimeNs) / 1_000_000.0
        if ms > 1000 {
            return String(format: "%.1fs", ms / 1000.0)
        }
        return String(format: "%.1fms", ms)
    }
}

// MARK: - GPU Info Collector

public class GPUInfoCollector {

    public init() {}

    public func fetchGPUStats() -> GPUPerformanceStats? {
        var iterator: io_iterator_t = 0
        let matching = IOServiceMatching("AGXAccelerator")

        let result = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator)
        guard result == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }

        let service = IOIteratorNext(iterator)
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = props?.takeRetainedValue() as? [String: Any] else {
            return nil
        }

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

    public func fetchProcessGPUUsage() -> [ProcessGPUInfo] {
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

        var pidMemory: [Int32: UInt64] = [:]
        var pidGPUTime: [Int32: UInt64] = [:]

        if let ioGPUClients = perfStats["IOGPUClientInfos"] as? [String] {
            for clientStr in ioGPUClients {
                if let info = parseIOGPUClientInfo(clientStr) {
                    pidMemory[info.pid, default: 0] += info.gpuMemoryBytes
                    pidGPUTime[info.pid, default: 0] += info.gpuTimeNs
                }
            }
        }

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

        if pidMemory.isEmpty {
            let fallback = fetchProcessGPUUsageViaIOReg()
            if !fallback.isEmpty {
                return fallback
            }
        }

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

    private func parseIOGPUClientInfo(_ str: String) -> (pid: Int32, gpuMemoryBytes: UInt64, gpuTimeNs: UInt64)? {
        var pid: Int32 = 0
        var mem: UInt64 = 0
        var gpuTime: UInt64 = 0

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

            var pidMemory: [Int32: UInt64] = [:]
            let lines = output.components(separatedBy: "\n")
            for line in lines {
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
        } catch {}

        return results.sorted { $0.gpuMemoryBytes > $1.gpuMemoryBytes }
    }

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
        return 10
    }
}

@_silgen_name("proc_pidpath")
public func proc_pidpath(_ pid: Int32, _ buffer: UnsafeMutableRawPointer, _ bufferSize: UInt32) -> Int32
