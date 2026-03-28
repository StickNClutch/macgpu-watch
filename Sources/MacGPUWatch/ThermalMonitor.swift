// Using GPUMonitorKit.ThermalMonitor via re-export

// CLI-specific ANSI color helpers for thermal display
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
