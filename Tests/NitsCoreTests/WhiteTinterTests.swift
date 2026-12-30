import XCTest
@testable import NitsCore

private final class FakeDisplay: GammaDisplay {
    let id: String
    var settingsKey: String { id }
    var isBuiltIn = false
    var table: GammaTable
    var reads = 0
    var writes = 0
    var fails = false
    /// What the system makes of a table it is given.
    var store: (GammaTable) -> GammaTable = { $0 }

    init(_ id: String, _ table: GammaTable) { (self.id, self.table) = (id, table) }

    func readTable() throws -> GammaTable {
        reads += 1
        if fails { throw Failure("no table") }
        return table
    }

    func writeTable(_ new: GammaTable) throws {
        if fails { throw Failure("not set") }
        writes += 1
        table = store(new)
    }
}

final class WhiteTinterTests: XCTestCase {
    /// A curve like that of a calibrated display: not straight, and different for each colour.
    private static func curve(_ top: Float = 1, count: Int = 1024) -> GammaTable {
        func channel(_ top: Float, _ power: Float) -> [Float] {
            (0..<count).map { top * pow(Float($0) / Float(count - 1), power) }
        }
        return GammaTable(red: channel(top, 1.1), green: channel(top * 0.97, 1), blue: channel(top * 0.92, 0.9))
    }

    private let base = curve()
    private lazy var dell = FakeDisplay("dell", base)
    private lazy var displays = [dell]
    private var tints: [String: WhiteTint] = [:]
    private var time = 0.0
    private let warm = WhiteTint(cool: -10)

    private func tinter(writesAllowed: Bool = true) -> WhiteTinter {
        WhiteTinter(
            writesAllowed: writesAllowed, findDisplays: { self.displays },
            loadTint: { self.tints[$0] ?? WhiteTint() }, now: { self.time })
    }

    private func set(_ tint: WhiteTint, _ tinter: WhiteTinter) {
        tints["dell"] = tint
        tinter.settingsChanged(for: "dell")
    }

    // MARK: The table

    func testTheBaseTableIsScaledAndItsStrongestColourKept() {
        let table = base.tinted(WhiteTint(cool: -20))
        XCTAssertEqual(table.red, base.red)
        for index in [100, 512, 1023] {
            XCTAssertEqual(table.green[index] / base.green[index], 0.956, accuracy: 0.001)
            XCTAssertEqual(table.blue[index] / base.blue[index], 0.880, accuracy: 0.001)
        }
    }

    func testTablesAreComparedAcrossSizesAndOneStepIsADifference() {
        XCTAssertTrue(Self.curve().isClose(to: Self.curve(count: 256)))
        for tint in [WhiteTint(cool: 1), WhiteTint(cool: -1), WhiteTint(pink: 1), WhiteTint(pink: -1)] {
            XCTAssertFalse(base.tinted(tint).isClose(to: base))
        }
    }

    // MARK: The preview

    func testThePreviewKnowsTheTintInPlaceAndWritesNothing() {
        let tinter = tinter()
        /// What a grey drawn for this tint makes the monitor get.
        func shows(_ tint: WhiteTint, line: UInt = #line) {
            let colour = tinter.preview(on: dell).colours([tint], asBrightAs: tint, grey: 0.85)[0]
            let later = base.tinted(tint)
            for (now, drawn, later) in [
                (dell.table.red, colour.red, later.red), (dell.table.green, colour.green, later.green),
                (dell.table.blue, colour.blue, later.blue),
            ] {
                XCTAssertEqual(
                    GammaTable.value(in: now, at: Float(drawn)), GammaTable.value(in: later, at: 0.85),
                    accuracy: 1e-4, line: line)
            }
        }
        shows(WhiteTint(cool: 12))
        XCTAssertEqual(dell.writes, 0)
        set(warm, tinter)
        shows(WhiteTint(cool: 12))
        shows(warm)
        XCTAssertEqual(dell.writes, 1)
        // Another app has replaced the table, so the tint in the settings is not in place.
        dell.table = base
        shows(warm)
        XCTAssertEqual(dell.writes, 1)
    }

    func testThePreviewTouchesNothingInNoWriteMode() {
        let colour = tinter(writesAllowed: false).preview(on: dell).colours([WhiteTint()], asBrightAs: WhiteTint(), grey: 0.85)[0]
        XCTAssertEqual(colour.red, 0.85, accuracy: 1e-6)
        XCTAssertEqual(dell.reads + dell.writes, 0)
    }

    // MARK: Zero

    func testNothingIsTouchedAtZero() {
        let tinter = tinter()
        tinter.check()
        set(WhiteTint(), tinter)
        tinter.stop()
        XCTAssertEqual(dell.reads + dell.writes, 0)
    }

    func testNoWriteModeTouchesNothing() {
        let tinter = tinter(writesAllowed: false)
        set(warm, tinter)
        tinter.check()
        tinter.stop()
        XCTAssertEqual(dell.reads + dell.writes, 0)
    }

    func testTheBuiltInDisplayIsNeverTouched() {
        dell.isBuiltIn = true
        let tinter = tinter()
        set(warm, tinter)
        tinter.check()
        tinter.stop()
        XCTAssertEqual(dell.reads + dell.writes, 0)
    }

