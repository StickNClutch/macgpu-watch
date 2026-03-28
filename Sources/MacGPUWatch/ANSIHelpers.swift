import Foundation

// MARK: - ANSI Terminal Helpers

enum ANSI {
    static let reset = "\u{1B}[0m"
    static let bold = "\u{1B}[1m"
    static let dim = "\u{1B}[2m"
    static let italic = "\u{1B}[3m"
    static let underline = "\u{1B}[4m"
    static let blink = "\u{1B}[5m"
    static let inverse = "\u{1B}[7m"
    static let strikethrough = "\u{1B}[9m"

    // Foreground colors
    static let black = "\u{1B}[30m"
    static let red = "\u{1B}[31m"
    static let green = "\u{1B}[32m"
    static let yellow = "\u{1B}[33m"
    static let blue = "\u{1B}[34m"
    static let magenta = "\u{1B}[35m"
    static let cyan = "\u{1B}[36m"
    static let white = "\u{1B}[37m"

    // Bright foreground
    static let brightBlack = "\u{1B}[90m"
    static let brightRed = "\u{1B}[91m"
    static let brightGreen = "\u{1B}[92m"
    static let brightYellow = "\u{1B}[93m"
    static let brightBlue = "\u{1B}[94m"
    static let brightMagenta = "\u{1B}[95m"
    static let brightCyan = "\u{1B}[96m"
    static let brightWhite = "\u{1B}[97m"

    // Background colors
    static let bgBlack = "\u{1B}[40m"
    static let bgRed = "\u{1B}[41m"
    static let bgGreen = "\u{1B}[42m"
    static let bgYellow = "\u{1B}[43m"
    static let bgBlue = "\u{1B}[44m"
    static let bgMagenta = "\u{1B}[45m"
    static let bgCyan = "\u{1B}[46m"
    static let bgWhite = "\u{1B}[47m"

    // Cursor control
    static let clearScreen = "\u{1B}[2J"
    static let clearLine = "\u{1B}[2K"
    static let cursorHome = "\u{1B}[H"
    static let hideCursor = "\u{1B}[?25l"
    static let showCursor = "\u{1B}[?25h"
    static let saveCursor = "\u{1B}7"
    static let restoreCursor = "\u{1B}8"

    static func moveTo(row: Int, col: Int) -> String {
        "\u{1B}[\(row);\(col)H"
    }

    static func moveUp(_ n: Int = 1) -> String { "\u{1B}[\(n)A" }
    static func moveDown(_ n: Int = 1) -> String { "\u{1B}[\(n)B" }
    static func moveRight(_ n: Int = 1) -> String { "\u{1B}[\(n)C" }
    static func moveLeft(_ n: Int = 1) -> String { "\u{1B}[\(n)D" }

    // 256-color support
    static func fg256(_ code: Int) -> String { "\u{1B}[38;5;\(code)m" }
    static func bg256(_ code: Int) -> String { "\u{1B}[48;5;\(code)m" }

    // True color (24-bit)
    static func fgRGB(_ r: Int, _ g: Int, _ b: Int) -> String { "\u{1B}[38;2;\(r);\(g);\(b)m" }
    static func bgRGB(_ r: Int, _ g: Int, _ b: Int) -> String { "\u{1B}[48;2;\(r);\(g);\(b)m" }

    // Get terminal size
    static var terminalSize: (rows: Int, cols: Int) {
        var w = winsize()
        if ioctl(STDOUT_FILENO, UInt(TIOCGWINSZ), &w) == 0 {
            return (Int(w.ws_row), Int(w.ws_col))
        }
        return (24, 80)
    }
}

// MARK: - Color Utilities

func colorForUtilization(_ pct: Int) -> String {
    switch pct {
    case 0..<20:   return ANSI.brightGreen
    case 20..<40:  return ANSI.green
    case 40..<60:  return ANSI.yellow
    case 60..<80:  return ANSI.brightYellow
    case 80..<95:  return ANSI.brightRed
    default:       return ANSI.red
    }
}

func colorForMemory(usedMB: Double, totalMB: Double) -> String {
    let pct = totalMB > 0 ? (usedMB / totalMB * 100) : 0
    return colorForUtilization(Int(pct))
}

// MARK: - Drawing Primitives

func drawProgressBar(value: Int, maxValue: Int = 100, width: Int = 30, filledColor: String = ANSI.green, emptyColor: String = ANSI.brightBlack) -> String {
    let clampedValue = max(0, min(value, maxValue))
    let filled = Int(Double(clampedValue) / Double(maxValue) * Double(width))
    let empty = width - filled

    let color = colorForUtilization(clampedValue)
    let filledBar = String(repeating: "█", count: filled)
    let emptyBar = String(repeating: "░", count: empty)

    return "\(color)\(filledBar)\(emptyColor)\(emptyBar)\(ANSI.reset)"
}

func drawSparkline(_ values: [Double], width: Int = 40, maxValue: Double? = nil) -> String {
    let sparkChars: [Character] = ["▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"]
    guard !values.isEmpty else { return String(repeating: " ", count: width) }

    let displayValues: [Double]
    if values.count > width {
        displayValues = Array(values.suffix(width))
    } else {
        displayValues = values
    }

    let max = maxValue ?? (displayValues.max() ?? 1)
    let effectiveMax = max > 0 ? max : 1.0

    var result = ""
    for val in displayValues {
        let normalized = min(val / effectiveMax, 1.0)
        let idx = Int(normalized * Double(sparkChars.count - 1))
        let clampedIdx = max(0, min(idx, sparkChars.count - 1))

        let color: String
        let pct = Int(normalized * 100)
        switch pct {
        case 0..<30:   color = ANSI.brightGreen
        case 30..<60:  color = ANSI.yellow
        case 60..<85:  color = ANSI.brightYellow
        default:       color = ANSI.brightRed
        }

        result += "\(color)\(sparkChars[clampedIdx])\(ANSI.reset)"
    }

    // Pad remaining width
    if displayValues.count < width {
        result += String(repeating: " ", count: width - displayValues.count)
    }

    return result
}

func formatBytes(_ bytes: UInt64) -> String {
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

func padRight(_ str: String, to length: Int) -> String {
    if str.count >= length { return String(str.prefix(length)) }
    return str + String(repeating: " ", count: length - str.count)
}

func padLeft(_ str: String, to length: Int) -> String {
    if str.count >= length { return String(str.prefix(length)) }
    return String(repeating: " ", count: length - str.count) + str
}

func centerText(_ str: String, width: Int) -> String {
    if str.count >= width { return String(str.prefix(width)) }
    let left = (width - str.count) / 2
    let right = width - str.count - left
    return String(repeating: " ", count: left) + str + String(repeating: " ", count: right)
}
