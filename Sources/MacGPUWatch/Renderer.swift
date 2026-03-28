import Foundation

// MARK: - Terminal UI Renderer

class Renderer {
    private var lastFrameLines: Int = 0

    // Box-drawing characters
    private let topLeft = "╭"
    private let topRight = "╮"
    private let bottomLeft = "╰"
    private let bottomRight = "╯"
    private let horizontal = "─"
    private let vertical = "│"
    private let teeLeft = "├"
    private let teeRight = "┤"

    func render(
        gpuStats: GPUPerformanceStats?,
        metalInfo: MetalDeviceDetails?,
        processes: [ProcessGPUInfo],
        thermal: ThermalInfo,
        history: (device: HistoryBuffer, renderer: HistoryBuffer, tiler: HistoryBuffer, memory: HistoryBuffer),
        refreshCount: Int
    ) -> String {
        let (_, termWidth) = ANSI.terminalSize
        let width = min(termWidth, 120)
        var output = ""

        output += ANSI.cursorHome
        output += ANSI.hideCursor

        // Header
        output += renderHeader(width: width, gpuName: gpuStats?.gpuName ?? metalInfo?.name ?? "Apple GPU")
        output += "\n"

        // GPU Device Info Panel
        output += renderDeviceInfoPanel(width: width, metalInfo: metalInfo, gpuStats: gpuStats)
        output += "\n"

        // Utilization Panel
        output += renderUtilizationPanel(width: width, gpuStats: gpuStats, history: history)
        output += "\n"

        // Memory Panel
        output += renderMemoryPanel(width: width, gpuStats: gpuStats, metalInfo: metalInfo, history: history)
        output += "\n"

        // Thermal Panel
        output += renderThermalPanel(width: width, thermal: thermal)
        output += "\n"

        // Process Table
        output += renderProcessTable(width: width, processes: processes)
        output += "\n"

        // Footer
        output += renderFooter(width: width, refreshCount: refreshCount)

        // Clear any leftover content from previous frame
        let currentLines = output.components(separatedBy: "\n").count
        if currentLines < lastFrameLines {
            for _ in 0..<(lastFrameLines - currentLines) {
                output += ANSI.clearLine + "\n"
            }
        }
        lastFrameLines = currentLines

        return output
    }

    // MARK: - Header

    private func renderHeader(width: Int, gpuName: String) -> String {
        var s = ""
        let title = " macgpu-watch "
        let subtitle = " M4 GPU Performance Monitor "

        s += "\(ANSI.bold)\(ANSI.brightCyan)"
        s += drawBox(top: true, width: width)
        s += "\n"
        s += "\(vertical) \(ANSI.bgBlue)\(ANSI.brightWhite)\(ANSI.bold)\(centerText(title, width: width - 4))\(ANSI.reset)\(ANSI.brightCyan) \(vertical)\n"
        s += "\(vertical) \(ANSI.reset)\(ANSI.dim)\(centerText(subtitle, width: width - 4))\(ANSI.reset)\(ANSI.brightCyan) \(vertical)\n"
        s += drawDivider(width: width)
        s += ANSI.reset
        return s
    }

    // MARK: - Device Info Panel

