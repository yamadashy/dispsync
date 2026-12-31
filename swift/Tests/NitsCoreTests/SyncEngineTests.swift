import XCTest
@testable import NitsCore

/// What concerns the first monitor, which is the only one in most tests.
private extension SyncStatus {
    var issue: Problem? { problem ?? monitors.first?.problem }
    var mode: MatchMode { monitors.first?.mode ?? .nits }
    var maxNitsUnknown: Bool { monitors.first?.maxNitsUnknown ?? false }
    var displayName: String? { monitors.first?.name }
    var currentPercent: Int? { monitors.first?.currentPercent }
    var currentNits: Double? { monitors.first?.currentNits }
    var targetPercent: Int? { monitors.first?.targetPercent }
}

private final class World {
    final class Monitor: AdjustableDisplay {
        unowned let world: World
        let id: String
        let name: String
        var value: UInt16
        var isConnected = true
        var max: UInt16 = 100
        var port = ""
        var answers = true
        var takesWrites = true
        /// Seconds before a write shows in what the monitor reports.
        var lag = 0.0
        private var pending: [(at: Double, value: UInt16)] = []
        var writes: [(time: Double, value: UInt16)] = []
        var reads = 0
        var values: [UInt16] { writes.map(\.value) }

        init(_ world: World, id: String, name: String, value: UInt16) {
            (self.world, self.id, self.name, self.value) = (world, id, name, value)
        }

        func readBrightness() throws -> (current: UInt16, max: UInt16) {
            reads += 1
            world.time += 0.07
            guard answers else { throw Failure("silent") }
            while let next = pending.first, world.time >= next.at { value = pending.removeFirst().value }
            return (value, max)
        }

        func sendBrightness(_ new: UInt16) throws {
            guard answers else { throw Failure("silent") }
            writes.append((world.time, new))
            world.time += 0.03
            if takesWrites && lag > 0 { pending.append((world.time + lag, new)) }
            if takesWrites && lag == 0 { value = new }
        }
    }

    var time = 1000.0
    var nits: Double? = 200
    var slider: Double? = 0.5
    var sliderWrites: [Double] = []
    var otherScreen = false
    var settings: [String: MonitorSettings] = [:]
    var displays: [Monitor] = []
    var searches = 0
    func choose(_ engine: SyncEngine, _ key: String = "A", _ change: (inout MonitorSettings) -> Void) {
        var new = settings[key] ?? MonitorSettings()
        change(&new)
        settings[key] = new
        engine.setSettings(new, for: key)
    }

    lazy var dell = Monitor(self, id: "A", name: "DELL U2723QX", value: 93)
    lazy var lg = Monitor(self, id: "L", name: "LG", value: 70)

    init() { displays = [dell] }

    func engine(writesAllowed: Bool = true) -> SyncEngine {
        SyncEngine(
            writesAllowed: writesAllowed, readNits: { self.nits }, readSlider: { self.slider },
            writeSlider: { self.sliderWrites.append($0); self.slider = $0 },
            findDisplays: {
                self.searches += 1
                return writesAllowed ? self.displays : self.displays.map { NoWriteDisplay($0) }
            },
            hasOtherScreen: { self.otherScreen },
            loadSettings: { key, _ in self.settings[key] ?? MonitorSettings() },
            now: { self.time })
    }

    /// Runs the engine the way the app does. `each` runs before every tick.
    func run(_ engine: SyncEngine, for seconds: Double, each: () -> Void = {}) {
        let end = time + seconds
        while time < end {
            each()
            engine.tick()
            time += engine.nextTick ?? 1
        }
    }
}

final class SyncEngineTests: XCTestCase {
    private var world: World!
    private var dell: World.Monitor { world.dell }

    override func setUp() { world = World() }

    private func synced() -> SyncEngine {
        let engine = world.engine()
        engine.setSync(true)
        world.run(engine, for: 3)
        XCTAssertEqual(dell.value, 50)
        XCTAssertNil(engine.status.issue)
        return engine
    }

    // MARK: On and off

    func testOffMeansNoWritesAndNoWork() {
        let engine = world.engine()
        XCTAssertFalse(engine.status.syncOn)
        XCTAssertNil(engine.nextTick)
        world.run(engine, for: 30)
        XCTAssertEqual(dell.reads, 0)

        engine.setPanelOpen(true)
        world.run(engine, for: 30)
        XCTAssertEqual(engine.status.currentPercent, 93)
        XCTAssertEqual(engine.status.targetPercent, 50)
        XCTAssertEqual(engine.status.currentNits!, 372, accuracy: 1e-9)
        world.choose(engine) { $0.nits = Calibration(bright: -20) }
        world.run(engine, for: 1)
        XCTAssertEqual(engine.status.currentNits!, 465, accuracy: 1e-9)
        XCTAssertEqual(dell.values, [])
    }

