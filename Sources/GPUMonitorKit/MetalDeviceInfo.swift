import Foundation

// MARK: - Metal Device Information

public struct MetalDeviceDetails {
    public let name: String
    public let registryID: UInt64
    public let maxThreadgroupMemoryLength: Int
    public let maxThreadsPerThreadgroup: (width: Int, height: Int, depth: Int)
    public let recommendedMaxWorkingSetSize: UInt64
    public let hasUnifiedMemory: Bool
    public let maxBufferLength: UInt64
    public let supportedGPUFamilies: [String]

    public var recommendedMaxWorkingSetSizeMB: Double {
        Double(recommendedMaxWorkingSetSize) / 1_048_576.0
    }

    public var recommendedMaxWorkingSetSizeGB: Double {
        Double(recommendedMaxWorkingSetSize) / 1_073_741_824.0
    }

    public var maxBufferLengthGB: Double {
        Double(maxBufferLength) / 1_073_741_824.0
    }
}

public func fetchMetalDeviceInfo() -> MetalDeviceDetails? {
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
           let gpu = displays.first {

            let name = gpu["sppci_model"] as? String ?? "Apple GPU"
            let metalFamily = gpu["spdisplays_metal_family"] as? String ?? "Apple"

            let memTask = Process()
            memTask.executableURL = URL(fileURLWithPath: "/usr/sbin/sysctl")
            memTask.arguments = ["-n", "hw.memsize"]
            let memPipe = Pipe()
            memTask.standardOutput = memPipe
            memTask.standardError = FileHandle.nullDevice
            try memTask.run()
            let memData = memPipe.fileHandleForReading.readDataToEndOfFile()
            memTask.waitUntilExit()
            let memStr = String(data: memData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "0"
            let totalMem = UInt64(memStr) ?? 0

            let recommendedMax = totalMem * 3 / 4

            return MetalDeviceDetails(
                name: name,
                registryID: 0,
                maxThreadgroupMemoryLength: 32768,
                maxThreadsPerThreadgroup: (1024, 1024, 1024),
                recommendedMaxWorkingSetSize: recommendedMax,
                hasUnifiedMemory: true,
                maxBufferLength: min(totalMem, 256 * 1_073_741_824),
                supportedGPUFamilies: [metalFamily, "Apple Family 9", "Metal 3"]
            )
        }
    } catch {}

    return nil
}
