import SwiftUI
import GPUMonitorKit

struct ContentView: View {
    @ObservedObject var viewModel: GPUMonitorViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Header
                HeaderView(viewModel: viewModel)

                // GPU Info Card
                DeviceInfoCard(viewModel: viewModel)

                // Utilization Section
                HStack(spacing: 16) {
                    UtilizationCard(viewModel: viewModel)
                    MemoryCard(viewModel: viewModel)
                }

                // Charts
                ChartsCard(viewModel: viewModel)

                // Thermal
                ThermalCard(viewModel: viewModel)

                // Process Table
                ProcessTableCard(viewModel: viewModel)

                // Footer
                FooterView(viewModel: viewModel)
            }
            .padding(20)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

// MARK: - Header

struct HeaderView: View {
    @ObservedObject var viewModel: GPUMonitorViewModel

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("macgpu-watch")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                Text("M4 GPU Performance Monitor")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 12) {
                // Status indicator
                HStack(spacing: 6) {
                    Circle()
                        .fill(viewModel.isRunning ? Color.green : Color.red)
                        .frame(width: 8, height: 8)
                    Text(viewModel.isRunning ? "Live" : "Paused")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Button(action: {
                    if viewModel.isRunning {
                        viewModel.stop()
                    } else {
                        viewModel.start()
                    }
                }) {
                    Image(systemName: viewModel.isRunning ? "pause.fill" : "play.fill")
                        .font(.title3)
                }
                .buttonStyle(.bordered)
                .tint(viewModel.isRunning ? .orange : .green)
            }
        }
        .padding(.bottom, 4)
    }
}

// MARK: - Device Info Card

struct DeviceInfoCard: View {
    @ObservedObject var viewModel: GPUMonitorViewModel

    var body: some View {
        CardContainer(title: "GPU Device", icon: "cpu") {
            HStack(spacing: 30) {
                InfoItem(
                    label: "Device",
                    value: viewModel.gpuStats?.gpuName ?? viewModel.metalInfo?.name ?? "Detecting..."
                )
                InfoItem(
                    label: "Cores",
                    value: "\(viewModel.gpuStats?.gpuCoreCount ?? 0)"
                )
                InfoItem(
                    label: "Architecture",
                    value: viewModel.metalInfo?.hasUnifiedMemory == true ? "Unified Memory" : "Apple Silicon"
                )
                InfoItem(
                    label: "Metal",
                    value: viewModel.metalInfo?.supportedGPUFamilies.first ?? "Metal 3"
                )
                InfoItem(
                    label: "Max Working Set",
                    value: String(format: "%.1f GB", viewModel.metalInfo?.recommendedMaxWorkingSetSizeGB ?? 0)
                )

                Spacer()
            }
            .padding(.vertical, 4)
        }
    }
}

struct InfoItem: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.body, design: .rounded, weight: .semibold))
        }
    }
}

// MARK: - Utilization Card

struct UtilizationCard: View {
    @ObservedObject var viewModel: GPUMonitorViewModel

    var body: some View {
        CardContainer(title: "GPU Utilization", icon: "chart.bar.fill") {
            VStack(spacing: 14) {
                UtilizationBar(
                    label: "Device",
                    value: viewModel.gpuStats?.deviceUtilization ?? 0
                )
                UtilizationBar(
                    label: "Renderer",
                    value: viewModel.gpuStats?.rendererUtilization ?? 0
                )
                UtilizationBar(
                    label: "Tiler",
                    value: viewModel.gpuStats?.tilerUtilization ?? 0
                )
                UtilizationBar(
                    label: "HW Copy",
                    value: viewModel.gpuStats?.hardwareCopyUtilization ?? 0
                )
            }
        }
    }
}

struct UtilizationBar: View {
    let label: String
    let value: Int