    func testTurningOffStopsWriting() {
        let engine = synced()
        engine.setSync(false)
        world.nits = 100
        world.run(engine, for: 30)
        XCTAssertEqual(dell.values, [50])
    }

    func testNoWriteModeNeverWritesOrSaves() {
        let engine = world.engine(writesAllowed: false)
        engine.setSync(true)
        engine.setPanelOpen(true)
        world.run(engine, for: 5)
        world.nits = 100
        world.run(engine, for: 20)
        XCTAssertEqual(engine.status.targetPercent, 25)
        XCTAssertEqual(dell.values, [])
        XCTAssertThrowsError(try NoWriteDisplay(dell).sendBrightness(1))
        XCTAssertEqual(dell.values, [])
    }

    // MARK: Writing

    func testWritesOnceWhenNothingChanges() {
        let engine = synced()
        world.nits = 200.4  // still 50%
        world.run(engine, for: 60)
        XCTAssertEqual(dell.values, [50])
        XCTAssertLessThan(dell.reads, 12)
    }

    func testLimitsTheRateAndEndsOnTheLatestValue() {
        let engine = synced()
        world.run(engine, for: 3, each: { self.world.nits! += 3 })
        world.nits = 321
        world.run(engine, for: 2)
        XCTAssertEqual(dell.value, 80)
        XCTAssertGreaterThan(dell.writes.count, 5)
        for (a, b) in zip(dell.writes, dell.writes.dropFirst()) {
            XCTAssertGreaterThanOrEqual(b.time - a.time, SyncEngine.Timing.betweenWrites)
            XCTAssertNotEqual(a.value, b.value)
        }
        XCTAssertNil(engine.status.issue)
    }

    func testReactsQuickly() {
        let engine = synced()
        world.nits = 100
        let start = world.time
        world.run(engine, for: 1)
        XCTAssertLessThan(dell.writes.last!.time - start, 0.3)
    }

    func testCalibrationTakesEffectAtOnce() {
        let engine = synced()
        world.choose(engine) { $0.nits = Calibration(bright: -20) }
        world.run(engine, for: 1)
        XCTAssertEqual(dell.value, 40)
    }

    // MARK: Something else changes the monitor

    func testOneOutsideChangeIsCorrected() {
        let engine = synced()
        dell.value = 77
        world.run(engine, for: 15)
        XCTAssertEqual(dell.value, 50)
        XCTAssertTrue(engine.status.syncOn)
        XCTAssertNil(engine.status.issue)
    }

    func testGivesWayWhenItKeepsHappening() {
        let engine = synced()
        world.run(engine, for: 60, each: { self.dell.value = 77 })
        XCTAssertEqual(engine.status.issue, .conflict)
        XCTAssertFalse(engine.status.syncOn)
        XCTAssertLessThanOrEqual(dell.writes.count, 3)
        // The message stays, also with the panel open, until sync is turned on again.
        engine.setPanelOpen(true)
        world.run(engine, for: 10)
        XCTAssertEqual(engine.status.issue, .conflict)
        engine.setSync(true)
        world.run(engine, for: 3)
        XCTAssertNil(engine.status.issue)
        XCTAssertEqual(dell.value, 50)
    }

    func testNoticesAnotherSyncWhileTheBrightnessMoves() {
        let engine = synced()
        // Like BetterDisplay: also follows the built-in, in percent of its 600 nits.
        world.run(engine, for: 10) {
            self.world.nits = min(self.world.nits! + 1, 390)
            self.dell.value = UInt16(self.world.nits! / 6)
        }
        XCTAssertEqual(engine.status.issue, .conflict)
    }

    func testAnotherSyncWinningAfterALargeMoveIsAConflict() {
        let engine = synced()
        for nits in [360.0, 80] {
            // Our own values pass through the one the other app ends on.
            let step = (nits - world.nits!) / 20
            world.run(engine, for: 2.5, each: { if abs(self.world.nits! - nits) > 1 { self.world.nits! += step } })
            world.run(engine, for: 6, each: { self.dell.value = nits > 200 ? 60 : 40 })
        }
        XCTAssertEqual(engine.status.issue, .conflict)
    }

    // MARK: Failures

    func testAMonitorThatIgnoresWritesIsNotAConflictAndNotHammered() {
        dell.takesWrites = false
        let engine = world.engine()
        engine.setSync(true)
        world.run(engine, for: 120)
        XCTAssertEqual(engine.status.issue, .notTaken)
        XCTAssertTrue(engine.status.syncOn)
        XCTAssertLessThan(dell.writes.count, 10)
        dell.takesWrites = true
        world.run(engine, for: 40)
        XCTAssertEqual(dell.value, 50)
        XCTAssertNil(engine.status.issue)
    }

