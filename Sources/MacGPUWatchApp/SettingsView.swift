import SwiftUI

struct SettingsView: View {
    @ObservedObject var viewModel: GPUMonitorViewModel

    @State private var intervalText: String = "1.0"

    var body: some View {
        Form {
            Section("Refresh") {
                HStack {
                    Text("Interval (seconds)")
                    Spacer()
                    TextField("Interval", text: $intervalText)
                        .frame(width: 60)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            if let val = TimeInterval(intervalText), val >= 0.1 {
                                viewModel.updateRefreshInterval(val)
                            }
                        }
                }

                HStack {
                    Text("Quick presets:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    ForEach([0.5, 1.0, 2.0, 5.0], id: \.self) { interval in
                        Button("\(String(format: "%.1f", interval))s") {
                            intervalText = String(format: "%.1f", interval)
                            viewModel.updateRefreshInterval(interval)
                        }
                        .buttonStyle(.bordered)
                        .tint(viewModel.refreshInterval == interval ? .blue : .gray)
                    }
                }
            }

            Section("Display") {
                Picker("Default sort order", selection: $viewModel.sortOrder) {
                    ForEach(GPUMonitorViewModel.ProcessSortOrder.allCases, id: \.self) { order in
                        Text(order.rawValue).tag(order)
                    }
                }
            }

            Section("About") {
                HStack {
                    Text("Version")
                    Spacer()
                    Text("1.0.0")
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text("Data Source")
                    Spacer()
                    Text("IOKit AGXAccelerator + Metal")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 420, height: 320)
        .onAppear {
            intervalText = String(format: "%.1f", viewModel.refreshInterval)
        }
    }
}
