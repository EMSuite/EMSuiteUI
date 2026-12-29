//
//  PadFrameStateTests.swift
//  What each press in the iPad frame does, what a drag on the bottom line ends in, and what the line says.
//

import CoreGraphics
import XCTest
@testable import ShellPad

nonisolated final class PadFrameStateTests: XCTestCase {
    private let high = CGSize(width: 1376, height: 1032), low = CGSize(width: 1210, height: 834), upright = CGSize(width: 834, height: 1210)
    private let map = PadPicture(id: "map", name: "Map", size: CGSize(width: 75, height: 55))
    private let pattern = PadPicture(id: "pattern", name: "Pattern", size: CGSize(width: 60, height: 60))

    private func step(_ window: CGSize, results: Bool = true) -> PadSituation { PadSituation(window: window, hasResults: results) }

    // MARK: Settings

    @MainActor func testTheSettingsButtonAlwaysChangesWhatIsOnScreen() {
        for window in [high, low, upright] {
            for tray in [false, true] {
                for results in [false, true] {
                    let state = PadFrameState(), here = step(window, results: results)
                    state.setTray(open: tray, in: here)
                    for _ in 0..<4 {
                        let before = state.showsSettings(in: here)
                        state.pressSettings(in: here)
                        XCTAssertEqual(state.showsSettings(in: here), !before, "\(here), tray \(tray)")
                    }
                }
            }
        }
    }

    @MainActor func testInALowWindowSettingsCloseTheTrayAndTheTrayHidesSettings() {
        let state = PadFrameState()
        state.toggleTray(in: step(low))
        XCTAssertFalse(state.showsSettings(in: step(low)))
        state.pressSettings(in: step(low))
        XCTAssertFalse(state.showsTray(in: step(low)))
        XCTAssertTrue(state.showsSettings(in: step(low)))
        // In a high window both have room, and the button closes only the panel.
        state.toggleTray(in: step(high))
        XCTAssertTrue(state.showsSettings(in: step(high)))
        state.pressSettings(in: step(high))
        XCTAssertTrue(state.showsTray(in: step(high)))
    }

    @MainActor func testAStepWithoutResultsDoesNotOpenItsSettingsUnasked() {
        let state = PadFrameState(), bare = step(upright, results: false)
        state.setTray(open: true, in: step(upright))
        XCTAssertFalse(state.showsTray(in: bare))
        XCTAssertFalse(state.showsSettings(in: bare))
        XCTAssertTrue(state.showsTray(in: step(upright)), "the next step with a table has it again")
        // Asked for, by the line or by the button, they come.
        state.toggleTray(in: bare)
        XCTAssertTrue(state.showsSettings(in: bare))
    }

    @MainActor func testSettingsHeldUprightAreTheTraysSecondTab() {
        let state = PadFrameState(), here = step(upright)
        XCTAssertFalse(state.showsSettings(in: here))
        state.pressSettings(in: here)
        XCTAssertTrue(state.showsTray(in: here))
        XCTAssertEqual(state.tab(in: here), .settings)
        state.show(.results)
        state.pressSettings(in: here)
        XCTAssertEqual(state.tab(in: here), .settings, "from the results the button goes to the settings, it does not close the tray")
        state.toggleTray(in: here)
        state.toggleTray(in: here)
        XCTAssertEqual(state.tab(in: here), .results, "the line opens the results it speaks of")
    }

    @MainActor func testTurningTheIPadKeepsTheSettingsInView() {
        let state = PadFrameState()
        state.pressSettings(in: step(high))
        XCTAssertFalse(state.showsSettings(in: step(high)))
        state.windowChanged(from: high, to: upright, hasResults: true)
        state.pressSettings(in: step(upright))
        state.windowChanged(from: upright, to: low, hasResults: true)
        XCTAssertTrue(state.showsSettings(in: step(low)))
        XCTAssertFalse(state.showsTray(in: step(low)))
        // The other way the picture is not covered unasked.
        state.windowChanged(from: low, to: upright, hasResults: true)
        XCTAssertFalse(state.showsTray(in: step(upright)))
    }

    @MainActor func testTurningKeepsTheSettingsOfAStepWithoutResultsInView() {
        let state = PadFrameState()
        state.pressSettings(in: step(high))
        state.toggleTray(in: step(upright, results: false))
        XCTAssertTrue(state.showsSettings(in: step(upright, results: false)))
        state.windowChanged(from: upright, to: low, hasResults: false)
        XCTAssertTrue(state.showsSettings(in: step(low, results: false)))
    }

    @MainActor func testOpenResultsStayOpenWhenTheIPadTurns() {
        let state = PadFrameState()
        state.toggleTray(in: step(upright))
        state.windowChanged(from: upright, to: high, hasResults: true)
        XCTAssertTrue(state.showsTray(in: step(high)))
        state.windowChanged(from: high, to: upright, hasResults: true)
        XCTAssertTrue(state.showsTray(in: step(upright)))
        XCTAssertEqual(state.tab(in: step(upright)), .results)
    }

    // MARK: A step without results

    @MainActor func testAStepWithoutResultsHasNoTrayBesideAPanelAndOnlySettingsWithoutOne() {
        let state = PadFrameState()
        state.toggleTray(in: step(high, results: false))
        XCTAssertFalse(state.showsTray(in: step(high, results: false)))
        XCTAssertFalse(state.showsTray(in: step(high)), "a press that did nothing leaves nothing behind")
        state.toggleTray(in: step(upright, results: false))
        XCTAssertEqual(state.tab(in: step(upright, results: false)), .settings)
        XCTAssertTrue(state.showsSettings(in: step(upright, results: false)))
    }

    @MainActor func testTheTrayComesBackWithTheNextStepsResults() {
        let state = PadFrameState()
        state.toggleTray(in: step(high))
        XCTAssertFalse(state.showsTray(in: step(high, results: false)))
        XCTAssertTrue(state.showsTray(in: step(high)))
    }

    // MARK: Pictures

    @MainActor func testANewStepStartsWithItsMainPictureAlsoWhereItShowsTheTouchedOne() {
        let state = PadFrameState()
        state.touch("pattern")
        state.stepChanged()
        XCTAssertEqual(state.activePicture(of: [map, pattern])?.id, "map")
    }

    @MainActor func testTheZoomButtonsActOnTheTouchedPictureWhereTheStepHasIt() {
        let state = PadFrameState()
        XCTAssertEqual(state.activePicture(of: [map, pattern])?.id, "map")
        state.touch("pattern")
        XCTAssertEqual(state.activePicture(of: [map, pattern])?.id, "pattern")
        XCTAssertEqual(state.activePicture(of: [map])?.id, "map")
        XCTAssertNil(state.activePicture(of: []))
        // Tiles do not zoom: the buttons stay with the spectrum, whatever was tapped.
        let tiles = PadPicture(id: "tiles", name: "Maps", size: CGSize(width: 4, height: 1), isStill: true)
        state.touch("tiles")
        XCTAssertEqual(state.activePicture(of: [tiles, map])?.id, "map")
        XCTAssertNil(state.activePicture(of: [tiles]))
    }

    @MainActor func testTwoPicturesChangePlacesAndTheStepRemembersIt() {
        let state = PadFrameState()
        state.swap([map, pattern])
        XCTAssertEqual(state.ordered([map, pattern]).map(\.id), ["pattern", "map"])
        XCTAssertEqual(state.ordered([pattern, map]).map(\.id), ["pattern", "map"], "another step with another main picture is as it was")
        // The zoom buttons go with the large place, whatever was touched before.
        XCTAssertEqual(state.activePicture(of: [map, pattern])?.id, "pattern")
        state.touch("pattern")
        state.swap([map, pattern])
        XCTAssertEqual(state.ordered([map, pattern]).map(\.id), ["map", "pattern"])
        XCTAssertEqual(state.activePicture(of: [map, pattern])?.id, "map")
        state.swap([map])
        XCTAssertEqual(state.ordered([map]).map(\.id), ["map"])
    }

    // MARK: The drag

    @MainActor func testTheTrayFollowsTheFingerBetweenItsEnds() {
        XCTAssertEqual(PadTrayDrag.height(isOpen: false, translation: -100, closed: 60, open: 300), 160)
        XCTAssertEqual(PadTrayDrag.height(isOpen: false, translation: 100, closed: 60, open: 300), 60)
        XCTAssertEqual(PadTrayDrag.height(isOpen: true, translation: 100, closed: 60, open: 300), 200)
        XCTAssertEqual(PadTrayDrag.height(isOpen: true, translation: -100, closed: 60, open: 300), 300)
        XCTAssertEqual(PadTrayDrag.height(isOpen: true, translation: 0, closed: 60, open: 40), 60, "no room to open: the line")
    }

    @MainActor func testAFlickOrADistanceDecidesAndATrembleDoesNot() {
        XCTAssertTrue(PadTrayDrag.endsOpen(isOpen: false, translation: -60, velocity: 0))
        XCTAssertFalse(PadTrayDrag.endsOpen(isOpen: true, translation: 60, velocity: 0))
        XCTAssertFalse(PadTrayDrag.endsOpen(isOpen: false, translation: -10, velocity: -100))
        XCTAssertTrue(PadTrayDrag.endsOpen(isOpen: true, translation: 10, velocity: 100))
        XCTAssertTrue(PadTrayDrag.endsOpen(isOpen: false, translation: -10, velocity: -900))
        XCTAssertFalse(PadTrayDrag.endsOpen(isOpen: false, translation: -200, velocity: 900), "pulled up, then thrown down again")
    }

    // MARK: The line

    @MainActor func testTheLineSaysInWordsWhatItsMarkSays() {
        XCTAssertEqual(PadSentence(.empty, "Draw a line across the fringes").spoken, "Draw a line across the fringes")
        XCTAssertEqual(PadSentence(.result, "This grain 25.3 µm", detail: "Mean 14.0 µm over 48 grains").spoken,
                       "Result: This grain 25.3 µm. Mean 14.0 µm over 48 grains")
        XCTAssertEqual(PadSentence(.check, "Strain εxx −0.86 %", spokenTitle: "Strain epsilon x x minus 0.86 percent").spoken,
                       "Result to check: Strain epsilon x x minus 0.86 percent")
        XCTAssertEqual(PadSentence(.working(0.456), "Indexing").spoken, "Working, 45 percent: Indexing")
        XCTAssertEqual(PadSentence(.working(nil), "Opening").spoken, "Working: Opening")
    }

    @MainActor func testAtTheAccessibilitySizesOnlyADoubtKeepsItsSecondWordsOnTheLine() {
        for (status, isShown) in [(.empty, false), (.result, false), (.working(0.4), false), (.check, true)] as [(PadSentence.Status, Bool)] {
            XCTAssertEqual(PadSentence(status, "Strain").showsDetail(atAccessibilitySize: true), isShown)
            XCTAssertTrue(PadSentence(status, "Strain").showsDetail(atAccessibilitySize: false))
            XCTAssertTrue(PadSentence(status, "Strain").showsDetail(atAccessibilitySize: true, hasTray: false), "no tray has them")
            // A running image whose brightness is not final says so.
            XCTAssertTrue(PadSentence(status, "Summing", detail: "Brightness is not final", detailIsDoubt: true).showsDetail(atAccessibilitySize: true))
        }
    }

    @MainActor func testANumberKeepsItsUnitOnItsLine() {
        XCTAssertEqual(PadWording.bound("Strain −0.86 %"), "Strain −0.86\u{A0}%")
        XCTAssertEqual(PadWording.bound("Mean 14.0 nm over 4 distances, 0.12 Å⁻¹"), "Mean 14.0\u{A0}nm over 4 distances, 0.12\u{A0}Å⁻¹")
        XCTAssertEqual(PadWording.bound("Fe 62 %, O 38 %"), "Fe 62\u{A0}%, O 38\u{A0}%")
        XCTAssertEqual(PadWording.bound("200 × 50 points, 5 "), "200 × 50 points, 5 ")
        XCTAssertEqual(PadWording.bound(""), "")
        // An index set in the title keeps its look, and VoiceOver its words.
        var title = AttributedString("Strain 0.86 %")
        title[title.startIndex ..< title.characters.index(title.startIndex, offsetBy: 6)].link = URL(string: "a:b")
        XCTAssertEqual(PadWording.bound(title).runs.count, 2)
        XCTAssertEqual(PadSentence(.result, title).spoken, "Result: Strain 0.86 %")
    }

    @MainActor func testUndoIsNamedOnceFromEitherKindOfName() {
        XCTAssertEqual(PadWording.title("Undo", nil), "Undo")
        XCTAssertEqual(PadWording.title("Undo", ""), "Undo")
        XCTAssertEqual(PadWording.title("Undo", "Undo"), "Undo")
        XCTAssertEqual(PadWording.title("Undo", "Move FFT Box"), "Undo Move FFT Box")
        XCTAssertEqual(PadWording.title("Undo", "Undo Move FFT Box"), "Undo Move FFT Box")
        XCTAssertEqual(PadWording.title("Undo", "Undoing Box"), "Undo Undoing Box")
        XCTAssertEqual(PadWording.title("Redo", "Undone Box"), "Redo Undone Box")
    }

    @MainActor func testALongNameLeavesTheButtonsTheirRoom() {
        XCTAssertEqual(PadTopRow.nameWidth(window: 1376), 230)
        XCTAssertEqual(PadTopRow.nameWidth(window: 507), 187)
        XCTAssertEqual(PadTopRow.nameWidth(window: 507, windowControls: 60), 127)
        XCTAssertEqual(PadTopRow.nameWidth(window: 375), 60)
    }

    @MainActor func testAHundredPercentIsSaidOnlyWhenTheWorkIsDone() {
        XCTAssertEqual(PadSentence.percent(0.9999), 99)
        XCTAssertEqual(PadSentence.percent(1), 100)
        XCTAssertEqual(PadSentence.percent(-1), 0)
        XCTAssertEqual(PadSentence.percent(.nan), 0)
    }

    // MARK: The top row

    @MainActor func testTheStepsFoldByMeasuredWidth() {
        // Electron Microscopy Studio's three steps stand on every full screen.
        XCTAssertTrue(PadTopRow.showsSteps(window: 834, steps: 290, name: 190))
        // The five steps of 4DSTEM Studio need about 1050 points.
        XCTAssertTrue(PadTopRow.showsSteps(window: 1100, steps: 560, name: 170))
        XCTAssertFalse(PadTopRow.showsSteps(window: 834, steps: 560, name: 170))
        // A long name does not fold them: it is shortened.
        XCTAssertTrue(PadTopRow.showsSteps(window: 1210, steps: 560, name: 900))
        // The window's own buttons take room too.
        XCTAssertFalse(PadTopRow.showsSteps(window: 840, steps: 290, name: 190, windowControls: 80))
        XCTAssertFalse(PadTopRow.showsSteps(window: 699, steps: 100, name: 100))
        XCTAssertFalse(PadTopRow.showsSteps(window: 1376, steps: 0, name: 100), "not measured yet")
    }

    /// A start page has nothing to set and no results: no window's line can be opened there, and Settings does nothing.
    @MainActor func testAStepWithoutSettingsPromisesNone() {
        for window in [CGSize(width: 375, height: 667), CGSize(width: 834, height: 1210), CGSize(width: 1376, height: 1032)] {
            let state = PadFrameState(), start = PadSituation(window: window, hasResults: false, hasSettings: false)
            XCTAssertFalse(start.canOpenTray)
            XCTAssertFalse(state.showsSettings(in: start))
            state.pressSettings(in: start)
            state.toggleTray(in: start)
            XCTAssertFalse(state.showsTray(in: start))
            XCTAssertFalse(state.showsTray(in: PadSituation(window: window, hasResults: true)), "nothing opens by itself with the file")
            // With results the tray opens, and has no tabs to choose from.
            let results = PadSituation(window: window, hasResults: true, hasSettings: false)
            state.toggleTray(in: results)
            XCTAssertTrue(state.showsTray(in: results))
            XCTAssertFalse(results.hasTabs)
            state.show(.settings)
            XCTAssertEqual(state.tab(in: results), .results)
        }
    }

    @MainActor func testRedoLeavesTheNarrowTopRow() {
        XCTAssertTrue(PadTopRow.showsRedo(window: 700, canRedo: false, stepsAreMenu: true))
        XCTAssertFalse(PadTopRow.showsRedo(window: 699, canRedo: false, stepsAreMenu: true))
        XCTAssertTrue(PadTopRow.showsRedo(window: 699, canRedo: true, stepsAreMenu: true))
        // The step's name has what the buttons leave: three of them under 440 pt, five above.
        XCTAssertEqual(PadTopRow.menuWidth(window: 375), 150)
        XCTAssertEqual(PadTopRow.menuWidth(window: 439), 0.4 * 439)
        XCTAssertEqual(PadTopRow.menuWidth(window: 440), 120)
        XCTAssertEqual(PadTopRow.menuWidth(window: 699), 0.4 * 699)
        // Under 440 pt it is in the steps' menu, with the library, and only a window without that menu keeps both in the row.
        XCTAssertFalse(PadTopRow.menuHasCommands(window: 440, stepsAreMenu: true))
        XCTAssertTrue(PadTopRow.menuHasCommands(window: 439, stepsAreMenu: true))
        XCTAssertFalse(PadTopRow.showsRedo(window: 439, canRedo: true, stepsAreMenu: true))
        XCTAssertFalse(PadTopRow.menuHasCommands(window: 375, stepsAreMenu: false))
        XCTAssertTrue(PadTopRow.showsRedo(window: 375, canRedo: true, stepsAreMenu: false))
    }
}

private extension PadFrameState {
    func windowChanged(from old: CGSize, to new: CGSize, hasResults: Bool) {
        situationChanged(from: PadSituation(window: old, hasResults: hasResults), to: PadSituation(window: new, hasResults: hasResults))
    }
}
