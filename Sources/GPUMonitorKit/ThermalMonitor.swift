import Foundation
import IOKit

// MARK: - Thermal & Power Monitoring

public struct ThermalInfo {
    public var gpuTemperatureC: Double?
    public var gpuPowerW: Double?
    public var totalSystemPowerW: Double?
    public var thermalPressure: String
    public var fanSpeed: Int?

    public init(thermalPressure: String = "nominal") {
        self.thermalPressure = thermalPressure
    }
}

public class ThermalMonitor {

    public init() {}

    public func fetchThermalInfo() -> ThermalInfo {
        var info = ThermalInfo(thermalPressure: "nominal")
        info.thermalPressure = readThermalPressure()
        info.gpuTemperatureC = readGPUTemperature()
        info.gpuPowerW = readGPUPower()
        return info
    }

    private func readThermalPressure() -> String {
        let state = ProcessInfo.processInfo.thermalState
        switch state {
        case .nominal:  return "nominal"
        case .fair:     return "fair"
        case .serious:  return "serious"
        case .critical: return "critical"
        @unknown default: return "unknown"
        }
    }

    private func readGPUTemperature() -> Double? {
        var iterator: io_iterator_t = 0
        let matching = IOServiceMatching("AppleAPCIDevice")
            ?? IOServiceMatching("AppleSMC")

        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != 0 {
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = props?.takeRetainedValue() as? [String: Any] {
                for (key, value) in dict {
                    if key.lowercased().contains("gpu") && key.lowercased().contains("temp"),
                       let temp = value as? Double, temp > 0 && temp < 150 {
                        IOObjectRelease(service)
                        return temp
                    }
                }
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return nil
    }

    private func readGPUPower() -> Double? {
        return nil
    }
}

public func formatBytes(_ bytes: UInt64) -> String {
    let kb = Double(bytes) / 1024
    let mb = kb / 1024
    let gb = mb / 1024

    if gb >= 1 {
        return String(format: "%.2f GB", gb)
    } else if mb >= 1 {
        return String(format: "%.1f MB", mb)
    } else if kb >= 1 {
        return String(format: "%.0f KB", kb)
    }
    return "\(bytes) B"
}
