import XCTest
import NitsCore

final class SetupEntryTests: XCTestCase {
    private func entry(_ obstacles: [String?]) -> SetupEntry {
        let monitors = obstacles.indices.map { MonitorStatus(id: "\($0)", settingsKey: "\($0)", name: "DELL") }
        return SetupEntry(monitors: monitors) { obstacles[Int($0.id)!] }
    }

    func testWithoutAMonitorThereIsNoRow() { XCTAssertEqual(entry([]), .hidden) }

    func testTheOnlyMonitorIsSetUpAtOnce() { XCTAssertEqual(entry([nil]), .start("0")) }

    func testSeveralMonitorsLeadToTheFirstThatCanBeSetUp() {
        XCTAssertEqual(entry([nil, nil]), .choose("0"))
        XCTAssertEqual(entry(["silent", nil, nil]), .choose("1"))
    }

    func testAnObstacleIsShownOnlyIfNoMonitorCanBeSetUp() {
        XCTAssertEqual(entry(["closed"]), .blocked("closed"))
        XCTAssertEqual(entry(["silent", "mirrored"]), .blocked("silent"))
    }
}
