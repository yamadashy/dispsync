import Foundation

/// The table that turns each colour's values, 0-1, into what is sent to a display.
public struct GammaTable: Equatable {
    public var red: [Float]
    public var green: [Float]
    public var blue: [Float]

    public init(red: [Float], green: [Float], blue: [Float]) {
        (self.red, self.green, self.blue) = (red, green, blue)
    }

    /// The monitor's own curve, as a power.
    static let power = 2.2
    static let straight = GammaTable(red: [0, 1], green: [0, 1], blue: [0, 1])

    var channels: [[Float]] { [red, green, blue] }

    /// Scales this table, so a calibration in it is kept. The monitor's own curve is taken as a power
    /// of 2.2, with which one factor gives the same share of light at every grey.
    func tinted(_ tint: WhiteTint) -> GammaTable {
        func scale(_ channel: [Float], _ light: Double) -> [Float] {
            let factor = Float(pow(light, 1 / Self.power))
            return channel.map { $0 * factor }
        }
        let light = tint.light
        return GammaTable(
            red: scale(red, light.red), green: scale(green, light.green), blue: scale(blue, light.blue))
    }

    /// False for a broken table, or one that is dimmed so far that it is probably only passing.
    var isUsable: Bool {
        channels.allSatisfy { $0.count > 1 && $0.count == red.count && $0.allSatisfy(\.isFinite) }
            && channels.joined().max()! >= 0.5
    }

    /// Whether they are the same but for rounding. The number of entries may differ.
    func isClose(to other: GammaTable) -> Bool {
        func close(_ a: [Float], _ b: [Float]) -> Bool {
            guard a.count > 1, b.count > 1 else { return false }
            return a.indices.allSatisfy { index in
                // Less than the smallest slider step.
                abs(a[index] - Self.value(in: b, at: Float(index) / Float(a.count - 1))) < 0.0015
            }
        }
        return close(red, other.red) && close(green, other.green) && close(blue, other.blue)
    }

    /// What a channel makes of a value, 0-1, between its entries too.
    static func value(in channel: [Float], at value: Float) -> Float {
        let place = min(max(value, 0), 1) * Float(channel.count - 1)
        let low = min(Int(place), channel.count - 2)
        return channel[low] + (channel[low + 1] - channel[low]) * (place - Float(low))
    }

    /// The other way round: the value, 0-1, that a rising channel turns into this one.
    static func position(in channel: [Float], of value: Float) -> Float {
        guard let high = channel.firstIndex(where: { $0 >= value }) else { return 1 }
        guard high > 0 else { return 0 }
        let part = (value - channel[high - 1]) / (channel[high] - channel[high - 1])
        return (Float(high - 1) + part) / Float(channel.count - 1)
    }
}

/// A display whose gamma table can be changed.
public protocol GammaDisplay {
    /// Differs between all displays connected at one time.
    var id: String { get }
    var settingsKey: String { get }
    var isBuiltIn: Bool { get }
    func readTable() throws -> GammaTable
    func writeTable(_ table: GammaTable) throws
}
