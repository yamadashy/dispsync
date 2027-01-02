// Takes SyncEngine.swift and the engine in Lyren through the same made-up events, in a world with
// its own time, and compares what the monitor gets. No display is needed, and neither side can
// reach one. scripts/lyren-compare.sh runs it.
// Usage: stories PROGRAM COUNT               COUNT random stories of each kind
//        stories PROGRAM OTHERS SEED         one of them with so many other monitors, and all that is sent
//        stories PROGRAM OTHERS SEED hand    the same of those by hand
import Foundation

struct Random: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {  // SplitMix64
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func chance(_ share: Double) -> Bool { Double.random(in: 0..<1, using: &self) < share }
}

/// What happens in one story. It depends on the time alone, so it is the same for both.
struct Story {
    enum Event {
        case shows(Int, UInt16), answers(Int, Bool), takes(Int, Bool)
        /// Gone with nil, and there again with the port.
        case there(Int, Int?)
        case sleep(Double), settings(Int, MonitorSettings), panel(Bool), sync(Bool)
        // Only by hand. The slider of the built-in display is moved by its keys or the sensor, or by the app in percent.
        case slider(Double), lid(Bool), sensor(Bool), slides(Double), slidesMonitor(Int, Int)
        /// Whether macOS reports changes, and its reports. True once the owner is done.
        case tells(Bool), reported, owner(Bool)
    }
    /// Two of one model may have the same key, and then the same settings.
    struct Kind { var name: String, key: Int, max: UInt16, lag: Double, settings: MonitorSettings, value: UInt16 }

    /// Nil in the stories by hand, where the light comes from the slider.
    var nits: [(at: Double, nits: Double)]? = [(0, 200)]
    /// Where the slider is from then on, in the other stories. It has nothing to do with the light there, so that a
    /// monitor that goes by the wrong one of them shows it.
    var places: [(at: Double, place: Double)] = [(0, 0.43)]
    var events: [(at: Double, event: Event)] = []
    var kinds: [Kind] = []
    var end = 0.0

    /// The owner uses the keys and the sliders, and mostly does not want the sensor to change the monitors.
    init(byHandWith seed: UInt64, others: Int) {
        self.init(seed: seed, others: others)
        var r = Random(state: seed &+ 1_000_000)
        (nits, events) = (nil, [(1, .sensor(r.chance(0.2)))])
        var time = 3.0, slider = 0.51, isOn = true
        /// Moves something from one value to another in steps.
        func move(from: Double, to: Double, for took: Double, every step: Double, _ add: (Double, Double) -> Void) {
            let steps = max(1, Int(took / step))
            for n in 1...steps { add(time + Double(n) * step, n == steps ? to : from + (to - from) * Double(n) / Double(steps)) }
            time += Double(steps) * step
        }
        /// One monitor, without a choice if there are no others.
        func one() -> Int { others == 0 ? 0 : .random(in: kinds.indices, using: &r) }
        func percent() -> Double { r.chance(0.05) ? 0 : (.random(in: 0...1, using: &r) * 10000).rounded() / 10000 }
        for _ in 0..<Int.random(in: 4...12, using: &r) {
            time += [0.3, 1, 2, 5, 12, 40].randomElement(using: &r)!
            let pause = Double.random(in: 1...15, using: &r), to = percent()
            switch Double.random(in: 0..<1, using: &r) {
            case ..<0.25:  // the keys
                move(from: slider, to: to, for: .random(in: 0.1...2, using: &r), every: 0.1) { events += [($0, .slider($1)), ($0, .owner(false))] }
                events.append((time + 1, .owner(true)))
                slider = to
            case ..<0.5:  // the sensor
                move(from: slider, to: to, for: .random(in: 0.5...6, using: &r), every: 0.25) { events += [($0, .slider($1)), ($0, .reported)] }
                slider = to
            case ..<0.62:  // the slider of the built-in display
                move(from: slider, to: to, for: .random(in: 0.05...1, using: &r), every: 0.05) { events.append(($0, .slides(($1 * 10000).rounded() / 100))) }
                events.append((time + 1, .owner(true)))
                slider = to
            case ..<0.78:  // the slider of the monitor
                events += [(time, .sync(false)), (time, .panel(true))]
                time += Double.random(in: 0.5...3, using: &r)
                let who = one(), max = Double(kinds[who].max)
                for _ in 0..<Int.random(in: 1...3, using: &r) {
                    move(from: percent() * max, to: percent() * max, for: .random(in: 0.05...1, using: &r), every: 0.05) {
                        events.append(($0, .slidesMonitor(who, Int($1.rounded()))))
                    }
                    time += Double.random(in: 0...3, using: &r)
                }
                events.append((time, .panel(false)))
                isOn = r.chance(0.7)
                if isOn { events.append((time + 0.5, .sync(true))) }
            case ..<0.82: events += [(time, .tells(false)), (time + pause * 3, .tells(true))]
            case ..<0.87: events += [(time, .lid(false)), (time + pause, .lid(true))]; time += pause
            case ..<0.90: events.append((time, .sleep(pause * 10))); time += pause * 10
            case ..<0.94: events.append((time, .sensor(r.chance(0.3))))
            case ..<0.96:
                let who = one()
                events.append((time, .shows(who, UInt16.random(in: 0...kinds[who].max, using: &r))))
            case ..<0.98:
                let who = one()
                events += [(time, .answers(who, false)), (time + pause, .answers(who, true))]
                time += others == 0 ? pause : 0
            default: events += [(time, .panel(true)), (time + pause, .panel(false))]; time += pause
            }
        }
        end = time + 40
        looksAtTheEnd()
    }

