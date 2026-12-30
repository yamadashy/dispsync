import Foundation

/// What the monitor is matched to: the built-in display's luminance, or its slider percentage.
public enum MatchMode: String, CaseIterable {
    case nits
    case percent
}

public struct SyncStatus: Equatable {
    public enum Problem: Equatable {
        case builtInOff
        case notConnected
        /// A display is there, but there is no DDC/CI connection to it.
        case unsupported
        case noAnswer
        case notTaken
        /// Something else kept changing the monitor, so sync was turned off.
        case conflict
    }

    public var syncOn = false
    public var nits: Double?
    /// The mode in use. It is percent for a monitor without a known maximum, whatever was chosen.
    public var mode = MatchMode.nits
    /// The attached monitor's maximum in nits is not known.
    public var maxNitsUnknown = false
    /// The built-in display's slider, only in percent mode.
    public var builtInPercent: Int?
    public var displayName: String?
    public var settingsKey: String?
    /// The settings of that monitor.
    public var settings = MonitorSettings()
    public var currentPercent: Int?
    /// An estimate of what the monitor shows, from its rated maximum and the calibration.
    public var currentNits: Double?
    public var targetPercent: Int?
    public var problem: Problem?
    public init() {}
}

/// Stands in for a monitor when nothing may be written.
public struct NoWriteDisplay: AdjustableDisplay {
    private let real: AdjustableDisplay
    public init(_ real: AdjustableDisplay) { self.real = real }
    public var id: String { real.id }
    public var name: String { real.name }
    public var settingsKey: String { real.settingsKey }
    public var isConnected: Bool { real.isConnected }
    public func readBrightness() throws -> (current: UInt16, max: UInt16) { try real.readBrightness() }
    public func sendBrightness(_ value: UInt16) throws { throw Failure("no-write mode: \(value) was not sent") }
}

/// Keeps one DDC/CI monitor in step with the built-in display.
///
/// Call everything from one serial queue. Each `tick` looks at the newest luminance and
/// does at most one write, so writes never overlap and nothing old is ever queued.
public final class SyncEngine {
    /// Seconds.
    enum Timing {
        static let betweenWrites = 0.15
        /// How long a value has to stand before it is read back.
        static let settle = 0.4
        /// How long the monitor may take to report a new value.
        static let giveUp = 1.4
        static let recheck = 0.2
        static let checkWhileChanging = 1.0
        static let checkWhileIdle = 10.0
        static let checkWhilePanelOpen = 2.0
        static let lookForDisplay = 3.0
        static let retry = 2.0...30.0
        static let conflictWindow = 600.0
    }

    /// The monitor as last seen.
    private struct Monitor {
        let display: AdjustableDisplay
        let max: UInt16
        /// Nil for a model that is not known.
        let maxNits: Double?
        /// What it should be showing: the last value read or written.
        var value: UInt16
        var settings: MonitorSettings
        var isConfirmed = true
        /// The last value it was seen to show, and everything written since then.
        /// It may still report one of these because it has not caught up.
        var seen: UInt16
        var written: [UInt16] = []
        var lastWrite = -Double.infinity
        var lastCheck: Double
        /// The last check found a value that dispsync never wrote.
        var foreign = false

        mutating func observed(_ shown: UInt16, at time: Double) {
            (value, seen, written, isConfirmed, foreign) = (shown, shown, [], true, false)
            lastCheck = time
        }
    }

    public private(set) var status = SyncStatus()

    private let writesAllowed: Bool
    private let readNits: () -> Double?
    private let readSlider: () -> Double?
    private let findDisplays: () throws -> [AdjustableDisplay]
    private let hasOtherScreen: () -> Bool
    private let loadSettings: (String, Bool) -> MonitorSettings
    private let now: () -> TimeInterval

    private var slider: Double?
    /// The monitor that was found but did not answer.
    private var silent: (name: String, key: String, settings: MonitorSettings)?
    private var panelOpen = false
    private var asleep = false
    private var monitor: Monitor?
    private var retryAt = -Double.infinity
    private var retryDelay = Timing.retry.lowerBound
    private var conflicts: [TimeInterval] = []
    private var lastNitsChange = -Double.infinity

    /// `readNits` and `readSlider` return nil when the built-in display is off or gone.
    /// `readSlider` gives the system's brightness slider, 0-1. `hasOtherScreen` tells whether
    /// any screen besides the built-in one is there, with or without DDC/CI. `loadSettings` gets
    /// a monitor's settings key and whether its model is known.
    public init(
        writesAllowed: Bool,
        readNits: @escaping () -> Double?, readSlider: @escaping () -> Double? = { nil },
        findDisplays: @escaping () throws -> [AdjustableDisplay],
        hasOtherScreen: @escaping () -> Bool = { false },
        loadSettings: @escaping (String, Bool) -> MonitorSettings = { _, _ in MonitorSettings() },
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.writesAllowed = writesAllowed
        self.readNits = readNits
        self.readSlider = readSlider
        self.findDisplays = findDisplays
        self.hasOtherScreen = hasOtherScreen
        self.loadSettings = loadSettings
        self.now = now
    }

