// The Swift side of lyren-compare.sh, built with the unchanged Mapping and Calibration of NitsCore.
//   rows                  prints the inputs: LEVEL HEADROOM(times 2^23) BRIGHT DARK
//   answers < rows        prints what the Swift version gives: monitor value, nits as shown
//   value-rows            prints more inputs, with "light" or "slider" before them. For a slider the level is its place in
//                         parts of 2^31, and the headroom does not count
//   values < value-rows   prints the values for some maximums of the monitor
import Foundation

@main struct Reference {
    static func main() {
        switch CommandLine.arguments.dropFirst().first {
        case "rows": rows()
        case "answers": answers()
        case "value-rows": valueRows()
        case "values": values()
        default: exit(2)
        }
    }

    static let maximums: [UInt16] = [1, 80, 100, 255, 600, 65535]

    static func values() {
        while let row = readLine() {
            let word = row.split(separator: " "), field = word.dropFirst().map { Double($0)! }
            let calibration = Calibration(bright: field[2], dark: field[3])
            let isLight = word[0] == "light"
            let line = isLight ? Mapping(ratedMaxNits: 400, calibration: calibration)! : Mapping(percentWith: calibration)!
            let nits = isLight ? field[0] / 65536 / max(Double(Float(field[1] / 8_388_608)), 1) : field[0] / 2_147_483_648 * 100
            print(maximums.map { "\(line.vcpValue(forNits: nits, monitorMax: $0)!)" }.joined(separator: " "))
        }
    }

    /// Both sides of the edges between two values, for each maximum and for both sources.
    static func valueRows() {
        let calibrations = ["0 0", "28.88 11.59", "-20 10", "40 -25", "-40 25", "-70 -200", "100 25", "-2 2"]
        for calibration in calibrations {
            let part = calibration.split(separator: " ").map { Double($0)! }
            for max in maximums.map(Int.init) {
                for edge in stride(from: 0, to: max, by: max > 600 ? 997 : 1) {
                    /// Where the line gives this edge, if 1 is its end.
                    let at = ((Double(edge) + 0.5) / Double(max) * 100 - part[1]) / (100 + part[0] - part[1])
                    guard at >= 0, at <= 1 else { continue }
                    for step in -2...2 {
                        print("light", Swift.max(0, Int((at * 400 * 2 * 65536).rounded()) + step), 16_777_216, calibration)
                        // macOS gives a Float. Below 1/256 not every one is a whole number of parts.
                        let place = Float(at) + Float(at).ulp * Float(step)
                        if place >= 1 / 256, place <= 1 { print("slider", Int(place * 2_147_483_648), 8_388_608, calibration) }
                    }
                }
            }
            for place in [0, 1 << 23, 1 << 30, 1 << 31] { print("slider", place, 8_388_608, calibration) }
        }
    }

    static func answers() {
        while let row = readLine() {
            let field = row.split(separator: " ").map { Double($0)! }
            // As in BuiltInDisplay: the level over 65536, and a headroom of at least 1.
            let nits = field[0] / 65536 / max(Double(Float(field[1] / 8_388_608)), 1)
            let line = Mapping(ratedMaxNits: 400, calibration: Calibration(bright: field[2], dark: field[3]))!
            print(line.vcpValue(forNits: nits, monitorMax: 100)!, String(format: "%.1f", nits))
        }
    }

    static func rows() {
        let calibrations = ["0 0", "28.87789462120787 11.58603040260635", "-20 10", "40 -25", "-40 25", "-70 -200", "100 25"]
        func row(_ level: Double, _ headroom: Double, _ calibration: String) {
            guard level >= 1, level < 4_294_967_296 else { return }
            print(Int(level), Int(headroom * 8_388_608), calibration)
        }
        for calibration in calibrations {
            // The range in steps of a tenth of a nit, past both clamps.
            for tenth in 0...6500 { row((Double(tenth) * 6553.6).rounded(), 1, calibration) }
            // Both sides of every rounding edge, with and without HDR.
            let part = calibration.split(separator: " ").map { Double($0)! }
            for headroom in [1, 1.5, 2, 3.2, 16].map({ Double(Float($0)) }) {
                for edge in 0..<100 {
                    let nits = (Double(edge) + 0.5 - part[1]) / (100 + part[0] - part[1]) * 400
                    let level = (nits * headroom * 65536).rounded()
                    for step in -2...2 { row(level + Double(step), headroom, calibration) }
                }
            }
        }
        // Every quarter of a nit, where the shown tenth is a tie.
        for quarter in 1...2000 { row(Double(quarter) * 16384, 1, "0 0") }
        // Anything at all, from a fixed seed. Below 1 counts as 1.
        var seed: UInt64 = 1
        func next(_ limit: Double) -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(seed >> 11) / 9_007_199_254_740_992 * limit
        }
        for _ in 0..<20000 {
            row(next(1700 * 65536).rounded(), Double(Float(0.5 + next(16))), calibrations[Int(next(7))])
        }
        for level in [1.0, 65536, 4_294_967_295] { for headroom in [1.0, 16, 256] {
            for calibration in ["0 0", "100 -200", "100 25"] { row(level, headroom, calibration) }
        } }
    }
}