    // MARK: Applying

    func testASavedTintIsAppliedAtLaunchOnlyToItsMonitor() {
        let other = FakeDisplay("other", base)
        displays.append(other)
        tints["dell"] = warm
        let tinter = tinter()
        tinter.check()
        tinter.check()
        XCTAssertEqual(dell.table, base.tinted(warm))
        XCTAssertEqual(dell.writes, 1)
        XCTAssertEqual(other.reads + other.writes, 0)
    }

    func testDraggingDoesNotAddUpAndZeroPutsTheBaseBack() {
        let tinter = tinter()
        for step in 1...20 { set(WhiteTint(cool: Double(step), pink: Double(-step)), tinter) }
        XCTAssertEqual(dell.table, base.tinted(WhiteTint(cool: 20, pink: -20)))
        set(WhiteTint(), tinter)
        XCTAssertEqual(dell.table, base)
        XCTAssertEqual(dell.writes, 21)
    }

    func testATableTheSystemRoundsIsStillRecognised() {
        // Coarser than the comparison allows for.
        dell.store = { table in
            func round(_ channel: [Float]) -> [Float] { channel.map { ($0 * 100).rounded() / 100 } }
            return GammaTable(red: round(table.red), green: round(table.green), blue: round(table.blue))
        }
        let tinter = tinter()
        set(warm, tinter)
        for _ in 0..<5 { tinter.check() }
        XCTAssertEqual(dell.writes, 1)
        dell.store = { $0 }
        set(WhiteTint(), tinter)
        XCTAssertEqual(dell.table, base)
    }

    func testAFailureLeavesTheTableAndIsTriedAgain() {
        let tinter = tinter()
        dell.fails = true
        set(warm, tinter)
        XCTAssertEqual(dell.table, base)
        dell.fails = false
        tinter.check()
        XCTAssertEqual(dell.table, base.tinted(warm))
        dell.fails = true
        set(WhiteTint(), tinter)
        dell.fails = false
        tinter.check()
        XCTAssertEqual(dell.table, base)
    }

    // MARK: Wake, replug and profiles

    func testATableResetByTheSystemIsTintedAgain() {
        let tinter = tinter()
        set(warm, tinter)
        dell.table = base
        tinter.check()
        XCTAssertEqual(dell.table, base.tinted(warm))
    }

    func testANewProfileBecomesTheBase() {
        let tinter = tinter()
        set(warm, tinter)
        let profile = Self.curve(0.9, count: 256)
        dell.table = profile
        tinter.check()
        XCTAssertEqual(dell.table, profile.tinted(warm))
        tinter.stop()
        XCTAssertEqual(dell.table, profile)
    }

    func testAMonitorThatComesBackWithTheTintIsNotTintedTwice() {
        let tinter = tinter()
        set(warm, tinter)
        displays = []
        tinter.displaysChanged()
        tinter.check()
        displays = [dell]
        tinter.displaysChanged()
        tinter.check()
        XCTAssertEqual(dell.writes, 1)
        tinter.stop()
        XCTAssertEqual(dell.table, base)
    }

    func testAMonitorSetToZeroWhileAwayIsRestoredWhenItComesBack() {
        let tinter = tinter()
        set(warm, tinter)
        displays = []
        tinter.displaysChanged()
        set(WhiteTint(), tinter)
        displays = [dell]
        tinter.displaysChanged()
        tinter.check()
        XCTAssertEqual(dell.table, base)
    }

    func testATableThatIsFadedOutIsNotTakenAsTheBase() {
        let tinter = tinter()
        set(warm, tinter)
        dell.table = Self.curve(0.2)
        tinter.check()
        XCTAssertEqual(dell.table, Self.curve(0.2))
        dell.table = base
        tinter.check()
        XCTAssertEqual(dell.table, base.tinted(warm))
    }

    // MARK: Other apps and quitting

    func testAnotherAppsTableIsLeftAloneAtZeroAndOnQuit() {
        let theirs = base.tinted(WhiteTint(cool: -19, pink: -3))
        for end in [{ self.set(WhiteTint(), $0) }, { $0.stop() }] as [(WhiteTinter) -> Void] {
            dell.table = base
            let tinter = tinter()
            set(warm, tinter)
            dell.table = theirs
            end(tinter)
            XCTAssertEqual(dell.table, theirs)
        }
    }

    func testItDoesNotFightForever() {
        let tinter = tinter()
        set(warm, tinter)
        dell.writes = 0
        for _ in 0..<100 {
            dell.table = base
            tinter.check()
        }
        XCTAssertEqual(dell.writes, WhiteTinter.automaticWritesPerMinute)
        set(WhiteTint(cool: 5), tinter)  // the owner's own changes still count
        XCTAssertEqual(dell.table, base.tinted(WhiteTint(cool: 5)))
        dell.table = base
        time += 60
        tinter.check()
        XCTAssertEqual(dell.table, base.tinted(WhiteTint(cool: 5)))
    }

    func testQuittingPutsTheBaseBackAndEndsIt() {
        let tinter = tinter()
        set(warm, tinter)
        tinter.stop()
        XCTAssertEqual(dell.table, base)
        tinter.check()
        set(WhiteTint(cool: 5), tinter)
        XCTAssertEqual(dell.table, base)
    }
}
