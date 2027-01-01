import XCTest
@testable import NitsCore

/// A built-in display with a slider, a monitor, and what survives the app.
private final class Desk {
    final class Monitor: AdjustableDisplay {
        unowned let desk: Desk
        let id: String
        let name: String
        var value: UInt16
        var isConnected = true
        var answers = true
        var writes: [UInt16] = []

        init(_ desk: Desk, _ id: String, _ name: String, _ value: UInt16) {
            (self.desk, self.id, self.name, self.value) = (desk, id, name, value)
        }

        func readBrightness() throws -> (current: UInt16, max: UInt16) {
            desk.time += 0.07
            guard answers, isConnected else { throw Failure("silent") }
            return (value, 100)
        }

        func sendBrightness(_ new: UInt16) throws {
            desk.time += 0.03
            guard answers, isConnected else { throw Failure("silent") }
            writes.append(new)
            if new <= 100 { value = new }
        }
    }

    var time = 1000.0
    var slider: Double? = 0.6
    var sliderWrites: [Double] = []
    /// What the sensor reads differently from what the slider gives.
    var wander: (TimeInterval) -> Double = { _ in 1 }
    var nits: Double? { slider.flatMap { $0 > 0 ? 500 * pow($0, 2.5) * wander(time) : nil } }
    lazy var dell = Monitor(self, "A", "DELL U2723QX", 93)
    lazy var lg = Monitor(self, "L", "LG", 40)
    lazy var displays = [dell]
    var settings: [String: MonitorSettings] = [:]
    var records: [SetupRecord] = []

    func engine(writesAllowed: Bool = true) -> SyncEngine {
        SyncEngine(
            writesAllowed: writesAllowed, readNits: { self.nits }, readSlider: { self.slider },
            writeSlider: { if self.slider != nil { self.sliderWrites.append($0); self.slider = $0 } },
            findDisplays: {
                let there = self.displays.filter(\.isConnected)
                return writesAllowed ? there : there.map { NoWriteDisplay($0) }
            },
            loadSettings: { key, _ in self.settings[key] ?? MonitorSettings() },
            unrestored: records, saveUnrestored: { self.records = $0 }, now: { self.time })
    }

    func run(_ engine: SyncEngine, for seconds: Double, each: () -> Void = {}) {
        let end = time + seconds
        while time < end {
            each()
            engine.tick()
            time += engine.nextTick ?? 1
        }
    }
}

final class SetupEngineTests: XCTestCase {
    private var desk: Desk!
    private var dell: Desk.Monitor { desk.dell }
    private let new = MonitorSettings(nits: Calibration(bright: -10, dark: -5))
    private let id = "A@"

    override func setUp() { desk = Desk() }

    private func demand(level: Double? = nil, before: Bool = false) -> SetupDemand {
        SetupDemand(monitorID: id, settings: new, showsBefore: before, builtInNits: level)
    }

    /// An engine in the middle of the dark step.
    private func atDark(sync: Bool) -> SyncEngine {
        let engine = desk.engine()
        if sync {
            engine.setSync(true)
            desk.run(engine, for: 3)
        }
        engine.setSetup(demand())
        desk.run(engine, for: 1)
        engine.setSetup(demand(level: 280))
        desk.run(engine, for: 5)
        engine.setSetup(demand(level: 80))
        desk.run(engine, for: 5)
        XCTAssertEqual(engine.status.setup?.isSettled, true)
        XCTAssertEqual(desk.nits!, 80, accuracy: 5)
        return engine
    }

    // MARK: During the setup

    func testTheMonitorFollowsTheNewValuesWithSyncOff() {
        let engine = desk.engine()
        engine.setSetup(demand(level: 280))
        desk.run(engine, for: 5)
        XCTAssertFalse(engine.status.syncOn)
        XCTAssertEqual(desk.nits!, 280, accuracy: 15)
        let share = desk.nits! / 400
        XCTAssertEqual(engine.status.setup!.share!, share, accuracy: 1e-9)
        XCTAssertEqual(Double(dell.value), 90 * share - 5 * (1 - share), accuracy: 0.51)
        XCTAssertEqual(engine.status.setup?.isSettled, true)
        XCTAssertNil(engine.status.monitors.first?.problem)
    }

