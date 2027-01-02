import XCTest

@testable import NitsCore

/// With a shell script in place of the program in Lyren.
final class SyncProgramTests: XCTestCase {
    private var folder: URL!
    private var log: URL { folder.appending(path: "log") }
    private var engine: SyncProgram!
    private var statuses: [SyncStatus] = []

    override func setUpWithError() throws {
        folder = .temporaryDirectory.appending(path: "dispsync-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data().write(to: log)
    }

    override func tearDownWithError() throws {
        engine?.stop()
        try FileManager.default.removeItem(at: folder)
    }

    /// `script` can use $LOG for the log, and `say N ON PROBLEM TELLS` for a status with one monitor after N lines.
    private func start(
        _ script: String, settings: @escaping (String, Bool) -> MonitorSettings = { _, _ in MonitorSettings() }
    ) throws {
        let program = folder.appending(path: "program")
        try """
            #!/bin/sh
            LOG='\(log.path)'
            say() {
              echo 'status {"lines":'$1',"syncOn":'$2',"canTellUserChanges":'${4:-true}',"nits":200,"builtInPercent":50,"monitors":[{"id":"a","settingsKey":"k","name":"DELL U2723QX","value":50,"maxValue":100'${3:+',"problem":"'$3'"'}'}]}'
            }
            echo start >> "$LOG"
            \(script)
            """.write(to: program, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        make(program, settings: settings)
    }

    private func make(
        _ program: URL, settings: @escaping (String, Bool) -> MonitorSettings = { _, _ in MonitorSettings() }
    ) {
        let watch: (@escaping (BrightnessEvent) -> Void) -> AnyObject? = { [weak self] onEvent in
            guard let self else { return nil }
            lock.lock()  // This is not on the main thread.
            defer { lock.unlock() }
            timesAsked += 1
            guard builtInIsOn else { return nil }
            let watcher = Watcher(onEvent)
            made.append(Weak(watcher))
            return watcher
        }
        engine = SyncProgram(program: program, loadSettings: settings, watch: watch, secondsUntilStart: { _ in 0.01 }) { [weak self] in
            self?.statuses.append($0)
        }
    }

    /// Stands in for what listens to macOS.
    private final class Watcher {
        let onEvent: (BrightnessEvent) -> Void
        init(_ onEvent: @escaping (BrightnessEvent) -> Void) { self.onEvent = onEvent }
    }
    private struct Weak {
        weak var watcher: Watcher?
        init(_ watcher: Watcher) { self.watcher = watcher }
    }
    private let lock = NSLock()
    private var builtInIsOn = true
    private var timesAsked = 0
    private var made: [Weak] = []
    /// All that were made so far.
    private var watchers: [Weak] { lock.withLock { made } }
    private func hear(_ event: BrightnessEvent) { watchers.last?.watcher?.onEvent(event) }

    private var logged: [String] {
        ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    /// Generous, since starting a program takes long on a busy Mac.
    private func wait(_ what: String, line: UInt = #line, until isTrue: @escaping () -> Bool) {
        let end = Date().addingTimeInterval(20)
        while !isTrue() {
            guard Date() < end else { return XCTFail("\(what) did not happen: \(logged) \(statuses)", line: line) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        }
    }

    func testAnswersForTheSettingsAndShowsWhatTheProgramSays() throws {
        var asked: [String] = []
        try start(
            """
            while read -r line; do
              echo "$line" >> "$LOG"
              case $line in
                'sync on') echo 'settings k known';;
                settings*) say 2 true;;
              esac
            done
            """
        ) { key, isKnown in
            asked.append("\(key) \(isKnown)")
            return MonitorSettings(
                nits: Calibration(bright: 28.88, dark: 0.00001), percent: Calibration(bright: -10, dark: -0.5))
        }
        engine.setSync(true)
        wait("a status") { !self.statuses.isEmpty }
        XCTAssertEqual(logged, ["start", "sync on", "settings k nits 28.880000 0.000010 -10.000000 -0.500000"])
        XCTAssertEqual(asked, ["k true"])
        let status = statuses[0]
        XCTAssertTrue(status.syncOn)
        XCTAssertEqual(status.nits, 200)
        XCTAssertEqual(status.builtInPercent, 50)
        XCTAssertTrue(status.canTellUserChanges)
        XCTAssertNil(status.problem)
        let monitor = try XCTUnwrap(status.monitors.first)
        XCTAssertEqual([monitor.id, monitor.settingsKey, monitor.name], ["a", "k", "DELL U2723QX"])
        XCTAssertEqual(monitor.currentPercent, 50)
        XCTAssertEqual(monitor.maxValue, 100)
        XCTAssertEqual(monitor.mode, .nits)
        XCTAssertEqual(try XCTUnwrap(monitor.currentNits), 155.2, accuracy: 0.1)  // Half way, less the correction.
        XCTAssertEqual(monitor.settings.nits.bright, 28.88)
        XCTAssertNil(monitor.problem)

        // What is set here counts at once.
        engine.setSettings(MonitorSettings(mode: .percent), for: "k")
        wait("the new settings") { self.statuses.last?.monitors.first?.mode == .percent }
        wait("the line") { self.logged.last == "settings k percent 0.000000 0.000000 0.000000 0.000000" }
    }

    func testAProgramThatEndsIsStartedAgainAndHearsAllAgain() throws {
        try start(
            """
            while read -r line; do
              echo "$line" >> "$LOG"
              case $line in
                'sync on') [ "$(grep -c start "$LOG")" = 1 ] && exit 142; say 4 true;;
              esac
            done
            """)
        engine.willSleep()
        engine.setPanelOpen(true)
        engine.setFollowsSensor(false)
        engine.setSync(true)
        wait("a status") { !self.statuses.isEmpty }
        let all = ["start", "sleep", "panel on", "sensor off", "sync on"]
        XCTAssertEqual(logged, all + all)
        XCTAssertNil(statuses[0].problem)
    }

    func testSaysSoWhenItEndsAgainAndAgain() throws {
        try start("read -r line; say 1 true; [ \"$(grep -c start \"$LOG\")\" -gt 3 ] && read -r line; exit 1")
        engine.setSync(true)
        wait("the problem") { self.statuses.last?.problem == .engineStopped }
        XCTAssertGreaterThanOrEqual(logged.count, 3)
        XCTAssertEqual(statuses.last?.syncOn, true)
        XCTAssertEqual(statuses.last?.monitors, [])
        wait("another start that lasts") { self.statuses.last?.problem == nil }
        XCTAssertEqual(statuses.last?.monitors.count, 1)
    }

    func testStartingAgainLeavesNothingOpen() throws {
        func files() -> Int { (0..<Int32(1024)).filter { fcntl($0, F_GETFD) != -1 }.count }
        let before = files()
        try start("exit 1")
        wait("many starts") { self.logged.count >= 20 }
        engine.stop()
        XCTAssertLessThan(files(), before + 10)
        make(folder.appending(path: "nothing"))
        wait("as many without a program") { self.statuses.count { $0.problem == .engineStopped } >= 40 }
        XCTAssertLessThan(files(), before + 10)
    }

    func testSaysSoWhenThereIsNoProgram() {
        make(folder.appending(path: "nothing"))
        wait("the problem") { self.statuses.last?.problem == .engineStopped }
        XCTAssertEqual(statuses.last?.syncOn, false)
    }

    func testAStatusFromBeforeTheSwitchDoesNotTurnItBack() throws {
        try start("read -r line; say 0 false; read -r line; say 2 true; read -r line")
        engine.setSync(true)
        engine.setSettings(MonitorSettings(), for: "k")
        wait("a status with the monitor") { self.statuses.last?.monitors.isEmpty == false }
        XCTAssertFalse(statuses.contains { !$0.syncOn })
    }

    func testAMonitorLeftAloneStaysSoAfterARestart() throws {
        try start(
            """
            while read -r line; do
              echo "$line" >> "$LOG"
              case $line in
                'sync on') say 1 false conflict; exit 1;;
                'left a') say 1 false conflict;;
              esac
            done
            """)
        engine.setSync(true)
        wait("the conflict") { self.statuses.last?.monitors.first?.problem == .conflict }
        XCTAssertEqual(statuses.last?.syncOn, false)
        wait("the next start") { self.logged.filter { $0 == "start" }.count == 2 }
        wait("its status") { self.statuses.count == 2 }
        XCTAssertEqual(logged, ["start", "sync on", "start", "left a"])
        XCTAssertEqual(statuses.last?.monitors.first?.problem, .conflict)
    }

    /// Sync goes on with the others then, and the next program does not know why one was left alone.
    func testAMonitorLeftAloneBesideOthersStaysSoAfterARestart() throws {
        try start(
            """
            while read -r line; do
              echo "$line" >> "$LOG"
              case $line in
                'sync on') [ "$(grep -c start "$LOG")" = 1 ] && { say 1 true conflict; exit 1; };;
                'left a') say 2 true conflict;;
              esac
            done
            """)
        engine.setSync(true)
        wait("both statuses") { self.statuses.count == 2 }
        XCTAssertEqual(logged, ["start", "sync on", "start", "sync on", "left a"])
        XCTAssertEqual(statuses.last?.syncOn, true)
    }

    func testTurningSyncOnTakesUpAMonitorLeftAlone() throws {
        try start(
            """
            if [ "$(grep -c start "$LOG")" = 1 ]; then
              read -r line; say 1 true conflict; read -r line; exit 1
            fi
            while read -r line; do echo "$line" >> "$LOG"; done
            """)
        engine.setSync(true)
        wait("the conflict") { self.statuses.last?.monitors.first?.problem == .conflict }
        engine.setSync(true)
        wait("the next start") { self.logged.count >= 3 }
        engine.didWake()
        wait("the last line") { self.logged.last == "wake" }
        XCTAssertEqual(logged, ["start", "start", "sync on", "wake"])
    }

    /// What it said last counts, however soon it ends after that.
    func testLastWordsAreHeard() throws {
        let many = (1...200).map { "say \($0) true" }.joined(separator: "; ")
        try start(
            """
            read -r line
            [ "$(grep -c start "$LOG")" = 1 ] || { echo "$line" >> "$LOG"; exit 1; }
            \(many); say 201 false conflict; exit 1
            """)
        engine.setSync(true)
        wait("the line of the next start") { self.logged.count >= 3 }
        XCTAssertEqual(logged.prefix(3), ["start", "start", "left a"])  // It may have been started again by now.
        XCTAssertTrue(statuses.contains { $0.monitors.first?.problem == .conflict && !$0.syncOn })
    }

    func testAProgramThatDoesNotListenIsReplaced() throws {
        try start("[ \"$(grep -c start \"$LOG\")\" = 1 ] && exec sleep 100; read -r line; say 1 true; read -r line")
        engine.setSync(true)
        wait("the start") { self.logged == ["start"] }
        for _ in 0..<2000 { engine.setSettings(MonitorSettings(), for: "k") }  // More than a pipe holds.
        wait("a status of the next one") { self.statuses.last?.monitors.isEmpty == false }
        XCTAssertEqual(logged, ["start", "start"])
    }

    private let logsAll = "while read -r line; do echo \"$line\" >> \"$LOG\"; done"

    func testSaysWhereTheSlidersArePut() throws {
        try start(logsAll)
        engine.setBrightness(33.333, of: .builtIn)
        engine.setBrightness(61.5, of: .monitor("DELL U2723QX/1@dispext0"))
        engine.setBrightness(.nan, of: .builtIn)
        wait("the lines") { self.logged.count == 3 }
        XCTAssertEqual(logged, ["start", "slide built-in 3333", "slide monitor 62 DELL U2723QX/1@dispext0"])
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        engine.setBrightness(120, of: .builtIn)
        wait("its line") { self.logged.last == "slide built-in 10000" }
    }

    /// The first value goes out at once and the last one always, but not all between them.
    func testADragDoesNotPileUp() throws {
        try start(logsAll)
        for n in 0...5000 { engine.setBrightness(Double(n) / 100, of: .builtIn) }
        wait("the last value") { self.logged.last == "slide built-in 5000" }
        XCTAssertEqual(logged[1], "slide built-in 0")
        XCTAssertLessThan(logged.count, 1000)
    }

    func testListensToMacOSOnlyWhileTheSensorIsNotFollowed() throws {
        try start(logsAll)
        engine.setSync(true)
        wait("its line") { self.logged.last == "sync on" }
        XCTAssertEqual(watchers.count, 0)
        engine.setFollowsSensor(false)
        wait("its line") { self.logged.last == "sensor off" && self.watchers.count == 1 }
        hear(.changedByUser)
        wait("its line") { self.logged.last == "owner moves" }
        hear(.changed)
        wait("its line") { self.logged.last == "reported" }
        for _ in 0..<100 { hear(.changedByUser) }
        hear(.userFinished)
        wait("its line") { self.logged.last == "owner done" }
        XCTAssertLessThan(logged.count, 20)
        for (count, change) in [(2, engine.displaysChanged), (3, engine.didWake)] {
            change()
            wait("another one") { self.watchers.count == count && self.watchers[count - 2].watcher == nil }
        }
        engine.setFollowsSensor(true)
        wait("none") { self.logged.last == "sensor on" && self.watchers.allSatisfy { $0.watcher == nil } }
    }

    func testListensOnceTheBuiltInDisplayIsBack() throws {
        builtInIsOn = false
        try start("read -r line; echo \"$line\" >> \"$LOG\"; read -r line; say 2 true; read -r line")
        engine.setFollowsSensor(false)
        wait("its line") { self.logged.last == "sensor off" }
        XCTAssertEqual(watchers.count, 0)
        lock.withLock { builtInIsOn = true }
        engine.setSync(true)
        wait("a status") { !self.statuses.isEmpty }
        wait("one that listens") { self.watchers.count == 1 && self.watchers[0].watcher != nil }
    }

    /// The program says nothing more as long as nothing changes.
    func testAsksMacOSAgainWithoutAnotherStatus() throws {
        builtInIsOn = false
        try start("read -r line; read -r line; say 2 true; read -r line")
        engine.setFollowsSensor(false)
        engine.setSync(true)
        wait("a status") { !self.statuses.isEmpty }
        XCTAssertEqual(watchers.count, 0)
        lock.withLock { builtInIsOn = true }
        wait("one that listens") { self.watchers.count == 1 && self.watchers[0].watcher != nil }
        XCTAssertEqual(statuses.count, 1)
    }

    /// Without sync and with the panel closed, its last status may be from before the lid was closed.
    func testDoesNotKeepAskingMacOSWhileNobodyNeedsIt() throws {
        builtInIsOn = false
        try start("read -r line; read -r line; say 2 false; read -r line; read -r line")
        engine.setPanelOpen(true)
        engine.setFollowsSensor(false)
        wait("a status") { !self.statuses.isEmpty }
        engine.setPanelOpen(false)
        RunLoop.main.run(until: Date().addingTimeInterval(1.5))
        let asked = lock.withLock { timesAsked }
        RunLoop.main.run(until: Date().addingTimeInterval(1.5))
        XCTAssertEqual(lock.withLock { timesAsked }, asked)
        engine.setPanelOpen(true)
    }

    /// Once macOS has kept quiet about changes, the sensor is followed for as long as the app runs.
    func testRemembersThatMacOSReportsNothing() throws {
        try start(
            """
            while read -r line; do
              echo "$line" >> "$LOG"
              case $line in
                'sync on') say 2 true '' false; [ "$(grep -c start "$LOG")" = 1 ] && exit 1; say 1 true;;
              esac
            done
            """)
        engine.setFollowsSensor(false)
        engine.setSync(true)
        wait("the next start") { self.logged.count == 5 && self.statuses.count >= 2 }
        XCTAssertEqual(logged, ["start", "sensor off", "sync on", "start", "sync on"])
        XCTAssertTrue(statuses.allSatisfy { !$0.canTellUserChanges })
        XCTAssertTrue(watchers.allSatisfy { $0.watcher == nil })
    }

    func testStopWaitsForTheEnd() throws {
        try start("while read -r line; do echo \"$line\" >> \"$LOG\"; done; sleep 0.2; echo end >> \"$LOG\"")
        engine.setSync(true)
        wait("the line") { self.logged.last == "sync on" }
        engine.stop()
        XCTAssertEqual(logged, ["start", "sync on", "end"])
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertEqual(logged.last, "end")  // and it does not start again
    }

    func testNumbersMonitorsWithTheSameName() throws {
        try start(
            """
            read -r line
            echo 'status {"lines":1,"syncOn":true,"canTellUserChanges":true,"problem":"builtInOff","monitors":[{"id":"a","settingsKey":"k","name":"LG"},{"id":"b","settingsKey":"k","name":"LG","problem":"noAnswer"}]}'
            read -r line
            """)
        engine.setSync(true)
        wait("a status") { !self.statuses.isEmpty }
        XCTAssertEqual(statuses[0].problem, .builtInOff)
        XCTAssertEqual(statuses[0].monitors.map(\.name), ["LG", "LG (2)"])
        XCTAssertEqual(statuses[0].monitors.map(\.problem), [nil, .noAnswer])
        XCTAssertEqual(statuses[0].monitors.map(\.mode), [.percent, .percent])
        XCTAssertNil(statuses[0].monitors[0].currentPercent)
    }
}
