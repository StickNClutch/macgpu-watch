import Foundation
import IOKit

// MARK: - Thermal & Power Monitoring via IOKit SMC

struct ThermalInfo {
    var gpuTemperatureC: Double?
    var gpuPowerW: Double?
    var totalSystemPowerW: Double?
    var thermalPressure: String  // "nominal", "moderate", "heavy", "critical"
    var fanSpeed: Int?           // RPM (if applicable)
}

class ThermalMonitor {

    func fetchThermalInfo() -> ThermalInfo {
        var info = ThermalInfo(thermalPressure: "nominal")

        // Use powermetrics-style approach via IOReport if possible
        // Fallback: read from IOKit thermal sensors
        info.thermalPressure = readThermalPressure()
        info.gpuTemperatureC = readGPUTemperature()
        info.gpuPowerW = readGPUPower()

        return info
    }

    private func readThermalPressure() -> String {
        // Read from ProcessInfo thermal state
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
        // Try to read GPU die temperature from IOKit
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
                // Look for GPU temperature keys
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
        // GPU power is not easily accessible without powermetrics (requires root)
        // Return nil to indicate unavailable
        return nil
    }
}

func thermalPressureColor(_ pressure: String) -> String {
    switch pressure.lowercased() {
    case "nominal": return ANSI.brightGreen
    case "fair":    return ANSI.yellow
    case "serious": return ANSI.brightYellow
    case "critical": return ANSI.brightRed
    default:        return ANSI.white
    }
}

func thermalPressureIcon(_ pressure: String) -> String {
    switch pressure.lowercased() {
    case "nominal":  return "●"
    case "fair":     return "◐"
    case "serious":  return "◕"
    case "critical": return "⊘"
    default:         return "○"
    }
}
