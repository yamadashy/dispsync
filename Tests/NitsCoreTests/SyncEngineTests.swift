import XCTest
@testable import NitsCore

private final class World {
    final class Monitor: AdjustableDisplay {
        unowned let world: World
        let id: String
        let name: String
        var value: UInt16
        var isConnected = true
        var answers = true
        var takesWrites = true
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
            return (value, 100)
        }

        func sendBrightness(_ new: UInt16) throws {
            guard answers else { throw Failure("silent") }
            writes.append((world.time, new))
            world.time += 0.03
            if takesWrites { value = new }
        }
    }

    var time = 1000.0
    var nits: Double? = 200
    var displays: [Monitor] = []
    var searches = 0
    let folder = FileManager.default.temporaryDirectory.appending(path: "dispsync-\(UUID().uuidString)")
    lazy var store = SavedBrightnessStore(file: folder.appending(path: "saved.json"))
    lazy var dell = Monitor(self, id: "A", name: "DELL U2723QX", value: 93)

    init() { displays = [dell] }

    func engine(writesAllowed: Bool = true) -> SyncEngine {
        var changer = BrightnessChanger(store: store)
        changer.now = { self.time }
        changer.pause = { self.time += 0.05 }
        return SyncEngine(
            changer: changer, writesAllowed: writesAllowed, readNits: { self.nits },
            findDisplays: {
                self.searches += 1
                return writesAllowed ? self.displays : self.displays.map { NoWriteDisplay($0) }
            },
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
    override func tearDown() { try? FileManager.default.removeItem(at: world.folder) }

    private func synced() -> SyncEngine {
        let engine = world.engine()
        engine.setSync(true)
        world.run(engine, for: 3)
        XCTAssertEqual(dell.value, 50)
        XCTAssertNil(engine.status.problem)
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
        engine.setCalibration(Calibration(bright: -20))
        world.run(engine, for: 1)
        XCTAssertEqual(engine.status.currentNits!, 465, accuracy: 1e-9)
        XCTAssertEqual(dell.values, [])
        XCTAssertNil(try world.store.load())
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
        engine.restoreOriginal()
        XCTAssertEqual(dell.values, [])
        XCTAssertNil(try world.store.load())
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
        XCTAssertNil(engine.status.problem)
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
        engine.setCalibration(Calibration(bright: -20))
        world.run(engine, for: 1)
        XCTAssertEqual(dell.value, 40)
    }

    // MARK: Saving and restoring

    func testSavesBeforeTheFirstWriteAndRestores() throws {
        let engine = synced()
        XCTAssertEqual(engine.status.savedValue, 93)
        world.nits = 100
        world.run(engine, for: 2)
        XCTAssertEqual(try world.store.load()?.value, 93)
        engine.restoreOriginal()
        XCTAssertEqual(dell.value, 93)
        XCTAssertFalse(engine.status.syncOn)
        XCTAssertNil(engine.status.savedValue)
        world.run(engine, for: 20)
        XCTAssertEqual(dell.value, 93)
    }

    func testDoesNotWriteIfSavingFailsAndRecovers() throws {
        try Data().write(to: world.folder)  // a file where the folder should be
        let engine = world.engine()
        engine.setSync(true)
        world.run(engine, for: 20)
        XCTAssertEqual(dell.values, [])
        XCTAssertEqual(engine.status.problem, .saveFailed)
        try FileManager.default.removeItem(at: world.folder)
        world.run(engine, for: 40)
        XCTAssertEqual(dell.values, [50])
        XCTAssertNil(engine.status.problem)
    }

    func testRestoreWithTheMonitorGoneKeepsTheSave() {
        let engine = synced()
        world.displays = []
        engine.restoreOriginal()
        XCTAssertEqual(engine.status.problem, .notConnected)
        XCTAssertEqual(engine.status.savedValue, 93)
    }

    // MARK: Something else changes the monitor

    func testOneOutsideChangeIsCorrected() {
        let engine = synced()
        dell.value = 77
        world.run(engine, for: 15)
        XCTAssertEqual(dell.value, 50)
        XCTAssertTrue(engine.status.syncOn)
        XCTAssertNil(engine.status.problem)
    }

    func testGivesWayWhenItKeepsHappening() {
        let engine = synced()
        world.run(engine, for: 60, each: { self.dell.value = 77 })
        XCTAssertEqual(engine.status.problem, .conflict)
        XCTAssertFalse(engine.status.syncOn)
        XCTAssertLessThanOrEqual(dell.writes.count, 3)
        // The message stays, also with the panel open, until sync is turned on again.
        engine.setPanelOpen(true)
        world.run(engine, for: 10)
        XCTAssertEqual(engine.status.problem, .conflict)
        engine.setSync(true)
        world.run(engine, for: 3)
        XCTAssertNil(engine.status.problem)
        XCTAssertEqual(dell.value, 50)
    }

    func testNoticesAnotherSyncWhileTheBrightnessMoves() {
        let engine = synced()
        // Like BetterDisplay: also follows the built-in, in percent of its 600 nits.
        world.run(engine, for: 10) {
            self.world.nits = min(self.world.nits! + 1, 390)
            self.dell.value = UInt16(self.world.nits! / 6)
        }
        XCTAssertEqual(engine.status.problem, .conflict)
    }

    func testAnotherSyncWinningAfterALargeMoveIsAConflict() {
        let engine = synced()
        for nits in [360.0, 80] {
            // Our own values pass through the one the other app ends on.
            let step = (nits - world.nits!) / 20
            world.run(engine, for: 2.5, each: { if abs(self.world.nits! - nits) > 1 { self.world.nits! += step } })
            world.run(engine, for: 6, each: { self.dell.value = nits > 200 ? 60 : 40 })
        }
        XCTAssertEqual(engine.status.problem, .conflict)
    }

    // MARK: Failures

    func testAMonitorThatIgnoresWritesIsNotAConflictAndNotHammered() {
        dell.takesWrites = false
        let engine = world.engine()
        engine.setSync(true)
        world.run(engine, for: 120)
        XCTAssertEqual(engine.status.problem, .notTaken)
        XCTAssertTrue(engine.status.syncOn)
        XCTAssertLessThan(dell.writes.count, 10)
        dell.takesWrites = true
        world.run(engine, for: 40)
        XCTAssertEqual(dell.value, 50)
        XCTAssertNil(engine.status.problem)
    }

    func testASilentMonitorIsRetriedSlowlyAndRecovers() {
        let engine = synced()
        dell.answers = false
        world.nits = 100
        let before = dell.reads
        world.run(engine, for: 120)
        XCTAssertEqual(engine.status.problem, .noAnswer)
        XCTAssertLessThan(dell.reads - before, 10)
        dell.answers = true
        world.run(engine, for: 40)
        XCTAssertEqual(dell.value, 25)
        XCTAssertNil(engine.status.problem)
    }

    // MARK: Coming and going

    func testUnplugAndReplug() {
        let engine = synced()
        world.displays = []
        dell.isConnected = false
        world.nits = 100
        world.run(engine, for: 30)
        XCTAssertEqual(engine.status.problem, .notConnected)
        XCTAssertNil(engine.status.displayName)
        XCTAssertEqual(dell.values, [50])
        world.displays = [dell]
        dell.isConnected = true
        engine.displaysChanged()
        world.run(engine, for: 2)
        XCTAssertEqual(dell.values, [50, 25])
        XCTAssertNil(engine.status.problem)
    }

    func testNeverWritesToAnotherMonitorAfterASwap() {
        let engine = synced()
        let other = World.Monitor(world, id: "B", name: "DELL U2723QE", value: 70)
        dell.isConnected = false
        world.displays = [other]
        world.nits = 100
        world.run(engine, for: 30)
        engine.displaysChanged()
        world.run(engine, for: 30)
        XCTAssertEqual(other.values, [])
        XCTAssertEqual(dell.values, [50])
        XCTAssertEqual(engine.status.problem, .otherDisplay(savedName: "DELL U2723QX"))
        engine.restoreOriginal()
        XCTAssertEqual(other.values, [])
        // Both connected: only the saved one is used.
        world.displays = [other, dell]
        dell.isConnected = true
        engine.setSync(true)
        world.run(engine, for: 3)
        XCTAssertEqual(dell.value, 25)
        XCTAssertEqual(other.values, [])
    }

    func testUnknownModelIsLeftAlone() {
        let other = World.Monitor(world, id: "C", name: "LG", value: 70)
        world.displays = [other]
        let engine = world.engine()
        engine.setSync(true)
        world.run(engine, for: 20)
        XCTAssertEqual(other.values, [])
        XCTAssertEqual(engine.status.problem, .unknownModel(name: "LG"))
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
        XCTAssertNil(engine.status.problem)
    }

    func testClosedLidLeavesTheMonitorAlone() {
        let engine = synced()
        for off in [nil, 0, .nan] as [Double?] {
            world.nits = off
            dell.value = 77
            world.run(engine, for: 30)
            XCTAssertEqual(engine.status.problem, .builtInOff)
        }
        XCTAssertEqual(dell.values, [50])
        XCTAssertTrue(engine.status.syncOn)
        world.nits = 200
        world.run(engine, for: 3)
        XCTAssertEqual(dell.value, 50)
        XCTAssertNil(engine.status.problem)
    }
}