    var color: Color {
        switch value {
        case 0..<20:   return .green
        case 20..<40:  return .mint
        case 40..<60:  return .yellow
        case 60..<80:  return .orange
        default:        return .red
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 65, alignment: .leading)
                Spacer()
                Text("\(value)%")
                    .font(.system(.caption, design: .monospaced, weight: .bold))
                    .foregroundStyle(color)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.gray.opacity(0.15))
                        .frame(height: 10)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(
                            LinearGradient(
                                colors: [color.opacity(0.7), color],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(0, geo.size.width * CGFloat(value) / 100.0), height: 10)
                        .animation(.easeInOut(duration: 0.3), value: value)
                }
            }
            .frame(height: 10)
        }
    }
}

// MARK: - Memory Card

struct MemoryCard: View {
    @ObservedObject var viewModel: GPUMonitorViewModel

    var memoryPercent: Double {
        guard let max = viewModel.metalInfo?.recommendedMaxWorkingSetSize, max > 0,
              let used = viewModel.gpuStats?.inUseSystemMemory else { return 0 }
        return Double(used) / Double(max) * 100
    }

    var body: some View {
        CardContainer(title: "GPU Memory", icon: "memorychip") {
            VStack(spacing: 16) {
                // Ring gauge
                ZStack {
                    Circle()
                        .stroke(Color.gray.opacity(0.15), lineWidth: 12)
                    Circle()
                        .trim(from: 0, to: min(memoryPercent / 100, 1.0))
                        .stroke(
                            AngularGradient(
                                colors: [.blue, .cyan, .green, .yellow, .orange, .red],
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: 12, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut(duration: 0.5), value: memoryPercent)

                    VStack(spacing: 2) {
                        Text(String(format: "%.0f%%", memoryPercent))
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                        Text("Used")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 100, height: 100)

                VStack(spacing: 8) {
                    MemoryRow(
                        label: "In Use",
                        value: formatBytes(viewModel.gpuStats?.inUseSystemMemory ?? 0),
                        color: .blue
                    )
                    MemoryRow(
                        label: "Allocated",
                        value: formatBytes(viewModel.gpuStats?.allocatedSystemMemory ?? 0),
                        color: .purple
                    )
                    MemoryRow(
                        label: "Max Working Set",
                        value: formatBytes(viewModel.metalInfo?.recommendedMaxWorkingSetSize ?? 0),
                        color: .gray
                    )

                    if let recoveries = viewModel.gpuStats?.recoveryCount, recoveries > 0 {
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                                .font(.caption)
                            Text("GPU Recoveries: \(recoveries)")
                                .font(.caption)
                                .foregroundStyle(.red)
                            Spacer()
                        }
                    }
                }
            }
        }
    }
}

struct MemoryRow: View {
    let label: String
    let value: String
    let color: Color

    var body: some View {
        HStack {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(.caption, design: .monospaced, weight: .semibold))
        }
    }
}

// MARK: - Charts Card

struct ChartsCard: View {
    @ObservedObject var viewModel: GPUMonitorViewModel

    var body: some View {
        CardContainer(title: "History", icon: "chart.xyaxis.line") {
            VStack(spacing: 16) {
                HStack(spacing: 16) {
                    MiniChart(
                        title: "Device",
                        data: viewModel.deviceHistory,
                        maxValue: 100,
                        color: .blue,
                        unit: "%"
                    )
                    MiniChart(
                        title: "Renderer",
                        data: viewModel.rendererHistory,
                        maxValue: 100,
                        color: .green,
                        unit: "%"
                    )
                }
                HStack(spacing: 16) {
                    MiniChart(
                        title: "Tiler",
                        data: viewModel.tilerHistory,
                        maxValue: 100,
                        color: .orange,
                        unit: "%"
                    )
                    MiniChart(
                        title: "Memory",
                        data: viewModel.memoryHistory,
                        maxValue: nil,
                        color: .purple,
                        unit: " MB"
                    )
                }
            }
        }
    }
}

struct MiniChart: View {
    let title: String
    let data: [DataPoint]
    let maxValue: Double?
    let color: Color
    let unit: String

    private var effectiveMax: Double {
        if let m = maxValue { return m }
        return max(data.map(\.value).max() ?? 1, 1)
    }

    private var currentValue: Double {
        data.last?.value ?? 0
    }

    private var avgValue: Double {
        guard !data.isEmpty else { return 0 }
        return data.map(\.value).reduce(0, +) / Double(data.count)
    }