    func testAWanderingSensorDoesNotMoveTheMonitor() {
        let engine = desk.engine()
        desk.wander = { 1 + 0.01 * sin($0 * 7) }
        engine.setSetup(demand(level: 280))
        desk.run(engine, for: 6)
        XCTAssertEqual(engine.status.setup?.isSettled, true)
        let (value, writes, sliders) = (dell.value, dell.writes.count, desk.sliderWrites.count)
        let percent = engine.status.setup?.percent
        XCTAssertEqual(percent, Double(value))
        desk.run(engine, for: 60) { XCTAssertEqual(engine.status.setup?.percent, percent) }
        // Also a drift of 6% stays where it is.
        desk.wander = { _ in 1.06 }
        desk.run(engine, for: 20) { XCTAssertEqual(engine.status.setup?.isSettled, true) }
        XCTAssertEqual(engine.status.setup!.share!, desk.nits! / 400, accuracy: 1e-9)
        XCTAssertEqual(dell.writes.count, writes)
        XCTAssertEqual(desk.sliderWrites.count, sliders)
    }

    func testTheOwnersValueIsShownAndStaysThroughALargeChange() {
        let engine = desk.engine()
        engine.setSetup(demand(level: 280))
        desk.run(engine, for: 6)
        var chosen = demand(level: 280)
        chosen.percent = 71
        engine.setSetup(chosen)
        desk.run(engine, for: 1)
        XCTAssertEqual(dell.value, 71)
        XCTAssertEqual(engine.status.setup?.percent, 71)
        let writes = dell.writes.count
        desk.slider! *= 0.7
        desk.run(engine, for: 0.5)
        XCTAssertEqual(engine.status.setup?.isSettled, false)
        desk.run(engine, for: 6)
        XCTAssertEqual(engine.status.setup?.isSettled, true)
        XCTAssertEqual(desk.nits!, 280, accuracy: 15)
        XCTAssertEqual(dell.writes.count, writes)
    }

    func testADragDoesNotFloodTheMonitor() {
        let engine = desk.engine()
        engine.setSetup(demand(level: 280))
        desk.run(engine, for: 6)
        let (writes, start) = (dell.writes.count, desk.time)
        var chosen = demand(level: 280)
        desk.run(engine, for: 3) {
            chosen.percent = 60 + ((self.desk.time - start) * 10).rounded()
            engine.setSetup(chosen)
        }
        desk.run(engine, for: 2)
        XCTAssertEqual(Double(dell.value), chosen.percent)
        XCTAssertLessThan(dell.writes.count - writes, 22)
        XCTAssertGreaterThan(dell.writes.count - writes, 8)
        XCTAssertNil(engine.status.monitors.first?.problem)
    }

    func testTheStepWaitsForTheMonitorToo() {
        let engine = desk.engine()
        engine.setSetup(demand(level: 280))
        desk.run(engine, for: 10) {
            guard engine.status.setup?.isSettled == true else { return }
            XCTAssertEqual(engine.status.setup?.percent, Double(self.dell.value))
        }
        XCTAssertEqual(engine.status.setup?.isSettled, true)
    }

    func testAWholeSetupNeverLooksLikeAnotherApp() {
        let engine = atDark(sync: true)
        for _ in 0..<6 {
            engine.setSetup(demand())
            desk.run(engine, for: 1.3)
            engine.setSetup(demand(before: true))
            desk.run(engine, for: 1.7)
            engine.setSetup(demand(level: 280))
            desk.run(engine, for: 3.1)
        }
        engine.setSetup(nil)
        desk.run(engine, for: 20)
        XCTAssertTrue(engine.status.syncOn)
        XCTAssertNil(engine.status.monitors.first?.problem)
    }

    func testAnotherAppStillStopsIt() {
        let engine = desk.engine()
        engine.setSetup(demand())
        desk.run(engine, for: 2)
        desk.run(engine, for: 30) { self.dell.value = 77 }
        XCTAssertEqual(engine.status.monitors.first?.problem, .conflict)
    }

    func testTheOldValuesAreShownAndTheBuiltInDisplayIsBack() {
        let engine = atDark(sync: false)
        engine.setSetup(demand())
        desk.run(engine, for: 2)
        XCTAssertEqual(desk.slider, 0.6)
        XCTAssertNotEqual(dell.value, 93)
        engine.setSetup(demand(before: true))
        desk.run(engine, for: 2)
        XCTAssertEqual(dell.value, 93)
        engine.setSetup(demand())
        desk.run(engine, for: 2)
        XCTAssertNotEqual(dell.value, 93)
    }

    func testOtherMonitorsAreLeftAlone() {
        desk.displays.append(desk.lg)
        let engine = desk.engine()
        engine.setSync(true)
        desk.run(engine, for: 3)
        let writes = desk.lg.writes
        engine.setSetup(demand(level: 280))
        desk.run(engine, for: 5)
        XCTAssertEqual(desk.lg.writes, writes)
        engine.setSetup(nil)
        desk.run(engine, for: 30)
        XCTAssertTrue(engine.status.monitors.allSatisfy { $0.problem == nil })
    }

