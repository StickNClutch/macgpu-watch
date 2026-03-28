import SwiftUI

@main
struct MacGPUWatchAppMain: App {
    @StateObject private var viewModel = GPUMonitorViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView(viewModel: viewModel)
                .frame(minWidth: 900, minHeight: 700)
                .onAppear {
                    viewModel.start()
                }
                .onDisappear {
                    viewModel.stop()
                }
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1100, height: 850)

        #if os(macOS)
        Settings {
            SettingsView(viewModel: viewModel)
        }

        MenuBarExtra("GPU Monitor", systemImage: "gpu") {
            MenuBarView(viewModel: viewModel)
        }
        #endif
    }
}
