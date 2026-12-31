import Foundation

/// The two levels of the built-in display at which the guided setup compares the screens, and how the
/// calibration is worked out from them.
///
/// Both ends of the calibration's line act on every level between them: at a share `t` of the line, the
/// monitor gets `(100 + bright) * t + dark * (1 - t)` percent. So a match at one level is kept by turning
/// the line around it while the other level is being matched.
enum SetupLevels {
    enum Level: Equatable { case bright, dark }

    /// For a monitor with a known maximum: 70% and 20% of it, 280 and 80 nits at 400. The monitor then has
    /// room both ways: over the whole range of its slider, neither Bright nor Dark reaches 0% or 100% too early.
    /// For the others, 200 nits, which nearly any monitor reaches, and 50 nits, where text is still easy to read.
    static func nits(_ level: Level, maxNits: Double?, mode: MatchMode) -> Double {
        switch (mode, maxNits) {
        case (.nits, let maxNits?): maxNits * (level == .bright ? 0.7 : 0.2)
        default: level == .bright ? 200 : 50
        }
    }

    /// One level that the owner has matched.
    struct Match: Equatable {
        /// Where on the line it is, 0-1.
        var share: Double
        var percent: Double
    }

    /// Closer together than this, two matches do not tell the slope of the line.
    static let apart = 0.12

    static func percent(_ calibration: Calibration, at share: Double) -> Double {
        min(max((100 + calibration.bright) * share + calibration.dark * (1 - share), 0), 100)
    }

    /// Moves only the bright end. Nil if that is out of reach.
    static func movingBright(of old: Calibration, to match: Match) -> Calibration? {
        guard match.share > 0 else { return nil }
        return checked((match.percent - old.dark * (1 - match.share)) / match.share - 100, old.dark)
    }

    /// Moves the dark level and keeps the bright one, which takes both ends. Nil if that is out of reach.
    static func moving(_ old: Calibration, to dark: Match, keeping bright: Match) -> Calibration? {
        guard bright.share - dark.share >= apart else {
            guard dark.share < 1 else { return nil }
            return checked(old.bright, (dark.percent - (100 + old.bright) * dark.share) / (1 - dark.share))
        }
        let slope = (bright.percent - dark.percent) / (bright.share - dark.share)
        let start = dark.percent - slope * dark.share
        return checked(start + slope - 100, start)
    }

    private static func checked(_ bright: Double, _ dark: Double) -> Calibration? {
        guard Calibration.brightLimits.contains(bright), Calibration.darkLimits.contains(dark) else { return nil }
        return Calibration(bright: bright, dark: dark)
    }
}

/// Brings the built-in display to a level in nits by its slider, and then keeps it still. Only the slider can be
/// set, and how many nits it gives differs between Macs, so it is moved, measured, and moved again.
struct LevelHold {
    /// Differences are ratios, as natural logarithms: about 5% and 12%.
    private static let close = 0.05
    private static let drift = 0.12
    private static let settle = 0.5
    /// Readings this close together mean that the display is at rest. They wander by about 2% while HDR content
    /// comes or goes, because the backlight and the headroom are not read at the same instant.
    private static let atRest = 0.025
    /// A display that is too dim for the level, or does not follow, is taken as it is.
    private static let attempts = 5
    static let sliderRange = 0.05...1.0
    /// How far automatic brightness may move the slider before it is set back. Too little to be seen.
    private static let slip = 0.004
    /// More than that at once is a change by hand or of the room, which cannot be undone unseen.
    private static let jump = 0.03
    /// After this many, macOS is not going to give in, so the slider is left alone.
    private static let setbacks = 40

    private enum Phase {
        case measuring(at: TimeInterval)
        case moving(from: Double, to: Double, start: TimeInterval, duration: TimeInterval)
        /// At rest with this slider and these nits. `offSince` is when the nits left them.
        case resting(slider: Double, nits: Double, offSince: TimeInterval?)
    }

    let nits: Double
    /// False while the display is being moved, also when a large change makes that necessary again.
    private(set) var isSettled = false
    private var phase = Phase.measuring(at: -.infinity)
    private var attempt = 0
    private var setBack = 0
    /// How steeply nits rise with the slider: nits ~ slider ^ steepness. Learned from the moves.
    private var steepness = 2.5
    private var last: (slider: Double, nits: Double)?
    private var recent: [(nits: Double, at: TimeInterval)] = []

    init(nits: Double) { self.nits = nits }

    /// The middle one of the last second's readings, so that a single odd one does not count.
    var steadyNits: Double? {
        recent.isEmpty ? nil : recent.map(\.nits).sorted()[recent.count / 2]
    }

    /// Call about ten times a second. Returns what to set the slider to, or nil to leave it.
    mutating func next(slider: Double, nits shown: Double?, now: TimeInterval) -> Double? {
        recent.removeAll { now - $0.at > (isSettled ? 1 : 0.45) }
        if let shown { recent.append((shown, now)) } else { recent = [] }

        switch phase {
        case .moving(let from, let to, let start, let duration):
            let part = min(max((now - start) / duration, 0), 1)
            if part >= 1 { phase = .measuring(at: now + Self.settle) }
            return from + (to - from) * part
        case .measuring(let time):
            guard now >= time else { return nil }
            guard let steady = steadyNits else {
                // Its slider is at zero, so there is nothing to measure yet.
                if slider < Self.sliderRange.lowerBound { move(from: slider, to: 0.3, now, 0.8) }
                return nil
            }
            guard spread < Self.atRest || now > time + 2 else { return nil }
            let current = max(slider, Self.sliderRange.lowerBound)
            if let last, abs(log(current / last.slider)) > 0.03 {
                steepness = min(max(log(steady / last.nits) / log(current / last.slider), 1), 6)
            }
            last = (current, steady)
            let off = log(nits / steady)
            guard abs(off) > Self.close, attempt < Self.attempts, !isAtEnd(slider, off) else {
                (isSettled, phase) = (true, .resting(slider: slider, nits: steady, offSince: nil))
                return nil
            }
            move(from: slider, to: current * exp(off / steepness), now, attempt == 0 ? 0.8 : 0.4)
            attempt += 1
            return nil
        case .resting(let still, let level, let offSince):
            guard let steady = steadyNits else { return nil }
            let slipped = abs(slider - still)
            if setBack < Self.setbacks, slipped > Self.slip {
                guard slipped <= Self.jump else { return prepareAgain(now) }
                setBack += 1
                return still
            }
            guard abs(log(steady / level)) > Self.drift else {
                phase = .resting(slider: still, nits: level, offSince: nil)
                return nil
            }
            if let offSince, now - offSince >= 1 { return prepareAgain(now) }
            phase = .resting(slider: still, nits: level, offSince: offSince ?? now)
            return nil
        }
    }

    private var spread: Double {
        let values = recent.map(\.nits)
        guard let low = values.min(), let high = values.max(), low > 0 else { return 0 }
        return log(high / low)
    }

    private mutating func prepareAgain(_ now: TimeInterval) -> Double? {
        (isSettled, attempt, last, phase) = (false, 0, nil, .measuring(at: now + Self.settle))
        return nil
    }

    private func isAtEnd(_ slider: Double, _ off: Double) -> Bool {
        off > 0 ? slider >= Self.sliderRange.upperBound - 0.001 : slider <= Self.sliderRange.lowerBound + 0.001
    }

    private mutating func move(from: Double, to: Double, _ now: TimeInterval, _ duration: TimeInterval) {
        let to = min(max(to, Self.sliderRange.lowerBound), Self.sliderRange.upperBound)
        phase = .moving(from: from, to: to, start: now, duration: duration)
    }
}
