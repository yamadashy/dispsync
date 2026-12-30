import Foundation

/// What the monitor is matched to: the built-in display's luminance, or its slider percentage.
public enum MatchMode: String, CaseIterable {
    case nits
    case percent
}

/// One connected external monitor, as last seen.
public struct MonitorStatus: Equatable, Identifiable {
    public let id: String
    public var settingsKey: String
    /// Numbered if another monitor has the same name.
    public var name: String
    public var settings = MonitorSettings()
    /// The mode in use. It is percent for a monitor without a known maximum, whatever was chosen.
    public var mode = MatchMode.nits
    public var maxNitsUnknown = false
    /// Nil while the monitor does not answer.
    public var currentPercent: Int?
    /// The same in the monitor's own DDC/CI units, from 0 to `maxValue`.
    public var value: Int?
    public var maxValue: Int?
    /// An estimate of what the monitor shows, from its rated maximum and the calibration.
    public var currentNits: Double?
    public var targetPercent: Int?
    public var problem: SyncStatus.Problem?

    public init(id: String, settingsKey: String, name: String) {
        (self.id, self.settingsKey, self.name) = (id, settingsKey, name)
    }
}

public struct SyncStatus: Equatable {
    public enum Problem: Equatable {
        case builtInOff
        case notConnected
        /// A display is there, but there is no DDC/CI connection to it.
        case unsupported
        case noAnswer
        case notTaken
        /// Something else kept changing the monitor, so it is left alone.
        case conflict
    }

    public var syncOn = false
    public var nits: Double?
    /// The built-in display's slider. Nil while that display is off or gone, but not when
    /// only the slider has turned it dark.
    public var builtInPercent: Int?
    public var monitors: [MonitorStatus] = []
    /// What concerns all monitors. Each has its own besides.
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
    public var port: String { real.port }
    public var isConnected: Bool { real.isConnected }
    public func readBrightness() throws -> (current: UInt16, max: UInt16) { try real.readBrightness() }
    public func sendBrightness(_ value: UInt16) throws { throw Failure("no-write mode: \(value) was not sent") }
}

