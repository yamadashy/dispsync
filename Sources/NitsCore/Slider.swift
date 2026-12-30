import Foundation

/// What a brightness slider in the panel sets.
public enum SliderTarget: Hashable {
    case builtIn
    case monitor(String)
}

/// Holds only the newest value for each key, so that a fast drag never queues up work
/// behind a slow monitor. Safe to use from any thread.
public final class LatestValues<Key: Hashable, Value> {
    private let lock = NSLock()
    private var values: [Key: Value] = [:]

    public init() {}

    /// Returns true if nothing was waiting, so a `take` has to be scheduled.
    public func put(_ value: Value, for key: Key) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let wasEmpty = values.isEmpty
        values[key] = value
        return wasEmpty
    }

    public func take() -> [Key: Value] {
        lock.lock()
        defer { lock.unlock() }
        defer { values = [:] }
        return values
    }
}
