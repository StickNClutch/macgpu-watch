import Foundation
import Metal

// MARK: - Metal Device Information

/// Static information about the GPU obtained via the Metal framework and sysctl.
public struct MetalDeviceInfo {
    public let name: String
    public let hasUnifiedMemory: Bool
    public let recommendedMaxWorkingSetSize: UInt64  // bytes
    public let maxBufferLength: UInt64               // bytes
    public let registryID: UInt64
    public let supportedFamilies: [String]
    public let gpuCoreCount: Int

    public var maxWorkingSetGB: Double { Double(recommendedMaxWorkingSetSize) / 1_073_741_824 }
    public var maxBufferGB: Double { Double(maxBufferLength) / 1_073_741_824 }
}

/// Query the default Metal device for GPU hardware details.
/// Returns `nil` only if no Metal-capable GPU exists (shouldn't happen on Apple Silicon).
public func fetchMetalDeviceInfo() -> MetalDeviceInfo? {
    guard let device = MTLCreateSystemDefaultDevice() else { return nil }

    // Detect supported GPU families
    var families: [String] = []
    let familyChecks: [(MTLGPUFamily, String)] = [
        (.apple9, "Apple Family 9"),
        (.apple8, "Apple Family 8"),
        (.apple7, "Apple Family 7"),
        (.apple6, "Apple Family 6"),
        (.apple5, "Apple Family 5"),
        (.metal3, "Metal 3"),
    ]
    for (family, label) in familyChecks {
        if device.supportsFamily(family) {
            families.append(label)
        }
    }
    if families.isEmpty { families.append("Metal") }

    // GPU core count via sysctl (macOS exposes this for Apple Silicon)
    let coreCount = sysctlInt("machdep.gpu.core_count")
                  ?? detectCoreCountFromProfiler()
                  ?? 0

    return MetalDeviceInfo(
        name: device.name,
        hasUnifiedMemory: device.hasUnifiedMemory,
        recommendedMaxWorkingSetSize: UInt64(device.recommendedMaxWorkingSetSize),
        maxBufferLength: UInt64(device.maxBufferLength),
        registryID: device.registryID,
        supportedFamilies: families,
        gpuCoreCount: coreCount
    )
}

// MARK: - Helpers

/// Read an integer sysctl by name.
private func sysctlInt(_ name: String) -> Int? {
    var value: Int64 = 0
    var size = MemoryLayout<Int64>.size
    guard sysctlbyname(name, &value, &size, nil, 0) == 0, value > 0 else { return nil }
    return Int(value)
}

/// Fallback: parse system_profiler for GPU core count.
private func detectCoreCountFromProfiler() -> Int? {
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
        if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
           let displays = json["SPDisplaysDataType"] as? [[String: Any]],
           let gpu = displays.first,
           let coresStr = gpu["sppci_cores"] as? String,
           let cores = Int(coresStr) {
            return cores
        }
    } catch {}
    return nil
}
