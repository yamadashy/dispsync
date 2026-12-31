import Foundation

/// Keeps each external monitor's white tint in its gamma table.
///
/// It only acts when called, after a slider or the system changed something, and never watches the
/// table. So another app that keeps writing its own table wins. Call everything from one thread.
public final class WhiteTinter {
    private struct Applied {
        /// The table without the tint.
        var base: GammaTable
        var tint: WhiteTint
        /// The table with the tint, as written and as the system then reported it.
        var latest: [GammaTable]
        /// Every table written lately. One of these is never taken for a new base, or the tint would add up.
        var written: [GammaTable]
    }

    static let automaticWritesPerMinute = 10

    private let writesAllowed: Bool
    private let findDisplays: () -> [GammaDisplay]
    private let loadTint: (String) -> WhiteTint
    private let now: () -> TimeInterval
    private var displays: [GammaDisplay]?
    /// By display. Kept while a display is away, because its table may come back with it.
    private var applied: [String: Applied] = [:]
    private var automaticWrites: [TimeInterval] = []
    private var stopped = false

    /// `loadTint` gets a monitor's settings key.
    public init(
        writesAllowed: Bool, findDisplays: @escaping () -> [GammaDisplay], loadTint: @escaping (String) -> WhiteTint,
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.writesAllowed = writesAllowed
        self.findDisplays = findDisplays
        self.loadTint = loadTint
        self.now = now
    }

    /// The settings of the monitors with this key have changed.
    public func settingsChanged(for key: String) {
        guard writesAllowed, !stopped else { return }
        if displays?.contains(where: { $0.settingsKey == key }) != true { displays = findDisplays() }
        for display in displays ?? [] where display.settingsKey == key { update(display, automatic: false) }
    }

    /// Displays may have come, gone or changed, so what was found before is not to be used again.
    public func displaysChanged() { displays = nil }

    /// Applies every tint that is not in place. For launch, and after wake or a change of display or profile.
    public func check() {
        guard writesAllowed, !stopped else { return }
        displays = findDisplays()
        for display in displays ?? [] { update(display, automatic: true) }
    }

    /// Puts the tables back and does nothing from then on.
    public func stop() {
        guard writesAllowed, !stopped else { return }
        stopped = true
        guard !applied.isEmpty else { return }
        for display in findDisplays() { restore(display) }
    }

    /// For drawing what a tint would look like on this display. Changes nothing.
    public func preview(on display: GammaDisplay) -> TintPreview {
        guard writesAllowed, !stopped, !display.isBuiltIn, let shown = try? display.readTable(), shown.isUsable
        else { return .straight }
        if let old = applied[display.id], old.written.contains(where: shown.isClose) {
            return TintPreview(base: old.base, shown: shown)
        }
        return TintPreview(base: shown, shown: shown)
    }

    private func update(_ display: GammaDisplay, automatic: Bool) {
        guard !display.isBuiltIn else { return }
        let tint = loadTint(display.settingsKey)
        guard !tint.isNeutral else { return restore(display) }
        guard let current = try? display.readTable() else { return }

        let old = applied[display.id]
        let base: GammaTable
        if let old, old.written.contains(where: current.isClose) {
            if old.tint == tint, old.latest.contains(where: current.isClose) { return }
            base = old.base
        } else {
            // The first time, or macOS or another app has put in its own table since.
            guard current.isUsable else { return }
            base = current
        }
        if automatic {
            // In case writing the table is itself what causes the next check.
            automaticWrites.removeAll { now() - $0 >= 60 }
            guard automaticWrites.count < Self.automaticWritesPerMinute else { return }
            automaticWrites.append(now())
        }
        let table = base.tinted(tint)
        guard (try? display.writeTable(table)) != nil else { return }
        var latest = [table]
        if let shown = try? display.readTable(), !shown.isClose(to: current), !shown.isClose(to: table) {
            latest.append(shown)
        }
        applied[display.id] = Applied(
            base: base, tint: tint, latest: latest, written: ((old?.written ?? []) + latest).suffix(16))
    }

    /// Puts the base table back, unless something else has replaced the tinted one.
    private func restore(_ display: GammaDisplay) {
        guard !display.isBuiltIn, let old = applied[display.id], let current = try? display.readTable() else { return }
        if old.written.contains(where: current.isClose) {
            guard (try? display.writeTable(old.base)) != nil else { return }
        }
        applied[display.id] = nil
    }
}
