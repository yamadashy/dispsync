import XCTest
@testable import NitsCore

final class CalibrationTests: XCTestCase {
    private func percent(_ nits: Double, bright: Double = 0, dark: Double = 0) -> Double {
        Mapping(ratedMaxNits: 400, calibration: Calibration(bright: bright, dark: dark))!.percent(forNits: nits)!
    }

    func testNoCalibrationIsTheStraightLine() {
        for nits in [0, 1, 100, 399, 400, 600] as [Double] {
            XCTAssertEqual(percent(nits), Mapping(ratedMaxNits: 400)!.percent(forNits: nits)!, accuracy: 1e-9)
        }
    }

    func testEachEndMovesAlone() {
        XCTAssertEqual(percent(400, bright: -20), 80, accuracy: 1e-9)
        XCTAssertEqual(percent(0, bright: -20), 0, accuracy: 1e-9)
        XCTAssertEqual(percent(0, dark: 10), 10, accuracy: 1e-9)
        XCTAssertEqual(percent(400, dark: 10), 100, accuracy: 1e-9)
        XCTAssertEqual(percent(200, bright: -20, dark: 10), 45, accuracy: 1e-9)
    }

    func testCutsOffAtBothEnds() {
        XCTAssertEqual(percent(10, dark: -20), 0)
        XCTAssertEqual(percent(200, dark: -20), 40, accuracy: 1e-9)
        XCTAssertEqual(percent(390, bright: 20), 100)
        XCTAssertEqual(percent(500, bright: -20), 100, accuracy: 1e-9)
    }

    func testEveryAllowedSettingGivesARisingLine() {
        for bright in stride(from: -70.0, through: 100, by: 5) {
            for dark in stride(from: -200.0, through: 25, by: 5) {
                let values = stride(from: 0.0, through: 700, by: 10).map { percent($0, bright: bright, dark: dark) }
                XCTAssertEqual(values, values.sorted())
                XCTAssertTrue(values.allSatisfy { (0...100).contains($0) })
            }
        }
    }

    func testInverseRoundTripsUnderEveryAllowedSetting() {
        for bright in stride(from: -40.0, through: 40, by: 5) {
            for dark in stride(from: -25.0, through: 25, by: 5) {
                let mapping = Mapping(ratedMaxNits: 400, calibration: Calibration(bright: bright, dark: dark))!
                for value in stride(from: max(dark, 0), through: 100, by: 1) {
                    let nits = mapping.nits(forPercent: value)!
                    XCTAssertEqual(mapping.percent(forNits: nits)!, value, accuracy: 1e-9)
                }
            }
        }
    }

    func testInverseAtTheEnds() {
        func nits(_ value: Double, bright: Double = 0, dark: Double = 0) -> Double {
            Mapping(ratedMaxNits: 400, calibration: Calibration(bright: bright, dark: dark))!.nits(forPercent: value)!
        }
        XCTAssertEqual(nits(100), 400, accuracy: 1e-9)
        // Full brightness is reached early or late, depending on the bright end.
        XCTAssertEqual(nits(100, bright: 20), 1000 / 3, accuracy: 1e-9)
        XCTAssertEqual(nits(100, bright: -20), 500, accuracy: 1e-9)
        // Below the dark end's start, and where many nits give 0%.
        XCTAssertEqual(nits(5, dark: 10), 0)
        XCTAssertEqual(nits(0, dark: -20), 200.0 / 3, accuracy: 1e-9)
    }

    func testBadStoredValuesAreCleaned() {
        XCTAssertEqual(Calibration(bright: .nan, dark: .infinity), Calibration())
        XCTAssertEqual(Calibration(bright: 999, dark: -999), Calibration(bright: 100, dark: -200))
    }

    func testKnownModels() {
        XCTAssertEqual(knownMaxNits(ofDisplayNamed: "DELL U2723QE"), 400)
        XCTAssertNil(knownMaxNits(ofDisplayNamed: "LG"))
    }
}