    func testNoWriteModeWritesNothingAndGoesOn() {
        let engine = desk.engine(writesAllowed: false)
        engine.setSetup(demand(level: 280))
        desk.run(engine, for: 10)
        XCTAssertEqual(engine.status.setup?.isSettled, true)
        engine.setSetup(nil)
        desk.run(engine, for: 20)
        XCTAssertEqual(dell.writes, [])
        XCTAssertEqual(desk.sliderWrites, [])
        XCTAssertEqual(desk.records, [])
    }

    func testAMonitorAboveItsMaximumIsLeftAlone() {
        dell.value = 101
        let engine = desk.engine()
        engine.setSetup(demand(level: 280))
        desk.run(engine, for: 10)
        XCTAssertNil(engine.status.setup)
        XCTAssertEqual(engine.status.monitors.first?.problem, .aboveMaximum)
        engine.setSetup(nil)
        desk.run(engine, for: 5)
        // The panel says it also afterwards, and does not take the monitor for a silent one.
        XCTAssertEqual(engine.status.monitors.first?.problem, .aboveMaximum)
        XCTAssertEqual(engine.status.monitors.first!.currentNits!, 400, accuracy: 1e-9)
        XCTAssertEqual(dell.writes, [])
        XCTAssertEqual(desk.sliderWrites, [])
        XCTAssertEqual(desk.records, [])
        XCTAssertEqual(dell.value, 101)
    }

    func testTheSetupStartsOnceTheMonitorIsWithinItsMaximum() {
        dell.value = 101
        let engine = desk.engine()
        engine.setSetup(demand(level: 280))
        desk.run(engine, for: 3)
        dell.value = 93
        desk.run(engine, for: 20)
        XCTAssertEqual(engine.status.setup?.isSettled, true)
        XCTAssertNil(engine.status.monitors.first?.problem)
        engine.setSetup(nil)
        desk.run(engine, for: 20)
        assertAllIsBack()
    }

    func testAMonitorThatGoesAboveItsMaximumMeanwhileIsPutBack() {
        let engine = atDark(sync: false)
        dell.value = 101
        engine.setSetup(nil)
        desk.run(engine, for: 20)
        assertAllIsBack()
    }

    // MARK: Putting everything back

    private func assertAllIsBack(value: UInt16 = 93, line: UInt = #line) {
        XCTAssertEqual(dell.value, value, line: line)
        XCTAssertEqual(desk.slider!, 0.6, accuracy: 1e-9, line: line)
        XCTAssertEqual(desk.records, [], line: line)
    }

    func testLeavingFromTheColorCheckPutsEverythingBack() {
        // There the displays keep their own level, and only the tint is new, which is not the engine's.
        for sync in [false, true] {
            desk = Desk()
            let engine = desk.engine()
            engine.setSync(sync)
            desk.run(engine, for: 3)
            let value = dell.value
            engine.setSetup(demand())
            desk.run(engine, for: 2)
            XCTAssertEqual(desk.slider, 0.6)
            engine.setSetup(nil)
            desk.run(engine, for: 20)
            assertAllIsBack(value: value)
        }
    }

    func testLeavingPutsEverythingBackAndThenRests() {
        let engine = atDark(sync: false)
        XCTAssertFalse(desk.records.isEmpty)
        engine.setSetup(nil)
        desk.run(engine, for: 20)
        assertAllIsBack()
        XCTAssertNil(engine.nextTick)
        XCTAssertNil(engine.status.setup)
    }

    func testLeavingWithSyncOnGoesBackToTheSavedSettings() {
        let engine = atDark(sync: true)
        engine.setSetup(nil)
        desk.run(engine, for: 5)
        assertAllIsBack(value: UInt16((desk.nits! / 4).rounded()))
        XCTAssertTrue(engine.status.syncOn)
    }

    func testLeavingRightAfterStartWritesNothing() {
        let engine = desk.engine()
        engine.setSetup(demand())
        engine.setSetup(nil)
        desk.run(engine, for: 20)
        XCTAssertEqual(dell.writes, [])
        XCTAssertEqual(desk.sliderWrites, [])
    }

    func testSleepPutsBothBackBeforeItReturns() {
        for sync in [false, true] {
            desk = Desk()
            let engine = atDark(sync: sync)
            let old = sync ? UInt16((500 * pow(0.6, 2.5) / 4).rounded()) : 93
            engine.willSleep()
            XCTAssertEqual(dell.value, old)
            XCTAssertEqual(desk.slider!, 0.6, accuracy: 1e-9)
            engine.didWake()
            desk.run(engine, for: 20)
            assertAllIsBack(value: old)
        }
    }

