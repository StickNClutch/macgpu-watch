import SwiftUI
import GPUMonitorKit

struct MenuBarView: View {
    @ObservedObject var viewModel: GPUMonitorViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // GPU name
            if let name = viewModel.gpuStats?.gpuName ?? viewModel.metalInfo?.name {
                Text(name)
                    .font(.headline)
            }

            Divider()

            // Utilization
            HStack {
                Text("Device:")
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(viewModel.gpuStats?.deviceUtilization ?? 0)%")
                    .font(.system(.body, design: .monospaced, weight: .bold))
            }
            HStack {
                Text("Renderer:")
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(viewModel.gpuStats?.rendererUtilization ?? 0)%")
                    .font(.system(.body, design: .monospaced))
            }
            HStack {
                Text("Tiler:")
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(viewModel.gpuStats?.tilerUtilization ?? 0)%")
                    .font(.system(.body, design: .monospaced))
            }

            Divider()

            // Memory
            HStack {
                Text("GPU Memory:")
                    .foregroundStyle(.secondary)
                Spacer()
                Text(formatBytes(viewModel.gpuStats?.inUseSystemMemory ?? 0))
                    .font(.system(.body, design: .monospaced, weight: .semibold))
            }
            HStack {
                Text("Processes:")
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(viewModel.processes.count)")
                    .font(.system(.body, design: .monospaced))
            }

            // Top 3 processes
            if !viewModel.sortedProcesses.isEmpty {
                Divider()
                Text("Top Processes")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach(viewModel.sortedProcesses.prefix(3)) { proc in
                    HStack {
                        Text(proc.name)
                            .lineLimit(1)
                        Spacer()
                        Text(formatBytes(proc.gpuMemoryBytes))
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .font(.caption)
                }
            }

            Divider()

            // Thermal
            HStack {
                Text("Thermal:")
                    .foregroundStyle(.secondary)
                Spacer()
                Text(viewModel.thermal.thermalPressure.capitalized)
                    .font(.system(.body, design: .rounded, weight: .semibold))
            }

            Divider()

            Button(viewModel.isRunning ? "Pause Monitoring" : "Resume Monitoring") {
                if viewModel.isRunning {
                    viewModel.stop()
                } else {
                    viewModel.start()
                }
            }

            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .padding(4)
        .frame(width: 250)
    }
}
