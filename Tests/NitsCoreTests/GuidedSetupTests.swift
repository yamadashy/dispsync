import XCTest
@testable import NitsCore

/// The steps and the brightness solving, without an engine.
final class GuidedSetupTests: XCTestCase {
    private var ends: [GuidedSetup.End] = []
    private let old = MonitorSettings(nits: Calibration(bright: 5, dark: -6), white: WhiteTint(cool: 4, pink: -2))

    private func monitor(_ name: String) -> MonitorStatus {
        var monitor = MonitorStatus(id: "A", settingsKey: "A", name: name)
        monitor.maxNitsUnknown = knownMaxNits(ofDisplayNamed: name) == nil
        return monitor
    }

    private func setup(_ name: String = "DELL U2723QX", _ settings: MonitorSettings? = nil) -> GuidedSetup {
        GuidedSetup(for: monitor(name), settings: settings ?? old) { self.ends.append($0) }
    }

    /// Reports the built-in display at a share of the line, settled at the step's level.
    /// The monitor is where the engine has put it on arriving there, or where the owner has moved it.
    private func settle(_ setup: GuidedSetup, at share: Double, unit: Double = 1) {
        let isPercent = setup.demand?.builtInNits == 200 || setup.demand?.builtInNits == 50
        let line = percent(isPercent ? setup.settings.percent : setup.settings.nits, share)
        setup.update(SetupStatus(
            share: share, unit: unit, builtInNits: setup.demand?.builtInNits,
            percent: setup.demand?.percent ?? line.rounded(), isSettled: true))
    }

    private func pickColour(_ setup: GuidedSetup) {
        for column in [1, 0, 0] { setup.choose(WhitePicker.Place(column: column, row: 0)) }
    }

    private func go(_ setup: GuidedSetup, to step: GuidedSetup.Step) {
        while setup.step != step {
            if setup.step == .white { pickColour(setup) } else {
                settle(setup, at: setup.step == .bright ? 0.7 : 0.2)
                setup.next()
            }
        }
    }

    // MARK: Steps

    func testNothingIsAskedOfTheDisplaysBeforeStart() {
        let setup = setup()
        XCTAssertNil(setup.demand)
        XCTAssertNil(setup.tint)
        setup.back()
        setup.nudge(1)
        setup.choose(.centre)
        setup.showBefore(true)
        XCTAssertEqual(setup.step, .welcome)
        XCTAssertNil(setup.demand)
        setup.next()
        XCTAssertEqual(setup.step, .white)
        XCTAssertEqual(setup.demand, SetupDemand(monitorID: "A", settings: old))
    }

    func testTheWholeWayEndsInTheMatchedSettings() {
        let setup = setup()
        setup.next()
        setup.next()  // Return chooses a patch here, so this does nothing.
        XCTAssertEqual(setup.step, .white)
        pickColour(setup)
        XCTAssertEqual(setup.step, .check)
        XCTAssertEqual(setup.tint, WhiteTint(cool: 16, pink: -2))
        XCTAssertNil(setup.demand?.builtInNits)
        setup.next()
        XCTAssertEqual(setup.step, .bright)
        XCTAssertEqual(setup.tint, WhiteTint(cool: 16, pink: -2))
        XCTAssertEqual(setup.demand?.builtInNits, 280)
        settle(setup, at: 0.7)
        setup.nudge(-1)
        setup.next()
        XCTAssertEqual(setup.demand?.builtInNits, 80)
        settle(setup, at: 0.2)
        setup.nudge(1)
        setup.next()
        XCTAssertEqual(setup.step, .done)
        XCTAssertNil(setup.demand?.builtInNits)
        XCTAssertEqual(ends, [])
        setup.next()
        XCTAssertEqual(ends, [.use(setup.settings)])
        XCTAssertNotEqual(setup.settings.nits, old.nits)
        XCTAssertNil(setup.demand)
        setup.leave()
        setup.next()
        XCTAssertEqual(ends.count, 1)
    }

    func testTheOldValuesAreShownOnlyWhileHeld() {
        let setup = setup()
        go(setup, to: .done)
        setup.showBefore(true)
        XCTAssertEqual(setup.demand?.showsBefore, true)
        XCTAssertNil(setup.tint)
        setup.showBefore(false)
        XCTAssertEqual(setup.demand?.showsBefore, false)
        XCTAssertNotNil(setup.tint)
    }

