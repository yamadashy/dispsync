import CoreGraphics

/// How one patch of the picker comes in. The drawing and the clicks both go by this, so a click during the
/// motion gets the patch that is seen there.
public struct PatchMotion: Equatable {
    /// How long the last round's patches take to leave before the next ones come. Together less than 0.4 s.
    public static let leaving = 0.14
    private static let spreading = 0.24
    private static let appearing = 0.2
    private static let apart = 0.025

    let start: CGRect
    let end: CGRect
    let delay: Double
    let duration: Double
    /// False for the patch that takes the place of the chosen one.
    let fades: Bool

    /// From the chosen patch of the last round, which has grown a little. `centre` is the patch with its color.
    public static func spread(from chosen: CGRect, to frames: [CGRect], centre: Int?) -> [PatchMotion] {
        frames.enumerated().map { index, frame in
            PatchMotion(
                start: index == centre ? grown(chosen) : chosen, end: frame, delay: leaving, duration: spreading,
                fades: index != centre)
        }
    }

    /// One after another.
    public static func appear(_ frames: [CGRect]) -> [PatchMotion] {
        frames.enumerated().map { index, frame in
            PatchMotion(
                start: frame.insetBy(dx: frame.width * 0.15, dy: frame.height * 0.15), end: frame,
                delay: Double(index) * apart, duration: appearing, fades: true)
        }
    }

    /// All at once where they are, for Reduce Motion. Only a sign that this is a new round.
    public static func still(_ frames: [CGRect]) -> [PatchMotion] {
        frames.map { PatchMotion(start: $0, end: $0, delay: 0, duration: 0.25, fades: true) }
    }

    public static func grown(_ frame: CGRect) -> CGRect { frame.insetBy(dx: -frame.width * 0.07, dy: -frame.height * 0.07) }

    public var length: Double { delay + duration }

    private func progress(_ time: Double) -> Double {
        let left = 1 - min(max((time - delay) / duration, 0), 1)
        return 1 - left * left * left
    }

    public func frame(at time: Double) -> CGRect {
        guard time < length else { return end }
        let part = progress(time)
        func between(_ from: CGFloat, _ to: CGFloat) -> CGFloat { from + (to - from) * part }
        return CGRect(
            x: between(start.minX, end.minX), y: between(start.minY, end.minY),
            width: between(start.width, end.width), height: between(start.height, end.height))
    }

    public func opacity(at time: Double) -> Double { time < delay ? 0 : fades ? progress(time) : 1 }

    /// The patch seen at a point. While they come out of one place, the centre one is on top.
    public static func patch(at point: CGPoint, of motions: [PatchMotion], centre: Int?, at time: Double) -> Int? {
        let hit = motions.indices.filter { motions[$0].opacity(at: time) > 0.1 && motions[$0].frame(at: time).contains(point) }
        return hit.first { $0 == centre } ?? hit.last
    }
}
