import XCTest
@testable import NitsCore

private final class FakeDisplay: AdjustableDisplay {
    let id: String
    let name = "FAKE"
    let isConnected = true
    var value: UInt16
    var writes: [UInt16] = []
    var beforeWrite: () -> Void = {}
    /// What the monitor ends up with after a write; by default, the value written.
    var react: (UInt16) -> UInt16 = { $0 }
    /// Answers for the next reads (nil = no answer), before `value` is used.
    var script: [UInt16?] = []
    var silentAfterWrite = false

    init(id: String = "A", value: UInt16) {
        self.id = id
        self.value = value
    }

    func readBrightness() throws -> (current: UInt16, max: UInt16) {
        if silentAfterWrite && !writes.isEmpty { throw Failure("no answer") }
        guard !script.isEmpty else { return (value, 100) }
        guard let next = script.removeFirst() else { throw Failure("no answer") }
        return (next, 100)
    }

    func sendBrightness(_ new: UInt16) throws {
        beforeWrite()
        writes.append(new)
        value = react(new)
    }
}

final class BrightnessChangerTests: XCTestCase {
    private var folder: URL!
    private var store: SavedBrightnessStore!
    private var changer: BrightnessChanger!
    private var time = 0.0

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appending(path: "dispsync-\(UUID().uuidString)")
        store = SavedBrightnessStore(file: folder.appending(path: "sub/saved.json"))
        changer = makeChanger(store)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func makeChanger(_ store: SavedBrightnessStore) -> BrightnessChanger {
        var changer = BrightnessChanger(store: store)
        changer.now = { self.time }
        changer.pause = { self.time += 0.1 }
        return changer
    }

    private func set(_ target: UInt16, on display: FakeDisplay) throws -> Bool {
        try changer.set(target, on: display) { _, _ in }
    }

    private func assertFails(_ text: String, _ body: () throws -> Void, line: UInt = #line) {
        XCTAssertThrowsError(try body(), line: line) {
            XCTAssertTrue("\($0)".contains(text), "got: \($0)", line: line)
        }
    }

    // MARK: Saving

    func testSavesTheOldValueBeforeWriting() throws {
        let display = FakeDisplay(value: 93)
        display.beforeWrite = { XCTAssertEqual(try? self.store.load()?.value, 93) }
        XCTAssertTrue(try set(50, on: display))
        XCTAssertEqual(display.writes, [50])
        XCTAssertEqual(try store.load()?.displayID, "A")
    }

    func testSecondSetKeepsTheOriginal() throws {
        let display = FakeDisplay(value: 93)
        _ = try set(50, on: display)
        var told: (UInt16, UInt16)?
        _ = try changer.set(20, on: display) { told = ($0, $1.value) }
        XCTAssertEqual(told?.0, 50)
        XCTAssertEqual(told?.1, 93)
        XCTAssertEqual(try store.load()?.value, 93)
    }