    func testASilentMonitorIsRetriedSlowlyAndRecovers() {
        let engine = synced()
        dell.answers = false
        world.nits = 100
        let before = dell.reads
        world.run(engine, for: 120)
        XCTAssertEqual(engine.status.issue, .noAnswer)
        XCTAssertLessThan(dell.reads - before, 10)
        dell.answers = true
        world.run(engine, for: 40)
        XCTAssertEqual(dell.value, 25)
        XCTAssertNil(engine.status.issue)
    }

    // MARK: Coming and going

    func testUnplugAndReplug() {
        let engine = synced()
        world.displays = []
        dell.isConnected = false
        world.nits = 100
        world.run(engine, for: 30)
        XCTAssertEqual(engine.status.issue, .notConnected)
        XCTAssertNil(engine.status.displayName)
        XCTAssertEqual(dell.values, [50])
        world.displays = [dell]
        dell.isConnected = true
        engine.displaysChanged()
        world.run(engine, for: 2)
        XCTAssertEqual(dell.values, [50, 25])
        XCTAssertNil(engine.status.issue)
    }

    func testFollowsTheMonitorThatReplacesTheOldOne() {
        let engine = synced()
        dell.isConnected = false
        world.displays = [World.Monitor(world, id: "B", name: "DELL U2723QE", value: 70)]
        world.nits = 100
        engine.displaysChanged()
        world.run(engine, for: 3)
        XCTAssertEqual(world.displays[0].values, [25])
        XCTAssertEqual(dell.values, [50])
        XCTAssertNil(engine.status.issue)
    }

    // MARK: Percent mode

    func testPercentModeFollowsTheSliderNotTheNits() {
        let engine = world.engine()
        world.choose(engine) { $0.mode = .percent }
        world.slider = 0.62
        engine.setSync(true)
        world.run(engine, for: 3)
        XCTAssertEqual(dell.value, 62)
        XCTAssertEqual(engine.status.mode, .percent)
        XCTAssertEqual(engine.status.builtInPercent, 62)
        XCTAssertNil(engine.status.currentNits)
        world.nits = 1400  // HDR raises the backlight, not the slider
        world.run(engine, for: 5)
        XCTAssertEqual(dell.values, [62])
    }

    func testPercentModeKeepsTheMonitorsOwnMaximum() {
        dell.max = 255
        let engine = world.engine()
        world.choose(engine) { $0.mode = .percent }
        engine.setSync(true)
        world.run(engine, for: 3)
        XCTAssertEqual(dell.value, 128)
        XCTAssertEqual(engine.status.currentPercent, 50)
    }

    func testEachModeHasItsOwnCalibration() {
        let engine = synced()
        world.choose(engine) { $0.nits = Calibration(bright: -20) }
        world.choose(engine) { $0.percent = Calibration(dark: 10) }
        world.run(engine, for: 1)
        XCTAssertEqual(dell.value, 40)
        world.choose(engine) { $0.mode = .percent }
        world.run(engine, for: 1)
        XCTAssertEqual(dell.value, 55)
        world.choose(engine) { $0.mode = .nits }
        world.run(engine, for: 1)
        XCTAssertEqual(dell.value, 40)
        XCTAssertNil(engine.status.issue)
    }

    func testAnUnknownMaximumSyncsInPercent() {
        let other = World.Monitor(world, id: "C", name: "LG", value: 70)
        world.displays = [other]
        world.slider = 0.3
        let engine = world.engine()
        engine.setSync(true)
        world.run(engine, for: 3)
        XCTAssertEqual(other.values, [30])
        XCTAssertEqual(engine.status.mode, .percent)
        XCTAssertTrue(engine.status.maxNitsUnknown)
        XCTAssertEqual(engine.status.displayName, "LG")
        XCTAssertNil(engine.status.issue)
        // Back to the saved choice with a monitor that is known.
        world.displays = [dell]
        other.isConnected = false
        engine.displaysChanged()
        world.run(engine, for: 3)
        XCTAssertEqual(engine.status.mode, .nits)
        XCTAssertFalse(engine.status.maxNitsUnknown)
        XCTAssertEqual(dell.value, 50)
    }

    func testTheConflictStopWorksInPercentMode() {
        let engine = world.engine()
        world.choose(engine) { $0.mode = .percent }
        engine.setSync(true)
        world.run(engine, for: 3)
        world.run(engine, for: 60, each: { self.dell.value = 77 })
        XCTAssertEqual(engine.status.issue, .conflict)
        XCTAssertFalse(engine.status.syncOn)
        XCTAssertLessThanOrEqual(dell.writes.count, 3)
    }

