//
//  PadFrameLayoutTests.swift
//  The iPad frame at the windows it meets: full screen in both orientations, split view, a small window. Rectangles, no screen.
//

import CoreGraphics
import XCTest
@testable import ShellPad

nonisolated final class PadFrameLayoutTests: XCTestCase {
    /// Full screen and shared windows of the 13, 11 and 8.3 inch iPads, and windows of iPadOS 26 at sizes in between.
    static let windows: [CGSize] = [
        CGSize(width: 1376, height: 1032), CGSize(width: 1032, height: 1376), CGSize(width: 1210, height: 834), CGSize(width: 834, height: 1210),
        CGSize(width: 1133, height: 744), CGSize(width: 744, height: 1133), CGSize(width: 683, height: 1032), CGSize(width: 507, height: 1032),
        CGSize(width: 375, height: 1032), CGSize(width: 1000, height: 700), CGSize(width: 999, height: 700), CGSize(width: 700, height: 600),
        CGSize(width: 699, height: 600), CGSize(width: 600, height: 500),
    ]

    private func input(_ window: CGSize, _ change: (inout PadFrameLayout.Input) -> Void = { _ in }) -> PadFrameLayout.Input {
        var input = PadFrameLayout.Input(window: window)
        input.safeArea = PadInsets(top: 78, bottom: 20)
        input.toolCount = 5
        change(&input)
        return input
    }

    /// Every combination a person can reach at every window.
    private func everyInput() -> [PadFrameLayout.Input] {
        Self.windows.flatMap { window in
            [false, true].flatMap { tray in
                [false, true].flatMap { panel in
                    [false, true].flatMap { key in
                        [0, 2, 7].flatMap { tools in
                            [PadMetrics.lineHeight, 132].map { line in
                                input(window) {
                                    $0.isTrayOpen = tray; $0.isSettingsPanelOpen = panel; $0.hasKey = key; $0.toolCount = tools
                                    $0.lineHeight = line; $0.restingLineHeight = line
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: What must hold everywhere

    func testNoPartCoversAnotherAndAllStayInTheSafeArea() {
        for input in everyInput() {
            let layout = PadFrameLayout(input)
            let parts = [("strip", layout.strip), ("tray", layout.tray), ("settings", layout.settings), ("free", layout.free), ("key", layout.key)]
                .compactMap { name, rect in rect.map { (name, $0) } }
            let safe = CGRect(x: 0, y: 78, width: input.window.width, height: input.window.height - 78 - 20)
            for (index, (name, rect)) in parts.enumerated() {
                XCTAssertTrue(safe.holds(rect), "\(name) \(rect) leaves the safe area of \(input)")
                for (other, second) in parts[(index + 1)...] {
                    let shared = rect.intersection(second)
                    XCTAssertTrue(shared.isNull || shared.width < 0.01 || shared.height < 0.01, "\(name) covers \(other): \(input)")
                }
            }
        }
    }

    func testThePictureAlwaysHasRoom() {
        for input in everyInput() {
            let free = PadFrameLayout(input).free
            XCTAssertGreaterThanOrEqual(free.width, 340, "\(input)")
            // Under a high line the open tray of the lowest window takes some of it.
            XCTAssertGreaterThanOrEqual(free.height, input.isTrayOpen && input.window.height <= 500 ? 46 : 100, "\(input)")
        }
    }

    // MARK: Settings

    func testSettingsAreAPanelOnlyInAWideWindowThatLiesDown() {
        XCTAssertEqual(PadSettingsPlacement(window: CGSize(width: 1376, height: 1032)), .panel)
        XCTAssertEqual(PadSettingsPlacement(window: CGSize(width: 1000, height: 700)), .panel)
        XCTAssertEqual(PadSettingsPlacement(window: CGSize(width: 999, height: 700)), .tray)
        // The 13 inch iPad held upright is wide enough, but a column would take a third of its picture.
        XCTAssertEqual(PadSettingsPlacement(window: CGSize(width: 1032, height: 1376)), .tray)
        XCTAssertEqual(PadSettingsPlacement(window: CGSize(width: 1100, height: 1100)), .tray)
    }

    func testThePanelStandsBesideThePictureAndGivesItsRoomBack() throws {
        let window = CGSize(width: 1376, height: 1032)
        let open = PadFrameLayout(input(window))
        XCTAssertEqual(try XCTUnwrap(open.settings), CGRect(x: 1376 - 16 - 320, y: 86, width: 320, height: 1032 - 20 - 86))
        XCTAssertEqual(open.free.maxX, 1376 - 16 - 320 - 16)
        let closed = PadFrameLayout(input(window) { $0.isSettingsPanelOpen = false })
        XCTAssertNil(closed.settings)
        XCTAssertEqual(closed.free.maxX, 1376 - 16)
    }

    func testInALowWindowThePanelMakesRoomForTheTray() {
        let low = CGSize(width: 1210, height: 834), high = CGSize(width: 1376, height: 1032)
        XCTAssertNil(PadFrameLayout(input(low) { $0.isTrayOpen = true }).settings)
        XCTAssertNotNil(PadFrameLayout(input(low)).settings)
        XCTAssertNotNil(PadFrameLayout(input(high) { $0.isTrayOpen = true }).settings)
    }

    func testTheSettingsAreWiderWithLargerTextAndNoColumnAtTheAccessibilitySizes() {
        for window in [CGSize(width: 1376, height: 1032), CGSize(width: 1000, height: 700)] {
            func layout(_ text: PadTextClass) -> PadFrameLayout { PadFrameLayout(input(window) { $0.text = text }) }
            XCTAssertEqual(layout(.standard).settings?.width, 320)
            XCTAssertEqual(layout(.large).settings?.width, 392)
            XCTAssertEqual(layout(.large).free.maxX, window.width - 392 - 32)
            XCTAssertNil(layout(.accessibility).settings)
            XCTAssertEqual(layout(.accessibility).settingsPlacement, .tray)
            XCTAssertTrue(PadSituation(window: window, hasResults: true, text: .accessibility).hasTabs)
            XCTAssertTrue(PadSituation(window: window, hasResults: false, text: .accessibility).canOpenTray)
        }
    }

    // MARK: The line and the tray

    func testTheTrayIsAsHighAsItsContentUpToItsShareOfTheWindow() {
        let wide = CGSize(width: 1210, height: 834), upright = CGSize(width: 834, height: 1210)
        func height(_ window: CGSize, natural: CGFloat?) -> CGFloat {
            PadFrameLayout(input(window) { $0.isTrayOpen = true; $0.trayBodyHeight = natural.map { $0 - 60 } }).tray.height
        }
        XCTAssertEqual(height(wide, natural: 200), 200)
        XCTAssertEqual(height(wide, natural: 2000), 834 * 0.34, accuracy: 1e-9)
        XCTAssertEqual(height(wide, natural: nil), 834 * 0.34, accuracy: 1e-9)
        XCTAssertEqual(height(CGSize(width: 1376, height: 1032), natural: nil), 300)
        XCTAssertEqual(height(upright, natural: nil), 420)
        XCTAssertEqual(height(CGSize(width: 834, height: 1000), natural: nil), 400, accuracy: 1e-9)
        // Never lower than its own line.
        XCTAssertEqual(height(wide, natural: 10), 60)
    }

    func testTheLineGrowsWithTheTextAndTheTrayKeepsItsBody() {
        let layout = PadFrameLayout(input(CGSize(width: 1376, height: 1032)) { $0.lineHeight = 220; $0.isTrayOpen = true })
        XCTAssertEqual(layout.closedTrayHeight, 220)
        XCTAssertEqual(layout.openTrayHeight, 340)
        XCTAssertEqual(PadFrameLayout(input(CGSize(width: 1376, height: 1032)) { $0.lineHeight = 0 }).tray.height, 60)
    }

    /// Only opening or closing the tray moves the picture: no sentence, verb or run does, and no table that grows.
    func testNoWordsMoveThePicture() {
        for window in Self.windows {
            for tray in [false, true] {
                for tools in [0, 5] {
                    let resting = PadFrameLayout(input(window) { $0.isTrayOpen = tray; $0.toolCount = tools; $0.trayBodyHeight = 180 })
                    for line in stride(from: 40, through: 200, by: 7) as StrideThrough<CGFloat> {
                        let layout = PadFrameLayout(input(window) {
                            $0.isTrayOpen = tray; $0.toolCount = tools; $0.trayBodyHeight = 180; $0.lineHeight = line
                        })
                        XCTAssertEqual(layout.free, resting.free, "\(window), line \(line)")
                        // The line reaches up over the picture, and a row of tools goes with it. A column stands beside it where a panel does.
                        XCTAssertGreaterThanOrEqual(layout.tray.height, line)
                        XCTAssertLessThanOrEqual(layout.glassBottom, layout.tray.minY - 12 + 1e-9)
                        XCTAssertLessThanOrEqual(layout.glassBottom, layout.free.maxY)
                        if let strip = layout.strip {
                            XCTAssertFalse(strip.insetBy(dx: -11, dy: -11).intersects(layout.tray), "\(window), line \(line)")
                            if layout.toolAxis == .column, let rest = resting.strip, rest.maxY <= layout.tray.minY - 12 { XCTAssertEqual(strip, rest) }
                        }
                        if let strip = layout.strip, layout.toolAxis == .row { XCTAssertEqual(strip.maxY, layout.tray.minY - 12, accuracy: 1e-9) }
                    }
                }
            }
        }
    }

    func testTheRestingLineIsFixedForAWindowsWidthAndGrowsWithLargerText() {
        func line(_ width: CGFloat, _ text: PadTextClass = .standard, words: CGFloat = 43, verb: CGFloat? = nil) -> CGFloat {
            PadTrayHeights.restingLine(width: width, text: text, words: words, verb: verb)
        }
        XCTAssertEqual([1376, 700, 699, 440, 439, 375].map { line($0) }, [60, 60, 76, 76, 92, 92])
        XCTAssertEqual(line(375, verb: 44), 140)
        // Two rows of words at a larger size, never less than at the standard one.
        XCTAssertEqual([1376, 507, 375].map { line($0, .large, words: 66) }, [82, 82, 92])
        XCTAssertEqual(line(375, .large, words: 50, verb: 48), 140)
        XCTAssertEqual(line(375, .large, words: 66, verb: 54), 152)
        // The headline alone at the accessibility sizes, in every window.
        XCTAssertEqual([1376, 375].map { line($0, .accessibility, words: 48) }, [76, 76])
        XCTAssertEqual(line(1376, .accessibility, words: 34, verb: 54), 130)
        let layout = PadFrameLayout(input(CGSize(width: 375, height: 1032)) { $0.restingLineHeight = 119 })
        XCTAssertEqual(layout.free.maxY, PadFrameLayout(input(CGSize(width: 375, height: 1032))).free.maxY - 59, accuracy: 1e-9)
    }

    /// The verb of a very narrow window goes when its result is there: only the line gets lower, and nothing over it moves.
    func testALineWithoutItsVerbLeavesTheToolsAndAnOpenTrayWhereTheyAre() {
        // Closed, open with all it may have, and open with a short table.
        for (tray, body) in [(false, nil), (true, nil), (true, 200)] as [(Bool, CGFloat?)] {
            func layout(line: CGFloat) -> PadFrameLayout {
                PadFrameLayout(input(CGSize(width: 375, height: 1032)) {
                    $0.restingLineHeight = 140; $0.lineHeight = line; $0.isTrayOpen = tray; $0.trayBodyHeight = body
                })
            }
            let before = layout(line: 140), after = layout(line: 92)
            XCTAssertEqual(after.free, before.free)
            XCTAssertEqual(after.strip, before.strip)
            XCTAssertEqual(after.glassBottom, before.glassBottom)
            XCTAssertEqual(after.tray.height, tray ? before.tray.height : 92)
            XCTAssertEqual(after.lineHeight, tray ? 140 : 92)
            XCTAssertEqual(after.closedTrayHeight, 92)
            // Under a finger it grows on the way, so nothing jumps when that lifts.
            XCTAssertEqual([92, 100, 140, 300].map { after.lineHeight(inTray: $0) }, [92, 100, 140, 140])
        }
    }

    func testTheTrayMayTakeMoreOfTheWindowAtTheAccessibilitySizes() {
        for window in [CGSize(width: 834, height: 1210), CGSize(width: 1376, height: 1032)] {
            let layout = PadFrameLayout(input(window) { $0.isTrayOpen = true; $0.text = .accessibility })
            XCTAssertEqual(layout.tray.height, window.height * 0.55, accuracy: 1e-9)
        }
    }

    private func moment(_ step: String = "Measure", _ document: String = "a", width: CGFloat = 800, textSize: Int = 3,
                        isOpen: Bool = true) -> PadTrayHeights.Moment {
        PadTrayHeights.Moment(step: step, document: document, width: width, textSize: textSize, isOpen: isOpen)
    }

    func testAnOpenTrayKeepsTheHeightItOpenedWith() {
        var heights = PadTrayHeights()
        func body() -> CGFloat? { heights.body(tab: .results, results: .fitting, tabs: 0) }
        XCTAssertNil(body(), "not measured yet: all it may have")
        heights.measure(150, of: .results, at: moment())
        XCTAssertEqual(body(), 166)
        // The table grows, and scrolls.
        heights.measure(400, of: .results, at: moment())
        XCTAssertEqual(body(), 166)
        // Closed and opened again, it is as high as the table is now.
        heights.trayClosed()
        heights.measure(400, of: .results, at: moment())
        XCTAssertEqual(body(), 416)
        // So it is in another step, at another width and in another text size.
        for (index, other) in [moment("FFT"), moment(width: 700), moment(textSize: 9), moment("Measure", "b")].enumerated() {
            heights.measure(200 + CGFloat(index), of: .results, at: other)
            XCTAssertEqual(body(), 216 + CGFloat(index))
        }
        // The tray's two tabs stand over it.
        XCTAssertEqual(heights.body(tab: .results, results: .fitting, tabs: 56), 219 + 56)
        // An empty table opens with room for two rows, and a plot takes all there is.
        heights.trayClosed()
        heights.measure(0, of: .results, at: moment())
        XCTAssertEqual(body(), 104)
        XCTAssertNil(heights.body(tab: .results, results: .filling, tabs: 0))
    }

    func testTheLineGrowsWithItsWordsAndShrinksOnlyInAnotherStepOrWithoutItsVerb() {
        var heights = PadTrayHeights()
        for (measured, line) in [(60, 60), (82, 82), (60, 82), (70, 82)] as [(CGFloat, CGFloat)] {
            heights.measure(line: measured, hasVerb: true, at: moment())
            XCTAssertEqual(heights.line, line)
        }
        // Without its verb it is as high as its words, and again with it.
        XCTAssertEqual(heights.lineHasVerb, true)
        heights.measure(line: 64, hasVerb: false, at: moment())
        XCTAssertEqual(heights.line, 64)
        XCTAssertEqual(heights.lineHasVerb, false)
        heights.measure(line: 82, hasVerb: true, at: moment())
        // Opening the tray is the same moment; another step begins again, also at the same height as before.
        heights.measure(line: 82, hasVerb: true, at: moment(isOpen: false))
        heights.measure(line: 70, hasVerb: true, at: moment("FFT"))
        XCTAssertEqual(heights.line, 70)
        heights.measure(line: 60, hasVerb: true, at: moment("FFT", isOpen: false))
        XCTAssertEqual(heights.line, 70)
        heights.measure(line: 60, hasVerb: true, at: moment("FFT", width: 700))
        XCTAssertEqual(heights.line, 60)
    }

    /// A quarter of an 11 and of an 8.3 inch iPad: the settings are only in the tray there, so its tabs and a row or two come before the tools
    /// and the picture's size.
    func testTheOpenTrayCanBeUsedInALowWindow() {
        for window in [CGSize(width: 605, height: 417), CGSize(width: 566, height: 372), CGSize(width: 600, height: 500), CGSize(width: 688, height: 516)] {
            for hasKey in [false, true] {
                for body in [nil, 160, 500] as [CGFloat?] {
                    let open = PadFrameLayout(input(window) { $0.isTrayOpen = true; $0.hasKey = hasKey; $0.trayBodyHeight = body })
                    XCTAssertGreaterThanOrEqual(open.tray.height - 60, 160 - 1e-6, "\(window), key \(hasKey)")
                    XCTAssertGreaterThanOrEqual(open.free.minY, 86)
                    XCTAssertLessThanOrEqual(open.free.maxY, max(open.free.minY, open.tray.minY - 12) + 1e-6)
                    XCTAssertLessThanOrEqual(open.free.minY, open.tray.minY)
                    if window.height > 400 { XCTAssertGreaterThanOrEqual(open.free.height, 35, "\(window), key \(hasKey)") }
                    // Closed, everything is back.
                    XCTAssertNotNil(PadFrameLayout(input(window) { $0.hasKey = hasKey }).strip)
                }
            }
        }
        // A window with room for all keeps its tools.
        XCTAssertNotNil(PadFrameLayout(input(CGSize(width: 507, height: 1032)) { $0.isTrayOpen = true; $0.hasKey = true }).strip)
    }

    func testTheClosedLineKnowsTheOpenHeight() {
        for window in Self.windows {
            let closed = PadFrameLayout(input(window)), open = PadFrameLayout(input(window) { $0.isTrayOpen = true })
            XCTAssertEqual(closed.openTrayHeight, open.tray.height, "\(window)")
            XCTAssertEqual(open.closedTrayHeight, closed.tray.height, "\(window)")
        }
    }

    // MARK: Tools

    func testToolsAreAColumnFrom700PointsAndARowBelow() throws {
        let column = PadFrameLayout(input(CGSize(width: 700, height: 900)))
        XCTAssertEqual(column.toolAxis, .column)
        XCTAssertEqual(try XCTUnwrap(column.strip).size, CGSize(width: 74, height: 5 * 58 + 4 * 2 + 10))
        let row = PadFrameLayout(input(CGSize(width: 699, height: 900)))
        XCTAssertEqual(row.toolAxis, .row)
        XCTAssertEqual(try XCTUnwrap(row.strip), CGRect(x: 12, y: row.tray.minY - 12 - 62, width: 5 * 64 + 4 * 2 + 10, height: 62))
        // More tools than the row is wide: it scrolls.
        XCTAssertEqual(try XCTUnwrap(PadFrameLayout(input(CGSize(width: 375, height: 900)) { $0.toolCount = 7 }).strip).width, 351)
    }

    func testTheZoomButtonsShareANarrowWindowsToolRowWhereBothFit() throws {
        let buttons = CGSize(width: 148, height: 44)
        for (width, tools, isShared) in [(699, 5, true), (507, 4, true), (507, 5, false), (375, 2, true), (375, 3, false), (507, 0, false), (700, 2, false)]
            as [(CGFloat, Int, Bool)] {
            let layout = PadFrameLayout(input(CGSize(width: width, height: 1032)) { $0.toolCount = tools; $0.zoomButtons = buttons })
            XCTAssertEqual(layout.zoomButtons != nil, isShared, "\(width), \(tools) tools")
            guard let place = layout.zoomButtons else { continue }
            let strip = try XCTUnwrap(layout.strip)
            XCTAssertEqual(place.size, buttons)
            XCTAssertEqual(place.maxX, width - 12)
            XCTAssertEqual(place.midY, strip.midY)
            XCTAssertGreaterThanOrEqual(place.minX, strip.maxX + 8)
            // A longer sentence takes both up, and no picture has them then.
            let grown = PadFrameLayout(input(CGSize(width: width, height: 1032)) { $0.toolCount = tools; $0.zoomButtons = buttons; $0.lineHeight = 160 })
            XCTAssertEqual(grown.zoomButtons?.midY, grown.strip?.midY)
            let picture = PadPicture(id: "a", name: "A", size: CGSize(width: 100, height: 100))
            XCTAssertEqual(PadPictureLayout.arrange([picture], buttons: buttons, in: grown).zoomButtons, grown.zoomButtons)
        }
        // To the point: four tools are 272 pt, the gap 8, the buttons 148.
        for (width, isShared) in [(452, true), (451, false)] as [(CGFloat, Bool)] {
            let layout = PadFrameLayout(input(CGSize(width: width, height: 1032)) { $0.toolCount = 4; $0.zoomButtons = buttons })
            XCTAssertEqual(layout.zoomButtons != nil, isShared, "\(width)")
        }
        // Without a picture there are none.
        XCTAssertNil(PadFrameLayout(input(CGSize(width: 507, height: 1032)) { $0.toolCount = 2 }).zoomButtons)
    }

    /// An open tray in the lowest windows leaves the pictures less than a button's height: the buttons go, and none lies on the tray.
    func testZoomButtonsWithoutRoomAreNotShown() {
        let buttons = CGSize(width: 148, height: 44), picture = PadPicture(id: "a", name: "A", size: CGSize(width: 100, height: 100))
        var hidden = 0
        for height in stride(from: 320 as CGFloat, through: 1000, by: 20) {
            // As the step opened, and grown by a doubt of one row or more.
            for (width, line, grown) in [(320, 60, 0), (320, 140, 0), (375, 76, 40), (605, 76, 40), (605, 76, 80), (688, 130, 86), (417, 130, 126)]
                as [(CGFloat, CGFloat, CGFloat)] {
                let layout = PadFrameLayout(input(CGSize(width: width, height: height)) {
                    $0.toolCount = 4; $0.zoomButtons = buttons; $0.isTrayOpen = true; $0.text = .accessibility
                    $0.restingLineHeight = line; $0.lineHeight = line + grown
                })
                let place = PadPictureLayout.arrange([picture], buttons: buttons, in: layout).zoomButtons
                let arrangement = PadPictureLayout.arrange([picture], buttons: buttons, in: layout), area = layout.free.cut(at: layout.glassBottom)
                XCTAssertEqual(arrangement.notice(in: layout, hasButtons: false), area)
                guard layout.hasRoomForZoomButtons else {
                    XCTAssertEqual(arrangement.notice(in: layout), area, "a notice has the room of buttons that are not there")
                    hidden += 1
                    continue
                }
                XCTAssertTrue(arrangement.notice(in: layout).isApart(from: place))
                XCTAssertTrue(place.isApart(from: layout.tray), "\(width) x \(height), \(line) + \(grown)")
                if let strip = layout.strip { XCTAssertTrue(place.isApart(from: strip), "\(width) x \(height), \(line) + \(grown)") }
            }
        }
        XCTAssertGreaterThan(hidden, 0)
        XCTAssertTrue(PadFrameLayout(input(CGSize(width: 375, height: 667)) { $0.isTrayOpen = true }).hasRoomForZoomButtons)
    }

    func testAPlotUnderLargeWordsKeepsItsLeastHeight() {
        func layout(tabs: CGFloat, height: CGFloat = 1000) -> PadFrameLayout {
            PadFrameLayout(input(CGSize(width: 375, height: height)) { $0.isTrayOpen = true; $0.text = .accessibility; $0.lineHeight = 76; $0.tabsHeight = tabs })
        }
        XCTAssertEqual(layout(tabs: 56).plotHeight, layout(tabs: 56).openTrayHeight - 76 - 56 - 16, accuracy: 1e-9)
        XCTAssertEqual(layout(tabs: 0).plotHeight - layout(tabs: 56).plotHeight, 56, accuracy: 1e-9)
        // Tabs in the text size of the moment: the tray grows with them where it is at its least height.
        XCTAssertEqual(PadTrayHeights.largeTabs(row: 36), 60)
        XCTAssertEqual(PadTrayHeights.largeTabs(row: 70), 72)
        XCTAssertGreaterThanOrEqual(layout(tabs: 72, height: 500).plotHeight, 160 - 56 - 16)
        let least = [56, 72].map { tabs in layout(tabs: tabs, height: 440).plotHeight }
        XCTAssertEqual(least[0], least[1], "the larger tabs take nothing from the least height")
        XCTAssertEqual(PadTrayHeights.plot(in: 400, under: 100), 300)
        XCTAssertEqual(PadTrayHeights.plot(in: 114, under: 110), 140)
        XCTAssertEqual(PadTrayHeights.plot(in: 114, under: 0), 114)
    }

    func testWithoutToolsThePictureTakesTheirPlace() {
        let layout = PadFrameLayout(input(CGSize(width: 834, height: 1210)) { $0.toolCount = 0 })
        XCTAssertNil(layout.strip)
        XCTAssertEqual(layout.free.minX, 16)
    }

    func testAStripTooHighForTheWindowIsAsHighAsTheRoom() throws {
        let layout = PadFrameLayout(input(CGSize(width: 900, height: 500)) { $0.toolCount = 7 })
        XCTAssertEqual(try XCTUnwrap(layout.strip).height, layout.tray.minY - 12 - 86, accuracy: 1e-9)
    }

    // MARK: The keyboard

    func testSettingsInTheTrayRiseAboveTheKeyboardAndThePictureKeepsItsSize() {
        // In the low window the tray gets lower to stay above the keyboard; the picture must not grow for it.
        for window in [CGSize(width: 834, height: 1210), CGSize(width: 834, height: 700)] {
            let resting = PadFrameLayout(input(window) { $0.isTrayOpen = true; $0.trayShowsSettings = true })
            let typing = PadFrameLayout(input(window) { $0.isTrayOpen = true; $0.trayShowsSettings = true; $0.keyboard = 400 })
            XCTAssertEqual(typing.tray.maxY, window.height - 400 - 16)
            XCTAssertGreaterThanOrEqual(typing.tray.minY, 78)
            XCTAssertEqual(typing.free, resting.free)
            XCTAssertEqual(typing.strip, resting.strip)
            // Results have no fields: a keyboard does not move them.
            XCTAssertEqual(PadFrameLayout(input(window) { $0.isTrayOpen = true; $0.keyboard = 400 }).tray, resting.tray)
        }
    }

    /// Typing counts more than the picture: the tray keeps its height above the keyboard, over the picture.
    func testATrayAboveTheKeyboardIsAsHighAsWithoutIt() {
        let layout = PadFrameLayout(input(CGSize(width: 834, height: 1000)) { $0.isTrayOpen = true; $0.trayShowsSettings = true; $0.keyboard = 400 })
        XCTAssertEqual(layout.tray, CGRect(x: 16, y: 184, width: 802, height: 400))
    }

    /// Set Scale in landscape: the length is typed in the panel, and the button that uses it stands on the line.
    func testALineWithAVerbRisesAboveTheKeyboardAndNothingElseMoves() {
        for window in Self.windows {
            for isTrayOpen in [false, true] {
                let resting = PadFrameLayout(input(window) { $0.isTrayOpen = isTrayOpen; $0.hasVerb = true })
                let typing = PadFrameLayout(input(window) { $0.isTrayOpen = isTrayOpen; $0.hasVerb = true; $0.keyboard = window.height * 0.45 })
                let margin: CGFloat = window.width < 700 ? 12 : 16
                XCTAssertFalse(resting.isRaised)
                XCTAssertTrue(typing.isRaised)
                XCTAssertEqual(typing.tray.maxY, window.height * 0.55 - margin, accuracy: 1e-9, "\(window)")
                XCTAssertGreaterThanOrEqual(typing.tray.minY, 86, "\(window)")
                XCTAssertGreaterThanOrEqual(typing.tray.height, typing.lineHeight, "\(window)")
                XCTAssertEqual(typing.tray.minX, resting.tray.minX)
                XCTAssertEqual(typing.tray.width, resting.tray.width)
                XCTAssertEqual(typing.free, resting.free)
                XCTAssertEqual(typing.glassBottom, resting.glassBottom)
                XCTAssertEqual(typing.strip, resting.strip)
                XCTAssertEqual(typing.zoomButtons, resting.zoomButtons)
                if let panel = typing.settings { XCTAssertFalse(typing.tray.intersects(panel), "\(window)") }
            }
        }
    }

    func testALineWithoutAVerbStaysUnderTheKeyboard() {
        for window in Self.windows {
            let layout = PadFrameLayout(input(window) { $0.keyboard = 400 })
            XCTAssertEqual(layout.tray, PadFrameLayout(input(window)).tray)
            XCTAssertFalse(layout.isRaised)
        }
    }

    /// A keyboard that leaves less than the line's height pushes it to the top row and no further.
    func testARaisedLineNeverLeavesTheWindow() {
        for window in Self.windows + [CGSize(width: 1000, height: 420), CGSize(width: 375, height: 420), .zero] {
            for keyboard in [1, 60, 300, 420, 2000] as [CGFloat] {
                for line in [60, 140, 300] as [CGFloat] {
                    for isTrayOpen in [false, true] {
                        let layout = PadFrameLayout(input(window) {
                            $0.keyboard = keyboard; $0.hasVerb = true; $0.lineHeight = line; $0.restingLineHeight = line; $0.isTrayOpen = isTrayOpen
                        })
                        let resting = PadFrameLayout(input(window) {
                            $0.hasVerb = true; $0.lineHeight = line; $0.restingLineHeight = line; $0.isTrayOpen = isTrayOpen
                        })
                        XCTAssertLessThanOrEqual(layout.tray.maxY, resting.tray.maxY)
                        XCTAssertGreaterThanOrEqual(layout.tray.minY, min(86, resting.tray.minY) - 1e-9, "\(window) \(keyboard) \(line)")
                        XCTAssertEqual(layout.free, resting.free)
                    }
                }
            }
        }
    }

    func testTheToolColumnGivesWayToAGrownLineAndNoFurther() throws {
        let window = CGSize(width: 999, height: 700)
        let resting = try XCTUnwrap(PadFrameLayout(input(window)).strip)
        for line in [200, 300, 420] as [CGFloat] {
            let layout = PadFrameLayout(input(window) { $0.lineHeight = line }), strip = try XCTUnwrap(layout.strip)
            XCTAssertEqual(strip.maxY, layout.tray.minY - 12, accuracy: 1e-9)
            XCTAssertEqual(strip.height, min(resting.height, layout.tray.minY - 12 - 86), accuracy: 1e-9)
        }
    }

    /// The tools have their place over the closed line. The first profile opens the tray, and the hand finds the next tool where it was.
    func testTheToolColumnStandsStillWhenTheTrayOpens() throws {
        for window in Self.windows where window.width >= 700 {
            for tools in [1, 5, 7] {
                for hasVerb in [false, true] {
                    let closed = PadFrameLayout(input(window) { $0.toolCount = tools; $0.hasVerb = hasVerb })
                    let open = PadFrameLayout(input(window) { $0.toolCount = tools; $0.hasVerb = hasVerb; $0.isTrayOpen = true })
                    let before = try XCTUnwrap(closed.strip), after = try XCTUnwrap(open.strip)
                    if open.settingsPlacement == .panel {
                        XCTAssertEqual(after, before, "\(window): the tray stands beside the tools")
                    } else if before.maxY <= open.tray.minY - 12 {
                        XCTAssertEqual(after, before, "\(window): they fit where they are")
                    } else {
                        XCTAssertEqual(after.maxY, open.tray.minY - 12, accuracy: 1e-9, "\(window): no further than needed")
                    }
                    XCTAssertFalse(after.intersects(open.tray))
                }
            }
        }
    }

    func testTheSettingsPanelEndsAboveTheKeyboard() {
        let layout = PadFrameLayout(input(CGSize(width: 1376, height: 1032)) { $0.keyboard = 420 })
        XCTAssertEqual(layout.settings?.maxY, 1032 - 420 - 16)
    }

    // MARK: The key

    func testTheColourKeyStandsAboveTheMapNotOnIt() throws {
        let layout = PadFrameLayout(input(CGSize(width: 834, height: 1210)) { $0.hasKey = true })
        let key = try XCTUnwrap(layout.key)
        XCTAssertEqual(key.maxY, layout.free.minY)
        XCTAssertEqual(key.height, 44)
        let slot = PadPictureLayout.slots([PadPicture(id: "map", name: "Map", size: CGSize(width: 75, height: 55))], in: layout)[0]
        XCTAssertEqual(slot.cell.minY, key.maxY, "a zoomed map ends under its key")
        for zoom in [0.5, 1, 1.4, 2, 30] {
            let visible = slot.visible(zoom: max(1, zoom)), place = PadPictureLayout.key(above: slot, zoom: zoom, in: layout)
            XCTAssertEqual(place.maxY, visible.minY, accuracy: 1e-9)
            XCTAssertEqual(place.maxX, visible.maxX, accuracy: 1e-9)
            XCTAssertGreaterThanOrEqual(place.minY, key.minY - 1e-9)
        }
    }
}
