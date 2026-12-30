/// Dell's rated typical maximum in nits, or nil for a model that is not known.
public func knownMaxNits(ofDisplayNamed name: String) -> Double? {
    ["U2723QX", "U2723QE"].contains(where: name.contains) ? 400 : nil
}

/// A correction made by eye: how many percent to add at each end of the straight line.
/// Moving one end does not move the other.
public struct Calibration: Equatable {
    /// What the sliders in the settings offer.
    public static let brightRange = -40.0...40.0
    public static let darkRange = -25.0...25.0
    /// What the guided setup may find. It matches two levels between the ends, so the ends themselves can
    /// lie further out. The line still rises, whatever the two are.
    static let brightLimits = -70.0...100.0
    static let darkLimits = -200.0...25.0

    /// Added at the monitor's rated maximum.
    public let bright: Double
    /// Added at 0 nits. Negative values help, because a monitor at 0% still shines.
    public let dark: Double

    public init(bright: Double = 0, dark: Double = 0) {
        func clean(_ value: Double, _ range: ClosedRange<Double>) -> Double {
            value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : 0
        }
        self.bright = clean(bright, Self.brightLimits)
        self.dark = clean(dark, Self.darkLimits)
    }
}

extension Mapping {
    /// Percent mode: the monitor follows the built-in display's slider. The "nits" of this line
    /// are the slider's percentage, 0-100.
    public init?(percentWith calibration: Calibration) {
        self.init(ratedMaxNits: 100, calibration: calibration)
    }

    /// The line from (0 nits, dark) to (rated maximum, 100 + bright), cut off at 0% and 100%.
    public init?(ratedMaxNits: Double, calibration: Calibration) {
        guard ratedMaxNits.isFinite, ratedMaxNits > 0 else { return nil }
        let slope = (100 + calibration.bright - calibration.dark) / ratedMaxNits
        let start = calibration.dark >= 0
            ? Point(nits: 0, percent: calibration.dark)
            : Point(nits: -calibration.dark / slope, percent: 0)
        self.init(points: [start, Point(nits: (100 - calibration.dark) / slope, percent: 100)])
    }
}
