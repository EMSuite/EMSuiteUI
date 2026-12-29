//
//  PadPictureLayoutTests.swift
//  One picture and two linked ones: whole, undistorted, in the free area, and as large as the window lets them be.
//

import CoreGraphics
import XCTest
@testable import ShellPad

nonisolated final class PadPictureLayoutTests: XCTestCase {
    private let image = PadPicture(id: "image", name: "Image", size: CGSize(width: 2048, height: 2048))
    private let map = PadPicture(id: "map", name: "Map", size: CGSize(width: 75, height: 55))
    private let pattern = PadPicture(id: "pattern", name: "Pattern", size: CGSize(width: 60, height: 60))
    private let scan = PadPicture(id: "scan", name: "Virtual image", size: CGSize(width: 143, height: 62))
    private let mean = PadPicture(id: "mean", name: "Mean pattern", size: CGSize(width: 172, height: 172))
    private let strip = PadPicture(id: "strip", name: "Strain", size: CGSize(width: 200, height: 20))

    private func layout(_ window: CGSize, trayOpen: Bool = false, key: Bool = false, settings: Bool = false, line: CGFloat = 60,
                        tools: Int = 2) -> PadFrameLayout {
        var input = PadFrameLayout.Input(window: window)
        input.safeArea = PadInsets(top: 78, bottom: 20)
        input.toolCount = tools
        input.isTrayOpen = trayOpen
        input.hasKey = key
        input.isSettingsPanelOpen = settings
        input.lineHeight = line
        return PadFrameLayout(input)
    }

    // MARK: One

    func testOnePictureIsFittedWhereNoGlassIsAndMayFillTheWindow() {
        for window in PadFrameLayoutTests.windows {
            let layout = layout(window)
            let slot = PadPictureLayout.slots([image], in: layout)[0]
            XCTAssertEqual(slot.cell, CGRect(origin: .zero, size: window))
            XCTAssertEqual(slot.clear, layout.free)
            XCTAssertEqual(slot.fit.midX, layout.free.midX, accuracy: 1e-9)
            XCTAssertEqual(slot.fit.midY, layout.free.midY, accuracy: 1e-9)
            XCTAssertEqual(slot.fit.width, min(layout.free.width, layout.free.height), accuracy: 1e-9)
        }
    }

    func testTheCentredPaneCoversTheCellAboutThePicturesCentre() {
        for window in PadFrameLayoutTests.windows {
            for slot in PadPictureLayout.slots([image], in: layout(window)) + PadPictureLayout.slots([map, pattern], in: layout(window)) {
                let pane = slot.centredPane
                XCTAssertTrue(pane.holds(slot.cell))
                XCTAssertEqual(pane.midX, slot.fit.midX, accuracy: 1e-9)
                XCTAssertEqual(pane.midY, slot.fit.midY, accuracy: 1e-9)
            }
        }
    }

    func testTheSeenPartOfAZoomedPictureStaysOutOfTheGlass() {
        let layout = layout(CGSize(width: 1376, height: 1032))
        let slot = PadPictureLayout.slots([image], in: layout)[0]
        XCTAssertEqual(slot.visible(), slot.fit)
        XCTAssertEqual(slot.visible(zoom: 40), layout.free)
        // Pushed to the right by a tenth of its width, it ends where the free area ends.
        let moved = slot.visible(zoom: 1, offset: CGSize(width: 100, height: 0))
        XCTAssertEqual(moved.minX, slot.fit.minX + 100, accuracy: 1e-9)
        XCTAssertLessThanOrEqual(moved.maxX, layout.free.maxX)
        XCTAssertEqual(slot.visible(offset: CGSize(width: 9000, height: 0)).size, .zero)
    }

    // MARK: Two

    private var pairs: [[PadPicture]] {
        [[map, pattern], [scan, mean], [image, mean], [strip, mean], [mean, strip], [image, PadPicture(id: "tiny", name: "", size: CGSize(width: 16, height: 16))]]
    }

    func testTwoPicturesAreWholeInTheirCellsAndNeverOverlap() {
        for window in PadFrameLayoutTests.windows {
            for tray in [false, true] {
                for pair in pairs {
                    let layout = layout(window, trayOpen: tray)
                    let slots = PadPictureLayout.slots(pair, in: layout)
                    XCTAssertEqual(slots.map(\.id), pair.map(\.id))
                    let free = layout.free
                    for (slot, picture) in zip(slots, pair) {
                        XCTAssertTrue(free.holds(slot.cell), "\(picture.id) in \(window)")
                        XCTAssertTrue(slot.cell.holds(slot.fit), "\(picture.id) in \(window)")
                        XCTAssertGreaterThan(slot.fit.width, 0)
                        XCTAssertEqual(slot.fit.width / slot.fit.height, picture.size.width / picture.size.height, accuracy: 1e-6)
                    }
                    let shared = slots[0].cell.intersection(slots[1].cell)
                    XCTAssertTrue(shared.isNull || shared.isEmpty)
                }
            }
        }
    }

    func testAWideWindowPutsThemSideBySideAndATallOneAboveEachOther() {
        let wide = PadPictureLayout.slots([image, mean], in: layout(CGSize(width: 1376, height: 700)))
        XCTAssertEqual(wide[0].cell.minY, wide[1].cell.minY)
        XCTAssertLessThan(wide[0].cell.maxX, wide[1].cell.minX)
        let tall = PadPictureLayout.slots([image, mean], in: layout(CGSize(width: 834, height: 1210)))
        XCTAssertEqual(tall[0].cell.minX, tall[1].cell.minX)
        XCTAssertLessThan(tall[0].cell.maxY, tall[1].cell.minY)
    }

    func testAWideScanStandsAboveItsPatternEvenInAWideWindow() {
        // As in the design: 143 by 62 points over a square pattern on a 13 inch iPad lying down.
        let slots = PadPictureLayout.slots([scan, mean], in: layout(CGSize(width: 1376, height: 1032)))
        XCTAssertLessThan(slots[0].cell.maxY, slots[1].cell.minY)
        XCTAssertGreaterThan(slots[0].fit.width, 850)
    }

    func testTheSecondPictureIsNeverCoarserThanSixPointsAPixel() {
        for window in PadFrameLayoutTests.windows {
            let slots = PadPictureLayout.slots([map, pattern], in: layout(window))
            XCTAssertLessThanOrEqual(slots[1].fit.width, 360 + 1e-9)
        }
        // A tiny one is small, and the main picture gets the room it leaves.
        let tiny = PadPicture(id: "tiny", name: "", size: CGSize(width: 16, height: 16))
        let slots = PadPictureLayout.slots([image, tiny], in: layout(CGSize(width: 1376, height: 1032)))
        XCTAssertEqual(slots[1].fit.width, 96, accuracy: 1e-9)
        XCTAssertGreaterThan(slots[0].fit.width, 600)
    }

    func testTheMainPictureIsTheLargerOneOfTwoAlike() {
        for window in PadFrameLayoutTests.windows {
            let slots = PadPictureLayout.slots([image, mean], in: layout(window))
            XCTAssertGreaterThanOrEqual(slots[0].fit.width, slots[1].fit.width, "\(window)")
            // An equal is nearly as large.
            XCTAssertGreaterThanOrEqual(slots[1].fit.width, 0.8 * slots[0].fit.width, "\(window)")
        }
    }

    func testAPictureWithoutASizeTakesNoPlaceAndDoesNotCrash() {
        let none = PadPicture(id: "none", name: "", size: .zero)
        XCTAssertEqual(PadPictureLayout.slots([none], in: layout(CGSize(width: 834, height: 1210)))[0].fit.size, .zero)
        let slots = PadPictureLayout.slots([image, none], in: layout(CGSize(width: 834, height: 1210)))
        XCTAssertGreaterThan(slots[0].fit.width, 300)
        XCTAssertEqual(slots[1].fit.size, .zero)
        XCTAssertTrue(PadPictureLayout.slots([], in: layout(CGSize(width: 834, height: 1210))).isEmpty)
    }

    /// SwiftUI may lay a window out at no size at all, or at any on the way to its own: every place is a finite one, never less than nothing.
    @MainActor func testNoWindowHoweverSmallGivesAPlaceThatIsNone() {
        let none = PadPicture(id: "none", name: "", size: .zero), wide = PadPicture(id: "wide", name: "", size: CGSize(width: 1e6, height: 1))
        // The scene that crashed on the iPad: a map, its pattern and its scan.
        let disks = [PadPicture(id: "map", name: "", size: CGSize(width: 512, height: 512)), small, overview]
        let steps = [[image], [none], [field], [spectrum], [map, pattern], [flat, small], [field, small], [mean, overview], [mean, square], disks,
                     [field, small, overview], [none, small, overview], [wide, none, overview], [spectrum, map], [map, spectrum, overview]]
        func check(_ rect: CGRect, _ what: @autoclosure () -> String) {
            let isPlace = [rect.origin.x, rect.origin.y, rect.size.width, rect.size.height].allSatisfy(\.isFinite) && rect.size.width >= 0 && rect.size.height >= 0
            if !isPlace { XCTFail("\(rect): \(what())") }
        }
        let sides = [0, 1, 40, 100, 160, 240, 320, 700, 1000] as [CGFloat]
        for window in sides.flatMap({ width in sides.map { CGSize(width: width, height: $0) } }) {
            for (trayOpen, hasKey, settings, line) in [(false, false, false, 60), (true, false, false, 119), (false, true, true, 60), (true, true, false, 400)] as [(Bool, Bool, Bool, CGFloat)] {
                let layout = layout(window, trayOpen: trayOpen, key: hasKey, settings: settings, line: line)
                for part in [layout.free, layout.tray, layout.strip, layout.settings, layout.key].compactMap({ $0 }) { check(part, "a part in \(window)") }
                for step in steps {
                    for keyed in [step.first?.id, step.last?.id] {
                        let arrangement = PadPictureLayout.arrange(step, keyed: keyed, buttons: buttons, in: layout)
                        let what = "\(step.map(\.id)) in \(window), tray \(trayOpen), key \(hasKey), line \(line)"
                        check(arrangement.zoomButtons, what)
                        check(arrangement.notice(in: layout), what)
                        for slot in arrangement.slots {
                            for shown in [slot, slot.under(glassAt: layout.glassBottom)] {
                                for rect in [shown.cell, shown.clear, shown.fit, shown.centredPane, shown.visible(zoom: 0.25), shown.visible(zoom: 20)] { check(rect, "\(slot.id): \(what)") }
                                check(PadPictureLayout.key(above: shown, among: arrangement.slots, zoom: 3, in: layout), "key: \(what)")
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: An inset, a strip, a spectrum

    private var small: PadPicture { PadPicture(id: "small", name: "Here", size: CGSize(width: 128, height: 128), place: .inset) }
    private var overview: PadPicture { PadPicture(id: "overview", name: "Scan", size: CGSize(width: 200, height: 50), place: .strip) }
    private var spectrum: PadPicture { PadPicture(id: "spectrum", name: "Spectrum", size: .zero, kind: .spectrum) }

    private var field: PadPicture { PadPicture(id: "field", name: "Simulated", size: .zero, kind: .field) }
    private var flat: PadPicture { PadPicture(id: "flat", name: "Phase", size: CGSize(width: 200, height: 50)) }
    private var square: PadPicture { PadPicture(id: "square", name: "Scan", size: CGSize(width: 90, height: 90), place: .strip) }
    /// Minus, Fit, plus and Swap: 44 + 58 + 44, 8 between, 44.
    private let buttons = CGSize(width: 198, height: 44)

    /// The windows the frame has rules for, and lower ones.
    private var windows: [CGSize] {
        PadFrameLayoutTests.windows + [CGSize(width: 683, height: 500), CGSize(width: 1376, height: 520), CGSize(width: 1133, height: 744), CGSize(width: 375, height: 667)]
    }

    /// Whatever the step and the window, with and without a key, a strip and changed places: every picture is drawn, whole, in its cell and in
    /// the free area. Pictures lie beside each other; only an inset may lie on the main one, inside its corner, clear of the zoom buttons.
    @MainActor func testEveryArrangementShowsEveryPictureWhole() throws {
        let equal = map.at(.equal)
        let steps = [[mean, small], [flat, small], [scan, small], [field, small], [mean, overview], [flat, small, overview], [mean, small, overview],
                     [field, small, overview], [mean, equal, overview], [flat, equal, overview], [mean, square], [field, square],
                     [spectrum, map], [map, spectrum], [flat, spectrum], [spectrum, map, overview]]
        for window in windows {
            for (trayOpen, hasKey, isSwapped) in [(false, false, false), (true, false, false), (false, true, false), (true, true, false),
                                                  (false, true, true), (true, true, true), (false, false, true)] {
                for step in steps {
                    let layout = layout(window, trayOpen: trayOpen, key: hasKey, settings: !trayOpen && !isSwapped), state = PadFrameState()
                    if isSwapped { state.swap(step) }
                    let shown = state.ordered(step)
                    let arrangement = PadPictureLayout.arrange(shown, keyed: step[0].id, buttons: buttons, in: layout), slots = arrangement.slots
                    let what = "\(shown.map(\.id)) in \(window), tray \(trayOpen), key \(hasKey)"
                    let area = layout.key.map(layout.free.union) ?? layout.free
                    XCTAssertEqual(slots.map(\.id), shown.map(\.id), what)
                    for (slot, picture) in zip(slots, shown) {
                        XCTAssertTrue(area.holds(slot.cell), "\(picture.id): \(what)")
                        XCTAssertTrue(slot.cell.holds(slot.fit), "\(picture.id): \(what)")
                        XCTAssertGreaterThan(min(slot.fit.width, slot.fit.height), 15, "\(picture.id): \(what)")
                        if picture.kind == .image {
                            XCTAssertEqual(slot.fit.width / slot.fit.height, picture.size.width / picture.size.height, accuracy: 1e-6, what)
                        }
                    }
                    let zoom = arrangement.zoomButtons
                    for (index, slot) in slots.enumerated().dropFirst() {
                        for other in slots[..<index] where !slot.cell.isApart(from: other.cell) {
                            XCTAssertTrue([.inset, .strip].contains(shown[index].place) && other.id == slots[0].id, "\(slot.id) on \(other.id): \(what)")
                            XCTAssertTrue(other.fit.insetBy(dx: 9.99, dy: 0).holds(slot.fit) || slot.fit.minY == layout.free.minY && hasKey && isSwapped, "\(slot.id) sticks out: \(what)")
                            XCTAssertTrue(slot.fit.isApart(from: zoom), "buttons on \(slot.id): \(what)")
                            XCTAssertLessThanOrEqual(slot.fit.width, other.fit.width / 2, what)
                        }
                    }
                    // With a key and the open tray of a low window there may be no such place for 198 points of buttons: three pictures have three
                    // bars, and 375 points are too narrow for two.
                    let isCramped = layout.free.height < PadMetrics.zoomRowLeastArea && hasKey && (step.count == 3 || window.width < 400)
                    if !isCramped { checkBars(slots, clearOf: zoom, what) }
                    guard hasKey, step[0].kind == .image, let keyed = slots.first(where: { $0.id == step[0].id }) else { continue }
                    checkKey(over: keyed, among: slots, in: layout, what)
                    let key = PadPictureLayout.key(above: keyed, among: slots, in: layout), width = min(280, key.width)
                    if !slots.contains(where: { $0.kind == .spectrum }) {
                        XCTAssertTrue(CGRect(x: key.maxX - width, y: key.minY, width: width, height: 44).isApart(from: zoom), "buttons on the key: \(what)")
                    }
                }
            }
        }
    }

    /// A scale bar stands in the lower left corner of what can be seen of its picture, wherever a pinch has brought that.
    private func checkBars(_ slots: [PadPictureSlot], clearOf buttons: CGRect, zooms: [CGFloat] = [1, 1.1, 1.3, 1.7, 2.5, 6, 20], _ what: String) {
        for slot in slots where slot.kind != .spectrum {
            for zoom in zooms {
                let seen = slot.visible(zoom: zoom)
                let bar = CGRect(x: seen.minX, y: seen.maxY - 54, width: min(126, seen.width), height: 54)
                XCTAssertTrue(bar.isApart(from: buttons), "buttons on the bar of \(slot.id) at \(zoom): \(what)")
            }
        }
    }

    /// A key is as wide as its words and bar, which may be wider than its picture: no part of it lies on another one, at any zoom.
    private func checkKey(over keyed: PadPictureSlot, among slots: [PadPictureSlot], in layout: PadFrameLayout, _ what: String) {
        for zoom in [0.25, 1, 3, 20] as [CGFloat] {
            let place = PadPictureLayout.key(above: keyed, among: slots, zoom: zoom, in: layout), width = min(280, place.width)
            let words = CGRect(x: place.maxX - width, y: place.minY, width: width, height: place.height)
            // A pinch may end the key where its neighbour starts; only a phone-sized window leaves it less than it needs.
            if layout.window != CGSize(width: 375, height: 667) { XCTAssertGreaterThanOrEqual(place.width, 280 - 1e-6, "\(zoom): \(what)") }
            XCTAssertLessThanOrEqual(place.maxX, layout.free.maxX + 1e-6, what)
            XCTAssertGreaterThanOrEqual(place.minY, 78, what)
            for other in slots where other.id != keyed.id { XCTAssertTrue(words.isApart(from: other.fit), "key on \(other.id) at \(zoom): \(what)") }
        }
    }

    func testTheSmallPictureLiesInTheMainOnesCorner() {
        // A map that fills the area has it on it: 0.3 of the shorter side, 96 to 300 points.
        for window in [CGSize(width: 1376, height: 1032), CGSize(width: 1210, height: 834), CGSize(width: 2000, height: 1500)] {
            let layout = layout(window), slots = PadPictureLayout.slots([field, small], in: layout)
            XCTAssertEqual(slots[0].fit, layout.free)
            XCTAssertEqual(slots[1].fit.width, min(300, 0.3 * min(layout.free.width, layout.free.height)), accuracy: 1e-6)
            XCTAssertEqual(slots[1].fit.maxX, slots[0].fit.maxX - 10, accuracy: 1e-6)
            XCTAssertEqual(slots[1].fit.minY, slots[0].fit.minY + 10, accuracy: 1e-6)
        }
        let low = PadPictureLayout.slots([field, small], in: layout(CGSize(width: 900, height: 420)))
        XCTAssertEqual(low[1].fit.width, 96, accuracy: 1e-6)
        // In the lowest area it does not fit over the zoom buttons any more, and gets a part of its own.
        let lowest = PadPictureLayout.slots([mean, small], in: layout(CGSize(width: 900, height: 290)))
        XCTAssertGreaterThan(lowest[1].fit.height, 96)
        XCTAssertTrue(lowest[0].cell.isApart(from: lowest[1].cell))
        // A square one leaves room at its right, so nothing is covered.
        let beside = PadPictureLayout.slots([mean, small], in: layout(CGSize(width: 1210, height: 834)))
        XCTAssertTrue(beside[0].cell.isApart(from: beside[1].cell))
        XCTAssertEqual(beside[1].fit.minY, layout(CGSize(width: 1210, height: 834)).free.minY)
    }

    /// The bottom line has grown over the pictures: they stay, and the scale bars and the zoom buttons stand above it, clear of each other.
    func testUnderAGrownLineTheBarsAndTheButtonsMoveUpAndThePicturesStay() {
        let steps = [[image], [strip], [upright], [map, pattern], [mean, small], [flat, small], [field, small], [spectrum, map]]
        for window in windows {
            for (trayOpen, hasKey) in [(false, false), (true, false), (false, true), (true, true)] {
                for step in steps {
                    let resting = PadPictureLayout.arrange(step, buttons: buttons, in: layout(window, trayOpen: trayOpen, key: hasKey))
                    for line in [60, 82, 101, 119, 180, 320] as [CGFloat] {
                        let layout = layout(window, trayOpen: trayOpen, key: hasKey, line: line), what = "\(step.map(\.id)) in \(window), tray \(trayOpen), key \(hasKey), line \(line)"
                        let arrangement = PadPictureLayout.arrange(step, buttons: buttons, in: layout), place = arrangement.zoomButtons
                        XCTAssertEqual(arrangement.slots, resting.slots, what)
                        XCTAssertGreaterThanOrEqual(place.minY, layout.free.minY - 1e-6, what)
                        let room = layout.glassBottom - layout.free.minY
                        // Two rows of buttons high, there is a place beside any bar; a wall of words over a low picture leaves none.
                        guard room >= 110 else { continue }
                        XCTAssertLessThanOrEqual(place.maxY, layout.glassBottom + 1e-6, what)
                        let shown = arrangement.slots.map { $0.under(glassAt: layout.glassBottom) }
                        // A note on a wait or a fault keeps off the buttons and has the larger part of the area.
                        let notice = arrangement.notice(in: layout)
                        XCTAssertTrue(notice.isApart(from: place), what)
                        XCTAssertGreaterThanOrEqual(notice.height, (room - 44 - 24) / 2 - 1e-6, what)
                        for slot in shown where slot.clear.height > 0 { XCTAssertLessThanOrEqual(slot.visible(zoom: 3).maxY, layout.glassBottom + 1e-6, what) }
                        if step.count == 1 || room >= PadMetrics.zoomRowLeastArea { checkBars(shown.filter { $0.visible().height >= 54 }, clearOf: place, zooms: [1], what) }
                    }
                }
            }
        }
    }

    /// Under a grown line the buttons go up with it, keep off the colour key, and do not wander: a free place is taken only where it is near.
    func testUnderAGrownLineTheButtonsStayNearTheirPlace() {
        let steps = [[map, small, overview], [mean, small, overview], [flat, small, overview], [mean, overview], [flat, overview], [map, pattern],
                     [flat, small], [flat, flat.at(.equal)], [flat, spectrum], [map, spectrum]]
        for window in windows where window.height > 700 {
            for (trayOpen, hasKey) in [(false, false), (true, false), (false, true), (true, true)] {
                for step in steps {
                    let resting = PadPictureLayout.arrange(step, buttons: buttons, in: layout(window, trayOpen: trayOpen, key: hasKey)).zoomButtons
                    for grown in [1, 12, 20, 59, 100] as [CGFloat] {
                        let layout = layout(window, trayOpen: trayOpen, key: hasKey, line: 60 + grown)
                        guard layout.glassBottom - layout.free.minY >= 260 else { continue }
                        let arrangement = PadPictureLayout.arrange(step, buttons: buttons, in: layout), place = arrangement.zoomButtons
                        let what = "\(step.map(\.id)) in \(window), tray \(trayOpen), key \(hasKey), line + \(grown)"
                        let least = max(0, resting.maxY - layout.glassBottom), way = hypot(place.minX - resting.minX, place.minY - resting.minY)
                        XCTAssertLessThanOrEqual(way, least + 132 + 54, what)
                        if step.contains(where: { $0.kind == .spectrum }), least == 0 { XCTAssertEqual(place, resting, what) }
                        // Never wholly on a picture that is too small for them.
                        for slot in arrangement.slots where slot.kind == .image && (slot.fit.width < 218 || slot.fit.height < 130) {
                            let shared = slot.fit.intersection(place)
                            if !shared.isNull { XCTAssertLessThan(shared.width * shared.height, 0.75 * 198 * 44, "\(slot.id): \(what)") }
                        }
                        guard hasKey else { continue }
                        let key = PadPictureLayout.key(above: arrangement.slots[0], among: arrangement.slots, in: layout)
                        XCTAssertTrue(CGRect(x: key.maxX - 280, y: key.minY, width: 280, height: 44).isApart(from: place), "key: \(what)")
                    }
                }
            }
        }
    }

    private var upright: PadPicture { PadPicture(id: "upright", name: "Scan", size: CGSize(width: 50, height: 200)) }

    func testAPictureTooLowForAFingerIsNoSmallOne() {
        let wide = PadPicture(id: "wide", name: "Phase", size: CGSize(width: 400, height: 60), place: .inset)
        for window in [CGSize(width: 1376, height: 1032), CGSize(width: 1210, height: 834), CGSize(width: 1376, height: 700)] {
            let slots = PadPictureLayout.slots([mean, wide], in: layout(window))
            XCTAssertGreaterThanOrEqual(slots[1].fit.height, 44, "\(window)")
            XCTAssertTrue(slots[0].cell.isApart(from: slots[1].cell))
        }
    }

    func testAZoomedStripHasTheGroundUnderIt() {
        let layout = layout(CGSize(width: 834, height: 1210)), slots = PadPictureLayout.slots([flat, overview], in: layout)
        XCTAssertEqual(slots[1].cell.maxY, layout.free.maxY, accuracy: 1e-6)
        XCTAssertGreaterThan(slots[1].visible(zoom: 3).height, 1.5 * slots[1].fit.height)
        XCTAssertGreaterThanOrEqual(slots[1].visible(zoom: 3).minY, slots[0].cell.maxY)
    }

    func testANarrowMainPictureStandsRightUnderItsWideKey() {
        let layout = layout(CGSize(width: 1210, height: 834), key: true), slots = PadPictureLayout.slots([upright, map], in: layout)
        let key = PadPictureLayout.key(above: slots[0], among: slots, in: layout)
        XCTAssertGreaterThanOrEqual(key.width, 280 - 1e-6)
        XCTAssertEqual(key.maxY, slots[0].fit.minY, accuracy: 1e-6)
        XCTAssertTrue(key.isApart(from: slots[1].cell))
        // Beside a spectrum too.
        let low = self.layout(CGSize(width: 375, height: 667), trayOpen: true, key: true), pair = PadPictureLayout.slots([flat, spectrum], in: low)
        XCTAssertEqual(pair[0].cell.minY, pair[1].cell.minY)
        XCTAssertGreaterThanOrEqual(PadPictureLayout.key(above: pair[0], among: pair, zoom: 0.9, in: low).width, 280 - 1e-6)
    }

    func testAFlatPictureIsNotCoveredByASmallOne() {
        // A phase of 200 by 50 scan points and its pattern, with the settings open: the ground below the phase is empty.
        let slots = PadPictureLayout.slots([flat, small], in: layout(CGSize(width: 1376, height: 1032), settings: true))
        XCTAssertGreaterThanOrEqual(slots[1].fit.minY, slots[0].fit.maxY + 12 - 1e-6)
        XCTAssertGreaterThan(slots[1].fit.width, 300)
    }

    func testATallWindowHasThemOneAboveTheOtherUnlessAStripIsThere() {
        for window in [CGSize(width: 834, height: 1210), CGSize(width: 507, height: 1032), CGSize(width: 744, height: 1133)] {
            let layout = layout(window)
            let recorded = PadPictureLayout.slots([mean, small], in: layout)
            XCTAssertGreaterThanOrEqual(recorded[1].fit.minY, recorded[0].fit.maxY + 12 - 1e-6)
            // The crystal the finger turns stands above its simulated pattern.
            let drawn = PadPictureLayout.slots([field, small], in: layout)
            XCTAssertEqual(drawn[0].fit.minY, drawn[1].fit.maxY + 12, accuracy: 1e-6)
            XCTAssertEqual(drawn[0].fit.width, layout.free.width, accuracy: 1e-6)
            XCTAssertLessThanOrEqual(drawn[1].fit.height, 0.4 * layout.free.height)
            // With a scan under both, the pattern stays in the corner or beside the map, at its top.
            let three = PadPictureLayout.slots([mean, small, overview], in: layout)
            XCTAssertLessThan(three[1].fit.minY, three[0].fit.midY)
            XCTAssertLessThanOrEqual(three[1].fit.width, 300)
        }
    }

    func testAStripIsAsWideAsTheAreaAndAtMostAGoodQuarterHigh() {
        let tall = layout(CGSize(width: 1032, height: 1376)), slots = PadPictureLayout.slots([mean, small, overview], in: tall)
        XCTAssertEqual(slots[2].fit.width, tall.free.width, accuracy: 1e-6)
        XCTAssertLessThanOrEqual(slots[2].fit.height, 0.275 * tall.free.height + 1e-6)
        // The group stands in the middle: what is left is the same above and below.
        XCTAssertEqual(slots[2].fit.minY, slots[0].fit.maxY + 12, accuracy: 1e-6)
        XCTAssertEqual(slots[0].fit.minY - tall.free.minY, tall.free.maxY - slots[2].fit.maxY, accuracy: 1e-6)
        // A low area has no height to give: the strip stands at the right.
        let low = layout(CGSize(width: 1376, height: 700))
        for step in [[mean, small, overview], [mean, overview]] {
            let slots = PadPictureLayout.slots(step, in: low), strip = slots[slots.count - 1]
            XCTAssertGreaterThanOrEqual(strip.fit.minX, slots[0].fit.maxX + 12 - 1e-6)
            XCTAssertGreaterThan(slots[0].fit.height, 0.85 * low.free.height)
            XCTAssertGreaterThan(strip.fit.width, 0.35 * low.free.width)
        }
        // A scan that is as high as wide, or higher, is no strip.
        let upright = PadPicture(id: "upright", name: "Scan", size: CGSize(width: 50, height: 200), place: .strip)
        XCTAssertGreaterThan(PadPictureLayout.slots([mean, upright], in: tall)[1].fit.height, 200)
        XCTAssertLessThanOrEqual(PadPictureLayout.slots([field, square], in: layout(CGSize(width: 1376, height: 1032)))[1].fit.maxY, 400)
    }

    func testASpectrumStandsInTheOrderGivenWithAThirdOfTheHeight() {
        for window in windows {
            for trayOpen in [false, true] {
                let layout = layout(window, trayOpen: trayOpen)
                for step in [[spectrum, map], [map, spectrum], [flat, spectrum]] {
                    let arrangement = PadPictureLayout.arrange(step, buttons: CGSize(width: 146, height: 44), in: layout), slots = arrangement.slots
                    let curve = slots.first { $0.id == "spectrum" }!.fit, place = arrangement.zoomButtons
                    if abs(slots[0].cell.minY - slots[1].cell.minY) < 1e-6 {
                        XCTAssertLessThan(slots[0].cell.maxX, slots[1].cell.minX)
                        XCTAssertGreaterThanOrEqual(curve.width, 0.45 * layout.free.width)
                        XCTAssertEqual(curve.height, layout.free.height)
                    } else {
                        XCTAssertLessThan(slots[0].cell.maxY, slots[1].cell.minY)
                        XCTAssertGreaterThanOrEqual(curve.height, 0.33 * layout.free.height)
                    }
                    // Room for the buttons, which stand at its top when it is the main picture or its map is too small for them.
                    XCTAssertGreaterThanOrEqual(curve.height, 64, "\(window), tray \(trayOpen)")
                    if !place.isApart(from: curve) { XCTAssertEqual(place.minY, curve.minY + 10, accuracy: 1e-6) }
                    if step[0].kind == .spectrum { XCTAssertEqual(place.maxX, curve.maxX - 10, accuracy: 1e-6) }
                }
            }
        }
        let low = PadPictureLayout.slots([map, spectrum], in: layout(CGSize(width: 1210, height: 834), trayOpen: true))
        XCTAssertEqual(low[0].cell.minY, low[1].cell.minY)
    }

    func testAFieldAndASpectrumFillTheirPlaceAtEveryZoom() {
        let slots = PadPictureLayout.slots([field, small], in: layout(CGSize(width: 1376, height: 1032)))
        for zoom in [0.25, 1, 8] as [CGFloat] { XCTAssertEqual(slots[0].visible(zoom: zoom, offset: .zero), slots[0].fit) }
        XCTAssertEqual(slots[1].visible(zoom: 0.5).width, slots[1].fit.width / 2, accuracy: 1e-9)
    }

    @MainActor func testSwapGivesTheSmallPictureTheLargePlaceAndLeavesTheStrip() {
        let state = PadFrameState(), step = [mean, small, overview]
        state.swap(step)
        XCTAssertEqual(state.ordered(step).map(\.id), ["small", "mean", "overview"])
        XCTAssertEqual(state.ordered(step).map(\.place), [.equal, .inset, .strip])
        // Another step with the same main picture keeps its own order.
        XCTAssertEqual(state.ordered([mean, map]).map(\.id), ["mean", "map"])
        state.swap([spectrum, map])
        XCTAssertEqual(state.ordered([spectrum, map]).map(\.id), ["spectrum", "map"])
        state.swap([mean, overview])
        XCTAssertNil(PadFrameState.swappable([mean, overview]))
    }

    // MARK: The zoom buttons

    func testTheZoomButtonsStandInTheMainPicturesCornerUnlessThatIsTooSmall() {
        for window in PadFrameLayoutTests.windows {
            for trayOpen in [false, true] {
                let layout = layout(window, trayOpen: trayOpen)
                for pictures in [[image], [map, pattern], [strip, pattern], [scan, mean]] {
                    let arrangement = PadPictureLayout.arrange(pictures, buttons: buttons, in: layout), slots = arrangement.slots, place = arrangement.zoomButtons
                    XCTAssertTrue(layout.free.holds(place), "\(window) \(pictures[0].id)")
                    // In the area's corner, or in the picture's, never across the edge of a picture that could hold them.
                    if pictures.count == 1 {
                        let couldHold = slots[0].fit.width >= buttons.width + 20 && slots[0].fit.height >= 130
                        XCTAssertTrue(!couldHold || slots[0].fit.holds(place) || place.isApart(from: slots[0].fit), "\(window) \(trayOpen) \(slots[0].fit) \(place)")
                        // Ten points further right where they would touch a picture that ends beside them.
                        XCTAssertTrue([0, 10].contains(layout.free.maxX - place.maxX) || abs(place.maxX - slots[0].fit.maxX + 10) < 1e-6)
                    }
                    if pictures.count > 1, slots[0].fit.height < 130, layout.free.height >= 180 { XCTAssertTrue(place.isApart(from: slots[0].fit), "\(window) \(pictures[0].id)") }
                    // Or in the row that was made for them, and on no picture.
                    if pictures.count > 1, slots[0].fit.height >= 130, slots[0].fit.width >= 330 {
                        XCTAssertTrue(slots[0].fit.holds(place) || slots.allSatisfy { place.isApart(from: $0.fit) }, "\(window) \(pictures[0].id)")
                    }
                }
            }
        }
    }

    /// The end of a line drawn into a picture's corner can be taken by a finger at Fit: in every window of an iPad, with the tray closed or open,
    /// the buttons stand on the ground, and the main picture gives up a tenth of its side for it at the most. Three pictures
    /// over an open tray are too small for that.
    func testTheZoomButtonsStandOnNoPictureAtFit() {
        for window in PadFrameLayoutTests.windows where window.height >= 740 {
            for trayOpen in [false, true] {
                let layout = layout(window, trayOpen: trayOpen)
                guard layout.free.height >= 540 else { continue }
                for step in [[image], [map, pattern], [image, mean], [mean, small], [mean, small, overview], [flat, pattern]] where step.count < 3 || !trayOpen {
                    let arrangement = PadPictureLayout.arrange(step, buttons: buttons, in: layout), what = "\(step.map(\.id)) in \(window), tray \(trayOpen)"
                    let alone = PadPictureLayout.arrange(step, buttons: .zero, in: layout).slots
                    XCTAssertEqual(alone, PadPictureLayout.slots(step, in: layout), "no buttons take no room: \(what)")
                    for (slot, before) in zip(arrangement.slots, alone) {
                        XCTAssertTrue(arrangement.zoomButtons.insetBy(dx: -11.99, dy: -11.99).isApart(from: slot.fit), what)
                        XCTAssertGreaterThanOrEqual(slot.fit.width, (slot.id == step[0].id ? 0.9 : 0.75) * before.fit.width, what)
                    }
                }
            }
        }
    }

    /// The same with the settings open and with a colour key, and for main pictures of every proportion beside a small one, in every window that is not
    /// low. The area of a row can have another way for the small picture; that must not cost the row.
    func testARowIsFoundForEveryProportionBesideASmallPicture() {
        for window in [CGSize(width: 1210, height: 834), CGSize(width: 1376, height: 1032), CGSize(width: 834, height: 1210), CGSize(width: 1032, height: 1376)] {
            for (settings, hasKey) in [(false, false), (true, false), (false, true), (true, true)] {
                let layout = layout(window, key: hasKey, settings: settings)
                for shape in stride(from: 70 as CGFloat, through: 200, by: 5) {
                    let step = [PadPicture(id: "main", name: "", size: CGSize(width: shape, height: 100)), small]
                    let arrangement = PadPictureLayout.arrange(step, buttons: buttons, in: layout), whole = PadPictureLayout.slots(step, in: layout)
                    let what = "\(shape) in \(window), settings \(settings), key \(hasKey): \(arrangement.slots.map(\.fit)) \(arrangement.zoomButtons)"
                    for slot in arrangement.slots { XCTAssertTrue(arrangement.zoomButtons.isApart(from: slot.fit), what) }
                    XCTAssertGreaterThanOrEqual(arrangement.slots[0].fit.width, 0.9 * whole[0].fit.width - 1e-6, what)
                }
            }
        }
    }

    /// Swap stays under the finger that pressed it, and so do the buttons when the main figure changes beside a second one, unless they would
    /// cover a scale bar or a small picture there. Where a zoomed picture could bring its bar is no reason to go far.
    func testTheButtonsStayBesideASecondPictureWhenSwappedOrChanged() {
        func picture(_ shape: CGFloat, _ id: String = "main") -> PadPicture { PadPicture(id: id, name: "", size: CGSize(width: 100 * shape, height: 100)) }
        var kept = 0, aside = 0
        for window in PadFrameLayoutTests.windows where window.height >= 740 {
            for (trayOpen, hasKey, settings) in [(false, false, false), (true, false, false), (false, true, false), (false, false, true), (true, true, false)] {
                let layout = layout(window, trayOpen: trayOpen, key: hasKey, settings: settings)
                for (main, other) in [(1, 0.5), (1.41, 1), (0.45, 1), (0.6, 1), (1, 2), (1.5, 0.7)] as [(CGFloat, CGFloat)] {
                    let step = [picture(main), picture(other, "second")]
                    for next in [[step[1], step[0]], [picture(other), step[1]], [picture(main * 1.33), step[1]]] {
                        let places = PadZoomPlaces()
                        func shown(_ step: [PadPicture]) -> PadPictureLayout.Arrangement {
                            places.arrange(step, keyed: nil, buttons: buttons, step: "a", document: nil, in: layout)
                        }
                        let first = shown(step), now = shown(next), old = first.zoomButtons
                        let what = "\(main), \(other) to \(next.map(\.size.width)) in \(window), tray \(trayOpen), key \(hasKey), settings \(settings)"
                        XCTAssertEqual(shown(step), first, what)
                        // Its own bars at Fit, a second picture too small for the buttons, and the numbers of the key.
                        let bars = now.slots.map { CGRect(x: $0.fit.minX, y: $0.fit.maxY - 54, width: 126, height: 54) }
                        let hasRoom = now.slots.allSatisfy { $0.fit.width >= buttons.width + 24 && $0.fit.height >= 130 || $0.fit.isApart(from: old) }
                        guard !hasKey, hasRoom, bars.allSatisfy({ $0.isApart(from: old) }) else { continue }
                        kept += 1
                        // Where a zoomed picture brings its bar: to the end of its clear part. A corner of that is worth a small step.
                        let zoomed = now.slots.map { CGRect(x: $0.clear.minX, y: $0.fit.maxY - 54, width: $0.fit.minX - $0.clear.minX + 126, height: $0.clear.maxY - $0.fit.maxY + 54) }
                        if zoomed.contains(where: { !$0.isApart(from: old) }), zoomed.allSatisfy({ $0.isApart(from: now.zoomButtons) }) { aside += 1 }
                        XCTAssertLessThanOrEqual(hypot(now.zoomButtons.minX - old.minX, now.zoomButtons.minY - old.minY), 54, what)
                    }
                }
            }
        }
        XCTAssertGreaterThan(kept, 300)
        XCTAssertGreaterThan(aside, 0)
    }

    /// A longer sentence brings the buttons up; it does not send them to another part of the window for a bar that is not there at Fit.
    func testALongerSentenceDoesNotSendTheButtonsAcross() {
        let step = [PadPicture(id: "main", name: "", size: CGSize(width: 50, height: 100)), PadPicture(id: "second", name: "", size: CGSize(width: 100, height: 100))]
        let window = CGSize(width: 744, height: 1133)
        let resting = PadPictureLayout.arrange(step, buttons: buttons, in: layout(window, key: true)).zoomButtons
        let risen = PadPictureLayout.arrange(step, buttons: buttons, in: layout(window, key: true, line: 104)).zoomButtons
        XCTAssertLessThanOrEqual(abs(risen.minX - resting.minX), 54, "\(resting) \(risen)")
        XCTAssertLessThanOrEqual(risen.minY, resting.minY)
    }

    /// A narrow picture over a wide one: the ground beside it is better than its corner.
    func testBesideANarrowPictureOverAWideOneTheButtonsStandOnTheGround() {
        let layout = layout(CGSize(width: 1366, height: 1024), settings: true, tools: 0)
        let step = [PadPicture(id: "main", name: "", size: CGSize(width: 100, height: 100)), PadPicture(id: "wide", name: "", size: CGSize(width: 400, height: 100))]
        let arrangement = PadPictureLayout.arrange(step, buttons: buttons, in: layout)
        for slot in arrangement.slots { XCTAssertTrue(arrangement.zoomButtons.isApart(from: slot.fit), "\(slot.fit) \(arrangement.zoomButtons)") }
    }

    /// A switch over the pictures puts another figure in the same place: the buttons stay. Another step or document decides anew.
    func testTheZoomButtonsStayWhenAnotherFigureComes() {
        let wide = PadPicture(id: "wide", name: "", size: CGSize(width: 400, height: 100)), unread = PadPicture(id: "unread", name: "", size: .zero)
        for window in PadFrameLayoutTests.windows {
            for trayOpen in [false, true] {
                let layout = layout(window, trayOpen: trayOpen), what = "\(window), tray \(trayOpen)"
                for figures in [[image, wide, upright], [wide, image, upright], [upright, wide, image]] {
                    let places = PadZoomPlaces()
                    func shown(_ picture: PadPicture, step: String = "a", in layout: PadFrameLayout) -> PadPictureLayout.Arrangement {
                        places.arrange([picture], keyed: nil, buttons: buttons, step: step, document: nil, in: layout)
                    }
                    _ = shown(unread, in: layout)
                    let first = shown(figures[0], in: layout)
                    XCTAssertEqual(first, PadPictureLayout.arrange([figures[0]], buttons: buttons, in: layout), "an unread picture decides nothing: \(what)")
                    for figure in figures {
                        let now = shown(figure, in: layout), fit = now.slots[0].fit
                        // But for a narrow figure whose scale bar stands just there: a number is never covered, and they go no further than off it.
                        let bar = CGRect(x: fit.minX, y: fit.maxY - PadMetrics.scaleBar.height, width: PadMetrics.scaleBar.width, height: PadMetrics.scaleBar.height)
                        if bar.isApart(from: first.zoomButtons) {
                            XCTAssertEqual(now.zoomButtons, first.zoomButtons, "\(figure.id) in \(what)")
                        } else {
                            XCTAssertTrue(bar.isApart(from: now.zoomButtons), "\(figure.id) in \(what)")
                            XCTAssertLessThanOrEqual(abs(now.zoomButtons.minX - first.zoomButtons.minX) + abs(now.zoomButtons.minY - first.zoomButtons.minY),
                                                     PadMetrics.scaleBar.height, "\(figure.id) in \(what)")
                        }
                    }
                    // The tray opens and closes over the last figure, and the others come back.
                    let second = shown(figures[1], in: layout)
                    let other = self.layout(window, trayOpen: !trayOpen)
                    XCTAssertEqual(shown(figures[2], in: other), PadPictureLayout.arrange([figures[2]], buttons: buttons, in: other), "the tray decides anew: \(what)")
                    XCTAssertEqual(shown(figures[1], in: layout), second, what)
                    XCTAssertEqual(shown(figures[0], in: layout), first, what)
                    XCTAssertEqual(shown(figures[1], step: "b", in: layout), PadPictureLayout.arrange([figures[1]], buttons: buttons, in: layout), what)
                }
            }
        }
    }

    /// A row for the buttons takes a tenth of a picture's side at the most, whatever its shape, the window and the figure before it.
    func testARowForTheZoomButtonsStaysCheap() {
        let shapes = [CGSize(width: 100, height: 100), CGSize(width: 150, height: 100), CGSize(width: 400, height: 100), CGSize(width: 1000, height: 100), CGSize(width: 60, height: 100)]
        let pictures = shapes.enumerated().map { PadPicture(id: "p\($0)", name: "", size: $1) }
        let low = [CGSize(width: 600, height: 400), CGSize(width: 700, height: 500), CGSize(width: 1133, height: 500), CGSize(width: 900, height: 420)]
        var rows = 0, refused = 0
        for window in low + PadFrameLayoutTests.windows {
            for (trayOpen, hasKey) in [(false, false), (true, false), (false, true)] {
                let layout = layout(window, trayOpen: trayOpen, key: hasKey)
                for before in pictures {
                    for after in pictures {
                        let places = PadZoomPlaces(), what = "\(before.size) to \(after.size) in \(window), tray \(trayOpen), key \(hasKey)"
                        _ = places.arrange([before], keyed: nil, buttons: buttons, step: "a", document: nil, in: layout)
                        let now = places.arrange([after], keyed: nil, buttons: buttons, step: "a", document: nil, in: layout)
                        let whole = PadPictureLayout.slots([after], in: layout)[0].fit
                        if now.place?.isRow == true { rows += 1 } else { refused += 1 }
                        XCTAssertGreaterThanOrEqual(now.slots[0].fit.width, 0.9 * whole.width - 1e-6, what)
                        XCTAssertGreaterThanOrEqual(now.slots[0].fit.height, 0.9 * whole.height - 1e-6, what)
                    }
                }
                // Two pictures: a second one that is held to a place of its own keeps three quarters, where there is another place for the buttons.
                for first in pictures {
                    let step = [first, PadPicture(id: "second", name: "", size: CGSize(width: 128, height: 128))]
                    let now = PadPictureLayout.arrange(step, buttons: buttons, in: layout), whole = PadPictureLayout.slots(step, in: layout)
                    guard now.place?.isRow == true, now.slots[1].fit.width < 0.75 * whole[1].fit.width - 1e-6 else { continue }
                    XCTAssertTrue(whole[0].fit.height < PadMetrics.zoomPictureLeastHeight || whole[0].fit.width < buttons.width + PadMetrics.scaleBar.width + 20 || whole[1].fit.intersects(
                        CGRect(x: whole[0].fit.maxX - 10 - buttons.width, y: whole[0].fit.maxY - 54, width: buttons.width, height: 44)),
                        "a row only for want of another place: \(first.size) in \(window), tray \(trayOpen), key \(hasKey)")
                }
            }
        }
        XCTAssertGreaterThan(rows, 0)
        XCTAssertGreaterThan(refused, 0)
    }

    /// A picture that ends just beside the corner: the buttons go to the area's very edge, and a picture that leaves less than their distance there
    /// still has them beside it where a row would cost too much.
    func testTheZoomButtonsGoToTheEdgeBesideAPictureThatEndsThere() {
        let single = CGSize(width: PadMetrics.zoomWidth, height: 44)
        var atEdge = 0, close = 0
        for window in [CGSize(width: 1376, height: 1032), CGSize(width: 1133, height: 744), CGSize(width: 1000, height: 420)] {
            let layout = layout(window), free = layout.free
            // The buttons, 20 to 0 points left beside them at the edge.
            for room in stride(from: 20 as CGFloat, through: 1, by: -1) {
                let width = free.width - 2 * (single.width + room)
                let picture = PadPicture(id: "a", name: "", size: CGSize(width: width, height: free.height))
                let now = PadPictureLayout.arrange([picture], buttons: single, in: layout), distance = now.zoomButtons.minX - now.slots[0].fit.maxX
                XCTAssertTrue(now.zoomButtons.isApart(from: now.slots[0].fit), "\(room) in \(window)")
                if room >= 12 {
                    XCTAssertEqual(now.place?.isRow, false, "\(room) in \(window)")
                    XCTAssertGreaterThanOrEqual(distance, 11.98, "\(room) in \(window)")
                    if room < 22 { atEdge += abs(now.zoomButtons.maxX - free.maxX) < 0.01 ? 1 : 0 }
                } else if now.place?.isRow == false {
                    close += 1
                }
            }
        }
        XCTAssertGreaterThan(atEdge, 0)
        XCTAssertGreaterThan(close, 0)
    }

    /// A step that is drawn again stands as it stood, also where the buttons have a row only for want of another place.
    func testAStepDrawnAgainStaysAsItIs() {
        var dear = 0
        for window in [CGSize(width: 600, height: 400), CGSize(width: 700, height: 500)] + PadFrameLayoutTests.windows {
            for trayOpen in [false, true] {
                let layout = layout(window, trayOpen: trayOpen)
                for step in [[image], [map, pattern], [image, mean], [mean, small], [mean, small, overview], [flat, small], [map, spectrum], [scan, mean]] {
                    let places = PadZoomPlaces()
                    func drawn() -> PadPictureLayout.Arrangement {
                        places.arrange(step, keyed: nil, buttons: buttons, step: "a", document: nil, in: layout)
                    }
                    let first = drawn(), whole = PadPictureLayout.slots(step, in: layout)[0].fit
                    XCTAssertEqual(drawn(), first, "\(step.map(\.id)) in \(window), tray \(trayOpen)")
                    if first.place?.isRow == true, first.slots[0].fit.width < 0.9 * whole.width { dear += 1 }
                }
            }
        }
        XCTAssertGreaterThan(dear, 0)
    }

    /// A kept place never lands on a small second picture that a fresh one would leave free.
    func testAKeptPlaceKeepsOffASmallSecondPicture() {
        let second = PadPicture(id: "second", name: "", size: CGSize(width: 128, height: 128), place: .inset)
        let mains = [CGSize(width: 100, height: 100), CGSize(width: 150, height: 100), CGSize(width: 400, height: 100), CGSize(width: 60, height: 100)]
            .enumerated().map { PadPicture(id: "m\($0)", name: "", size: $1) }
        for window in [CGSize(width: 600, height: 500), CGSize(width: 700, height: 600), CGSize(width: 561, height: 744)] + PadFrameLayoutTests.windows {
            for trayOpen in [false, true] {
                let layout = layout(window, trayOpen: trayOpen)
                for before in mains {
                    for after in mains {
                        func hidden(_ arrangement: PadPictureLayout.Arrangement) -> CGFloat {
                            let small = arrangement.slots[1].fit, shared = small.part(in: arrangement.zoomButtons)
                            return small.width >= buttons.width + 20 && small.height >= PadMetrics.zoomPictureLeastHeight ? 0 : shared.width * shared.height / max(1, small.width * small.height)
                        }
                        let places = PadZoomPlaces()
                        _ = places.arrange([before, second], keyed: nil, buttons: buttons, step: "a", document: nil, in: layout)
                        let now = places.arrange([after, second], keyed: nil, buttons: buttons, step: "a", document: nil, in: layout)
                        let fresh = PadPictureLayout.arrange([after, second], buttons: buttons, in: layout)
                        XCTAssertLessThanOrEqual(hidden(now), hidden(fresh) + 0.02, "\(before.size) to \(after.size) in \(window), tray \(trayOpen)")
                    }
                }
            }
        }
    }

    /// What decides anew: another step, another document, and other kinds of pictures. A grown line does not.
    func testWhatDecidesThePlaceOfTheZoomButtonsAnew() {
        let square = image, wide = PadPicture(id: "wide", name: "", size: CGSize(width: 1000, height: 100))
        let still = PadPicture(id: "wide", name: "", size: CGSize(width: 1000, height: 100), isStill: true)
        var changed = 0
        for window in PadFrameLayoutTests.windows {
            let layout = layout(window), grown = self.layout(window, line: 180)
            func fresh(_ picture: PadPicture, in layout: PadFrameLayout) -> CGRect { PadPictureLayout.arrange([picture], buttons: buttons, in: layout).zoomButtons }
            func after(_ picture: PadPicture, document: String? = "a") -> CGRect {
                let places = PadZoomPlaces()
                _ = places.arrange([square], keyed: nil, buttons: buttons, step: 1, document: "a", in: grown)
                return places.arrange([picture], keyed: nil, buttons: buttons, step: 1, document: document, in: layout).zoomButtons
            }
            // Decided under a line that had grown: the place is the resting one all the same.
            XCTAssertEqual(after(square), fresh(square, in: layout), "\(window)")
            if after(wide) != fresh(wide, in: layout) { changed += 1 }
            XCTAssertEqual(after(wide, document: "b"), fresh(wide, in: layout), "\(window)")
            XCTAssertEqual(after(still), fresh(still, in: layout), "\(window)")
        }
        XCTAssertGreaterThan(changed, 0, "somewhere the kept place is another than the fresh one, or this test shows nothing")
    }

    /// Over a spectrum there is no row: where the ground beside the map is wide enough, the buttons stand there and off the map.
    func testTheZoomButtonsStandBesideAMapOverASpectrum() {
        let layout = layout(CGSize(width: 1376, height: 1032)), step = [PadPicture(id: "map", name: "", size: CGSize(width: 256, height: 256)), spectrum]
        let single = CGSize(width: PadMetrics.zoomWidth, height: 44), arrangement = PadPictureLayout.arrange(step, buttons: single, in: layout)
        for slot in arrangement.slots { XCTAssertTrue(arrangement.zoomButtons.insetBy(dx: -11.99, dy: -11.99).isApart(from: slot.fit), "\(slot) \(arrangement.zoomButtons)") }
        // Down to where the ground is wide enough only at the area's edge.
        for width in stride(from: 1376 as CGFloat, through: 1000, by: -2) {
            let arrangement = PadPictureLayout.arrange(step, buttons: single, in: self.layout(CGSize(width: width, height: 1032))), map = arrangement.slots[0]
            guard map.clear.maxX - map.fit.maxX >= single.width + 12, arrangement.slots[1].fit.minY >= map.fit.maxY else { continue }
            XCTAssertTrue(arrangement.zoomButtons.insetBy(dx: -11.98, dy: -11.98).isApart(from: map.fit), "\(width): \(map.fit) \(arrangement.zoomButtons)")
        }
    }

    /// Ground beside a map that is just wide enough is still better than the curve.
    func testBesideANarrowMapTheButtonsStandOffTheSpectrum() {
        let single = CGSize(width: PadMetrics.zoomWidth, height: 44)
        var just = 0
        for width in stride(from: 700 as CGFloat, through: 1000, by: 5) {
            for shape in stride(from: 50 as CGFloat, through: 150, by: 5) {
                let step = [PadPicture(id: "map", name: "", size: CGSize(width: shape, height: 100)), spectrum]
                let arrangement = PadPictureLayout.arrange(step, buttons: single, in: layout(CGSize(width: width, height: 744))), map = arrangement.slots[0]
                let ground = map.clear.maxX - map.fit.maxX - single.width
                guard ground >= 0.01, arrangement.slots[1].fit.minY >= map.fit.maxY else { continue }
                if ground < 11.9 { just += 1 }
                for slot in arrangement.slots { XCTAssertTrue(arrangement.zoomButtons.isApart(from: slot.fit), "\(shape) in \(width): \(slot.id)") }
            }
        }
        XCTAssertGreaterThan(just, 0)
    }

    /// Another map over the same spectrum moves the border between them: the kept buttons never come to stand on the curve.
    func testAKeptPlaceIsNeverOnASpectrum() {
        let maps = [CGSize(width: 100, height: 100), CGSize(width: 400, height: 100), CGSize(width: 133, height: 100), CGSize(width: 60, height: 100)]
            .enumerated().map { PadPicture(id: "m\($0)", name: "", size: $1) }
        for window in PadFrameLayoutTests.windows {
            for trayOpen in [false, true] {
                let layout = layout(window, trayOpen: trayOpen), single = CGSize(width: PadMetrics.zoomWidth, height: 44)
                for before in maps {
                    for after in maps {
                        let places = PadZoomPlaces()
                        _ = places.arrange([before, spectrum], keyed: nil, buttons: single, step: "a", document: nil, in: layout)
                        let now = places.arrange([after, spectrum], keyed: nil, buttons: single, step: "a", document: nil, in: layout)
                        let fresh = PadPictureLayout.arrange([after, spectrum], buttons: single, in: layout)
                        XCTAssertTrue(now.zoomButtons == fresh.zoomButtons || now.zoomButtons.isApart(from: now.slots[1].fit),
                                      "\(before.size) to \(after.size) in \(window), tray \(trayOpen)")
                    }
                }
            }
        }
    }

    /// Buttons on a picture give way to a handle under or near them and to a finger that draws; buttons beside it stay.
    func testTheZoomButtonsGiveWayToAHandle() {
        let place = CGRect(x: 300, y: 400, width: 148, height: 44), picture = CGRect(x: 0, y: 0, width: 500, height: 500)
        func givesWay(_ handles: [CGPoint], isDrawing: Bool = false, on shown: CGRect) -> Bool {
            PadHeldMarks(handles: handles, isDrawing: isDrawing).isHidden(by: place, shown: shown)
        }
        XCTAssertTrue(givesWay([CGPoint(x: 10, y: 10), CGPoint(x: 350, y: 420)], on: picture))
        XCTAssertTrue(givesWay([CGPoint(x: 285, y: 390)], on: picture), "within a finger's reach")
        XCTAssertFalse(givesWay([CGPoint(x: 270, y: 390)], on: picture))
        XCTAssertFalse(givesWay([], on: picture))
        XCTAssertTrue(givesWay([], isDrawing: true, on: picture))
        let beside = CGRect(x: 0, y: 0, width: 500, height: 390)
        XCTAssertFalse(givesWay([CGPoint(x: 350, y: 389)], isDrawing: true, on: beside))
        XCTAssertFalse(givesWay([CGPoint(x: 350, y: 420)], on: CGRect(x: 0, y: 0, width: 320, height: 500)), "a handle that is not on screen")
        XCTAssertFalse(givesWay([CGPoint(x: 350, y: 420)], isDrawing: true, on: .zero))
    }

    /// A picture is told where the zoom buttons stand on its view, in its own coordinates; one beside them is not.
    func testAPictureKnowsWhatCoversIt() {
        let slot = PadPictureSlot(id: "a", kind: .image, cell: CGRect(x: 100, y: 50, width: 400, height: 400), clear: CGRect(x: 100, y: 60, width: 400, height: 380),
                                  fit: CGRect(x: 150, y: 100, width: 300, height: 300))
        XCTAssertEqual(slot.covered(by: CGRect(x: 340, y: 390, width: 148, height: 44)), [CGRect(x: 240, y: 340, width: 148, height: 44)])
        XCTAssertEqual(slot.covered(by: CGRect(x: 340, y: 420, width: 148, height: 44)), [CGRect(x: 240, y: 370, width: 148, height: 20)])
        XCTAssertEqual(slot.covered(by: CGRect(x: 340, y: 440, width: 148, height: 44)), [])
        XCTAssertEqual(slot.covered(by: .zero), [])
        // They stand on the view of a single picture, also in a row that was made for them: zoomed, it goes on under them. In the tool row never.
        for window in PadFrameLayoutTests.windows {
            let layout = layout(window), arrangement = PadPictureLayout.arrange([image], buttons: buttons, in: layout), slot = arrangement.slots[0], place = arrangement.zoomButtons
            XCTAssertEqual(slot.covered(by: place), [place], "\(window)")
            // At Fit a finger that draws leaves them alone; on the zoomed picture they give way to it.
            let drawing = PadHeldMarks(isDrawing: true)
            XCTAssertEqual(drawing.isHidden(by: place, shown: slot.visible()), slot.fit.intersects(place), "\(window)")
            XCTAssertTrue(drawing.isHidden(by: place, shown: slot.visible(zoom: 4)), "\(window)")
            if let row = layout.strip { XCTAssertEqual(arrangement.slots[0].covered(by: row), []) }
        }
    }

    /// A view that goes away takes its own marks with it, not those of the one that came in its place.
    @MainActor func testMarksGoWithTheirView() {
        let board = PadMarkBoard(), old = PadMarkBoard.Owner(), new = PadMarkBoard.Owner()
        board.set(PadHeldMarks(isDrawing: true), on: "image", by: old)
        board.set(PadHeldMarks(handles: [.zero]), on: "image", by: new)
        board.remove(from: "image", by: old)
        XCTAssertEqual(board.marks(on: "image"), PadHeldMarks(handles: [.zero]))
        board.remove(from: "image", by: new)
        XCTAssertEqual(board.marks(on: "image"), PadHeldMarks())
    }

    /// A narrow picture's bar goes to the area's corner when the picture is zoomed: the buttons keep off its whole way, not only off its place now.
    func testTheZoomButtonsKeepOffTheBarOfAZoomedPicture() {
        // One picture has no Swap.
        let single = CGSize(width: PadMetrics.zoomWidth, height: 44)
        for shape in [60, 45, 30, 10] as [CGFloat] {
            let narrow = PadPicture(id: "narrow", name: "", size: CGSize(width: shape, height: 100))
            for width in stride(from: 320, through: 520, by: 10) as StrideThrough<CGFloat> {
                var input = PadFrameLayout.Input(window: CGSize(width: width, height: 900))
                input.safeArea = PadInsets(top: 78, bottom: 20)
                let arrangement = PadPictureLayout.arrange([narrow], buttons: single, in: PadFrameLayout(input))
                checkBars(arrangement.slots, clearOf: arrangement.zoomButtons, "\(shape) in \(width)")
            }
        }
    }

    func testTheZoomButtonsCoverNothingWhereThereIsRoom() {
        // Down to a third of the smallest iPad, where the pictures are small, and with the tray open.
        let small = [CGSize(width: 320, height: 568), CGSize(width: 346, height: 580), CGSize(width: 320, height: 700), CGSize(width: 320, height: 1133),
                     CGSize(width: 375, height: 650), CGSize(width: 507, height: 700), CGSize(width: 561, height: 744), CGSize(width: 600, height: 700),
                     CGSize(width: 800, height: 600), CGSize(width: 375, height: 1032)]
        for window in small + PadFrameLayoutTests.windows {
            for (trayOpen, hasKey) in [(false, false), (true, false), (false, true), (true, true)] {
                for step in [[image, mean], [mean, self.small], [flat, pattern], [mean, self.small, overview], [map, spectrum], [scan, mean], [flat, mean]] {
                    let layout = layout(window, trayOpen: trayOpen, key: hasKey)
                    // Without Swap where there is nothing to swap.
                    let size = CGSize(width: step.contains(spectrum) ? 146 : 198, height: 44)
                    let arrangement = PadPictureLayout.arrange(step, keyed: step[0].id, buttons: size, in: layout)
                    let slots = arrangement.slots, place = arrangement.zoomButtons
                    let what = "\(step.map(\.id)) in \(window), tray \(trayOpen), key \(hasKey)"
                    XCTAssertTrue(layout.free.holds(place), "\(place) in \(layout.free), \(slots.map(\.fit)): \(what)")
                    func hidden(_ rect: CGRect) -> CGFloat {
                        let shared = rect.intersection(place)
                        return shared.isNull ? 0 : shared.width * shared.height / (rect.width * rect.height)
                    }
                    // The little an open tray leaves of a low window has no row to spare: a small picture is touched there.
                    let isTight = layout.free.height < 180
                    for slot in slots where slot.kind == .image {
                        let bar = CGRect(x: slot.fit.minX + 10, y: slot.fit.maxY - 40, width: 100, height: 30)
                        XCTAssertLessThanOrEqual(hidden(bar), isTight ? 0.5 : 0, "bar of \(slot.id): \(what)")
                        if slot.id == "small" || slot.id == "overview" { XCTAssertLessThanOrEqual(hidden(slot.fit), isTight ? 1 : 0, "\(slot.id): \(what)") }
                    }
                    if hasKey {
                        let key = PadPictureLayout.key(above: slots[0], in: layout)
                        XCTAssertEqual(hidden(CGRect(x: key.maxX - 270, y: key.minY, width: 270, height: 44)), 0, accuracy: isTight ? 0.2 : 1e-6, "key: \(what)")
                    }
                }
            }
        }
    }

    // MARK: Changed places, and a changed size

    func testTheKeyHasRoomAboveItsPictureAlsoAfterASwap() throws {
        for window in PadFrameLayoutTests.windows {
            for trayOpen in [false, true] {
                let layout = layout(window, trayOpen: trayOpen, key: true)
                let squareMap = PadPicture(id: "squareMap", name: "Map", size: CGSize(width: 100, height: 100))
                for (main, second) in [(map, pattern), (strip, pattern), (scan, mean), (squareMap, mean)] {
                    for shown in [[main, second], [second, main]] {
                        let slots = PadPictureLayout.slots(shown, keyed: main.id, in: layout)
                        let keyed = try XCTUnwrap(slots.first { $0.id == main.id })
                        checkKey(over: keyed, among: slots, in: layout, "\(shown.map(\.id)) in \(window), tray \(trayOpen)")
                    }
                }
            }
        }
    }

    func testAZoomedPictureKeepsItsMiddleWhenItsPlaceChanges() {
        let old = CGSize(width: 656, height: 656), new = CGSize(width: 432, height: 432), zoom: CGFloat = 4
        // Panned to the picture's right edge, and somewhere inside.
        for offset in [CGSize(width: -984, height: 0), CGSize(width: 120, height: -310)] {
            let moved = PadPictureLayout.pan(offset, from: old, to: new)
            XCTAssertEqual(-moved.width / (zoom * new.width), -offset.width / (zoom * old.width), accuracy: 1e-12)
            XCTAssertEqual(-moved.height / (zoom * new.height), -offset.height / (zoom * old.height), accuracy: 1e-12)
        }
        XCTAssertEqual(PadPictureLayout.pan(CGSize(width: 5, height: 6), from: .zero, to: new), CGSize(width: 5, height: 6))
        XCTAssertEqual(PadPictureLayout.pan(CGSize(width: 5, height: 6), from: old, to: .zero), CGSize(width: 5, height: 6))
    }
}
