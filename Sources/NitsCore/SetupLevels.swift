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

/// Brings the built-in display to a level in nits by its slider and holds it there. Only the slider can be set,
/// and how many nits it gives differs between Macs, so it is moved, measured, and moved again.
struct LevelHold {
    /// Differences are ratios, as natural logarithms: about 5% and 12%.
    private static let close = 0.05
    private static let drift = 0.12
    private static let settle = 0.5
    /// A display that is too dim for the level, or does not follow, is taken as it is.
    private static let attempts = 5
    static let sliderRange = 0.05...1.0

    private enum Phase {
        case measuring(at: TimeInterval)
        case moving(from: Double, to: Double, start: TimeInterval, duration: TimeInterval)
        /// Since when it has been off the level, for example because automatic brightness moved it.
        case holding(offSince: TimeInterval?)
    }

    let nits: Double
    private(set) var isSettled = false
    private var phase = Phase.measuring(at: -.infinity)
    private var attempt = 0
    /// How steeply nits rise with the slider: nits ~ slider ^ steepness. Learned from the moves.
    private var steepness = 2.5
    private var last: (slider: Double, nits: Double)?

    init(nits: Double) { self.nits = nits }

    /// Call about ten times a second. Returns what to set the slider to, or nil to leave it.
    mutating func next(slider: Double, nits shown: Double?, now: TimeInterval) -> Double? {
        switch phase {
        case .moving(let from, let to, let start, let duration):
            let part = min(max((now - start) / duration, 0), 1)
            if part >= 1 { phase = .measuring(at: now + Self.settle) }
            return from + (to - from) * part
        case .measuring(let time):
            guard now >= time else { return nil }
            guard let shown else {
                // Its slider is at zero, so there is nothing to measure yet.
                if slider < Self.sliderRange.lowerBound { move(from: slider, to: 0.3, now, 0.8) }
                return nil
            }
            let current = max(slider, Self.sliderRange.lowerBound)
            if let last, abs(log(current / last.slider)) > 0.03 {
                steepness = min(max(log(shown / last.nits) / log(current / last.slider), 1), 6)
            }
            last = (current, shown)
            let off = log(nits / shown)
            guard abs(off) > Self.close, attempt < Self.attempts, !isAtEnd(slider, off) else {
                (isSettled, attempt, phase) = (true, 0, .holding(offSince: nil))
                return nil
            }
            move(from: slider, to: current * exp(off / steepness), now, attempt == 0 ? 0.8 : 0.4)
            attempt += 1
            return nil
        case .holding(let offSince):
            guard let shown else { return nil }
            let off = log(nits / shown)
            guard abs(off) > Self.drift, !isAtEnd(slider, off) else {
                phase = .holding(offSince: nil)
                return nil
            }
            guard let offSince else {
                phase = .holding(offSince: now)
                return nil
            }
            // Slowly, so that it does not show.
            if now - offSince >= 1 {
                move(from: slider, to: max(slider, Self.sliderRange.lowerBound) * exp(off / steepness), now, 1.5)
            }
            return nil
        }
    }

    private func isAtEnd(_ slider: Double, _ off: Double) -> Bool {
        off > 0 ? slider >= Self.sliderRange.upperBound - 0.001 : slider <= Self.sliderRange.lowerBound + 0.001
    }

    private mutating func move(from: Double, to: Double, _ now: TimeInterval, _ duration: TimeInterval) {
        let to = min(max(to, Self.sliderRange.lowerBound), Self.sliderRange.upperBound)
        phase = .moving(from: from, to: to, start: now, duration: duration)
    }
}
