import XCTest
@testable import NitsCore

final class WhitePickerTests: XCTestCase {
    private var finished: [WhiteTint?] = []
    private func picker(_ start: WhiteTint = WhiteTint()) -> WhitePicker {
        WhitePicker(start: start) { self.finished.append($0) }
    }
    private func place(_ column: Int, _ row: Int) -> WhitePicker.Place { .init(column: column, row: row) }

    // MARK: The grid

    func testTheFirstGrid() {
        let patches = picker(WhiteTint(cool: 2, pink: -3)).patches
        XCTAssertEqual(patches.map(\.tint.cool), [-10, 2, 14, -10, 2, 14, -10, 2, 14])
        XCTAssertEqual(patches.map(\.tint.pink), [-15, -15, -15, -3, -3, -3, 9, 9, 9])
        XCTAssertEqual(patches[4].place, .centre)
    }

    func testChoosingLeadsToSmallerStepsAndThenTheResult() {
        let picker = picker()
        picker.choose(place(1, -1))
        XCTAssertEqual(picker.stage, .round(1))
        XCTAssertEqual(picker.best, WhiteTint(cool: 12, pink: -12))
        picker.choose(place(0, 1))
        XCTAssertEqual(picker.best, WhiteTint(cool: 12, pink: -7))
        picker.choose(place(-1, 0))
        XCTAssertEqual(picker.stage, .result)
        XCTAssertEqual(picker.best, WhiteTint(cool: 10, pink: -7))
        XCTAssertEqual(picker.patches, [])
        XCTAssertEqual(finished, [])
    }

    /// Every tint, always taking the closest patch.
    func testEveryTintIsFoundToWithinOneStep() {
        for cool in stride(from: -20.0, through: 20, by: 0.5) {
            for pink in stride(from: -20.0, through: 20, by: 0.5) {
                func distance(_ tint: WhiteTint) -> Double { hypot(tint.cool - cool, tint.pink - pink) }
                let picker = picker()
                for _ in WhitePicker.steps {
                    picker.choose(picker.patches.min { distance($0.tint) < distance($1.tint) }!.place)
                }
                XCTAssertLessThanOrEqual(abs(picker.best.cool - cool), 1)
                XCTAssertLessThanOrEqual(abs(picker.best.pink - pink), 1)
            }
        }
    }

    func testTheGridEndsAtTheRangeWithoutDuplicates() {
        for cool in -20...20 {
            for pink in -20...20 {
                for step in WhitePicker.steps {
                    let centre = WhiteTint(cool: Double(cool), pink: Double(pink))
                    let patches = WhitePicker.patches(around: centre, step: step)
                    for (index, patch) in patches.enumerated() {
                        XCTAssertFalse(patches[..<index].contains { $0.tint == patch.tint })
                        XCTAssertTrue(WhiteTint.range.contains(patch.tint.cool) && WhiteTint.range.contains(patch.tint.pink))
                    }
                    XCTAssertEqual(patches.first { $0.place == .centre }?.tint, centre)
                }
            }
        }
        let corner = WhitePicker.patches(around: WhiteTint(cool: 20, pink: -20), step: 5)
        XCTAssertEqual(corner.map(\.place), [place(-1, 0), place(0, 0), place(-1, 1), place(0, 1)])
        // Not yet at the end, so the last column moves there.
        XCTAssertEqual(WhitePicker.patches(around: WhiteTint(cool: 18), step: 5).map(\.tint.cool).max(), 20)
    }

    func testArrowKeysStayOnTheGrid() {
        let picker = picker(WhiteTint(cool: 20))
        XCTAssertEqual(picker.place(from: .centre, columns: 1, rows: 0), .centre)
        XCTAssertEqual(picker.place(from: .centre, columns: -1, rows: 0), place(-1, 0))
        XCTAssertEqual(picker.place(from: place(-1, 0), columns: -1, rows: 0), place(-1, 0))
        XCTAssertEqual(picker.place(from: .centre, columns: 0, rows: 1), place(0, 1))
    }

    // MARK: The end

    func testOnlyUsingTheResultGivesATint() {
        let picker = picker()
        picker.use()
        XCTAssertEqual(finished, [])
        for _ in WhitePicker.steps { picker.choose(place(-1, 0)) }
        picker.use()
        picker.cancel()
        picker.use()
        XCTAssertEqual(finished, [WhiteTint(cool: -19)])
    }

