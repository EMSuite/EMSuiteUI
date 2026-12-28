import SwiftUI
import XCTest
@testable import ShellControls

/// A zoomed picture keeps its scale and its place while its pane changes size (plan 2.26).
nonisolated final class ZoomKeepsScaleTests: XCTestCase {
    private let tall = CGSize(width: 600, height: 600), low = CGSize(width: 400, height: 400)

    private func zoomed(_ zoom: CGFloat, _ x: CGFloat, _ y: CGFloat) -> ZoomPan {
        var state = ZoomPan()
        state.zoom = zoom
        state.offset = CGSize(width: x, height: y)
        return state
    }

    /// Where a point of the picture is on screen, from the pane's top centre, for a box that hangs from the top.
    private func onScreen(_ point: CGPoint, _ state: ZoomPan, _ box: CGSize) -> CGPoint {
        CGPoint(x: state.zoom * box.width * point.x + state.offset.width,
                y: box.height / 2 + state.zoom * box.height * point.y + state.offset.height)
    }

    /// Mutations: the zoom unchanged; the offset without half of the height's change.
    func testEveryPointStaysWhereItIsWhenThePaneGetsLower() {
        for state in [zoomed(4, 100, -50), zoomed(4, 900, 900), zoomed(2, -300, -300), zoomed(1.5, 0, 0)] {
            let after = state.keepingScale(from: tall, to: low)
            for point in [CGPoint(x: 0, y: 0), CGPoint(x: -0.5, y: -0.5), CGPoint(x: 0.3, y: 0.5)] {
                let a = onScreen(point, state, tall), b = onScreen(point, after, low)
                XCTAssertEqual(a.x, b.x, accuracy: 1e-9)
                XCTAssertEqual(a.y, b.y, accuracy: 1e-9)
            }
            XCTAssertEqual(after.offset, ZoomPan.clampedOffset(after.offset, zoom: after.zoom, in: low), "inside the pan's limits")
        }
    }

    func testClosingTheAreaAgainGivesTheSameViewBack() {
        let state = zoomed(3, 40, -120)
        let back = state.keepingScale(from: tall, to: low).keepingScale(from: low, to: tall)
        XCTAssertEqual(back.zoom, state.zoom, accuracy: 1e-9)
        XCTAssertEqual(back.offset.width, state.offset.width, accuracy: 1e-9)
        XCTAssertEqual(back.offset.height, state.offset.height, accuracy: 1e-9)
    }

    func testAPictureAtItsFitStaysAtItsFit() {
        XCTAssertEqual(ZoomPan().keepingScale(from: tall, to: low), ZoomPan())
        XCTAssertEqual(ZoomPan().keepingScale(from: low, to: tall), ZoomPan())
    }

    /// 1.2 times the fit of the low pane is less than the fit of the tall one.
    func testAPaneThatOutgrowsThePictureShowsItAtItsFit() {
        XCTAssertEqual(zoomed(1.2, 10, 10).keepingScale(from: low, to: tall), ZoomPan())
    }

    func testAnotherPictureAndAGestureInFlightChangeNothing() {
        let state = zoomed(4, 100, -50)
        XCTAssertEqual(state.keepingScale(from: tall, to: CGSize(width: 600, height: 450)), state, "another shape is another picture")
        XCTAssertEqual(state.keepingScale(from: .zero, to: tall), state)
        XCTAssertEqual(state.keepingScale(from: tall, to: .zero), state)
        var pinching = state
        pinching.liveZoom = 1.3
        XCTAssertEqual(pinching.keepingScale(from: tall, to: low), pinching)
    }
}
