import XCTest
@testable import NitsCore

final class LatestValuesTests: XCTestCase {
    func testKeepsOnlyTheNewestAndAsksForOneTake() {
        let values = LatestValues<SliderTarget, Double>()
        XCTAssertTrue(values.put(1, for: .builtIn))
        XCTAssertFalse(values.put(2, for: .builtIn))
        XCTAssertFalse(values.put(3, for: .monitor("A")))
        XCTAssertEqual(values.take(), [.builtIn: 2, .monitor("A"): 3])
        XCTAssertEqual(values.take(), [:])
        XCTAssertTrue(values.put(4, for: .builtIn))
    }
}

final class CentredSliderTests: XCTestCase {
    func testZeroCatchesALittleFurtherAndEveryOtherWholeNumberStaysInReach() {
        XCTAssertEqual([-0.89, 0, 0.89].map(wholeStepSnappingToZero), [0, 0, 0])
        XCTAssertEqual([-1.4, -0.99999, 0.99999, 1.4, 1.6, -19.7].map(wholeStepSnappingToZero), [-1, -1, 1, 1, 2, -20])
    }
}
