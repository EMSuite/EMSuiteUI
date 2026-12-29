//
//  CanvasBoxTests.swift
//  Role: the two options for a box that is a region: it stays square, and it moves by its inside.
//

import CoreGraphics
import ShellControls
import XCTest
@testable import ShellCanvas

nonisolated final class CanvasBoxTests: XCTestCase {
    private static let image = CGSize(width: 4096, height: 3072)
    private static let box = CanvasMark(shape: .rectangle, points: [CGPoint(x: 1500, y: 1200), CGPoint(x: 2500, y: 2200)])

    @MainActor
    private func canvas(_ tool: CanvasShape? = nil, zoom: CGFloat = 1, marks: [CanvasMark] = []) -> CanvasModel {
        let model = CanvasModel(image: Self.image, marks: marks, tool: tool)
        model.setPane(CGSize(width: 800, height: 700))
        if zoom != 1 { model.zoom.update { $0.step(by: zoom, in: model.geometry.box, anchor: .zero) } }
        model.boxesAreSquare = true
        model.boxesMoveByInside = true
        model.selection = marks.first?.id
        return model
    }

    @MainActor
    private func at(_ model: CanvasModel, _ x: CGFloat, _ y: CGFloat) -> CGPoint { model.geometry.point(ofPixel: CGPoint(x: x, y: y)) }

    /// A drag between two places of the picture, in image pixels.
    @MainActor
    private func drag(_ model: CanvasModel, _ from: CGPoint, to end: CGPoint, source: CanvasContact.Source = .finger, id: Int = 1) {
        let (a, b) = (at(model, from.x, from.y), at(model, end.x, end.y))
        model.began(CanvasContact(id: id, source: source, location: a))
        for t in [0.25, 0.5, 0.75, 1] as [CGFloat] {
            model.moved(CanvasContact(id: id, source: source, location: CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)))
        }
        model.ended(CanvasContact(id: id, source: source, location: b))
    }

    @MainActor
    private func tap(_ model: CanvasModel, _ pixel: CGPoint) {
        let contact = CanvasContact(id: 7, source: .finger, location: at(model, pixel.x, pixel.y))
        model.began(contact)
        model.ended(contact)
    }

    private func assertPoints(_ mark: CanvasMark?, _ expected: [CGPoint], _ message: String = "", line: UInt = #line) {
        guard let points = mark?.points, points.count == expected.count else { return XCTFail("no such mark. \(message)", line: line) }
        for (a, b) in zip(points, expected) { XCTAssertLessThan(hypot(a.x - b.x, a.y - b.y), 0.01, "\(a) and \(b). \(message)", line: line) }
    }

    // MARK: Square

    /// Red under: the shorter axis taken for the side; the square laid on the wrong side of the corner.
    @MainActor
    func testADrawnBoxIsASquareOfTheLongerWayFromItsFirstCorner() {
        for shape in [CanvasShape.rectangle, .ellipse] {
            for (dx, dy) in [(600, 200), (200, 600), (-600, 200), (600, -200), (-200, -600), (0, 600), (600, 0)] as [(CGFloat, CGFloat)] {
                let model = canvas(shape)
                drag(model, CGPoint(x: 2000, y: 1500), to: CGPoint(x: 2000 + dx, y: 1500 + dy))
                assertPoints(model.marks.first, [CGPoint(x: 2000, y: 1500), CGPoint(x: 2000 + (dx < 0 ? -600 : 600), y: 1500 + (dy < 0 ? -600 : 600))],
                             "\(shape) \(dx) \(dy)")
            }
        }
    }

    /// Red under: the square cut to the room there is, or left standing over the picture's edge; the first corner read back from the shifted
    /// mark, so that the way back keeps the shift.
    @MainActor
    func testASquareWithoutRoomMovesIntoThePictureAndBack() {
        let model = canvas(.rectangle)
        let start = at(model, 2000, 2900)
        model.began(CanvasContact(id: 1, source: .finger, location: start))
        model.moved(CanvasContact(id: 1, source: .finger, location: at(model, 3000, 2950)))
        assertPoints(model.touch.live, [CGPoint(x: 2000, y: 2072), CGPoint(x: 3000, y: 3072)])
        model.moved(CanvasContact(id: 1, source: .finger, location: at(model, 2100, 2950)))
        assertPoints(model.touch.live, [CGPoint(x: 2000, y: 2900), CGPoint(x: 2100, y: 3000)])
        // Up to the top edge: the side is the whole 2900 pixels, and the picture ends 2096 to the right.
        model.moved(CanvasContact(id: 1, source: .finger, location: at(model, 2000, 0)))
        assertPoints(model.touch.live, [CGPoint(x: 1196, y: 2900), CGPoint(x: 4096, y: 0)])
    }

    /// Red under: the corner in hand taken for the one that stays; a corner's box left a rectangle.
    @MainActor
    func testEachCornerResizesASquareAboutTheOppositeOne() {
        let corners = Self.box.handles
        for index in 0..<4 {
            let model = canvas(marks: [Self.box])
            let (hand, stays) = (corners[index], corners[(index + 2) % 4])
            let out = CGPoint(x: hand.x > stays.x ? 1 : -1, y: hand.y > stays.y ? 1 : -1)
            drag(model, hand, to: CGPoint(x: hand.x + 300 * out.x, y: hand.y + 100 * out.y))
            assertPoints(model.marks.first, [stays, CGPoint(x: stays.x + 1300 * out.x, y: stays.y + 1300 * out.y)], "corner \(index)")
        }
    }

    /// Red under: only the first corner corrected.
    @MainActor
    func testACorrectedFirstPointLeavesASquare() {
        let model = canvas(.rectangle)
        let start = at(model, 1000, 1000)
        model.handle(.began(CanvasContact(id: 1, source: .pencil, location: start, estimate: 3)))
        model.handle(.moved(CanvasContact(id: 1, source: .pencil, location: at(model, 1500, 1200))))
        model.handle(.corrected(CanvasContact(id: 1, source: .pencil, location: at(model, 900, 1000), estimate: 3)))
        assertPoints(model.touch.live, [CGPoint(x: 900, y: 1000), CGPoint(x: 1500, y: 1600)])
    }

    /// Red under: the longer axis alone deciding, which never lets a step on one axis shrink a square.
    @MainActor
    func testAStepOfACornerGrowsAndShrinksASquare() {
        for (delta, side) in [(CGSize(width: -10, height: 0), 990), (CGSize(width: 10, height: 0), 1010), (CGSize(width: 0, height: -10), 990),
                              (CGSize(width: 0, height: 10), 1010)] as [(CGSize, CGFloat)] {
            let model = canvas(marks: [Self.box])
            model.nudge(by: delta, handle: 2)
            assertPoints(model.marks.first, [CGPoint(x: 1500, y: 1200), CGPoint(x: 1500 + side, y: 1200 + side)], "\(delta)")
        }
    }

    /// The app's own box is never reshaped, and other shapes are drawn as ever. Red under: a move or a line made square.
    @MainActor
    func testOnlyADrawnOrResizedBoxIsMadeSquare() {
        let wide = CanvasMark(shape: .rectangle, points: [CGPoint(x: 1000, y: 1000), CGPoint(x: 2500, y: 1800)])
        let model = canvas(marks: [wide])
        XCTAssertEqual(model.marks, [wide])
        drag(model, CGPoint(x: 1750, y: 1400), to: CGPoint(x: 1850, y: 1500))
        assertPoints(model.marks.first, [CGPoint(x: 1100, y: 1100), CGPoint(x: 2600, y: 1900)])
        let line = canvas(.line)
        drag(line, CGPoint(x: 1000, y: 1000), to: CGPoint(x: 1500, y: 1100))
        assertPoints(line.marks.first, [CGPoint(x: 1000, y: 1000), CGPoint(x: 1500, y: 1100)])
    }

    // MARK: By its inside

    /// Red under: the tool drawing a second box inside the selected one; the picture moved instead.
    @MainActor
    func testTheSelectedBoxMovesByItsInsideWithAndWithoutATool() {
        for tool in [nil, CanvasShape.rectangle] {
            for source in [CanvasContact.Source.finger, .pencil] {
                let model = canvas(tool, marks: [Self.box])
                let before = model.geometry
                var changes = 0
                model.onChange = { _ in changes += 1 }
                drag(model, CGPoint(x: 1900, y: 1700), to: CGPoint(x: 2100, y: 1600), source: source)
                assertPoints(model.marks.first, [CGPoint(x: 1700, y: 1100), CGPoint(x: 2700, y: 2100)], "\(String(describing: tool)) \(source)")
                XCTAssertEqual(model.marks.count, 1)
                XCTAssertEqual(changes, 1)
                XCTAssertEqual(model.geometry, before)
            }
        }
    }

    /// Without the option all is as before: the inside draws, or moves the picture.
    @MainActor
    func testWithoutTheOptionTheInsideIsThePictures() {
        let model = canvas(.rectangle, marks: [Self.box])
        model.boxesMoveByInside = false
        drag(model, CGPoint(x: 1900, y: 1700), to: CGPoint(x: 2100, y: 1600))
        XCTAssertEqual(model.marks.count, 2)
        XCTAssertEqual(model.marks.first, Self.box)
        let still = canvas(zoom: 4, marks: [Self.box])
        still.boxesMoveByInside = false
        let before = still.geometry
        drag(still, CGPoint(x: 1900, y: 1700), to: CGPoint(x: 2100, y: 1600))
        XCTAssertEqual(still.marks, [Self.box])
        XCTAssertNotEqual(still.geometry, before)
        still.selection = nil
        tap(still, CGPoint(x: 2000, y: 1600))
        XCTAssertNil(still.selection)
    }

    /// Red under: the inside of any box taken: a region would move unnoticed.
    @MainActor
    func testABoxThatIsNotSelectedNeedsATapInsideFirst() {
        let model = canvas(zoom: 4, marks: [Self.box])
        model.selection = nil
        let before = model.geometry
        drag(model, CGPoint(x: 2000, y: 1600), to: CGPoint(x: 2050, y: 1650))
        XCTAssertEqual(model.marks, [Self.box])
        XCTAssertNotEqual(model.geometry, before)
        tap(model, CGPoint(x: 2000, y: 1600))
        XCTAssertEqual(model.selection, Self.box.id)
        tap(model, CGPoint(x: 2000, y: 1600))
        XCTAssertEqual(model.selection, Self.box.id, "a tap inside keeps it")
        tap(model, CGPoint(x: 1450, y: 1100))
        XCTAssertNil(model.selection, "a tap beside lets it go")
    }

    /// Red under: the larger of two boxes one in the other, which hides the smaller for good.
    @MainActor
    func testATapInsideTwoBoxesSelectsTheSmaller() {
        let small = CanvasMark(shape: .rectangle, points: [CGPoint(x: 1700, y: 1400), CGPoint(x: 2300, y: 2000)])
        for marks in [[Self.box, small], [small, Self.box]] {
            let model = canvas(marks: marks)
            model.selection = nil
            tap(model, CGPoint(x: 2000, y: 1700))
            XCTAssertEqual(model.selection, small.id)
        }
    }

    /// The large box is selected, as it is once it is drawn. Red under: a tap taken for the start of a move, after which nothing in the box
    /// can be selected.
    @MainActor
    func testATapInsideTheSelectedBoxReachesWhatIsInIt() {
        let small = CanvasMark(shape: .ellipse, points: [CGPoint(x: 1700, y: 1400), CGPoint(x: 2100, y: 1800)])
        let line = CanvasMark(shape: .line, points: [CGPoint(x: 1700, y: 2050), CGPoint(x: 2300, y: 2050)])
        for tool in [nil, .rectangle, .line] as [CanvasShape?] {
            for (place, expected) in [(CGPoint(x: 1900, y: 1600), small.id), (CGPoint(x: 2000, y: 2050), line.id), (CGPoint(x: 2300, y: 1700), Self.box.id)] {
                let model = canvas(tool, marks: [Self.box, small, line])
                tap(model, place)
                XCTAssertEqual(model.selection, expected, "\(place)")
                XCTAssertEqual(model.marks, [Self.box, small, line])
            }
        }
    }

    /// Red under: a spot tool that sets no spot inside the selected box, or a drag there that sets one.
    @MainActor
    func testTheSpotToolSetsASpotInsideTheSelectedBox() {
        let model = canvas(.spot, marks: [Self.box])
        tap(model, CGPoint(x: 2100, y: 1800))
        assertPoints(model.marks.last, [CGPoint(x: 2100, y: 1800)])
        XCTAssertEqual(model.marks.count, 2)
        XCTAssertEqual(model.selection, model.marks.last?.id)
        model.selection = Self.box.id
        drag(model, CGPoint(x: 1900, y: 1500), to: CGPoint(x: 2100, y: 1500))
        XCTAssertEqual(model.marks.count, 2)
        assertPoints(model.marks.first, [CGPoint(x: 1700, y: 1200), CGPoint(x: 2700, y: 2200)])
    }

    /// Red under: an empty step for undo, when the corner is back where it was and only the order of the two points is another.
    @MainActor
    func testACornerThatComesBackChangesNothing() {
        let model = canvas(marks: [Self.box])
        var changes = 0
        model.onChange = { _ in changes += 1 }
        for corner in Self.box.handles {
            let (from, away) = (at(model, corner.x, corner.y), at(model, corner.x + 300, corner.y + 200))
            model.selection = Self.box.id
            model.began(CanvasContact(id: 1, source: .finger, location: from))
            model.moved(CanvasContact(id: 1, source: .finger, location: away))
            model.moved(CanvasContact(id: 1, source: .finger, location: from))
            model.ended(CanvasContact(id: 1, source: .finger, location: from))
        }
        XCTAssertEqual(changes, 0)
        XCTAssertEqual(model.marks, [Self.box])
        // A square in the picture's corner has no room for a step outwards.
        let edge = CanvasMark(shape: .rectangle, points: [.zero, CGPoint(x: 500, y: 500)])
        let atEdge = canvas(marks: [edge])
        atEdge.onChange = { _ in changes += 1 }
        for step in [CGSize(width: -1, height: 0), CGSize(width: 0, height: -1)] { atEdge.nudge(by: step, handle: 0) }
        XCTAssertEqual(changes, 0)
        XCTAssertEqual(atEdge.marks, [edge])
    }

    /// iPad's "Only Draw with Apple Pencil", and a room without the option. Red under: a finger's spot although only the Pencil draws, or a tap
    /// on the selected box's outline that takes the mark beside it.
    @MainActor
    func testATapInsideKeepsToTheRulesOfTheRoom() {
        let model = canvas(.spot, marks: [Self.box])
        model.fingersDraw = false
        tap(model, CGPoint(x: 2100, y: 1800))
        XCTAssertEqual(model.marks, [Self.box])
        XCTAssertEqual(model.selection, Self.box.id)
        let beside = CanvasMark(shape: .line, points: [CGPoint(x: 1560, y: 1300), CGPoint(x: 1560, y: 2100)])
        let plain = canvas(marks: [Self.box, beside])
        plain.boxesMoveByInside = false
        tap(plain, CGPoint(x: 1540, y: 1700))
        XCTAssertEqual(plain.selection, Self.box.id)
    }

    /// 20 points across, a finger's reach is 22: each corner keeps its place and the middle moves the box. Red under: the full reach inside.
    @MainActor
    func testASmallBoxStillMovesByItsMiddleAndChangesByItsCorners() {
        let small = CanvasMark(shape: .rectangle, points: [CGPoint(x: 2000, y: 1500), CGPoint(x: 2102.4, y: 1602.4)])
        let model = canvas(marks: [small])
        drag(model, CGPoint(x: 2051, y: 1551), to: CGPoint(x: 2151, y: 1551))
        assertPoints(model.marks.first, [CGPoint(x: 2100, y: 1500), CGPoint(x: 2202.4, y: 1602.4)])
        let corner = canvas(marks: [small])
        drag(corner, CGPoint(x: 2150, y: 1650), to: CGPoint(x: 2250, y: 1750))
        assertPoints(corner.marks.first, [CGPoint(x: 2000, y: 1500), CGPoint(x: 2202.4, y: 1702.4)])
    }

    /// The corners of an ellipse's frame lie outside it. Red under: the frame taken for the inside.
    @MainActor
    func testAnEllipseIsTakenByItsInsideNotItsFrames() {
        let ellipse = CanvasMark(shape: .ellipse, points: Self.box.points)
        XCTAssertTrue(ellipse.holds(CGPoint(x: 2000, y: 1250)))
        XCTAssertFalse(ellipse.holds(CGPoint(x: 1550, y: 1250)))
        XCTAssertTrue(Self.box.holds(CGPoint(x: 1550, y: 1250)))
        XCTAssertFalse(CanvasMark(shape: .line, points: Self.box.points).holds(CGPoint(x: 2000, y: 1700)))
    }

    /// Red under: a second finger that leaves the box half moved.
    @MainActor
    func testASecondFingerPutsTheBoxBackAndZooms() {
        let model = canvas(.rectangle, marks: [Self.box])
        let inside = at(model, 1900, 1700)
        model.began(CanvasContact(id: 1, source: .finger, location: inside))
        model.moved(CanvasContact(id: 1, source: .finger, location: CGPoint(x: inside.x + 30, y: inside.y)))
        XCTAssertNotEqual(model.touch.live, Self.box)
        model.began(CanvasContact(id: 2, source: .finger, location: CGPoint(x: inside.x + 120, y: inside.y)))
        XCTAssertNil(model.touch.live)
        XCTAssertEqual(model.marks, [Self.box])
    }
}
