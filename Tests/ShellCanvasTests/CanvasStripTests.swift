//
//  CanvasStripTests.swift
//  Role: a line's width, drawn as the strip its profile averages over.
//

import CoreGraphics
import Foundation
import ShellControls
import XCTest
@testable import ShellCanvas

nonisolated final class CanvasStripTests: XCTestCase {
    private func line(_ a: CGPoint, _ b: CGPoint, width: CGFloat?) -> CanvasMark { CanvasMark(shape: .line, points: [a, b], width: width) }

    /// 15 pixels wide on a line of 3 : 4 : 5. Red under: the whole width to each side, or the strip laid along the wrong axis.
    func testTheStripLiesHalfItsWidthToEachSide() throws {
        let strip = try XCTUnwrap(line(CGPoint(x: 100, y: 200), CGPoint(x: 400, y: 600), width: 15).strip)
        let expected = [CGPoint(x: 94, y: 204.5), CGPoint(x: 394, y: 604.5), CGPoint(x: 406, y: 595.5), CGPoint(x: 106, y: 195.5)]
        XCTAssertEqual(strip.count, 4)
        for (a, b) in zip(strip, expected) { XCTAssertLessThan(hypot(a.x - b.x, a.y - b.y), 1e-9, "\(a) and \(b)") }
    }

    /// Red under: a strip for a line of one pixel, for a line without a length, or for another shape.
    func testOnlyALineWithAWidthHasAStrip() {
        let (a, b) = (CGPoint(x: 10, y: 10), CGPoint(x: 50, y: 10))
        XCTAssertNil(line(a, b, width: nil).strip)
        XCTAssertNil(line(a, b, width: 1).strip)
        XCTAssertNil(line(a, a, width: 15).strip)
        XCTAssertNil(CanvasMark(shape: .rectangle, points: [a, b], width: 15).strip)
        XCTAssertNil(CanvasMark(shape: .angle, points: [a, b, a], width: 15).strip)
    }

    /// Red under: a width in screen points, which would say another strip at every zoom.
    func testTheStripGrowsWithTheZoom() throws {
        let mark = line(CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 100), width: 20)
        for zoom in [1, 4] as [CGFloat] {
            var state = ZoomPan()
            state.step(by: zoom, in: CGSize(width: 400, height: 400), anchor: .zero)
            let geometry = CanvasGeometry(image: CGSize(width: 800, height: 800), pane: CGSize(width: 400, height: 400), zoom: state)
            let corners = try XCTUnwrap(mark.strip).map(geometry.point(ofPixel:))
            XCTAssertEqual(abs(corners[0].y - corners[3].y), 20 * 0.5 * zoom, accuracy: 1e-9)
        }
    }

    /// Red under: a width lost when the line is moved or an end is dragged; the strip taken for a grip or for the line under a tap.
    @MainActor
    func testTheWidthStaysWithTheLineAndTheStripIsNoGrip() {
        let mark = line(CGPoint(x: 200, y: 400), CGPoint(x: 600, y: 400), width: 200)
        let model = CanvasModel(image: CGSize(width: 800, height: 800), marks: [mark])
        model.setPane(CGSize(width: 800, height: 800))
        func drag(_ from: CGPoint, _ to: CGPoint) {
            model.began(CanvasContact(id: 1, source: .finger, location: from))
            model.moved(CanvasContact(id: 1, source: .finger, location: to))
            model.ended(CanvasContact(id: 1, source: .finger, location: to))
        }
        // 70 pixels off the line, inside the strip.
        drag(CGPoint(x: 400, y: 470), CGPoint(x: 400, y: 470))
        XCTAssertNil(model.selection)
        model.selection = mark.id
        drag(CGPoint(x: 400, y: 470), CGPoint(x: 440, y: 470))
        XCTAssertEqual(model.marks, [mark])
        model.selection = mark.id
        drag(CGPoint(x: 400, y: 400), CGPoint(x: 440, y: 400))
        XCTAssertEqual(model.marks.first?.points.first?.x ?? 0, 240, accuracy: 1e-9)
        XCTAssertEqual(model.marks.first?.width, 200)
        model.nudge(by: CGSize(width: 0, height: 5), handle: 1)
        XCTAssertEqual(model.marks.first?.width, 200)
    }

    /// Red under: the number and the buttons standing in the strip, on what the profile averages.
    func testTheNumberStandsBesideTheStrip() throws {
        let geometry = CanvasGeometry(image: CGSize(width: 800, height: 700), pane: CGSize(width: 800, height: 700))
        let lines = [(CGPoint(x: 200, y: 350), CGPoint(x: 600, y: 350)), (CGPoint(x: 300, y: 250), CGPoint(x: 500, y: 450)),
                     (CGPoint(x: 400, y: 200), CGPoint(x: 400, y: 500))]
        for (a, b) in lines {
            let mark = line(a, b, width: 80)
            let word = try XCTUnwrap(CanvasPlace.value(CGSize(width: 60, height: 20), beside: mark, in: geometry))
            let buttons = try XCTUnwrap(CanvasPlace.buttons(CGSize(width: 96, height: 44), value: CGSize(width: 60, height: 20), beside: mark, in: geometry))
            for part in [word, buttons] {
                for x in [part.minX, part.maxX] {
                    for y in [part.minY, part.maxY] { XCTAssertGreaterThan(mark.distance(to: CGPoint(x: x, y: y)), 40, "\(a) \(b) \(part)") }
                }
            }
        }
    }

    /// Low in the pane, where there is no room under the number. Red under: places counted from the line, inside its strip.
    func testTheButtonsStandOffAStripNearTheEdge() throws {
        let geometry = CanvasGeometry(image: CGSize(width: 800, height: 800), pane: CGSize(width: 800, height: 800))
        for up in stride(from: 120, through: 160, by: 10) as StrideThrough<CGFloat> {
            let mark = line(CGPoint(x: 200, y: 800 - up), CGPoint(x: 600, y: 800 - up), width: 160)
            let buttons = try XCTUnwrap(CanvasPlace.buttons(CGSize(width: 96, height: 44), value: CGSize(width: 60, height: 20), beside: mark, in: geometry))
            XCTAssertFalse(buttons.intersects(CGRect(x: 200, y: 720 - up, width: 400, height: 160)), "\(up) \(buttons)")
        }
    }

    /// A mark saved before lines had a width is still read. Red under: a width that must be there.
    func testAMarkWithoutAWidthIsRead() throws {
        let old = Data(#"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","shape":"line","points":[[1,2],[3,4]]}"#.utf8)
        let mark = try JSONDecoder().decode(CanvasMark.self, from: old)
        XCTAssertNil(mark.width)
        XCTAssertEqual(mark.points.count, 2)
    }
}
