import Foundation

/// Decides for which monitors the guided setup opens by itself: once for each new one.
///
/// Make it at launch, before anything else touches the settings.
public final class SetupOffers {
    private static let offeredKey = "setupOffered"
    private static let skipKey = "setupSkipsConnected"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        guard defaults.object(forKey: Self.offeredKey) == nil else { return }
        // The first launch with this feature. Whoever used the app before has the monitors set up already.
        let saved = defaults.dictionaryRepresentation().keys
        let isKnown = saved.contains { $0.hasPrefix("monitor.") }
            || ["syncOn", "calibrationMoved", "calibrationBright", "calibrationDark"].contains(where: saved.contains)
        defaults.set(isKnown, forKey: Self.skipKey)
        defaults.set([String](), forKey: Self.offeredKey)
    }

    private var offered: [String] { defaults.stringArray(forKey: Self.offeredKey) ?? [] }

    /// The first of these monitors to offer the setup for, if any. Only those that answer count.
    public func next(among monitors: [MonitorStatus]) -> MonitorStatus? {
        let answering = monitors.filter { $0.currentPercent != nil }
        guard !answering.isEmpty else { return nil }
        if defaults.bool(forKey: Self.skipKey) {
            answering.forEach { settle($0.settingsKey) }
            defaults.set(false, forKey: Self.skipKey)
        }
        return answering.first {
            !offered.contains($0.settingsKey) && defaults.dictionary(forKey: "monitor.\($0.settingsKey)") == nil
        }
    }

    /// The setup has opened for this monitor, however it ends, so it does not open by itself again.
    public func settle(_ key: String) {
        guard !offered.contains(key) else { return }
        defaults.set(offered + [key], forKey: Self.offeredKey)
    }
}
