//
//  UndoAvailabilityTests.swift
//  What the Undo and Redo buttons show follows the window's manager, whoever drives it.
//

import XCTest
@testable import ShellUndo

nonisolated final class UndoAvailabilityTests: XCTestCase {
    @MainActor func testTheButtonsFollowTheManager() {
        let picture = Picture(), undo = makeManager(), recorder = boxRecorder(picture), shown = UndoAvailability()
        XCTAssertFalse(shown.canUndo)
        XCTAssertEqual(shown.undoTitle, "Undo")
        shown.follow(undo)
        act(undo) { recorder.perform(.move(.fftBox), in: undo) { $0.box?.x = 20 } }
        XCTAssertTrue(shown.canUndo)
        XCTAssertEqual(shown.undoTitle, "Undo Move FFT Box")
        XCTAssertFalse(shown.canRedo)

        undo.undo()   // from the menu
        XCTAssertFalse(shown.canUndo)
        XCTAssertEqual(shown.redoTitle, "Redo Move FFT Box")
        shown.redo()  // the button
        XCTAssertEqual(picture.box?.x, 20)
        XCTAssertTrue(shown.canUndo)
        shown.undo()
        XCTAssertEqual(picture.box?.x, 10)
        shown.undo()
        XCTAssertEqual(picture.box?.x, 10, "nothing left, nothing done")

        recorder.forget()
        XCTAssertFalse(shown.canRedo)
        XCTAssertEqual(shown.redoTitle, "Redo")
    }

    @MainActor func testAnotherWindowsManagerIsNotFollowed() {
        let picture = Picture(), first = makeManager(), second = makeManager(), recorder = boxRecorder(picture), shown = UndoAvailability()
        shown.follow(first)
        shown.follow(second)
        act(first) { recorder.perform(.move(.fftBox), in: first) { $0.box?.x = 20 } }
        XCTAssertFalse(shown.canUndo)
        shown.follow(first)
        XCTAssertTrue(shown.canUndo)
        act(second) { recorder.perform(.move(.fftBox), in: second) { $0.box?.x = 30 } }
        XCTAssertFalse(shown.canUndo, "the steps on the first window went, and its buttons know")
        shown.follow(second)
        XCTAssertTrue(shown.canUndo)
        shown.follow(nil)
        XCTAssertFalse(shown.canUndo)
    }
}