    func testQuittingPutsBothBackBeforeItReturns() {
        let engine = atDark(sync: false)
        engine.endSetupAtOnce()
        XCTAssertEqual(dell.value, 93)
        XCTAssertEqual(desk.slider!, 0.6, accuracy: 1e-9)
        // What is saved until it is confirmed does no harm at the next launch.
        let next = desk.engine()
        desk.run(next, for: 20)
        assertAllIsBack()
        XCTAssertEqual(dell.writes.filter { $0 == 93 }.count, 1)
    }

    func testAnUnpluggedMonitorIsPutBackWhenItReturns() {
        let engine = atDark(sync: false)
        dell.isConnected = false
        engine.displaysChanged()
        engine.setSetup(nil)
        desk.run(engine, for: 30)
        XCTAssertEqual(desk.slider!, 0.6, accuracy: 1e-9)
        XCTAssertNotEqual(dell.value, 93)
        XCTAssertNil(engine.nextTick)
        dell.isConnected = true
        engine.displaysChanged()
        desk.run(engine, for: 20)
        assertAllIsBack()
    }

    func testAMonitorThatDoesNotAnswerIsPutBackOnceItDoes() {
        let engine = atDark(sync: false)
        dell.answers = false
        engine.setSetup(nil)
        desk.run(engine, for: 3)
        dell.answers = true
        engine.displaysChanged()
        desk.run(engine, for: 20)
        assertAllIsBack()
    }

    func testAClosedLidGetsItsBrightnessBackWhenOpened() {
        let engine = atDark(sync: false)
        let held = desk.slider
        desk.slider = nil
        engine.displaysChanged()
        engine.setSetup(nil)
        desk.run(engine, for: 5)
        XCTAssertEqual(dell.value, 93)
        desk.slider = held
        engine.displaysChanged()
        desk.run(engine, for: 20)
        assertAllIsBack()
    }

    func testACrashIsMadeGoodAtTheNextLaunch() {
        for sync in [false, true] {
            desk = Desk()
            _ = atDark(sync: sync)
            let next = desk.engine()
            if sync { next.setSync(true) }
            desk.run(next, for: 20)
            assertAllIsBack(value: sync ? 35 : 93)
        }
    }

    func testAfterACrashSomeoneElsesValuesStay() {
        _ = atDark(sync: false)
        dell.value = 55
        XCTAssertFalse(desk.records[0].written.contains(55))
        desk.slider = 0.9
        let next = desk.engine()
        desk.run(next, for: 20)
        XCTAssertEqual(dell.value, 55)
        XCTAssertEqual(desk.slider, 0.9)
        XCTAssertEqual(desk.records, [])
    }

    func testStartingAgainStillKnowsTheFirstValues() {
        let engine = atDark(sync: false)
        dell.isConnected = false
        engine.displaysChanged()
        engine.setSetup(nil)
        dell.isConnected = true
        engine.displaysChanged()
        engine.setSetup(demand(level: 280))
        desk.run(engine, for: 5)
        engine.setSetup(nil)
        desk.run(engine, for: 20)
        assertAllIsBack()
    }

    func testUsingTheNewSettingsKeepsThem() {
        let engine = atDark(sync: false)
        engine.setSetup(demand())
        desk.run(engine, for: 2)
        let shown = dell.value
        let writes = dell.writes.count
        desk.settings["A"] = new
        engine.setSettings(new, for: "A")
        engine.keepSetup()
        engine.setSync(true)
        desk.run(engine, for: 20)
        XCTAssertEqual(dell.value, shown)
        XCTAssertEqual(dell.writes.count, writes)
        XCTAssertEqual(desk.slider!, 0.6, accuracy: 1e-9)
        XCTAssertEqual(desk.records, [])
        XCTAssertNil(engine.status.monitors.first?.problem)
    }

    // MARK: Looking for new monitors

    func testLookingBrieflyReadsAndThenRests() {
        let engine = desk.engine()
        engine.lookBriefly()
        desk.run(engine, for: 20)
        XCTAssertEqual(engine.status.monitors.first?.currentPercent, 93)
        XCTAssertNil(engine.nextTick)
        XCTAssertEqual(dell.writes, [])
    }

