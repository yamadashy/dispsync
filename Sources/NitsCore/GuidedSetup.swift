import Foundation

/// The steps of the guided setup, and what each asks of the displays.
///
/// It holds no display and saves nothing: `demand` and `tint` say what the displays are to show now, and
/// `ended` is called exactly once. Whatever the end, the caller drops the demand, which puts everything back,
/// and only `.use` brings settings to save.
public final class GuidedSetup {
    public enum Step: Int, CaseIterable { case welcome, white, bright, dark, done }

    public enum End: Equatable {
        /// Declined before anything was changed.
        case later
        case cancelled
        case use(MonitorSettings)
    }

    public private(set) var step = Step.welcome
    public private(set) var isFinished = false
    /// For the white step.
    public private(set) var picker: WhitePicker
    /// While the owner looks at the old values, in the last step.
    public private(set) var showsBefore = false
    /// Matched so far. Not saved.
    public private(set) var settings: MonitorSettings

    private let monitorID: String
    private let mode: MatchMode
    private let maxNits: Double?
    private let before: MonitorSettings
    private let ended: (End) -> Void
    private var reading: SetupStatus?
    /// The bright match, kept while the dark one is made.
    private var bright: SetupLevels.Match?
    /// The calibration that the dark step began with, for going back.
    private var afterBright = Calibration()

    /// `settings` are the monitor's present ones.
    public init(for monitor: MonitorStatus, settings: MonitorSettings, ended: @escaping (End) -> Void) {
        monitorID = monitor.id
        mode = Self.mode(of: monitor, settings)
        maxNits = knownMaxNits(ofDisplayNamed: monitor.name)
        (before, self.settings, self.ended) = (settings, settings, ended)
        picker = WhitePicker(start: settings.white) { _ in }
    }

    // MARK: What the displays are to do

    /// Nil in the first step, when nothing may be written.
    public var demand: SetupDemand? {
        guard !isFinished, step != .welcome else { return nil }
        let level: SetupLevels.Level? = switch step {
        case .bright: .bright
        case .dark: .dark
        default: nil
        }
        return SetupDemand(
            monitorID: monitorID, settings: settings, showsBefore: showsBefore,
            builtInNits: level.map { SetupLevels.nits($0, maxNits: maxNits, mode: mode) })
    }

    /// The tint to show instead of the saved one, or nil for that one. The picker draws its patches
    /// over whatever tint is in place, so it needs none.
    public var tint: WhiteTint? {
        guard !isFinished, !showsBefore, step.rawValue > Step.white.rawValue else { return nil }
        return settings.white
    }

    /// What the engine reports. Needed for the arrows and for leaving the brightness steps.
    /// A late report about another step's level does not count.
    public func update(_ status: SetupStatus?) {
        reading = status.flatMap { $0.builtInNits == demand?.builtInNits ? $0 : nil }
    }

    /// False until the built-in display has reached the step's level.
    public var isReady: Bool {
        switch step {
        case .bright, .dark: reading?.isSettled == true && reading?.share != nil
        default: true
        }
    }

    /// The monitor's brightness, 0-100, in the brightness steps.
    public var percent: Double? {
        guard step == .bright || step == .dark, let share = reading?.share else { return nil }
        return SetupLevels.percent(calibration, at: share)
    }

    // MARK: What the owner does

    /// Return, or the step's main button. The white step goes on by itself, with `choose`.
    public func next() {
        guard !isFinished, isReady else { return }
        switch step {
        case .welcome:
            restart()
        case .white:
            break
        case .bright:
            guard let share = reading?.share else { return }
            bright = SetupLevels.Match(share: share, percent: SetupLevels.percent(calibration, at: share))
            afterBright = calibration
            enter(.dark)
        case .dark:
            enter(.done)
        case .done:
            end(.use(settings))
        }
    }

    public func choose(_ place: WhitePicker.Place) {
        guard !isFinished, step == .white else { return }
        picker.choose(place)
        guard picker.stage == .result else { return }
        settings.white = picker.best
        enter(.bright)
    }

    /// One step of the monitor's brightness: 1 is brighter, -1 darker. Nothing happens at the end of the range.
    public func nudge(_ direction: Int) {
        guard !isFinished, isReady, let reading, let share = reading.share, let shown = percent else { return }
        // From what the monitor really shows, so that every press can be seen.
        let next = ((shown / reading.unit).rounded() + Double(direction)) * reading.unit
        guard (-0.001...100.001).contains(next) else { return }
        let match = SetupLevels.Match(share: share, percent: next)
        let new = switch step {
        case .bright: SetupLevels.movingBright(of: calibration, to: match)
        case .dark: bright.flatMap { SetupLevels.moving(calibration, to: match, keeping: $0) }
        default: Calibration?.none
        }
        if let new { calibration = new }
    }

    public func back() {
        guard !isFinished else { return }
        switch step {
        case .welcome: break
        case .white: if !picker.back() { enter(.welcome) }
        case .bright: restart()
        case .dark:
            calibration = afterBright
            enter(.bright)
        case .done: enter(.dark)
        }
    }

    /// From the first round, with the old values.
    public func startOver() {
        guard !isFinished, step != .welcome else { return }
        restart()
    }

    public func showBefore(_ on: Bool) {
        guard !isFinished, step == .done else { return }
        showsBefore = on
    }

    /// Esc, the Later button, or something that makes going on impossible.
    public func leave() { end(step == .welcome ? .later : .cancelled) }

    // MARK: -

    private var calibration: Calibration {
        get { mode == .nits ? settings.nits : settings.percent }
        set { if mode == .nits { settings.nits = newValue } else { settings.percent = newValue } }
    }

    private func restart() {
        settings = before
        picker = WhitePicker(start: before.white) { _ in }
        enter(.white)
    }

    private func enter(_ new: Step) {
        step = new
        showsBefore = false
        reading = nil
    }

    private func end(_ end: End) {
        guard !isFinished else { return }
        isFinished = true
        ended(end)
    }

    private static func mode(of monitor: MonitorStatus, _ settings: MonitorSettings) -> MatchMode {
        monitor.maxNitsUnknown ? .percent : settings.mode
    }

    /// Takes over only what the setup matches, in case the rest was changed meanwhile.
    public static func merge(_ result: MonitorSettings, of monitor: MonitorStatus, into settings: inout MonitorSettings) {
        if mode(of: monitor, result) == .nits { settings.nits = result.nits } else { settings.percent = result.percent }
        settings.white = result.white
    }
}