    func testLeavingFromEveryStepSavesNothing() {
        for step in GuidedSetup.Step.allCases {
            ends = []
            let setup = setup()
            go(setup, to: step)
            setup.leave()
            XCTAssertEqual(ends, [step == .welcome ? .later : .cancelled])
            XCTAssertNil(setup.demand)
            XCTAssertNil(setup.tint)
        }
    }

    func testBackGoesThroughEveryStepAndRound() {
        let setup = setup()
        go(setup, to: .done)
        setup.back()
        XCTAssertEqual(setup.step, .dark)
        setup.back()
        XCTAssertEqual(setup.step, .bright)
        setup.back()
        XCTAssertEqual(setup.step, .check)
        XCTAssertNotNil(setup.tint)
        setup.back()
        XCTAssertEqual(setup.step, .white)
        XCTAssertEqual(setup.settings, old)
        XCTAssertNil(setup.tint)
        XCTAssertEqual(setup.picker.stage, .round(2))
        setup.back()
        setup.back()
        XCTAssertEqual(setup.picker.stage, .round(0))
        setup.choose(WhitePicker.Place(column: 1, row: 0))
        XCTAssertEqual(setup.picker.stage, .round(1))
        setup.back()
        XCTAssertEqual(setup.picker.stage, .round(0))
        XCTAssertEqual(setup.picker.best, old.white)
        setup.back()
        XCTAssertEqual(setup.step, .welcome)
        XCTAssertNil(setup.demand)
    }

    func testGoingBackToBrightKeepsWhatWasChosenThere() {
        let setup = setup()
        go(setup, to: .bright)
        settle(setup, at: 0.7)
        for _ in 0..<5 { setup.nudge(-1) }
        let chosen = setup.settings
        setup.next()
        settle(setup, at: 0.2)
        for _ in 0..<5 { setup.nudge(1) }
        setup.back()
        XCTAssertEqual(setup.settings, chosen)
    }

    func testStartOverBeginsWithTheOldValues() {
        let setup = setup()
        go(setup, to: .done)
        setup.startOver()
        XCTAssertEqual(setup.step, .white)
        XCTAssertEqual(setup.picker.stage, .round(0))
        XCTAssertEqual(setup.demand, SetupDemand(monitorID: "A", settings: old))
    }

    func testChoosingTheColorAgainBeginsWithTheFirstRound() {
        let setup = setup()
        go(setup, to: .check)
        setup.startOver()
        XCTAssertEqual(setup.step, .white)
        XCTAssertEqual(setup.picker.stage, .round(0))
        XCTAssertEqual(setup.picker.best, old.white)
        XCTAssertNil(setup.tint)
    }

    func testTheCheckIsPartOfTheColorStep() {
        XCTAssertEqual(GuidedSetup.Step.allCases.map(\.part), [0, 1, 1, 2, 3, 4])
        XCTAssertEqual(GuidedSetup.Step.parts, 5)
    }

    func testABrightnessStepWaitsForItsOwnLevel() {
        let setup = setup()
        go(setup, to: .bright)
        settle(setup, at: 0.7)
        let late = SetupStatus(share: 0.7, builtInNits: 280, isSettled: true)
        setup.next()
        // The last level's report comes in once more.
        setup.update(late)
        XCTAssertFalse(setup.isReady)
        let before = setup.settings
        setup.next()
        setup.nudge(1)
        XCTAssertEqual(setup.step, .dark)
        XCTAssertEqual(setup.settings, before)
    }

    func testOnlyWhatWasMatchedIsTaken() {
        let setup = setup()
        go(setup, to: .done)
        var merged = MonitorSettings(mode: .percent, nits: Calibration(), percent: Calibration(bright: 9))
        GuidedSetup.merge(setup.settings, of: monitor("DELL U2723QX"), into: &merged)
        XCTAssertEqual(merged.mode, .percent)
        XCTAssertEqual(merged.percent, Calibration(bright: 9))
        XCTAssertEqual(merged.nits, setup.settings.nits)
        XCTAssertEqual(merged.white, setup.settings.white)
    }

    // MARK: Brightness

