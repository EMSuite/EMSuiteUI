import CoreGraphics
import simd
import XCTest
@testable import ShellCrystal

/// A turn by hand (EMSuiteUI#294): what a drag and two fingers do to the orientation when SwiftUI reports both for one touch.
nonisolated final class CrystalHandTurnTests: XCTestCase {
    private let from = CrystalTurn.lookingDown([1, 1, 0], up: [0, 0, 1])
    private let finger = CGPoint(x: 120, y: 80)

    private func assertSame(_ a: simd_double3x3?, _ b: simd_double3x3, _ message: String = "", line: UInt = #line) throws {
        // The difference itself: the angle between two orientations is blind below about 1e-8.
        let d = try XCTUnwrap(a, message, line: line) - b
        for c in [d.columns.0, d.columns.1, d.columns.2] { XCTAssertLessThan(simd_length(c), 1e-12, message, line: line) }
    }

    /// A drag alone tilts from where it began, whatever the app wrote meanwhile, and ends once.
    func testADragTiltsAndEndsOnce() throws {
        var hand = CrystalHandTurn(slop: 0)
        XCTAssertNil(hand.live)
        let first = hand.drag(from: finger, translation: CGSize(width: 10, height: 0), rotatesInPlane: false, of: from)
        let expected = CrystalTurn.turned(from, by: CrystalTurn.drag(translation: [100, 30], rotatesInPlane: false))
        try assertSame(hand.drag(from: finger, translation: CGSize(width: 100, height: 30), rotatesInPlane: false, of: XCTUnwrap(first)), expected)
        try assertSame(hand.live, expected)
        try assertSame(hand.endDrag(), expected)
        XCTAssertNil(hand.live)
        XCTAssertNil(hand.endDrag(), "a cancelled gesture's second report ends nothing")
        // The next drag begins from the document's orientation, also from the same point.
        try assertSame(hand.drag(from: finger, translation: .zero, rotatesInPlane: false, of: from), from)
    }

    /// Two fingers turning clockwise turn the crystal clockwise by the same angle: screen up goes to screen right.
    func testTheCrystalFollowsTheFingers() throws {
        var hand = CrystalHandTurn(slop: 0)
        let turned = hand.twist(by: .pi / 2, of: from)
        let wasUp = from.columns.1
        let now = CrystalTurn.viewRotation(turned) * wasUp
        XCTAssertEqual(now.x, 1, accuracy: 1e-12)
        XCTAssertEqual(now.y, 0, accuracy: 1e-12)
        XCTAssertEqual(now.z, 0, accuracy: 1e-12)
        try assertSame(hand.endTwist(), turned)
        XCTAssertNil(hand.endTwist())
    }

    /// A finger that trembles while it taps, or before the second one lands, does not tilt, also when the system cancels its drag
    /// before the turn begins. Red before: the tilt was final, one step of undo.
    func testLandingTwoFingersDoesNotTilt() throws {
        var hand = CrystalHandTurn(slop: 10)
        XCTAssertNil(hand.drag(from: finger, translation: CGSize(width: 7, height: 4), rotatesInPlane: false, of: from))
        XCTAssertNil(hand.live)
        XCTAssertNil(hand.endDrag(), "cancelled by the second finger: nothing to keep")
        let turned = hand.twist(by: 0.3, of: from)
        try assertSame(turned, CrystalTurn.turned(from, by: CrystalTurn.rotation(angle: -0.3, axis: [0, 0, 1])))
        try assertSame(hand.endTwist(), turned)
    }

    /// Past the slop the drag counts, measured from there: the crystal does not jump by the ten points.
    func testADragCountsFromTheSlopOn() throws {
        var hand = CrystalHandTurn(slop: 10)
        XCTAssertNil(hand.drag(from: finger, translation: CGSize(width: 9.9, height: 0), rotatesInPlane: false, of: from))
        try assertSame(hand.drag(from: finger, translation: CGSize(width: 12, height: 0), rotatesInPlane: false, of: from), from)
        let expected = CrystalTurn.turned(from, by: CrystalTurn.drag(translation: [100, 0], rotatesInPlane: false))
        try assertSame(hand.drag(from: finger, translation: CGSize(width: 112, height: 0), rotatesInPlane: false, of: from), expected)
        // Back near where it began it still counts.
        try assertSame(hand.drag(from: finger, translation: CGSize(width: 12, height: 0), rotatesInPlane: false, of: from), from)
        try assertSame(hand.endDrag(), from)
    }

    /// The drag a turn took over does nothing during the turn nor after it.
    func testTheDragATurnTookOverIsSpent() throws {
        var hand = CrystalHandTurn(slop: 0)
        _ = hand.drag(from: finger, translation: CGSize(width: 100, height: 0), rotatesInPlane: false, of: from)
        let turned = hand.twist(by: 0.3, of: from)
        XCTAssertNil(hand.drag(from: finger, translation: CGSize(width: 160, height: 0), rotatesInPlane: false, of: from))
        try assertSame(hand.live, turned)
        try assertSame(hand.endTwist(), turned)
        XCTAssertNil(hand.drag(from: finger, translation: CGSize(width: 190, height: 0), rotatesInPlane: false, of: turned),
                     "one finger still down after the turn")
        XCTAssertNil(hand.live)
        XCTAssertNil(hand.endDrag())
        XCTAssertNotNil(hand.drag(from: finger, translation: CGSize(width: 1, height: 0), rotatesInPlane: false, of: turned), "a new drag counts")
    }

    /// A drag first seen while two fingers turn does not count either.
    func testADragThatBeginsInTheTurnIsIgnored() throws {
        var hand = CrystalHandTurn(slop: 0)
        let turned = hand.twist(by: 0.2, of: from)
        XCTAssertNil(hand.drag(from: finger, translation: CGSize(width: 50, height: 0), rotatesInPlane: false, of: from))
        try assertSame(hand.endTwist(), turned)
        XCTAssertNil(hand.drag(from: finger, translation: CGSize(width: 70, height: 0), rotatesInPlane: false, of: turned))
    }

    /// A finger that had not counted when the turn began, and is not heard of until after it, does not count later.
    /// Red before: only a drag that had counted was spent.
    func testAFingerThatRestedDoesNotTiltAfterTheTurn() throws {
        var hand = CrystalHandTurn(slop: 10)
        XCTAssertNil(hand.drag(from: finger, translation: CGSize(width: 4, height: 0), rotatesInPlane: false, of: from))
        let turned = hand.twist(by: 0.3, of: from)
        try assertSame(hand.endTwist(), turned)
        XCTAssertNil(hand.drag(from: finger, translation: CGSize(width: 40, height: 0), rotatesInPlane: false, of: turned))
        XCTAssertNil(hand.endDrag())
    }

    /// A tilt that was meant stays when a second finger then turns.
    func testARealTiltIsKept() throws {
        var hand = CrystalHandTurn(slop: 0)
        let tilted = try XCTUnwrap(hand.drag(from: finger, translation: CGSize(width: 100, height: 0), rotatesInPlane: false, of: from))
        try assertSame(hand.twist(by: 0.3, of: from), CrystalTurn.turned(tilted, by: CrystalTurn.rotation(angle: -0.3, axis: [0, 0, 1])))
    }
}