    // MARK: Several monitors

    private var lg: World.Monitor { world.lg }

    private func syncedPair() -> SyncEngine {
        world.displays = [lg, dell]
        world.slider = 0.3
        let engine = world.engine()
        engine.setSync(true)
        world.run(engine, for: 3)
        XCTAssertEqual(dell.value, 50)
        XCTAssertEqual(lg.value, 30)
        return engine
    }

    func testSyncsEveryMonitorWithItsOwnSettings() {
        let engine = syncedPair()
        XCTAssertEqual(engine.status.monitors.map(\.name), ["DELL U2723QX", "LG"])
        XCTAssertEqual(engine.status.monitors.map(\.mode), [.nits, .percent])
        world.choose(engine, "L") { $0.percent = Calibration(dark: 10) }
        world.run(engine, for: 1)
        XCTAssertEqual(lg.value, 37)
        XCTAssertEqual(dell.values, [50])
        world.choose(engine, "A") { $0.mode = .percent }
        world.run(engine, for: 1)
        XCTAssertEqual(dell.value, 30)
        XCTAssertEqual(lg.value, 37)
    }

    func testTwoMonitorsOfOneModelShareSettingsButNotState() {
        let twin = World.Monitor(world, id: "A", name: "DELL U2723QX", value: 10)
        twin.port = "2"
        world.displays = [dell, twin]
        let engine = world.engine()
        engine.setSync(true)
        world.run(engine, for: 3)
        XCTAssertEqual(engine.status.monitors.map(\.name), ["DELL U2723QX", "DELL U2723QX (2)"])
        XCTAssertEqual([dell.value, twin.value], [50, 50])
        world.choose(engine) { $0.nits = Calibration(bright: -20) }
        world.run(engine, for: 1)
        XCTAssertEqual([dell.value, twin.value], [40, 40])
    }

    func testASilentMonitorDoesNotStopTheOthers() {
        lg.answers = false
        world.displays = [lg, dell]
        let engine = world.engine()
        engine.setSync(true)
        world.run(engine, for: 3)
        world.nits = 100
        world.run(engine, for: 60)
        XCTAssertEqual(dell.value, 25)
        XCTAssertEqual(engine.status.monitors.map(\.problem), [nil, .noAnswer])
        XCTAssertNil(engine.status.problem)
        XCTAssertLessThan(lg.reads, 10)
        XCTAssertEqual(lg.values, [])
        lg.answers = true
        world.run(engine, for: 40)
        XCTAssertEqual(lg.value, 50)
        XCTAssertNil(engine.status.monitors[1].problem)
    }

    func testAConflictStopsOnlyThatMonitor() {
        let engine = syncedPair()
        world.run(engine, for: 60, each: { self.lg.value = 77 })
        XCTAssertTrue(engine.status.syncOn)
        XCTAssertEqual(engine.status.monitors.map(\.problem), [nil, .conflict])
        let writes = lg.writes.count
        world.nits = 100
        world.slider = 0.2
        world.run(engine, for: 10)
        XCTAssertEqual(dell.value, 25)
        XCTAssertEqual(lg.writes.count, writes)
        // Also after it was looked for again.
        engine.displaysChanged()
        world.run(engine, for: 10)
        XCTAssertEqual(lg.writes.count, writes)
        XCTAssertEqual(engine.status.monitors[1].problem, .conflict)
        // Off and on resumes it.
        engine.setSync(false)
        engine.setSync(true)
        world.run(engine, for: 3)
        XCTAssertEqual(lg.value, 20)
        XCTAssertEqual(engine.status.monitors.map(\.problem), [nil, nil])
    }

    func testTheSwitchGoesOffOnceEveryMonitorIsStopped() {
        let engine = syncedPair()
        world.run(engine, for: 60, each: { self.lg.value = 77 })
        XCTAssertTrue(engine.status.syncOn)
        world.run(engine, for: 60, each: { self.dell.value = 77 })
        XCTAssertFalse(engine.status.syncOn)
    }

    func testPluggingAndUnpluggingWhileRunning() {
        let engine = synced()
        world.displays = [dell, lg]
        engine.displaysChanged()
        world.run(engine, for: 3)
        XCTAssertEqual(lg.value, 50)
        world.displays = [dell]
        lg.isConnected = false
        engine.displaysChanged()
        world.run(engine, for: 3)
        XCTAssertEqual(engine.status.monitors.map(\.name), ["DELL U2723QX"])
        XCTAssertEqual(dell.values, [50])
    }

