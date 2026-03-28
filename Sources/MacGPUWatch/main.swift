import Foundation
#if canImport(Darwin)
import Darwin
#endif

// MARK: - macgpu-watch: M4 GPU Performance Monitor

// ─── Argument Parsing ─────────────────────────────────────────────

struct Config {
    var refreshInterval: TimeInterval = 1.0
    var jsonOutput: Bool = false
    var showHeader: Bool = true
    var maxProcesses: Int = 15
    var historyLength: Int = 60
    var singleShot: Bool = false
}

func parseArgs() -> Config {
    var config = Config()
    let args = CommandLine.arguments

    var i = 1
    while i < args.count {
        switch args[i] {
        case "-i", "--interval":
            i += 1
            if i < args.count, let val = TimeInterval(args[i]) {
                config.refreshInterval = max(0.1, val)
            }
        case "-j", "--json":
            config.jsonOutput = true
        case "-1", "--once":
            config.singleShot = true
        case "-n", "--max-processes":
            i += 1
            if i < args.count, let val = Int(args[i]) {
                config.maxProcesses = val
            }
        case "--no-header":
            config.showHeader = false
        case "-h", "--help":
            printUsage()
            exit(0)
        case "-v", "--version":
            print("macgpu-watch v1.0.0")
            exit(0)
        default:
            fputs("Unknown option: \(args[i])\n", stderr)
            printUsage()
            exit(1)
        }
        i += 1
    }
    return config
}

func printUsage() {
    let usage = """
    \(ANSI.bold)macgpu-watch\(ANSI.reset) - M4 GPU Performance Monitor

    \(ANSI.bold)USAGE:\(ANSI.reset)
        macgpu-watch [OPTIONS]

    \(ANSI.bold)OPTIONS:\(ANSI.reset)
        -i, --interval <sec>     Refresh interval in seconds (default: 1.0)
        -j, --json               Output in JSON format
        -1, --once               Run once and exit (snapshot mode)
        -n, --max-processes <n>  Max number of processes to show (default: 15)
            --no-header          Hide the header banner
        -h, --help               Show this help message
        -v, --version            Show version

    \(ANSI.bold)DESCRIPTION:\(ANSI.reset)
        Monitors Apple M4 GPU utilization, memory usage, thermal status,
        and per-process GPU resource consumption in real-time.

        The monitor reads data from IOKit's AGXAccelerator driver and
        Metal framework to provide comprehensive GPU insights.

    \(ANSI.bold)NOTES:\(ANSI.reset)
        - Run with sudo for full per-process GPU visibility
        - Best viewed in a terminal with 120+ column width
        - Supports Apple Silicon Macs (M1/M2/M3/M4 family)

    \(ANSI.bold)EXAMPLES:\(ANSI.reset)
        macgpu-watch                  # Default monitoring
        macgpu-watch -i 0.5           # 500ms refresh rate
        macgpu-watch -1 -j            # Single JSON snapshot
        sudo macgpu-watch             # Full process visibility
    """
    print(usage)
}

// ─── JSON Output ──────────────────────────────────────────────────

func outputJSON(
    gpuStats: GPUPerformanceStats?,
    metalInfo: MetalDeviceDetails?,
    processes: [ProcessGPUInfo],
    thermal: ThermalInfo
) {
    var dict: [String: Any] = [:]
    dict["timestamp"] = ISO8601DateFormatter().string(from: Date())

    if let stats = gpuStats {
        dict["gpu"] = [
            "name": stats.gpuName,
            "cores": stats.gpuCoreCount,
            "utilization": [
                "device": stats.deviceUtilization,
                "renderer": stats.rendererUtilization,
                "tiler": stats.tilerUtilization,
                "hardware_copy": stats.hardwareCopyUtilization,
            ],
            "memory": [
                "in_use_bytes": stats.inUseSystemMemory,
                "allocated_bytes": stats.allocatedSystemMemory,
                "in_use_mb": stats.inUseSystemMemoryMB,
                "allocated_mb": stats.allocatedSystemMemoryMB,
            ],
            "recovery_count": stats.recoveryCount,
        ] as [String: Any]
    }

    if let metal = metalInfo {
        dict["metal"] = [
            "name": metal.name,
            "unified_memory": metal.hasUnifiedMemory,
            "recommended_max_working_set_bytes": metal.recommendedMaxWorkingSetSize,
            "recommended_max_working_set_gb": metal.recommendedMaxWorkingSetSizeGB,
            "max_buffer_length_gb": metal.maxBufferLengthGB,
            "supported_families": metal.supportedGPUFamilies,
        ] as [String: Any]
    }

    dict["thermal"] = [
        "pressure": thermal.thermalPressure,
        "gpu_temperature_c": thermal.gpuTemperatureC as Any,
        "gpu_power_w": thermal.gpuPowerW as Any,
    ]

    dict["processes"] = processes.map { proc in
        [
            "pid": Int(proc.pid),
            "name": proc.name,
            "gpu_memory_bytes": Int(proc.gpuMemoryBytes),
            "gpu_memory_mb": proc.gpuMemoryMB,
        ] as [String: Any]
    }

    if let jsonData = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]),
       let jsonStr = String(data: jsonData, encoding: .utf8) {
        print(jsonStr)
    }
}

