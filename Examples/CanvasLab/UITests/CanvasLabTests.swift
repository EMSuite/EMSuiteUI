//
//  CanvasLabTests.swift
//  Role: the Simulator's own finger on the canvas: a mark ends within half a pixel of where the finger did, at each zoom. The Pencil is
//        played by the app itself.
//

import XCTest

@MainActor
final class CanvasLabTests: XCTestCase {
    private struct State {
        var scale = 0.0, offset = CGVector.zero, count = 0, points: [CGPoint] = []

        init(_ text: String) {
            let parts = text.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 5 else { return }
            scale = Double(parts[0]) ?? 0
            offset = CGVector(dx: Double(parts[1]) ?? 0, dy: Double(parts[2]) ?? 0)
            count = Int(parts[3]) ?? -1
            let numbers = parts[4].split(separator: " ").compactMap { Double($0) }
            points = stride(from: 0, to: numbers.count - 1, by: 2).map { CGPoint(x: numbers[$0], y: numbers[$0 + 1]) }
        }

        func pixel(at point: CGPoint, in pane: CGSize) -> CGPoint {
            CGPoint(x: (point.x - pane.width / 2 - offset.dx) / scale + 512, y: (point.y - pane.height / 2 - offset.dy) / scale + 384)
        }
    }

    private let app = XCUIApplication()
    private var pane: XCUIElement { app.descendants(matching: .any)["lab.pane"] }
    private var state: State { State(app.descendants(matching: .any)["lab.state"].label) }

    override func setUp() async throws { continueAfterFailure = true }

    private func launch(_ arguments: [String] = [], turned orientation: UIDeviceOrientation = .landscapeLeft) {
        XCUIDevice.shared.orientation = orientation
        app.launchArguments = arguments
        app.launch()
        XCTAssert(pane.waitForExistence(timeout: 30))
    }

