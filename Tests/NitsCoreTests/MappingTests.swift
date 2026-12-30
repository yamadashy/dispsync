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