// ─── Signal Handling ──────────────────────────────────────────────

var keepRunning = true

func setupSignalHandlers() {
    signal(SIGINT) { _ in
        keepRunning = false
        // Restore terminal
        print(ANSI.showCursor, terminator: "")
        print(ANSI.reset, terminator: "")
        print("\n\(ANSI.brightCyan)macgpu-watch\(ANSI.reset): Monitoring stopped.\n")
        exit(0)
    }
    signal(SIGTERM) { _ in
        keepRunning = false
        print(ANSI.showCursor, terminator: "")
        print(ANSI.reset, terminator: "")
        exit(0)
    }
    signal(SIGWINCH) { _ in
        // Terminal resized - will be handled on next render
    }
}

// ─── Main Loop ────────────────────────────────────────────────────

func main() {
    let config = parseArgs()

    let gpuCollector = GPUInfoCollector()
    let thermalMonitor = ThermalMonitor()
    let renderer = Renderer()

    // Fetch Metal info once (static info)
    let metalInfo = fetchMetalDeviceInfo()

    // History buffers
    var deviceHistory = HistoryBuffer(capacity: config.historyLength)
    var rendererHistory = HistoryBuffer(capacity: config.historyLength)
    var tilerHistory = HistoryBuffer(capacity: config.historyLength)
    var memoryHistory = HistoryBuffer(capacity: config.historyLength)

    var refreshCount = 0

    if config.singleShot {
        // Single snapshot mode
        let gpuStats = gpuCollector.fetchGPUStats()
        let processes = gpuCollector.fetchProcessGPUUsage()
        let thermal = thermalMonitor.fetchThermalInfo()

        if config.jsonOutput {
            outputJSON(gpuStats: gpuStats, metalInfo: metalInfo, processes: processes, thermal: thermal)
        } else {
            deviceHistory.append(Double(gpuStats?.deviceUtilization ?? 0))
            rendererHistory.append(Double(gpuStats?.rendererUtilization ?? 0))
            tilerHistory.append(Double(gpuStats?.tilerUtilization ?? 0))
            memoryHistory.append(gpuStats?.inUseSystemMemoryMB ?? 0)

            let frame = renderer.render(
                gpuStats: gpuStats, metalInfo: metalInfo,
                processes: processes, thermal: thermal,
                history: (deviceHistory, rendererHistory, tilerHistory, memoryHistory),
                refreshCount: 1
            )
            print(frame)
        }
        return
    }

    // Interactive mode
    setupSignalHandlers()

    // Clear screen initially
    print(ANSI.clearScreen, terminator: "")

    while keepRunning {
        refreshCount += 1

        let gpuStats = gpuCollector.fetchGPUStats()
        let processes = gpuCollector.fetchProcessGPUUsage()
        let thermal = thermalMonitor.fetchThermalInfo()

        // Update history
        deviceHistory.append(Double(gpuStats?.deviceUtilization ?? 0))
        rendererHistory.append(Double(gpuStats?.rendererUtilization ?? 0))
        tilerHistory.append(Double(gpuStats?.tilerUtilization ?? 0))
        memoryHistory.append(gpuStats?.inUseSystemMemoryMB ?? 0)

        if config.jsonOutput {
            outputJSON(gpuStats: gpuStats, metalInfo: metalInfo, processes: processes, thermal: thermal)
        } else {
            let frame = renderer.render(
                gpuStats: gpuStats, metalInfo: metalInfo,
                processes: processes, thermal: thermal,
                history: (deviceHistory, rendererHistory, tilerHistory, memoryHistory),
                refreshCount: refreshCount
            )
            print(frame, terminator: "")
            fflush(stdout)
        }

        Thread.sleep(forTimeInterval: config.refreshInterval)
    }
}

main()