    func testAMonitorThatShowsUpLateIsFound() {
        let engine = synced()
        engine.displaysChanged()
        world.run(engine, for: 1)
        world.displays = [dell, lg]  // no second notice
        world.run(engine, for: 5)
        XCTAssertEqual(lg.value, 50)
    }

    func testAMonitorThatNeverAnswersIsNamedAndNeverWritten() {
        let tv = World.Monitor(world, id: "T", name: "TV", value: 70)
        tv.answers = false
        world.displays = [tv]
        let engine = world.engine()
        engine.setSync(true)
        world.run(engine, for: 120)
        XCTAssertEqual(engine.status.issue, .noAnswer)
        XCTAssertEqual(engine.status.displayName, "TV")
        XCTAssertLessThan(tv.reads, 10)
        XCTAssertEqual(tv.values, [])
    }

    func testAScreenWithoutDDCIsReportedAsUnsupported() {
        world.displays = []
        world.otherScreen = true
        let engine = world.engine()
        engine.setSync(true)
        world.run(engine, for: 10)
        XCTAssertEqual(engine.status.issue, .unsupported)
        XCTAssertLessThan(world.searches, 6)
    }

    func testSleepAndWake() {
        let engine = synced()
        engine.willSleep()
        XCTAssertNil(engine.nextTick)
        world.nits = 100
        engine.tick()
        XCTAssertEqual(dell.values, [50])
        world.time += 3600
        dell.value = 93  // may come back different; that is not a conflict
        engine.didWake()
        world.run(engine, for: 6)
        XCTAssertEqual(dell.value, 25)
        XCTAssertNil(engine.status.issue)
    }

    func testClosedLidLeavesTheMonitorAlone() {
        let engine = synced()
        for off in [nil, 0, .nan] as [Double?] {
            world.nits = off
            dell.value = 77
            world.run(engine, for: 30)
            XCTAssertEqual(engine.status.issue, .builtInOff)
        }
        XCTAssertEqual(dell.values, [50])
        XCTAssertTrue(engine.status.syncOn)
        world.nits = 200
        world.run(engine, for: 3)
        XCTAssertEqual(dell.value, 50)
        XCTAssertNil(engine.status.issue)
    }

    // MARK: Only the owner's changes

    /// Synced at 200 nits, then set to leave the sensor's changes alone.
    private func holding() -> SyncEngine {
        let engine = synced()
        engine.setFollowsSensor(false)
        engine.tick()
        return engine
    }

    /// The built-in brightness changes, and macOS reports it as it does for real.
    private func change(_ engine: SyncEngine, to nits: Double, byUser: Bool) {
        world.nits = nits
        world.slider = nits / 400
        engine.brightnessWasReported()
        if byUser { engine.userChangedBrightness(isFinished: false) }
    }

    /// The same, with the confirmation a second later.
    private func press(_ engine: SyncEngine, to nits: Double) {
        change(engine, to: nits, byUser: true)
        world.run(engine, for: 1)
        engine.userChangedBrightness(isFinished: true)
        world.run(engine, for: 0.5)
    }

    func testFollowsTheSensorUnlessToldOtherwise() {
        let engine = synced()
        change(engine, to: 100, byUser: false)
        world.run(engine, for: 2)
        XCTAssertEqual(dell.value, 25)
    }

    func testHoldsWhenTheSensorChangesTheBrightnessAndFollowsTheOwner() {
        let engine = holding()
        change(engine, to: 100, byUser: false)
        world.run(engine, for: 30)
        XCTAssertEqual(dell.values, [50])
        XCTAssertEqual(engine.status.nits, 100)
        press(engine, to: 120)
        XCTAssertEqual(dell.value, 30)
        change(engine, to: 300, byUser: false)
        world.run(engine, for: 30)
        XCTAssertEqual(dell.values, [50, 30])
        XCTAssertNil(engine.status.issue)
    }

    func testHoldsInPercentModeToo() {
        let engine = holding()
        world.choose(engine) { $0.mode = .percent }
        world.run(engine, for: 2)
        let held = dell.value
        change(engine, to: 100, byUser: false)
        world.run(engine, for: 10)
        XCTAssertEqual(dell.value, held)
        press(engine, to: 320)
        XCTAssertEqual(dell.value, 80)
    }

    func testAChangeByTheOwnerWhileTheSensorMovesEndsWithTheConfirmation() {
        let engine = holding()
        world.run(engine, for: 2) { change(engine, to: world.nits! - 2, byUser: false) }
        XCTAssertEqual(dell.values, [50])
        change(engine, to: 160, byUser: true)
        world.run(engine, for: 1) { change(engine, to: world.nits! - 1, byUser: false) }
        engine.userChangedBrightness(isFinished: true)
        world.run(engine, for: 0.6)
        let end = dell.value
        XCTAssertLessThan(end, 40)
        change(engine, to: 40, byUser: false)
        world.run(engine, for: 10)
        XCTAssertEqual(dell.value, end)
    }

