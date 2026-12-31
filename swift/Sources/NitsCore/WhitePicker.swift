import Foundation

/// Finds a monitor's white by letting the owner click the closest of nine patches, a few times over.
///
/// It holds no display and saves nothing itself: `finish` is called exactly once, with the chosen
/// tint, or with nil if everything is to stay as it was.
public final class WhitePicker {
    /// Together 19, so from 0 every tint in the range can be reached to within 1. Each round's grid also
    /// covers more than the half step the round before may have left. The last step is about the smallest
    /// difference that can be seen between two patches.
    public static let steps = [12.0, 5, 2]
    /// The reference's level, 0-1. Below white, so that the patches have room above them.
    public static let grey = 0.85

    /// Where a patch is in the grid. The best tint so far is at 0, 0.
    public struct Place: Hashable {
        /// -1 is warmer, 1 is cooler.
        public let column: Int
        /// -1 is greener, 1 is pinker.
        public let row: Int

        public init(column: Int, row: Int) { (self.column, self.row) = (column, row) }
        public static let centre = Place(column: 0, row: 0)
    }

    public struct Patch: Equatable {
        public let place: Place
        public let tint: WhiteTint
    }

    public enum Stage: Equatable {
        /// Counted from 0.
        case round(Int)
        case result
        case finished
    }

    public private(set) var stage = Stage.round(0)
    /// The best tint so far, and in the end the result.
    public private(set) var best: WhiteTint
    private let start: WhiteTint
    /// What each round began with.
    private var earlier: [WhiteTint] = []
    private let finish: (WhiteTint?) -> Void

    public init(start: WhiteTint, finish: @escaping (WhiteTint?) -> Void) {
        (self.start, best, self.finish) = (start, start, finish)
    }

    /// Row by row. Empty outside the rounds.
    public var patches: [Patch] {
        guard case .round(let round) = stage else { return [] }
        return Self.patches(around: best, step: Self.steps[round])
    }

    /// Up to nine. A patch past the end of the range moves to the end, and is left out if the patch
    /// beside it is there already.
    static func patches(around centre: WhiteTint, step: Double) -> [Patch] {
        var patches: [Patch] = []
        for row in -1...1 {
            for column in -1...1 {
                let tint = WhiteTint(cool: centre.cool + Double(column) * step, pink: centre.pink + Double(row) * step)
                guard column == 0 || tint.cool != centre.cool, row == 0 || tint.pink != centre.pink else { continue }
                patches.append(Patch(place: Place(column: column, row: row), tint: tint))
            }
        }
        return patches
    }

    /// The patch beside this one, or this one at the edge. For the arrow keys.
    public func place(from place: Place, columns: Int, rows: Int) -> Place {
        let next = Place(column: place.column + columns, row: place.row + rows)
        return patches.contains { $0.place == next } ? next : place
    }

    /// Goes on to the next round, or to the result.
    public func choose(_ place: Place) {
        guard case .round(let round) = stage, let patch = patches.first(where: { $0.place == place }) else { return }
        earlier.append(best)
        best = patch.tint
        stage = round + 1 < Self.steps.count ? .round(round + 1) : .result
    }

    /// Goes back one round. Returns false if this is the first.
    public func back() -> Bool {
        guard stage != .finished, let last = earlier.popLast() else { return false }
        (stage, best) = (.round(earlier.count), last)
        return true
    }

    public func startOver() {
        guard stage != .finished else { return }
        earlier = []
        (stage, best) = (.round(0), start)
    }

    /// Only the result can be used.
    public func use() {
        guard stage == .result else { return }
        end(best)
    }

    public func cancel() { end(nil) }

    private func end(_ tint: WhiteTint?) {
        guard stage != .finished else { return }
        stage = .finished
        finish(tint)
    }
}

/// Finds the values to draw on a monitor so that it shows a grey as a tint would make it.
public struct TintPreview {
    /// The monitor's table without a tint, which the chosen tint would be applied to.
    private let base: GammaTable
    /// The table in place, which everything drawn goes through. It may hold a tint already.
    private let shown: GammaTable

    public init(base: GammaTable, shown: GammaTable) { (self.base, self.shown) = (base, shown) }

    /// For when no table is to be read or changed.
    public static let straight = TintPreview(base: .straight, shown: .straight)

    /// The values, 0-1, for each tint. All have the same luminance: that of `grey` with the tint
    /// `centre`, or less if a patch could not reach it.
    public func colours(
        _ tints: [WhiteTint], asBrightAs centre: WhiteTint, grey: Double
    ) -> [(red: Double, green: Double, blue: Double)] {
        /// What is to be sent to the monitor.
        func output(_ tint: WhiteTint) -> [Double] {
            base.tinted(tint).channels.map { Double(GammaTable.value(in: $0, at: Float(grey))) }
        }
        let outputs = tints.map(output)
        let tops = shown.channels.map { Double($0.last ?? 1) }
        var luminance = Self.luminance(output(centre))
        for output in outputs {
            let room = zip(tops, output).map { $1 > 0 ? $0 / $1 : .infinity }.min()!
            luminance = min(luminance, Self.luminance(output) * pow(room, GammaTable.power))
        }
        return outputs.map { output in
            // One factor for all three, so the colour stays that of the tint.
            let own = Self.luminance(output)
            let factor = own > 0 ? pow(luminance / own, 1 / GammaTable.power) : 1
            let drawn = zip(shown.channels, output).map {
                Double(GammaTable.position(in: $0, of: Float($1 * factor)))
            }
            return (drawn[0], drawn[1], drawn[2])
        }
    }

    /// Of an output to the monitor, with the weights of sRGB.
    static func luminance(_ output: [Double]) -> Double {
        zip([0.2126, 0.7152, 0.0722], output).reduce(0) { $0 + $1.0 * pow(max($1.1, 0), GammaTable.power) }
    }
}