    /// Both engines only tell each new brightness while somebody looks.
    private mutating func looksAtTheEnd() { events.append((end - 5, .panel(true))) }

    /// `others` is how many monitors there are besides the first. They can be of any model.
    init(seed: UInt64, others: Int) {
        var r = Random(state: seed)
        func settings() -> MonitorSettings {
            func calibration() -> Calibration {
                func percent(_ range: ClosedRange<Double>) -> Double { (.random(in: range, using: &r) * 100).rounded() / 100 }
                return r.chance(0.3) ? Calibration() : Calibration(bright: percent(-40...40), dark: percent(-25...25))
            }
            return MonitorSettings(mode: r.chance(0.4) ? .percent : .nits, nits: calibration(), percent: calibration())
        }
        for place in 0...others {
            let name = place == 0 ? r.chance(0.8) ? "DELL U2723QX" : "LG" : ["DELL U2723QX", "DELL U2723QE", "LG"].randomElement(using: &r)!
            let max = [100, 100, 100, 80, 255, 600, 65535].randomElement(using: &r)!
            let twin = place == 0 ? nil : kinds.firstIndex { $0.name == name }.flatMap { r.chance(0.5) ? $0 : nil }
            kinds.append(Kind(
                name: name, key: twin ?? place, max: UInt16(max), lag: [0, 0, 0.1, 0.3, 0.6, 0.9, 1.2].randomElement(using: &r)!,
                settings: settings(), value: UInt16(Int.random(in: 0...max, using: &r))))
        }
        var time = 3.0
        for _ in 0..<Int.random(in: 3...10, using: &r) {
            time += [0.3, 1, 2, 5, 12, 40].randomElement(using: &r)!
            let who = Int.random(in: kinds.indices, using: &r), pause = Double.random(in: 1...15, using: &r)
            switch Double.random(in: 0..<1, using: &r) {
            case ..<0.5:  // the brightness moves, as macOS does it, or jumps
                let to = r.chance(0.1) ? 0 : pow(600, Double.random(in: 0...1, using: &r))
                let took = r.chance(0.3) ? 0.001 : Double.random(in: 0.3...4, using: &r)
                nits! += [(time, nits!.last!.nits), (time + took, to)]
                time += took
            case ..<0.58: events.append((time, .shows(who, UInt16.random(in: 0...kinds[who].max, using: &r))))
            case ..<0.64: events += [(time, .answers(who, false)), (time + pause, .answers(who, true))]; time += others == 0 ? pause : 0
            case ..<0.70: events += [(time, .takes(who, false)), (time + pause, .takes(who, true))]; time += others == 0 ? pause : 0
            case ..<0.76:
                let port = others > 0 && r.chance(0.3) ? Int.random(in: 1...9, using: &r) : 0
                events += [(time, .there(who, nil)), (time + pause, .there(who, port))]
                time += others == 0 ? pause : 0
            case ..<0.80: events.append((time, .sleep(pause * 10)))
            case ..<0.88: events.append((time, .settings(who, settings())))
            case ..<0.94: events += [(time, .panel(true)), (time + pause, .panel(false))]; time += pause
            default: events += [(time, .sync(false)), (time + pause, .sync(true))]; time += pause
            }
        }
        end = time + 40
        looksAtTheEnd()
        var at = 3.0
        while at < time {
            let from = places.last!.place, to = r.chance(0.1) ? 0 : Double.random(in: 0...1, using: &r)
            let steps = r.chance(0.3) ? 1 : Int.random(in: 2...30, using: &r)
            for n in 1...steps { places.append((at + Double(n) * 0.1, n == steps ? to : from + (to - from) * Double(n) / Double(steps))) }
            at += Double(steps) * 0.1 + Double.random(in: 1...20, using: &r)
        }
    }

