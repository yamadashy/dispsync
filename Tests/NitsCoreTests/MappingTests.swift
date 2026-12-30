import XCTest
@testable import NitsCore

final class MappingTests: XCTestCase {
    private let line = Mapping(ratedMaxNits: 400)!
    private let curve = Mapping(points: [
        .init(nits: 40, percent: 0), .init(nits: 100, percent: 20), .init(nits: 380, percent: 100),
    ])!

    func testStraightLine() {
        XCTAssertEqual(line.percent(forNits: 0), 0)
        XCTAssertEqual(line.percent(forNits: 100), 25)
        XCTAssertEqual(line.percent(forNits: 400), 100)
    }

    func testClampsAboveAndBelow() {
        XCTAssertEqual(line.percent(forNits: 1600), 100)
        XCTAssertEqual(curve.percent(forNits: 10), 0)
        XCTAssertEqual(curve.percent(forNits: 500), 100)
    }

    func testInterpolatesBetweenCalibrationPoints() {
        XCTAssertEqual(curve.percent(forNits: 70)!, 10, accuracy: 1e-9)
        XCTAssertEqual(curve.percent(forNits: 100)!, 20, accuracy: 1e-9)
        XCTAssertEqual(curve.percent(forNits: 240)!, 60, accuracy: 1e-9)
    }

    func testInverseRoundTrips() {
        for nits in [0, 1, 56, 200, 399, 400] as [Double] {
            XCTAssertEqual(line.nits(forPercent: line.percent(forNits: nits)!)!, nits, accuracy: 1e-9)
        }
        for nits in [40, 70, 100, 240, 380] as [Double] {
            XCTAssertEqual(curve.nits(forPercent: curve.percent(forNits: nits)!)!, nits, accuracy: 1e-9)
        }
    }

    func testInverseAboveTheRatedMaximumStaysThere() {
        XCTAssertEqual(line.nits(forPercent: line.percent(forNits: 1600)!), 400)
    }

    func testInverseOfAFlatPartIsItsLowestNits() {
        let flat = Mapping(points: [
            .init(nits: 0, percent: 10), .init(nits: 50, percent: 10), .init(nits: 100, percent: 40),
            .init(nits: 200, percent: 40), .init(nits: 300, percent: 90), .init(nits: 400, percent: 90),
        ])!
        XCTAssertEqual(flat.nits(forPercent: 0), 0)
        XCTAssertEqual(flat.nits(forPercent: 10), 0)
        XCTAssertEqual(flat.nits(forPercent: 40), 100)
        XCTAssertEqual(flat.nits(forPercent: 65), 250)
        XCTAssertEqual(flat.nits(forPercent: 90), 300)
        XCTAssertEqual(flat.nits(forPercent: 100), 400)
    }

    func testInverseRejectsBadPercent() {
        for percent in [-1, 101, .nan, .infinity] as [Double] { XCTAssertNil(line.nits(forPercent: percent)) }
    }

    func testPercentModeIsTheSameSliderPercentage() {
        let same = Mapping(percentWith: Calibration())!
        for percent in [0, 1, 50, 99, 100] as [Double] {
            XCTAssertEqual(same.percent(forNits: percent)!, percent, accuracy: 1e-9)
        }
        XCTAssertEqual(same.vcpValue(forNits: 50, monitorMax: 255), 128)
        let corrected = Mapping(percentWith: Calibration(bright: -20, dark: 10))!
        XCTAssertEqual(corrected.percent(forNits: 0)!, 10, accuracy: 1e-9)
        XCTAssertEqual(corrected.percent(forNits: 100)!, 80, accuracy: 1e-9)
    }

    func testRejectsBadNits() {
        for nits in [-1, .nan, .infinity, -.infinity] as [Double] {
            XCTAssertNil(line.percent(forNits: nits))
            XCTAssertNil(line.vcpValue(forNits: nits, monitorMax: 100))
        }
    }

    func testRejectsBadPoints() {
        XCTAssertNil(Mapping(points: []))
        XCTAssertNil(Mapping(points: [.init(nits: 0, percent: 0)]))
        XCTAssertNil(Mapping(points: [.init(nits: 100, percent: 0), .init(nits: 100, percent: 50)]))
        XCTAssertNil(Mapping(points: [.init(nits: 0, percent: 50), .init(nits: 100, percent: 20)]))
        XCTAssertNil(Mapping(points: [.init(nits: 0, percent: 0), .init(nits: 100, percent: 101)]))
        for max in [0, -400, .nan, .infinity] as [Double] { XCTAssertNil(Mapping(ratedMaxNits: max)) }
    }

    func testVCPValueStaysInMonitorRange() {
        XCTAssertEqual(line.vcpValue(forNits: 200, monitorMax: 100), 50)
        XCTAssertEqual(line.vcpValue(forNits: 200, monitorMax: 255), 128)
        XCTAssertEqual(line.vcpValue(forNits: 9999, monitorMax: 80), 80)
        XCTAssertEqual(line.vcpValue(forNits: 9999, monitorMax: .max), .max)
        XCTAssertNil(line.vcpValue(forNits: 200, monitorMax: 0))
    }
}
