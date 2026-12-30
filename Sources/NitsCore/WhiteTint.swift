import Foundation

/// A correction of a monitor's white made by eye, for both match modes.
public struct WhiteTint: Equatable {
    public static let range = -20.0...20.0

    /// Negative is warmer, positive is cooler.
    public let cool: Double
    /// Negative is greener, positive is pinker.
    public let pink: Double

    public init(cool: Double = 0, pink: Double = 0) {
        func clean(_ value: Double) -> Double {
            value.isFinite ? min(max(value, Self.range.lowerBound), Self.range.upperBound) : 0
        }
        self.cool = clean(cool)
        self.pink = clean(pink)
    }

    public var isNeutral: Bool { self == WhiteTint() }

    /// How much of each colour's light is left, 0-1. The strongest stays at 1, so nothing clips.
    ///
    /// Cool and warm move along daylight: from a 6500 K white, the ends are near 7950 K and 5550 K.
    /// Equal steps are equal ratios, so a step looks about the same anywhere on the slider.
    public var light: (red: Double, green: Double, blue: Double) {
        let cool = cool / Self.range.upperBound
        let pink = pink / Self.range.upperBound
        let green = 0.10 * cool - 0.12 * pink
        let blue = 0.28 * cool
        let top = max(0, green, blue)
        return (exp(-top), exp(green - top), exp(blue - top))
    }

    /// The luminance of white that is left, 0-1, with the weights of sRGB. A wide-gamut monitor differs slightly.
    public var luminance: Double {
        let light = light
        return 0.2126 * light.red + 0.7152 * light.green + 0.0722 * light.blue
    }
}