    /// As the display gives it: a whole number of 1/65536 nits.
    func level(at time: Double, slider: Double?) -> UInt64 {
        guard let nits else { return UInt64((slider.map { pow($0, 1.5) } ?? 0) * 500 * 65536) }
        guard let next = nits.firstIndex(where: { $0.at > time }), next > 0 else { return UInt64(nits.last!.nits * 65536) }
        let (a, b) = (nits[next - 1], nits[next])
        return UInt64((a.nits + (b.nits - a.nits) * (time - a.at) / (b.at - a.at)) * 65536)
    }
}

final class Monitor: AdjustableDisplay {
    unowned let world: World
    let kind: Story.Kind, id: String
    var value: UInt16, answers = true, takes = true, isConnected = true, reads = 0
    /// One that comes back somewhere else counts as another monitor with the same settings.
    var port = "0"
    var settingsKey: String { "\(kind.key)" }
    var sends: [(at: Double, value: UInt16)] = [], onWay: [(at: Double, value: UInt16)] = []
    var name: String { kind.name }

    init(_ world: World, _ kind: Story.Kind, _ id: String) { (self.world, self.kind, self.id, value) = (world, kind, id, kind.value) }

    /// One try, as a program in Lyren asks for it.
    func reply() -> (current: UInt16, max: UInt16)? {
        world.time += 0.071
        reads += 1
        arrive()
        return answers ? (value, kind.max) : nil
    }

    /// All four of ExternalDisplay.swift.
    func readBrightness() throws -> (current: UInt16, max: UInt16) {
        for _ in 0..<4 {
            if let reply = reply() { return reply }
            world.time += 0.05
        }
        throw Failure("silent")
    }

    func sendBrightness(_ new: UInt16) throws {
        guard answers else { throw Failure("silent") }
        sends.append((world.time, new))
        world.time += 0.031
        if takes { onWay.append((world.time + kind.lag, new)) }
    }

    func arrive() { while let next = onWay.first, next.at <= world.time { value = onWay.removeFirst().value } }
}

class World {
    var time: Double, end: Double
    let story: Story
    private(set) var monitors: [Monitor] = []
    /// What the app has saved, by key.
    var settings: [MonitorSettings]
    /// The longest time in which the engine heard nothing of what the owner does.
    var longest = 0.0
    private var events: ArraySlice<(at: Double, event: Story.Event)>
    /// Where the slider of the built-in display is, if the story is by hand.
    var place = 0.51
    private var isLidOpen = true, macOSTells = true
    /// macOS gives a Float.
    var slider: Double? {
        let place = story.nits == nil ? place : story.places.last { $0.at <= time }!.place
        return isLidOpen ? Double(Float(place)) : nil
    }
    var level: UInt64 { story.level(at: time, slider: slider) }

    init(_ story: Story, at start: Double) {
        (self.story, time, end, settings) = (story, start, story.end, story.kinds.map(\.settings))
        events = story.events.sorted { $0.at < $1.at }[...]
        monitors = story.kinds.enumerated().map { Monitor(self, $1, "\($0)") }
    }

