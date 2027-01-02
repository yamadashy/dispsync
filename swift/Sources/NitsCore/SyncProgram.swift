import Foundation

/// The engine in Lyren. It is a program in the app that reads the displays and keeps the monitors in step by itself.
/// This passes on what the owner does, turns what the program says into the status, and starts it again when it ends.
/// lyren/README.md has the lines.
///
/// It cannot do all yet: the guided setup is missing. The app does not offer it with this engine, so nothing asks for it here.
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

    /// Lines that can come in faster than anyone needs them. Of each kind only the newest counts.
    private enum Stream: Hashable {
        case slider(SliderTarget), owner, reports

        /// Seconds between two lines.
        var pause: TimeInterval {
            switch self {
            case .slider: 1.0 / 60
            case .owner: 0.1
            // The program needs one within 2 s of a change, to know that macOS still reports them.
            case .reports: 0.5
            }
        }
    }

    private let program: URL
    private let arguments: [String]
    private let loadSettings: (String, Bool) -> MonitorSettings
    private let watch: (@escaping (BrightnessEvent) -> Void) -> AnyObject?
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
    private var followsSensor = true
    private var settings: [String: MonitorSettings] = [:]
    /// The monitors that are left alone because something else keeps changing them.
    private var left: Set<String> = []
    /// False once the program has found that macOS does not report changes. It stays so, as with the engine in Swift.
    private var canTellUserChanges = true
    /// What listens to macOS. Only while the sensor is not followed, and nil while the built-in display is off.
    private var watcher: AnyObject?
    private var isWaitingToListen = false
    /// What was said not long ago, with a line that waits for its turn.
    private var streams: [Stream: String?] = [:]

    /// After so many failures in a row, the status says so.
    static let patience = 3
    /// Seconds until macOS is asked again to report changes of a display that is on.
    private static let listenAgainAfter = 1.0
    /// A program that ran this long had no failure at the start.
    private static let soundAfter = 60.0

    /// `loadSettings` gets a monitor's settings key and whether its model is known. `watch` listens to what macOS reports about
    /// the built-in display for as long as its result exists, and gives nil if that display is off. `secondsUntilStart` tells from
    /// the number of failures in a row how long to wait. `onStatus` is called on the main queue.
    public init(
        program: URL, arguments: [String] = [], loadSettings: @escaping (String, Bool) -> MonitorSettings,
        watch: @escaping (@escaping (BrightnessEvent) -> Void) -> AnyObject? = { _ in nil },
        secondsUntilStart: @escaping (Int) -> TimeInterval = { min(pow(2, Double($0 - 1)), 30) },
        onStatus: @escaping (SyncStatus) -> Void
    ) {
        (self.program, self.arguments, self.loadSettings) = (program, arguments, loadSettings)
        (self.watch, self.secondsUntilStart, self.onStatus) = (watch, secondsUntilStart, onStatus)
        queue.async { self.start() }
    }

    // MARK: What the app asks

    public func setSync(_ on: Bool) {
        queue.async { [self] in
            syncOn = on
            left = []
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

    public func displaysChanged() {
        queue.async { [self] in
            say("displays")
            listenAnew()  // The built-in display may have been gone.
        }
    }

    public func willSleep() {
        queue.async { [self] in
            asleep = true
            streams = [:]  // What waits there would come out after the wake.
            say("sleep")
        }
    }

    public func didWake() {
        queue.async { [self] in
            asleep = false
            say("wake")
            listenAnew()
        }
    }

    public func setFollowsSensor(_ on: Bool) {
        queue.async { [self] in
            followsSensor = on
            guard canTellUserChanges else { return }
            say(on ? "sensor on" : "sensor off")
            listenAnew()
        }
    }

    public func setBrightness(_ value: Double, of target: SliderTarget) {
        guard value.isFinite else { return }
        queue.async { [self] in
            switch target {
            case .builtIn: say("slide built-in \(Int((min(max(value, 0), 100) * 100).rounded()))", in: .slider(target))
            // The name can have spaces, so it comes last.
            case .monitor(let id): say("slide monitor \(Int(min(max(value, 0), 65535).rounded())) \(id)", in: .slider(target))
            }
        }
    }

    public func stop() {
        queue.sync {
            isStopped = true
            watcher = nil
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
    public func setSetup(_ demand: SetupDemand?) {}
    public func keepSetup() {}
    public func endSetupAtOnce() {}

    // MARK: What macOS reports

    private var needsWatcher: Bool { !followsSensor && canTellUserChanges && !isStopped }

    private func listenAnew() {
        watcher = nil
        guard needsWatcher else { return }
        watcher = watch { [weak self] event in self?.queue.async { self?.heard(event) } }
        // The display may be on already, but not ready yet. No other status has to come once it is. While the program has
        // nothing to do, what it has said may be old, and the next status asks again.
        guard watcher == nil, said?.nits != nil, syncOn || panelOpen, !asleep, !isWaitingToListen else { return }
        isWaitingToListen = true
        queue.asyncAfter(deadline: .now() + Self.listenAgainAfter) { [weak self] in
            guard let self else { return }
            isWaitingToListen = false
            if watcher == nil { listenAnew() }
        }
    }

    /// Up to 120 times a second while the brightness moves.
    private func heard(_ event: BrightnessEvent) {
        guard needsWatcher else { return }
        switch event {
        case .changed: say("reported", in: .reports)
        case .changedByUser: say("owner moves", in: .owner)
        case .userFinished: say("owner done", in: .owner)
        }
    }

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
        if !followsSensor && canTellUserChanges { say("sensor off") }
        if syncOn { sayToSync() }
        for id in left.sorted() { say("left \(id)") }
    }

    private func sayToSync() {
        say(syncOn ? "sync on" : "sync off")
        if let run { run.syncLine = run.lines }
    }

    /// The first one goes out at once, and the last one always, if there is a program then.
    private func say(_ line: String, in stream: Stream) {
        guard streams[stream] == nil else { return streams[stream] = .some(line) }
        say(line)
        streams[stream] = .some(nil)
        queue.asyncAfter(deadline: .now() + stream.pause) { [weak self] in
            if let self, let line = streams.removeValue(forKey: stream) ?? nil { say(line, in: stream) }
        }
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
        let canTellUserChanges: Bool
        let nits: Double?
        let builtInPercent: Int?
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

    /// Both calibrations, since the program goes by percentage anyway if it does not know the model.
    static func line(for settings: MonitorSettings, key: String) -> String {
        "settings \(key) \(settings.mode == .nits ? "nits" : "percent") " + String(
            format: "%.6f %.6f %.6f %.6f",
            settings.nits.bright, settings.nits.dark, settings.percent.bright, settings.percent.dark)
    }

    private func take(_ text: Substring, from run: Run) {
        // A status from before the last switch would turn the switch back.
        guard let new = try? JSONDecoder().decode(Said.self, from: Data(text.utf8)), new.lines >= run.syncLine else { return }
        said = new
        // The program turns sync off itself once it leaves all monitors alone.
        syncOn = new.syncOn
        for monitor in new.monitors {
            if monitor.problem == .conflict { left.insert(monitor.id) } else { left.remove(monitor.id) }
        }
        if !new.canTellUserChanges { canTellUserChanges = false }
        // The built-in display is back.
        if needsWatcher ? watcher == nil && new.nits != nil : watcher != nil { listenAnew() }
        publish()
    }

    private func publish() {
        awake.set(syncOn)
        DispatchQueue.main.async { [onStatus, status] in onStatus(status) }
    }

    private var status: SyncStatus {
        var status = SyncStatus()
        (status.syncOn, status.canTellUserChanges) = (syncOn, canTellUserChanges)
        guard let said else {
            if failures >= Self.patience { status.problem = .engineStopped }
            return status
        }
        (status.nits, status.builtInPercent, status.problem) = (said.nits, said.builtInPercent, said.problem)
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
