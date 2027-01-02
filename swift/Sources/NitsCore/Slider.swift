import Foundation

/// What a brightness slider in the panel sets.
public enum SliderTarget: Hashable {
    case builtIn
    case monitor(String)
}

/// What macOS reports about the brightness of the built-in display.
public enum BrightnessEvent {
    /// Any change, also by the light sensor.
    case changed
    case changedByUser
    /// About a second after the last change by the owner.
    case userFinished
}

/// The whole number for a slider with 0 in the middle. 0 catches the knob from a little further
/// away than the other values, but leaves -1 and 1 within reach, also when they arrive as 0.99999.
public func wholeStepSnappingToZero(_ value: Double) -> Double { abs(value) < 0.9 ? 0 : value.rounded() }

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
