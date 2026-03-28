import Foundation
import Combine
import GPUMonitorKit

// MARK: - Timestamped data point for charts

struct DataPoint: Identifiable {
    let id = UUID()
    let timestamp: Date
    let value: Double
}

// MARK: - ViewModel

@MainActor
final class GPUMonitorViewModel: ObservableObject {

    // GPU Stats
    @Published var gpuStats: GPUPerformanceStats?
    @Published var metalInfo: MetalDeviceDetails?
    @Published var processes: [ProcessGPUInfo] = []
    @Published var thermal: ThermalInfo = ThermalInfo()

    // History for charts (last 60 samples)
    @Published var deviceHistory: [DataPoint] = []
    @Published var rendererHistory: [DataPoint] = []
    @Published var tilerHistory: [DataPoint] = []
    @Published var memoryHistory: [DataPoint] = []

    // State
    @Published var isRunning = false
    @Published var sampleCount = 0
    @Published var refreshInterval: TimeInterval = 1.0
    @Published var sortOrder: ProcessSortOrder = .memory

    enum ProcessSortOrder: String, CaseIterable {
        case memory = "GPU Memory"
        case name = "Name"
        case pid = "PID"
    }

    private let gpuCollector = GPUInfoCollector()
    private let thermalMonitor = ThermalMonitor()
    private let maxHistoryPoints = 120
    private var timer: Timer?

    var sortedProcesses: [ProcessGPUInfo] {
        switch sortOrder {
        case .memory:
            return processes.sorted { $0.gpuMemoryBytes > $1.gpuMemoryBytes }
        case .name:
            return processes.sorted { $0.name.lowercased() < $1.name.lowercased() }
        case .pid:
            return processes.sorted { $0.pid < $1.pid }
        }
    }

    var totalGPUMemory: UInt64 {
        processes.reduce(0) { $0 + $1.gpuMemoryBytes }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true

        // Fetch static Metal info once
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let info = fetchMetalDeviceInfo()
            DispatchQueue.main.async {
                self?.metalInfo = info
            }
        }

        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    func stop() {
        isRunning = false
        timer?.invalidate()
        timer = nil
    }

    func updateRefreshInterval(_ interval: TimeInterval) {
        refreshInterval = interval
        if isRunning {
            stop()
            start()
        }
    }

    private func refresh() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let stats = self.gpuCollector.fetchGPUStats()
            let procs = self.gpuCollector.fetchProcessGPUUsage()
            let therm = self.thermalMonitor.fetchThermalInfo()
            let now = Date()

            DispatchQueue.main.async {
                self.gpuStats = stats
                self.processes = procs
                self.thermal = therm
                self.sampleCount += 1

                // Update histories
                let deviceVal = Double(stats?.deviceUtilization ?? 0)
                let rendererVal = Double(stats?.rendererUtilization ?? 0)
                let tilerVal = Double(stats?.tilerUtilization ?? 0)
                let memVal = stats?.inUseSystemMemoryMB ?? 0

                self.deviceHistory.append(DataPoint(timestamp: now, value: deviceVal))
                self.rendererHistory.append(DataPoint(timestamp: now, value: rendererVal))
                self.tilerHistory.append(DataPoint(timestamp: now, value: tilerVal))
                self.memoryHistory.append(DataPoint(timestamp: now, value: memVal))

                // Trim history
                if self.deviceHistory.count > self.maxHistoryPoints {
                    self.deviceHistory.removeFirst(self.deviceHistory.count - self.maxHistoryPoints)
                }
                if self.rendererHistory.count > self.maxHistoryPoints {
                    self.rendererHistory.removeFirst(self.rendererHistory.count - self.maxHistoryPoints)
                }
                if self.tilerHistory.count > self.maxHistoryPoints {
                    self.tilerHistory.removeFirst(self.tilerHistory.count - self.maxHistoryPoints)
                }
                if self.memoryHistory.count > self.maxHistoryPoints {
                    self.memoryHistory.removeFirst(self.memoryHistory.count - self.maxHistoryPoints)
                }
            }
        }
    }
}
