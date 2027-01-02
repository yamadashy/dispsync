import Foundation

/// The engine in Lyren. It is a program in the app that reads the displays and keeps the monitors in step by itself.
/// This passes on what the owner does, turns what the program says into the status, and starts it again when it ends.
/// lyren/README.md has the lines.
///
/// It cannot do all yet: the sliders, the guided setup and the choice about the sensor are missing. The app offers none
/// of them with this engine, so nothing asks for them here.
public final class SyncProgram: MonitorSync {
    /// One run of the program.
    private final class Run {
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        let startedAt = ProcessInfo.processInfo.systemUptime
        var source: DispatchSourceRead?
        var unread = Data()
        /// All that it said was read.
        var isSilent = false
        var hasExited = false
        /// How many lines it was sent, and which of them was the last to turn sync on or off.
        var lines = 0
        var syncLine = 0
    }

    private let program: URL
    private let arguments: [String]
    private let loadSettings: (String, Bool) -> MonitorSettings
    private let secondsUntilStart: (Int) -> TimeInterval
    private let onStatus: (SyncStatus) -> Void
    private let queue = DispatchQueue(label: "dispsync.program", qos: .userInitiated)

    // All below is only used on `queue`.

    /// Nil while there is none.
    private var run: Run?
    /// How often in a row it has ended soon.
    private var failures = 0
    private var isStopped = false
    /// What the program said last. Nil if nobody knows any more what the displays show.
    private var said: Said?
    private let awake = KeepAwake()
    // A program that starts again has to hear these. It asks for the settings by itself.
    private var syncOn = false
    private var panelOpen = false
    private var asleep = false
    private var settings: [String: MonitorSettings] = [:]

    /// After so many failures in a row, the status says so.
    static let patience = 3
    /// A program that ran this long had no failure at the start.
    private static let soundAfter = 60.0

    /// `loadSettings` gets a monitor's settings key and whether its model is known. `secondsUntilStart` tells from the number
    /// of failures in a row how long to wait. `onStatus` is called on the main queue.
    public init(
        program: URL, arguments: [String] = [], loadSettings: @escaping (String, Bool) -> MonitorSettings,
        secondsUntilStart: @escaping (Int) -> TimeInterval = { min(pow(2, Double($0 - 1)), 30) },
        onStatus: @escaping (SyncStatus) -> Void
    ) {
        (self.program, self.arguments, self.loadSettings) = (program, arguments, loadSettings)
        (self.secondsUntilStart, self.onStatus) = (secondsUntilStart, onStatus)
        queue.async { self.start() }
    }

    // MARK: What the app asks

    public func setSync(_ on: Bool) {
        queue.async { [self] in
            syncOn = on
            sayToSync()
        }
    }

    public func setSettings(_ new: MonitorSettings, for key: String) {
        queue.async { [self] in
            settings[key] = new
            say(Self.line(for: new, key: key))
            publish()
        }
    }

    public func setPanelOpen(_ open: Bool) {
        queue.async { [self] in
            guard open != panelOpen else { return }
            panelOpen = open
            say(open ? "panel on" : "panel off")
        }
    }

    public func displaysChanged() { queue.async { [self] in say("displays") } }

    public func willSleep() {
        queue.async { [self] in
            asleep = true
            say("sleep")
        }
    }

    public func didWake() {
        queue.async { [self] in
            asleep = false
            say("wake")
        }
    }

    public func stop() {
        queue.sync {
            isStopped = true
            guard let run else { return }
            self.run = nil
            run.process.terminationHandler = nil  // It holds this run, with its pipes.
            run.source?.cancel()
            try? run.input.fileHandleForWriting.close()  // It ends then, but not in the middle of a request.
            let limit = ProcessInfo.processInfo.systemUptime + 2
            while run.process.isRunning {
                if ProcessInfo.processInfo.systemUptime > limit { kill(run.process.processIdentifier, SIGKILL) }
                usleep(5000)
            }
        }
    }

    public func lookBriefly() {}
    public func setFollowsSensor(_ on: Bool) {}
    public func setBrightness(_ value: Double, of target: SliderTarget) {}
    public func setSetup(_ demand: SetupDemand?) {}
    public func keepSetup() {}
    public func endSetupAtOnce() {}

    // MARK: The program

    private func start() {
        guard run == nil, !isStopped else { return }
        let new = Run()
        new.process.executableURL = program
        new.process.arguments = arguments
        new.process.standardInput = new.input
        new.process.standardOutput = new.output
        new.process.qualityOfService = .userInitiated
        new.process.terminationHandler = { [weak self] _ in
            self?.queue.async {
                new.hasExited = true
                self?.end(new)
            }
        }
        run = new
        // Nothing here waits for the program, so a full pipe means that it does not listen.
        let file = new.input.fileHandleForWriting.fileDescriptor
        _ = fcntl(file, F_SETFL, fcntl(file, F_GETFL) | O_NONBLOCK)
        _ = fcntl(file, F_SETNOSIGPIPE, 1)
        do { try new.process.run() } catch {
            (new.hasExited, new.isSilent) = (true, true)
            return end(new)
        }
        let said = new.output.fileHandleForReading
        let source = DispatchSource.makeReadSource(fileDescriptor: said.fileDescriptor, queue: queue)
        source.setEventHandler { [weak self] in self?.read(from: new) }
        source.setCancelHandler { try? said.close() }
        new.source = source
        source.resume()
        if asleep { say("sleep") }
        if panelOpen { say("panel on") }
        if syncOn { sayToSync() }
    }