    func testDoesNotWriteIfSavingFails() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data().write(to: folder.appending(path: "sub"))  // a file where the folder should be
        let display = FakeDisplay(value: 93)
        XCTAssertThrowsError(try set(50, on: display))
        XCTAssertEqual(display.writes, [])
    }

    func testDoesNotWriteIfTheSavedFileIsUnreadable() throws {
        try FileManager.default.createDirectory(
            at: store.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("junk".utf8).write(to: store.file)
        let display = FakeDisplay(value: 93)
        assertFails("could not read the saved brightness") { _ = try self.set(50, on: display) }
        XCTAssertEqual(display.writes, [])
        XCTAssertEqual(try Data(contentsOf: store.file), Data("junk".utf8))
    }

    func testRefusesWhileAnotherDisplayIsSaved() throws {
        _ = try set(50, on: FakeDisplay(id: "A", value: 93))
        let other = FakeDisplay(id: "B", value: 70)
        assertFails("another display") { _ = try self.set(50, on: other) }
        XCTAssertEqual(other.writes, [])
        XCTAssertEqual(try store.load()?.value, 93)
    }

    func testWritesAndSavesNothingWhenAlreadyAtTargetOrOutOfRange() throws {
        let display = FakeDisplay(value: 50)
        XCTAssertFalse(try set(50, on: display))
        assertFails("above the monitor's maximum") { _ = try self.set(101, on: display) }
        XCTAssertEqual(display.writes, [])
        XCTAssertNil(try store.load())
    }

    func testLeavesAMonitorAboveItsMaximumAlone() throws {
        let display = FakeDisplay(value: 101)
        assertFails("reports a brightness of 101, above its maximum of 100") { _ = try self.set(50, on: display) }
        XCTAssertEqual(display.writes, [])
        XCTAssertNil(try store.load())
    }

    // MARK: Restoring

    func testRestoresAMonitorThatIsAboveItsMaximumByNow() throws {
        let display = FakeDisplay(value: 93)
        _ = try set(50, on: display)
        display.value = 101
        assertFails("above its maximum") { _ = try self.set(20, on: display) }
        try changer.restore(store.load()!, on: display)
        XCTAssertEqual(display.writes, [50, 93])
        XCTAssertNil(try store.load())
    }

    func testRestoreWritesTheOriginalAndClears() throws {
        let display = FakeDisplay(value: 93)
        _ = try set(50, on: display)
        _ = try set(20, on: display)
        let found = try changer.findRestore(among: [FakeDisplay(id: "B", value: 1), display])
        XCTAssertTrue(found.display === display)
        try changer.restore(found.saved, on: found.display)
        XCTAssertEqual(display.writes, [50, 20, 93])
        XCTAssertNil(try store.load())
    }

    func testRestoreKeepsTheSaveUntilConfirmed() throws {
        let display = FakeDisplay(value: 93)
        _ = try set(50, on: display)
        display.react = { _ in 50 }
        assertFails("did not take the value") { try self.changer.restore(self.store.load()!, on: display) }
        XCTAssertEqual(try store.load()?.value, 93)
    }

    func testRestoreWithoutASaveOrWithoutTheDisplay() throws {
        assertFails("nothing to restore") { _ = try self.changer.findRestore(among: [FakeDisplay(value: 1)]) }
        _ = try set(50, on: FakeDisplay(id: "A", value: 93))
        assertFails("not connected") { _ = try self.changer.findRestore(among: [FakeDisplay(id: "B", value: 1)]) }
        XCTAssertEqual(try store.load()?.value, 93)
    }

    func testRestoreOnlyClearsWhenAlreadyBack() throws {
        let display = FakeDisplay(value: 93)
        _ = try set(50, on: display)
        display.value = 93
        try changer.restore(store.load()!, on: display)
        XCTAssertEqual(display.writes, [50])
        XCTAssertNil(try store.load())
    }

    // MARK: Read-back

    func testReadBackWaitsForASlowMonitor() {
        let display = FakeDisplay(value: 50)
        display.script = [93, nil, 70, 50]
        XCTAssertEqual(changer.readBack(50, over: 93, on: display), .confirmed)
    }

    func testReadBackClassifiesAfterAboutASecond() {
        XCTAssertEqual(changer.readBack(50, over: 93, on: FakeDisplay(value: 93)), .notTaken)
        XCTAssertEqual(time, 1, accuracy: 0.15)
        XCTAssertEqual(changer.readBack(50, over: 93, on: FakeDisplay(value: 70)), .changedByOther(70))
        let silent = FakeDisplay(value: 50)
        silent.script = [UInt16?](repeating: nil, count: 50)
        XCTAssertEqual(changer.readBack(50, over: 93, on: silent), .noAnswer)
    }

    func testMessagesTellTheCasesApartAndKeepTheSave() throws {
        let display = FakeDisplay(value: 93)
        display.react = { _ in 93 }
        assertFails("still reports 93") { _ = try self.set(50, on: display) }
        display.react = { _ in 70 }
        assertFails("something else changed") { _ = try self.set(50, on: display) }
        display.silentAfterWrite = true
        display.writes = []
        assertFails("did not answer") { _ = try self.set(50, on: display) }
        XCTAssertEqual(try store.load()?.value, 93)
    }
}
