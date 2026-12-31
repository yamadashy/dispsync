// The Swift side of lyren-compare.sh, built with the unchanged Mapping and Calibration of NitsCore.
//   rows                  prints the inputs: LEVEL HEADROOM(times 2^23) BRIGHT DARK
//   answers < rows        prints what the Swift version gives: monitor value, nits as shown
import Foundation

@main struct Reference {
    static func main() {
        if CommandLine.arguments.dropFirst().first == "rows" { rows() } else { answers() }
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
