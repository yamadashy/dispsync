import CryptoKit
import Foundation

/// What the owner chose for one monitor.
public struct MonitorSettings: Equatable {
    public var mode: MatchMode
    /// The brightness adjustment has its own values for each mode.
    public var nits: Calibration
    public var percent: Calibration
    /// The same for both modes.
    public var white: WhiteTint

    public init(
        mode: MatchMode = .nits, nits: Calibration = Calibration(), percent: Calibration = Calibration(),
        white: WhiteTint = WhiteTint()
    ) {
        (self.mode, self.nits, self.percent, self.white) = (mode, nits, percent, white)
    }

    public subscript(mode: MatchMode) -> Calibration {
        get { mode == .percent ? percent : nits }
        set { if mode == .percent { percent = newValue } else { nits = newValue } }
    }

    /// Leaves the other mode's values and the white alone.
    public mutating func resetBrightness(for mode: MatchMode) { self[mode] = Calibration() }

    /// Leaves the brightness alone.
    public mutating func resetWhite() { white = WhiteTint() }
}

/// Names a monitor by what its EDID says, so it is found again on another port or after a reboot.
/// Monitors of one model that give no serial number share a key. Hashed, so no serial number is stored.
public func monitorKey(vendor: String, model: String, serialText: String?, serialNumber: Int?) -> String {
    let text = serialText.flatMap { $0.isEmpty ? nil : $0 }
    let serial = text ?? serialNumber.flatMap { $0 == 0 ? nil : String($0) } ?? ""
    return SHA256.hash(data: Data([vendor, model, serial].joined(separator: "\n").utf8))
        .prefix(8).map { String(format: "%02x", $0) }.joined()
}

/// Keeps the settings of every monitor ever set up.
public struct MonitorSettingsStore {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults) { self.defaults = defaults }

    /// A monitor seen for the first time gets the defaults. The calibration from before there were
    /// settings per monitor goes, once, to the first known model, the only kind it can be from.
    public func load(_ key: String, knownModel: Bool) -> MonitorSettings {
        if let saved = defaults.dictionary(forKey: "monitor.\(key)") {
            func calibration(_ bright: String, _ dark: String) -> Calibration {
                Calibration(bright: saved[bright] as? Double ?? 0, dark: saved[dark] as? Double ?? 0)
            }
            return MonitorSettings(
                mode: (saved["mode"] as? String).flatMap(MatchMode.init(rawValue:)) ?? .nits,
                nits: calibration("bright", "dark"), percent: calibration("percentBright", "percentDark"),
                white: WhiteTint(cool: saved["whiteCool"] as? Double ?? 0, pink: saved["whitePink"] as? Double ?? 0))
        }
        var settings = MonitorSettings()
        if knownModel && !defaults.bool(forKey: "calibrationMoved") {
            // The old keys stay, so an older version of the app still finds them.
            settings.nits = Calibration(
                bright: defaults.double(forKey: "calibrationBright"), dark: defaults.double(forKey: "calibrationDark"))
            // Without them there is nothing to move, and nothing the owner has set.
            if settings != MonitorSettings() { save(settings, for: key) }
            defaults.set(true, forKey: "calibrationMoved")
        }
        return settings
    }

    public func save(_ settings: MonitorSettings, for key: String) {
        defaults.set([
            "mode": settings.mode.rawValue,
            "bright": settings.nits.bright, "dark": settings.nits.dark,
            "percentBright": settings.percent.bright, "percentDark": settings.percent.dark,
            "whiteCool": settings.white.cool, "whitePink": settings.white.pink,
        ], forKey: "monitor.\(key)")
    }
}
