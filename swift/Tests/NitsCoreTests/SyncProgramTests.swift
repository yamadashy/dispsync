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

    /// `script` can use $LOG for the log, and `say N ON PROBLEM` for a status with one monitor after N lines.
    private func start(
        _ script: String, settings: @escaping (String, Bool) -> MonitorSettings = { _, _ in MonitorSettings() }
    ) throws {
        let program = folder.appending(path: "program")
        try """
            #!/bin/sh
            LOG='\(log.path)'
            say() {
              echo 'status {"lines":'$1',"syncOn":'$2',"nits":200,"monitors":[{"id":"a","settingsKey":"k","name":"DELL U2723QX","value":50,"maxValue":100'${3:+',"problem":"'$3'"'}'}]}'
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
        engine = SyncProgram(program: program, loadSettings: settings, secondsUntilStart: { _ in 0.01 }) { [weak self] in
            self?.statuses.append($0)
        }
    }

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
            return MonitorSettings(nits: Calibration(bright: 28.88, dark: 0.00001))
        }
        engine.setSync(true)
        wait("a status") { !self.statuses.isEmpty }
        XCTAssertEqual(logged, ["start", "sync on", "settings k nits 28.880000 0.000010"])
        XCTAssertEqual(asked, ["k true"])
        let status = statuses[0]
        XCTAssertTrue(status.syncOn)
        XCTAssertEqual(status.nits, 200)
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
        wait("the line") { self.logged.last == "settings k percent" }
    }

    func testAProgramThatEndsIsStartedAgainAndHearsAllAgain() throws {
        try start(
            """
            while read -r line; do
              echo "$line" >> "$LOG"
              case $line in
                'sync on') [ "$(grep -c start "$LOG")" = 1 ] && exit 142; say 3 true;;
              esac
            done
            """)
        engine.willSleep()
        engine.setPanelOpen(true)
        engine.setSync(true)
        wait("a status") { !self.statuses.isEmpty }
        let all = ["start", "sleep", "panel on", "sync on"]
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
                'panel on') say 1 false;;
              esac
            done
            """)
        engine.setSync(true)
        wait("the conflict") { self.statuses.last?.monitors.first?.problem == .conflict }
        XCTAssertEqual(statuses.last?.syncOn, false)
        wait("the next start") { self.logged.filter { $0 == "start" }.count == 2 }
        engine.setPanelOpen(true)
        wait("its status") { self.statuses.last?.monitors.first?.problem == nil }
        XCTAssertEqual(logged, ["start", "sync on", "start", "panel on"])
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
        wait("the next start") { self.logged.count == 2 }
        engine.setPanelOpen(true)
        wait("its line") { self.logged.count == 3 }
        XCTAssertEqual(logged, ["start", "start", "panel on"])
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
            echo 'status {"lines":1,"syncOn":true,"problem":"builtInOff","monitors":[{"id":"a","settingsKey":"k","name":"LG"},{"id":"b","settingsKey":"k","name":"LG","problem":"notYet"}]}'
            read -r line
            """)
        engine.setSync(true)
        wait("a status") { !self.statuses.isEmpty }
        XCTAssertEqual(statuses[0].problem, .builtInOff)
        XCTAssertEqual(statuses[0].monitors.map(\.name), ["LG", "LG (2)"])
        XCTAssertEqual(statuses[0].monitors.map(\.problem), [nil, .notYet])
        XCTAssertEqual(statuses[0].monitors.map(\.mode), [.percent, .percent])
        XCTAssertNil(statuses[0].monitors[0].currentPercent)
    }
}