    func testCancelGivesNothingAtAnyStageAndOnlyOnce() {
        for clicks in 0...WhitePicker.steps.count {
            finished = []
            let picker = picker(WhiteTint(cool: 4))
            for _ in 0..<clicks { picker.choose(place(1, 0)) }
            picker.cancel()
            picker.cancel()
            picker.startOver()
            picker.choose(.centre)
            picker.use()
            XCTAssertEqual(finished, [nil])
            XCTAssertEqual(picker.stage, .finished)
        }
    }

    func testStartOverGoesBackToTheFirstGrid() {
        let picker = picker(WhiteTint(cool: 4))
        let first = picker.patches
        for _ in WhitePicker.steps { picker.choose(place(1, 1)) }
        picker.startOver()
        XCTAssertEqual(picker.patches, first)
        XCTAssertEqual(finished, [])
    }

    // MARK: The colours

    /// Not straight, different for each colour, and with a lowered blue, like a calibration.
    private let calibrated: GammaTable = {
        func channel(_ top: Float, _ power: Float) -> [Float] { (0..<1024).map { top * pow(Float($0) / 1023, power) } }
        return GammaTable(red: channel(1, 1.05), green: channel(0.97, 1), blue: channel(0.92, 0.95))
    }()

    private let corners = [-20.0, 0, 20].flatMap { cool in [-20.0, 0, 20].map { WhiteTint(cool: cool, pink: $0) } }

    /// What reaches the monitor when these values are drawn.
    private func sent(_ colour: (red: Double, green: Double, blue: Double), through table: GammaTable) -> [Double] {
        zip(table.channels, [colour.red, colour.green, colour.blue]).map { Double(GammaTable.value(in: $0, at: Float($1))) }
    }

    func testTheResultIsWhatTheGammaTableWillShow() {
        for base in [GammaTable.straight, calibrated] {
            for active in corners {
                // The tint in place must not count twice.
                let shown = base.tinted(active)
                for tint in corners {
                    let colour = TintPreview(base: base, shown: shown).colours([tint], asBrightAs: tint, grey: WhitePicker.grey)[0]
                    let later = sent((WhitePicker.grey, WhitePicker.grey, WhitePicker.grey), through: base.tinted(tint))
                    for (now, later) in zip(sent(colour, through: shown), later) { XCTAssertEqual(now, later, accuracy: 1e-5) }
                }
            }
        }
    }

    func testPatchesOfARoundAreEquallyBrightAndHaveTheColourOfTheirTint() {
        for base in [GammaTable.straight, calibrated] {
            for active in corners {
                for centre in corners {
                    for step in WhitePicker.steps {
                        let shown = base.tinted(active)
                        let tints = WhitePicker.patches(around: centre, step: step).map(\.tint)
                        let colours = TintPreview(base: base, shown: shown)
                            .colours(tints, asBrightAs: centre, grey: WhitePicker.grey)
                        let outputs = colours.map { sent($0, through: shown) }
                        let first = TintPreview.luminance(outputs[0])
                        for (tint, output) in zip(tints, outputs) {
                            XCTAssertEqual(TintPreview.luminance(output) / first, 1, accuracy: 1e-4)
                            let later = sent((WhitePicker.grey, WhitePicker.grey, WhitePicker.grey), through: base.tinted(tint))
                            XCTAssertEqual(output[0] / output[1], later[0] / later[1], accuracy: 1e-4)
                            XCTAssertEqual(output[2] / output[1], later[2] / later[1], accuracy: 1e-4)
                        }
                    }
                }
            }
        }
    }

    func testAPatchThatWouldNotFitMakesAllDarkerInsteadOfClipping() {
        let shown = GammaTable.straight.tinted(WhiteTint(cool: 20, pink: 20))
        let tints = [WhiteTint(), WhiteTint(cool: -12), WhiteTint(cool: 12)]
        let colours = TintPreview(base: .straight, shown: shown).colours(tints, asBrightAs: WhiteTint(), grey: 0.95)
        let brightness = colours.map { TintPreview.luminance(sent($0, through: shown)) }
        XCTAssertLessThan(brightness[0], TintPreview.luminance([0.95, 0.95, 0.95]))
        for value in brightness { XCTAssertEqual(value, brightness[0], accuracy: 1e-5) }
        XCTAssertLessThanOrEqual(colours.flatMap { [$0.red, $0.green, $0.blue] }.max()!, 1)
    }
}