    private func sayToSync() {
        say(syncOn ? "sync on" : "sync off")
        if let run { run.syncLine = run.lines }
    }

    private func say(_ line: String) {
        guard let run else { return }
        run.lines += 1
        let data = Data((line + "\n").utf8)
        let count = data.withUnsafeBytes { write(run.input.fileHandleForWriting.fileDescriptor, $0.baseAddress, $0.count) }
        // It has ended, or it hangs. Either way the next one hears all that it needs.
        if count != data.count, run.process.isRunning { kill(run.process.processIdentifier, SIGKILL) }
    }

    /// Once the program is gone for good, so that there are never two of them, and its last words were read.
    private func end(_ old: Run) {
        guard old === run, old.hasExited, old.isSilent else { return }
        run = nil
        old.process.terminationHandler = nil
        if ProcessInfo.processInfo.systemUptime - old.startedAt >= Self.soundAfter { failures = 0 }
        failures += 1
        if failures >= Self.patience {
            said = nil
            publish()
        }
        queue.asyncAfter(deadline: .now() + secondsUntilStart(failures)) { [weak self] in self?.start() }
    }

    // MARK: What the program says

    private struct Said: Decodable {
        struct Monitor: Decodable {
            let id: String
            let settingsKey: String
            let name: String
            let value: Int?
            let maxValue: Int?
            let problem: SyncStatus.Problem?
        }
        /// How many lines it had read by then.
        let lines: Int
        let syncOn: Bool
        let nits: Double?
        let problem: SyncStatus.Problem?
        let monitors: [Monitor]
    }

    private func read(from run: Run) {
        var bytes = [UInt8](repeating: 0, count: 4096)
        let count = Darwin.read(run.output.fileHandleForReading.fileDescriptor, &bytes, bytes.count)
        if count < 0, errno == EINTR { return }  // This is called again.
        guard count > 0 else {
            run.source?.cancel()
            run.source = nil
            run.isSilent = true
            return end(run)
        }
        run.unread.append(contentsOf: bytes[..<count])
        while let end = run.unread.firstIndex(of: UInt8(ascii: "\n")) {
            let line = String(decoding: run.unread[..<end], as: UTF8.self)
            run.unread = Data(run.unread[(end + 1)...])
            let parts = line.split(separator: " ", maxSplits: 1)
            switch (parts.first, parts.last) {
            case ("settings", let rest?): answer(rest)
            case ("status", let rest?): take(rest, from: run)
            default: break  // Both come in one bundle, so there are no others.
            }
        }
    }

    /// The program found a monitor whose settings it does not have. `who` is its settings key, and "known" if its model is.
    private func answer(_ who: Substring) {
        let parts = who.split(separator: " ")
        guard parts.count == 2 else { return }
        let key = String(parts[0])
        let found = settings[key] ?? loadSettings(key, parts[1] == "known")
        settings[key] = found
        say(Self.line(for: found, key: key))
    }

    static func line(for settings: MonitorSettings, key: String) -> String {
        switch settings.mode {
        case .nits: "settings \(key) nits " + String(format: "%.6f %.6f", settings.nits.bright, settings.nits.dark)
        case .percent: "settings \(key) percent"
        }
    }

    private func take(_ text: Substring, from run: Run) {
        // A status from before the last switch would turn the switch back.
        guard let new = try? JSONDecoder().decode(Said.self, from: Data(text.utf8)), new.lines >= run.syncLine else { return }
        said = new
        // The program turns sync off itself once it leaves all monitors alone.
        syncOn = new.syncOn
        publish()
    }

    private func publish() {
        awake.set(syncOn)
        DispatchQueue.main.async { [onStatus, status] in onStatus(status) }
    }

    private var status: SyncStatus {
        var status = SyncStatus()
        status.syncOn = syncOn
        guard let said else {
            if failures >= Self.patience { status.problem = .engineStopped }
            return status
        }
        (status.nits, status.problem) = (said.nits, said.problem)
        var count: [String: Int] = [:]
        status.monitors = said.monitors.map { monitor in
            count[monitor.name, default: 0] += 1
            let number = count[monitor.name]!
            var result = MonitorStatus(
                id: monitor.id, settingsKey: monitor.settingsKey,
                name: number > 1 ? "\(monitor.name) (\(number))" : monitor.name)
            let maxNits = knownMaxNits(ofDisplayNamed: monitor.name)
            result.settings = settings[monitor.settingsKey] ?? MonitorSettings()
            result.mode = maxNits == nil ? .percent : result.settings.mode
            result.maxNitsUnknown = maxNits == nil
            result.problem = monitor.problem
            guard let value = monitor.value, let max = monitor.maxValue, max > 0 else { return result }
            (result.value, result.maxValue) = (value, max)
            let percent = Double(value) / Double(max) * 100
            result.currentPercent = Int(percent.rounded())
            if result.mode == .nits, let maxNits {
                result.currentNits = Mapping(ratedMaxNits: maxNits, calibration: result.settings.nits)?
                    .nits(forPercent: min(percent, 100))
            }
            return result
        }
        return status
    }
}