    // MARK: What the owner does

    public func setSync(_ on: Bool) {
        status.syncOn = on
        status.problem = nil
        conflicts = []
        lookAgain()
    }

    /// The settings of the monitor with this key have changed.
    public func setSettings(_ new: MonitorSettings, for key: String) {
        if monitor?.display.settingsKey == key { monitor?.settings = new }
        if silent?.key == key { silent?.settings = new }
    }

    /// Whether the panel or the settings window is on screen.
    public func setPanelOpen(_ open: Bool) {
        let opened = open && !panelOpen
        panelOpen = open
        // Without sync, nothing kept track of the monitor while the panel was closed.
        if opened && !status.syncOn { lookAgain() }
    }

    // MARK: What the system does

    /// A display came or went. The old handle may now lead to another monitor, so drop it.
    public func displaysChanged() { lookAgain() }

    public func willSleep() {
        asleep = true
        monitor = nil
    }

    public func didWake() {
        asleep = false
        lookAgain()
        retryAt = now() + Timing.retry.lowerBound  // monitors need a moment
    }

    /// Seconds until the next `tick`, or nil if none is needed until something happens.
    public var nextTick: TimeInterval? {
        guard !asleep, status.syncOn || panelOpen else { return nil }
        if status.nits == nil { return 1 }
        return now() - lastNitsChange < 2 ? 0.1 : 0.25
    }

    public func tick() {
        guard !asleep, status.syncOn || panelOpen else { return }
        let nits = readNits().flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        if nits != status.nits { lastNitsChange = now() }
        status.nits = nits

        if monitor == nil { attach() }
        slider = mode == .percent ? readSlider().flatMap { (0...1).contains($0) ? $0 : nil } : nil
        if monitor != nil {
            if let target = target(), status.syncOn { follow(target) } else { checkIfDue() }
        }
        report()
    }

    // MARK: Finding the monitor

    private func lookAgain() {
        monitor = nil
        retryAt = -.infinity
        retryDelay = Timing.retry.lowerBound
        report()
    }

    private func attach() {
        guard now() >= retryAt else { return }
        retryAt = now() + Timing.lookForDisplay
        silent = nil
        guard let displays = try? findDisplays(), !displays.isEmpty else {
            return fail(hasOtherScreen() ? .unsupported : .notConnected)
        }
        // Known models first, then always in the same order. The first that answers is the one.
        let ordered = displays.sorted {
            (knownMaxNits(ofDisplayNamed: $0.name) == nil ? 1 : 0, $0.id)
                < (knownMaxNits(ofDisplayNamed: $1.name) == nil ? 1 : 0, $1.id)
        }
        for display in ordered {
            guard let (current, max) = try? display.readBrightness() else { continue }
            let maxNits = knownMaxNits(ofDisplayNamed: display.name)
            monitor = Monitor(
                display: display, max: max, maxNits: maxNits, value: current,
                settings: loadSettings(display.settingsKey, maxNits != nil), seen: current, lastCheck: now())
            switch status.problem {
            case .notConnected, .unsupported, .noAnswer: status.problem = nil
            default: break
            }
            return
        }
        let first = ordered[0]
        silent = (first.name, first.settingsKey,
                  loadSettings(first.settingsKey, knownMaxNits(ofDisplayNamed: first.name) != nil))
        lose(.noAnswer)
    }

    /// The conflict message stays until the owner turns sync on again.
    private func fail(_ problem: SyncStatus.Problem) {
        if status.syncOn || status.problem != .conflict {
            status.problem = problem
        }
    }

    /// Drops the monitor and waits longer each time, until a write is confirmed.
    private func lose(_ problem: SyncStatus.Problem) {
        monitor = nil
        fail(problem)
        waitBeforeRetry()
    }

    private func waitBeforeRetry() {
        retryAt = now() + retryDelay
        retryDelay = min(retryDelay * 2, Timing.retry.upperBound)
    }

    // MARK: Following

    private var mode: MatchMode {
        if let monitor, monitor.maxNits == nil { return .percent }
        return monitor?.settings.mode ?? .nits
    }

    private func target() -> UInt16? {
        guard let monitor, let nits = status.nits else { return nil }
        switch mode {
        case .nits:
            guard let maxNits = monitor.maxNits else { return nil }
            return Mapping(ratedMaxNits: maxNits, calibration: monitor.settings.nits)?
                .vcpValue(forNits: nits, monitorMax: monitor.max)
        case .percent:
            guard let slider else { return nil }
            return Mapping(percentWith: monitor.settings.percent)?
                .vcpValue(forNits: slider * 100, monitorMax: monitor.max)
        }
    }

