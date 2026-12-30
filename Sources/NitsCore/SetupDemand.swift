import Foundation

/// What the guided setup asks of the engine for one monitor, instead of what is saved.
public struct SetupDemand: Equatable {
    /// As in MonitorStatus.
    public var monitorID: String
    /// The monitor follows the built-in display with these, whether sync is on or off.
    public var settings: MonitorSettings
    /// The monitor shows what it would without the setup.
    public var showsBefore = false
    /// The level to bring the built-in display to and hold it at. Nil for its brightness from before.
    public var builtInNits: Double?
}

/// How the engine gets on with it.
public struct SetupStatus: Equatable {
    /// How far along the calibration's line the built-in display is now, 0-1. Nil if it is off.
    public var share: Double?
    /// The smallest step of the monitor's brightness, in percent.
    public var unit = 1.0
    /// The level this is about, as in SetupDemand.
    public var builtInNits: Double?
    /// Whether the built-in display has reached it.
    public var isSettled = false

    public init(share: Double? = nil, unit: Double = 1, builtInNits: Double? = nil, isSettled: Bool = false) {
        (self.share, self.unit, self.builtInNits, self.isSettled) = (share, unit, builtInNits, isSettled)
    }
}

/// What the guided setup still has to put back. Saved while it runs, so a crash does not lose it.
///
/// It also holds what the setup wrote: a display that shows something else later was changed by someone
/// else, and is left alone.
public struct SetupRecord: Codable, Equatable {
    public var settingsKey: String
    /// The monitor's DDC/CI value from before. Nil once it is back.
    public var value: UInt16?
    public var written: [UInt16] = []
    /// The built-in display's slider from before. Nil once it is back.
    public var slider: Double?
    public var writtenSlider: Double?

    public var isDone: Bool { value == nil && slider == nil }

    static func isSame(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.02 }
}

/// Keeps the records in the app's preferences.
public struct SetupRecordStore {
    private static let key = "setupRestore"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults) { self.defaults = defaults }

    public func load() -> [SetupRecord] {
        defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([SetupRecord].self, from: $0) } ?? []
    }

    public func save(_ records: [SetupRecord]) {
        if records.isEmpty {
            defaults.removeObject(forKey: Self.key)
        } else if let data = try? JSONEncoder().encode(records) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