    func testAChangeByTheOwnerEndsWithoutAConfirmation() {
        let engine = holding()
        for nits in [180.0, 160, 140] {  // Each key press gives it more time.
            change(engine, to: nits, byUser: true)
            world.run(engine, for: 1.5)
        }
        XCTAssertEqual(dell.value, 35)
        world.run(engine, for: 1)
        change(engine, to: 300, byUser: false)
        world.run(engine, for: 10)
        XCTAssertEqual(dell.value, 35)
    }

    func testThePanelsBuiltInSliderCountsAsTheOwnerWithoutAReport() {
        let engine = holding()
        for (slider, nits) in [(80.0, 320.0), (20, 80), (60, 240)] {
            engine.setBrightness(slider, of: .builtIn)
            world.nits = nits
            world.run(engine, for: 5)
            XCTAssertEqual(Double(dell.value), nits / 4)
        }
        XCTAssertTrue(engine.status.canTellUserChanges)
    }

    func testMatchesOnceWhenSyncOrTheSettingIsSwitched() {
        let engine = holding()
        change(engine, to: 100, byUser: false)
        world.run(engine, for: 5)
        engine.setSync(false)
        engine.setSync(true)
        world.run(engine, for: 2)
        XCTAssertEqual(dell.value, 25)
        change(engine, to: 200, byUser: false)
        world.run(engine, for: 5)
        XCTAssertEqual(dell.value, 25)
        engine.setFollowsSensor(true)
        world.run(engine, for: 2)
        XCTAssertEqual(dell.value, 50)
        engine.setFollowsSensor(false)
        engine.tick()
        change(engine, to: 100, byUser: false)
        world.run(engine, for: 5)
        XCTAssertEqual(dell.value, 50)
    }

    func testMatchesAtTheStart() {
        let engine = world.engine()
        engine.setFollowsSensor(false)
        engine.setSync(true)
        world.run(engine, for: 2)
        XCTAssertEqual(dell.value, 50)
    }

    func testACalibrationAndANewMonitorUseTheHeldBrightness() {
        let engine = holding()
        change(engine, to: 100, byUser: false)
        world.run(engine, for: 5)
        world.displays = [dell, world.lg]
        world.choose(engine, "L") { $0.mode = .percent }
        engine.displaysChanged()
        world.run(engine, for: 5)
        XCTAssertEqual(dell.value, 50)
        XCTAssertEqual(world.lg.value, 50)
        world.choose(engine) { $0.nits = Calibration(bright: -20) }
        world.run(engine, for: 1)
        XCTAssertEqual(dell.value, 40)
    }

    /// Asleep for an hour, during which the monitor came back different.
    private func wake(_ engine: SyncEngine) {
        engine.willSleep()
        world.time += 3600
        dell.value = 93
        dell.writes = []
        engine.didWake()
    }

    func testMatchesOnceAfterWakeWhenTheBrightnessHasSettled() {
        let engine = holding()
        wake(engine)
        world.run(engine, for: 0.6)
        change(engine, to: 180, byUser: false)
        world.run(engine, for: 2)  // the longest pause that was seen
        let start = world.time
        world.run(engine, for: 6.4) { change(engine, to: 180 - 12 * (world.time - start), byUser: false) }
        change(engine, to: 100, byUser: false)
        XCTAssertEqual(dell.values, [])
        world.run(engine, for: 4)
        XCTAssertEqual(dell.values, [25])
        change(engine, to: 300, byUser: false)
        world.run(engine, for: 30)
        XCTAssertEqual(dell.values, [25])
        XCTAssertNil(engine.status.issue)
        press(engine, to: 200)
        XCTAssertEqual(dell.value, 50)
    }

    func testDoesNotWaitForeverForTheBrightnessToSettle() {
        let engine = holding()
        wake(engine)
        var step = 0.0
        world.run(engine, for: 11.5) { step += 1; change(engine, to: 100 + step, byUser: false) }
        XCTAssertEqual(dell.values, [])
        world.run(engine, for: 5) { step += 1; change(engine, to: 100 + step, byUser: false) }
        XCTAssertEqual(dell.values.count, 1)
    }

    func testAKeyRightAfterWakeCountsAndTheReportOfMacOSDoesNot() {
        let engine = holding()
        wake(engine)
        change(engine, to: 60, byUser: true)  // macOS itself, as the display turns on
        world.run(engine, for: 1.2)
        change(engine, to: 100, byUser: false)
        XCTAssertEqual(dell.values, [])
        world.run(engine, for: 0.8)
        press(engine, to: 160)
        XCTAssertEqual(dell.values, [])
        world.run(engine, for: 3)
        XCTAssertEqual(dell.values, [40])
        change(engine, to: 300, byUser: false)
        world.run(engine, for: 10)
        XCTAssertEqual(dell.values, [40])
    }