    private func percent(_ calibration: Calibration, _ share: Double) -> Double {
        SetupLevels.percent(calibration, at: share)
    }

    func testEachLevelLeavesRoomForItsWholeSlider() {
        func raw(_ level: SetupLevels.Level, bright: Double = 0, dark: Double = 0) -> Double {
            let share = SetupLevels.nits(level, maxNits: 400, mode: .nits) / 400
            return (100 + bright) * share + dark * (1 - share)
        }
        for bright in [Calibration.brightRange.lowerBound, Calibration.brightRange.upperBound] {
            XCTAssertTrue((1...99).contains(raw(.bright, bright: bright)))
        }
        for dark in [Calibration.darkRange.lowerBound, Calibration.darkRange.upperBound] {
            XCTAssertTrue((-1e-9...99).contains(raw(.dark, dark: dark)))
        }
    }

    func testTheLineIsTheOneTheEngineUses() {
        let calibration = Calibration(bright: 12, dark: -9)
        let mapping = Mapping(ratedMaxNits: 400, calibration: calibration)!
        for nits in stride(from: 0.0, through: 400, by: 20) {
            XCTAssertEqual(percent(calibration, nits / 400), mapping.percent(forNits: nits)!, accuracy: 1e-9)
        }
    }

    func testMatchingTheDarkLevelLeavesTheBrightOneAlone() {
        let setup = setup()
        go(setup, to: .bright)
        settle(setup, at: 0.7)
        for _ in 0..<12 { setup.nudge(1) }
        let bright = setup.percent!
        setup.next()
        settle(setup, at: 0.2)
        let dark = setup.percent!
        for _ in 0..<9 { setup.nudge(-1) }
        XCTAssertEqual(setup.percent!, (dark).rounded() - 9, accuracy: 1e-9)
        XCTAssertEqual(percent(setup.settings.nits, 0.7), bright, accuracy: 1e-9)
    }

    func testEveryPressMovesTheMonitorVisiblyTheRightWay() {
        for unit in [1.0, 2.0, 100.0 / 255 * 3] {
            for share in stride(from: 0.2, through: 0.95, by: 0.05) {
                for direction in [1, -1] {
                    let setup = setup("LG", MonitorSettings())
                    go(setup, to: .bright)
                    XCTAssertEqual(setup.demand?.builtInNits, 200)
                    settle(setup, at: share, unit: unit)
                    let first = setup.percent!
                    setup.nudge(direction)
                    let moved = (setup.percent! - first) * Double(direction)
                    XCTAssertGreaterThanOrEqual(moved, max(unit - 1e-6, first * 0.01), "\(unit) \(share)")
                    XCTAssertLessThan(moved, 2 * unit + 2)
                    // Percent mode moves the values of percent mode.
                    XCTAssertEqual(setup.settings.nits, Calibration())
                    XCTAssertNotEqual(setup.settings.percent, Calibration())
                }
            }
        }
    }

    func testTheSliderReachesTheSamePlacesAsTheArrows() {
        for (step, share) in [(GuidedSetup.Step.bright, 0.7), (.dark, 0.2)] {
            for (end, direction) in [(0.0, -1), (100, 1)] {
                let (dragged, pressed) = (setup(), setup())
                for setup in [dragged, pressed] {
                    go(setup, to: step)
                    settle(setup, at: share)
                }
                dragged.move(to: end)
                for _ in 0..<200 { pressed.nudge(direction) }
                XCTAssertEqual(dragged.percent!, pressed.percent!, accuracy: 1e-9)
                XCTAssertEqual(dragged.settings, pressed.settings)
            }
        }
        let setup = setup()
        setup.move(to: 50)
        go(setup, to: .bright)
        setup.move(to: 50)  // Not ready yet.
        XCTAssertNil(setup.demand?.percent)
        settle(setup, at: 0.7)
        setup.move(to: 63.4)
        XCTAssertEqual(setup.demand?.percent, 63)
        XCTAssertEqual(percent(setup.settings.nits, 0.7), 63, accuracy: 1e-9)
    }

