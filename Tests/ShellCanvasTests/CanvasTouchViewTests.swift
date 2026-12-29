//
//  CanvasTouchViewTests.swift
//  Role: the adapter from the system's touches to the canvas's plain values, with stand-in touches that say what a Pencil would.
//

#if !os(macOS)
import ShellControls
import UIKit
import XCTest
@testable import ShellCanvas

final class StandInTouch: UITouch {
    var kind = UITouch.TouchType.direct
    var place = CGPoint.zero
    var push: CGFloat = 0
    var angle: CGFloat = .pi / 2
    var index: Int?
    var taps = 1

    override var type: UITouch.TouchType { kind }
    override func preciseLocation(in view: UIView?) -> CGPoint { place }
    override func location(in view: UIView?) -> CGPoint { place }
    override var force: CGFloat { push }
    override var maximumPossibleForce: CGFloat { kind == .pencil ? 4 : 0 }
    override var altitudeAngle: CGFloat { angle }
    override var tapCount: Int { taps }
    override var estimationUpdateIndex: NSNumber? { index.map { NSNumber(value: $0) } }
    override var estimatedPropertiesExpectingUpdates: UITouch.Properties { index == nil ? [] : [.force, .location] }

    convenience init(_ kind: UITouch.TouchType, _ x: CGFloat, _ y: CGFloat) {
        self.init()
        self.kind = kind
        place = CGPoint(x: x, y: y)
    }
}

nonisolated final class CanvasTouchViewTests: XCTestCase {
    @MainActor private func canvas(_ tool: CanvasShape?) -> (CanvasModel, CanvasTouchView) {
        let model = CanvasModel(image: CGSize(width: 1600, height: 1400), tool: tool)
        model.setPane(CGSize(width: 800, height: 700))
        let view = CanvasTouchView(model: model)
        view.frame = CGRect(x: 0, y: 0, width: 800, height: 700)
        return (model, view)
    }

    @MainActor func testAPencilsTouchCarriesItsPressureTiltAndEstimate() {
        let (model, view) = canvas(.line)
        let pencil = StandInTouch(.pencil, 100, 200)
        pencil.push = 1
        pencil.angle = 0.7
        pencil.index = 5
        view.touchesBegan([pencil], with: nil)
        let contact = model.touch.contact
        XCTAssertEqual(contact?.source, .pencil)
        XCTAssertEqual(contact?.location, CGPoint(x: 100, y: 200))
        XCTAssertEqual(contact?.pressure ?? 0, 0.25, accuracy: 1e-9)
        XCTAssertEqual(contact?.altitude ?? 0, 0.7, accuracy: 1e-9)
        XCTAssertEqual(contact?.estimate, 5)

        pencil.place = CGPoint(x: 300, y: 200)
        pencil.index = nil
        view.touchesMoved([pencil], with: nil)
        let measured = StandInTouch(.pencil, 110, 200)
        measured.index = 5
        view.touchesEstimatedPropertiesUpdated([measured])
        view.touchesEnded([pencil], with: nil)
        XCTAssertEqual(model.marks.first?.points, [CGPoint(x: 220, y: 400), CGPoint(x: 600, y: 400)])
    }

    @MainActor func testTwoFingersZoomAndAFingerIsNotThePencil() {
        let (model, view) = canvas(.line)
        let (a, b) = (StandInTouch(.direct, 350, 350), StandInTouch(.direct, 450, 350))
        view.touchesBegan([a], with: nil)
        XCTAssertEqual(model.touch.contact?.source, .finger)
        view.touchesBegan([b], with: nil)
        a.place.x = 300
        b.place.x = 500
        view.touchesMoved([a, b], with: nil)
        view.touchesEnded([a], with: nil)
        view.touchesEnded([b], with: nil)
        XCTAssertEqual(model.zoom.state.zoom, 2, accuracy: 1e-9)
        XCTAssertEqual(model.marks, [])
    }

    @MainActor func testACancelledPencilLeavesNothing() {
        let (model, view) = canvas(.line)
        let pencil = StandInTouch(.pencil, 100, 200)
        view.touchesBegan([pencil], with: nil)
        pencil.place = CGPoint(x: 300, y: 300)
        view.touchesMoved([pencil], with: nil)
        view.touchesCancelled([pencil], with: nil)
        XCTAssertEqual(model.marks, [])
        XCTAssertFalse(model.touch.isActive)
    }

    /// The system makes no taps or squeezes for a test; what follows from the person's setting is checked from there on.
    @MainActor func testAPressFollowsThePersonsSetting() {
        let (model, view) = canvas(.line)
        XCTAssertTrue(view.interactions.contains { ($0 as? UIPencilInteraction)?.delegate === view })
        var places: [CGPoint?] = []
        model.onPalette = { places.append($0) }
        view.pressed(.doubleTap, .switchEraser, at: nil)
        XCTAssertNil(model.tool)
        view.pressed(.doubleTap, .switchPrevious, at: nil)
        XCTAssertEqual(model.tool, .line)
        view.pressed(.squeeze, .ignore, at: nil)
        view.pressed(.squeeze, .runSystemShortcut, at: nil)
        XCTAssertEqual(model.tool, .line)
        view.pressed(.squeeze, .showContextualPalette, at: CGPoint(x: 10, y: 20))
        XCTAssertEqual(places, [CGPoint(x: 10, y: 20)])
    }

    @MainActor func testADoubleTapFitsThePicture() {
        let (model, view) = canvas(nil)
        model.zoom.zoomIn()
        let finger = StandInTouch(.direct, 400, 300)
        var fitted = false
        view.fit = { fitted = true }
        view.touchesBegan([finger], with: nil)
        view.touchesEnded([finger], with: nil)
        XCTAssertFalse(fitted)
        finger.taps = 2
        view.touchesBegan([finger], with: nil)
        view.touchesEnded([finger], with: nil)
        XCTAssertTrue(fitted)
    }

    /// Red under: a selection that blocks the fit. Every new mark is selected, so this is the usual state.
    @MainActor func testADoubleTapFitsThePictureBesideTheSelectedMarkOnly() {
        let (model, view) = canvas(nil)
        let mark = CanvasMark(shape: .line, points: [CGPoint(x: 200, y: 200), CGPoint(x: 1000, y: 200)])
        model.marks = [mark]
        var fits = 0
        view.fit = { fits += 1 }
        for (place, expected) in [(CGPoint(x: 300, y: 100), 0), (CGPoint(x: 400, y: 500), 1)] {
            model.selection = mark.id
            let finger = StandInTouch(.direct, place.x, place.y)
            for taps in 1...2 {
                finger.taps = taps
                view.touchesBegan([finger], with: nil)
                view.touchesEnded([finger], with: nil)
            }
            XCTAssertEqual(fits, expected, "\(place)")
        }
    }
}
#endif