    /// What has happened by now.
    func catchUp() {
        while let next = events.first, next.at <= time {
            events.removeFirst()
            switch next.event {
            case .shows(let who, let value): monitors[who].value = value
            case .answers(let who, let yes): monitors[who].answers = yes
            case .takes(let who, let yes): monitors[who].takes = yes
            case .there(let who, let port):
                monitors[who].isConnected = port != nil
                if let port { monitors[who].port = "\(port)" }
                tell(next.event)
            case .slider(let new): place = new
            case .lid(let open): isLidOpen = open
            case .tells(let yes): macOSTells = yes
            case .reported, .owner: if macOSTells { tell(next.event) }
            default: tell(next.event)
            }
        }
    }

    /// Until then, or to the next event by hand, which an engine hears of at once.
    func pass(_ seconds: Double) {
        let next = story.nits == nil ? events.first?.at ?? .infinity : .infinity
        time = min(time + seconds, max(time + 0.001, next))
    }

    /// The name of the problem that the engine says this monitor has.
    func problem(of monitor: Monitor) -> String { "" }
    func shown(of monitor: Monitor) -> Int? { status.monitors.first { $0.id == monitor.monitorID }?.value }
    func tell(_ event: Story.Event) {}
    func run() throws { for monitor in monitors { monitor.value = monitor.onWay.last?.value ?? monitor.value } }
    var status: SyncStatus { SyncStatus() }
}

final class SwiftWorld: World {
    private var engine: SyncEngine!
    override var status: SyncStatus { engine.status }
    override func problem(of monitor: Monitor) -> String {
        status.monitors.first { $0.id == monitor.monitorID }?.problem.map { "\($0)" } ?? "fine"
    }

    /// Starting a moment later moves all that the engine does, but nothing else.
    override init(_ story: Story, at start: Double = 0) {
        super.init(story, at: start)
        engine = SyncEngine(
            writesAllowed: true,
            readNits: { [unowned self] in level > 0 ? Double(level) / 65536 : nil },
            readSlider: { [unowned self] in slider }, writeSlider: { [unowned self] in place = $0 },
            findDisplays: { [unowned self] in monitors.filter(\.isConnected) },
            loadSettings: { [unowned self] key, _ in settings[Int(key)!] },
            now: { [unowned self] in time })
    }

    override func run() throws {
        engine.setSync(true)
        while time < end {
            catchUp()
            let start = time
            engine.tick()
            longest = max(longest, time - start)
            pass(engine.nextTick ?? 0.25)
        }
        try super.run()
    }

    override func tell(_ event: Story.Event) {
        switch event {
        case .there: engine.displaysChanged()
        case .sleep(let seconds):
            engine.willSleep()
            time += seconds
            end = max(end, time + 40)
            engine.didWake()
        case .settings(let who, let new):
            let key = monitors[who].kind.key
            settings[key] = new
            engine.setSettings(new, for: "\(key)")
        case .panel(let open): engine.setPanelOpen(open)
        case .sync(let on): engine.setSync(on)
        case .sensor(let follows): engine.setFollowsSensor(follows)
        case .slides(let percent): engine.setBrightness(percent, of: .builtIn)
        case .slidesMonitor(let who, let value): engine.setBrightness(Double(value), of: .monitor(monitors[who].monitorID))
        case .reported: engine.brightnessWasReported()
        case .owner(let isDone):
            engine.brightnessWasReported()
            engine.userChangedBrightness(isFinished: isDone)
        default: break
        }
    }
}

final class LyrenWorld: World {
    private let program = Process(), input = Pipe(), output = Pipe()
    /// What the app has written and the program has not read yet.
    private var lines = ["sync on"]
    private var sleeps = 0.0
    private var last = Status()
    /// When it last asked what the owner does.
    private var heardAt = 0.0
    /// Lines of the program that nobody expects.
    private(set) var strange: [String] = []

    private struct Status: Decodable {
        struct Monitor: Decodable { var id: String, settingsKey: String, name: String, value: Int?, maxValue: Int?, problem: String? }
        var syncOn = false, nits: Double?, problem: String?, monitors: [Monitor] = [], builtInPercent: Int?, canTellUserChanges = true
    }

    init(_ story: Story, program url: URL) throws {
        super.init(story, at: 0)
        program.executableURL = url
        (program.standardInput, program.standardOutput) = (input, output)
        try program.run()
    }

