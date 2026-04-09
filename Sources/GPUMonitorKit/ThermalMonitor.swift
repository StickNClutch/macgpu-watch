import Foundation
import IOKit

// MARK: - Thermal Data

public struct ThermalInfo {
    public let thermalPressure: ThermalPressure
    public let gpuTemperatureC: Double?
    public let gpuPowerW: Double?

    public enum ThermalPressure: String {
        case nominal, fair, serious, critical, unknown
    }
}

// MARK: - Monitor

/// Reads macOS thermal state and, when available, GPU temperature from IOKit.
public final class ThermalMonitor {
    public init() {}

    public func read() -> ThermalInfo {
        ThermalInfo(
            thermalPressure: readPressure(),
            gpuTemperatureC: readGPUTemperature(),
            gpuPowerW: nil  // GPU-specific wattage requires root / powermetrics
        )
    }

    // MARK: Pressure

    private func readPressure() -> ThermalInfo.ThermalPressure {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal:  return .nominal
        case .fair:     return .fair
        case .serious:  return .serious
        case .critical: return .critical
        @unknown default: return .unknown
        }
    }

    // MARK: Temperature

    /// Attempt to read GPU die temperature from IOKit.
    /// Works on some Apple Silicon configs without root; returns nil otherwise.
    private func readGPUTemperature() -> Double? {
        // Try common IOKit service classes that expose temperature
        let serviceClasses = ["AppleARMIODevice", "IOHIDEventService", "AppleSMC"]

        for className in serviceClasses {
            if let temp = findTemperature(serviceClass: className) {
                return temp
            }
        }
        return nil
    }

    private func findTemperature(serviceClass: String) -> Double? {
        var iter: io_iterator_t = 0
        guard let matching = IOServiceMatching(serviceClass) else { return nil }
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iter) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iter) }

        var service = IOIteratorNext(iter)
        while service != IO_OBJECT_NULL {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iter)
            }

            var propsRef: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(
                service, &propsRef, kCFAllocatorDefault, 0
            ) == KERN_SUCCESS,
            let dict = propsRef?.takeRetainedValue() as? [String: Any] else { continue }

            for (key, value) in dict {
                let k = key.lowercased()
                guard k.contains("gpu") && k.contains("temp") else { continue }
                if let temp = value as? Double, temp > 0, temp < 150 { return temp }
                if let temp = (value as? NSNumber)?.doubleValue, temp > 0, temp < 150 { return temp }
            }
        }
        return nil
    }
}

// MARK: - Byte Formatting Utility

public func formatBytes(_ bytes: UInt64) -> String {
    let kb = Double(bytes) / 1_024
    let mb = kb / 1_024
    let gb = mb / 1_024

    if gb >= 1   { return String(format: "%.2f GB", gb) }
    if mb >= 1   { return String(format: "%.1f MB", mb) }
    if kb >= 1   { return String(format: "%.0f KB", kb) }
    return "\(bytes) B"
}
