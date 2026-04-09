import Foundation

/// Fixed-capacity circular buffer that keeps the last `capacity` samples.
public struct HistoryBuffer {
    private var storage: [Double]
    private var head: Int = 0
    public private(set) var count: Int = 0
    public let capacity: Int

    public init(capacity: Int) {
        self.capacity = capacity
        self.storage = Array(repeating: 0, count: capacity)
    }

    public mutating func append(_ value: Double) {
        storage[head] = value
        head = (head + 1) % capacity
        count = min(count + 1, capacity)
    }

    /// Values in insertion order (oldest first).
    public var values: [Double] {
        if count < capacity {
            return Array(storage[0..<count])
        }
        return Array(storage[head..<capacity]) + Array(storage[0..<head])
    }

    public var last: Double? {
        guard count > 0 else { return nil }
        return storage[(head - 1 + capacity) % capacity]
    }

    public var average: Double {
        guard count > 0 else { return 0 }
        return values.reduce(0, +) / Double(count)
    }

    public var peak: Double {
        values.max() ?? 0
    }
}
