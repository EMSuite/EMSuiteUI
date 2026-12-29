//
//  RoomUndoRulesTests.swift
//  The rules of the apps' first undo types, on the one that replaces them (plan 2.25). Each part names the app's test file it follows and
//  keeps its cases on a small stand-in for the room's model, written the way the room will use it. The apps' own tests run on the real
//  models when the rooms switch over.
//

import XCTest
@testable import ShellUndo

nonisolated final class RoomUndoRulesTests: XCTestCase {
    // MARK: Marks (MarkUndoTests)

    /// The Image room's marks: each addition and removal is an entry of the record, so undo must go through these methods.
    @MainActor private final class Measurements {
        private(set) var marks: [Mark] = []
        private(set) var record: [String] = []
        weak var session: Picture?

        init(session: Picture) { self.session = session }

        func add(_ mark: Mark, at index: Int? = nil) {
            guard session?.file != nil else { return }
            marks.insert(mark, at: index ?? marks.count)
            record.append("add \(mark.id)")
        }

        func remove(_ id: Int) {
            marks.removeAll { $0.id == id }
            record.append("remove \(id)")
        }

        func replace(_ mark: Mark) {
            guard let index = marks.firstIndex(where: { $0.id == mark.id }) else { return }
            marks[index] = mark
            record.append("change \(mark.id)")
        }

        func remove(_ ids: [Int], _ recorder: UndoRecorder<Measurements, ListChange<Mark>>, in undo: UndoManager?) {
            recorder.perform(.remove(ids.count > 1 ? .mark : .profile, count: ids.count, of: marks.count), in: undo) { model in
                ids.forEach(model.remove)
            }
        }
    }

    @MainActor private func threeMarks() -> (Measurements, UndoRecorder<Measurements, ListChange<Mark>>, Picture) {
        let session = Picture(), measurements = Measurements(session: session)
        for mark in [Mark(id: 1), Mark(id: 2, width: 5), Mark(id: 3)] { measurements.add(mark) }
        let recorder = UndoRecorder<Measurements, ListChange<Mark>>(measurements, scope: { $0.session?.file }, read: { $0.marks },
                                                                    write: { model, _, change in
            for edit in change.edits(on: model.marks) {
                switch edit {
                case .remove(let id): model.remove(id)
                case .replace(let mark): model.replace(mark)
                case .insert(let mark, let index): model.add(mark, at: index)
                }
            }
        })
        return (measurements, recorder, session)
    }

    @MainActor func testUndoPutsARemovedMarkBackInItsPlaceAndRedoRemovesItAgain() {
        let (measurements, recorder, session) = threeMarks()
        let marks = measurements.marks, undo = makeManager()
        act(undo) { measurements.remove([2], recorder, in: undo) }
        XCTAssertEqual(measurements.marks.map(\.id), [1, 3])
        XCTAssertEqual(undo.undoActionName, "Remove Profile")
        undo.undo()
        XCTAssertEqual(measurements.marks, marks, "the same id, points and width, in its place")
        XCTAssertEqual(measurements.record.last, "add 2", "the record follows")
        XCTAssertTrue(undo.canRedo)
        undo.redo()
        XCTAssertEqual(measurements.marks.map(\.id), [1, 3])
        undo.undo()
        XCTAssertEqual(measurements.marks, marks)
        XCTAssertNotNil(session.file)
    }

    @MainActor func testRemoveAllIsOneUndo() {
        let (measurements, recorder, session) = threeMarks()
        let marks = measurements.marks, undo = makeManager()
        act(undo) { measurements.remove([1, 2, 3], recorder, in: undo) }
        XCTAssertTrue(measurements.marks.isEmpty)
        XCTAssertEqual(undo.undoActionName, "Remove All Marks")
        undo.undo()
        XCTAssertEqual(measurements.marks, marks)
        XCTAssertFalse(undo.canUndo, "one step")
        XCTAssertNotNil(session.file)
    }

    @MainActor func testWithoutAManagerTheMarkIsStillRemoved() {
        let (measurements, recorder, session) = threeMarks()
        measurements.remove([1], recorder, in: nil)
        XCTAssertEqual(measurements.marks.count, 2)
        XCTAssertNotNil(session.file)
    }

    @MainActor func testAMarkIsNotPutBackOnAnotherImage() {
        let (measurements, recorder, session) = threeMarks()
        let undo = makeManager()
        act(undo) { measurements.remove([2], recorder, in: undo) }
        session.file = 2
        undo.undo()
        XCTAssertEqual(measurements.marks.map(\.id), [1, 3])
        XCTAssertFalse(undo.canRedo)
    }

    /// Something else took marks away since: the place in the list is past its end by now.
    @MainActor func testAMarkGoesToTheEndOfAListThatHasBecomeShorter() {
        let (measurements, recorder, session) = threeMarks()
        let undo = makeManager()
        act(undo) { measurements.remove([3], recorder, in: undo) }
        measurements.remove([1], recorder, in: nil)
        undo.undo()
        XCTAssertEqual(measurements.marks.map(\.id), [2, 3])
        XCTAssertNotNil(session.file)
    }

    @MainActor func testTheUndoDoesNotKeepTheImage() {
        let undo = makeManager()
        weak var lost: Picture?
        do {
            let (measurements, recorder, session) = threeMarks()
            lost = session
            act(undo) { measurements.remove([1], recorder, in: undo) }
        }
        XCTAssertNil(lost)
        undo.undo()
    }

    // MARK: The FFT region and its spots (FFTSpotUndoTests)

    @MainActor private final class Transform {
        /// What the region change and Find Spots bring back: the region with its spots. Spots compare by id, as an answer that came in
        /// since is no change of the person's.
        struct Step: Equatable {
            var region: String
            var spots: [Spot]
        }
        struct Spot: Identifiable, Equatable {
            let id: Int
            var number = 0
            var answer: Double?
            static func == (a: Spot, b: Spot) -> Bool { a.id == b.id }
        }
        var version = 1
        var region = "A"
        var spots = [Spot(id: 1), Spot(id: 2), Spot(id: 3)]
        var asked: [String] = []

        func setRegion(_ new: String) {
            guard new != region else { return }
            region = new
            spots = []
            asked.append(new)
        }
    }

    @MainActor private func regionRecorder(_ fft: Transform) -> UndoRecorder<Transform, ValueChange<Transform.Step>> {
        UndoRecorder(fft, scope: { $0.version }, read: { .init(region: $0.region, spots: $0.spots) }, write: { fft, step, _ in
            fft.setRegion(step.region)
            fft.spots = step.spots
        })
    }

    /// A number is given once: a spot whose number another has by now is not put back.
    @MainActor private func spotRecorder(_ fft: Transform) -> UndoRecorder<Transform, ListChange<Transform.Spot>> {
        UndoRecorder(fft, scope: { "\($0.version) \($0.region)" }, read: { $0.spots }, write: { fft, spots, _ in
            let numbers = spots.map(\.number).filter { $0 > 0 }
            if Set(numbers).count == numbers.count { fft.spots = spots }
        })
    }

    @MainActor func testASpotIsUndoneWhateverItsAnswerIsAndComesBackWithIt() {
        let fft = Transform(), undo = makeManager(), spots = spotRecorder(fft)
        act(undo) { spots.perform(.add(.spot), in: undo) { $0.spots.append(.init(id: 4, number: 4)) } }
        fft.spots[3].answer = 0.235
        undo.undo()
        XCTAssertEqual(fft.spots.map(\.id), [1, 2, 3], "the answer came in since, and is no change of the person's")
        undo.redo()
        XCTAssertEqual(fft.spots.last?.answer, 0.235, "not asked again")
    }

    @MainActor func testASpotIsNotPutBackBesideOneWithItsNumber() {
        let fft = Transform(), undo = makeManager(), spots = spotRecorder(fft)
        fft.spots[0].number = 1
        act(undo) { spots.perform(.remove(.spot), in: undo) { $0.spots.removeFirst() } }
        fft.spots.append(.init(id: 9, number: 1))
        undo.undo()
        XCTAssertEqual(fft.spots.map(\.id), [2, 3, 9])
        XCTAssertFalse(undo.canRedo)
    }

    @MainActor func testARegionChangeIsOneUndoThatBringsTheRegionAndItsSpotsBack() {
        let fft = Transform(), undo = makeManager(), region = regionRecorder(fft)
        act(undo) { region.perform(UndoName("Move Region"), in: undo) { $0.setRegion("B") } }
        XCTAssertTrue(fft.spots.isEmpty)
        undo.undo()
        XCTAssertEqual(fft.region, "A")
        XCTAssertEqual(fft.spots.map(\.id), [1, 2, 3])
        XCTAssertEqual(fft.asked, ["B", "A"], "the spectrum is asked for again")
        undo.redo()
        XCTAssertEqual(fft.region, "B")
        XCTAssertTrue(fft.spots.isEmpty)
        undo.undo()
        XCTAssertEqual(fft.spots.map(\.id), [1, 2, 3])
    }

    @MainActor func testASpotRemovedBeforeTheRegionChangeComesBackAfterBothUndos() {
        let fft = Transform(), undo = makeManager(), region = regionRecorder(fft), spots = spotRecorder(fft)
        act(undo) { spots.perform(.remove(.spot), in: undo) { $0.spots.removeFirst() } }
        act(undo) { region.perform(UndoName("Change Region"), in: undo) { $0.setRegion("B") } }
        undo.undo()
        XCTAssertEqual(fft.spots.map(\.id), [2, 3])
        undo.undo()
        XCTAssertEqual(fft.spots.map(\.id), [1, 2, 3])
    }

    @MainActor func testAnUndoOfASpotAfterANewRegionDoesNothing() {
        let fft = Transform(), undo = makeManager(), spots = spotRecorder(fft)
        act(undo) { spots.perform(.remove(.spot), in: undo) { $0.spots.removeFirst() } }
        fft.setRegion("B")
        undo.undo()
        XCTAssertTrue(fft.spots.isEmpty)
        XCTAssertFalse(undo.canRedo)
    }

    /// Find Spots answers later: the state from before it is taken first and the step registered with the answer.
    @MainActor func testFindSpotsIsOneUndoOnceItHasAnswered() async throws {
        let fft = Transform(), undo = makeManager(), region = regionRecorder(fft)
        let before = try XCTUnwrap(region.snapshot())
        await Task.yield()
        fft.spots = [.init(id: 8), .init(id: 9)]
        act(undo) { region.register(UndoName("Find Spots"), since: before, in: undo) }
        undo.undo()
        XCTAssertEqual(fft.spots.map(\.id), [1, 2, 3])
        undo.redo()
        XCTAssertEqual(fft.spots.map(\.id), [8, 9])
    }

    @MainActor func testNoUndoWithoutAChangeAndNoneAcrossANewReadOfTheFile() {
        let fft = Transform(), undo = makeManager(), region = regionRecorder(fft)
        region.perform(UndoName("Change Region"), in: undo) { $0.setRegion("A") }
        XCTAssertFalse(undo.canUndo)
        act(undo) { region.perform(UndoName("Change Region"), in: undo) { $0.setRegion("B") } }
        fft.version = 2
        undo.undo()
        XCTAssertEqual(fft.region, "B")
        XCTAssertFalse(undo.canRedo)
    }

    // MARK: Rings, spots and their scale; EELS references (DiffractionUndoTests, EELSReferenceUndoTests)

    @MainActor private final class Pattern {
        struct Marks: Equatable {
            var rings = [Mark(id: 1)]
            var spots = [Mark(id: 2)]
            var scale: Double? = 0.1
        }
        var marks = Marks()
    }

    @MainActor func testACalibratingRingComesBackWithItsScale() {
        let pattern = Pattern(), undo = makeManager(), before = pattern.marks
        let recorder = UndoRecorder<Pattern, ValueChange<Pattern.Marks>>(pattern, \.marks)
        act(undo) { recorder.perform(.remove(.ring), in: undo) { $0.marks.rings = []; $0.marks.scale = nil } }
        XCTAssertEqual(undo.undoActionName, "Remove Ring")
        undo.undo()
        XCTAssertEqual(pattern.marks, before)
        undo.redo()
        XCTAssertNil(pattern.marks.scale)
        XCTAssertEqual(pattern.marks.spots, before.spots)
    }

    /// The whole state is one value here, so anything added since stops the undo; nothing is lost.
    @MainActor func testAnUndoAfterANewMarkDoesNothing() {
        let pattern = Pattern(), undo = makeManager()
        let recorder = UndoRecorder<Pattern, ValueChange<Pattern.Marks>>(pattern, \.marks)
        act(undo) { recorder.perform(.remove(.spot), in: undo) { $0.marks.spots = [] } }
        pattern.marks.spots.append(Mark(id: 5))
        let now = pattern.marks
        undo.undo()
        XCTAssertEqual(pattern.marks, now)
        XCTAssertFalse(undo.canRedo)
    }

    /// Both lists are empty after the last reference went and after the file closed: only the file tells them apart.
    @MainActor func testAnUndoAfterTheFileClosedDoesNothing() {
        let session = Picture(), undo = makeManager()
        session.marks = [Mark(id: 1)]
        let recorder = markRecorder(session)
        act(undo) { recorder.perform(UndoName("Remove Reference"), in: undo) { $0.marks = [] } }
        session.file = nil
        undo.undo()
        XCTAssertTrue(session.marks.isEmpty)
        XCTAssertFalse(undo.canRedo)
    }

    // MARK: The scale set by hand (HandScaleTests)

    @MainActor private final class Scaled {
        private(set) var scale: Double?
        var refuses = false
        func set(_ new: Double?) { if !refuses { scale = new } }
    }

    @MainActor func testUndoReturnsTheEarlierScaleAndARefusedOneRegistersNothing() {
        let item = Scaled(), undo = makeManager()
        var status: [String] = []
        let recorder = UndoRecorder<Scaled, ValueChange<Double?>>(item, read: { $0.scale }, write: { item, scale, _ in item.set(scale) })
        recorder.onOutcome = { item, _ in status.append(item.scale.map { "Scale set by hand: \($0)" } ?? "The file's calibration again") }
        act(undo) { recorder.perform(UndoName("Set Scale"), in: undo) { $0.set(0.5) } }
        act(undo) { recorder.perform(UndoName("Set Scale"), in: undo) { $0.set(0.2) } }
        undo.undo()
        XCTAssertEqual(item.scale, 0.5, "the earlier hand scale, not the file's calibration")
        undo.undo()
        XCTAssertNil(item.scale)
        XCTAssertEqual(undo.redoActionName, "Set Scale")
        undo.redo()
        XCTAssertEqual(item.scale, 0.5)
        XCTAssertEqual(status, ["Scale set by hand: 0.5", "The file's calibration again", "Scale set by hand: 0.5"])

        item.refuses = true
        recorder.perform(UndoName("Set Scale"), in: undo) { $0.set(9) }
        undo.undo()
        XCTAssertEqual(item.scale, 0.5, "the undo is refused as well")
        XCTAssertFalse(undo.canUndo, "the refused change was no step")
    }

    // MARK: Imported labels and removed phases (4DSTEM Studio's ReplaceUndoTests)

    @MainActor private final class Window {
        struct Phase: Identifiable, Equatable {
            let id: Int
            var isMatrix = false
            var zone = [0, 0, 1]
        }
        var dataset = "a.h5"
        var labels: [String: [Int]] = [:]
        var phases = [Phase(id: 1, isMatrix: true), Phase(id: 2), Phase(id: 3)]

        func removePhase(_ id: Int) {
            let wasMatrix = phases.first { $0.id == id }?.isMatrix ?? false
            phases.removeAll { $0.id == id }
            if wasMatrix, !phases.isEmpty { phases[0].isMatrix = true }
        }
    }

    @MainActor func testImportedLabelsAreUndoneOnTheirDatasetOnly() {
        let window = Window(), undo = makeManager()
        var said = ""
        let recorder = UndoRecorder<Window, ValueChange<[String: [Int]]>>(window, scope: { $0.dataset }, \.labels)
        recorder.onOutcome = { said = $1.sentence }
        window.labels = ["1,1": [9, 9]]
        act(undo) { recorder.perform(UndoName("Import Labels"), in: undo) { $0.labels = ["0,0": [2, 3]] } }
        undo.undo()
        XCTAssertEqual(window.labels, ["1,1": [9, 9]], "the labels made by hand are back")
        undo.redo()
        XCTAssertEqual(window.labels, ["0,0": [2, 3]])

        window.dataset = "other.h5"
        window.labels = [:]
        undo.undo()
        XCTAssertTrue(window.labels.isEmpty, "not on another dataset")
        XCTAssertFalse(undo.canRedo)
        XCTAssertTrue(said.hasPrefix("Not undone: Import Labels"), said)
    }

    /// The list of phases with its one matrix: which phase that is counts apart from the phases themselves, so an edit of the phase that
    /// became the matrix does not stop the undo, and there is always one matrix.
    @MainActor private struct PhaseChange: UndoChange {
        let list: ListChange<Window.Phase>?
        let matrix: Int?

        init?(from: [Window.Phase], to: [Window.Phase]) {
            guard from != to else { return nil }
            list = ListChange(from: Self.plain(from), to: Self.plain(to))
            matrix = to.first { $0.isMatrix }?.id
        }

        func applied(to phases: [Window.Phase]) -> [Window.Phase]? {
            guard var next = list.map({ $0.applied(to: Self.plain(phases)) }) ?? Self.plain(phases) else { return nil }
            guard let index = next.firstIndex(where: { $0.id == matrix }) ?? next.indices.first else { return next }
            next[index].isMatrix = true
            return next
        }

        private static func plain(_ phases: [Window.Phase]) -> [Window.Phase] {
            phases.map { Window.Phase(id: $0.id, zone: $0.zone) }
        }
    }

    @MainActor private func phaseRecorder(_ window: Window) -> UndoRecorder<Window, PhaseChange> { UndoRecorder(window, \.phases) }

    @MainActor func testARemovedPhaseComesBackWhereItStoodAndAnEditMadeSinceSurvives() {
        let window = Window(), undo = makeManager()
        let recorder = phaseRecorder(window)
        act(undo) { recorder.perform(.remove(UndoThing("Phase")), in: undo) { $0.removePhase(2) } }
        XCTAssertEqual(undo.undoActionName, "Remove Phase")
        window.phases[1].zone = [1, 1, 0]
        undo.undo()
        XCTAssertEqual(window.phases.map(\.id), [1, 2, 3], "back in its place, not at the end")
        XCTAssertEqual(window.phases[2].zone, [1, 1, 0], "the later edit stays")
        undo.redo()
        XCTAssertEqual(window.phases.map(\.id), [1, 3])
    }

    @MainActor func testRemovingTheMatrixIsUndoneWithTheMatrixItMade() {
        let window = Window(), undo = makeManager()
        let recorder = phaseRecorder(window)
        act(undo) { recorder.perform(.remove(UndoThing("Phase")), in: undo) { $0.removePhase(1) } }
        XCTAssertEqual(window.phases.map(\.isMatrix), [true, false])
        undo.undo()
        XCTAssertEqual(window.phases.map(\.id), [1, 2, 3])
        XCTAssertEqual(window.phases.map(\.isMatrix), [true, false, false], "exactly one matrix, the first one")
    }

    @MainActor func testTheMatrixComesBackAfterTheOneItMadeWasEdited() {
        let window = Window(), undo = makeManager(), recorder = phaseRecorder(window)
        act(undo) { recorder.perform(.remove(UndoThing("Phase")), in: undo) { $0.removePhase(1) } }
        window.phases[0].zone = [1, 1, 2]
        undo.undo()
        XCTAssertEqual(window.phases.map(\.id), [1, 2, 3])
        XCTAssertEqual(window.phases.map(\.isMatrix), [true, false, false])
        XCTAssertEqual(window.phases[1].zone, [1, 1, 2], "the later edit stays")
    }

    @MainActor func testTheOnlyPhaseComesBackBesideANewOneAsTheOneMatrix() {
        let window = Window(), undo = makeManager(), recorder = phaseRecorder(window)
        window.phases = [.init(id: 1, isMatrix: true)]
        act(undo) { recorder.perform(.remove(UndoThing("Phase")), in: undo) { $0.removePhase(1) } }
        window.phases = [.init(id: 2, isMatrix: true)]
        undo.undo()
        XCTAssertEqual(window.phases.map(\.id), [1, 2])
        XCTAssertEqual(window.phases.map(\.isMatrix), [true, false])
    }
}
