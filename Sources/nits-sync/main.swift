import Foundation
import NitsCore

let usage = """
    usage: nits-sync status [--display NAME] [--max-nits N]
           nits-sync watch
           nits-sync once [--dry-run] [--display NAME] [--max-nits N]

      status      show the built-in luminance, the external display, and the target value
      watch       print a line whenever a built-in value changes (read-only, Ctrl-C to stop)
      once        set the external display to match, once
      --dry-run   print what would be written, and write nothing
      --display   part of the external display's name, if more than one is connected
      --max-nits  the monitor's maximum luminance, if it is not a known model
    """

/// Dell's rated typical maximum, in nits.
let ratedMaxNits = ["U2723QX": 400.0, "U2723QE": 400.0]

struct Options {
    var command = ""
    var dryRun = false
    var display: String?
    var maxNits: Double?

    init(_ arguments: [String]) throws {
        var rest = arguments[...]
        guard let command = rest.popFirst() else { throw Failure(usage) }
        self.command = command
        while let flag = rest.popFirst() {
            switch flag {
            case "--dry-run" where command == "once":
                dryRun = true
            case "--display" where command != "watch":
                guard let name = rest.popFirst() else { throw Failure("--display needs a name") }
                display = name
            case "--max-nits" where command != "watch":
                guard let text = rest.popFirst(), let nits = Double(text), nits.isFinite, nits > 0 else {
                    throw Failure("--max-nits needs a positive number")
                }
                maxNits = nits
            default:
                throw Failure("unexpected argument \"\(flag)\" for \(command)\n\(usage)")
            }
        }
    }
}

func format(_ value: Double, _ digits: Int = 1) -> String { String(format: "%.\(digits)f", value) }

/// Everything `status` and `once` need. Reads only.
struct Plan {
    let builtIn: BuiltInDisplay
    let reading: BuiltInReading
    let external: ExternalDisplay
    let current: UInt16
    let max: UInt16
    let maxNits: Double
    let target: UInt16

    init(_ options: Options) throws {
        builtIn = try BuiltInDisplay()
        reading = try builtIn.read()
        external = try ExternalDisplay.find(matching: options.display)
        (current, max) = try external.readBrightness()
        let name = external.name
        guard let maxNits = options.maxNits ?? ratedMaxNits.first(where: { name.contains($0.key) })?.value else {
            throw Failure("the maximum luminance of \(name) is not known; pass --max-nits")
        }
        self.maxNits = maxNits
        guard reading.sdrWhite > 0 else { throw Failure("the built-in display is off or asleep (0 nits)") }
        guard let target = Mapping(ratedMaxNits: maxNits)?.vcpValue(forNits: reading.sdrWhite, monitorMax: max) else {
            throw Failure("could not map \(reading.sdrWhite) nits")
        }
        self.target = target
    }

    var clampNote: String { reading.sdrWhite > maxNits ? " (clamped: brighter than the monitor can go)" : "" }
}

func status(_ options: Options) throws {
    let plan = try Plan(options)
    let reading = plan.reading
    let check = plan.builtIn.sdrMax.map { "\(format(reading.linear * $0)) nits (linear \(format(reading.linear, 4)) x \(format($0, 0)))" }
    print("""
        Built-in display
          SDR white:       \(format(reading.sdrWhite)) nits   <- used
          backlight:       \(format(reading.backlight)) nits, HDR headroom \(format(reading.headroom, 3))
          cross-check:     \(check ?? "not available")
          value:           \(format(reading.registryValue)) nits (factory constant, not used)
          uncalMilliNits:  \(format(reading.registryUncal)) nits (factory constant, not used)
        External display
          name:            \(plan.external.name)
          brightness now:  \(plan.current) of \(plan.max) (VCP 0x10)
          rated maximum:   \(format(plan.maxNits, 0)) nits
          target:          \(plan.target) of \(plan.max)\(plan.clampNote)
        """)
}

func watch() throws {
    let display = try BuiltInDisplay()
    var last: BuiltInReading?
    print("Read-only. Move the brightness slider; Ctrl-C to stop.")
    while true {
        let reading = try display.read()
        if reading != last {
            let time = Date().formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().second())
            print("\(time)  SDR white \(format(reading.sdrWhite))  backlight \(format(reading.backlight))"
                + "  headroom \(format(reading.headroom, 3))  linear \(format(reading.linear, 4))"
                + "  value \(format(reading.registryValue))  uncal \(format(reading.registryUncal))")
            last = reading
        }
        usleep(250_000)
    }
}

func once(_ options: Options) throws {
    let plan = try Plan(options)
    let change = "\(plan.external.name): brightness \(plan.current) -> \(plan.target) of \(plan.max)"
        + " for \(format(plan.reading.sdrWhite)) nits\(plan.clampNote)"
    if options.dryRun {
        print("dry run, nothing written. Would set \(change)")
    } else if plan.current == plan.target {
        print("already set. \(change)")
    } else {
        try plan.external.writeBrightness(plan.target)
        print("set \(change)")
    }
}

setvbuf(stdout, nil, _IOLBF, 0)  // show lines at once, also when piped
do {
    let options = try Options(Array(CommandLine.arguments.dropFirst()))
    switch options.command {
    case "status": try status(options)
    case "watch": try watch()
    case "once": try once(options)
    case "help", "--help", "-h": print(usage)
    default: throw Failure("unknown command \"\(options.command)\"\n\(usage)")
    }
} catch {
    FileHandle.standardError.write(Data("nits-sync: \(error)\n".utf8))
    exit(1)
}
