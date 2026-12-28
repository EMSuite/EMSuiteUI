//
//  CanvasSeriesTests.swift
//  Role: every made-up series of a hand and a Pencil leaves exactly the marks it must, at the fit and zoomed in.
//

import CoreGraphics
import ShellControls
import XCTest
@testable import ShellCanvas

nonisolated final class CanvasSeriesTests: XCTestCase {
    private static let pane = CGSize(width: 800, height: 700)

    @MainActor
    private func canvas(zoom: CGFloat) -> CanvasModel {
        let model = CanvasModel(image: CGSize(width: 4096, height: 3072), tool: CanvasSeries.tool)
        model.setPane(Self.pane)
        if zoom != 1 { model.zoom.update { $0.step(by: zoom, in: model.geometry.box) } }
        return model
    }

    private func assertNear(_ a: CGPoint?, _ b: CGPoint?, _ message: String, line: UInt = #line) {
        guard let a, let b else { return XCTFail("a point is missing: \(message)", line: line) }
        XCTAssertLessThanOrEqual(hypot(a.x - b.x, a.y - b.y), 0.5, "\(a) and \(b): \(message)", line: line)
    }

    @MainActor
    func testEachSeriesLeavesExactlyItsMarks() {
        let (start, end) = CanvasSeries.ends(in: Self.pane)
        for series in CanvasSeries.allCases {
            for zoom in [1, 3] as [CGFloat] {
                let name = "\(series) at zoom \(zoom)"
                let model = canvas(zoom: zoom)
                let before = model.geometry
                var changes = 0
                model.onChange = { _ in changes += 1 }
                for step in series.events(in: Self.pane) { model.handle(step.event) }
                XCTAssertEqual(model.marks.count, series.marks, name)
                XCTAssertEqual(changes, series.marks, name)
                XCTAssertFalse(model.touch.isActive, name)
                if series == .zoomUnderPencil {
                    XCTAssertGreaterThan(model.geometry.zoom, before.zoom * 1.5, name)
                } else {
                    XCTAssertEqual(model.geometry, before, "\(name): the hand moved the picture")
                }
                guard series.marks == 1 else { continue }
                // Both ends lie on the pixels that were under the tip when it was there.
                assertNear(model.marks.first?.points.first, before.pixel(at: start), name)
                if series == .liftOutside {
                    XCTAssertEqual(model.marks.first?.points.last?.x ?? 0, min(before.pixel(at: CGPoint(x: 960, y: 315))?.x ?? 0, 4096), accuracy: 0.5, name)
                } else {
                    assertNear(model.marks.first?.points.last, model.geometry.pixel(at: end), name)
                }
            }
        }
    }

    @MainActor
    func testHoverShowsThePlaceAndLeavesNoTrace() {
        let model = canvas(zoom: 1)
        let hover = CanvasHover(source: .pencil, location: CGPoint(x: 400, y: 300), height: 0.5)
        model.handle(.hovered(hover))
        XCTAssertEqual(model.hover, hover)
        XCTAssertEqual(model.focus, model.geometry.pixel(at: hover.location))
        model.handle(.hovered(CanvasHover(source: .pencil, location: CGPoint(x: 400, y: 10))))
        XCTAssertNil(model.hover, "beside the picture")
        model.handle(.hovered(nil))
        XCTAssertNil(model.focus)
        XCTAssertEqual(model.marks, [])
    }

    @MainActor
    func testACorrectionAfterTheLiftChangesNothing() {
        let model = canvas(zoom: 1)
        var first = CanvasContact(id: 1, source: .pencil, location: CGPoint(x: 300, y: 300), estimate: 3)
        model.handle(.began(first))
        model.handle(.ended(CanvasContact(id: 1, source: .pencil, location: CGPoint(x: 400, y: 300))))
        let marks = model.marks
        first.location.x += 50
        model.handle(.corrected(first))
        XCTAssertEqual(model.marks, marks)
    }

    @MainActor
    func testACorrectionMovesOnePointOfAFreehandPath() {
        let model = canvas(zoom: 1)
        model.tool = .outline
        model.handle(.began(CanvasContact(id: 1, source: .pencil, location: CGPoint(x: 300, y: 300))))
        model.handle(.moved(CanvasContact(id: 1, source: .pencil, location: CGPoint(x: 350, y: 300), estimate: 4)))
        model.handle(.moved(CanvasContact(id: 1, source: .pencil, location: CGPoint(x: 400, y: 300))))
        model.handle(.corrected(CanvasContact(id: 1, source: .pencil, location: CGPoint(x: 350, y: 310), estimate: 4)))
        let geometry = model.geometry
        let path = model.touch.live?.points ?? []
        XCTAssertEqual(path.count, 3)
        for (point, expected) in zip(path, [CGPoint(x: 300, y: 300), CGPoint(x: 350, y: 310), CGPoint(x: 400, y: 300)]) {
            assertNear(point, geometry.pixel(at: expected), "path")
        }
    }
}
