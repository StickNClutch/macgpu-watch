import Foundation

// MARK: - Metal Device Information

struct MetalDeviceDetails {
    let name: String
    let registryID: UInt64
    let maxThreadgroupMemoryLength: Int
    let maxThreadsPerThreadgroup: (width: Int, height: Int, depth: Int)
    let recommendedMaxWorkingSetSize: UInt64
    let hasUnifiedMemory: Bool
    let maxBufferLength: UInt64
    let supportedGPUFamilies: [String]

    var recommendedMaxWorkingSetSizeMB: Double {
        Double(recommendedMaxWorkingSetSize) / 1_048_576.0
    }

    var recommendedMaxWorkingSetSizeGB: Double {
        Double(recommendedMaxWorkingSetSize) / 1_073_741_824.0
    }

    var maxBufferLengthGB: Double {
        Double(maxBufferLength) / 1_073_741_824.0
    }
}

// Fetch Metal device info using system_profiler as a fallback
// (Metal framework requires actual GPU; we gather what we can)
func fetchMetalDeviceInfo() -> MetalDeviceDetails? {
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

            // Get system memory (unified on Apple Silicon)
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

            // On Apple Silicon, GPU can use ~75% of total unified memory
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
