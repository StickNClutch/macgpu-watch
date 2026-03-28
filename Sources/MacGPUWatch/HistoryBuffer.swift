import Foundation

// MARK: - Circular Buffer for Sparkline History

struct HistoryBuffer {
    private var buffer: [Double]
    private var index: Int = 0
    private(set) var count: Int = 0
    let capacity: Int

    init(capacity: Int) {
        self.capacity = capacity
        self.buffer = Array(repeating: 0, count: capacity)
    }

    mutating func append(_ value: Double) {
        buffer[index] = value
        index = (index + 1) % capacity
        count = min(count + 1, capacity)
    }

    // Returns values in chronological order
    var values: [Double] {
        if count < capacity {
            return Array(buffer[0..<count])
        }
        return Array(buffer[index..<capacity]) + Array(buffer[0..<index])
    }

    var last: Double? {
        guard count > 0 else { return nil }
        let i = (index - 1 + capacity) % capacity
        return buffer[i]
    }

    var average: Double {
        guard count > 0 else { return 0 }
        return values.reduce(0, +) / Double(count)
    }

    var peak: Double {
        guard count > 0 else { return 0 }
        return values.max() ?? 0
    }
}
