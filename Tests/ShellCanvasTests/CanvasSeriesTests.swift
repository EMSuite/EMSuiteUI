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
    private func canvas(zoom: CGFloat, tool: CanvasShape = .line) -> CanvasModel {
        let model = CanvasModel(image: CGSize(width: 4096, height: 3072), tool: tool)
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
            // With "Only Draw with Apple Pencil" too; a finger's own stroke is then no stroke.
            for (zoom, fingersDraw) in [(1, true), (3, true), (1, false), (3, false)] as [(CGFloat, Bool)] where fingersDraw || series != .finger {
                let name = "\(series) at zoom \(zoom), fingers draw: \(fingersDraw)"
                let model = canvas(zoom: zoom, tool: series.tool)
                model.fingersDraw = fingersDraw
                let before = model.geometry
                var changes = 0, palettes = 0
                model.onPalette = { _ in palettes += 1 }
                model.onChange = { _ in changes += 1 }
                for step in series.events(in: Self.pane) { model.handle(step.event) }
                XCTAssertEqual(model.marks.count, series.marks, name)
                XCTAssertEqual(changes, series.marks, name)
                XCTAssertFalse(model.touch.isActive, name)
                XCTAssertEqual(palettes, series == .squeeze ? 1 : 0, name)
                XCTAssertEqual(model.tool, series.tool, name)
                if series == .zoomUnderPencil || series == .zoomWhileDrawing {
                    XCTAssertGreaterThan(model.geometry.zoom, before.zoom * 1.5, name)
                } else {
                    XCTAssertEqual(model.geometry, before, "\(name): the hand moved the picture")
                }
                guard series.marks == 1 else { continue }
                // Both ends lie on the pixels that were under the tip when it was there.
                assertNear(model.marks.first?.points.first, before.pixel(at: start), name)
                if series == .liftOutside {
                    XCTAssertEqual(model.marks.first?.points.last?.x ?? 0, min(before.pixel(at: CGPoint(x: 960, y: 315))?.x ?? 0, 4096), accuracy: 0.5, name)
                } else if series == .angle {
                    assertNear(model.marks.first?.points[1], before.pixel(at: end), name)
                    assertNear(model.marks.first?.points.last, before.pixel(at: CanvasSeries.tap(in: Self.pane)), name)
                } else {
                    assertNear(model.marks.first?.points.last, model.geometry.pixel(at: end), name)
                }
            }
        }
    }

    /// Every freehand point drawn during the zoom lies on the pixel that was under the tip at that moment.
    @MainActor
    func testAFreehandPathDrawnDuringTheZoomLiesUnderTheTip() {
        let model = canvas(zoom: 1)
        model.tool = .outline
        var expected: [CGPoint] = []
        for step in CanvasSeries.zoomWhileDrawing.events(in: Self.pane) {
            if case .ended(let contact) = step.event, contact.source == .pencil { break }
            model.handle(step.event)
            switch step.event {
            case .began(let contact) where contact.source == .pencil, .moved(let contact) where contact.source == .pencil:
                expected.append(model.geometry.pixel(at: contact.location) ?? .zero)
            default: break
            }
        }
        let path = model.touch.live?.points ?? []
        XCTAssertEqual(path.count, expected.count)
        for (point, pixel) in zip(path, expected) { assertNear(point, pixel, "path") }
    }

    @MainActor
    func testAPressDoesWhatThePersonChose() {
        let model = canvas(zoom: 1)
        var places: [CGPoint?] = []
        model.onPalette = { places.append($0) }
        func press(_ wish: CanvasPencilPress.Wish, at place: CGPoint? = nil) {
            model.handle(.pressed(CanvasPencilPress(.doubleTap, wish: wish, location: place)))
        }
        press(.previousTool)
        XCTAssertEqual(model.tool, .line, "there was none before")
        model.tool = .spot
        press(.previousTool)
        XCTAssertEqual(model.tool, .line)
        press(.previousTool)
        XCTAssertEqual(model.tool, .spot)
        press(.eraser)
        XCTAssertNil(model.tool, "the tool is put down")
        press(.eraser)
        XCTAssertEqual(model.tool, .spot, "and taken up again")
        press(.nothing)
        XCTAssertEqual(model.tool, .spot)
        press(.palette, at: CGPoint(x: 5, y: 6))
        model.handle(.hovered(CanvasHover(source: .pencil, location: CGPoint(x: 400, y: 300), height: 0.5)))
        press(.palette)
        XCTAssertEqual(places, [CGPoint(x: 5, y: 6), CGPoint(x: 400, y: 300)])
        XCTAssertEqual(model.marks, [])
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
