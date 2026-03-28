# macgpu-watch

A real-time GPU performance monitor for Apple Silicon Macs (M1/M2/M3/M4), built in Swift.

![macOS](https://img.shields.io/badge/macOS-14.0+-blue)
![Swift](https://img.shields.io/badge/Swift-5.9+-orange)
![License](https://img.shields.io/badge/license-MIT-green)

## Features

### Native macOS GUI App (SwiftUI)
- **Full windowed application** with live-updating dashboard
- **Interactive charts** with gradient area fills for device, renderer, tiler, and memory history
- **Ring gauge** for memory usage percentage
- **Sortable process table** (by GPU memory, name, or PID) with per-process memory bars
- **Menu bar extra** showing quick GPU stats at a glance with top processes
- **Settings panel** with refresh interval presets and sort preferences
- **Thermal status** with SF Symbols icons and color coding
- **Pause/resume** monitoring with a single click
- **Dark mode** support with native macOS styling

### CLI Tool
- **Real-time GPU utilization** - Device, Renderer, Tiler, and Hardware Copy pipelines
- **Per-process GPU tracking** - See which apps are using GPU resources and how much memory each consumes
- **Memory monitoring** - In-use, allocated, and max working set with historical sparklines
- **Thermal monitoring** - System thermal pressure state and GPU temperature (when available)
- **Rich terminal UI** - Color-coded progress bars, sparkline history charts, box-drawn panels
- **JSON output mode** - Machine-readable output for scripting and integration
- **Snapshot mode** - Single-shot capture for logging or automation

## Screenshot

```
╭──────────────────────────────────────────────────────────────────────────╮
│              macgpu-watch                                                │
│         M4 GPU Performance Monitor                                      │
├──────────────────────────────────────────────────────────────────────────┤
│  GPU DEVICE INFO                                                        │
│  Device: Apple M4 Pro GPU  20-core                                      │
│  Architecture: Apple Silicon (Unified Memory)                           │
│  Metal Support: Metal 3, Apple Family 9                                 │
├──────────────────────────────────────────────────────────────────────────┤
│  GPU UTILIZATION                                                        │
│  Device    ████████░░░░░░░░░░░░░░░░░░░░░░   27%                        │
│            history: ▁▂▃▄▃▂▃▅▆▅▃▂  avg:24% peak:61%                     │
│  Renderer  ██████░░░░░░░░░░░░░░░░░░░░░░░░   19%                        │
│  Tiler     ████░░░░░░░░░░░░░░░░░░░░░░░░░░   12%                        │
├──────────────────────────────────────────────────────────────────────────┤
│  GPU PROCESSES (5)                                                      │
│  PID     PROCESS              GPU MEM     GPU TIME   USAGE              │
│  1234    WindowServer        128.5 MB       2.1s     ██████████         │
│  5678    Safari               45.2 MB     312.5ms    ████               │
│  TOTAL GPU MEMORY: 210.3 MB across 5 processes                         │
╰──────────────────────────────────────────────────────────────────────────╯
```

## Building

```bash
# Build everything
swift build -c release

# CLI only
swift build -c release --product MacGPUWatch

# GUI app only
swift build -c release --product MacGPUWatchApp
```

## Usage

### GUI App
```bash
# Launch the GUI
swift run MacGPUWatchApp

# Or use the built binary
.build/release/MacGPUWatchApp
```

The GUI app features:
- A main dashboard window with all GPU stats, charts, and process table
- A menu bar icon for quick glance at GPU status
- Settings (Cmd+,) for refresh interval and display preferences

### CLI Tool
```bash
# Default monitoring (1s refresh)
swift run MacGPUWatch

# Or use the built binary
.build/release/MacGPUWatch

# Faster refresh rate
macgpu-watch -i 0.5

# Single snapshot in JSON
macgpu-watch -1 -j

# Full per-process visibility (recommended)
sudo macgpu-watch

# Limit to top 5 processes
macgpu-watch -n 5
```

## Options

| Flag | Description |
|------|-------------|
| `-i, --interval <sec>` | Refresh interval in seconds (default: 1.0) |
| `-j, --json` | Output in JSON format |
| `-1, --once` | Run once and exit (snapshot mode) |
| `-n, --max-processes <n>` | Max processes to display (default: 15) |
| `--no-header` | Hide the header banner |
| `-h, --help` | Show help |
| `-v, --version` | Show version |

## How It Works

macgpu-watch reads GPU telemetry from multiple sources:

1. **IOKit AGXAccelerator** - The Apple GPU kernel driver exposes performance counters including utilization percentages, memory allocation stats, per-client (process) GPU memory usage, and recovery counts.

2. **Metal Framework** - Provides device capabilities like recommended max working set size, supported GPU families, and buffer limits.

3. **system_profiler** - Used to detect GPU model name, core count, and Metal family support.

4. **ProcessInfo** - Reads the system thermal pressure state.

### Apple Silicon Unified Memory

On M4 Macs, the GPU shares a unified memory pool with the CPU. The "recommended max working set" is typically ~75% of total system RAM. The monitor shows how much of this shared pool is actively used by GPU workloads.

## Requirements

- macOS 14.0+ (Sonoma or later)
- Apple Silicon Mac (M1, M2, M3, or M4 family)
- Swift 5.9+

## License

MIT
