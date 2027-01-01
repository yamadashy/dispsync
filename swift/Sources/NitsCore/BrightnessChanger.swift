import Foundation

/// A monitor whose brightness can be read and written. Tests use a fake one.
public protocol AdjustableDisplay {
    /// Identifies this very monitor, not just its model.
    var id: String { get }
    var name: String { get }
    /// What settings are saved under. See `monitorKey`.
    var settingsKey: String { get }
    /// Where it is plugged in. Tells two monitors with the same `id` apart.
    var port: String { get }
    /// Whether this very monitor is still there. Must be quick; checked before every write.
    var isConnected: Bool { get }
    func readBrightness() throws -> (current: UInt16, max: UInt16)
    /// CHANGES the monitor's brightness. Does not check that it worked.
    func sendBrightness(_ value: UInt16) throws
}

extension AdjustableDisplay {
    /// Differs between all monitors connected at one time. MonitorStatus has it as its `id`.
    public var monitorID: String { "\(id)@\(port)" }
}

extension AdjustableDisplay {
    public var settingsKey: String { id }
    public var port: String { "" }
}

/// What reading back after a write showed.
public enum ReadBack: Equatable {
    case confirmed
    case notTaken
    case changedByOther(UInt16)
    case noAnswer
}

/// Changes a monitor's brightness so that it can always be undone.
public struct BrightnessChanger {
    public let store: SavedBrightnessStore
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var pause: () -> Void = { usleep(50_000) }

    public init(store: SavedBrightnessStore) { self.store = store }

    /// The value already saved for this display, or nil if none is. Fails if the
    /// saved value belongs to another display, because it must not be lost.
    public func existingSave(for display: AdjustableDisplay) throws -> SavedBrightness? {
        guard let saved = try store.load() else { return nil }
        guard saved.displayID == display.id else {
            throw Failure("a brightness of \(saved.value) is still saved for another display, \(saved.displayName)."
                + " Run \"dispsync restore\" with it connected, or delete \(store.file.path) to give it up")
        }
        return saved
    }

    /// Fails for a monitor that reports more than its own maximum, because `restore` could not go back there.
    public func checkCanRestore(_ current: UInt16, max: UInt16, on display: AdjustableDisplay) throws {
        guard current <= max else {
            throw Failure("\(display.name) reports a brightness of \(current), above its maximum of \(max)."
                + " That could not be put back, so nothing was changed")
        }
    }

    /// Saves the old value unless one is already saved, then writes and confirms.
    /// `willWrite` gets the current value and the one `restore` will go back to.
    /// Returns false if the monitor already has the target value.
    public func set(
        _ target: UInt16, on display: AdjustableDisplay,
        willWrite: (_ old: UInt16, _ saved: SavedBrightness) -> Void
    ) throws -> Bool {
        let existing = try existingSave(for: display)
        let (old, max) = try display.readBrightness()
        try checkCanRestore(old, max: max, on: display)
        guard target <= max else { throw Failure("\(target) is above the monitor's maximum of \(max)") }
        guard old != target else { return false }

        let saved = existing ?? SavedBrightness(
            displayID: display.id, displayName: display.name, value: old, savedAt: Date())
        if existing == nil { try store.save(saved) }
        willWrite(old, saved)
        try write(target, over: old, on: display)
        return true
    }

    /// Finds the saved value and the display it belongs to. Changes nothing.
    public func findRestore<D: AdjustableDisplay>(among displays: [D]) throws -> (saved: SavedBrightness, display: D) {
        guard let saved = try store.load() else { throw Failure("nothing to restore: no brightness is saved") }
        guard let display = displays.first(where: { $0.id == saved.displayID }) else {
            throw Failure("\(saved.displayName) is not connected, so its brightness of \(saved.value)"
                + " was not restored. The saved value is kept")
        }
        return (saved, display)
    }

    /// Writes the saved value back, confirms it, and only then forgets it.
    public func restore(_ saved: SavedBrightness, on display: AdjustableDisplay) throws {
        let (current, max) = try display.readBrightness()
        guard saved.value <= max else {
            throw Failure("the saved brightness \(saved.value) is above the monitor's maximum of \(max)")
        }
        if current != saved.value { try write(saved.value, over: current, on: display) }
        try store.clear()
    }

    private func write(_ value: UInt16, over old: UInt16, on display: AdjustableDisplay) throws {
        try display.sendBrightness(value)
        let kept = "The value to restore is still saved"
        switch readBack(value, over: old, on: display) {
        case .confirmed: return
        case .notTaken:
            throw Failure("\(display.name) did not take the value: wrote \(value), but it still reports \(old). \(kept)")
        case .changedByOther(let other):
            throw Failure("something else changed \(display.name): wrote \(value) over \(old), but it reports \(other)."
                + " Most likely another app's brightness sync, such as BetterDisplay's. \(kept)")
        case .noAnswer:
            throw Failure("wrote \(value) to \(display.name), but it did not answer afterwards,"
                + " so the result is unknown. \(kept)")
        }
    }

    /// Reads until the value shows up, for about a second. Otherwise the last answer decides.
    func readBack(_ value: UInt16, over old: UInt16, on display: AdjustableDisplay) -> ReadBack {
        let deadline = now() + 1
        var last: UInt16?
        repeat {
            pause()
            if let current = try? display.readBrightness().current {
                if current == value { return .confirmed }
                last = current
            }
        } while now() < deadline
        guard let last else { return .noAnswer }
        return last == old ? .notTaken : .changedByOther(last)
    }
}
