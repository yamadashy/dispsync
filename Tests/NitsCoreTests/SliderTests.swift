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
