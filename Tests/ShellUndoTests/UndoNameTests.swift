//
//  UndoNameTests.swift
//  The words of the steps in the menu (plan 2.25). The apps' names of today stay: Remove Distance, Remove Ring, Remove All Spots.
//

import XCTest
@testable import ShellUndo

nonisolated final class UndoNameTests: XCTestCase {
    func testRemovalsSayWhatWentAndHowMuch() {
        XCTAssertEqual(UndoName.remove(.distance).text, "Remove Distance")
        XCTAssertEqual(UndoName.remove(.spot, count: 1, of: 1).text, "Remove Spot", "the last one is one, not all")
        XCTAssertEqual(UndoName.remove(.spot, count: 2, of: 5).text, "Remove Spots")
        XCTAssertEqual(UndoName.remove(.spot, count: 5, of: 5).text, "Remove All Spots")
        XCTAssertEqual(UndoName.remove(.fftBox, count: 2, of: 2).text, "Remove All FFT Boxes")
        XCTAssertEqual(UndoName.clear(.calibrationRing).text, "Clear Calibration Ring")
        XCTAssertEqual(UndoName.add(UndoThing("Phase")).text, "Add Phase")
    }

    func testADragIsNamedAfterWhatItDid() {
        let box = UndoOutline.box(x: 10, y: 20, width: 64, height: 64)
        XCTAssertEqual(UndoName.drag(.fftBox, from: box, to: .box(x: 12, y: 20, width: 64, height: 64)).text, "Move FFT Box")
        XCTAssertEqual(UndoName.drag(.fftBox, from: box, to: .box(x: 4, y: 14, width: 70, height: 70)).text, "Resize FFT Box",
                       "a corner moves the box and changes its size")
        XCTAssertEqual(UndoName.drag(.fftBox, from: box, to: .box(x: 10, y: 20, width: 64, height: 64, angle: 0.2)).text, "Rotate FFT Box")
        XCTAssertEqual(UndoName.drag(.fftBox, from: .box(x: 0, y: 0, width: 8, height: 8, angle: 0.3),
                                     to: .box(x: 5, y: 0, width: 8, height: 8, angle: 0.1 + 0.2)).text, "Move FFT Box")

        let detector = UndoOutline.circle(x: 128, y: 128, radii: 20, 60)
        XCTAssertEqual(UndoName.drag(.detector, from: detector, to: .circle(x: 130, y: 128, radii: 20, 60)).text, "Move Detector")
        XCTAssertEqual(UndoName.drag(.detector, from: detector, to: .circle(x: 128, y: 128, radii: 25, 60)).text, "Resize Detector",
                       "the inner radius alone")
        XCTAssertEqual(UndoName.drag(.calibrationRing, from: .circle(x: 0, y: 0, radii: 30), to: .circle(x: 0, y: 0, radii: 31)).text,
                       "Resize Calibration Ring")
    }

    func testAMarkMovedAsAWholeIsAMoveAndOneEndOfItAChange() {
        let line = [(x: 0.1, y: 0.2), (x: 10.7, y: 3.3)]
        let moved = line.map { (x: $0.x + 1234.56, y: $0.y + 0.3) }
        XCTAssertEqual(UndoName.drag(.distance, from: .points(line), to: .points(moved)).text, "Move Distance", "whatever the last bits are")
        XCTAssertEqual(UndoName.drag(.distance, from: .points(line), to: .points([line[0], (x: 11, y: 3.3)])).text, "Change Distance")
        XCTAssertEqual(UndoName.drag(.distance, from: .points(line), to: .points([(x: 1, y: 0.2), line[1]])).text, "Change Distance")
    }
}
