/// Maps luminance in nits to a monitor brightness of 0-100.
///
/// Two points make a straight line. After calibrating by eye, use 3-5 points and
/// the values between them are interpolated linearly.
public struct Mapping: Equatable {
    public struct Point: Equatable {
        public let nits: Double
        public let percent: Double
        public init(nits: Double, percent: Double) {
            self.nits = nits
            self.percent = percent
        }
    }

    public let points: [Point]

    /// Returns nil unless there are at least two points, nits strictly increase,
    /// and percent stays within 0-100 without decreasing.
    public init?(points: [Point]) {
        guard points.count >= 2,
              points.allSatisfy({ $0.nits.isFinite && $0.nits >= 0 && (0...100).contains($0.percent) }),
              zip(points, points.dropFirst()).allSatisfy({ $0.nits < $1.nits && $0.percent <= $1.percent })
        else { return nil }
        self.points = points
    }

    /// A straight line from 0 nits = 0 to the monitor's rated maximum = 100.
    public init?(ratedMaxNits: Double) {
        self.init(points: [Point(nits: 0, percent: 0), Point(nits: ratedMaxNits, percent: 100)])
    }

    /// Clamps outside the first and last points. Returns nil for negative or non-finite nits.
    public func percent(forNits nits: Double) -> Double? {
        guard nits.isFinite, nits >= 0 else { return nil }
        if nits <= points[0].nits { return points[0].percent }
        for (low, high) in zip(points, points.dropFirst()) where nits <= high.nits {
            let fraction = (nits - low.nits) / (high.nits - low.nits)
            return low.percent + fraction * (high.percent - low.percent)
        }
        return points[points.count - 1].percent
    }

    /// The inverse of `percent(forNits:)`. Where many nits give the same percent, the lowest of them.
    /// Returns nil unless percent is within 0-100.
    public func nits(forPercent percent: Double) -> Double? {
        guard (0...100).contains(percent) else { return nil }
        if percent <= points[0].percent { return points[0].nits }
        for (low, high) in zip(points, points.dropFirst()) where percent <= high.percent {
            let fraction = (percent - low.percent) / (high.percent - low.percent)
            return low.nits + fraction * (high.nits - low.nits)
        }
        return points[points.count - 1].nits
    }

    /// The raw VCP value to write: percent scaled to the maximum the monitor reports.
    public func vcpValue(forNits nits: Double, monitorMax: UInt16) -> UInt16? {
        guard monitorMax > 0, let percent = percent(forNits: nits) else { return nil }
        let raw = (percent / 100 * Double(monitorMax)).rounded()
        return UInt16(min(max(raw, 0), Double(monitorMax)))
    }
}
