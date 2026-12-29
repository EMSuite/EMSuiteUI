//
//  CanvasModelTests.swift
//  Role: drawing, handles, zooming and their mix, driven with made-up finger, Pencil and pointer events at several zooms.
//

import CoreGraphics
import ShellControls
import XCTest
@testable import ShellCanvas

nonisolated final class CanvasModelTests: XCTestCase {
    /// A 4096 by 3072 picture in an iPad's pane: 5.12 pixels per point at the fit.
    @MainActor
    private func canvas(_ tool: CanvasShape? = nil, zoom: CGFloat = 1, marks: [CanvasMark] = []) -> CanvasModel {
        let model = CanvasModel(image: CGSize(width: 4096, height: 3072), marks: marks, tool: tool)
        model.setPane(CGSize(width: 800, height: 700))
        if zoom != 1 { model.zoom.update { $0.step(by: zoom, in: model.geometry.box, anchor: CGPoint(x: 60, y: -40)) } }
        return model
    }

    private func finger(_ id: Int, _ x: CGFloat, _ y: CGFloat) -> CanvasContact { CanvasContact(id: id, source: .finger, location: CGPoint(x: x, y: y)) }
    private func pencil(_ x: CGFloat, _ y: CGFloat) -> CanvasContact { CanvasContact(id: 99, source: .pencil, location: CGPoint(x: x, y: y)) }

    @MainActor
    private func drag(_ model: CanvasModel, _ from: CanvasContact, to end: CGPoint, steps: Int = 8) {
        model.began(from)
        for step in 1...steps {
            var contact = from
            let t = CGFloat(step) / CGFloat(steps)
            contact.location = CGPoint(x: from.location.x + (end.x - from.location.x) * t, y: from.location.y + (end.y - from.location.y) * t)
            model.moved(contact)
        }
        var last = from
        last.location = end
        model.ended(last)
    }

    private func assertNear(_ a: CGPoint?, _ b: CGPoint?, _ tolerance: CGFloat, _ message: String = "", line: UInt = #line) {
        guard let a, let b else { return XCTFail("a point is missing. \(message)", line: line) }
        XCTAssertLessThanOrEqual(hypot(a.x - b.x, a.y - b.y), tolerance, "\(a) and \(b). \(message)", line: line)
    }

    // MARK: Geometry

    @MainActor
    func testPointAndPixelAreInverseAtEveryZoom() {
        for zoom in [0.5, 1, 2, 7.3, 64] as [CGFloat] {
            let geometry = canvas(zoom: zoom).geometry
            let pixel = CGPoint(x: 1234.25, y: 987.75)
            assertNear(geometry.pixel(at: geometry.point(ofPixel: pixel)), pixel, 1e-6, "zoom \(zoom)")
        }
    }

    @MainActor
    func testTheFitCentresThePicture() {
        let geometry = canvas().geometry
        assertNear(geometry.point(ofPixel: .zero), CGPoint(x: 0, y: 50), 1e-9)
        assertNear(geometry.point(ofPixel: CGPoint(x: 4096, y: 3072)), CGPoint(x: 800, y: 650), 1e-9)
    }

    func testAPictureWithoutASizeHasNoPixels() {
        XCTAssertNil(CanvasGeometry(image: .zero, pane: CGSize(width: 10, height: 10)).pixel(at: .zero))
        XCTAssertNil(CanvasGeometry(image: CGSize(width: 10, height: 10), pane: .zero).pixel(at: .zero))
    }

    // MARK: Drawing

    @MainActor
    func testALineEndsWhereTheFingerDoesAtEveryZoom() {
        for zoom in [1, 2, 8, 64] as [CGFloat] {
            let model = canvas(.line, zoom: zoom)
            let geometry = model.geometry
            drag(model, finger(1, 200.5, 300), to: CGPoint(x: 531, y: 402.5))
            XCTAssertEqual(model.marks.count, 1)
            assertNear(model.marks.first?.points.first, geometry.pixel(at: CGPoint(x: 200.5, y: 300)), 0.5, "zoom \(zoom)")
            assertNear(model.marks.first?.points.last, geometry.pixel(at: CGPoint(x: 531, y: 402.5)), 0.5, "zoom \(zoom)")
            XCTAssertEqual(model.selection, model.marks.first?.id)
        }
    }

    @MainActor
    func testATapWithTheSpotToolMarksTheSpot() {
        let model = canvas(.spot, zoom: 8)
        model.began(finger(1, 333, 222))
        model.ended(finger(1, 333, 222))
        XCTAssertEqual(model.marks.first?.points.first, model.geometry.pixel(at: CGPoint(x: 333, y: 222)))
    }

    @MainActor
    func testATapWithADrawingToolLeavesNoMark() {
        let model = canvas(.rectangle)
        model.began(finger(1, 300, 300))
        model.moved(finger(1, 302, 301))
        XCTAssertFalse(model.ended(finger(1, 302, 301)))
        XCTAssertEqual(model.marks, [])
    }

    @MainActor
    func testAMarkStaysInsideThePicture() {
        let model = canvas(.rectangle)
        drag(model, finger(1, 700, 600), to: CGPoint(x: 900, y: 900))
        XCTAssertEqual(model.marks.first?.points.last, CGPoint(x: 4096, y: 3072))
    }

    @MainActor
    func testATouchBesideThePictureDrawsNothing() {
        let model = canvas(.line)
        drag(model, finger(1, 400, 10), to: CGPoint(x: 500, y: 300))
        XCTAssertEqual(model.marks, [])
    }

    @MainActor
    func testAnOutlineIsClosedAndHasFewVertices() {
        let model = canvas(.outline)
        model.began(pencil(500, 350))
        for step in 1...360 {
            let angle = CGFloat(step) * .pi / 180
            model.moved(pencil(400 + 100 * cos(angle), 350 + 100 * sin(angle)))
        }
        model.ended(pencil(500, 350))
        guard let outline = model.marks.first else { return XCTFail("no outline") }
        XCTAssertLessThan(outline.points.count, 40)
        XCTAssertGreaterThan(outline.points.count, 8)
        // Every point the Pencil drew lies within 1.5 points of the outline.
        let perPixel = model.geometry.pointsPerPixel
        for step in stride(from: 0, to: 360, by: 5) {
            let angle = CGFloat(step) * .pi / 180
            guard let pixel = model.geometry.pixel(at: CGPoint(x: 400 + 100 * cos(angle), y: 350 + 100 * sin(angle))) else { return XCTFail("no pixel") }
            XCTAssertLessThan(outline.distance(to: pixel) * perPixel, 1.6)
        }
    }

    /// Red under: the thinned outline without its way outward; at 10 points it then lost a tenth of its area.
    @MainActor
    func testAnOutlineKeepsTheAreaThatWasDrawn() {
        for radius in [10, 15, 40, 70, 200] as [CGFloat] {
            for turn in [1, -1] as [CGFloat] {
                let model = canvas(.outline)
                let (wide, high) = (radius, radius * 0.8)
                model.began(pencil(400 + wide, 350))
                for step in 1...360 {
                    let angle = turn * CGFloat(step) * .pi / 180
                    model.moved(pencil(400 + wide * cos(angle), 350 + high * sin(angle)))
                }
                model.ended(pencil(400 + wide, 350))
                let perPixel = model.geometry.pointsPerPixel
                let area = abs(CanvasMark.signedArea(model.marks.first?.points ?? [])) * perPixel * perPixel
                XCTAssertEqual(area / (.pi * wide * high), 1, accuracy: 0.005, "radius \(radius), turn \(turn)")
                XCTAssertLessThan(model.marks.first?.points.count ?? 0, 40, "radius \(radius)")
            }
        }
    }

    /// The same for a shape with corners and a bay, and one drawn round the whole picture: nothing leaves the picture.
    func testAWidenedOutlineStaysInsideThePicture() {
        let image = CGSize(width: 100, height: 80)
        let frame = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 80), CGPoint(x: 0, y: 80)]
        XCTAssertEqual(CanvasMark.widened(frame, toAreaOf: frame, limit: 2, in: image), frame)
        let bay = [CGPoint(x: 10, y: 10), CGPoint(x: 90, y: 10), CGPoint(x: 90, y: 70), CGPoint(x: 50, y: 40), CGPoint(x: 10, y: 70)]
        let drawn = [CGPoint(x: 10, y: 9), CGPoint(x: 50, y: 8), CGPoint(x: 90, y: 9)] + bay.dropFirst(2)
        for (vertices, path) in [(bay, drawn), (bay.reversed(), drawn.reversed())] {
            let widened = CanvasMark.widened(vertices, toAreaOf: path, limit: 3, in: image)
            XCTAssertEqual(CanvasMark.signedArea(widened), CanvasMark.signedArea(path), accuracy: 0.5)
            XCTAssertTrue(widened.allSatisfy { CGRect(origin: .zero, size: image).insetBy(dx: -1e-9, dy: -1e-9).contains($0) })
        }
        // One side lies on the picture's edge and cannot move out; the others make up for it.
        let edge = [CGPoint(x: 0, y: 10), CGPoint(x: 50, y: 10), CGPoint(x: 50, y: 70), CGPoint(x: 0, y: 70)]
        let bulge = [edge[0], edge[1], CGPoint(x: 56, y: 40), edge[2], edge[3]]
        let widened = CanvasMark.widened(edge, toAreaOf: bulge, limit: 3, in: image)
        XCTAssertEqual(widened.map(\.x).min(), 0)
        XCTAssertEqual(CanvasMark.signedArea(widened), CanvasMark.signedArea(bulge), accuracy: 0.5)
    }

    // MARK: Zooming

    @MainActor
    func testTwoFingersKeepTheirPixelsAtEveryZoom() {
        for zoom in [1, 2, 8, 30] as [CGFloat] {
            let model = canvas(.line, zoom: zoom)
            let before = model.geometry
            let (a, b) = (CGPoint(x: 350, y: 340), CGPoint(x: 450, y: 360))
            model.began(finger(1, a.x, a.y))
            model.began(finger(2, b.x, b.y))
            for step in 1...10 {
                let t = CGFloat(step) / 10
                model.moved(finger(1, a.x - 30 * t + 12 * t, a.y))
                model.moved(finger(2, b.x + 30 * t + 12 * t, b.y))
            }
            let after = model.geometry
            // The pixel that was under the middle of the fingers is still there: 12 points to the right.
            let middle = before.pixel(at: CGPoint(x: 400, y: 350))
            assertNear(after.pixel(at: CGPoint(x: 412, y: 350)), middle, 0.5, "zoom \(zoom)")
            XCTAssertGreaterThan(after.zoom, before.zoom * 1.5)
            model.ended(finger(1, a.x - 18, a.y))
            model.ended(finger(2, b.x + 42, b.y))
            assertNear(model.geometry.pixel(at: CGPoint(x: 412, y: 350)), middle, 0.5, "after lifting, zoom \(zoom)")
            XCTAssertEqual(model.marks, [], "two fingers draw nothing")
        }
    }

    @MainActor
    func testASecondFingerDropsTheMarkTheFirstBegan() {
        let model = canvas(.line, zoom: 2)
        model.began(finger(1, 300, 300))
        model.moved(finger(1, 340, 300))
        XCTAssertNotNil(model.touch.live)
        model.began(finger(2, 500, 300))
        XCTAssertNil(model.touch.live)
        model.ended(finger(2, 500, 300))
        // The first finger, still down, moves the picture and draws nothing.
        let before = model.geometry
        model.moved(finger(1, 350, 310))
        assertNear(model.geometry.pixel(at: CGPoint(x: 350, y: 310)), before.pixel(at: CGPoint(x: 340, y: 300)), 0.5)
        model.ended(finger(1, 350, 310))
        XCTAssertEqual(model.marks, [])
    }

    @MainActor
    func testLiftingOneOfTwoFingersDoesNotMoveThePicture() {
        let model = canvas(zoom: 3)
        model.began(finger(1, 300, 300))
        model.began(finger(2, 500, 400))
        model.moved(finger(2, 560, 430))
        let shown = model.geometry
        model.ended(finger(1, 300, 300))
        assertNear(model.geometry.point(ofPixel: .zero), shown.point(ofPixel: .zero), 1e-6)
        XCTAssertEqual(model.geometry.zoom, shown.zoom, accuracy: 1e-9)
    }

    @MainActor
    func testAThirdFingerDoesNotShiftThePicture() {
        let model = canvas(zoom: 3)
        model.began(finger(1, 300, 300))
        model.began(finger(2, 500, 400))
        let shown = model.geometry
        model.began(finger(3, 700, 600))
        model.moved(finger(3, 720, 500))
        XCTAssertEqual(model.geometry, shown)
    }

    @MainActor
    func testOneFingerMovesThePictureWithoutATool() {
        let model = canvas(zoom: 4)
        let before = model.geometry
        model.began(finger(1, 300, 300))
        model.moved(finger(1, 302, 300))
        XCTAssertEqual(model.geometry, before, "a tap's tremble does not move it")
        model.moved(finger(1, 310, 300))
        model.moved(finger(1, 360, 340))
        assertNear(model.geometry.pixel(at: CGPoint(x: 360, y: 340)), before.pixel(at: CGPoint(x: 310, y: 300)), 0.5)
        model.cancelled(finger(1, 360, 340))
        assertNear(model.geometry.pixel(at: CGPoint(x: 360, y: 340)), before.pixel(at: CGPoint(x: 310, y: 300)), 0.5, "a cancelled drag keeps its place")
    }

    // MARK: The Pencil and fingers together

    @MainActor
    func testThePencilDrawsWhileTwoFingersZoom() {
        let model = canvas(.line)
        let start = model.geometry.pixel(at: CGPoint(x: 300, y: 300))
        model.began(pencil(300, 300))
        model.moved(pencil(420, 330))
        model.began(finger(1, 500, 400))
        model.began(finger(2, 600, 400))
        model.moved(finger(1, 440, 410))
        model.moved(finger(2, 660, 410))
        XCTAssertGreaterThan(model.geometry.zoom, 2)
        // The start stays on its pixel, the end under the resting tip.
        assertNear(model.touch.live?.points.first, start, 1e-6)
        assertNear(model.touch.live?.points.last, model.geometry.pixel(at: CGPoint(x: 420, y: 330)), 0.5)
        model.ended(finger(1, 440, 410))
        model.ended(finger(2, 660, 410))
        model.moved(pencil(500, 380))
        let end = model.geometry.pixel(at: CGPoint(x: 500, y: 380))
        model.ended(pencil(500, 380))
        XCTAssertEqual(model.marks.count, 1)
        assertNear(model.marks.first?.points.first, start, 1e-6)
        assertNear(model.marks.first?.points.last, end, 0.5)
    }

    @MainActor
    func testAFreehandOutlineTakesNoPointsFromTheZoom() {
        let model = canvas(.outline)
        model.began(pencil(300, 300))
        model.moved(pencil(350, 300))
        let path = model.touch.live?.points
        model.began(finger(1, 500, 400))
        model.began(finger(2, 600, 400))
        model.moved(finger(2, 700, 400))
        XCTAssertEqual(model.touch.live?.points, path)
    }

    @MainActor
    func testARestingHandNeitherDrawsNorMovesThePicture() {
        let model = canvas(.line, zoom: 4)
        let before = model.geometry
        model.began(pencil(300, 300))
        model.began(finger(1, 500, 600))
        model.moved(finger(1, 530, 640))
        model.moved(pencil(400, 300))
        model.ended(pencil(400, 300))
        model.moved(finger(1, 560, 640))
        XCTAssertEqual(model.geometry, before)
        XCTAssertEqual(model.marks.count, 1)
    }

    /// Red under: `penLands()`; the hand then panned the picture under the stroke, and with the Move tool a still hand zoomed it.
    @MainActor
    func testAHandThatLandedFirstDoesNothingWhileThePencilWorks() {
        for tool in [CanvasShape.line, nil] {
            let model = canvas(tool, zoom: 4), alone = canvas(tool, zoom: 4)
            for model in [model, alone] { model.fingersDraw = false }
            let before = model.geometry
            model.began(finger(1, 500, 600))
            model.moved(finger(1, 502, 600))
            for model in [model, alone] {
                model.began(pencil(300, 300))
                for step in 1...10 {
                    let t = CGFloat(step) / 10
                    if model !== alone { model.moved(finger(1, 502 + 30 * t, 600 + 20 * t)) }
                    model.moved(pencil(300 + 100 * t, 300))
                }
                model.ended(pencil(400, 300))
            }
            model.ended(finger(1, 532, 620))
            XCTAssertEqual(model.geometry, alone.geometry, "tool \(String(describing: tool))")
            guard tool == .line else { XCTAssertNotEqual(model.geometry, before, "the Pencil moves the picture"); continue }
            XCTAssertEqual(model.geometry, before)
            XCTAssertEqual(model.marks.first?.points, alone.marks.first?.points)
        }
    }

    /// Two fingers that are zooming when the Pencil lands go on.
    @MainActor
    func testAZoomGoesOnWhenThePencilLands() {
        let model = canvas(.line)
        model.began(finger(1, 350, 350))
        model.began(finger(2, 450, 350))
        model.moved(finger(1, 325, 350))
        model.moved(finger(2, 475, 350))
        model.began(pencil(300, 500))
        model.moved(finger(1, 300, 350))
        model.moved(finger(2, 500, 350))
        XCTAssertEqual(model.geometry.zoom, 2, accuracy: 1e-6)
    }

    @MainActor
    func testThePencilTakesOverFromTheHandThatLandedFirst() {
        let model = canvas(.line, zoom: 4)
        let before = model.geometry
        model.began(finger(1, 500, 600))
        model.moved(finger(1, 520, 610))
        model.began(pencil(300, 300))
        model.moved(finger(1, 540, 630))
        model.moved(pencil(400, 310))
        model.ended(pencil(400, 310))
        model.ended(finger(1, 540, 630))
        XCTAssertEqual(model.geometry, before)
        XCTAssertEqual(model.marks.count, 1)
        assertNear(model.marks.first?.points.first, before.pixel(at: CGPoint(x: 300, y: 300)), 0.5)
    }

    /// Red under: a grip the Pencil takes over from the finger; a tap that trembles then shifted the picture.
    @MainActor
    func testAPencilBesideAFingerThatMovedThePictureCanStillTap() {
        let model = canvas(zoom: 4)
        model.began(finger(1, 500, 600))
        model.moved(finger(1, 540, 600))
        let before = model.geometry
        model.began(pencil(300, 300))
        model.moved(pencil(302, 302))
        XCTAssertEqual(model.geometry, before)
        model.moved(pencil(310, 300))
        model.moved(pencil(320, 300))
        XCTAssertNotEqual(model.geometry, before, "a drag moves it")
    }

    /// Red under: `fingers.hasPen`; the hand took the selected mark, or drew one, while the Pencil moved the picture.
    @MainActor
    func testAHandThatLandsWhileThePencilMovesThePictureChangesNoMark() {
        let box = CanvasMark(shape: .rectangle, points: [CGPoint(x: 1900, y: 1400), CGPoint(x: 2100, y: 1600)])
        for tool in [nil, CanvasShape.line] {
            let model = canvas(tool, marks: [box])
            model.selection = box.id
            let corner = model.geometry.point(ofPixel: box.points[0]), side = model.geometry.point(ofPixel: CGPoint(x: 2000, y: 1400))
            for (id, start) in [corner, side, CGPoint(x: 200, y: 400)].enumerated() {
                // Outside the picture (its top is at 50 pt), where the Pencil moves it with a tool in hand too.
                model.began(pencil(400, 10))
                model.moved(pencil(400, 20))
                model.began(finger(id, start.x, start.y))
                model.moved(finger(id, start.x + 12, start.y + 9))
                model.moved(pencil(400, 25))
                XCTAssertTrue(model.ended(finger(id, start.x + 12, start.y + 9)), "a hand at rest does not count towards a double tap")
                model.ended(pencil(400, 25))
                XCTAssertEqual(model.marks, [box], "tool \(String(describing: tool)), start \(start)")
                XCTAssertEqual(model.selection, box.id)
            }
        }
    }

    /// Red under: a hand beside the Pencil that `CanvasTouch` does not count; a finger set down again to go on zooming then took the mark.
    @MainActor
    func testAFingerSetDownAgainAfterThePencilLiftedTakesNoMark() {
        let box = CanvasMark(shape: .rectangle, points: [CGPoint(x: 1900, y: 1400), CGPoint(x: 2100, y: 1600)])
        for tool in [nil, CanvasShape.line] {
            let model = canvas(tool, marks: [box])
            model.selection = box.id
            model.began(pencil(400, 10))
            model.moved(pencil(400, 20))
            model.began(finger(1, 200, 400))
            model.began(finger(2, 300, 400))
            model.ended(pencil(400, 20))
            model.ended(finger(2, 300, 400))
            let corner = model.geometry.point(ofPixel: box.points[0])
            model.began(finger(3, corner.x, corner.y))
            model.moved(finger(3, corner.x + 30, corner.y + 20))
            model.ended(finger(3, corner.x + 30, corner.y + 20))
            model.ended(finger(1, 200, 400))
            XCTAssertEqual(model.marks, [box], "tool \(String(describing: tool))")
        }
    }

    /// Red under: a finger that rests beside the Pencil's stroke only; it moved the picture under a mouse's line.
    @MainActor
    func testAFingerThatLandsWhileAMouseDrawsDoesNothing() {
        let model = canvas(.line, zoom: 4)
        func mouse(_ x: CGFloat) -> CanvasContact { CanvasContact(id: 50, source: .pointer, location: CGPoint(x: x, y: 300)) }
        let before = model.geometry
        model.began(mouse(300))
        model.moved(mouse(320))
        model.began(finger(1, 500, 600))
        for step in 1...8 {
            model.moved(finger(1, 500 + 5 * CGFloat(step), 600))
            model.moved(mouse(320 + 10 * CGFloat(step)))
        }
        model.ended(mouse(400))
        model.ended(finger(1, 540, 600))
        XCTAssertEqual(model.geometry, before)
        XCTAssertEqual(model.marks.count, 1)
        assertNear(model.marks.first?.points.last, before.pixel(at: CGPoint(x: 400, y: 300)), 0.5)
    }

    /// Red under: `penLands()` that lets every pair rest, or none: two contacts that had moved 4 pt count as fingers that zoom.
    @MainActor
    func testTwoContactsGoOnBesideThePencilOnlyIfTheyHadMoved() {
        for (before, zooms) in [(CGFloat(3), false), (5, true)] {
            let model = canvas(.line, zoom: 4)
            model.began(finger(1, 200, 400))
            model.began(finger(2, 300, 400))
            model.moved(finger(2, 300 + before, 400))
            let zoom = model.geometry.zoom
            model.began(pencil(500, 200))
            model.moved(finger(2, 340, 400))
            XCTAssertEqual(model.geometry.zoom > zoom * 1.1, zooms, "moved \(before) pt before the Pencil landed")
            model.ended(pencil(500, 200))
        }
    }

    /// Red under: `penLands()` for the Pencil alone; the finger went on moving the picture under a mouse's line.
    @MainActor
    func testAMouseThatLandsWhileAFingerDrawsIsNotDisturbedByIt() {
        let model = canvas(.line, zoom: 4)
        func mouse(_ x: CGFloat) -> CanvasContact { CanvasContact(id: 50, source: .pointer, location: CGPoint(x: x, y: 300)) }
        let before = model.geometry
        model.began(finger(1, 500, 600))
        model.moved(finger(1, 520, 600))
        model.began(mouse(300))
        for step in 1...10 {
            model.moved(finger(1, 520 + 5 * CGFloat(step), 600))
            model.moved(mouse(300 + 10 * CGFloat(step)))
        }
        model.ended(mouse(400))
        model.ended(finger(1, 570, 600))
        XCTAssertEqual(model.geometry, before)
        XCTAssertEqual(model.marks.count, 1)
        assertNear(model.marks.first?.points.last, before.pixel(at: CGPoint(x: 400, y: 300)), 0.5)
    }

    @MainActor
    func testWithThePencilOnlySettingAFingerMovesThePicture() {
        let model = canvas(.line, zoom: 4)
        model.fingersDraw = false
        let before = model.geometry
        drag(model, finger(1, 300, 300), to: CGPoint(x: 360, y: 300))
        XCTAssertEqual(model.marks, [])
        XCTAssertNotEqual(model.geometry, before)
        drag(model, pencil(300, 300), to: CGPoint(x: 400, y: 300))
        XCTAssertEqual(model.marks.count, 1)
    }

    // MARK: Handles

    @MainActor
    func testAHandleMovesByWhatTheFingerDoesNotToTheFinger() {
        for zoom in [1, 8] as [CGFloat] {
            let model = canvas(.line, zoom: zoom)
            let geometry = model.geometry
            drag(model, finger(1, 250, 300), to: CGPoint(x: 450, y: 300))
            // Taken 12 points beside the end: it moves by the finger's 50 points.
            drag(model, finger(2, 462, 300), to: CGPoint(x: 462, y: 350))
            XCTAssertEqual(model.marks.count, 1)
            assertNear(model.marks.first?.points.last, geometry.pixel(at: CGPoint(x: 450, y: 350)), 0.5, "zoom \(zoom)")
            assertNear(model.marks.first?.points.first, geometry.pixel(at: CGPoint(x: 250, y: 300)), 0.5, "zoom \(zoom)")
        }
    }

    func testEachCornerOfARectangleKeepsTheOppositeOne() {
        let rectangle = CanvasMark(shape: .rectangle, points: [CGPoint(x: 10, y: 20), CGPoint(x: 110, y: 220)])
        for index in 0..<4 {
            var mark = rectangle
            let opposite = mark.handles[(index + 2) % 4]
            mark.moveHandle(index, to: CGPoint(x: 55, y: 66))
            XCTAssertEqual(mark.handles[index], CGPoint(x: 55, y: 66))
            XCTAssertEqual(mark.handles[(index + 2) % 4], opposite)
        }
    }

    @MainActor
    func testAWholeMarkStopsAtThePicturesEdgeUnchanged() {
        let mark = CanvasMark(shape: .rectangle, points: [CGPoint(x: 100, y: 100), CGPoint(x: 600, y: 900)])
        let model = canvas(marks: [mark])
        model.selection = mark.id
        let edge = model.geometry.point(ofPixel: CGPoint(x: 600, y: 500))
        var changes: [CanvasChange] = []
        model.onChange = { changes.append($0) }
        drag(model, finger(1, edge.x, edge.y), to: CGPoint(x: -300, y: edge.y))
        XCTAssertEqual(model.marks.first?.points, [CGPoint(x: 0, y: 100), CGPoint(x: 500, y: 900)])
        XCTAssertEqual(changes, [.changed(from: mark, to: model.marks[0])])
    }

    // MARK: Which mark a drag moves

    /// Red under: the outline of any mark taken by a drag. A moved region gives other numbers, and nobody notices.
    @MainActor
    func testADragBesideAMarkThatIsNotSelectedMovesThePicture() {
        let mark = CanvasMark(shape: .rectangle, points: [CGPoint(x: 1500, y: 1200), CGPoint(x: 2000, y: 1600)])
        for pencilOnly in [false, true] {
            let model = canvas(pencilOnly ? .line : nil, zoom: 4, marks: [mark])
            model.fingersDraw = !pencilOnly
            let before = model.geometry
            let edge = before.point(ofPixel: CGPoint(x: 1500, y: 1400))
            drag(model, finger(1, edge.x - 20, edge.y), to: CGPoint(x: edge.x + 60, y: edge.y))
            XCTAssertEqual(model.marks, [mark], "Pencil only \(pencilOnly)")
            XCTAssertNotEqual(model.geometry, before, "Pencil only \(pencilOnly)")
        }
    }

    @MainActor
    func testADragBesideTheNeighbourOfTheSelectedMarkLeavesItAlone() {
        let a = CanvasMark(shape: .line, points: [CGPoint(x: 1000, y: 1000), CGPoint(x: 3000, y: 1000)])
        let b = CanvasMark(shape: .line, points: [CGPoint(x: 1000, y: 1100), CGPoint(x: 3000, y: 1100)])
        for tool in [nil, CanvasShape.line] {
            let model = canvas(tool, marks: [a, b])
            model.selection = a.id
            let at = model.geometry.point(ofPixel: CGPoint(x: 2000, y: 1100))
            drag(model, finger(1, at.x, at.y + 2), to: CGPoint(x: at.x, y: at.y + 90))
            XCTAssertEqual(model.marks.first { $0.id == b.id }, b, "tool \(String(describing: tool))")
        }
    }

    /// Red under: a drawing tool that takes the selected mark by its outline; the second line moved the first and was not drawn.
    @MainActor
    func testASecondMarkCloseToTheFirstIsDrawn() {
        for (contact, apart) in [(finger(1, 250, 300), 15.0), (pencil(250, 300), 8.0)] {
            let model = canvas(.line)
            drag(model, contact, to: CGPoint(x: 550, y: 300))
            let first = model.marks[0]
            var next = contact
            next.location = CGPoint(x: 400, y: 300 + apart)
            drag(model, next, to: CGPoint(x: 700, y: 300 + apart))
            XCTAssertEqual(model.marks.count, 2, "\(contact.source)")
            XCTAssertEqual(model.marks.first, first, "\(contact.source)")
        }
    }

    /// Red under: a tap on empty picture that keeps the selection; the double tap then never fitted the picture.
    @MainActor
    func testATapBesideTheSelectedMarkLetsItGo() {
        let mark = CanvasMark(shape: .line, points: [CGPoint(x: 1000, y: 1000), CGPoint(x: 3000, y: 1000)])
        for (tool, contact) in [(nil, finger(1, 400, 500)), (.line, finger(1, 400, 500)), (nil, pencil(400, 500))] as [(CanvasShape?, CanvasContact)] {
            let model = canvas(tool, marks: [mark])
            model.selection = mark.id
            model.began(contact)
            XCTAssertFalse(model.ended(contact), "a double tap here fits the picture")
            XCTAssertNil(model.selection)
            XCTAssertEqual(model.marks, [mark])
        }
    }

    /// A drag that moves the picture is no tap, also when it ends where it began.
    @MainActor
    func testMovingThePictureKeepsTheSelection() {
        let mark = CanvasMark(shape: .line, points: [CGPoint(x: 1000, y: 1000), CGPoint(x: 3000, y: 1000)])
        let model = canvas(zoom: 4, marks: [mark])
        model.selection = mark.id
        model.began(finger(1, 400, 600))
        model.moved(finger(1, 460, 600))
        model.moved(finger(1, 400, 600))
        model.ended(finger(1, 400, 600))
        XCTAssertEqual(model.selection, mark.id)
    }

    @MainActor
    func testATapSelectsAMarkWithAndWithoutATool() {
        let mark = CanvasMark(shape: .line, points: [CGPoint(x: 1000, y: 1000), CGPoint(x: 3000, y: 1000)])
        for tool in [nil, CanvasShape.rectangle] {
            let model = canvas(tool, marks: [mark])
            let at = model.geometry.point(ofPixel: CGPoint(x: 2000, y: 1040))
            model.began(finger(1, at.x, at.y))
            XCTAssertTrue(model.ended(finger(1, at.x, at.y)))
            XCTAssertEqual(model.selection, mark.id)
            XCTAssertEqual(model.marks, [mark])
        }
    }

    @MainActor
    func testACancelledTouchChangesNothing() {
        let mark = CanvasMark(shape: .line, points: [CGPoint(x: 1000, y: 1000), CGPoint(x: 3000, y: 1000)])
        let model = canvas(marks: [mark])
        model.selection = mark.id
        let at = model.geometry.point(ofPixel: mark.points[1])
        model.began(finger(1, at.x, at.y))
        model.moved(finger(1, at.x, at.y + 80))
        XCTAssertNotEqual(model.touch.live, mark)
        model.cancelled(finger(1, at.x, at.y + 80))
        XCTAssertNil(model.touch.live)
        XCTAssertEqual(model.marks, [mark])
    }

    @MainActor
    func testUndoOfAMarkInHandEndsTheGesture() {
        let mark = CanvasMark(shape: .line, points: [CGPoint(x: 1000, y: 1000), CGPoint(x: 3000, y: 1000)])
        let model = canvas(marks: [mark])
        model.selection = mark.id
        let at = model.geometry.point(ofPixel: mark.points[1])
        model.began(finger(1, at.x, at.y))
        model.marks = []
        model.moved(finger(1, at.x, at.y + 80))
        model.ended(finger(1, at.x, at.y + 80))
        XCTAssertEqual(model.marks, [])
        XCTAssertNil(model.selection)
    }

    @MainActor
    func testNudgeAndDelete() {
        let mark = CanvasMark(shape: .line, points: [CGPoint(x: 0, y: 10), CGPoint(x: 30, y: 10)])
        let model = canvas(marks: [mark])
        model.nudge(by: CGSize(width: 1, height: 0))
        XCTAssertEqual(model.marks, [mark], "nothing is selected")
        model.selection = mark.id
        model.nudge(by: CGSize(width: -1, height: 1))
        XCTAssertEqual(model.marks.first?.points, [CGPoint(x: 0, y: 11), CGPoint(x: 30, y: 11)])
        model.nudge(by: CGSize(width: 0.5, height: 0), handle: 1)
        XCTAssertEqual(model.marks.first?.points.last, CGPoint(x: 30.5, y: 11))
        model.removeSelection()
        XCTAssertEqual(model.marks, [])
    }

    // MARK: The loupe

    @MainActor
    func testTheLoupeShowsTheFocusInItsMiddle() {
        for zoom in [1, 5] as [CGFloat] {
            let geometry = canvas(zoom: zoom).geometry
            let pixel = CGPoint(x: 2100, y: 1700)
            let loupe = geometry.loupe(at: pixel, size: 120, magnification: 2.5)
            assertNear(loupe.point(ofPixel: pixel), CGPoint(x: 60, y: 60), 1e-6)
            XCTAssertEqual(loupe.pointsPerPixel, geometry.pointsPerPixel * 2.5, accuracy: 1e-9)
        }
    }

    func testTheLoupeStaysInThePaneAndOffTheFinger() {
        let pane = CGSize(width: 800, height: 700)
        for x in stride(from: 0, through: 800, by: 50) as StrideThrough<CGFloat> {
            for y in stride(from: 0, through: 700, by: 50) as StrideThrough<CGFloat> {
                let center = CanvasLoupe.center(for: CGPoint(x: x, y: y), in: CGRect(origin: .zero, size: pane))
                XCTAssertTrue(CGRect(x: 60, y: 60, width: 680, height: 580).contains(center) || center.x == 740 || center.y == 640, "\(x), \(y)")
                XCTAssertGreaterThan(hypot(center.x - x, center.y - y), 60 + 22, "the finger covers it at \(x), \(y)")
            }
        }
    }

    // MARK: Angles

    @MainActor
    private func angleCanvas() -> (CanvasModel, (Int, CanvasContact.Source, CGPoint, CGPoint?) -> Void) {
        let model = CanvasModel(image: CGSize(width: 1600, height: 1400), tool: .angle)
        model.setPane(CGSize(width: 800, height: 700))   // two pixels to a point
        return (model, { id, source, from, to in
            model.began(CanvasContact(id: id, source: source, location: from))
            if let to { model.moved(CanvasContact(id: id, source: source, location: to)) }
            model.ended(CanvasContact(id: id, source: source, location: to ?? from))
        })
    }

    @MainActor
    func testAnAngleTakesADragThenATapOrADrag() {
        for second in [CGPoint(x: 500, y: 300), nil] {
            let (model, touch) = angleCanvas()
            var changes: [CanvasChange] = []
            model.onChange = { changes.append($0) }
            touch(1, .finger, CGPoint(x: 100, y: 300), CGPoint(x: 300, y: 300))
            XCTAssertEqual(model.marks, [])
            XCTAssertEqual(changes, [], "half an angle is nothing to undo")
            XCTAssertEqual(model.touch.unfinished?.points, [CGPoint(x: 200, y: 600), CGPoint(x: 600, y: 600)])
            XCTAssertEqual(model.touch.shown.count, 1, "its arm stays in sight")
            if let second { touch(2, .finger, CGPoint(x: 450, y: 250), second) } else { touch(2, .finger, CGPoint(x: 500, y: 300), nil) }
            XCTAssertEqual(model.marks.map(\.points), [[CGPoint(x: 200, y: 600), CGPoint(x: 600, y: 600), CGPoint(x: 1000, y: 600)]])
            XCTAssertEqual(changes, model.marks.map { .added($0) })
            XCTAssertNil(model.touch.unfinished)
            XCTAssertEqual(model.marks.first?.handles.count, 3)
            // Its vertex is a handle.
            touch(3, .finger, CGPoint(x: 300, y: 300), CGPoint(x: 300, y: 350))
            XCTAssertEqual(model.marks.first?.points[1], CGPoint(x: 600, y: 700))
        }
    }

    @MainActor
    func testHalfAnAngleSurvivesAZoomAndATapOnItsVertex() {
        let (model, touch) = angleCanvas()
        touch(1, .finger, CGPoint(x: 100, y: 300), CGPoint(x: 300, y: 300))
        let arm = model.touch.unfinished
        touch(2, .finger, CGPoint(x: 301, y: 300), nil)
        XCTAssertEqual(model.touch.unfinished, arm)
        let (a, b) = (CanvasContact(id: 3, source: .finger, location: CGPoint(x: 350, y: 350)), CanvasContact(id: 4, source: .finger, location: CGPoint(x: 450, y: 350)))
        model.began(a); model.began(b)
        model.moved(CanvasContact(id: 4, source: .finger, location: CGPoint(x: 550, y: 350)))
        model.ended(CanvasContact(id: 4, source: .finger, location: CGPoint(x: 550, y: 350)))
        model.cancelled(a)
        XCTAssertEqual(model.touch.unfinished, arm)
        XCTAssertEqual(model.marks, [])
        XCTAssertGreaterThan(model.geometry.zoom, 1.5)
    }

    @MainActor
    func testHalfAnAngleGoesWithItsToolOnDeleteAndOnUndo() {
        let ways: [(CanvasModel) -> Void] = [{ $0.tool = .line }, { $0.removeSelection() }, { $0.marks = [CanvasMark(shape: .spot, points: [.zero])] }]
        for (index, way) in ways.enumerated() {
            let (model, touch) = angleCanvas()
            touch(1, .pencil, CGPoint(x: 100, y: 300), CGPoint(x: 300, y: 300))
            XCTAssertTrue(model.canRemove)
            way(model)
            XCTAssertNil(model.touch.unfinished, "way \(index)")
            XCTAssertFalse(model.touch.isActive)
        }
    }

    // MARK: What stands beside a mark

    func testValueAndButtonsStandBesideTheMarkInsideThePane() {
        let geometry = CanvasGeometry(image: CGSize(width: 800, height: 700), pane: CGSize(width: 800, height: 700))
        let pane = CGRect(x: 0, y: 0, width: 800, height: 700)
        let (text, buttons) = (CGSize(width: 60, height: 20), CGSize(width: 96, height: 44))
        let places = [CGPoint(x: 3, y: 3), CGPoint(x: 400, y: 350), CGPoint(x: 797, y: 3), CGPoint(x: 3, y: 697), CGPoint(x: 797, y: 697)]
        for shape in CanvasShape.allCases {
            for place in places {
                func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { geometry.clamped(CGPoint(x: place.x + x, y: place.y + y)) }
                let points = switch shape {
                case .spot: [p(0, 0)]
                case .line, .rectangle, .ellipse: [p(-80, -40), p(80, 40)]
                case .outline: [p(-80, -40), p(80, -40), p(0, 60)]
                case .angle: [p(-80, -40), p(0, 40), p(80, -40)]
                }
                let mark = CanvasMark(shape: shape, points: points)
                guard let word = CanvasPlace.value(text, beside: mark, in: geometry), let row = CanvasPlace.buttons(buttons, value: text, beside: mark, in: geometry),
                      let alone = CanvasPlace.buttons(buttons, value: nil, beside: mark, in: geometry) else {
                    XCTFail("\(shape) at \(place)"); continue
                }
                for part in [word, row, alone] { XCTAssertTrue(pane.contains(part), "\(shape) at \(place)") }
                guard place == places[1] else { continue }
                XCTAssertFalse(row.intersects(word), "\(shape)")
                let line = shape == .spot || shape == .line || shape == .angle ? mark.points : mark.handles + [mark.handles[0]]
                for part in [word, row, alone] {
                    for handle in mark.handles { XCTAssertFalse(part.contains(handle), "\(shape)") }
                    for (a, b) in zip(line, line.dropFirst()) { XCTAssertFalse(CanvasPlace.crosses(part, a, b), "\(shape)") }
                }
            }
        }
        XCTAssertNil(CanvasPlace.value(text, beside: CanvasMark(shape: .spot, points: [CGPoint(x: -50, y: 0)]), in: geometry), "out of sight")
    }

    // MARK: A picture that does not stand in the middle

    /// The iPad's frame lays glass over the pane's edges: the picture stands in what is left, the zoom is about its middle, and what a
    /// finger points at is what it marks, at every zoom.
    @MainActor
    func testEverythingFollowsAFitBesideTheMiddle() {
        let pane = CGSize(width: 1000, height: 800)
        let clear = CGRect(x: 80, y: 60, width: 600, height: 700), fit = CGRect(x: 90, y: 160, width: 580, height: 435)
        for zoom in [1, 2.5, 8] as [CGFloat] {
            let model = CanvasModel(image: CGSize(width: 1160, height: 870), tool: .line)
            model.setPane(pane, fit: fit, clear: clear)
            model.zoom.update { $0.step(by: zoom, in: model.geometry.box) }
            let geometry = model.geometry
            XCTAssertEqual(geometry.box, fit.size)
            XCTAssertEqual(geometry.point(ofPixel: CGPoint(x: 580, y: 435)), CGPoint(x: fit.midX, y: fit.midY), "the zoom is about the middle of the fit")
            if zoom == 1 {
                XCTAssertEqual(geometry.point(ofPixel: .zero), fit.origin)
                XCTAssertEqual(geometry.point(ofPixel: CGPoint(x: 1160, y: 870)), CGPoint(x: fit.maxX, y: fit.maxY))
            }
            // A line by finger.
            let (a, b) = (CGPoint(x: 300, y: 300), CGPoint(x: 420, y: 400))
            model.began(finger(1, a.x, a.y)); model.moved(finger(1, b.x, b.y))
            let loupe = geometry.loupe(at: model.focus ?? .zero, size: 120, magnification: 2.5)
            XCTAssertEqual(loupe.point(ofPixel: model.focus ?? .zero).x, 60, accuracy: 1e-6)
            XCTAssertEqual(loupe.point(ofPixel: model.focus ?? .zero).y, 60, accuracy: 1e-6)
            model.ended(finger(1, b.x, b.y))
            for (point, place) in zip(model.marks.first?.points ?? [], [a, b]) {
                XCTAssertEqual(geometry.point(ofPixel: point).x, place.x, accuracy: 1e-6)
                XCTAssertEqual(geometry.point(ofPixel: point).y, place.y, accuracy: 1e-6)
            }
            XCTAssertEqual(model.marks.count, 1)
            // Two fingers keep the pixel between them.
            let middle = CGPoint(x: fit.midX + 40, y: fit.midY - 30), held = geometry.pixel(at: middle)
            model.began(finger(2, middle.x - 40, middle.y)); model.began(finger(3, middle.x + 40, middle.y))
            model.moved(finger(2, middle.x - 80, middle.y)); model.moved(finger(3, middle.x + 80, middle.y))
            let now = model.geometry.pixel(at: middle)
            XCTAssertEqual(now?.x ?? 0, held?.x ?? 1, accuracy: 0.01, "zoom \(zoom)")
            XCTAssertEqual(now?.y ?? 0, held?.y ?? 1, accuracy: 0.01, "zoom \(zoom)")
            model.ended(finger(2, middle.x - 80, middle.y)); model.ended(finger(3, middle.x + 80, middle.y))
        }
    }

    func testTextButtonsAndLoupeStayInTheClearPart() {
        let clear = CGRect(x: 80, y: 60, width: 600, height: 700)
        let geometry = CanvasGeometry(image: CGSize(width: 1000, height: 800), pane: CGSize(width: 1000, height: 800), clear: clear)
        func rect(_ center: CGPoint, _ size: CGSize) -> CGRect { CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height) }
        for place in [CGPoint(x: 5, y: 5), CGPoint(x: 990, y: 5), CGPoint(x: 300, y: 70), CGPoint(x: 675, y: 755), CGPoint(x: 990, y: 790)] {
            let mark = CanvasMark(shape: .spot, points: [place])
            let text = CGSize(width: 60, height: 20), buttons = CGSize(width: 96, height: 44), loupe = CGSize(width: CanvasLoupe.size, height: CanvasLoupe.size)
            XCTAssertTrue(clear.contains(CanvasPlace.value(text, beside: mark, in: geometry) ?? .zero), "\(place)")
            XCTAssertTrue(clear.contains(CanvasPlace.buttons(buttons, value: text, beside: mark, in: geometry) ?? .zero), "\(place)")
            if clear.contains(place) { XCTAssertTrue(clear.contains(rect(CanvasLoupe.center(for: place, in: clear), loupe)), "\(place)") }
        }
    }

    /// As drawn in the iPad design: an angle opening up and right has its number under the vertex and its buttons under the number.
    func testAnAnglesNumberStandsUnderItsVertexAndTheButtonsUnderThat() throws {
        let geometry = CanvasGeometry(image: CGSize(width: 800, height: 700), pane: CGSize(width: 800, height: 700))
        let mark = CanvasMark(shape: .angle, points: [CGPoint(x: 380, y: 400), CGPoint(x: 200, y: 400), CGPoint(x: 350, y: 300)])
        let word = try XCTUnwrap(CanvasPlace.value(CGSize(width: 50, height: 24), beside: mark, in: geometry))
        XCTAssertEqual(word.midX, 200)
        XCTAssertEqual(word.minY, 412)
        let row = try XCTUnwrap(CanvasPlace.buttons(CGSize(width: 92, height: 44), value: word.size, beside: mark, in: geometry))
        XCTAssertEqual(row.midX, 200)
        XCTAssertEqual(row.minY, word.maxY + CanvasPlace.buttonGap)
    }
}
