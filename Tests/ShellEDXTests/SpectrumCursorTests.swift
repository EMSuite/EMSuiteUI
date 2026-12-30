// The energy a finger reads on the spectrum, and the results' value and σ on two lines.

import CoreGraphics
import ShellEDXModel
import XCTest
@testable import ShellSpectroscopy

nonisolated final class SpectrumCursorTests: XCTestCase {
    private let window = 2.0...6.0

    func testATapFindsItsEnergyAndTheCursorItsPlace() throws {
        let energy = try XCTUnwrap(SpectrumCursor.energy(at: 152, left: 52, width: 400, window: window))
        XCTAssertEqual(energy, 3, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(SpectrumCursor.position(of: energy, left: 52, width: 400, window: window)), 152, accuracy: 1e-9)
        XCTAssertNil(SpectrumCursor.energy(at: 40, left: 52, width: 400, window: window), "on the counts axis")
        XCTAssertNil(SpectrumCursor.position(of: 7, left: 52, width: 400, window: window), "outside the window it is not drawn")
        XCTAssertEqual(SpectrumCursor.draggedEnergy(at: 900, left: 52, width: 400, window: window), 6)
        XCTAssertEqual(SpectrumCursor.draggedEnergy(at: -5, left: 52, width: 400, window: window), 2)
    }

    func testADragNearTheCursorTakesHoldOfIt() {
        func held(_ x: CGFloat, y: CGFloat = 100, cursor: Double? = 3) -> Bool {
            SpectrumCursor.isHeld(cursor: cursor, start: CGPoint(x: x, y: y), bottom: 264, left: 52, width: 400, window: window)
        }
        XCTAssertTrue(held(152, y: 270), "the knob's lower half")
        XCTAssertFalse(held(152, y: 280), "the axis under it zooms")
        XCTAssertTrue(held(152))
        XCTAssertTrue(held(176))
        XCTAssertFalse(held(177))
        XCTAssertFalse(held(152, cursor: nil))
        XCTAssertFalse(held(452, cursor: 6.5), "a cursor out of sight holds no drag")
    }

    func testTheCursorStepsInsideTheWindow() {
        XCTAssertEqual(SpectrumCursor.stepped(nil, up: true, window: window), 4)
        XCTAssertEqual(SpectrumCursor.stepped(4, up: true, window: window), 4.08, accuracy: 1e-12)
        XCTAssertEqual(SpectrumCursor.stepped(2.01, up: false, window: window), 2)
    }

    func testTheReadingIsTheChannelsCounts() throws {
        let plot = EDXPlot(energyStart: 0, energyStep: 0.01, data: (0..<200).map(Double.init))
        let reading = try XCTUnwrap(SpectrumCursor.reading(at: 1.487, in: plot))
        XCTAssertTrue(reading.energy.hasSuffix(" keV"))
        XCTAssertEqual(reading.counts, "149 counts")
        XCTAssertNil(SpectrumCursor.reading(at: 2.0, in: plot))
        XCTAssertNil(SpectrumCursor.reading(at: -0.01, in: plot))
    }

    func testTheEnergyAxisCanTakeMoreRoomThanIsDrawn() {
        // The drawn margin is wider on iPad, where the numbers are larger: the point is a little over it on either.
        let size = CGSize(width: 400, height: 300), drawn = EDXSpectrumView.bottom, point = CGPoint(x: 200, y: size.height - drawn - 4)
        XCTAssertEqual(EDXSpectrumDrag.zone(start: point, size: size), .plot)
        XCTAssertEqual(EDXSpectrumDrag.zone(start: point, size: size, axisHeight: drawn + 8), .energyAxis)
    }

    func testValueAndSigma() {
        XCTAssertEqual(ValueAndSigma("12.35 \u{00B1} 0.56").value, "12.35")
        XCTAssertEqual(ValueAndSigma("12.35 \u{00B1} 0.56").sigma, "\u{00B1} 0.56")
        XCTAssertNil(ValueAndSigma("–").sigma)
    }

    func testADoubleTapZoomsInAboutThePointAndOutAgain() {
        var view = MapViewTransform()
        let size = CGSize(width: 400, height: 200), tap = CGPoint(x: 300, y: 50)
        let before = view.contentPoint(forTile: tap, in: size)
        view.zoomByDoubleTap(at: tap, in: size)
        XCTAssertEqual(view.zoom, 4)
        let after = view.contentPoint(forTile: tap, in: size)
        XCTAssertEqual(after.x, before.x, accuracy: 1e-9)
        XCTAssertEqual(after.y, before.y, accuracy: 1e-9)
        view.zoomByDoubleTap(at: tap, in: size)
        XCTAssertTrue(view.isFit)
    }
}