    func testAKeyAtTheEndOfTheWaitIsFollowedToItsEnd() {
        let engine = holding()
        wake(engine)
        var step = 0.0
        world.run(engine, for: 11.8) { step += 1; change(engine, to: 100 + step, byUser: true) }
        press(engine, to: 320)
        XCTAssertEqual(dell.value, 80)
    }

    func testOpeningTheLidIsLikeWaking() {
        let engine = holding()
        world.nits = nil
        world.slider = nil
        world.run(engine, for: 60)
        change(engine, to: 60, byUser: true)
        world.run(engine, for: 2)
        change(engine, to: 100, byUser: false)
        world.run(engine, for: 2)
        XCTAssertEqual(dell.values, [50])
        world.run(engine, for: 3)
        XCTAssertEqual(dell.values, [50, 25])
        change(engine, to: 300, byUser: false)
        world.run(engine, for: 10)
        XCTAssertEqual(dell.values, [50, 25])
    }

    func testTurningTheBrightnessUpFromZeroIsNoReturn() {
        let engine = holding()
        press(engine, to: 0)
        world.run(engine, for: 10)
        engine.userChangedBrightness(isFinished: false)
        world.slider = 0.25  // before the display gets there
        world.run(engine, for: 0.2)
        change(engine, to: 100, byUser: true)
        world.run(engine, for: 0.6)
        XCTAssertEqual(dell.value, 25)
    }

    func testFollowsEverythingOnceMacOSKeepsQuiet() {
        let engine = holding()
        for nits in [100.0, 300] {
            XCTAssertTrue(engine.status.canTellUserChanges)
            (world.nits, world.slider) = (nits, nits / 400)
            world.run(engine, for: 5)
        }
        XCTAssertFalse(engine.status.canTellUserChanges)
        XCTAssertEqual(dell.value, 75)
        engine.setFollowsSensor(false)
        (world.nits, world.slider) = (200, 0.5)
        world.run(engine, for: 5)
        XCTAssertEqual(dell.value, 50)
    }

    func testOneUnreportedChangeIsForgiven() {
        let engine = holding()
        for nits in [100.0, 300, 100, 300] {
            (world.nits, world.slider) = (nits, nits / 400)
            world.run(engine, for: 5)
            engine.brightnessWasReported()
            world.run(engine, for: 1)
        }
        XCTAssertTrue(engine.status.canTellUserChanges)
        XCTAssertEqual(dell.values, [50])
    }

    // MARK: Sliders

    /// Sync off and the panel open, as when a monitor's slider shows.
    private func panel() -> (SyncEngine, SliderTarget) {
        let engine = world.engine()
        engine.setPanelOpen(true)
        world.run(engine, for: 1)
        return (engine, .monitor(engine.status.monitors[0].id))
    }

    /// What the app does when a slider moves.
    private func slide(_ engine: SyncEngine, _ target: SliderTarget, to value: Double) {
        engine.setBrightness(value, of: target)
        engine.tick()
    }

    func testAMonitorsSliderWritesAtOnce() {
        let (engine, monitor) = panel()
        XCTAssertEqual(engine.status.monitors[0].value, 93)
        XCTAssertEqual(engine.status.monitors[0].maxValue, 100)
        slide(engine, monitor, to: 40)
        XCTAssertEqual(dell.values, [40])
        XCTAssertEqual(engine.status.currentPercent, 40)
        world.run(engine, for: 5)
        XCTAssertEqual(dell.values, [40])
        XCTAssertEqual(engine.status.monitors[0].value, 40)
    }

    func testADragKeepsTheRateLimitAndEndsOnTheLatestValue() {
        let (engine, monitor) = panel()
        for value in 0..<100 {
            slide(engine, monitor, to: Double(value))
            XCTAssertEqual(engine.status.monitors[0].value, value)
            world.time += 0.01
        }
        world.run(engine, for: 3)
        XCTAssertEqual(dell.value, 99)
        XCTAssertLessThan(dell.writes.count, 12)
        for (a, b) in zip(dell.writes, dell.writes.dropFirst()) {
            XCTAssertGreaterThanOrEqual(b.time - a.time, SyncEngine.Timing.betweenWrites)
        }
    }

    func testTheLastValueIsWrittenThoughThePanelCloses() {
        let (engine, monitor) = panel()
        slide(engine, monitor, to: 40)
        slide(engine, monitor, to: 20)
        engine.setPanelOpen(false)
        XCTAssertNotNil(engine.nextTick)
        world.run(engine, for: 1)
        XCTAssertEqual(dell.values, [40, 20])
        XCTAssertNil(engine.nextTick)
    }

