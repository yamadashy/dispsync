import XCTest
@testable import NitsCore

final class MonitorSettingsTests: XCTestCase {
    private let suite = "dispsync-tests-\(UUID().uuidString)"
    private lazy var defaults = UserDefaults(suiteName: suite)!
    private lazy var store = MonitorSettingsStore(defaults: defaults)

    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    private func key(_ model: String = "M", _ text: String? = nil, _ number: Int? = nil) -> String {
        monitorKey(vendor: "AAA", model: model, serialText: text, serialNumber: number)
    }

    func testTheKeyTellsMonitorsApartByModelAndSerial() {
        XCTAssertEqual(key("M", "FAKE1", 1), key("M", "FAKE1", 2))
        XCTAssertNotEqual(key("M", "FAKE1"), key("M", "FAKE2"))
        XCTAssertNotEqual(key("M", "FAKE1"), key("N", "FAKE1"))
        XCTAssertNotEqual(key("M", nil, 1), key("M", nil, 2))
        XCTAssertFalse(key("M", "FAKE1").contains("FAKE1"))
    }

    func testAMissingOrZeroSerialFallsBackToTheModel() {
        XCTAssertEqual(key("M"), key("M", "", 0))
    }

    func testSettingsAreKeptPerMonitorAndSurviveAnotherStore() {
        let settings = MonitorSettings(
            mode: .percent, nits: Calibration(bright: 3, dark: -4), percent: Calibration(bright: -5, dark: 6),
            white: WhiteTint(cool: -7, pink: 3))
        store.save(settings, for: "a")
        XCTAssertEqual(MonitorSettingsStore(defaults: defaults).load("a", knownModel: true), settings)
        XCTAssertEqual(store.load("b", knownModel: false), MonitorSettings())
    }

    func testEachResetLeavesTheOtherValuesAlone() {
        let settings = MonitorSettings(
            mode: .percent, nits: Calibration(bright: 3, dark: -4), percent: Calibration(bright: -5, dark: 6),
            white: WhiteTint(cool: -7, pink: 3))

        var changed = settings
        changed.resetBrightness(for: .percent)
        XCTAssertEqual(changed, MonitorSettings(mode: .percent, nits: settings.nits, white: settings.white))

        changed = settings
        changed.resetBrightness(for: .nits)
        XCTAssertEqual(changed, MonitorSettings(mode: .percent, percent: settings.percent, white: settings.white))

        changed = settings
        changed.resetWhite()
        XCTAssertEqual(changed, MonitorSettings(mode: .percent, nits: settings.nits, percent: settings.percent))
    }

    func testSettingsSavedBeforeTheWhiteTintReadAsZero() {
        defaults.set(["mode": "percent", "bright": 3.0], forKey: "monitor.a")
        XCTAssertEqual(
            store.load("a", knownModel: true), MonitorSettings(mode: .percent, nits: Calibration(bright: 3)))
    }

    func testTheOldCalibrationMovesOnceToTheFirstKnownModel() {
        defaults.set(7.0, forKey: "calibrationBright")
        defaults.set(-6.0, forKey: "calibrationDark")
        XCTAssertEqual(store.load("unknown", knownModel: false), MonitorSettings())
        XCTAssertEqual(store.load("first", knownModel: true).nits, Calibration(bright: 7, dark: -6))
        XCTAssertEqual(store.load("first", knownModel: true).nits, Calibration(bright: 7, dark: -6))
        XCTAssertEqual(store.load("second", knownModel: true), MonitorSettings())
        XCTAssertEqual(defaults.double(forKey: "calibrationBright"), 7)
    }
}