    deinit {
        try? input.fileHandleForWriting.close()
        try? output.fileHandleForReading.close()
        program.waitUntilExit()
    }

    override var status: SyncStatus {
        var status = SyncStatus()
        (status.syncOn, status.nits) = (last.syncOn, last.nits)
        (status.builtInPercent, status.canTellUserChanges) = (last.builtInPercent, last.canTellUserChanges)
        status.monitors = last.monitors.map {
            var monitor = MonitorStatus(id: $0.id, settingsKey: $0.settingsKey, name: $0.name)
            (monitor.value, monitor.maxValue) = ($0.value, $0.maxValue)
            return monitor
        }
        return status
    }

    override func problem(of monitor: Monitor) -> String { last.monitors.first { $0.id == monitor.monitorID }?.problem ?? "fine" }

    override func run() throws {
        var unread = Data()
        let (from, to) = (output.fileHandleForReading.fileDescriptor, input.fileHandleForWriting.fileDescriptor)
        var room = [UInt8](repeating: 0, count: 65536)
        while true {
            guard let end = unread.firstIndex(of: 10) else {
                let count = read(from, &room, room.count)
                guard count > 0 else { break }
                unread.append(contentsOf: room[..<count])
                continue
            }
            let line = String(decoding: unread[unread.startIndex..<end], as: UTF8.self)
            unread = Data(unread[(end + 1)...])
            let said = Data("\(answer(to: line)) \n".utf8)  // the answer may move the time
            let whole = Data("\(UInt64((time * 1000).rounded())) ".utf8) + said
            _ = whole.withUnsafeBytes { Darwin.write(to, $0.baseAddress, $0.count) }
        }
        program.waitUntilExit()
        if program.terminationStatus != 0 { strange.append("nothing any more, and ended with \(program.terminationStatus)") }
        try super.run()
    }

    /// The monitors in the order of world.find.
    private var found: [Monitor] {
        func order(_ monitor: Monitor) -> (Int, String) { (knownMaxNits(ofDisplayNamed: monitor.name) == nil ? 1 : 0, monitor.monitorID) }
        return monitors.filter(\.isConnected).sorted { order($0) < order($1) }
    }

    private func answer(to line: String) -> String {
        let words = line.split(separator: " ", maxSplits: 2).map(String.init)
        switch words[0] {
        case "light":
            let level = level, place = slider.map { "\(Int(($0 * 2_147_483_648).rounded(.up)))" }
            return (level > 0 ? "\(level) " : "- ") + (level > 0 && words[1] == "false" ? "-" : place ?? "-")
        case "slide":
            place = Double(words[1])! / 10000
            return "true"
        case "find": return "\(found.count) \(!found.isEmpty)"
        case "about":
            let monitor = found[Int(words[1])!]
            return "\(monitor.monitorID) \(monitor.settingsKey) \(monitor.name)"
        case "ask":
            guard let monitor = at(words[1]) else { return "gone" }
            guard let (now, max) = monitor.reply() else { return "failed" }
            var reply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, UInt8(max >> 8), UInt8(max & 255), UInt8(now >> 8), UInt8(now & 255)]
            reply += [reply[2...].reduce(0x50 ^ 0x6E ^ 0x88, ^), 0]
            return reply.map { String(format: "%02x", $0) }.joined()
        case "change":
            guard let monitor = at(words[1]) else { return "left" }
            return (try? monitor.sendBrightness(UInt16(words[2])!)) == nil ? "not_sent" : "sent"
        case "listen":
            longest = max(longest, time - heardAt)
            defer { heardAt = time }
            return heard(within: Double(words[1])! / 1000)
        case "say":
            let said = String(line.dropFirst(4))
            if said.hasPrefix("status "), let new = try? JSONDecoder().decode(Status.self, from: Data(said.dropFirst(7).utf8)) {
                last = new
            } else if said.hasPrefix("settings "), let who = Int(said.split(separator: " ")[1]) {
                write(who)
            } else {
                strange.append(said)
            }
            return "true"
        default:
            strange.append(line)
            return ""
        }
    }

    private func at(_ place: String) -> Monitor? {
        guard let place = Int(place), found.indices.contains(place) else { return nil }
        return found[place]
    }

    private func heard(within seconds: Double) -> String {
        while lines.isEmpty {
            if sleeps > 0 {
                time += sleeps
                end = max(end, time + 40)
                sleeps = 0
                lines.append("wake")
                break
            }
            guard time < end else { return "ended" }
            // With nothing to do it waits for a day.
            pass(min(seconds, 0.25))
            catchUp()
            if seconds <= 0.25 || lines.isEmpty && seconds < 10 { break }
        }
        return lines.isEmpty ? "quiet" : "text \(lines.removeFirst())"
    }

    private func write(_ who: Int) {
        lines.append(SyncProgram.line(for: settings[who], key: "\(who)"))
    }

    override func tell(_ event: Story.Event) {
        switch event {
        case .there: lines.append("displays")
        case .sleep(let seconds):
            lines.append("sleep")
            sleeps = seconds
        case .settings(let who, let new):
            let key = monitors[who].kind.key
            settings[key] = new
            write(key)
        case .panel(let open): lines.append("panel \(open ? "on" : "off")")
        case .sync(let on): lines.append("sync \(on ? "on" : "off")")
        case .sensor(let follows): lines.append("sensor \(follows ? "on" : "off")")
        case .slides(let percent): lines.append("slide built-in \(Int((percent * 100).rounded()))")
        case .slidesMonitor(let who, let value): lines.append("slide monitor \(value) \(monitors[who].monitorID)")
        case .reported: lines.append("reported")
        case .owner(let isDone): lines += ["reported", "owner \(isDone ? "done" : "moves")"]
        default: break
        }
    }
}