    func testASlowMonitorDoesNotPullTheSliderBack() {
        let (engine, monitor) = panel()
        dell.lag = 1
        slide(engine, monitor, to: 40)
        world.run(engine, for: 3, each: { XCTAssertEqual(engine.status.monitors[0].value, 40) })
        XCTAssertEqual(dell.values, [40])
    }

    func testAMonitorsSliderFollowsItsButtons() {
        let (engine, monitor) = panel()
        slide(engine, monitor, to: 40)
        world.run(engine, for: 3)
        dell.value = 65
        world.run(engine, for: 3)
        XCTAssertEqual(engine.status.monitors[0].value, 65)
    }

    func testAMonitorsSliderIsIgnoredWithSyncOn() {
        let engine = synced()
        slide(engine, .monitor(engine.status.monitors[0].id), to: 10)
        world.run(engine, for: 3)
        XCTAssertEqual(dell.values, [50])
    }

    func testASliderWriteIsNotAConflictWhenSyncIsTurnedOn() {
        // Also from the value sync wants, where turning it on seems to need no write.
        for (start, lag) in [(93, 0.0), (93, 0.3), (93, 1.0), (50, 0.3), (50, 1.0)] {
            world = World()
            dell.value = UInt16(start)
            let (engine, monitor) = panel()
            dell.lag = lag
            slide(engine, monitor, to: 80)
            engine.setSync(true)
            world.run(engine, for: 5)
            XCTAssertEqual(dell.value, 50, "from \(start), lag \(lag)")
            XCTAssertNil(engine.status.issue, "from \(start), lag \(lag)")
            // One change from outside is still forgiven, so none was counted before.
            dell.value = 80
            world.run(engine, for: 30)
            XCTAssertEqual(dell.value, 50, "from \(start), lag \(lag)")
            XCTAssertNil(engine.status.issue, "from \(start), lag \(lag)")
        }
    }

    func testAMonitorStoppedByAConflictCanBeSetOnceSyncIsOff() {
        let engine = synced()
        for _ in 0..<2 {
            dell.value = 90
            world.run(engine, for: 15)
        }
        XCTAssertFalse(engine.status.syncOn)
        engine.setPanelOpen(true)
        world.run(engine, for: 1)
        // With the switch off the owner may set it by hand.
        slide(engine, .monitor(engine.status.monitors[0].id), to: 30)
        world.run(engine, for: 3)
        XCTAssertEqual(dell.value, 30)
    }

    func testTheBuiltInSliderSetsTheSystemBrightnessAndTheMonitorFollows() {
        let engine = world.engine()
        engine.setSync(true)
        world.choose(engine) { $0.mode = .percent }
        world.run(engine, for: 3)
        slide(engine, .builtIn, to: 80)
        XCTAssertEqual(world.sliderWrites, [0.8])
        XCTAssertEqual(engine.status.builtInPercent, 80)
        world.run(engine, for: 3)
        XCTAssertEqual(dell.value, 80)
        XCTAssertNil(engine.status.issue)
    }

    func testNoBuiltInSliderWhileThatDisplayIsOff() {
        let (engine, _) = panel()
        world.nits = nil
        world.slider = nil  // the lid is closed
        world.run(engine, for: 2)
        XCTAssertNil(engine.status.builtInPercent)
        slide(engine, .builtIn, to: 80)
        world.slider = 0.5  // asleep, say
        world.run(engine, for: 2)
        XCTAssertNil(engine.status.builtInPercent)
        slide(engine, .builtIn, to: 80)
        XCTAssertEqual(world.sliderWrites, [])
    }

    func testTheBuiltInSliderStaysWhenItTurnsTheDisplayDark() {
        let (engine, _) = panel()
        slide(engine, .builtIn, to: 0)
        world.nits = 0
        world.run(engine, for: 2)
        XCTAssertEqual(engine.status.builtInPercent, 0)
        slide(engine, .builtIn, to: 30)
        XCTAssertEqual(world.sliderWrites, [0, 0.3])
    }

    func testNoWriteModeBlocksTheSliders() {
        let engine = world.engine(writesAllowed: false)
        engine.setPanelOpen(true)
        world.run(engine, for: 1)
        slide(engine, .builtIn, to: 80)
        slide(engine, .monitor(engine.status.monitors[0].id), to: 10)
        world.run(engine, for: 3)
        XCTAssertEqual(world.sliderWrites, [])
        XCTAssertEqual(dell.values, [])
        XCTAssertEqual(engine.status.monitors[0].value, 93)
    }
}
