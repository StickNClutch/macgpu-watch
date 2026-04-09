import Foundation
import GPUMonitorKit

// MARK: - Terminal UI Renderer

final class Renderer {
    private var prevLineCount = 0

    // Box-drawing
    private let TL = "╭", TR = "╮", BL = "╰", BR = "╯"
    private let H = "─", V = "│", TL2 = "├", TR2 = "┤"

    typealias History = (
        device: HistoryBuffer, renderer: HistoryBuffer,
        tiler: HistoryBuffer, memory: HistoryBuffer
    )

    func render(
        stats: GPUPerformanceStats?,
        metal: MetalDeviceInfo?,
        processes: [ProcessGPUInfo],
        thermal: ThermalInfo,
        history: History,
        sampleCount: Int,
        interval: TimeInterval
    ) -> String {
        let (_, termCols) = ANSI.terminalSize
        let w = min(termCols, 120)
        var out = ANSI.cursorHome + ANSI.hideCursor

        out += headerSection(w, metal: metal)
        out += deviceInfoSection(w, metal: metal, stats: stats)
        out += utilizationSection(w, stats: stats, history: history)
        out += memorySection(w, stats: stats, metal: metal, history: history)
        out += thermalSection(w, thermal: thermal)
        out += processSection(w, processes: processes)
        out += footerLine(w, sampleCount: sampleCount, interval: interval)

        // Wipe stale lines from previous frame
        let lines = out.components(separatedBy: "\n").count
        if lines < prevLineCount {
            for _ in 0..<(prevLineCount - lines) {
                out += ANSI.clearLine + "\n"
            }
        }
        prevLineCount = lines
        return out
    }

    // MARK: - Sections

    private func headerSection(_ w: Int, metal: MetalDeviceInfo?) -> String {
        let c = ANSI.brightCyan
        var s = "\(ANSI.bold)\(c)"
        s += boxTop(w) + "\n"
        s += "\(V) \(ANSI.bgBlue)\(ANSI.brightWhite)\(ANSI.bold)\(centerText(" macgpu-watch ", width: w - 4))\(ANSI.reset)\(c) \(V)\n"
        let sub = " Apple Silicon GPU Performance Monitor "
        s += "\(V) \(ANSI.reset)\(ANSI.dim)\(centerText(sub, width: w - 4))\(ANSI.reset)\(c) \(V)\n"
        s += divider(w) + ANSI.reset
        return s
    }

    private func deviceInfoSection(_ w: Int, metal: MetalDeviceInfo?, stats: GPUPerformanceStats?) -> String {
        let iw = w - 4
        var s = sectionTitle("GPU DEVICE INFO", w)

        let name = metal?.name ?? "Apple GPU"
        let cores = metal?.gpuCoreCount ?? 0
        let coreStr = cores > 0 ? " (\(cores)-core)" : ""
        let families = metal?.supportedFamilies.joined(separator: ", ") ?? "Metal"
        let maxWS = metal.map { String(format: "%.1f GB", $0.maxWorkingSetGB) } ?? "–"

        s += row(w, "  Device:        \(ANSI.brightWhite)\(name)\(coreStr)\(ANSI.reset)")
        s += row(w, "  Architecture:  \(ANSI.brightWhite)Apple Silicon\(ANSI.reset) \(ANSI.dim)(Unified Memory)\(ANSI.reset)")
        s += row(w, "  Metal:         \(ANSI.brightWhite)\(families)\(ANSI.reset)  \(ANSI.dim)Max Working Set: \(maxWS)\(ANSI.reset)")
        s += "\(ANSI.brightCyan)" + divider(w) + ANSI.reset
        return s
    }

