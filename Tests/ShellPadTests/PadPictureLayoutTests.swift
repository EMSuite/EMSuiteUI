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

    private func layout(_ window: CGSize, trayOpen: Bool = false, key: Bool = false) -> PadFrameLayout {
        var input = PadFrameLayout.Input(window: window)
        input.safeArea = PadInsets(top: 78, bottom: 20)
        input.toolCount = 2
        input.isTrayOpen = trayOpen
        input.hasKey = key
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

    // MARK: An inset, a strip, a spectrum

    private var small: PadPicture { PadPicture(id: "small", name: "Here", size: CGSize(width: 128, height: 128), place: .inset) }
    private var overview: PadPicture { PadPicture(id: "overview", name: "Scan", size: CGSize(width: 200, height: 50), place: .strip) }
    private var spectrum: PadPicture { PadPicture(id: "spectrum", name: "Spectrum", size: .zero, kind: .spectrum) }

    /// Whatever the step and the window: every picture is drawn, whole, in its cell, in the free area, and only an inset lies on another.
    func testEveryArrangementShowsEveryPictureWhole() throws {
        let field = PadPicture(id: "field", name: "Simulated", size: .zero, kind: .field), second = map.at(.equal)
        let steps = [[mean, small], [field, small], [mean, overview], [mean, small, overview], [field, small, overview], [mean, second, overview],
                     [spectrum, map], [map, spectrum], [spectrum, map, overview], [mean, PadPicture(id: "square", name: "", size: CGSize(width: 90, height: 90), place: .strip)]]
        for window in PadFrameLayoutTests.windows {
            for trayOpen in [false, true] {
                for step in steps {
                    let layout = layout(window, trayOpen: trayOpen), slots = PadPictureLayout.slots(step, in: layout)
                    let what = "\(step.map(\.id)) in \(window), tray \(trayOpen)"
                    XCTAssertEqual(slots.map(\.id), step.map(\.id), what)
                    for (slot, picture) in zip(slots, step) {
                        XCTAssertTrue(layout.free.holds(slot.cell), "\(picture.id): \(what)")
                        XCTAssertTrue(slot.cell.holds(slot.fit), "\(picture.id): \(what)")
                        XCTAssertGreaterThan(min(slot.fit.width, slot.fit.height), 15, "\(picture.id): \(what)")
                        if picture.kind == .image {
                            XCTAssertEqual(slot.fit.width / slot.fit.height, picture.size.width / picture.size.height, accuracy: 1e-6, what)
                        }
                    }
                    for (i, one) in slots.enumerated() {
                        for (j, other) in slots.enumerated() where j > i && step[j].place != .inset && step[j].id != "square" {
                            let shared = one.cell.intersection(other.cell)
                            XCTAssertTrue(shared.isNull || shared.width < 1e-6 || shared.height < 1e-6, "\(one.id), \(other.id): \(what)")
                        }
                    }
                }
            }
        }
    }

    func testTheSmallPictureLiesInTheMainOnesCornerAndBelowItInATallWindow() {
        // A wide map fills the area, so the small picture lies on it: 0.3 of the shorter side.
        let wide = layout(CGSize(width: 1376, height: 1032)), broad = PadPicture(id: "broad", name: "", size: wide.free.size)
        let slots = PadPictureLayout.slots([broad, small], in: wide)
        XCTAssertEqual(slots[0].fit.width, wide.free.width, accuracy: 1e-6)
        XCTAssertEqual(slots[1].fit.width, 0.3 * min(wide.free.width, wide.free.height), accuracy: 1e-6)
        XCTAssertEqual(slots[1].fit.maxX, slots[0].fit.maxX - 10, accuracy: 1e-6)
        XCTAssertEqual(slots[1].fit.minY, slots[0].fit.minY + 10, accuracy: 1e-6)
        let tall = PadPictureLayout.slots([mean, small], in: layout(CGSize(width: 834, height: 1210)))
        XCTAssertGreaterThanOrEqual(tall[1].fit.minY, tall[0].fit.maxY + 12 - 1e-6)
    }

    func testAStripIsAsWideAsTheAreaAndAtMostAGoodQuarterHigh() {
        let layout = layout(CGSize(width: 1032, height: 1376)), slots = PadPictureLayout.slots([mean, small, overview], in: layout)
        XCTAssertEqual(slots[2].fit.width, layout.free.width, accuracy: 1e-6)
        XCTAssertLessThanOrEqual(slots[2].fit.height, 0.275 * layout.free.height + 1e-6)
        XCTAssertEqual(slots[2].fit.maxY, layout.free.maxY, accuracy: 1e-6)
    }

    func testASpectrumHasAThirdOfTheHeightAndItsZoomButtonsAtTheTop() {
        for window in PadFrameLayoutTests.windows {
            let layout = layout(window)
            for step in [[spectrum, map], [map, spectrum]] {
                let slots = PadPictureLayout.slots(step, in: layout), curve = slots.first { $0.id == "spectrum" }!.fit
                let isBeside = layout.free.width > 560 && layout.free.height < max(430, 0.5 * layout.free.width)
                XCTAssertGreaterThanOrEqual(isBeside ? curve.width / layout.free.width : curve.height / layout.free.height, 0.33, "\(window)")
            }
            let slots = PadPictureLayout.slots([spectrum, map], in: layout)
            let corner = PadPictureLayout.zoomCorner(slots, main: .spectrum, in: layout)
            XCTAssertEqual(corner, CGPoint(x: slots[0].fit.maxX - 10, y: slots[0].fit.minY + 10))
        }
    }

    @MainActor func testSwapGivesTheSmallPictureTheLargePlaceAndLeavesTheStrip() {
        let state = PadFrameState(), step = [mean, small, overview]
        state.swap(step)
        XCTAssertEqual(state.ordered(step).map(\.id), ["small", "mean", "overview"])
        XCTAssertEqual(state.ordered(step).map(\.place), [.equal, .inset, .strip])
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
                    let slots = PadPictureLayout.slots(pictures, in: layout), corner = PadPictureLayout.zoomCorner(slots, in: layout)
                    // Minus, Fit, plus and Swap: 44 + 58 + 44, 8 between, 44.
                    let buttons = CGRect(x: corner.x - 198, y: corner.y - 44, width: 198, height: 44)
                    XCTAssertTrue(layout.free.holds(buttons), "\(window) \(pictures[0].id)")
                    let isOnMain = pictures.count > 1 && slots[0].fit.height >= 130 && slots[0].fit.width >= 220
                    if isOnMain { XCTAssertTrue(slots[0].fit.holds(buttons)) } else { XCTAssertEqual(corner.x, layout.free.maxX - 10) }
                }
            }
        }
    }

    // MARK: Changed places, and a changed size

    func testTheKeyHasRoomAboveItsPictureAlsoAfterASwap() throws {
        for window in PadFrameLayoutTests.windows {
            for trayOpen in [false, true] {
                let layout = layout(window, trayOpen: trayOpen, key: true)
                for (main, second) in [(map, pattern), (strip, pattern), (scan, mean)] {
                    for shown in [[main, second], [second, main]] {
                        let slots = PadPictureLayout.slots(shown, keyed: main.id, in: layout)
                        let keyed = try XCTUnwrap(slots.first { $0.id == main.id }), other = try XCTUnwrap(slots.first { $0.id == second.id })
                        for zoom in [1, 3, 20] as [CGFloat] {
                            let key = PadPictureLayout.key(above: keyed.visible(zoom: zoom), in: layout)
                            XCTAssertGreaterThanOrEqual(key.minY, 78)
                            let overlap = CGRect(x: keyed.visible(zoom: zoom).minX, y: key.minY, width: keyed.visible(zoom: zoom).width, height: key.height)
                                .intersection(other.cell)
                            XCTAssertTrue(overlap.isNull || overlap.width < 0.001 || overlap.height < 0.001, "\(window) \(main.id): \(overlap)")
                        }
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