    private func follow(_ target: UInt16) {
        checkIfDue()
        guard writesAllowed, status.syncOn, let monitor else { return }
        if target == monitor.value {
            if monitor.isConfirmed && status.problem == .notTaken {
                status.problem = nil
            }
            return
        }
        guard now() >= retryAt || status.problem == nil,
              now() - monitor.lastWrite >= Timing.betweenWrites
        else { return }
        write(target, to: monitor)
    }

    private func write(_ target: UInt16, to monitor: Monitor) {
        var monitor = monitor
        guard monitor.display.isConnected else { return lookAgain() }
        do {
            try monitor.display.sendBrightness(target)
        } catch {
            return lose(.noAnswer)
        }
        if monitor.isConfirmed { monitor.lastCheck = now() }
        monitor.isConfirmed = false
        monitor.written.append(target)
        monitor.value = target
        monitor.lastWrite = now()
        self.monitor = monitor
    }

    // MARK: Checking what the monitor really shows

    private func checkIfDue() {
        guard let monitor else { return }
        let interval: Double
        if monitor.foreign {
            interval = Timing.recheck
        } else if monitor.isConfirmed {
            interval = panelOpen ? Timing.checkWhilePanelOpen : Timing.checkWhileIdle
        } else if now() - monitor.lastWrite >= Timing.settle {
            interval = monitor.lastCheck < monitor.lastWrite ? 0 : Timing.recheck
        } else {
            interval = Timing.checkWhileChanging
        }
        if now() - monitor.lastCheck >= interval { check(monitor) }
    }

    private func check(_ monitor: Monitor) {
        var monitor = monitor
        guard monitor.display.isConnected else { return lookAgain() }
        guard let shown = try? monitor.display.readBrightness().current else { return lose(.noAnswer) }
        monitor.lastCheck = now()
        defer { self.monitor = monitor }

        // Not in charge of the monitor right now, so any value is fine.
        guard status.syncOn, writesAllowed, target() != nil else { return monitor.observed(shown, at: now()) }

        let sinceWrite = now() - monitor.lastWrite
        if shown == monitor.value {
            monitor.foreign = false
            // While values are still changing, this is no proof that the last one arrived.
            if !monitor.isConfirmed && sinceWrite >= Timing.settle {
                monitor.observed(shown, at: now())
                retryDelay = Timing.retry.lowerBound
                if status.problem == .notTaken { status.problem = nil }
            }
        } else if !monitor.isConfirmed && sinceWrite < Timing.giveUp
            && (shown == monitor.seen || monitor.written.contains(shown)) {
            monitor.foreign = false  // still catching up
        } else if !monitor.isConfirmed && recentConflicts.isEmpty
            && (shown == monitor.seen || monitor.written.suffix(4).contains(shown)) {
            // It ignored the last value, or the last few. Right after an outside change,
            // it is more likely that the other app put its own value back.
            monitor.observed(shown, at: now())
            status.problem = .notTaken
            waitBeforeRetry()
        } else if !monitor.foreign {
            monitor.foreign = true  // look once more before calling it a change by something else
        } else {
            monitor.observed(shown, at: now())
            // One change may come from the monitor's own buttons. After a second one, give way.
            conflicts = recentConflicts + [now()]
            if conflicts.count >= 2 {
                status.syncOn = false
                status.problem = .conflict
            }
        }
    }

    private var recentConflicts: [TimeInterval] { conflicts.filter { now() - $0 < Timing.conflictWindow } }

    // MARK: Reporting

    private func report() {
        func percent(_ value: UInt16?) -> Int? {
            guard let value, let max = monitor?.max else { return nil }
            return Int((Double(value) / Double(max) * 100).rounded())
        }
        status.mode = mode
        status.maxNitsUnknown = monitor.map { $0.maxNits == nil } ?? false
        status.builtInPercent = mode == .percent && status.nits != nil ? slider.map { Int(($0 * 100).rounded()) } : nil
        let unanswered = status.problem == .noAnswer ? silent : nil
        status.displayName = monitor?.display.name ?? unanswered?.name
        status.settingsKey = monitor?.display.settingsKey ?? unanswered?.key
        status.settings = monitor?.settings ?? unanswered?.settings ?? MonitorSettings()
        status.currentPercent = percent(monitor?.value)
        status.currentNits = monitor.flatMap { monitor in
            guard mode == .nits, let maxNits = monitor.maxNits else { return nil }
            return Mapping(ratedMaxNits: maxNits, calibration: monitor.settings.nits)?
                .nits(forPercent: Double(monitor.value) / Double(monitor.max) * 100)
        }
        status.targetPercent = percent(target())
        if status.nits == nil || (mode == .percent && slider == nil) {
            if status.syncOn && status.problem == nil { status.problem = .builtInOff }
        } else if status.problem == .builtInOff {
            status.problem = nil
        }
    }
}