    private func utilizationSection(_ w: Int, stats: GPUPerformanceStats?, history: History) -> String {
        let iw = w - 4
        let barW = max(20, iw - 55)
        let sparkW = max(10, iw - 60)

        var s = sectionTitle("GPU UTILIZATION", w)

        let devicePct   = stats?.deviceUtilization ?? 0
        let rendererPct = stats?.rendererUtilization ?? 0
        let tilerPct    = stats?.tilerUtilization ?? 0
        let hwCopyPct   = stats?.hardwareCopyUtilization ?? 0

        s += utilRow("  Device   ", pct: devicePct, barW: barW, w: w)
        s += sparkRow("           ", buf: history.device, sparkW: sparkW, w: w)
        s += utilRow("  Renderer ", pct: rendererPct, barW: barW, w: w)
        s += sparkRow("           ", buf: history.renderer, sparkW: sparkW, w: w)
        s += utilRow("  Tiler    ", pct: tilerPct, barW: barW, w: w)
        s += sparkRow("           ", buf: history.tiler, sparkW: sparkW, w: w)
        s += utilRow("  HW Copy  ", pct: hwCopyPct, barW: barW, w: w)

        s += "\(ANSI.brightCyan)" + divider(w) + ANSI.reset
        return s
    }

    private func memorySection(_ w: Int, stats: GPUPerformanceStats?, metal: MetalDeviceInfo?, history: History) -> String {
        let iw = w - 4
        let barW = max(20, iw - 55)
        let sparkW = max(10, iw - 60)

        var s = sectionTitle("GPU MEMORY", w)

        let inUse = stats?.inUseSystemMemory ?? 0
        let alloc = stats?.allocatedSystemMemory ?? 0
        let maxMem = metal?.recommendedMaxWorkingSetSize ?? 0
        let pct = maxMem > 0 ? Int(Double(inUse) / Double(maxMem) * 100) : 0

        let bar = drawProgressBar(value: pct, width: barW)
        let memStr = formatBytes(inUse)
        s += row(w, "  In Use     \(bar)  \(colorForPercent(pct))\(memStr)\(ANSI.reset)")

        let sparkline = drawSparkline(history.memory.values, width: sparkW)
        let peakStr = formatBytes(UInt64(history.memory.peak * 1_048_576))
        s += row(w, "             \(ANSI.dim)history:\(ANSI.reset) \(sparkline)  \(ANSI.dim)peak: \(peakStr)\(ANSI.reset)")

        let allocStr = formatBytes(alloc)
        let maxStr = formatBytes(maxMem)
        s += row(w, "  Allocated  \(ANSI.brightWhite)\(allocStr)\(ANSI.reset)  \(ANSI.dim)Max Working Set: \(maxStr)\(ANSI.reset)")

        if let rc = stats?.recoveryCount, rc > 0 {
            s += row(w, "  \(ANSI.brightRed)GPU Recoveries: \(rc)\(ANSI.reset)")
        }

        s += "\(ANSI.brightCyan)" + divider(w) + ANSI.reset
        return s
    }

    private func thermalSection(_ w: Int, thermal: ThermalInfo) -> String {
        var s = sectionTitle("THERMAL STATUS", w)

        let icon = thermalIcon(thermal.thermalPressure)
        let col  = thermalColor(thermal.thermalPressure)
        var line = "  Thermal Pressure: \(col)\(icon) \(thermal.thermalPressure.rawValue.uppercased())\(ANSI.reset)"

        if let temp = thermal.gpuTemperatureC {
            let tc = temp > 90 ? ANSI.brightRed : temp > 70 ? ANSI.yellow : ANSI.brightGreen
            line += "    GPU Temp: \(tc)\(String(format: "%.1f", temp))°C\(ANSI.reset)"
        }
        if let pw = thermal.gpuPowerW {
            line += "    Power: \(ANSI.brightWhite)\(String(format: "%.1f", pw))W\(ANSI.reset)"
        }

        s += row(w, line)
        s += "\(ANSI.brightCyan)" + divider(w) + ANSI.reset
        return s
    }