    private var peakValue: Double {
        data.map(\.value).max() ?? 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "%.0f\(unit)", currentValue))
                    .font(.system(.caption, design: .monospaced, weight: .bold))
                    .foregroundStyle(color)
            }

            // Chart area
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height

                ZStack(alignment: .bottom) {
                    // Grid lines
                    ForEach([0.25, 0.5, 0.75], id: \.self) { frac in
                        Path { p in
                            let y = h * (1 - frac)
                            p.move(to: CGPoint(x: 0, y: y))
                            p.addLine(to: CGPoint(x: w, y: y))
                        }
                        .stroke(Color.gray.opacity(0.1), lineWidth: 0.5)
                    }

                    // Area fill
                    if data.count > 1 {
                        Path { path in
                            let stepX = w / CGFloat(max(data.count - 1, 1))
                            path.move(to: CGPoint(x: 0, y: h))
                            for (i, pt) in data.enumerated() {
                                let x = CGFloat(i) * stepX
                                let y = h - (CGFloat(pt.value / effectiveMax) * h)
                                path.addLine(to: CGPoint(x: x, y: max(0, min(y, h))))
                            }
                            path.addLine(to: CGPoint(x: CGFloat(data.count - 1) * stepX, y: h))
                            path.closeSubpath()
                        }
                        .fill(
                            LinearGradient(
                                colors: [color.opacity(0.3), color.opacity(0.05)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        // Line
                        Path { path in
                            let stepX = w / CGFloat(max(data.count - 1, 1))
                            for (i, pt) in data.enumerated() {
                                let x = CGFloat(i) * stepX
                                let y = h - (CGFloat(pt.value / effectiveMax) * h)
                                if i == 0 {
                                    path.move(to: CGPoint(x: x, y: max(0, min(y, h))))
                                } else {
                                    path.addLine(to: CGPoint(x: x, y: max(0, min(y, h))))
                                }
                            }
                        }
                        .stroke(color, lineWidth: 1.5)
                    }
                }
            }
            .frame(height: 60)
            .clipShape(RoundedRectangle(cornerRadius: 4))

            // Stats
            HStack {
                Text("avg: \(String(format: "%.0f", avgValue))\(unit)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("peak: \(String(format: "%.0f", peakValue))\(unit)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(Color.gray.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Thermal Card

struct ThermalCard: View {
    @ObservedObject var viewModel: GPUMonitorViewModel

    var pressureColor: Color {
        switch viewModel.thermal.thermalPressure.lowercased() {
        case "nominal":  return .green
        case "fair":     return .yellow
        case "serious":  return .orange
        case "critical": return .red
        default:         return .gray
        }
    }

    var pressureIcon: String {
        switch viewModel.thermal.thermalPressure.lowercased() {
        case "nominal":  return "thermometer.low"
        case "fair":     return "thermometer.medium"
        case "serious":  return "thermometer.high"
        case "critical": return "thermometer.sun.fill"
        default:         return "thermometer"
        }
    }

    var body: some View {
        CardContainer(title: "Thermal Status", icon: "thermometer") {
            HStack(spacing: 30) {
                HStack(spacing: 8) {
                    Image(systemName: pressureIcon)
                        .font(.title2)
                        .foregroundStyle(pressureColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Thermal Pressure")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(viewModel.thermal.thermalPressure.uppercased())
                            .font(.system(.body, design: .rounded, weight: .bold))
                            .foregroundStyle(pressureColor)
                    }
                }

                if let temp = viewModel.thermal.gpuTemperatureC {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("GPU Temperature")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(String(format: "%.1f\u{00B0}C", temp))
                            .font(.system(.body, design: .monospaced, weight: .semibold))
                            .foregroundStyle(temp > 90 ? .red : temp > 70 ? .orange : .green)
                    }
                }

                if let power = viewModel.thermal.gpuPowerW {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("GPU Power")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(String(format: "%.1fW", power))
                            .font(.system(.body, design: .monospaced, weight: .semibold))
                    }
                }

                Spacer()
            }
            .padding(.vertical, 4)
        }
    }
}

// MARK: - Process Table Card

struct ProcessTableCard: View {
    @ObservedObject var viewModel: GPUMonitorViewModel

    var body: some View {
        CardContainer(
            title: "GPU Processes (\(viewModel.processes.count))",
            icon: "list.bullet.rectangle"
        ) {
            VStack(spacing: 0) {
                // Sort picker
                HStack {
                    Picker("Sort by", selection: $viewModel.sortOrder) {
                        ForEach(GPUMonitorViewModel.ProcessSortOrder.allCases, id: \.self) { order in
                            Text(order.rawValue).tag(order)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 280)

                    Spacer()

                    Text("Total: \(formatBytes(viewModel.totalGPUMemory))")
                        .font(.system(.caption, design: .monospaced, weight: .bold))
                        .foregroundStyle(.blue)
                }
                .padding(.bottom, 10)

                // Table header
                HStack(spacing: 0) {
                    Text("PID")
                        .frame(width: 70, alignment: .leading)
                    Text("Process")
                        .frame(minWidth: 200, alignment: .leading)
                    Spacer()
                    Text("GPU Memory")
                        .frame(width: 120, alignment: .trailing)
                    Text("GPU Time")
                        .frame(width: 100, alignment: .trailing)
                    Text("")
                        .frame(width: 120, alignment: .trailing)
                }
                .font(.system(.caption, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.vertical, 6)
                .padding(.horizontal, 8)
                .background(Color.gray.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 4))

                if viewModel.sortedProcesses.isEmpty {
                    HStack {
                        Spacer()
                        VStack(spacing: 8) {
                            Image(systemName: "eye.slash")
                                .font(.title2)
                                .foregroundStyle(.secondary)
                            Text("No GPU processes detected")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text("Try running with sudo for full visibility")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 30)
                        Spacer()
                    }
                } else {
                    let maxMem = viewModel.sortedProcesses.first?.gpuMemoryBytes ?? 1

                    ForEach(viewModel.sortedProcesses) { proc in
                        ProcessRow(process: proc, maxMemory: maxMem)
                    }
                }
            }
        }
    }
}

struct ProcessRow: View {
    let process: ProcessGPUInfo
    let maxMemory: UInt64

    var memoryFraction: Double {
        guard maxMemory > 0 else { return 0 }
        return Double(process.gpuMemoryBytes) / Double(maxMemory)
    }

    var body: some View {
        HStack(spacing: 0) {
            Text("\(process.pid)")
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 70, alignment: .leading)

            HStack(spacing: 6) {
                // App icon placeholder
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.accentColor.opacity(0.15))
                    .frame(width: 18, height: 18)
                    .overlay(
                        Text(String(process.name.prefix(1)).uppercased())
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.accentColor)
                    )
                Text(process.name)
                    .font(.system(.caption, design: .rounded))
                    .lineLimit(1)
            }
            .frame(minWidth: 200, alignment: .leading)

            Spacer()

            Text(formatBytes(process.gpuMemoryBytes))
                .font(.system(.caption, design: .monospaced, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 120, alignment: .trailing)

            Text(process.gpuTimeMsFormatted)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 100, alignment: .trailing)

            // Mini bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.gray.opacity(0.1))
                    RoundedRectangle(cornerRadius: 3)
                        .fill(
                            LinearGradient(
                                colors: [.blue, .cyan],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(2, geo.size.width * memoryFraction))
                }
            }
            .frame(width: 100, height: 8)
            .padding(.leading, 12)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(Color.clear)
        .contentShape(Rectangle())
    }
}

// MARK: - Footer

struct FooterView: View {
    @ObservedObject var viewModel: GPUMonitorViewModel

    var body: some View {
        HStack {
            Text("Samples: \(viewModel.sampleCount)")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Text("Refresh: \(String(format: "%.1fs", viewModel.refreshInterval))")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Spacer()
            Text("macgpu-watch v1.0.0")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }
}

// MARK: - Card Container

struct CardContainer<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.subheadline)
                    .foregroundStyle(.blue)
                Text(title)
                    .font(.system(.subheadline, weight: .semibold))
            }

            content()
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(nsColor: .controlBackgroundColor))
                .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
        )
    }
}