    func testOnlyTheOwnerMovesTheMonitorAndNextTakesTheLevelOfThatMoment() {
        let setup = setup()
        go(setup, to: .bright)
        settle(setup, at: 0.7)
        setup.move(to: 80)
        // The built-in display drifts.
        settle(setup, at: 0.74)
        XCTAssertEqual(setup.percent, 80)
        XCTAssertEqual(setup.demand?.percent, 80)
        setup.next()
        XCTAssertEqual(percent(setup.settings.nits, 0.74), 80, accuracy: 1e-9)
        settle(setup, at: 0.2)
        setup.move(to: 15)
        settle(setup, at: 0.21)
        setup.next()
        XCTAssertEqual(percent(setup.settings.nits, 0.74), 80, accuracy: 1e-9)
        XCTAssertEqual(percent(setup.settings.nits, 0.21), 15, accuracy: 1e-9)
    }

    func testRoundingAloneChangesNoSettings() {
        let setup = setup()
        go(setup, to: .bright)
        settle(setup, at: 0.703)
        XCTAssertEqual(setup.percent, setup.percent?.rounded())
        setup.next()
        settle(setup, at: 0.203)
        setup.next()
        XCTAssertEqual(setup.settings.nits, old.nits)
    }

    func testTheArrowsStopAtTheEnds() {
        let setup = setup("LG", MonitorSettings())
        go(setup, to: .bright)
        settle(setup, at: 0.77)
        for _ in 0..<200 { setup.nudge(1) }
        XCTAssertEqual(setup.percent!, 100, accuracy: 1e-9)
        for _ in 0..<200 { setup.nudge(-1) }
        XCTAssertLessThan(setup.percent!, 25)
        XCTAssertNotNil(Mapping(percentWith: setup.settings.percent))
    }

    func testLevelsTooCloseTogetherMoveOnlyTheDarkEnd() {
        // For example in no-write mode, where the built-in display stays where it is.
        let setup = setup()
        go(setup, to: .bright)
        settle(setup, at: 0.5)
        setup.next()
        settle(setup, at: 0.5)
        setup.nudge(1)
        XCTAssertEqual(setup.settings.nits.bright, old.nits.bright, accuracy: 1)
        XCTAssertGreaterThan(setup.settings.nits.dark, old.nits.dark)
    }

    /// A monitor whose light is a straight line of its value, but with another top and a floor, is matched
    /// everywhere between by matching two levels.
    func testTwoMatchesFindTheWholeLineOfARealMonitor() {
        for (floor, top) in [(45.0, 400.0), (30, 330), (60, 450), (20, 380), (70, 350)] {
            let setup = setup("DELL U2723QX", MonitorSettings())
            /// Drags until the monitor looks as bright as the built-in display.
            func match(_ share: Double) {
                settle(setup, at: share)
                func off() -> Double { floor + setup.percent! / 100 * (top - floor) - share * 400 }
                setup.move(to: (share * 400 - floor) / (top - floor) * 100)
                XCTAssertLessThan(abs(off()), (top - floor) / 100)
            }
            go(setup, to: .bright)
            match(0.7)
            setup.next()
            match(0.2)
            for nits in stride(from: max(80, floor), through: 320, by: 20) where nits < top {
                let shown = floor + percent(setup.settings.nits, nits / 400) / 100 * (top - floor)
                XCTAssertEqual(shown, nits, accuracy: 4, "\(floor) \(top) \(nits)")
            }
        }
    }

    // MARK: Holding the level

    /// A built-in display whose nits follow the slider with a steepness and a delay.
    private func run(
        _ hold: inout LevelHold, slider: inout Double, steepness: Double, top: Double = 500,
        seconds: Double, from start: Double = 0, each: (Double, inout Double) -> Void = { _, _ in }
    ) -> [Double] {
        var shown: [Double] = []
        for tick in 0..<Int(seconds * 10) {
            let now = start + Double(tick) / 10
            each(now, &slider)
            shown.append(top * pow(slider, steepness))
            let late = shown[max(0, shown.count - 3)]
            if let new = hold.next(slider: slider, nits: late, now: now) { slider = new }
        }
        return shown
    }

    func testTheLevelIsReachedOnAnyMac() {
        for steepness in [1.3, 2.0, 2.7, 3.5, 4.5] {
            for (start, level) in [(0.63, 280.0), (0.9, 80), (0.3, 280), (1, 50), (0.1, 200)] {
                var (hold, slider) = (LevelHold(nits: level), start)
                let shown = run(&hold, slider: &slider, steepness: steepness, seconds: 7)
                XCTAssertTrue(hold.isSettled)
                XCTAssertEqual(shown.last! / level, 1, accuracy: 0.06, "\(steepness) \(start) \(level)")
            }
        }
    }