    private func processSection(_ w: Int, processes: [ProcessGPUInfo]) -> String {
        let iw = w - 4
        var s = sectionTitle("GPU PROCESSES (\(processes.count))", w)

        // Column header
        let nameW = max(20, iw - 48)
        let hdr = "\(ANSI.underline)\(ANSI.dim)"
            + padRight("  PID", to: 8)
            + padRight("PROCESS", to: nameW)
            + padLeft("GPU MEM", to: 12) + "  "
            + padLeft("GPU TIME", to: 12) + "  "
            + padRight("USAGE", to: 14)
            + "\(ANSI.reset)"
        s += row(w, hdr)

        if processes.isEmpty {
            s += row(w, "  \(ANSI.dim)No GPU processes detected (try running with sudo)\(ANSI.reset)")
        } else {
            let maxMem = processes.map(\.gpuMemoryBytes).max() ?? 1
            let show = min(processes.count, 15)

            for proc in processes.prefix(show) {
                let pid = padRight("  \(proc.pid)", to: 8)
                let nm  = padRight(proc.name, to: nameW)
                let mem = padLeft(formatBytes(proc.gpuMemoryBytes), to: 12)
                let tm  = padLeft(proc.gpuTimeFormatted, to: 12)
                let barPct = maxMem > 0 ? Int(Double(proc.gpuMemoryBytes) / Double(maxMem) * 100) : 0
                let mini = drawProgressBar(value: barPct, width: 10)

                let line = "\(ANSI.brightWhite)\(pid)\(ANSI.reset)\(nm)"
                    + "\(ANSI.brightCyan)\(mem)\(ANSI.reset)  "
                    + "\(ANSI.dim)\(tm)\(ANSI.reset)  \(mini)"
                s += row(w, line)
            }

            if processes.count > show {
                s += row(w, "  \(ANSI.dim)… and \(processes.count - show) more processes\(ANSI.reset)")
            }

            let totalMem = processes.reduce(UInt64(0)) { $0 + $1.gpuMemoryBytes }
            s += row(w, "  \(ANSI.bold)TOTAL GPU MEMORY:\(ANSI.reset) \(ANSI.brightCyan)\(formatBytes(totalMem))\(ANSI.reset) across \(ANSI.brightWhite)\(processes.count)\(ANSI.reset) processes")
        }

        s += "\(ANSI.brightCyan)" + boxBottom(w) + "\(ANSI.reset)\n"
        return s
    }

    private func footerLine(_ w: Int, sampleCount: Int, interval: TimeInterval) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss"
        let left  = " \(ANSI.dim)Updated: \(fmt.string(from: Date()))  Samples: \(sampleCount)\(ANSI.reset)"
        let right = "\(ANSI.dim)Ctrl+C to exit  |  Refresh: \(String(format: "%.1fs", interval))\(ANSI.reset) "
        let gap = max(0, w - visibleLength(left) - visibleLength(right))
        return left + String(repeating: " ", count: gap) + right + "\n"
    }

    // MARK: - Row Helpers

    /// A single content row inside the box.
    private func row(_ w: Int, _ content: String) -> String {
        let iw = w - 4
        let vis = visibleLength(content)
        let pad = max(0, iw - vis)
        return "\(ANSI.brightCyan)\(V)\(ANSI.reset)\(content)\(String(repeating: " ", count: pad)) \(ANSI.brightCyan)\(V)\(ANSI.reset)\n"
    }

    private func utilRow(_ label: String, pct: Int, barW: Int, w: Int) -> String {
        let bar = drawProgressBar(value: pct, width: barW)
        return row(w, "\(label)\(bar)  \(colorForPercent(pct))\(padLeft("\(pct)%", to: 5))\(ANSI.reset)")
    }

    private func sparkRow(_ label: String, buf: HistoryBuffer, sparkW: Int, w: Int) -> String {
        let spark = drawSparkline(buf.values, width: sparkW, maxValue: 100)
        let avg = String(format: "%.0f", buf.average)
        let pk  = String(format: "%.0f", buf.peak)
        return row(w, "\(label)\(ANSI.dim)history:\(ANSI.reset) \(spark)  \(ANSI.dim)avg:\(avg)% peak:\(pk)%\(ANSI.reset)")
    }

    private func sectionTitle(_ title: String, _ w: Int) -> String {
        let iw = w - 4
        let pad = max(0, iw - title.count - 1)
        return "\(ANSI.brightCyan)\(V)\(ANSI.reset) \(ANSI.bold)\(ANSI.brightWhite) \(title)\(ANSI.reset)\(String(repeating: " ", count: pad))\(ANSI.brightCyan)\(V)\(ANSI.reset)\n"
    }

    // MARK: - Box Drawing

    private func boxTop(_ w: Int) -> String    { "\(TL)\(String(repeating: H, count: w - 2))\(TR)" }
    private func boxBottom(_ w: Int) -> String  { "\(BL)\(String(repeating: H, count: w - 2))\(BR)" }
    private func divider(_ w: Int) -> String    { "\(TL2)\(String(repeating: H, count: w - 2))\(TR2)\n" }
}