func tell(_ seed: UInt64, others: Int, byHand: Bool, _ program: URL) throws {
    let story = byHand ? Story(byHandWith: seed, others: others) : Story(seed: seed, others: others)
    for event in story.events.sorted(by: { $0.at < $1.at }) { print(event) }
    print(story.nits ?? [], story.kinds, "until", story.end)
    for world in [SwiftWorld(story), try LyrenWorld(story, program: program)] as [World] {
        try world.run()
        for monitor in world.monitors {
            print("\n\(monitor.name):", monitor.sends.map { String(format: "%.2f>%d", $0.at, $0.value) }.joined(separator: " "),
                  "| ends at \(monitor.value), \(monitor.reads) reads,", world.problem(of: monitor))
        }
        print(world.status.syncOn, world.status.canTellUserChanges, world.place, world.status.monitors.map { "\($0.id) \($0.value ?? -1)" })
    }
}

/// Swift beside a second one. One that only starts later shows how much comes from chance, since it then looks at other times.
/// Returns false if a rule was broken that has no exceptions, if the program in Lyren ends at another value than Swift, or if
/// more than one story in a hundred ends with another problem, switch or place of the slider, or if that many more show another
/// value than the monitor has, which happens to Swift too.
func compare(_ count: Int, others: Int, byHand: Bool, _ program: URL?) throws -> Bool {
    struct Sum {
        var sliders = 0, told = 0
        var sends = (0, 0), reads = (0, 0), same = 0, problems = [String: Int](), switches = 0, shown = (0, 0), longest = (0.0, 0.0)
        var ends = [Int: Int](), farthest: [Int] = [], broken: [String] = []
    }
    let lock = NSLock()
    var total = Sum()
    DispatchQueue.concurrentPerform(iterations: count) { seed in
        let story = byHand ? Story(byHandWith: UInt64(seed), others: others) : Story(seed: UInt64(seed), others: others)
        let swift = SwiftWorld(story)
        let other = program.map { try! LyrenWorld(story, program: $0) } ?? SwiftWorld(story, at: 0.071)
        try! swift.run()
        try! other.run()
        lock.lock()
        defer { lock.unlock() }
        total.longest = (max(total.longest.0, swift.longest), max(total.longest.1, other.longest))
        if swift.status.syncOn != other.status.syncOn { total.switches += 1 }
        if swift.status.canTellUserChanges != other.status.canTellUserChanges { total.told += 1 }
        if abs(swift.place - other.place) > 1e-6 { total.sliders += 1 }
        for (a, b) in zip(swift.monitors, other.monitors) {
            total.sends = (total.sends.0 + a.sends.count, total.sends.1 + b.sends.count)
            total.reads = (total.reads.0 + a.reads, total.reads.1 + b.reads)
            if a.sends.map(\.value) == b.sends.map(\.value) { total.same += 1 }
            let problems = [swift.problem(of: a), other.problem(of: b)]
            if problems[0] != problems[1] {
                total.problems["\(problems[0]) -> \(problems[1])", default: 0] += 1
                if ProcessInfo.processInfo.environment["WHICH"] != nil { print("story \(seed): \(problems)") }
            }
            // While the built-in display is off they keep what came last on its way down. One that has given way keeps the other's.
            if problems == ["fine", "fine"], swift.status.syncOn == other.status.syncOn, swift.level > 0, other.level > 0 {
                let apart = abs(Int(a.value) - Int(b.value))
                total.ends[apart, default: 0] += 1
                if apart > 0 { total.farthest.append(seed) }
                if swift.shown(of: a) != Int(a.value) { total.shown.0 += 1 }
                if other.shown(of: b) != Int(b.value) { total.shown.1 += 1 }
            }
            if let wrong = b.sends.first(where: { $0.value > b.kind.max }) { total.broken.append("\(seed): \(wrong) is above \(b.kind.max)") }
            if zip(b.sends, b.sends.dropFirst()).contains(where: { $1.at - $0.at < 0.15 - 2e-3 }) { total.broken.append("\(seed): less than 150 ms apart") }
        }
        total.broken += (other as? LyrenWorld)?.strange.map { "\(seed): said \($0)" } ?? []
        // One try to ask a monitor, and what follows from its answer.
        if program != nil, other.longest > 0.071 + 0.031 + 1e-3 { total.broken.append("\(seed): deaf for \(Int(other.longest * 1000)) ms") }
    }
    func listed(_ counts: [Int: Int]) -> String { counts.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: ", ") }
    print("""
        Swift -> \(program == nil ? "Swift, started 71 ms later" : "Lyren"), \(count) stories\(byHand ? " by hand" : "") with \(others + 1) monitor\(others > 0 ? "s" : "")
          sends \(total.sends.0) -> \(total.sends.1), reads \(total.reads.0) -> \(total.reads.1), \(total.same) times the same values in the same order
          apart at the end by \(listed(total.ends))
          another problem at the end: \(total.problems), another switch: \(total.switches), shows another value than the monitor: \(total.shown.0) -> \(total.shown.1)
          heard nothing of the owner for at most \(Int(total.longest.0 * 1000)) -> \(Int(total.longest.1 * 1000)) ms
        """)
    if byHand { print("  another place of the slider of the built-in display: \(total.sliders), follows the sensor since macOS keeps quiet: \(total.told) differ") }
    if !total.farthest.isEmpty { print("  far apart: story \(total.farthest.sorted().prefix(12).map(String.init).joined(separator: ", "))") }
    total.broken.prefix(5).forEach { print("  BROKEN, story \($0)") }
    let unlike = max(total.problems.values.reduce(0, +), total.switches, abs(total.shown.1 - total.shown.0), total.sliders, total.told)
    // Swift reads the built-in display once for all monitors and Lyren before each of them. So while it goes dark, the others can
    // keep another last value, rarely. With one monitor the ends are the same.
    let apart = total.ends.reduce(0) { $0 + ($1.key == 0 ? 0 : $1.value) }
    let all = count * (others + 1)
    return total.broken.isEmpty && (program == nil || apart * 100 <= (others == 0 ? 0 : all) && unlike * 100 <= all)
}

@main struct Main {
    static func main() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        signal(SIGPIPE, SIG_IGN)
        let words = CommandLine.arguments
        let program = URL(filePath: words[1]), count = Int(words[2])!
        if words.count > 3 { return try tell(UInt64(words[3])!, others: count, byHand: words.count > 4, program) }
        var isFine = true
        for (others, count) in [(0, count), (1, count / 2), (2, count / 4)] {
            for byHand in [false, true] {
                for other in [nil, program] { isFine = try compare(count, others: others, byHand: byHand, other) && isFine }
            }
        }
        exit(isFine ? 0 : 1)
    }
}
