// The rules a finger needs on a map: what a press takes hold of, which drags a second finger ends, and the corners of a polygon.

import CoreGraphics
import XCTest
@testable import ShellSpectroscopy

nonisolated final class TouchRegionsTests: XCTestCase {
    private func hit(_ geometry: RegionGeometry, _ x: CGFloat, _ y: CGFloat, scale: CGFloat = 1) -> RegionHit? {
        RegionReach.hit(geometry, at: CGPoint(x: x, y: y), sx: scale, sy: scale, radius: RegionReach.touch)
    }

    /// 40 pt across, eight handles of 24 pt reach cover the whole of it: its middle still moves it, its corner still resizes it.
    func testASmallRegionCanBeMovedAndResized() {
        let small = RegionGeometry.rectangle(x0: 100, y0: 100, x1: 140, y1: 140)
        XCTAssertEqual(RegionEditing.hit(small, at: CGPoint(x: 120, y: 120), sx: 1, sy: 1, radius: 24), .handle(.box(x: -1, y: 0)),
                       "without the rule the middle is a handle")
        XCTAssertEqual(hit(small, 120, 120), .body)
        XCTAssertEqual(hit(small, 103, 103), .handle(.box(x: -1, y: -1)))
        XCTAssertEqual(hit(small, 85, 85), .handle(.box(x: -1, y: -1)), "outside the region the whole reach counts")
        XCTAssertNil(hit(small, 60, 60))
    }

    func testTheReachIsMeasuredOnTheScreen() {
        let region = RegionGeometry.rectangle(x0: 10, y0: 10, x1: 50, y1: 50)   // 40 pixels, 400 pt at ten points a pixel
        XCTAssertEqual(hit(region, 120, 120, scale: 10), .body)
        XCTAssertEqual(hit(region, 112, 112, scale: 10), .handle(.box(x: -1, y: -1)))
    }

    func testAShortLineIsMovedByItsMiddle() {
        let line = RegionGeometry.line(RegionPoint(x: 100, y: 100), RegionPoint(x: 140, y: 100))
        XCTAssertEqual(hit(line, 120, 105), .body)
        XCTAssertEqual(hit(line, 102, 102), .handle(.vertex(0)))
        XCTAssertEqual(hit(line, 139, 98), .handle(.vertex(1)))
        XCTAssertNil(hit(line, 120, 140))
        XCTAssertEqual(hit(line, 152, 100), .handle(.vertex(1)), "past its end the whole reach is the end's")
    }

    /// Zoomed into the selected region a drag moves the view, never the region under it.
    func testARegionLargerThanTheViewIsNotMovedByItsInside() {
        let size = CGSize(width: 100, height: 100), region = RegionGeometry.rectangle(x0: 20, y0: 20, x1: 80, y1: 80)
        var view = MapViewTransform()
        XCTAssertTrue(RegionReach.isInView(region, sx: 1, sy: 1, view: view, size: size))
        XCTAssertTrue(RegionReach.isInView(.rectangle(x0: 0, y0: 0, x1: 100, y1: 100), sx: 1, sy: 1, view: view, size: size))
        view.zoom(by: 4, about: CGPoint(x: 0.5, y: 0.5))
        XCTAssertFalse(RegionReach.isInView(region, sx: 1, sy: 1, view: view, size: size))
        XCTAssertTrue(RegionReach.isInView(.rectangle(x0: 45, y0: 45, x1: 55, y1: 55), sx: 1, sy: 1, view: view, size: size))
    }

    func testASecondFingerEndsTheDragUnderTheFirst() {
        var claim = DragClaim()
        let first = CGPoint(x: 10, y: 10), next = CGPoint(x: 30, y: 10)
        XCTAssertTrue(claim.takes(first, whileTwoFingers: false))
        XCTAssertFalse(claim.takes(first, whileTwoFingers: true))
        XCTAssertFalse(claim.takes(first, whileTwoFingers: false), "the second finger lifted, the first still down")
        XCTAssertTrue(claim.takes(next, whileTwoFingers: false))
    }

    @MainActor func testThePolygonsCorners() {
        let sketch = PolygonSketch()
        XCTAssertNil(sketch.close())
        sketch.removeLast()
        for i in 0..<3 { sketch.add(RegionPoint(x: Double(i), y: Double(i * i))) }
        sketch.removeLast()
        XCTAssertFalse(sketch.canClose)
        XCTAssertNil(sketch.close())
        XCTAssertEqual(sketch.corners.count, 2, "a polygon that is not one yet is kept")
        sketch.add(RegionPoint(x: 5, y: 0))
        XCTAssertEqual(sketch.close(), [RegionPoint(x: 0, y: 0), RegionPoint(x: 1, y: 1), RegionPoint(x: 5, y: 0)])
        XCTAssertTrue(sketch.isEmpty)
    }
}
