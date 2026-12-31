import Foundation

/// The steps of the guided setup, and what each asks of the displays.
///
/// It holds no display and saves nothing: `demand` and `tint` say what the displays are to show now, and
/// `ended` is called exactly once. Whatever the end, the caller drops the demand, which puts everything back,
/// and only `.use` brings settings to save.
public final class GuidedSetup {
    public enum Step: Int, CaseIterable {
        case welcome, white
        /// Whether ordinary colors look the same too. Belongs to the color step.
        case check
        case bright, dark, done

        /// Which part of the setup this is, counted from 0, and how many there are.
        public var part: Int { rawValue > Step.white.rawValue ? rawValue - 1 : rawValue }
        public static let parts = allCases.count - 1
    }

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
    /// What the owner has set the monitor to in this step. Nil while it is where the step began.
    private var chosen: Double?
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
            builtInNits: level.map { SetupLevels.nits($0, maxNits: maxNits, mode: mode) }, percent: chosen)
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

    /// False until both displays are at rest at the step's level, and again if a large change moves them.
    public var isReady: Bool {
        switch step {
        case .bright, .dark: reading?.isSettled == true && reading?.share != nil
        default: true
        }
    }

    /// The monitor's brightness, 0-100, in the brightness steps. Only the owner moves it.
    public var percent: Double? { step == .bright || step == .dark ? chosen ?? reading?.percent : nil }

    // MARK: What the owner does

    /// Return, or the step's main button. The white step goes on by itself, with `choose`.
    public func next() {
        guard !isFinished, isReady else { return }
        switch step {
        case .welcome:
            restart()
        case .white:
            break
        case .check:
            enter(.bright)
        case .bright:
            bright = takeMatch()
            afterBright = calibration
            enter(.dark)
        case .dark:
            _ = takeMatch()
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
        enter(.check)
    }

    /// One press of an arrow: 1 is brighter, -1 darker. Nothing happens at the end of the range.
    ///
    /// It moves the monitor by about 2%, which is about what one can see, and by at least one of its own steps.
    public func nudge(_ direction: Int) {
        guard let reading, let shown = percent else { return }
        // The monitor may start between two places. Then the first press is a little longer, not shorter.
        let place = (shown / reading.unit - Double(direction) * 1e-6).rounded(direction > 0 ? .up : .down)
        move(toPlace: place + Double(direction) * max(1, (place * 0.02).rounded()))
    }

    /// The slider was dragged or clicked. Beyond what a calibration can reach, it stops there, like the arrows.
    public func move(to percent: Double) {
        guard let reading else { return }
        move(toPlace: (percent / reading.unit).rounded())
    }

    /// Places are whole steps of the monitor.
    private func move(toPlace wanted: Double) {
        guard !isFinished, isReady, let reading, let share = reading.share, let shown = percent else { return }
        let unit = reading.unit
        let place = (shown / unit).rounded()
        var next = min(max(wanted, 0), (100 / unit + 1e-6).rounded(.down))
        while next != place {
            let percent = min(next * unit, 100)
            if let new = solved(SetupLevels.Match(share: share, percent: percent)) {
                (calibration, chosen) = (new, percent)
                return
            }
            next += next < place ? 1 : -1
        }
    }

    private func solved(_ match: SetupLevels.Match) -> Calibration? {
        step == .bright
            ? SetupLevels.movingBright(of: calibration, to: match)
            : bright.flatMap { SetupLevels.moving(calibration, to: match, keeping: $0) }
    }

    /// The match as it is right now. The built-in display may have drifted a little since the last press, while
    /// the monitor stayed, so the calibration is worked out again.
    private func takeMatch() -> SetupLevels.Match? {
        guard let reading, let share = reading.share, let percent else { return nil }
        // Where the line gives the same monitor value anyway, rounding is no reason to move it.
        let line = SetupLevels.percent(calibration, at: share)
        if abs(line - percent) > reading.unit * 0.5 + 1e-6, let new = solved(.init(share: share, percent: percent)) {
            calibration = new
        }
        return SetupLevels.Match(share: share, percent: SetupLevels.percent(calibration, at: share))
    }

    public func back() {
        guard !isFinished else { return }
        switch step {
        case .welcome: break
        case .white: if !picker.back() { enter(.welcome) }
        case .check:
            settings = before
            _ = picker.back()
            enter(.white)
        case .bright: enter(.check)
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
        (reading, chosen) = (nil, nil)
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
