//
//  CanvasCoverTests.swift
//  Role: a mark's number and buttons beside something the app lays over the picture, such as its zoom buttons in the lower right corner.
//

import CoreGraphics
import ShellControls
import XCTest
@testable import ShellCanvas

nonisolated final class CanvasCoverTests: XCTestCase {
    private let pane = CGSize(width: 800, height: 800)
    private let zoomButtons = CGRect(x: 640, y: 740, width: 148, height: 48)
    private let word = CGSize(width: 70, height: 22), actions = CGSize(width: 96, height: 44)

    private func geometry(covered: [CGRect]) -> CanvasGeometry { CanvasGeometry(image: pane, pane: pane, covered: covered) }

    /// A line and a box that end near the corner. Red under: a place that knows the pane's edge alone, or the covers of the text and not of
    /// the buttons.
    func testTheNumberAndTheButtonsKeepOffTheZoomButtons() throws {
        let marks = [CanvasMark(shape: .line, points: [CGPoint(x: 660, y: 700), CGPoint(x: 780, y: 730)]),
                     CanvasMark(shape: .rectangle, points: [CGPoint(x: 600, y: 600), CGPoint(x: 780, y: 720)]),
                     CanvasMark(shape: .spot, points: [CGPoint(x: 700, y: 730)])]
        for mark in marks {
            let bare = geometry(covered: []), here = geometry(covered: [zoomButtons])
            let before = [CanvasPlace.value(word, beside: mark, in: bare), CanvasPlace.buttons(actions, value: word, beside: mark, in: bare)].compactMap(\.self)
            XCTAssertTrue(before.contains { $0.intersects(zoomButtons) }, "\(mark.shape): nothing to keep off")
            let text = try XCTUnwrap(CanvasPlace.value(word, beside: mark, in: here))
            let buttons = try XCTUnwrap(CanvasPlace.buttons(actions, value: word, beside: mark, in: here))
            XCTAssertFalse(text.intersects(zoomButtons), "\(mark.shape) \(text)")
            XCTAssertFalse(buttons.intersects(zoomButtons), "\(mark.shape) \(buttons)")
            XCTAssertFalse(buttons.intersects(text), "\(mark.shape) \(buttons) \(text)")
        }
    }

    /// Wherever the mark is and whatever its size. Red under: a last resort that forgets the cover, leaves the clear
    /// part, or puts the buttons on the number to keep them off the cover.
    func testNothingEverStandsUnderTheZoomButtons() {
        var random = SplitMix(state: 7)
        let here = geometry(covered: [zoomButtons]), whole = CGRect(origin: .zero, size: pane)
        for shape in [CanvasShape.line, .rectangle, .spot, .angle, .ellipse] {
            for _ in 0..<2000 {
                let points = (0..<(shape == .spot ? 1 : shape == .angle ? 3 : 2)).map { _ in
                    CGPoint(x: random.next(in: 300...800), y: random.next(in: 300...800))
                }
                let mark = CanvasMark(shape: shape, points: points)
                let text = CanvasPlace.value(word, beside: mark, in: here), buttons = CanvasPlace.buttons(actions, value: word, beside: mark, in: here)
                if let bare = CanvasPlace.buttons(actions, value: word, beside: mark, in: geometry(covered: [])), bare.intersects(zoomButtons),
                   let text, let buttons {
                    XCTAssertFalse(buttons.intersects(text), "\(shape) \(points)")
                }
                for place in [text, buttons] {
                    guard let place else { XCTFail("no place for \(mark)"); continue }
                    XCTAssertFalse(place.intersects(zoomButtons), "\(shape) \(points)")
                    XCTAssertTrue(whole.contains(place), "\(shape) \(points)")
                }
            }
        }
    }

    /// Lines all over that corner: 11 of 14,520 places have no choice but a handle, 215 when nobody looks. Red under: a last resort that does not look.
    func testKeepingOffTheCoverSeldomHidesAHandle() {
        let here = geometry(covered: [zoomButtons])
        var hidden = 0
        for x in stride(from: 600.0, through: 800, by: 20) {
            for y in stride(from: 600.0, through: 800, by: 20) {
                for (width, height) in [40.0, 80, 120, 160, 200].flatMap({ w in [20.0, 40, 60, 80, 100, 120].map { (w, $0) } }) {
                    for points in [[CGPoint(x: x - width, y: y), CGPoint(x: x, y: y - height)], [CGPoint(x: x - width, y: y - height), CGPoint(x: x, y: y)]] {
                        let mark = CanvasMark(shape: .line, points: points)
                        let places = [CanvasPlace.value(word, beside: mark, in: here), CanvasPlace.buttons(actions, value: word, beside: mark, in: here)]
                        hidden += places.compactMap(\.self).count { place in mark.handles.contains(where: place.insetBy(dx: -7, dy: -7).contains) }
                    }
                }
            }
        }
        XCTAssertLessThan(hidden, 40)
    }

    /// Zoom buttons and a row of others above them, and one along each edge: there is room elsewhere. Red under: places beside one cover alone.
    func testCoversThatMeetInACornerHideNothing() {
        var random = SplitMix(state: 11)
        for covers in [[CGRect(x: 0, y: 740, width: 800, height: 60), CGRect(x: 740, y: 0, width: 60, height: 800)],
                       [zoomButtons, CGRect(x: 700, y: 600, width: 100, height: 140)]] {
            let here = geometry(covered: covers)
            for _ in 0..<2000 {
                let points = (0..<2).map { _ in CGPoint(x: random.next(in: 500...800), y: random.next(in: 500...800)) }
                let mark = CanvasMark(shape: .line, points: points)
                for place in [CanvasPlace.value(word, beside: mark, in: here), CanvasPlace.buttons(actions, value: word, beside: mark, in: here)].compactMap(\.self) {
                    XCTAssertFalse(covers.contains(where: place.intersects), "\(points) \(place)")
                }
            }
        }
    }

    /// Red under: marks far from the cover that move because there is one.
    func testAMarkElsewhereIsAsItWas() {
        let mark = CanvasMark(shape: .rectangle, points: [CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 200)])
        XCTAssertEqual(CanvasPlace.value(word, beside: mark, in: geometry(covered: [zoomButtons])),
                       CanvasPlace.value(word, beside: mark, in: geometry(covered: [])))
        XCTAssertEqual(CanvasPlace.buttons(actions, value: word, beside: mark, in: geometry(covered: [zoomButtons])),
                       CanvasPlace.buttons(actions, value: word, beside: mark, in: geometry(covered: [])))
    }

    /// The zoom buttons come and go while the picture stays. Red under: a cover that is taken only with another pane, or that moves the picture.
    @MainActor
    func testACoverThatChangesReachesTheGeometryAndLeavesTheZoom() {
        let model = CanvasModel(image: pane)
        model.setPane(pane)
        model.zoom.update { $0.step(by: 3, in: pane, anchor: CGPoint(x: 100, y: 50)) }
        let zoom = model.zoom.state
        model.setPane(pane, covered: [zoomButtons])
        XCTAssertEqual(model.geometry.covered, [zoomButtons])
        XCTAssertEqual(model.zoom.state, zoom)
        XCTAssertEqual(model.geometry.loupe(at: .zero, size: 120, magnification: 2).covered, [])
        model.setPane(pane)
        XCTAssertEqual(model.geometry.covered, [])
    }
}

private nonisolated struct SplitMix {
    var state: UInt64
    mutating func next(in range: ClosedRange<Double>) -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return range.lowerBound + Double((z ^ (z >> 31)) >> 11) / Double(1 << 53) * (range.upperBound - range.lowerBound)
    }
}
