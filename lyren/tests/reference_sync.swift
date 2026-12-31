// The Swift side of the scenarios in lyren-compare.sh, built with the unchanged sources of
// NitsCore. It pretends the same displays as scenarios.lyr and prints the same lines.
// Usage: reference_sync < scenarios.txt
import Foundation

/// In floating point 0.4 s can come out as 0.39999, and 57.5 % as 57.49999. The scenarios often
/// hit such limits exactly, so all inputs are a billionth larger. lyren/README.md has the
/// differences at the exact limits.
let aBitMore = 1.000000001

final class World: AdjustableDisplay {
    var time = 1_000_000  // milliseconds
    var nits = 200, climbs = 0, falls = 0, wavers = 0, looks = 0
    var value: UInt16 = 93, max: UInt16 = 100
    var holds = "no"
    var answers = true, takes = true, isConnected = true
    var lags = 0
    var onWay: [(at: Int, value: UInt16)] = []

    let id = "A", name = "DELL U2723QX"

    func readBrightness() throws -> (current: UInt16, max: UInt16) {
        time += 71
        while let next = onWay.first, next.at <= time { value = onWay.removeFirst().value }
        guard answers else { throw Failure("silent") }
        return (value, max)
    }

    func sendBrightness(_ new: UInt16) throws {
        guard answers else { throw Failure("silent") }
        print("\(time - 1_000_000) sets \(new)")
        time += 31
        guard takes else { return }
        if lags == 0 { value = new } else { onWay.append((time + lags, new)) }
    }

    /// What goes on before each look.
    func goOn() {
        looks += 1
        nits = Swift.max(nits + climbs - falls, 0)
        if holds == "sixth" { value = UInt16(nits / 6) } else if let fixed = UInt16(holds) { value = fixed }
    }

    func engine() -> SyncEngine {
        SyncEngine(
            writesAllowed: true,
            readNits: { [unowned self] in
                let now = nits + looks % 2 * wavers
                return now == 0 ? nil : Double(now) * aBitMore
            },
            findDisplays: { [unowned self] in isConnected ? [self] : [] },
            now: { [unowned self] in Double(time) / 1000 * aBitMore })
    }
}

@main struct Reference {
    static func main() {
        var world = World()
        var engine = world.engine()
        while let line = readLine() {
            let words = line.split(separator: " ", maxSplits: 2).map(String.init)
            if words.isEmpty || words[0] == "#" { continue }
            if words[0] == "=" {
                print(line)
                world = World()
                engine = world.engine()
                engine.setSync(true)
                continue
            }
            let end = 1_000_000 + Int(words[0])! * 1000
            while world.time < end {
                world.goOn()
                engine.tick()
                world.time += Int(((engine.nextTick ?? 1) * 1000).rounded())
            }
            happens(words[1], words[2], world, engine)
        }
    }

    static func happens(_ what: String, _ value: String, _ world: World, _ engine: SyncEngine) {
        let number = Int(value) ?? 0, yes = value == "yes"
        switch what {
        case "nits": world.nits = number
        case "climbs": world.climbs = number
        case "falls": world.falls = number
        case "wavers": world.wavers = number
        case "shows": world.value = UInt16(number)
        case "holds": world.holds = value
        case "answers": world.answers = yes
        case "takes": world.takes = yes
        case "lags": world.lags = number
        case "max": world.max = UInt16(number)
        case "there":
            world.isConnected = yes
            engine.displaysChanged()
        case "sleeps":
            engine.willSleep()
            world.time += number * 1000
            engine.didWake()
        case "end":
            let how: String
            switch engine.status.monitors.first?.problem {
            case .conflict: how = ", gave way"
            case .noAnswer: how = ", no answer"
            case .notTaken: how = ", not taken"
            default: how = ""
            }
            print("\(world.time - 1_000_000) ends at \(world.value)\(how)")
        default: fatalError(what)
        }
    }
}