    private func shot(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    private func at(_ point: CGPoint) -> XCUICoordinate {
        pane.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y))
    }

    private func near(_ a: CGPoint?, _ b: CGPoint, _ what: String, line: UInt = #line) {
        guard let a else { return XCTFail("no point: \(what)", line: line) }
        print("NOTE \(what): off by \(hypot(a.x - b.x, a.y - b.y)) px")
        XCTAssertLessThanOrEqual(hypot(a.x - b.x, a.y - b.y), 0.5, what, line: line)
    }

    func testAFingersMarkEndsWhereTheFingerDidAtEachZoom() {
        launch()
        app.buttons["Line tool"].firstMatch.tap()
        let size = pane.frame.size
        let (a, b) = (CGPoint(x: (size.width * 0.35).rounded(), y: (size.height * 0.4).rounded()), CGPoint(x: (size.width * 0.6).rounded(), y: (size.height * 0.55).rounded()))
        for step in 1...4 {
            at(a).press(forDuration: 0.05, thenDragTo: at(b), withVelocity: .slow, thenHoldForDuration: 0.3)
            let now = state
            XCTAssertEqual(now.count, 1)
            near(now.points.first, now.pixel(at: a, in: size), "start at \(now.scale) pt per px")
            near(now.points.last, now.pixel(at: b, in: size), "end at \(now.scale) pt per px")
            if step == 2 { shot("1-line-zoomed") }
            // Take its end by the handle, from 12 points beside it.
            at(CGPoint(x: b.x + 12, y: b.y)).press(forDuration: 0.05, thenDragTo: at(CGPoint(x: b.x + 12, y: b.y - 60)), withVelocity: .slow, thenHoldForDuration: 0.3)
            near(state.points.last, now.pixel(at: CGPoint(x: b.x, y: b.y - 60), in: size), "handle at \(now.scale) pt per px")
            app.buttons["Delete"].firstMatch.tap()
            XCTAssertEqual(state.count, 0)
            app.buttons["Zoom In"].firstMatch.tap()
        }
    }

    func testTwoFingersZoomAndDrawNothing() {
        launch()
        app.buttons["Line tool"].firstMatch.tap()
        let before = state
        pane.pinch(withScale: 3, velocity: 2)
        XCTAssertGreaterThan(state.scale, before.scale * 1.5)
        XCTAssertEqual(state.count, 0)
        shot("2-pinched")
        app.buttons["Move tool"].firstMatch.tap()
        pane.doubleTap()
        XCTAssertEqual(state.scale, before.scale, accuracy: 1e-6)
    }

    func testEveryToolDrawsAndUndoTakesItBack() {
        launch()
        let size = pane.frame.size
        for (index, tool) in ["Spot tool", "Box tool", "Ellipse tool"].enumerated() {
            app.buttons[tool].firstMatch.tap()
            let x = size.width * (0.2 + 0.22 * Double(index))
            if tool == "Spot tool" {
                at(CGPoint(x: x, y: size.height * 0.5)).tap()
            } else {
                at(CGPoint(x: x, y: size.height * 0.3)).press(forDuration: 0.05, thenDragTo: at(CGPoint(x: x + size.width * 0.16, y: size.height * 0.6)), withVelocity: .slow, thenHoldForDuration: 0.2)
            }
            XCTAssertEqual(state.count, index + 1, tool)
        }
        shot("3-marks")
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertEqual(state.count, 2)
    }

    func testTheMarksInDark() {
        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = .light }
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            launch(turned: orientation)
            let size = pane.frame.size
            app.buttons["Line tool"].firstMatch.tap()
            at(CGPoint(x: size.width * 0.25, y: size.height * 0.4))
                .press(forDuration: 0.05, thenDragTo: at(CGPoint(x: size.width * 0.6, y: size.height * 0.55)), withVelocity: .slow, thenHoldForDuration: 0.2)
            XCTAssertEqual(state.count, 1)
            shot(orientation == .portrait ? "6-dark-portrait" : "6-dark-landscape")
        }
    }

    func testAnAngleTakesADragAndATapAndItsButtonsWork() {
        launch()
        let size = pane.frame.size
        app.buttons["Angle tool"].firstMatch.tap()
        let (a, vertex, b) = (CGPoint(x: (size.width * 0.3).rounded(), y: (size.height * 0.4).rounded()), CGPoint(x: (size.width * 0.5).rounded(), y: (size.height * 0.6).rounded()),
                              CGPoint(x: (size.width * 0.7).rounded(), y: (size.height * 0.5).rounded()))
        at(a).press(forDuration: 0.05, thenDragTo: at(vertex), withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertEqual(state.count, 0, "one arm is not an angle yet")
        shot("5-angle-first-arm")
        at(b).tap()
        let now = state
        XCTAssertEqual(now.count, 1)
        for (point, place) in zip(now.points, [a, vertex, b]) { near(point, now.pixel(at: place, in: size), "angle") }
        shot("5-angle")
        app.buttons["Delete Mark"].firstMatch.tap()
        XCTAssertEqual(state.count, 0)
    }

    /// Red under: Copy and Delete under the zoom buttons, where a finger cannot take them; a box that is not square or not held by its inside.
    func testTheOptionsOfARoom() {
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            let name = orientation == .portrait ? "portrait" : "landscape"
            // Without the cover they do meet, or this would show nothing.
            launch(["-lab.options", "YES", "-lab.covers", "NO"], turned: orientation)
            XCTAssertTrue(buttonsMeetTheZoomButtons(), name)
            launch(["-lab.options", "YES"], turned: orientation)
            XCTAssertFalse(buttonsMeetTheZoomButtons(), name)
            shot("7-wide-line-\(name)")
            app.buttons["Box tool"].firstMatch.tap()
            let size = pane.frame.size
            let (a, b) = (CGPoint(x: size.width * 0.3, y: size.height * 0.35), CGPoint(x: size.width * 0.45, y: size.height * 0.42))
            at(a).press(forDuration: 0.05, thenDragTo: at(b), withVelocity: .slow, thenHoldForDuration: 0.3)
            let drawn = state
            XCTAssertEqual(drawn.count, 2)
            guard drawn.points.count == 2 else { XCTFail("no box"); continue }
            XCTAssertEqual(abs(drawn.points[1].x - drawn.points[0].x), abs(drawn.points[1].y - drawn.points[0].y), accuracy: 1e-6)
            shot("8-square-\(name)")
            // By its inside, off the middle, with the tool still in hand: it moves, and no second box is drawn.
            let grip = CGPoint(x: a.x + (b.x - a.x) * 0.6, y: a.y + (b.x - a.x) * 0.6)
            at(grip).press(forDuration: 0.05, thenDragTo: at(CGPoint(x: grip.x + 60, y: grip.y)), withVelocity: .slow, thenHoldForDuration: 0.3)
            let moved = state
            XCTAssertEqual(moved.count, 2)
            guard moved.points.count == 2 else { XCTFail("no box"); continue }
            XCTAssertEqual((moved.points[0].x - drawn.points[0].x) * drawn.scale, 60, accuracy: 1)
            XCTAssertEqual(moved.points[1].x - moved.points[0].x, drawn.points[1].x - drawn.points[0].x, accuracy: 1e-6)
        }
    }

    private func buttonsMeetTheZoomButtons() -> Bool {
        let mine = ["Copy Value", "Delete Mark"].map { app.buttons[$0].firstMatch }, others = ["Zoom Out", "Zoom In"].map { app.buttons[$0].firstMatch }
        XCTAssertTrue((mine + others).allSatisfy(\.exists))
        return mine.contains { one in others.contains { $0.frame.intersects(one.frame) } }
    }

    func testTheSimulatedPencil() {
        for (name, until, marks) in [("angle", "1", 1), ("angle", "0.9", 0), ("zoomWhileDrawing", "0.7", 0), ("doubleTap", "1", 1), ("squeeze", "0.02", 0), ("zoomUnderPencil", "0.6", 0), ("handBefore", "0.8", 0), ("hover", "0.7", 0), ("finger", "0.9", 0), ("stroke", "1", 1), ("cancelledFinger", "1", 1), ("liftOutside", "1", 1)] {
            launch(["-canvas.play", name, "-canvas.playUntil", until])
            let done = expectation(description: name)
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { done.fulfill() }
            wait(for: [done])
            XCTAssertEqual(state.count, marks, name)
            shot("4-pencil-\(name)-\(until)")
        }
    }
}
