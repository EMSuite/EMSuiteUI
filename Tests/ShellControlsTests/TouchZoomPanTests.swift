//
//  TouchZoomPanTests.swift
//  Two fingers on a pane (EMSuiteUI#293): the image point they land on stays under them while they pinch and move, up to the clamps,
//  in whatever order the pinch and the pan are recognised, and what a gesture showed is what its end keeps.
//

import XCTest
@testable import ShellControls

nonisolated final class TouchZoomPanTests: XCTestCase {
    private let box = CGSize(width: 400, height: 300)

    /// The box point drawn at a screen point.
    @MainActor private func imagePoint(at s: CGPoint, _ z: ZoomPan) -> CGPoint {
        CGPoint(x: 200 + (s.x - 200 - z.effectiveOffset.width) / z.effectiveZoom,
                y: 150 + (s.y - 150 - z.effectiveOffset.height) / z.effectiveZoom)
    }

    @MainActor private func assertSame(_ a: CGPoint, _ b: CGPoint, line: UInt = #line) {
        XCTAssertEqual(a.x, b.x, accuracy: 1e-6, line: line)
        XCTAssertEqual(a.y, b.y, accuracy: 1e-6, line: line)
    }

    @MainActor private func zoomed() -> PaneZoomModel {
        let model = PaneZoomModel()
        model.state.zoom = 4
        model.state.offset = CGSize(width: 30, height: -20)
        return model
    }

    @MainActor func testThePointUnderTheFingersFollowsThemInEitherOrder() {
        let landed = CGPoint(x: 120, y: 90), now = CGPoint(x: 160, y: 60)
        for pinchFirst in [true, false] {
            let model = zoomed(), session = TouchZoomSession()
            let held = imagePoint(at: landed, model.state)
            let move = CGSize(width: 40, height: -30)
            if pinchFirst {
                session.begin(.pinch, at: landed, model: model, box: box)
                session.begin(.pan, at: landed, model: model, box: box)
                session.change(translation: move, model: model, box: box)
            } else {
                session.begin(.pan, at: landed, model: model, box: box)
                session.change(translation: move, model: model, box: box)
                session.begin(.pinch, at: now, model: model, box: box)
            }
            session.change(magnification: 1.5, model: model, box: box)
            assertSame(imagePoint(at: now, model.state), held)
            XCTAssertEqual(model.state.effectiveZoom, 6, accuracy: 1e-9)

            let shown = model.state
            session.end(.pinch, model: model, box: box)
            XCTAssertTrue(session.isActive)
            session.end(.pan, model: model, box: box)
            XCTAssertFalse(session.isActive)
            XCTAssertEqual(model.state.zoom, shown.effectiveZoom, accuracy: 1e-9)
            XCTAssertEqual(model.state.offset.width, shown.effectiveOffset.width, accuracy: 1e-9)
            XCTAssertEqual(model.state.liveZoom, 1)
            XCTAssertEqual(model.state.liveOffset, .zero)
        }
    }

    @MainActor func testTheClampsHold() {
        let model = zoomed(), session = TouchZoomSession()
        session.begin(.pan, at: CGPoint(x: 200, y: 150), model: model, box: box)
        session.change(translation: CGSize(width: 5000, height: -5000), model: model, box: box)
        XCTAssertEqual(model.state.effectiveOffset, CGSize(width: 600, height: -450))
        session.begin(.pinch, at: CGPoint(x: 200, y: 150), model: model, box: box)
        session.change(magnification: 1000, model: model, box: box)
        XCTAssertEqual(model.state.effectiveZoom, ZoomPan.maximumZoom, accuracy: 1e-9)
        session.change(magnification: 0, model: model, box: box)
        XCTAssertEqual(model.state.effectiveZoom, ZoomPan.maximumZoom, accuracy: 1e-9, "a scale of 0 is no scale")
    }

    @MainActor func testASecondFingerKeepsWhatTheDragShowedAndIgnoresTheRestOfIt() {
        let model = zoomed(), session = TouchZoomSession(), start = CGPoint(x: 50, y: 50)
        XCTAssertTrue(session.takesDrag(from: start))
        model.update { $0.touch(magnification: 1, anchor: .zero, translation: CGSize(width: 12, height: 5), in: box) }
        session.begin(.pinch, at: CGPoint(x: 100, y: 100), model: model, box: box)
        XCTAssertEqual(model.state.offset, CGSize(width: 42, height: -15))
        XCTAssertFalse(session.takesDrag(from: start))
        session.end(.pinch, model: model, box: box)
        XCTAssertFalse(session.takesDrag(from: start), "the finger that stays down does not make the picture jump")
        XCTAssertTrue(session.takesDrag(from: CGPoint(x: 60, y: 50)), "the next drag is taken")
    }

    /// Fingers that lift for a moment end one recogniser, which begins again from nothing while the other counts on.
    @MainActor func testARecogniserThatBeginsAgainDoesNotMakeThePictureJump() {
        for again in [TouchZoomSession.Part.pinch, .pan] {
            let model = zoomed(), session = TouchZoomSession(), middle = CGPoint(x: 160, y: 60)
            session.begin(.pinch, at: CGPoint(x: 120, y: 90), model: model, box: box)
            session.begin(.pan, at: CGPoint(x: 120, y: 90), model: model, box: box)
            session.change(magnification: 2, translation: CGSize(width: 40, height: -30), model: model, box: box)
            let shown = model.state, held = imagePoint(at: middle, shown)

            session.end(again, model: model, box: box)
            session.begin(again, at: middle, model: model, box: box)
            if again == .pinch {
                session.change(magnification: 1, model: model, box: box)
            } else {
                session.change(translation: .zero, model: model, box: box)
            }
            XCTAssertEqual(model.state.effectiveZoom, shown.effectiveZoom, accuracy: 1e-9)
            XCTAssertEqual(model.state.effectiveOffset.width, shown.effectiveOffset.width, accuracy: 1e-9)
            XCTAssertEqual(model.state.effectiveOffset.height, shown.effectiveOffset.height, accuracy: 1e-9)

            // Both go on: the zoom by half again, the fingers 10 pt to the right. The other part still counts from its own beginning.
            session.change(magnification: again == .pinch ? 1.5 : 3,
                           translation: again == .pan ? CGSize(width: 10, height: 0) : CGSize(width: 50, height: -30), model: model, box: box)
            XCTAssertEqual(model.state.effectiveZoom, shown.effectiveZoom * 1.5, accuracy: 1e-9)
            assertSame(imagePoint(at: CGPoint(x: 170, y: 60), model.state), held)
        }
    }

    func testOnlyASidewaysMoveTakesAHandle() {
        XCTAssertTrue(SidewaysMove.isSideways(CGSize(width: -9, height: 4)))
        XCTAssertFalse(SidewaysMove.isSideways(CGSize(width: 4, height: -9)))
        XCTAssertFalse(SidewaysMove.isSideways(.zero))
    }
}
