import XCTest
@testable import NitsCore

final class SettingsSelectionTests: XCTestCase {
    private var selection = SettingsSelection()

    func testOpensOnTheFirstMonitorAndStaysThereWhenAnotherComesFirst() {
        selection.update(monitors: ["A"])
        XCTAssertEqual(selection.page, .monitor("A"))
        selection.update(monitors: ["B", "A"])
        XCTAssertEqual(selection.page, .monitor("A"))
    }

    func testOpensOnGeneralWithoutAMonitorAndMovesToTheFirstThatComes() {
        selection.update(monitors: [])
        XCTAssertEqual(selection.page, .general)
        selection.update(monitors: ["A"])
        XCTAssertEqual(selection.page, .monitor("A"))
    }

    func testAnUnpluggedMonitorGivesWayToAnotherThenToGeneral() {
        selection.update(monitors: ["A", "B"])
        selection.choose(.monitor("B"))
        selection.update(monitors: ["A"])
        XCTAssertEqual(selection.page, .monitor("A"))
        selection.update(monitors: [])
        XCTAssertEqual(selection.page, .general)
        // As after sleep, when monitors go and come back.
        selection.update(monitors: ["A"])
        XCTAssertEqual(selection.page, .monitor("A"))
    }

    func testAChosenPageStaysWhateverIsPluggedIn() {
        for page in [SettingsPage.general, .about] {
            selection.choose(page)
            for monitors in [["A"], [], ["B", "A"]] {
                selection.update(monitors: monitors)
                XCTAssertEqual(selection.page, page)
            }
        }
    }
}