    private func renderDeviceInfoPanel(width: Int, metalInfo: MetalDeviceDetails?, gpuStats: GPUPerformanceStats?) -> String {
        var s = ""
        let innerW = width - 4

        s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset) \(ANSI.bold)\(ANSI.brightWhite) GPU DEVICE INFO\(ANSI.reset)"
        s += String(repeating: " ", count: max(0, innerW - 16))
        s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset)\n"

        s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset)"

        let gpuName = gpuStats?.gpuName ?? metalInfo?.name ?? "Apple M4 GPU"
        let cores = gpuStats?.gpuCoreCount ?? 0
        let coreStr = cores > 0 ? "\(cores)-core" : ""
        let unified = metalInfo?.hasUnifiedMemory == true ? "Unified Memory" : ""
        let families = metalInfo?.supportedGPUFamilies.joined(separator: ", ") ?? "Metal 3"

        let line1 = "  Device: \(ANSI.brightWhite)\(gpuName)\(ANSI.reset) \(ANSI.dim)\(coreStr)\(ANSI.reset)"
        s += "\(padRight(line1, to: innerW + countANSICodes(line1) - countANSICodes("")))"
        s += " \(ANSI.brightCyan)\(vertical)\(ANSI.reset)\n"

        s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset)"
        let line2 = "  Architecture: \(ANSI.brightWhite)Apple Silicon\(ANSI.reset) \(ANSI.dim)(\(unified))\(ANSI.reset)"
        s += "\(padRight(line2, to: innerW + countANSICodes(line2) - countANSICodes("")))"
        s += " \(ANSI.brightCyan)\(vertical)\(ANSI.reset)\n"

        s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset)"
        let memGB = metalInfo?.recommendedMaxWorkingSetSizeGB ?? 0
        let maxBufGB = metalInfo?.maxBufferLengthGB ?? 0
        let line3 = "  Metal Support: \(ANSI.brightWhite)\(families)\(ANSI.reset) \(ANSI.dim)Max Working Set: \(String(format: "%.1f", memGB)) GB  Max Buffer: \(String(format: "%.1f", maxBufGB)) GB\(ANSI.reset)"
        s += "\(padRight(line3, to: innerW + countANSICodes(line3) - countANSICodes("")))"
        s += " \(ANSI.brightCyan)\(vertical)\(ANSI.reset)\n"

        s += "\(ANSI.brightCyan)" + drawDivider(width: width) + ANSI.reset
        return s
    }

    // MARK: - Utilization Panel

    private func renderUtilizationPanel(width: Int, gpuStats: GPUPerformanceStats?, history: (device: HistoryBuffer, renderer: HistoryBuffer, tiler: HistoryBuffer, memory: HistoryBuffer)) -> String {
        var s = ""
        let innerW = width - 4
        let barWidth = max(20, innerW - 55)
        let sparkWidth = max(10, innerW - 60)

        s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset) \(ANSI.bold)\(ANSI.brightWhite) GPU UTILIZATION\(ANSI.reset)"
        s += String(repeating: " ", count: max(0, innerW - 16))
        s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset)\n"

        let devicePct = gpuStats?.deviceUtilization ?? 0
        let rendererPct = gpuStats?.rendererUtilization ?? 0
        let tilerPct = gpuStats?.tilerUtilization ?? 0
        let hwCopyPct = gpuStats?.hardwareCopyUtilization ?? 0

        // Device Utilization
        s += renderUtilRow("  Device    ", pct: devicePct, barWidth: barWidth, width: width)
        s += renderSparkRow("            ", history: history.device, sparkWidth: sparkWidth, width: width)

        // Renderer Utilization
        s += renderUtilRow("  Renderer  ", pct: rendererPct, barWidth: barWidth, width: width)
        s += renderSparkRow("            ", history: history.renderer, sparkWidth: sparkWidth, width: width)

        // Tiler Utilization
        s += renderUtilRow("  Tiler     ", pct: tilerPct, barWidth: barWidth, width: width)
        s += renderSparkRow("            ", history: history.tiler, sparkWidth: sparkWidth, width: width)

        // HW Copy
        s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset)"
        let hwLine = "  HW Copy    \(drawProgressBar(value: hwCopyPct, width: barWidth))  \(colorForUtilization(hwCopyPct))\(padLeft("\(hwCopyPct)%", to: 5))\(ANSI.reset)"
        s += hwLine
        s += String(repeating: " ", count: max(0, innerW - visibleLength(hwLine)))
        s += " \(ANSI.brightCyan)\(vertical)\(ANSI.reset)\n"

        s += "\(ANSI.brightCyan)" + drawDivider(width: width) + ANSI.reset
        return s
    }

    private func renderUtilRow(_ label: String, pct: Int, barWidth: Int, width: Int) -> String {
        let innerW = width - 4
        var s = "\(ANSI.brightCyan)\(vertical)\(ANSI.reset)"
        let line = "\(label)\(drawProgressBar(value: pct, width: barWidth))  \(colorForUtilization(pct))\(padLeft("\(pct)%", to: 5))\(ANSI.reset)"
        s += line
        s += String(repeating: " ", count: max(0, innerW - visibleLength(line)))
        s += " \(ANSI.brightCyan)\(vertical)\(ANSI.reset)\n"
        return s
    }

    private func renderSparkRow(_ label: String, history: HistoryBuffer, sparkWidth: Int, width: Int) -> String {
        let innerW = width - 4
        var s = "\(ANSI.brightCyan)\(vertical)\(ANSI.reset)"
        let avg = String(format: "%.0f", history.average)
        let peak = String(format: "%.0f", history.peak)
        let sparkline = drawSparkline(history.values, width: sparkWidth, maxValue: 100)
        let line = "\(label)\(ANSI.dim)history:\(ANSI.reset) \(sparkline)  \(ANSI.dim)avg:\(avg)% peak:\(peak)%\(ANSI.reset)"
        s += line
        s += String(repeating: " ", count: max(0, innerW - visibleLength(line)))
        s += " \(ANSI.brightCyan)\(vertical)\(ANSI.reset)\n"
        return s
    }

    // MARK: - Memory Panel

    private func renderMemoryPanel(width: Int, gpuStats: GPUPerformanceStats?, metalInfo: MetalDeviceDetails?, history: (device: HistoryBuffer, renderer: HistoryBuffer, tiler: HistoryBuffer, memory: HistoryBuffer)) -> String {
        var s = ""
        let innerW = width - 4
        let barWidth = max(20, innerW - 55)

        s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset) \(ANSI.bold)\(ANSI.brightWhite) GPU MEMORY\(ANSI.reset)"
        s += String(repeating: " ", count: max(0, innerW - 11))
        s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset)\n"

        let inUse = gpuStats?.inUseSystemMemory ?? 0
        let allocated = gpuStats?.allocatedSystemMemory ?? 0
        let maxMem = metalInfo?.recommendedMaxWorkingSetSize ?? 0
        let pct = maxMem > 0 ? Int(Double(inUse) / Double(maxMem) * 100) : 0

        // In-use memory bar
        s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset)"
        let memLine = "  In Use     \(drawProgressBar(value: pct, width: barWidth))  \(colorForUtilization(pct))\(formatBytes(inUse))\(ANSI.reset)"
        s += memLine
        s += String(repeating: " ", count: max(0, innerW - visibleLength(memLine)))
        s += " \(ANSI.brightCyan)\(vertical)\(ANSI.reset)\n"

        // Sparkline
        let sparkWidth = max(10, innerW - 60)
        let memHistory = history.memory
        s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset)"
        let sparkline = drawSparkline(memHistory.values, width: sparkWidth)
        let sparkLine = "             \(ANSI.dim)history:\(ANSI.reset) \(sparkline)  \(ANSI.dim)peak:\(formatBytes(UInt64(memHistory.peak * 1_048_576)))\(ANSI.reset)"
        s += sparkLine
        s += String(repeating: " ", count: max(0, innerW - visibleLength(sparkLine)))
        s += " \(ANSI.brightCyan)\(vertical)\(ANSI.reset)\n"

        // Allocated
        s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset)"
        let allocLine = "  Allocated  \(ANSI.brightWhite)\(formatBytes(allocated))\(ANSI.reset)  \(ANSI.dim)Max Working Set: \(formatBytes(maxMem))\(ANSI.reset)"
        s += "  " + allocLine
        s += String(repeating: " ", count: max(0, innerW - visibleLength(allocLine) - 2))
        s += " \(ANSI.brightCyan)\(vertical)\(ANSI.reset)\n"

        // Recovery count
        if let recoveries = gpuStats?.recoveryCount, recoveries > 0 {
            s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset)"
            let recLine = "  \(ANSI.brightRed)GPU Recoveries: \(recoveries)\(ANSI.reset)"
            s += "  " + recLine
            s += String(repeating: " ", count: max(0, innerW - visibleLength(recLine) - 2))
            s += " \(ANSI.brightCyan)\(vertical)\(ANSI.reset)\n"
        }

        s += "\(ANSI.brightCyan)" + drawDivider(width: width) + ANSI.reset
        return s
    }

    // MARK: - Thermal Panel

    private func renderThermalPanel(width: Int, thermal: ThermalInfo) -> String {
        var s = ""
        let innerW = width - 4

        s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset) \(ANSI.bold)\(ANSI.brightWhite) THERMAL STATUS\(ANSI.reset)"
        s += String(repeating: " ", count: max(0, innerW - 15))
        s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset)\n"

        s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset)"
        let icon = thermalPressureIcon(thermal.thermalPressure)
        let color = thermalPressureColor(thermal.thermalPressure)
        var parts = "  Thermal Pressure: \(color)\(icon) \(thermal.thermalPressure.uppercased())\(ANSI.reset)"

        if let temp = thermal.gpuTemperatureC {
            let tempColor = temp > 90 ? ANSI.brightRed : temp > 70 ? ANSI.yellow : ANSI.brightGreen
            parts += "    GPU Temp: \(tempColor)\(String(format: "%.1f", temp))°C\(ANSI.reset)"
        }
        if let power = thermal.gpuPowerW {
            parts += "    Power: \(ANSI.brightWhite)\(String(format: "%.1f", power))W\(ANSI.reset)"
        }

        s += parts
        s += String(repeating: " ", count: max(0, innerW - visibleLength(parts)))
        s += " \(ANSI.brightCyan)\(vertical)\(ANSI.reset)\n"

        s += "\(ANSI.brightCyan)" + drawDivider(width: width) + ANSI.reset
        return s
    }

    // MARK: - Process Table

    private func renderProcessTable(width: Int, processes: [ProcessGPUInfo]) -> String {
        var s = ""
        let innerW = width - 4

        let count = processes.count
        s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset) \(ANSI.bold)\(ANSI.brightWhite) GPU PROCESSES (\(count))\(ANSI.reset)"
        s += String(repeating: " ", count: max(0, innerW - 18 - "\(count)".count))
        s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset)\n"

        // Table header
        s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset)"
        let pidCol = padRight("  PID", to: 8)
        let nameCol = padRight("PROCESS", to: max(20, innerW - 48))
        let memCol = padLeft("GPU MEM", to: 12)
        let timeCol = padLeft("GPU TIME", to: 12)
        let barCol = padRight("USAGE", to: 14)
        let headerLine = "\(ANSI.underline)\(ANSI.dim)\(pidCol)\(nameCol)\(memCol)  \(timeCol)  \(barCol)\(ANSI.reset)"
        s += headerLine
        s += String(repeating: " ", count: max(0, innerW - visibleLength(headerLine)))
        s += " \(ANSI.brightCyan)\(vertical)\(ANSI.reset)\n"

        if processes.isEmpty {
            s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset)"
            let emptyLine = "  \(ANSI.dim)No GPU processes detected (try running with sudo for full visibility)\(ANSI.reset)"
            s += emptyLine
            s += String(repeating: " ", count: max(0, innerW - visibleLength(emptyLine)))
            s += " \(ANSI.brightCyan)\(vertical)\(ANSI.reset)\n"
        } else {
            let maxProcessMem = processes.map(\.gpuMemoryBytes).max() ?? 1
            let displayCount = min(processes.count, 15)

            for proc in processes.prefix(displayCount) {
                s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset)"
                let pid = padRight("  \(proc.pid)", to: 8)
                let name = padRight(proc.name, to: max(20, innerW - 48))
                let mem = padLeft(formatBytes(proc.gpuMemoryBytes), to: 12)
                let time = padLeft(proc.gpuTimeMsFormatted, to: 12)
                let barPct = maxProcessMem > 0 ? Int(Double(proc.gpuMemoryBytes) / Double(maxProcessMem) * 100) : 0
                let miniBar = drawProgressBar(value: barPct, width: 10)

                let line = "\(ANSI.brightWhite)\(pid)\(ANSI.reset)\(name)\(ANSI.brightCyan)\(mem)\(ANSI.reset)  \(ANSI.dim)\(time)\(ANSI.reset)  \(miniBar)"
                s += line
                s += String(repeating: " ", count: max(0, innerW - visibleLength(line)))
                s += " \(ANSI.brightCyan)\(vertical)\(ANSI.reset)\n"
            }

            if processes.count > displayCount {
                s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset)"
                let moreStr = "  \(ANSI.dim)... and \(processes.count - displayCount) more processes\(ANSI.reset)"
                s += moreStr
                s += String(repeating: " ", count: max(0, innerW - visibleLength(moreStr)))
                s += " \(ANSI.brightCyan)\(vertical)\(ANSI.reset)\n"
            }

            // Total memory row
            let totalGPUMem = processes.reduce(UInt64(0)) { $0 + $1.gpuMemoryBytes }
            s += "\(ANSI.brightCyan)\(vertical)\(ANSI.reset)"
            let totalLine = "  \(ANSI.bold)TOTAL GPU MEMORY:\(ANSI.reset) \(ANSI.brightCyan)\(formatBytes(totalGPUMem))\(ANSI.reset) across \(ANSI.brightWhite)\(processes.count)\(ANSI.reset) processes"
            s += totalLine
            s += String(repeating: " ", count: max(0, innerW - visibleLength(totalLine)))
            s += " \(ANSI.brightCyan)\(vertical)\(ANSI.reset)\n"
        }

        s += "\(ANSI.brightCyan)" + drawBox(top: false, width: width) + ANSI.reset
        return s
    }

    // MARK: - Footer

    private func renderFooter(width: Int, refreshCount: Int) -> String {
        let now = Date()
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let timeStr = formatter.string(from: now)

        let left = " \(ANSI.dim)Updated: \(timeStr)  Samples: \(refreshCount)\(ANSI.reset)"
        let right = "\(ANSI.dim)Press Ctrl+C to exit  |  Refresh: 1s\(ANSI.reset) "
        let padding = max(0, width - visibleLength(left) - visibleLength(right))
        return left + String(repeating: " ", count: padding) + right + "\n"
    }

    // MARK: - Box Drawing Helpers

    private func drawBox(top: Bool, width: Int) -> String {
        let corner1 = top ? topLeft : bottomLeft
        let corner2 = top ? topRight : bottomRight
        return "\(corner1)\(String(repeating: horizontal, count: width - 2))\(corner2)"
    }

    private func drawDivider(width: Int) -> String {
        return "\(teeLeft)\(String(repeating: horizontal, count: width - 2))\(teeRight)\n"
    }

    // MARK: - Visible Length (strip ANSI codes)

    private func visibleLength(_ str: String) -> Int {
        let stripped = str.replacingOccurrences(
            of: "\u{1B}\\[[0-9;]*[A-Za-z]",
            with: "",
            options: .regularExpression
        )
        return stripped.count
    }

    private func countANSICodes(_ str: String) -> Int {
        str.count - visibleLength(str)
    }
}
