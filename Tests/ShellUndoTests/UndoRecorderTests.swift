//
//  UndoRecorderTests.swift
//  A drag is one step (plan 2.25), on a real `UndoManager`. A recorder makes the group of each step itself; `act` puts one of the
//  test's own around it, as an app does.
//

import XCTest
@testable import ShellUndo

nonisolated final class UndoRecorderTests: XCTestCase {
    // MARK: Drags

    @MainActor func testADragIsOneStepHoweverManyPositionsItWentThrough() {
        let picture = Picture(), undo = makeManager(), recorder = boxRecorder(picture)
        let start = picture.box
        for step in 1...200 { recorder.drag(.move(.fftBox), in: undo) { $0.box?.x = 10 + Double(step) } }
        XCTAssertTrue(recorder.isDragging)
        XCTAssertFalse(undo.canUndo, "nothing to undo before the finger is up")
        act(undo) { recorder.endDrag() }
        XCTAssertFalse(recorder.isDragging)
        XCTAssertEqual(undo.undoActionName, "Move FFT Box")

        undo.undo()
        XCTAssertEqual(picture.box, start)
        XCTAssertFalse(undo.canUndo, "one step")
        undo.redo()
        XCTAssertEqual(picture.box?.x, 210)
        undo.undo()
        XCTAssertEqual(picture.box, start)
    }

    @MainActor func testADragIsNamedAtItsEnd() {
        let picture = Picture(), undo = makeManager(), recorder = boxRecorder(picture)
        func drag(_ body: (Picture) -> Void) {
            recorder.drag({ before, after in
                guard let before, let after else { return .add(.fftBox) }
                return .drag(.fftBox, from: before.outline, to: after.outline)
            }, in: undo, body)
        }
        drag { $0.box?.x = 11 }
        drag { $0.box = Box(x: 12, y: 12, side: 80) }
        act(undo) { recorder.endDrag() }
        XCTAssertEqual(undo.undoActionName, "Resize FFT Box")
        drag { $0.box?.x = 40 }
        act(undo) { recorder.endDrag() }
        XCTAssertEqual(undo.undoActionName, "Move FFT Box")
    }

    @MainActor func testADragBackToItsStartKeepsTheRedo() {
        let picture = Picture(), undo = makeManager(), recorder = boxRecorder(picture)
        act(undo) { recorder.perform(.move(.fftBox), in: undo) { $0.box?.x = 50 } }
        undo.undo()
        recorder.drag(.move(.fftBox), in: undo) { $0.box?.x = 11 }
        recorder.drag(.move(.fftBox), in: undo) { $0.box?.x = 10 }
        recorder.endDrag()
        XCTAssertFalse(undo.canUndo)
        XCTAssertTrue(undo.canRedo, "a touch that changed nothing costs nothing")
    }

    @MainActor func testACancelledDragGoesBackAndKeepsTheRedo() {
        let picture = Picture(), undo = makeManager(), recorder = boxRecorder(picture)
        let start = picture.box
        act(undo) { recorder.perform(.move(.fftBox), in: undo) { $0.box?.x = 50 } }
        undo.undo()
        recorder.drag(.move(.fftBox), in: undo) { $0.box?.x = 99 }
        recorder.cancelDrag()
        XCTAssertEqual(picture.box, start)
        XCTAssertTrue(undo.canRedo)
        recorder.drag(.move(.fftBox), in: undo) { $0.box?.x = 98 }
        XCTAssertEqual(picture.box, start, "the finger still moves, but the drag is over")
        recorder.endDrag()   // the gesture's own end, after the cancel
        XCTAssertFalse(undo.canUndo)

        recorder.drag(.move(.fftBox), in: undo) { $0.box?.x = 20 }
        act(undo) { recorder.endDrag() }
        undo.undo()
        XCTAssertEqual(picture.box, start, "the next drag is a step again")
    }

    /// ⌘Z with the finger still down: the drag goes, then the step before it is undone as if there had been no drag.
    @MainActor func testAnUndoDuringADragDropsTheRestOfTheDrag() {
        let picture = Picture(), undo = makeManager(), recorder = boxRecorder(picture)
        let start = picture.box
        act(undo) { recorder.perform(.move(.fftBox), in: undo) { $0.box?.x = 50 } }
        recorder.drag(.move(.fftBox), in: undo) { $0.box?.x = 70 }
        undo.undo()
        XCTAssertEqual(picture.box, start)
        recorder.drag(.move(.fftBox), in: undo) { $0.box?.x = 71 }
        XCTAssertEqual(picture.box, start, "the finger is still down, but the drag is over")
        recorder.endDrag()
        XCTAssertFalse(undo.canUndo)
        undo.redo()
        XCTAssertEqual(picture.box?.x, 50)
    }

    @MainActor func testAnUndoOfAnotherThingEndsTheDragToo() {
        let picture = Picture(), undo = makeManager(), box = boxRecorder(picture), marks = markRecorder(picture), start = picture.box
        act(undo) { marks.perform(.add(.mark), in: undo) { $0.marks = [Mark(id: 1)] } }
        box.drag(.move(.fftBox), in: undo) { $0.box?.x = 70 }
        undo.undo()
        XCTAssertTrue(picture.marks.isEmpty)
        XCTAssertEqual(picture.box, start)
        XCTAssertFalse(box.isDragging)
        box.endDrag()
        XCTAssertFalse(undo.canUndo, "the end of a drag that was taken back is no step")

        box.drag(.move(.fftBox), in: undo) { $0.box?.x = 70 }
        let other = makeManager(), others = boxRecorder(Picture())
        act(other) { others.perform(.move(.fftBox), in: other) { $0.box?.x = 1 } }
        other.undo()
        XCTAssertTrue(box.isDragging, "an undo in another window does not touch it")
    }

    /// A model that shows the drag first and takes it at the end, as the FFT region does.
    @MainActor private final class Region {
        var shown = 10
        var taken = 10
    }

    @MainActor func testADragThatIsOnlyShownIsTakenAtItsEndAndTakenBackByACancel() {
        let region = Region(), undo = makeManager()
        let recorder = UndoRecorder<Region, ValueChange<Int>>(region, read: { $0.taken }, write: { region, value, _ in
            region.taken = value
            region.shown = value
        }, commit: { $0.taken = $0.shown })
        recorder.drag(.move(.fftBox), in: undo) { $0.shown = 50 }
        recorder.cancelDrag()
        recorder.endDrag()
        XCTAssertEqual(region.shown, 10)
        XCTAssertFalse(undo.canUndo)
        recorder.drag(.move(.fftBox), in: undo) { $0.shown = 50 }
        act(undo) { recorder.endDrag() }
        XCTAssertEqual(region.taken, 50)
        undo.undo()
        XCTAssertEqual(region.shown, 10)
        XCTAssertEqual(region.taken, 10)
    }

    /// ⌫ with the finger still down, on a manager as a window has it: the drag up to there is a step, and the key the next one.
    @MainActor func testAKeyDuringADragLosesNothing() {
        let picture = Picture(), undo = UndoManager(), recorder = boxRecorder(picture)
        recorder.drag(.move(.fftBox), in: undo) { $0.box?.x = 70 }
        recorder.perform(.clear(.fftBox), in: undo) { $0.box = nil }
        XCTAssertFalse(recorder.isDragging)
        XCTAssertEqual(undo.undoActionName, "Clear FFT Box")
        undo.undo()
        XCTAssertEqual(picture.box?.x, 70)
        undo.undo()
        XCTAssertEqual(picture.box?.x, 10)
        XCTAssertFalse(undo.canUndo)
        undo.redo()
        undo.redo()
        XCTAssertNil(picture.box)
    }

    @MainActor func testADragThatOutlivesItsFileRegistersNothing() {
        let picture = Picture(), undo = makeManager(), recorder = boxRecorder(picture)
        recorder.drag(.move(.fftBox), in: undo) { $0.box?.x = 70 }
        picture.file = 2
        picture.box = nil
        recorder.endDrag()
        XCTAssertFalse(undo.canUndo)
        XCTAssertNil(picture.box)
        picture.box = Box(x: 5, y: 5, side: 8)
        recorder.drag(.move(.fftBox), in: undo) { $0.box?.x = 1 }
        picture.file = 3
        picture.box = nil
        recorder.cancelDrag()
        recorder.endDrag()
        XCTAssertNil(picture.box, "nor does a cancel bring the other file's box here")
        XCTAssertFalse(undo.canUndo)
    }

    // MARK: Arrow keys, on a manager that groups by event as a window's does

    @MainActor func testAHeldArrowKeyIsOneStepAndAPauseBeginsTheNext() {
        let picture = Picture(), undo = UndoManager(), recorder = boxRecorder(picture)
        var time = 100.0
        recorder.now = { time }
        func press() { recorder.nudge(.move(.fftBox), in: undo) { $0.box?.x += 1 } }
        event(undo) { press() }
        for _ in 1..<30 { time += 0.05; press() }
        XCTAssertEqual(picture.box?.x, 40)
        time += 1
        event(undo) { press() }
        undo.undo()
        XCTAssertEqual(picture.box?.x, 40)
        undo.undo()
        XCTAssertEqual(picture.box?.x, 10)
        XCTAssertFalse(undo.canUndo)
        undo.redo()
        XCTAssertEqual(picture.box?.x, 40)
    }

    @MainActor func testArrowKeysDoNotJoinAcrossAnythingElse() {
        let picture = Picture(), undo = UndoManager(), recorder = boxRecorder(picture)
        recorder.now = { 100 }
        func press() { event(undo) { recorder.nudge(.move(.fftBox), in: undo) { $0.box?.x += 1 } } }
        press()                                                                                                  // 11
        event(undo) { recorder.perform(.change(.fftBox), in: undo) { $0.box?.side = 32 } }
        press()                                                                                                  // 12
        undo.undo()
        XCTAssertEqual(picture.box, Box(x: 11, y: 10, side: 32))
        press()                                                                                                  // 12, after an undo
        undo.undo()
        XCTAssertEqual(picture.box, Box(x: 11, y: 10, side: 32), "a press after an undo is a step of its own")
        press()
        picture.box?.y = 90                                                                                      // changed by something else
        press()
        undo.undo()
        XCTAssertEqual(picture.box, Box(x: 12, y: 90, side: 32))
    }

    /// The state is the one the last press left in each case, but another step or an undo came between.
    @MainActor func testArrowKeysDoNotJoinAStepThatIsNoLongerTheLast() {
        let picture = Picture(), undo = UndoManager(), recorder = boxRecorder(picture), marks = markRecorder(picture)
        recorder.now = { 100 }
        func press() { event(undo) { recorder.nudge(.move(.fftBox), in: undo) { $0.box?.x += 1 } } }
        press()                                                                                                  // 11
        undo.undo()
        undo.redo()
        press()                                                                                                  // 12
        undo.undo()
        XCTAssertEqual(picture.box?.x, 11, "after an undo and its redo")

        press()                                                                                                  // 12
        for side in [32.0, 64] { event(undo) { recorder.perform(.change(.fftBox), in: undo) { $0.box?.side = side } } }
        press()                                                                                                  // 13
        for _ in 1...3 { undo.undo() }
        XCTAssertEqual(picture.box, Box(x: 12, y: 10, side: 64), "after two changes that cancel out")

        undo.undo()
        press()                                                                                                  // 12
        event(undo) { marks.perform(.add(.mark), in: undo) { $0.marks = [Mark(id: 1)] } }
        undo.undo()
        XCTAssertTrue(undo.canRedo)
        press()                                                                                                  // 13
        XCTAssertFalse(undo.canRedo, "a new change ends the redo, as every other does")
        undo.undo()
        XCTAssertEqual(picture.box?.x, 12)

        press()                                                                                                  // 13
        event(undo) { marks.perform(.move(.fftBox), in: undo) { $0.marks = [Mark(id: 1)] } }
        press()                                                                                                  // 14
        undo.undo()
        XCTAssertEqual(picture.box?.x, 13, "after a change of another thing, even one with the same name")
        XCTAssertEqual(picture.marks.count, 1)

        press()                                                                                                  // 14
        func type() {                                                                                            // a text field's own undo
            event(undo) {
                undo.registerUndo(withTarget: picture) { [weak undo] picture in undo?.registerUndo(withTarget: picture) { _ in } }
                undo.setActionName("Typing")
            }
        }
        type()
        press()                                                                                                  // 15
        undo.undo()
        XCTAssertEqual(picture.box?.x, 14, "after a step no recorder made")

        press()                                                                                                  // 15
        type()
        undo.undo()
        press()                                                                                                  // 16
        undo.undo()
        XCTAssertEqual(picture.box?.x, 15, "nor after its undo")

        press()                                                                                                  // 16
        undo.removeAllActions()
        press()                                                                                                  // 17
        undo.undo()
        XCTAssertEqual(picture.box?.x, 16, "after the list was cleared")
    }

    @MainActor func testArrowKeysDoNotJoinAStepOfAnotherNameFileOrWindow() {
        let picture = Picture(), undo = UndoManager(), other = UndoManager(), recorder = boxRecorder(picture)
        recorder.now = { 100 }
        func press(_ name: UndoName = .move(.fftBox), in manager: UndoManager) {
            event(manager) { recorder.nudge(name, in: manager) { $0.box?.x += 1 } }
        }
        func foreignStep(_ name: UndoName, in manager: UndoManager) {
            event(manager) {
                manager.registerUndo(withTarget: picture) { _ in }
                manager.setActionName(name.text)
            }
        }
        press(in: undo)                                                                                          // 11
        foreignStep(.change(.fftBox), in: undo)
        press(.change(.fftBox), in: undo)                                                                        // 12
        undo.undo()
        XCTAssertEqual(picture.box?.x, 11, "the list says Change, the last press was a Move")

        press(in: undo)                                                                                          // 12
        picture.file = 2
        press(in: undo)                                                                                          // 13
        undo.undo()
        XCTAssertEqual(picture.box?.x, 12, "another file with the same box")

        press(in: undo)                                                                                          // 13
        foreignStep(.move(.fftBox), in: other)
        press(in: other)                                                                                         // 14
        other.undo()
        XCTAssertEqual(picture.box?.x, 13, "another window's undo manager")
    }

    @MainActor func testArrowKeysThatEndWhereTheyBeganAreStillUndone() {
        let picture = Picture(), undo = UndoManager(), recorder = boxRecorder(picture)
        recorder.now = { 100 }
        event(undo) { recorder.nudge(.move(.fftBox), in: undo) { $0.box?.x += 1 } }
        event(undo) { recorder.nudge(.move(.fftBox), in: undo) { $0.box?.x -= 1 } }
        undo.undo()
        XCTAssertEqual(picture.box?.x, 11, "an undo always shows a change")
        undo.undo()
        XCTAssertEqual(picture.box?.x, 10)
    }

    // MARK: Steps

    @MainActor func testAChangeOfNothingRegistersNothingAndWithoutAManagerTheChangeIsMade() {
        let picture = Picture(), undo = makeManager(), recorder = markRecorder(picture)
        recorder.perform(.remove(.mark), in: undo) { $0.marks.removeAll() }
        XCTAssertFalse(undo.canUndo)
        recorder.perform(.add(.mark), in: nil) { $0.marks = [Mark(id: 1)] }
        recorder.nudge(.move(.mark), in: nil) { $0.marks[0].width = 2 }
        recorder.drag(.move(.mark), in: nil) { $0.marks[0].width = 3 }
        recorder.endDrag()
        XCTAssertEqual(picture.marks, [Mark(id: 1, width: 3)])
    }

    @MainActor func testTwoThingsShareOneUndoInOrder() {
        let picture = Picture(), undo = makeManager()
        let box = boxRecorder(picture), marks = markRecorder(picture)
        act(undo) { box.perform(.move(.fftBox), in: undo) { $0.box?.x = 20 } }
        act(undo) { marks.perform(.add(.distance), in: undo) { $0.marks.append(Mark(id: 1)) } }
        act(undo) { box.perform(.move(.fftBox), in: undo) { $0.box?.x = 30 } }
        undo.undo()
        XCTAssertEqual(picture.box?.x, 20)
        XCTAssertEqual(undo.undoActionName, "Add Distance")
        undo.undo()
        XCTAssertTrue(picture.marks.isEmpty)
        undo.undo()
        XCTAssertEqual(picture.box?.x, 10)
        for _ in 1...3 { undo.redo() }
        XCTAssertEqual(picture.box?.x, 30)
        XCTAssertEqual(picture.marks.count, 1)
    }

    /// The model may make something else of a state than it was given (a clamped value): the way back starts from what it made.
    @MainActor func testTheRedoStartsFromWhatTheModelMadeOfTheUndo() {
        let picture = Picture(), undo = makeManager()
        var limit = 1000.0
        let recorder = UndoRecorder<Picture, ValueChange<Box?>>(picture, read: { $0.box }, write: { picture, box, _ in
            picture.box = box.map { Box(x: min($0.x, limit), y: $0.y, side: $0.side) }
        })
        picture.box?.x = 500
        act(undo) { recorder.perform(.move(.fftBox), in: undo) { $0.box?.x = 20 } }
        limit = 300
        undo.undo()
        XCTAssertEqual(picture.box?.x, 300)
        undo.redo()
        XCTAssertEqual(picture.box?.x, 20)
    }

    @MainActor func testTheOutcomeIsSaid() {
        let picture = Picture(), undo = makeManager(), recorder = boxRecorder(picture)
        var said: [String] = []
        recorder.onOutcome = { said.append($1.sentence) }
        act(undo) { recorder.perform(.move(.fftBox), in: undo) { $0.box?.x = 20 } }
        undo.undo()
        undo.redo()
        picture.box?.x = 77
        undo.undo()
        XCTAssertEqual(picture.box?.x, 77)
        XCTAssertFalse(undo.canRedo)
        act(undo) { recorder.perform(.clear(.fftBox), in: undo) { $0.box = nil } }
        undo.undo()
        picture.file = 2
        undo.redo()
        XCTAssertEqual(said, ["Undone: Move FFT Box", "Redone: Move FFT Box", "Not undone: Move FFT Box no longer fits what is there now",
                              "Undone: Clear FFT Box", "Not redone: Clear FFT Box no longer fits what is there now"])
    }

    @MainActor func testStepsInEventsOfTheirOwnAreApart() {
        let picture = Picture(), undo = UndoManager(), recorder = boxRecorder(picture)
        for x in 11...20 { event(undo) { recorder.drag(.move(.fftBox), in: undo) { $0.box?.x = Double(x) } } }
        event(undo) { recorder.endDrag() }
        event(undo) { recorder.perform(.clear(.fftBox), in: undo) { $0.box = nil } }
        undo.undo()
        XCTAssertEqual(picture.box?.x, 20)
        XCTAssertEqual(undo.undoActionName, "Move FFT Box")
        undo.undo()
        XCTAssertEqual(picture.box?.x, 10)
        XCTAssertFalse(undo.canUndo)
        undo.redo()
        undo.redo()
        XCTAssertNil(picture.box)
    }

    /// The run loop does not turn once here: nothing of the manager's own grouping separates these steps.
    @MainActor func testEachStepIsAnUndoOfItsOwnInOneEvent() {
        let picture = Picture(), undo = UndoManager(), recorder = boxRecorder(picture)
        var time = 0.0
        recorder.now = { time }
        for x in 11...20 { recorder.drag(.move(.fftBox), in: undo) { $0.box?.x = Double(x) } }
        recorder.endDrag()
        XCTAssertEqual(undo.groupingLevel, 0, "the drag's group is closed")
        for x in 21...30 {
            time += 0.1
            recorder.nudge(.move(.fftBox), in: undo) { $0.box?.x = Double(x) }
            XCTAssertEqual(undo.groupingLevel, 0, "a key leaves no group open, not even an empty one")
        }
        recorder.perform(.clear(.fftBox), in: undo) { $0.box = nil }
        XCTAssertTrue(undo.groupsByEvent, "as the app set it")
        undo.undo()
        XCTAssertEqual(picture.box?.x, 30)
        undo.undo()
        XCTAssertEqual(picture.box?.x, 20, "one undo for the ten keys")
        undo.undo()
        XCTAssertEqual(picture.box?.x, 10)
        XCTAssertFalse(undo.canUndo)
        for _ in 1...3 { undo.redo() }
        XCTAssertNil(picture.box)
        XCTAssertFalse(undo.canRedo)
        XCTAssertTrue(undo.canUndo)
    }

    /// What an app does to make one undo of several steps, on a manager that groups by event as a window's does.
    @MainActor func testStepsInTheAppsOwnGroupAreOneUndo() {
        let picture = Picture(), other = Picture(), undo = UndoManager(), recorder = boxRecorder(picture), others = boxRecorder(other)
        undo.beginUndoGrouping()
        recorder.perform(.move(.fftBox), in: undo) { $0.box?.x = 20 }
        others.perform(.move(.detector), in: undo) { $0.box?.x = 30 }
        undo.endUndoGrouping()
        undo.undo()
        XCTAssertEqual(picture.box?.x, 10)
        XCTAssertEqual(other.box?.x, 10)
        XCTAssertFalse(undo.canUndo)
        undo.redo()
        XCTAssertEqual(picture.box?.x, 20)
        XCTAssertEqual(other.box?.x, 30)
    }

    /// When something else registered in the event, or the app closed a group in it, a step joins that, as anything in one event does. A step never closes a group it did not
    /// open: the manager would stop the app at the `endUndoGrouping()` of whoever opened it.
    @MainActor func testAStepLeavesAGroupItDidNotOpenToItsOwner() {
        let picture = Picture(), other = Picture(), undo = UndoManager(), recorder = boxRecorder(picture)
        recorder.perform(.move(.fftBox), in: undo) { $0.box?.x = 15 }
        XCTAssertEqual(undo.groupingLevel, 0)
        undo.registerUndo(withTarget: other) { $0.box?.x = 5 }
        recorder.perform(.move(.fftBox), in: undo) { $0.box?.x = 20 }
        XCTAssertEqual(undo.groupingLevel, 1, "the event's group is still open")
        for x in [30.0, 40] {
            undo.beginUndoGrouping()
            recorder.perform(.move(.fftBox), in: undo) { $0.box?.x = x }
            recorder.perform(.change(.fftBox), in: undo) { $0.box?.side = x }
            undo.endUndoGrouping()
            XCTAssertEqual(undo.groupingLevel, 1)
        }
        recorder.perform(.clear(.fftBox), in: undo) { $0.box = nil }
        undo.undo()
        XCTAssertEqual(picture.box?.x, 15, "one undo for what shared the event")
        XCTAssertEqual(picture.box?.side, 64)
        XCTAssertEqual(other.box?.x, 5)
        undo.undo()
        XCTAssertEqual(picture.box?.x, 10, "the step before it had a group of its own")
        XCTAssertFalse(undo.canUndo)
    }

    /// The same when the event's group was closed by hand: the manager opens it once per event, so the app's own is then the only one.
    @MainActor func testAStepDoesNotCloseTheAppsGroupForTheEvents() {
        let picture = Picture(), other = Picture(), undo = UndoManager(), recorder = boxRecorder(picture)
        undo.registerUndo(withTarget: other) { $0.box?.x = 5 }
        undo.endUndoGrouping()
        undo.beginUndoGrouping()
        let level = undo.groupingLevel
        recorder.perform(.move(.fftBox), in: undo) { $0.box?.x = 20 }
        recorder.perform(.change(.fftBox), in: undo) { $0.box?.side = 32 }
        XCTAssertEqual(undo.groupingLevel, level)
        undo.endUndoGrouping()
        undo.undo()
        XCTAssertEqual(picture.box?.x, 10)
        XCTAssertEqual(picture.box?.side, 64)
        XCTAssertEqual(other.box?.x, 10, "an undo of its own")
        undo.undo()
        XCTAssertEqual(other.box?.x, 5)
        XCTAssertFalse(undo.canUndo)
    }

    /// While the app has registration off, a step leaves no empty undo behind.
    @MainActor func testNoEmptyUndoWhileRegistrationIsOff() {
        let picture = Picture(), undo = UndoManager(), recorder = boxRecorder(picture)
        undo.disableUndoRegistration()
        recorder.perform(.move(.fftBox), in: undo) { $0.box?.x = 20 }
        undo.enableUndoRegistration()
        XCTAssertEqual(picture.box?.x, 20)
        XCTAssertFalse(undo.canUndo)
    }

    // MARK: Lifetime

    @MainActor func testAStepKeepsNeitherTheModelNorTheRecorder() {
        let undo = makeManager()
        weak var lostPicture: Picture?, lostRecorder: UndoRecorder<Picture, ValueChange<Box?>>?
        do {
            let picture = Picture(), recorder = boxRecorder(picture)
            lostPicture = picture
            lostRecorder = recorder
            act(undo) { recorder.perform(.move(.fftBox), in: undo) { $0.box?.x = 20 } }
            XCTAssertTrue(undo.canUndo)
        }
        XCTAssertNil(lostPicture)
        XCTAssertNil(lostRecorder)
        XCTAssertFalse(undo.canUndo, "its steps went with it")
        undo.undo()
    }

    @MainActor func testForgettingLeavesTheStepsOfOthers() {
        let picture = Picture(), other = Picture(), undo = makeManager()
        let recorder = boxRecorder(picture), others = boxRecorder(other)
        act(undo) { others.perform(.move(.detector), in: undo) { $0.box?.x = 20 } }
        act(undo) { recorder.perform(.move(.fftBox), in: undo) { $0.box?.x = 20 } }
        recorder.forget()
        XCTAssertEqual(undo.undoActionName, "Move Detector")
        undo.undo()
        XCTAssertEqual(other.box?.x, 10)
        XCTAssertEqual(picture.box?.x, 20)
    }
}