    func testTheRecordsSurviveAndCarryNoName() {
        let suite = "dispsync-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let record = SetupRecord(settingsKey: "k", value: 93, written: [1, 2], slider: 0.6, writtenSlider: 0.4)
        SetupRecordStore(defaults: defaults).save([record])
        XCTAssertEqual(SetupRecordStore(defaults: defaults).load(), [record])
        SetupRecordStore(defaults: defaults).save([])
        XCTAssertEqual(SetupRecordStore(defaults: defaults).load(), [])
        XCTAssertNil(defaults.object(forKey: "setupRestore"))
    }

    // MARK: With the sensor's changes left alone

    func testTheReportsOfItsOwnSliderMovesAreNotTheOwners() {
        let engine = desk.engine()
        engine.setSync(true)
        engine.setFollowsSensor(false)
        desk.run(engine, for: 3)
        let held = dell.value
        desk.wander = { _ in 0.5 }  // The sensor makes it darker, which is not followed.
        desk.run(engine, for: 3)
        XCTAssertEqual(dell.value, held)

        var moves = desk.sliderWrites.count
        /// macOS reports each move of the slider as if the owner had made it.
        func report() {
            guard desk.sliderWrites.count > moves else { return }
            moves = desk.sliderWrites.count
            engine.userChangedBrightness(isFinished: false)
        }
        engine.setSetup(demand(level: 60))
        desk.run(engine, for: 6, each: report)
        XCTAssertGreaterThan(moves, 0)
        XCTAssertNotEqual(dell.value, held)
        engine.setSetup(nil)
        desk.run(engine, for: 1, each: report)
        engine.userChangedBrightness(isFinished: true)
        desk.run(engine, for: 5)
        XCTAssertEqual(dell.value, held)
    }

    func testKeepingTheResultMatchesTheBuiltInDisplayAsItIsNow() {
        let engine = desk.engine()
        engine.setSync(true)
        engine.setFollowsSensor(false)
        desk.run(engine, for: 3)
        desk.wander = { _ in 0.5 }
        engine.setSetup(demand())
        desk.run(engine, for: 3)
        let shown = dell.value
        engine.setSettings(new, for: "A")
        engine.keepSetup()
        desk.run(engine, for: 5)
        XCTAssertEqual(dell.value, shown)
    }
}

/// When the setup opens by itself.
final class SetupOffersTests: XCTestCase {
    private let suite = "dispsync-tests-\(UUID().uuidString)"
    private lazy var defaults = UserDefaults(suiteName: suite)!

    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    private func monitor(_ key: String, answers: Bool = true) -> MonitorStatus {
        var monitor = MonitorStatus(id: "\(key)@", settingsKey: key, name: key)
        monitor.currentPercent = answers ? 50 : nil
        return monitor
    }

    private func offered(_ monitors: MonitorStatus...) -> String? {
        SetupOffers(defaults: defaults).next(among: monitors)?.settingsKey
    }

    func testANewOwnerIsAskedOncePerMonitor() {
        XCTAssertNil(offered())
        XCTAssertNil(offered(monitor("a", answers: false)))
        XCTAssertEqual(offered(monitor("a")), "a")
        // It could not open yet, for example over a full-screen app.
        XCTAssertEqual(offered(monitor("a")), "a")
        SetupOffers(defaults: defaults).settle("a")
        XCTAssertNil(offered(monitor("a")))
        XCTAssertEqual(offered(monitor("a"), monitor("b")), "b")
    }

    func testReadingTheSettingsDoesNotCountAsHavingSavedThem() {
        let offers = SetupOffers(defaults: defaults)
        _ = MonitorSettingsStore(defaults: defaults).load("a", knownModel: true)
        XCTAssertEqual(offers.next(among: [monitor("a")])?.settingsKey, "a")
        XCTAssertEqual(offered(monitor("a")), "a")
    }

    func testWhoeverUsedTheAppBeforeIsNotInterrupted() {
        for used in ["syncOn", "calibrationMoved", "calibrationBright", "monitor.x"] {
            defaults.removePersistentDomain(forName: suite)
            defaults.set(used == "monitor.x" ? ["bright": 3.0] : 1, forKey: used)
            XCTAssertNil(offered(), used)
            XCTAssertNil(offered(monitor("a")), used)
            XCTAssertNil(offered(monitor("a"), monitor("x", answers: false)), used)
            // A monitor bought later is new.
            XCTAssertEqual(offered(monitor("a"), monitor("b")), "b", used)
        }
    }

    func testAMonitorWithSavedSettingsIsNotNew() {
        _ = SetupOffers(defaults: defaults)
        MonitorSettingsStore(defaults: defaults).save(MonitorSettings(nits: Calibration(bright: 3)), for: "a")
        XCTAssertNil(offered(monitor("a")))
    }
}
