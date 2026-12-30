import XCTest
@testable import NitsCore

final class WhiteTintTests: XCTestCase {
    private func assertLight(
        _ tint: WhiteTint, _ red: Double, _ green: Double, _ blue: Double, luminance: Double, line: UInt = #line
    ) {
        XCTAssertEqual(tint.light.red, red, accuracy: 0.001, line: line)
        XCTAssertEqual(tint.light.green, green, accuracy: 0.001, line: line)
        XCTAssertEqual(tint.light.blue, blue, accuracy: 0.001, line: line)
        // With the weights of sRGB. docs/how-it-works.md gives these numbers.
        let left = 0.2126 * tint.light.red + 0.7152 * tint.light.green + 0.0722 * tint.light.blue
        XCTAssertEqual(left, luminance, accuracy: 0.001, line: line)
    }

    func testNeutralChangesNothing() {
        XCTAssertTrue(WhiteTint().isNeutral)
        XCTAssertFalse(WhiteTint(pink: 1).isNeutral)
        XCTAssertTrue(WhiteTint().light == (1, 1, 1))
    }

    func testTheEnds() {
        assertLight(WhiteTint(cool: -20), 1, 0.905, 0.756, luminance: 0.914)
        assertLight(WhiteTint(cool: 20), 0.756, 0.835, 1, luminance: 0.830)
        assertLight(WhiteTint(pink: -20), 0.887, 1, 0.887, luminance: 0.968)
        assertLight(WhiteTint(pink: 20), 1, 0.887, 1, luminance: 0.919)
        // The dimmest corner.
        assertLight(WhiteTint(cool: 20, pink: 20), 0.756, 0.741, 1, luminance: 0.763)
    }

    func testTheStrongestColourAlwaysStaysAtItsLevel() {
        for cool in stride(from: -20.0, through: 20, by: 1) {
            for pink in stride(from: -20.0, through: 20, by: 1) {
                let light = WhiteTint(cool: cool, pink: pink).light
                let all = [light.red, light.green, light.blue]
                XCTAssertEqual(all.max()!, 1, accuracy: 1e-12)
                XCTAssertGreaterThan(all.min()!, 0.7)
            }
        }
    }

    func testValuesAreKeptInRange() {
        XCTAssertEqual(WhiteTint(cool: 99, pink: -99), WhiteTint(cool: 20, pink: -20))
        XCTAssertEqual(WhiteTint(cool: .nan, pink: .infinity), WhiteTint())
    }
}
