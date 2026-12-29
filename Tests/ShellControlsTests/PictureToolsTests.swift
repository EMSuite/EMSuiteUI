//
//  PictureToolsTests.swift
//  The picture's tool strip and zoom buttons (EMSuiteUI#304): the words a tool says, the buttons' zoom, and the footer keeping clear.
//

import SwiftUI
import XCTest
@testable import ShellControls

nonisolated final class PictureToolsTests: XCTestCase {

    // MARK: A tool's words

    @MainActor func testAShortcutReadsAsTheMenusWriteIt() {
        XCTAssertEqual(PictureToolShortcut.text(KeyboardShortcut("2", modifiers: [.command, .control])), "\u{2303}\u{2318}2")
        XCTAssertEqual(PictureToolShortcut.text(KeyboardShortcut("s", modifiers: [])), "S")
        XCTAssertEqual(PictureToolShortcut.text(KeyboardShortcut(.space, modifiers: [.command, .shift, .option])),
                       "\u{2325}\u{21E7}\u{2318}Space")
    }

    @MainActor func testTheTooltipNamesTheToolItsKeyAndWhyItIsOff() {
        let spot = PictureTool(id: 1, title: "Spot", systemImage: "scope", instruction: "Click a spot to measure it.",
                               shortcut: KeyboardShortcut("2", modifiers: [.command, .control]))
        XCTAssertEqual(spot.name, "Spot tool")
        XCTAssertEqual(spot.help, "Spot tool (\u{2303}\u{2318}2). Click a spot to measure it.")
        let off = PictureTool(id: 2, title: "Tilt", systemImage: "angle", name: "Tilt", instruction: "Drag to tilt.",
                              disabledReason: "The pattern has no centre.")
        XCTAssertEqual(off.help, "Tilt. Drag to tilt. Off: The pattern has no centre.")
    }

    // MARK: The zoom buttons

    /// The pointer is on the button, which lies over the picture's corner: the step must not zoom about it.
    @MainActor func testAButtonStepsAboutTheCentreWhereverThePointerIs() {
        let model = PaneZoomModel()
        model.box = CGSize(width: 400, height: 300)
        model.pointer = CGPoint(x: 390, y: 290)
        model.stepAboutCentre(2)
        XCTAssertEqual(model.state.zoom, 2)
        XCTAssertEqual(model.state.offset, .zero)
    }

    @MainActor func testTheButtonsTurnOffAtTheirLimits() {
        let model = PaneZoomModel()
        model.box = CGSize(width: 400, height: 300)
        XCTAssertTrue(model.isFitted)
        XCTAssertTrue(model.canZoomIn && model.canZoomOut())
        XCTAssertFalse(model.canZoomOut(to: 1), "the maps never go below the fit, so Zoom Out is off there")
        for _ in 0..<10 { model.stepAboutCentre(2) }
        XCTAssertFalse(model.canZoomIn)
        XCTAssertFalse(model.isFitted)
        for _ in 0..<20 { model.stepAboutCentre(0.5) }
        XCTAssertFalse(model.canZoomOut())
        model.fit()
        XCTAssertTrue(model.isFitted)
    }

    /// The plate is slim and lies 8 pt off the pane's corner; each button still takes 44 pt, and the plate's leading side is the target's, so
    /// a spot beside it can be clicked. Mutation: a plate as high as the targets, or a gap that takes no press - red.
    @MainActor func testTheButtonsPlateIsSlimAndTheirTargetsAreNot() {
        let reach = PictureZoomPlate.reach, target = PictureControlMetrics.target, gap = PictureControlMetrics.gap
        XCTAssertGreaterThanOrEqual(PictureZoomPlate.height + reach.top + reach.bottom, target)
        XCTAssertEqual([reach.bottom, reach.trailing], [gap, gap], "the gap to the corner belongs to the buttons")
        XCTAssertEqual(reach.leading, 0)
        XCTAssertLessThanOrEqual(reach.top, gap, "little of the picture above the plate")
        // Three buttons in the corner of a pane of 400 by 300: each as wide as a target on the plate, so that Fit stands in its middle, and
        // the last one reaches over the gap to the corner.
        let plate = PictureZoomPlate.plate(in: CGRect(x: 400 - 3 * target - gap, y: 300 - target, width: 3 * target + gap, height: target))
        XCTAssertEqual(plate, CGRect(x: 260, y: 264, width: 132, height: 28))
        XCTAssertEqual(PictureControlMetrics.zoomCorner, CGSize(width: 400 - plate.minX + gap, height: 300 - plate.minY + gap), "the plate with the gap round it")
    }

    // MARK: The footer keeps clear of the buttons

    private let bar = CGSize(width: 90, height: 20)
    private let legend = CGSize(width: 146, height: 34)

    /// The placement in a footer `width` wide whose bottom-right corner holds the buttons (140 by 52).
    @MainActor private func cleared(width: CGFloat, obstacle: CGRect?) -> PaneFooterLayout.Placement {
        PaneFooterLayout.clearing(PaneFooterLayout.placement(width: width, leading: bar, trailing: legend),
                                  leading: bar, trailing: legend, obstacle: obstacle)
    }

    @MainActor func testWithoutButtonsNothingMoves() {
        XCTAssertEqual(cleared(width: 400, obstacle: nil), PaneFooterLayout.placement(width: 400, leading: bar, trailing: legend))
    }

    @MainActor func testTheColourKeyMovesAboveTheButtonsAndTheScaleBarStays() {
        let p = cleared(width: 400, obstacle: CGRect(x: 260, y: -52, width: 140, height: 52))
        XCTAssertEqual(p.leading, CGPoint(x: 0, y: 14))
        // The buttons' top is 52 above the footer's bottom (y 34), so at -18; 8 clear of it, 34 high.
        XCTAssertEqual(p.trailing, CGPoint(x: 254, y: -60))
    }

    @MainActor func testInANarrowPaneTheScaleBarMovesTooAndTheKeyStaysAboveIt() {
        let p = cleared(width: 200, obstacle: CGRect(x: 60, y: -52, width: 140, height: 52))
        // Stacked, 60 high: the buttons' top is at 8. The bar clears it, then the key clears the bar.
        XCTAssertEqual(p.leading, CGPoint(x: 0, y: -20))
        XCTAssertEqual(p.trailing, CGPoint(x: 54, y: -60))
    }

    /// A wide picture in a tall pane ends well above the buttons.
    @MainActor func testAPictureThatEndsAboveTheButtonsMovesNothing() {
        XCTAssertEqual(cleared(width: 400, obstacle: CGRect(x: 260, y: 80, width: 140, height: 52)),
                       PaneFooterLayout.placement(width: 400, leading: bar, trailing: legend))
    }
}
