import Foundation
import GPUMonitorKit
#if canImport(Darwin)
import Darwin
#endif

// ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
//  macgpu-watch  —  Apple Silicon GPU Performance Monitor
// ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

// MARK: - Configuration

struct Config {
    var interval: TimeInterval = 1.0
    var json: Bool = false
    var once: Bool = false
    var showHeader: Bool = true
    var maxProcesses: Int = 15
    var historySize: Int = 60
}

func parseArgs() -> Config {
    var cfg = Config()
    let args = CommandLine.arguments
    var i = 1
    while i < args.count {
        switch args[i] {
        case "-i", "--interval":
            i += 1
            if i < args.count, let v = TimeInterval(args[i]) { cfg.interval = max(0.1, v) }
        case "-j", "--json":
            cfg.json = true
        case "-1", "--once":
            cfg.once = true
        case "-n", "--max-processes":
            i += 1
            if i < args.count, let v = Int(args[i]) { cfg.maxProcesses = max(1, v) }
        case "--no-header":
            cfg.showHeader = false
        case "-h", "--help":
            printUsage(); exit(0)
        case "-v", "--version":
            print("macgpu-watch 1.0.0"); exit(0)
        default:
            fputs("Unknown option: \(args[i])\n", stderr)
            printUsage(); exit(1)
        }
        i += 1
    }
    return cfg
}

func printUsage() {
    print("""
    \(ANSI.bold)macgpu-watch\(ANSI.reset) — Apple Silicon GPU Performance Monitor

    \(ANSI.bold)USAGE:\(ANSI.reset)
        macgpu-watch [OPTIONS]

    \(ANSI.bold)OPTIONS:\(ANSI.reset)
        -i, --interval <sec>     Refresh interval (default: 1.0)
        -j, --json               Output JSON (one object per sample)
        -1, --once               Single snapshot then exit
        -n, --max-processes <n>  Max processes to display (default: 15)
            --no-header          Hide the header banner
        -h, --help               Show this help
        -v, --version            Show version

    \(ANSI.bold)EXAMPLES:\(ANSI.reset)
        macgpu-watch                  # default monitoring
        macgpu-watch -i 0.5           # 500 ms refresh
        macgpu-watch -1 -j            # single JSON snapshot
        sudo macgpu-watch             # full process visibility

    \(ANSI.bold)NOTES:\(ANSI.reset)
        Reads IOKit AGXAccelerator performance counters and the Metal
        framework.  Supports M1 / M2 / M3 / M4 family chips.
    """)
}

// MARK: - JSON Output

func emitJSON(
    stats: GPUPerformanceStats?,
    metal: MetalDeviceInfo?,
    processes: [ProcessGPUInfo],
    thermal: ThermalInfo
) {
    var dict: [String: Any] = ["timestamp": ISO8601DateFormatter().string(from: Date())]

    if let s = stats {
        dict["gpu"] = [
            "utilization": [
                "device": s.deviceUtilization,
                "renderer": s.rendererUtilization,
                "tiler": s.tilerUtilization,
                "hardware_copy": s.hardwareCopyUtilization,
            ],
            "memory": [
                "in_use_bytes": s.inUseSystemMemory,
                "allocated_bytes": s.allocatedSystemMemory,
                "in_use_mb": s.inUseMemoryMB,
            ],
            "recovery_count": s.recoveryCount,
        ] as [String: Any]
    }

    if let m = metal {
        dict["metal"] = [
            "name": m.name,
            "unified_memory": m.hasUnifiedMemory,
            "gpu_cores": m.gpuCoreCount,
            "recommended_max_working_set_gb": m.maxWorkingSetGB,
            "supported_families": m.supportedFamilies,
        ] as [String: Any]
    }

    dict["thermal"] = [
        "pressure": thermal.thermalPressure.rawValue,
        "gpu_temperature_c": thermal.gpuTemperatureC as Any,
    ]

    dict["processes"] = processes.map { p in
        [
            "pid": Int(p.pid),
            "name": p.name,
            "gpu_memory_bytes": p.gpuMemoryBytes,
            "gpu_memory_mb": p.gpuMemoryMB,
        ] as [String: Any]
    }

    if let data = try? JSONSerialization.data(
        withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]
    ), let str = String(data: data, encoding: .utf8) {
        print(str)
    }
}

// MARK: - Signal Handling

private var running = true

func installSignalHandlers() {
    signal(SIGINT) { _ in
        running = false
        print(ANSI.showCursor + ANSI.reset)
        print("\n\(ANSI.brightCyan)macgpu-watch\(ANSI.reset): stopped.\n")
        exit(0)
    }
    signal(SIGTERM) { _ in
        running = false
        print(ANSI.showCursor + ANSI.reset)
        exit(0)
    }
    signal(SIGWINCH) { _ in
        // Next render will pick up the new size
    }
}

// MARK: - Entry Point

let cfg = parseArgs()

let gpuCollector    = GPUInfoCollector()
let thermalMonitor  = ThermalMonitor()
let renderer        = Renderer()

// Metal info is static — fetch once
let metalInfo = fetchMetalDeviceInfo()

var deviceHistory   = HistoryBuffer(capacity: cfg.historySize)
var rendererHistory = HistoryBuffer(capacity: cfg.historySize)
var tilerHistory    = HistoryBuffer(capacity: cfg.historySize)
var memoryHistory   = HistoryBuffer(capacity: cfg.historySize)
var sampleCount     = 0

func sample() {
    sampleCount += 1

    let stats     = gpuCollector.collectStats()
    let processes = gpuCollector.collectProcesses(maxCount: cfg.maxProcesses)
    let thermal   = thermalMonitor.read()

    deviceHistory.append(Double(stats?.deviceUtilization ?? 0))
    rendererHistory.append(Double(stats?.rendererUtilization ?? 0))
    tilerHistory.append(Double(stats?.tilerUtilization ?? 0))
    memoryHistory.append(stats?.inUseMemoryMB ?? 0)

    if cfg.json {
        emitJSON(stats: stats, metal: metalInfo, processes: processes, thermal: thermal)
    } else {
        let frame = renderer.render(
            stats: stats, metal: metalInfo,
            processes: processes, thermal: thermal,
            history: (deviceHistory, rendererHistory, tilerHistory, memoryHistory),
            sampleCount: sampleCount,
            interval: cfg.interval
        )
        print(frame, terminator: "")
        fflush(stdout)
    }
}

if cfg.once {
    sample()
} else {
    installSignalHandlers()
    print(ANSI.clearScreen, terminator: "")

    while running {
        sample()
        Thread.sleep(forTimeInterval: cfg.interval)
    }
}