/// Keeps every DDC/CI monitor in step with the built-in display.
///
/// Call everything from one serial queue. Each `tick` looks at the newest luminance and
/// does at most one write per monitor, so writes never overlap and nothing old is ever queued.
/// The panel's sliders write through here too.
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
        /// Monitors may show up one after another once displays have changed.
        static let keepLooking = 10.0
        static let retry = 2.0...30.0
        static let conflictWindow = 600.0
    }

    /// What is known about a monitor that answers.
    private struct Link {
        let max: UInt16
        /// What it should be showing: the last value read or written.
        var value: UInt16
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

    private struct Monitor {
        let id: String
        var display: AdjustableDisplay
        /// Nil for a model that is not known.
        let maxNits: Double?
        var settings: MonitorSettings
        /// Nil while it does not answer.
        var link: Link?

        var mode: MatchMode { maxNits == nil ? .percent : settings.mode }
    }

    private struct Backoff {
        var retryAt = -Double.infinity
        var delay = Timing.retry.lowerBound
    }

    public private(set) var status = SyncStatus()

    private let writesAllowed: Bool
    private let readNits: () -> Double?
    private let readSlider: () -> Double?
    private let findDisplays: () throws -> [AdjustableDisplay]
    private let hasOtherScreen: () -> Bool
    private let loadSettings: (String, Bool) -> MonitorSettings
    private let now: () -> TimeInterval

    private let writeSlider: (Double) -> Void

    private var slider: Double?
    /// What a monitor's slider asked for and is still to be written. Only the newest.
    private var wanted: [String: UInt16] = [:]
    /// What the sliders have just written, so that a late report of it is not taken for another app's.
    private var ownWrites: [String: (values: [UInt16], at: TimeInterval)] = [:]
    private var panelOpen = false
    private var asleep = false
    private var monitors: [Monitor] = []
    /// Why there is no monitor.
    private var screenProblem: SyncStatus.Problem?
    private var scanAt = -Double.infinity
    private var scanUntil = -Double.infinity
    // By monitor. These outlast a monitor being looked for again.
    private var problems: [String: SyncStatus.Problem] = [:]
    private var backoffs: [String: Backoff] = [:]
    private var conflicts: [String: [TimeInterval]] = [:]
    private var lastNitsChange = -Double.infinity

    /// `readNits` and `readSlider` return nil when the built-in display is off or gone.
    /// `readSlider` gives the system's brightness slider, 0-1, and `writeSlider` sets it. `hasOtherScreen` tells whether
    /// any screen besides the built-in one is there, with or without DDC/CI. `loadSettings` gets
    /// a monitor's settings key and whether its model is known.
    public init(
        writesAllowed: Bool,
        readNits: @escaping () -> Double?, readSlider: @escaping () -> Double? = { nil },
        writeSlider: @escaping (Double) -> Void = { _ in },
        findDisplays: @escaping () throws -> [AdjustableDisplay],
        hasOtherScreen: @escaping () -> Bool = { false },
        loadSettings: @escaping (String, Bool) -> MonitorSettings = { _, _ in MonitorSettings() },
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.writesAllowed = writesAllowed
        self.readNits = readNits
        self.readSlider = readSlider
        self.writeSlider = writeSlider
        self.findDisplays = findDisplays
        self.hasOtherScreen = hasOtherScreen
        self.loadSettings = loadSettings
        self.now = now
    }

    // MARK: What the owner does

    /// Turning sync on again also resumes monitors that were left alone.
    public func setSync(_ on: Bool) {
        status.syncOn = on
        problems = [:]
        conflicts = [:]
        screenProblem = nil
        wanted = [:]
        lookAgain()
    }

    /// A slider was moved. `value` is a percentage for the built-in display and DDC/CI units
    /// for a monitor. A monitor's is written by `tick`, at the rate syncing writes at.
    public func setBrightness(_ value: Double, of target: SliderTarget) {
        guard writesAllowed, !asleep, value.isFinite else { return }
        switch target {
        case .builtIn:
            guard isBuiltInAdjustable(nits: readNits(), slider: readSlider()) else { return }
            writeSlider(min(max(value / 100, 0), 1))
        case .monitor(let id):
            // With sync on, the monitor follows the built-in display.
            guard !status.syncOn, let link = monitors.first(where: { $0.id == id })?.link else { return }
            wanted[id] = UInt16(min(max(value.rounded(), 0), Double(link.max)))
        }
    }

    /// Off or gone there is nothing to set. Dark because its slider is at zero is not off.
    private func isBuiltInAdjustable(nits: Double?, slider: Double?) -> Bool {
        guard let slider else { return false }
        return (nits.map { $0.isFinite && $0 > 0 } ?? false) || slider == 0
    }

    /// The settings of the monitors with this key have changed.
    public func setSettings(_ new: MonitorSettings, for key: String) {
        for index in monitors.indices where monitors[index].display.settingsKey == key {
            monitors[index].settings = new
        }
    }

    /// Whether the panel or the settings window is on screen.
    public func setPanelOpen(_ open: Bool) {
        let opened = open && !panelOpen
        panelOpen = open
        // Without sync, nothing kept track of the monitors while the panel was closed.
        if opened && !status.syncOn { lookAgain() }
    }

    // MARK: What the system does

    /// A display came or went. An old handle may now lead to another monitor, so drop them all.
    public func displaysChanged() {
        wanted = [:]
        lookAgain()
        scanUntil = now() + Timing.keepLooking
    }

    public func willSleep() {
        asleep = true
        monitors = []
        wanted = [:]
    }

    public func didWake() {
        asleep = false
        displaysChanged()
        scanAt = now() + Timing.retry.lowerBound  // monitors need a moment
    }

    /// Seconds until the next `tick`, or nil if none is needed until something happens.
    public var nextTick: TimeInterval? {
        guard isActive else { return nil }
        if !wanted.isEmpty { return 0.05 }
        if status.nits == nil { return 1 }
        return now() - lastNitsChange < 2 ? 0.1 : 0.25
    }

    /// A slider's last value is written even if the panel closes right after.
    private var isActive: Bool { !asleep && (status.syncOn || panelOpen || !wanted.isEmpty) }

    public func tick() {
        guard isActive else { return }
        let nits = readNits().flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        if nits != status.nits { lastNitsChange = now() }
        status.nits = nits
        slider = readSlider().flatMap { (0...1).contains($0) ? $0 : nil }

        if isScanDue { scan() }
        for id in monitors.map(\.id) {
            // Looked up each time, because finding one monitor gone drops them all.
            guard let index = monitors.firstIndex(where: { $0.id == id }), monitors[index].link != nil else { continue }
            if status.syncOn, let target = target(monitors[index]) {
                follow(target, at: index)
                continue
            }
            writeWanted(at: index)
            // The write may have lost this monitor, or all of them.
            if let index = monitors.firstIndex(where: { $0.id == id }), monitors[index].link != nil { checkIfDue(index) }
        }
        wanted = wanted.filter { id, _ in monitors.contains { $0.id == id && $0.link != nil } }
        report()
    }

    // MARK: Finding the monitors

    private func lookAgain() {
        monitors = []
        scanAt = -.infinity
        backoffs = [:]
        report()
    }

    private var isScanDue: Bool {
        if (monitors.isEmpty || now() < scanUntil) && now() >= scanAt { return true }
        return monitors.contains { $0.link == nil && now() >= backoff($0.id).retryAt }
    }

    /// Finds the monitors there are now. Those already answering are kept as they are.
    private func scan() {
        scanAt = now() + Timing.lookForDisplay
        guard let displays = try? findDisplays(), !displays.isEmpty else {
            monitors = []
            screenProblem = hasOtherScreen() ? .unsupported : .notConnected
            return
        }
        screenProblem = nil
        // Known models first, then always in the same order.
        func order(_ display: AdjustableDisplay) -> (Int, String, String) {
            (knownMaxNits(ofDisplayNamed: display.name) == nil ? 1 : 0, display.id, display.port)
        }
        monitors = displays.sorted { order($0) < order($1) }.map { display in
            let id = "\(display.id)@\(display.port)"
            let old = monitors.first { $0.id == id }
            if let old, old.link != nil { return old }
            let maxNits = knownMaxNits(ofDisplayNamed: display.name)
            var monitor = Monitor(
                id: id, display: display, maxNits: maxNits,
                settings: old?.settings ?? loadSettings(display.settingsKey, maxNits != nil))
            guard now() >= backoff(id).retryAt else { return monitor }
            if let (current, max) = try? display.readBrightness() {
                monitor.link = Link(max: max, value: current, seen: current, lastCheck: now())
                // A slider's write may still be on its way, so expect that and not what was just read.
                if let own = recentOwnWrite(id), let last = own.values.last {
                    monitor.link?.value = last
                    monitor.link?.written = own.values
                    monitor.link?.lastWrite = own.at
                    monitor.link?.isConfirmed = false
                }
                if problems[id] == .noAnswer { problems[id] = nil }
            } else {
                fail(id, .noAnswer)
                waitBeforeRetry(id)
            }
            return monitor
        }
    }

    /// The conflict message stays until the owner turns sync on again.
    private func fail(_ id: String, _ problem: SyncStatus.Problem) {
        if problems[id] != .conflict { problems[id] = problem }
    }

    /// Drops the connection to a monitor and waits longer each time, until a write is confirmed.
    private func lose(_ index: Int) {
        monitors[index].link = nil
        wanted[monitors[index].id] = nil
        fail(monitors[index].id, .noAnswer)
        waitBeforeRetry(monitors[index].id)
    }

    private func backoff(_ id: String) -> Backoff { backoffs[id] ?? Backoff() }

    private func waitBeforeRetry(_ id: String) {
        var backoff = backoff(id)
        backoff.retryAt = now() + backoff.delay
        backoff.delay = min(backoff.delay * 2, Timing.retry.upperBound)
        backoffs[id] = backoff
    }

    // MARK: Following

    private func target(_ monitor: Monitor) -> UInt16? {
        guard let link = monitor.link, let nits = status.nits else { return nil }
        switch monitor.mode {
        case .nits:
            guard let maxNits = monitor.maxNits else { return nil }
            return Mapping(ratedMaxNits: maxNits, calibration: monitor.settings.nits)?
                .vcpValue(forNits: nits, monitorMax: link.max)
        case .percent:
            guard let slider else { return nil }
            return Mapping(percentWith: monitor.settings.percent)?
                .vcpValue(forNits: slider * 100, monitorMax: link.max)
        }
    }

    private func follow(_ target: UInt16, at index: Int) {
        let id = monitors[index].id
        checkIfDue(index)
        // The check may have lost this monitor, or all of them.
        guard writesAllowed, status.syncOn, monitors.indices.contains(index), monitors[index].id == id,
              let link = monitors[index].link, problems[id] != .conflict
        else { return }
        if target == link.value {
            if link.isConfirmed && problems[id] == .notTaken { problems[id] = nil }
            return
        }
        guard now() >= backoff(id).retryAt || problems[id] == nil,
              now() - link.lastWrite >= Timing.betweenWrites
        else { return }
        write(target, at: index)
    }

    private func recentOwnWrite(_ id: String) -> (values: [UInt16], at: TimeInterval)? {
        ownWrites[id].flatMap { now() - $0.at < Timing.giveUp ? $0 : nil }
    }

    private func writeWanted(at index: Int) {
        let id = monitors[index].id
        guard writesAllowed, !status.syncOn, let value = wanted[id], let link = monitors[index].link else { return }
        if value != link.value {
            guard now() - link.lastWrite >= Timing.betweenWrites else { return }
            ownWrites[id] = ((recentOwnWrite(id)?.values ?? []) + [value], now())
        }
        wanted[id] = nil
        if value != link.value { write(value, at: index) }
    }

    private func write(_ target: UInt16, at index: Int) {
        let display = monitors[index].display
        guard display.isConnected else { return displaysChanged() }
        do {
            try display.sendBrightness(target)
        } catch {
            return lose(index)
        }
        guard var link = monitors[index].link else { return }
        if link.isConfirmed { link.lastCheck = now() }
        link.isConfirmed = false
        link.written.append(target)
        link.value = target
        link.lastWrite = now()
        monitors[index].link = link
    }

    // MARK: Checking what a monitor really shows

    private func checkIfDue(_ index: Int) {
        guard let link = monitors[index].link else { return }
        let interval: Double
        if link.foreign {
            interval = Timing.recheck
        } else if link.isConfirmed {
            interval = panelOpen ? Timing.checkWhilePanelOpen : Timing.checkWhileIdle
        } else if now() - link.lastWrite >= Timing.settle {
            interval = link.lastCheck < link.lastWrite ? 0 : Timing.recheck
        } else {
            interval = Timing.checkWhileChanging
        }
        if now() - link.lastCheck >= interval { check(index) }
    }

    private func check(_ index: Int) {
        let monitor = monitors[index]
        let id = monitor.id
        guard var link = monitor.link else { return }
        guard monitor.display.isConnected else { return displaysChanged() }
        guard let shown = try? monitor.display.readBrightness().current else { return lose(index) }
        link.lastCheck = now()
        defer { monitors[index].link = link }

        // Not in charge of the monitor right now, so any value is fine.
        guard status.syncOn, writesAllowed, problems[id] != .conflict, target(monitor) != nil else {
            // It may not report what its slider just wrote yet.
            if !status.syncOn && !link.isConfirmed && now() - link.lastWrite < Timing.giveUp
                && shown != link.value && (shown == link.seen || link.written.contains(shown)) { return }
            return link.observed(shown, at: now())
        }

        let sinceWrite = now() - link.lastWrite
        let recent = (conflicts[id] ?? []).filter { now() - $0 < Timing.conflictWindow }
        if shown == link.value {
            link.foreign = false
            // While values are still changing, this is no proof that the last one arrived.
            if !link.isConfirmed && sinceWrite >= Timing.settle {
                link.observed(shown, at: now())
                backoffs[id] = nil
                if problems[id] == .notTaken { problems[id] = nil }
            }
        } else if !link.isConfirmed && sinceWrite < Timing.giveUp
            && (shown == link.seen || link.written.contains(shown)) {
            link.foreign = false  // still catching up
        } else if !link.isConfirmed && recent.isEmpty
            && (shown == link.seen || link.written.suffix(4).contains(shown)) {
            // It ignored the last value, or the last few. Right after an outside change,
            // it is more likely that the other app put its own value back.
            link.observed(shown, at: now())
            problems[id] = .notTaken
            waitBeforeRetry(id)
        } else if !link.foreign {
            link.foreign = true  // look once more before calling it a change by something else
        } else {
            link.observed(shown, at: now())
            // One change may come from the monitor's own buttons. After a second one, give way.
            conflicts[id] = recent + [now()]
            if recent.count >= 1 {
                problems[id] = .conflict
                // With no monitor left to sync, the switch goes off as well.
                if monitors.allSatisfy({ problems[$0.id] == .conflict }) { status.syncOn = false }
            }
        }
    }

    // MARK: Reporting

    private func report() {
        var count: [String: Int] = [:]
        status.monitors = monitors.map { monitor in
            let name = monitor.display.name
            count[name, default: 0] += 1
            var result = MonitorStatus(
                id: monitor.id, settingsKey: monitor.display.settingsKey,
                name: count[name]! > 1 ? "\(name) (\(count[name]!))" : name)
            result.settings = monitor.settings
            result.mode = monitor.mode
            result.maxNitsUnknown = monitor.maxNits == nil
            result.problem = problems[monitor.id]
            guard let link = monitor.link else { return result }
            func percent(_ value: UInt16) -> Int { Int((Double(value) / Double(link.max) * 100).rounded()) }
            // What its slider asks for counts at once, though the write may still wait its turn.
            let value = wanted[monitor.id] ?? link.value
            result.currentPercent = percent(value)
            (result.value, result.maxValue) = (Int(value), Int(link.max))
            result.targetPercent = target(monitor).map(percent)
            if monitor.mode == .nits, let maxNits = monitor.maxNits {
                result.currentNits = Mapping(ratedMaxNits: maxNits, calibration: monitor.settings.nits)?
                    .nits(forPercent: Double(value) / Double(link.max) * 100)
            }
            return result
        }
        status.builtInPercent = isBuiltInAdjustable(nits: status.nits, slider: slider)
            ? slider.map { Int(($0 * 100).rounded()) } : nil

        let off = status.nits == nil || (slider == nil && monitors.contains { $0.mode == .percent })
        status.problem = screenProblem ?? (off && status.syncOn ? .builtInOff : nil)
    }
}
