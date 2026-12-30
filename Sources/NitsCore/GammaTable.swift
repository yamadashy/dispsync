import Foundation

/// The table that turns each colour's values, 0-1, into what is sent to a display.
public struct GammaTable: Equatable {
    public var red: [Float]
    public var green: [Float]
    public var blue: [Float]

    public init(red: [Float], green: [Float], blue: [Float]) {
        (self.red, self.green, self.blue) = (red, green, blue)
    }

    /// Scales this table, so a calibration in it is kept. The monitor's own curve is taken as a power
    /// of 2.2, with which one factor gives the same share of light at every grey.
    func tinted(_ tint: WhiteTint) -> GammaTable {
        func scale(_ channel: [Float], _ light: Double) -> [Float] {
            let factor = Float(pow(light, 1 / 2.2))
            return channel.map { $0 * factor }
        }
        let light = tint.light
        return GammaTable(
            red: scale(red, light.red), green: scale(green, light.green), blue: scale(blue, light.blue))
    }

    /// False for a broken table, or one that is dimmed so far that it is probably only passing.
    var isUsable: Bool {
        let channels = [red, green, blue]
        return channels.allSatisfy { $0.count > 1 && $0.count == red.count && $0.allSatisfy(\.isFinite) }
            && channels.joined().max()! >= 0.5
    }

    /// Whether they are the same but for rounding. The number of entries may differ.
    func isClose(to other: GammaTable) -> Bool {
        func close(_ a: [Float], _ b: [Float]) -> Bool {
            guard a.count > 1, b.count > 1 else { return false }
            return a.indices.allSatisfy { index in
                let place = Float(index) / Float(a.count - 1) * Float(b.count - 1)
                let low = min(Int(place), b.count - 2)
                let value = b[low] + (b[low + 1] - b[low]) * (place - Float(low))
                return abs(a[index] - value) < 0.0015  // less than the smallest slider step
            }
        }
        return close(red, other.red) && close(green, other.green) && close(blue, other.blue)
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