    func testADisplayThatCannotReachTheLevelIsTakenAsItIs() {
        var (hold, slider) = (LevelHold(nits: 280), 0.5)
        _ = run(&hold, slider: &slider, steepness: 2.7, top: 200, seconds: 5)
        XCTAssertTrue(hold.isSettled)
        XCTAssertEqual(slider, 1)
        // One that does not follow at all, as in no-write mode.
        hold = LevelHold(nits: 280)
        for tick in 0..<80 { _ = hold.next(slider: 0.5, nits: 100, now: Double(tick) / 10) }
        XCTAssertTrue(hold.isSettled)
    }

    /// Settled at 80 nits. Then `each` changes the slider or the reading.
    private func rest(
        seconds: Double, _ each: (Double, inout Double) -> Double
    ) -> (sliders: [Double], settled: [Bool], hold: LevelHold) {
        var (hold, slider) = (LevelHold(nits: 80), 0.8)
        _ = run(&hold, slider: &slider, steepness: 2.5, seconds: 5)
        XCTAssertTrue(hold.isSettled)
        var (sliders, settled) = ([slider], [Bool]())
        for tick in 0..<Int(seconds * 10) {
            let factor = each(Double(tick) / 10, &slider)
            if let new = hold.next(slider: slider, nits: 500 * pow(slider, 2.5) * factor, now: 5 + Double(tick) / 10) {
                slider = new
            }
            sliders.append(slider)
            settled.append(hold.isSettled)
        }
        return (sliders, settled, hold)
    }

    func testAWanderingSensorMovesNothing() {
        // As measured while HDR content came and went: up to 1% either way, with the slider unmoved.
        let result = rest(seconds: 60) { now, _ in 1 + 0.01 * sin(now * 7) }
        XCTAssertEqual(Set(result.sliders).count, 1)
        XCTAssertTrue(result.settled.allSatisfy { $0 })
        XCTAssertEqual(result.hold.steadyNits! / 80, 1, accuracy: 0.07)
    }

    func testAutomaticBrightnessIsUndoneBeforeItCanBeSeen() {
        let result = rest(seconds: 3) { _, slider in
            slider += 0.002
            return 1
        }
        let still = result.sliders[0]
        XCTAssertTrue(result.sliders.allSatisfy { abs($0 - still) < 0.0081 })
        XCTAssertTrue(result.settled.allSatisfy { $0 })
    }

    func testAutomaticBrightnessThatDoesNotGiveInIsLeftAlone() {
        // The sensor's part goes on for a minute. A slow drift is then taken into the match, and a large one
        // prepares the screens again.
        let result = rest(seconds: 60) { now, slider in
            slider = min(slider + 0.002, 1)
            return 1
        }
        XCTAssertTrue(result.settled.contains(false))
    }

    func testALargeChangePreparesTheScreensAgain() {
        let result = rest(seconds: 8) { now, slider in
            if now == 1 { slider *= 1.3 }
            return 1
        }
        let still = result.sliders[0]
        XCTAssertTrue(result.settled[..<9].allSatisfy { $0 })
        XCTAssertFalse(result.settled[12])
        XCTAssertTrue(result.settled.last!)
        XCTAssertEqual(result.sliders.last!, still, accuracy: still * 0.03)
        // The room can also change the nits without the slider.
        let other = rest(seconds: 10) { now, _ in now < 1 ? 1 : 1.3 }
        XCTAssertTrue(other.settled.contains(false))
        XCTAssertTrue(other.settled.last!)
        XCTAssertLessThan(other.sliders.last!, other.sliders[0])
    }

    func testADarkSliderIsRaisedFirst() {
        var hold = LevelHold(nits: 80)
        var slider = 0.0
        for tick in 0..<60 {
            let nits = slider == 0 ? nil : 500 * pow(slider, 2.5)
            if let new = hold.next(slider: slider, nits: nits, now: Double(tick) / 10) { slider = new }
        }
        XCTAssertEqual(500 * pow(slider, 2.5), 80, accuracy: 5)
    }
}
