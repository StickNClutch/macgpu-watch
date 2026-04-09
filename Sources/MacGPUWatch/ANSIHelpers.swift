import Foundation
import GPUMonitorKit

// MARK: - ANSI Escape Codes

enum ANSI {
    // Style
    static let reset         = "\u{1B}[0m"
    static let bold          = "\u{1B}[1m"
    static let dim           = "\u{1B}[2m"
    static let underline     = "\u{1B}[4m"
    static let inverse       = "\u{1B}[7m"

    // Standard foreground
    static let red           = "\u{1B}[31m"
    static let green         = "\u{1B}[32m"
    static let yellow        = "\u{1B}[33m"
    static let blue          = "\u{1B}[34m"
    static let magenta       = "\u{1B}[35m"
    static let cyan          = "\u{1B}[36m"
    static let white         = "\u{1B}[37m"

    // Bright foreground
    static let brightBlack   = "\u{1B}[90m"
    static let brightRed     = "\u{1B}[91m"
    static let brightGreen   = "\u{1B}[92m"
    static let brightYellow  = "\u{1B}[93m"
    static let brightBlue    = "\u{1B}[94m"
    static let brightMagenta = "\u{1B}[95m"
    static let brightCyan    = "\u{1B}[96m"
    static let brightWhite   = "\u{1B}[97m"

    // Background
    static let bgBlue        = "\u{1B}[44m"

    // Cursor / screen
    static let clearScreen   = "\u{1B}[2J"
    static let clearLine     = "\u{1B}[2K"
    static let cursorHome    = "\u{1B}[H"
    static let hideCursor    = "\u{1B}[?25l"
    static let showCursor    = "\u{1B}[?25h"

    // 24-bit colour
    static func fgRGB(_ r: Int, _ g: Int, _ b: Int) -> String { "\u{1B}[38;2;\(r);\(g);\(b)m" }

    /// Terminal dimensions (rows, cols).
    static var terminalSize: (rows: Int, cols: Int) {
        var w = winsize()
        if ioctl(STDOUT_FILENO, UInt(TIOCGWINSZ), &w) == 0 {
            return (Int(w.ws_row), Int(w.ws_col))
        }
        return (24, 80)
    }
}

// MARK: - Colour Helpers

/// Pick a colour ramp based on utilization percentage.
func colorForPercent(_ pct: Int) -> String {
    switch pct {
    case 0..<20:  return ANSI.brightGreen
    case 20..<40: return ANSI.green
    case 40..<60: return ANSI.yellow
    case 60..<80: return ANSI.brightYellow
    case 80..<95: return ANSI.brightRed
    default:      return ANSI.red
    }
}

func thermalColor(_ p: ThermalInfo.ThermalPressure) -> String {
    switch p {
    case .nominal:  return ANSI.brightGreen
    case .fair:     return ANSI.yellow
    case .serious:  return ANSI.brightYellow
    case .critical: return ANSI.brightRed
    case .unknown:  return ANSI.white
    }
}

func thermalIcon(_ p: ThermalInfo.ThermalPressure) -> String {
    switch p {
    case .nominal:  return "●"
    case .fair:     return "◐"
    case .serious:  return "◕"
    case .critical: return "⊘"
    case .unknown:  return "○"
    }
}

// MARK: - Drawing Primitives

/// Render a horizontal bar.  `value` is in 0…`maxValue`.
func drawProgressBar(value: Int, maxValue: Int = 100, width: Int = 30) -> String {
    let clamped = max(0, min(value, maxValue))
    let filled  = Int(Double(clamped) / Double(maxValue) * Double(width))
    let empty   = width - filled
    let color   = colorForPercent(clamped * 100 / max(maxValue, 1))

    return "\(color)\(String(repeating: "█", count: filled))"
         + "\(ANSI.brightBlack)\(String(repeating: "░", count: empty))\(ANSI.reset)"
}

/// Render a sparkline from historical values.
func drawSparkline(_ values: [Double], width: Int = 40, maxValue: Double? = nil) -> String {
    let chars: [Character] = ["▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"]
    guard !values.isEmpty else { return String(repeating: " ", count: width) }

    let display = values.count > width ? Array(values.suffix(width)) : values
    let ceiling = maxValue ?? display.max() ?? 1
    let eff = ceiling > 0 ? ceiling : 1

    var out = ""
    for v in display {
        let norm = min(v / eff, 1.0)
        let idx  = Int(norm * Double(chars.count - 1))
        let ci   = max(0, min(idx, chars.count - 1))
        let pct  = Int(norm * 100)
        let col: String
        switch pct {
        case 0..<30:  col = ANSI.brightGreen
        case 30..<60: col = ANSI.yellow
        case 60..<85: col = ANSI.brightYellow
        default:      col = ANSI.brightRed
        }
        out += "\(col)\(chars[ci])\(ANSI.reset)"
    }

    if display.count < width {
        out += String(repeating: " ", count: width - display.count)
    }
    return out
}

// MARK: - Text Helpers

/// Visible length after stripping ANSI escape sequences.
func visibleLength(_ s: String) -> Int {
    s.replacingOccurrences(of: "\u{1B}\\[[0-9;]*[A-Za-z]", with: "", options: .regularExpression).count
}

func padRight(_ s: String, to w: Int) -> String {
    let vis = visibleLength(s)
    if vis >= w { return s }
    return s + String(repeating: " ", count: w - vis)
}

func padLeft(_ s: String, to w: Int) -> String {
    let vis = visibleLength(s)
    if vis >= w { return s }
    return String(repeating: " ", count: w - vis) + s
}

func centerText(_ s: String, width w: Int) -> String {
    let vis = visibleLength(s)
    if vis >= w { return s }
    let left = (w - vis) / 2
    let right = w - vis - left
    return String(repeating: " ", count: left) + s + String(repeating: " ", count: right)
}
