//
//  EDXWorkTests.swift
//  The work done on a file as a value (`EDXSession.work`) and a room started on it (`bind(_:restoring:)`), EMSuiteUI#325, on
//  EDXSessionTests' planted two-pixel Al-Mg-Si image.
//
//  Red before: neither existed; a file opened again started empty.
//

import Observation
import os
import XCTest
import SpectroCore
import SpectroEDX
@testable import ShellEDXModel

nonisolated final class EDXWorkTests: XCTestCase {

    private static let left = PixelRect(x0: 0, y0: 0, x1: 1, y1: 1), right = PixelRect(x0: 1, y0: 0, x1: 2, y1: 1)

    @MainActor private func openRoom(restoring work: EDXWork? = nil) async -> EDXSession {
        let session = EDXSession(host: .test)
        session.quickLimit = .seconds(3600)                       // a busy test machine is not a slow fit
        await session.bind(EDXSessionTests.source(), restoring: work).value
        await session.settled()
        return session
    }

    /// The value as an app keeps it: written and read back.
    private func stored(_ work: EDXWork) throws -> EDXWork {
        try JSONDecoder().decode(EDXWork.self, from: JSONEncoder().encode(work))
    }

    /// Nothing done, nothing to keep: no image, or Auto ID's own picks on the whole map; settings brought along from the file before are
    /// not work on this one. Mutation: Auto ID's picks counted; the settings compared with the defaults.
    @MainActor func testAnUntouchedFileHasNoWork() async {
        let session = EDXSession(host: .test)
        XCTAssertNil(session.work)
        await session.bind(EDXSessionTests.source()).value
        await session.settled()
        XCTAssertFalse(session.picks.isEmpty, "precondition: Auto ID picked")
        XCTAssertNil(session.work)
        session.changeMethod(background: .empiricalWithAlEdge)
        XCTAssertNotNil(session.work)
        await session.bind(EDXSessionTests.source()).value
        await session.settled()
        XCTAssertEqual(session.method.background, .empiricalWithAlEdge, "precondition: the method outlives the file")
        XCTAssertNil(session.work)
    }

    /// Everything a person can choose comes back through JSON: the elements with role, family and lines, those taken out, the regions with
    /// name, number, colour and visibility, the lines, what is selected, the method, the map settings, and the fit, which is run again and
    /// equals the first one. The next region drawn takes the next number. Mutation: Auto ID run over the restored picks (the element taken
    /// out by hand is found again only if `dismissed` is lost too, so `autoID` is read); a counter not restored; Quantify not run.
    @MainActor func testTheWorkComesBackAndQuantifyRunsAgain() async throws {
        let first = await openRoom()
        first.toggle("Mg")                                        // taken out by hand
        first.toggle("Cu")
        first.setRole(.fitOnly, of: "Cu")
        first.setFamily(.L, of: "Cu")
        first.toggleLine("Cu_La", of: "Cu")
        first.drawRectangle(Self.left)
        first.drawRectangle(Self.right)
        first.removePin(first.pins[0].id)
        first.drawEllipse(Self.left)
        first.renamePin(first.pins[0].id, to: "Precipitate")
        first.setPinColor(first.pins[0].id, EDXPinColor(red: 0.2, green: 0.4, blue: 0.6))
        first.setPinVisible(first.pins[1].id, false)
        first.selectPin(first.pins[0].id)
        _ = first.drawLine(from: PixelPoint(x: 0, y: 0.5), to: PixelPoint(x: 1.5, y: 0.5))
        _ = first.drawLine(from: PixelPoint(x: 0.25, y: 0.25), to: PixelPoint(x: 2, y: 0.75))
        first.selectLine(first.lines[0].id)
        first.changeMethod { $0.choose(.empiricalWithAlEdge); $0.thickness = .init(nanometres: 80, sigmaNanometres: 8) }
        first.setMapMethod(.zeta)
        first.setMapMode(.weight)
        await first.quantify()?.value
        await first.settled()
        let work = try XCTUnwrap(first.work)

        let second = await openRoom(restoring: try stored(work))
        XCTAssertEqual(second.work, work)
        XCTAssertEqual(second.autoID, .idle, "Auto ID does not run over the restored elements")
        XCTAssertEqual(second.picks, first.picks)
        XCTAssertFalse(second.picks.contains { $0.symbol == "Mg" })
        XCTAssertEqual(second.pins.map(\.name), first.pins.map(\.name))
        XCTAssertEqual(second.pins.map(\.region), [.rectangle(Self.right), .ellipse(Self.left)])
        XCTAssertEqual(second.pins.map(\.number), [2, 3])
        XCTAssertEqual(second.regionName, "Precipitate")
        XCTAssertEqual(second.lines.map(\.to), first.lines.map(\.to))
        XCTAssertEqual(second.selectedLineID, second.lines[0].id)
        XCTAssertEqual(second.method, first.method)
        XCTAssertEqual(second.mapMode, .weight); XCTAssertEqual(second.mapMethod, .zeta)
        XCTAssertEqual(second.spectrumCounts, first.spectrumCounts)
        XCTAssertNotNil(second.fit)
        XCTAssertEqual(second.fit?.rows.map(\.net), first.fit?.rows.map(\.net), "the same fit, run again")

        second.removePin(second.pins[1].id)
        second.drawEllipse(Self.left)
        XCTAssertEqual(second.pins.last?.number, 6, "two regions deleted and two lines drawn: no number is used twice")
        XCTAssertEqual(second.drawLine(from: PixelPoint(x: 0, y: 0), to: PixelPoint(x: 2, y: 1))?.name, "Line 3")
    }

    /// Only quick work runs by itself on a file opened again: after a slow fit and slow composition maps the room comes back with every
    /// choice and neither of them, and Quantify offered; a fit that is run again keeps its word until it is done, and Stop takes it back.
    /// Mutation: the limit not read for the fit, or for the maps; the word given only once a fit has landed; Stop leaving it.
    @MainActor func testOnlyQuickWorkRunsByItself() async throws {
        let slow = await openRoom()
        slow.quickLimit = .zero
        slow.setMapMode(.weight)
        await slow.quantify()?.value
        await slow.settled()
        XCTAssertNotNil(slow.fit)
        let left = try XCTUnwrap(slow.work)
        XCTAssertFalse(left.isQuantified)
        XCTAssertEqual(left.mapMode, EDXMapMode.net.rawValue)
        let waiting = await openRoom(restoring: try stored(left))
        XCTAssertNil(waiting.fit)
        XCTAssertEqual(waiting.mapMode, .net)
        XCTAssertTrue(waiting.canQuantify)
        XCTAssertEqual(waiting.picks, slow.picks)

        let quick = await openRoom()
        quick.setMapMode(.weight)
        XCTAssertFalse(try XCTUnwrap(quick.work).isQuantified)
        quick.quantify()
        XCTAssertFalse(try XCTUnwrap(quick.work).isQuantified, "nobody knows yet how long it takes")
        await quick.settled()
        let work = try XCTUnwrap(quick.work)
        XCTAssertTrue(work.isQuantified)
        XCTAssertEqual(work.mapMode, EDXMapMode.weight.rawValue)

        let again = EDXSession(host: .test)
        again.bind(EDXSessionTests.source(), restoring: work)
        XCTAssertTrue(again.isBusy)
        XCTAssertEqual(again.work, work, "closed before the fit is back, nothing is lost")
        again.stop()
        XCTAssertFalse(try XCTUnwrap(again.work).isQuantified)
        XCTAssertEqual(again.work?.mapMode, EDXMapMode.net.rawValue, "the maps waited for the fit that was stopped")
        await again.settled()

        // Maps chosen on the reopened file are as unknown as on any: only a pass that has landed says they are quick.
        await waiting.quantify()?.value
        await waiting.settled()
        waiting.setMapMode(.weight)
        XCTAssertEqual(waiting.mapsState, .running)
        XCTAssertEqual(waiting.work?.mapMode, EDXMapMode.net.rawValue)
        await waiting.settled()
        XCTAssertEqual(waiting.work?.mapMode, EDXMapMode.weight.rawValue)
    }

    /// A fit repeated on the open file is fast because the axis and the search for other elements are kept; the reopened file has to do both
    /// again, so their time counts. Mutation: either time not added.
    @MainActor func testARepeatedFitIsNotTakenForAQuickOne() async throws {
        let session = await openRoom()
        await session.quantify()?.value
        await session.settled()
        XCTAssertTrue(try XCTUnwrap(session.work).isQuantified)
        session.quickLimit = session.computeCache.savedTime       // what the first run spent on the two alone
        XCTAssertGreaterThan(session.quickLimit, .zero)
        let kept = session.quickLimit
        session.changeMethod { $0.sigmaK = 0.1 }
        await session.settled()
        XCTAssertEqual(session.computeCache.savedTime, kept, "precondition: both came from the cache")
        XCTAssertFalse(try XCTUnwrap(session.work).isQuantified)
    }

    /// Closed before Auto ID has answered, the file finds its elements when it opens again, those a person took out excepted; one that
    /// Auto ID had answered on is left alone (`testTheWorkComesBackAndQuantifyRunsAgain`), and so is one where it was stopped.
    /// Mutation: the work not saying that Auto ID was still due; Auto ID run on the selected region.
    @MainActor func testAutoIDStillDueRunsOnTheReopenedFile() async throws {
        let whole = await openRoom()
        let early = EDXSession(host: .test)
        early.bind(EDXSessionTests.source())
        early.drawRectangle(Self.left)
        let work = try XCTUnwrap(early.work)
        XCTAssertTrue(work.picks.isEmpty && work.isAutoIDDue)
        early.stop()
        XCTAssertFalse(try XCTUnwrap(early.work).isAutoIDDue)
        await early.settled()

        let second = await openRoom(restoring: try stored(work))
        XCTAssertEqual(second.picks.map(\.symbol), whole.picks.map(\.symbol))
        XCTAssertEqual(second.pins.map(\.region), [.rectangle(Self.left)])
        XCTAssertFalse(try XCTUnwrap(second.work).isAutoIDDue)
    }

    /// A spectrum the app gives no composition for has none after a restore either, from the first fit on: whether the app restores on the
    /// open file or the work comes with the open. Mutation: the reason cleared by `restore`; not kept in the work.
    @MainActor func testIntensitiesOnlyOutlivesARestore() async throws {
        let session = await openRoom()
        session.setIntensitiesOnly("SEM")
        await session.quantify()?.value
        await session.settled()
        let work = try XCTUnwrap(session.work)
        try await session.restore(work, on: XCTUnwrap(session.source))?.value
        XCTAssertEqual(session.intensitiesOnly, "SEM")
        await session.settled()
        XCTAssertTrue(try XCTUnwrap(session.fit).rows.allSatisfy { $0.atomicPercent == nil })
        let reopened = EDXSession(host: .test)
        let kept = try stored(work)
        await reopened.bind(EDXSessionTests.source(), restoring: kept).value
        XCTAssertTrue(try XCTUnwrap(reopened.fit).rows.allSatisfy { $0.atomicPercent == nil }, "no at% while the app has not spoken yet")
        await reopened.settled()
        await reopened.bind(EDXSessionTests.source()).value
        XCTAssertNil(reopened.intensitiesOnly, "another file starts without")
        await reopened.settled()
    }

    /// The form a file holds. A change here loses people's work: a property added later is optional and joins no existing literal.
    /// Mutation: a stored property or one of its words renamed.
    func testTheValueKeepsItsFormInAFile() throws {
        let json = Data("""
        {"version": 1, "picks": [{"symbol": "Cu", "role": "fitOnly", "manual": true, "family": "L", "lines": ["Cu_La"]}], "dismissed": ["Mg"],
         "regions": [{"name": "Precipitate", "number": 3, "color": {"red": 0.25, "green": 0.5, "blue": 0.75}, "isVisible": true,
                      "shape": {"kind": "ellipse", "numbers": [0, 0, 1, 1]}}],
         "lines": [{"name": "Line 1", "number": 1, "isVisible": false, "ends": [0, 0.5, 2, 0.5]}],
         "selectedRegion": {"kind": "rectangle", "numbers": [1, 0, 2, 1]}, "selectedLine": 0, "method": "{}", "mapMode": "weight", "mapMethod": "zeta",
         "dose": {}, "isQuantified": true, "isAutoIDDue": false, "intensitiesOnly": "SEM", "colorsIssued": 4, "linesIssued": 1}
        """.utf8)
        var was = try XCTUnwrap(try JSONSerialization.jsonObject(with: json) as? [String: Any])
        was["dose"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(EDXDoseInputs()))
        let work = try JSONDecoder().decode(EDXWork.self, from: JSONSerialization.data(withJSONObject: was))
        let written = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(work)) as? NSDictionary)
        XCTAssertEqual(written, was as NSDictionary)
        let pick = try XCTUnwrap(work.picks[0].pick)
        XCTAssertEqual(pick, EDXPick(symbol: "Cu", role: .fitOnly, manual: true, family: .L, lines: ["Cu_La"]))
        XCTAssertEqual(work.regions[0].shape.region(nx: 2, ny: 1), .ellipse(Self.left))
        XCTAssertEqual(work.selectedRegion.region(nx: 2, ny: 1), .rectangle(Self.right))
        XCTAssertNotNil(EDXWork.Shape(kind: "polygon", numbers: [0, 0, 2, 0, 2, 1, 0, 1]).region(nx: 2, ny: 1))
        XCTAssertEqual(EDXMapMode(rawValue: work.mapMode), .weight)
        XCTAssertEqual(EDXMapMethod(rawValue: work.mapMethod), .zeta)
    }

    /// A file given work that was all taken back is still that file's work, or its owner would lose what was kept.
    /// Mutation: the settings compared after a restore.
    @MainActor func testRestoredSettingsAloneAreWork() async throws {
        let first = await openRoom()
        first.changeMethod(background: .empiricalWithAlEdge)
        let work = try XCTUnwrap(first.work)
        let kept = try stored(work)
        await first.bind(EDXSessionTests.source(), restoring: kept).value
        await first.settled()
        XCTAssertEqual(first.work, work)
    }

    /// What does not fit the image is left out and the rest stays: an element that is none, one listed twice, another element's line, a
    /// region drawn on a larger map, a polygon and a rectangle with damaged numbers, a line off the scan, a selection that is gone.
    /// Mutation: any of the checks in `EDXWork.Shape.region`, `EDXWork.Pick.pick` or `restore` removed.
    @MainActor func testWhatDoesNotFitTheImageIsLeftOut() async throws {
        let first = await openRoom()
        first.drawRectangle(Self.left)
        _ = first.drawLine(from: PixelPoint(x: 0, y: 0.5), to: PixelPoint(x: 2, y: 0.5))
        var work = try XCTUnwrap(first.work)
        let kept = work.regions[0], line = work.lines[0], symbols = first.picks.map(\.symbol)
        func region(_ kind: String, _ numbers: [Double]) -> EDXWork.Region {
            var r = kept; r.shape = EDXWork.Shape(kind: kind, numbers: numbers); return r
        }
        work.picks += [EDXWork.Pick(symbol: "Xx", role: "quantify", manual: true, family: nil, lines: []), work.picks[0]]
        work.picks[0].lines = ["Fe_Ka"]
        work.picks[0].family = "Q"
        work.regions = [region("rectangle", [0, 0, 40, 30]), region("rectangle", [0, 0, 1e300, 1]), region("ellipse", [0, 0]),
                        region("polygon", [0, 0, 1e300, 0, 0, 1]), region("polygon", [5, 5, 6, 5, 6, 6]), region("star", []), kept]
        var off = line; off.ends = [0, 0, 9, 9]
        var damaged = line; damaged.ends = [0]
        work.lines = [off, damaged, line]
        work.selectedLine = 0
        work.selectedRegion = EDXWork.Shape(kind: "rectangle", numbers: [10, 10, 20, 20])
        work.mapMode = "volume"
        work.colorsIssued = .max; work.linesIssued = -3
        work.regions[6].number = .min; work.lines[2].number = .max

        let second = await openRoom(restoring: try stored(work))
        XCTAssertEqual(second.picks.map(\.symbol), symbols)
        XCTAssertTrue(second.picks.allSatisfy { $0.lines.isEmpty && $0.family == nil })
        XCTAssertEqual(second.pins.map(\.region), [.rectangle(Self.left)])
        XCTAssertEqual(second.lines.map(\.to), [PixelPoint(x: 2, y: 0.5)])
        XCTAssertNil(second.selectedLineID)
        XCTAssertEqual(second.region, .wholeMap)
        XCTAssertEqual(second.mapMode, .net)
        XCTAssertEqual(second.pins.map(\.number), [1])
        XCTAssertEqual(second.lines.map(\.number), [1 << 30])
        XCTAssertEqual(second.workLeftOut, "Left out of the work kept with this file, because it does not fit: 1 element, 7 regions, 2 lines. "
            + "The kept map settings cannot be read by this version and are not used.")
        second.drawRectangle(Self.right)                          // a damaged counter does not trap
        XCTAssertEqual(second.pins.count, 2)
    }

    /// The app hears before the room lets a file go, while its work can be read: for another file and on close, once each; not for the first
    /// file, for a restore, or for closing an empty room. Work restored after the open replaces Auto ID's picks.
    /// Mutation: the hook called after the room is emptied, or by `restore`.
    @MainActor func testTheAppReadsTheWorkBeforeTheRoomLetsItGo() async throws {
        let session = EDXSession(host: .test)
        var read: [EDXWork?] = []
        session.onWillReplace = { [unowned session] in read.append(session.work) }
        session.close()
        await session.bind(EDXSessionTests.source()).value
        await session.settled()
        XCTAssertTrue(read.isEmpty)
        session.toggle("Mg")
        session.drawRectangle(Self.left)
        let work = try XCTUnwrap(session.work)
        await session.bind(EDXSessionTests.source()).value
        await session.settled()
        XCTAssertEqual(read, [work])
        XCTAssertTrue(session.picks.contains { $0.symbol == "Mg" }, "precondition: a new file, with Auto ID")
        try await session.restore(work, on: XCTUnwrap(session.source))?.value
        await session.settled()
        XCTAssertEqual(session.work, work)
        XCTAssertNil(session.workLeftOut)
        XCTAssertEqual(read.count, 1)
        session.close()
        XCTAssertEqual(read, [work, work])
        XCTAssertNil(session.source)
        XCTAssertNil(session.restore(work, on: EDXSessionTests.source()), "nothing to restore onto")
    }

    /// The file that is open, opened again, starts on what the app kept a moment before, not on what it had when the open was asked for.
    /// Mutation: the work looked up before `onWillReplace`.
    @MainActor func testAFileOpenedOverItselfKeepsTheLatestWork() async {
        let session = await openRoom()
        var kept: EDXWork?
        session.onWillReplace = { [unowned session] in kept = session.work }
        session.drawRectangle(Self.left)
        await session.bind(EDXSessionTests.source(), restoring: kept).value
        XCTAssertEqual(session.pins.count, 1)
        await session.settled()
    }

    /// A pool of the 4D scan is the app's, not this file's: looking at one is nothing to keep.
    /// Mutation: any region but the whole map counted.
    @MainActor func testAPoolIsNotWork() async throws {
        let session = await openRoom()
        session.applyPools([EDXPoolRegion(kind: "phase", name: "Left", mask: [true, false], key: "l@1")])
        session.selectPool(session.pools[0])
        XCTAssertNotEqual(session.region, .wholeMap)
        XCTAssertNil(session.work)
        await session.settled()
    }

    /// A method or a value from a newer version is not read as this one's: the elements stay without a fit made another way, and the
    /// newer value starts the room as if there were none. Neither is lost by being opened here: `work` gives both back until the person
    /// changes what they stand for, and the room says so. Mutation: `work` nil, or with this version's method, right after the restore.
    @MainActor func testANewerVersionIsNotRead() async throws {
        let first = await openRoom()
        await first.quantify()?.value
        await first.settled()
        var work = try XCTUnwrap(first.work)
        work.method = "{\"version\": 99}"
        let second = await openRoom(restoring: work)
        XCTAssertEqual(second.picks, first.picks)
        XCTAssertNil(second.fit)
        XCTAssertEqual(second.work, work)
        XCTAssertEqual(second.workLeftOut, "The kept quantification settings cannot be read by this version and are not used.")
        second.drawRectangle(Self.left)
        XCTAssertEqual(second.work?.method, work.method)
        await second.quantify()?.value
        await second.settled()
        XCTAssertEqual(second.work?.method, second.method.canonicalJSON)
        work.version = 99
        let third = await openRoom(restoring: work)
        XCTAssertNotEqual(third.autoID, .idle, "opened as a new file, with Auto ID")
        XCTAssertEqual(third.work, work)
        XCTAssertNotNil(third.workLeftOut)
        third.drawRectangle(Self.left)
        XCTAssertEqual(third.work?.version, EDXWork.currentVersion)
    }

    /// An app that follows `work` with observation tracking hears of the first change and of each kind after it.
    /// Mutation: a check in `work` that returns before every choice is read; a choice hidden from observation.
    @MainActor func testWorkIsFollowedByObservation() async {
        let session = await openRoom()
        let changes: [(String, @MainActor (EDXSession) -> Void)] = [
            ("line", { _ = $0.drawLine(from: PixelPoint(x: 0, y: 0.5), to: PixelPoint(x: 2, y: 0.5)) }),
            ("line selection", { $0.selectLine(nil) }),
            ("map mode", { $0.setMapMode(.weight) }),
            ("method", { $0.changeMethod { $0.sigmaK = 0.1 } }),
            ("region", { $0.drawRectangle(Self.left) }),
            ("element", { $0.toggle("Cu") }),
            ("quantify", { $0.quantify() }),
        ]
        for (name, change) in changes {
            let heard = OSAllocatedUnfairLock(initialState: false)
            withObservationTracking { _ = session.work } onChange: { heard.withLock { $0 = true } }
            change(session)
            XCTAssertTrue(heard.withLock { $0 }, name)
        }
        await session.settled()
    }

    /// The app hears of each image once the room is on it, and gives its work back at once: `work` answers with it before the task has
    /// ended, so what the app writes meanwhile is not the empty room. A restore is no other image. Mutations: `onBind` called before the
    /// room has begun, or by a restore too; the work set only when the task runs; `bind` answering with the start that was replaced.
    @MainActor func testTheAppHearsOfTheImageAndGivesItsWork() async throws {
        let first = await openRoom()
        first.toggle("Cu")
        let work = try stored(XCTUnwrap(first.work))

        let session = EDXSession(host: .test)
        var bound = 0
        var restoring: Task<Void, Never>?
        session.onBind = { [unowned session] source in
            bound += 1
            XCTAssertTrue(session.source === source)
            XCTAssertNil(session.work)
            restoring = session.restore(work, on: source)
            XCTAssertEqual(session.work, work)
        }
        let opening = session.bind(EDXSessionTests.source())
        XCTAssertEqual(opening, restoring, "the caller of the open waits for the restored room, not for the start it replaced")
        await opening.value
        XCTAssertFalse(session.spectrumCounts.isEmpty)
        await session.settled()
        XCTAssertEqual(bound, 1)
        XCTAssertEqual(session.work, work)
    }

    /// The app looks one file's work up while the person opens the next: the work stays off the other image. Mutation: `restore` not
    /// comparing the image.
    @MainActor func testWorkFoundTooLateStaysOffTheNextImage() async throws {
        let first = await openRoom()
        first.toggle("Cu")
        let work = try stored(XCTUnwrap(first.work)), slow = EDXSessionTests.source(), next = EDXSessionTests.source()
        let session = EDXSession(host: .test)
        await session.bind(slow).value
        await session.bind(next).value
        XCTAssertNil(session.restore(work, on: slow))
        await session.settled()
        XCTAssertNil(session.work)
        XCTAssertTrue(session.source === next)
    }

    /// Mutations: the elements kept; the app's hooks called, as for another image.
    @MainActor func testStartOverIsTheFileAsItOpened() async {
        let session = await openRoom()
        let found = session.picks
        session.setIntensitiesOnly("no standards")
        session.toggle("Cu")
        session.drawRectangle(Self.left)
        XCTAssertNotNil(session.work)
        session.onWillReplace = { XCTFail("the same image") }
        session.onBind = { _ in XCTFail("the same image") }
        await session.startOver()?.value
        await session.settled()
        XCTAssertNil(session.work)
        XCTAssertEqual(session.picks, found)
        XCTAssertTrue(session.pins.isEmpty)
        XCTAssertEqual(session.intensitiesOnly, "no standards")
    }

    /// A record read after the first clicks is added to them: the elements, those taken out, the regions, lines and settings come back beside
    /// what the person just did, and nothing is fitted. A second time it changes nothing. Mutations: the kept value taken whole, or not at
    /// all; an element just taken out picked again; a setting just changed set back; Quantify run; the regions added twice.
    @MainActor func testWorkReadAfterTheFirstClickIsAddedToIt() async throws {
        let first = await openRoom()
        let found = try XCTUnwrap(first.picks.first { $0.symbol != "Mg" }?.symbol, "precondition: Auto ID picked two elements")
        first.toggle("Mg")                                        // taken out
        first.toggle("Cu")
        first.setRole(.fitOnly, of: "Cu")
        first.toggle("Zn")
        first.drawRectangle(Self.left)
        first.drawLine(from: PixelPoint(x: 0, y: 0), to: PixelPoint(x: 2, y: 1))
        first.changeMethod(background: .empiricalWithAlEdge)
        first.setMapMethod(.zeta)
        await first.quantify()?.value
        await first.settled()
        let kept = try stored(XCTUnwrap(first.work))
        XCTAssertTrue(kept.isQuantified, "precondition")

        let session = await openRoom()
        let opened = session.method.background
        XCTAssertNotEqual(opened, .empiricalWithAlEdge, "precondition")
        session.toggle(found)                                     // taken out just now
        session.toggle("Zn")
        session.setRole(.fitOnly, of: "Zn")
        session.setMapMethod(.crossSection)
        session.drawRectangle(Self.right)
        session.drawLine(from: PixelPoint(x: 0, y: 1), to: PixelPoint(x: 2, y: 0))
        let source = try XCTUnwrap(session.source)
        XCTAssertTrue(session.complete(from: kept, on: source))
        await session.settled()

        let roles = Dictionary(uniqueKeysWithValues: session.picks.map { ($0.symbol, $0.role) })
        XCTAssertEqual(roles["Cu"], .fitOnly)
        XCTAssertEqual(roles["Zn"], .fitOnly, "the role given just now")
        XCTAssertNil(roles[found])
        XCTAssertNil(roles["Mg"])
        XCTAssertEqual(session.dismissed, [found, "Mg"])
        XCTAssertEqual(session.pins.map(\.name), ["Region 1", "Region 2"])
        XCTAssertEqual(session.pins.map(\.region), [.rectangle(Self.left), .rectangle(Self.right)])
        XCTAssertEqual(session.region, .rectangle(Self.right), "what is selected stays")
        XCTAssertEqual(session.lines.map(\.name), ["Line 1", "Line 2"])
        XCTAssertEqual((session.pins.map(\.number) + session.lines.map(\.number)).sorted(), [1, 2, 3, 4])
        XCTAssertEqual(session.method.background, .empiricalWithAlEdge)
        XCTAssertEqual(session.mapMethod, .crossSection, "the setting changed just now")
        XCTAssertNil(session.fit)
        XCTAssertFalse(session.isFitting)

        let once = try XCTUnwrap(session.work)
        XCTAssertTrue(session.complete(from: kept, on: source))
        await session.settled()
        XCTAssertEqual(session.work, once)
        session.drawRectangle(PixelRect(x0: 0, y0: 0, x1: 2, y1: 1))
        XCTAssertEqual(session.pins.last?.name, "Region 3")
        XCTAssertEqual(session.pins.last?.number, 5)
    }

    /// Quantify and the maps pressed before the record was read follow what came back, and the computed k a fit writes into the method is not
    /// the person's change. Mutations: the room refreshed only for new elements; the run's own k taken for a choice.
    @MainActor func testWhatIsOnAlreadyFollowsTheWorkThatCameBack() async throws {
        let first = await openRoom()
        first.changeMethod(background: .empiricalWithAlEdge)
        first.setMapMethod(.zeta)
        let kept = try stored(XCTUnwrap(first.work))
        for isLanded in [true, false] {
            let session = await openRoom()
            session.setMapMode(.weight)
            let run = session.quantify()
            if isLanded {
                await run?.value
                await session.settled()
                XCTAssertNotEqual(session.fit?.method.background, .empiricalWithAlEdge, "precondition")
            }
            XCTAssertTrue(session.complete(from: kept, on: try XCTUnwrap(session.source)))
            await session.settled()
            XCTAssertEqual(session.method.background, .empiricalWithAlEdge)
            XCTAssertEqual(session.fit?.method.background, .empiricalWithAlEdge)
            XCTAssertEqual(session.mapMethod, .zeta)
            guard case .blocked = session.mapsState else { return XCTFail("zeta without factors: \(session.mapsState)") }
        }

        let standards = await openRoom()
        standards.setIntensitiesOnly("no standards")
        standards.toggle("Cu")
        let refusal = try stored(XCTUnwrap(standards.work)), session = await openRoom()
        await session.quantify()?.value
        await session.settled()
        XCTAssertTrue(session.complete(from: refusal, on: try XCTUnwrap(session.source)))
        await session.settled()
        XCTAssertEqual(session.fit?.abundanceRefusal, "no standards")
        XCTAssertTrue(try XCTUnwrap(session.fit).rows.allSatisfy { $0.atomicPercent == nil })
    }

    /// One setting changed before the record was read does not cost the others: the typed k-factors come back beside the energy just typed, and
    /// k-factors typed just now stay beside the kept background. A kept beam energy lets Auto ID go on. Mutation: the kept method taken only
    /// where none of it had been changed.
    @MainActor func testAChangedSettingDoesNotCostTheOthers() async throws {
        func typed(_ m: inout QuantificationMethod, k: Double) {
            m.kFactorSource = .typed; m.typedK = [.init(element: "Mg", k: 1), .init(element: "Al", k: k)]
            m.kSource = "standards"; m.kDate = "2026-12-28"; m.kReference = "Mg"; m.sigmaK = 0.05
        }
        let first = await openRoom()
        first.changeMethod { typed(&$0, k: 1.25); $0.beamEnergyKeV = 200; $0.choose(.empiricalWithAlEdge) }
        let kept = try stored(XCTUnwrap(first.work))

        let energy = await openRoom()
        energy.changeMethod { $0.beamEnergyKeV = 120 }
        XCTAssertTrue(energy.complete(from: kept, on: try XCTUnwrap(energy.source)))
        XCTAssertEqual(energy.method.beamEnergyKeV, 120)
        XCTAssertEqual(energy.method.typedK, first.method.typedK)
        XCTAssertEqual(energy.method.sigmaK, 0.05)
        XCTAssertEqual(energy.method.kSource, "standards")
        XCTAssertEqual(energy.method.background, .empiricalWithAlEdge)
        await energy.settled()

        let edits: [(inout QuantificationMethod) -> Void] = [{ $0.sigmaK = 0.1 }, { $0.kFactorSource = .typed }]
        for edit in edits {
            let session = await openRoom()
            session.changeMethod(edit)
            XCTAssertTrue(session.complete(from: kept, on: try XCTUnwrap(session.source)))
            XCTAssertEqual(session.method.typedK, first.method.typedK)
            XCTAssertEqual(session.method.kSource, "standards")
            XCTAssertEqual(session.method.kFactorSource, .typed)
            await session.settled()
        }

        let factors = await openRoom()
        factors.changeMethod { typed(&$0, k: 2) }
        XCTAssertTrue(factors.complete(from: kept, on: try XCTUnwrap(factors.source)))
        XCTAssertEqual(factors.method.typedK.last?.k, 2)
        XCTAssertEqual(factors.method.background, .empiricalWithAlEdge)
        XCTAssertEqual(factors.method.beamEnergyKeV, 200)
        await factors.settled()
    }

    /// A background picked before the record was read keeps its estimator, also where the file before left the same estimator set, so that the
    /// record's own does not come under it. Mutation: the two taken one by one.
    @MainActor func testABackgroundPickedEarlyKeepsItsEstimator() async throws {
        let first = await openRoom()
        XCTAssertEqual(first.method.estimator, .poissonMaximumLikelihood, "precondition")
        first.toggle("Mg")                                        // so that there is work to keep
        let kept = try stored(XCTUnwrap(first.work))

        let session = await openRoom()
        session.changeMethod(background: .wholeRangePolynomial6)
        await session.bind(EDXSessionTests.source()).value
        await session.settled()
        XCTAssertEqual(session.method.estimator, .leastSquares, "precondition: the method outlives the file")
        session.changeMethod(background: .empiricalWithAlEdge)
        XCTAssertTrue(session.complete(from: kept, on: try XCTUnwrap(session.source)))
        XCTAssertEqual(session.method.background, .empiricalWithAlEdge)
        XCTAssertEqual(session.method.estimator, .leastSquares)
        await session.settled()

        // The estimator alone, changed early, does not cost the kept background.
        let edge = await openRoom()
        edge.changeMethod(background: .empiricalWithAlEdge) { $0.estimator = .poissonMaximumLikelihood }
        let next = await openRoom()
        next.changeMethod { $0.estimator = .leastSquares }
        XCTAssertTrue(next.complete(from: try stored(XCTUnwrap(edge.work)), on: try XCTUnwrap(next.source)))
        XCTAssertEqual(next.method.background, .empiricalWithAlEdge)
        XCTAssertEqual(next.method.estimator, .leastSquares)
        await edge.settled(); await next.settled()

        // One picked and the opened one picked again, beside another click: still the person's.
        let again = await openRoom()
        again.toggle("Mg")
        again.changeMethod(background: .wholeRangePolynomial6)
        again.changeMethod(background: .flexible)
        XCTAssertTrue(again.complete(from: try stored(XCTUnwrap(edge.work)), on: try XCTUnwrap(again.source)))
        XCTAssertEqual(again.method.background, .flexible)
        XCTAssertEqual(again.method.estimator, .poissonMaximumLikelihood)
        await again.settled()
    }

    /// Work kept before the smooth background names the polynomial, which nobody picked. It is used for its own file, and the next file has the
    /// room's own again, unless the person picks one there. Mutation: the kept background carried on; the person's own pick dropped.
    @MainActor func testAKeptBackgroundStaysWithItsFile() async throws {
        let before = await openRoom()
        before.changeMethod(background: .wholeRangePolynomial6)
        let kept = try stored(XCTUnwrap(before.work))
        await before.settled()
        func next() -> LoadedSpectrumImage {
            let source = EDXSessionTests.source()
            var meta = source.metadata
            meta.filePath = "/data/next.emd"
            return LoadedSpectrumImage(image: source.image, metadata: meta, energyAxis: source.energyAxis, scanImage: source.scanImage)
        }

        for isLate in [false, true] {
            let session = await openRoom(restoring: isLate ? nil : kept)
            if isLate {
                session.toggle("Mg")
                XCTAssertTrue(session.complete(from: kept, on: try XCTUnwrap(session.source)))
            }
            XCTAssertEqual(session.method.background, .wholeRangePolynomial6, "its own file is as it was")
            await session.bind(next()).value
            await session.settled()
            XCTAssertEqual(session.method.background, .flexible)
            XCTAssertEqual(session.method.estimator, .poissonMaximumLikelihood)
            XCTAssertNil(session.work, "and that is no work")
        }

        // Another estimator or order on the file's polynomial does not make it the room's.
        let edits: [(inout QuantificationMethod) -> Void] = [{ $0.estimator = .poissonMaximumLikelihood }, { $0.polynomialOrder = 5 }]
        for edit in edits {
            let session = await openRoom(restoring: kept)
            session.changeMethod(edit)
            await session.bind(next()).value
            await session.settled()
            XCTAssertEqual(session.method.background, .flexible)
            XCTAssertEqual(session.method.estimator, .poissonMaximumLikelihood)
            XCTAssertNil(session.method.polynomialOrder)
        }

        // The same background kept with another estimator, and a setting that has nothing to do with it changed: each keeps its own.
        for (own, other) in [(QuantificationMethod.Estimator.poissonMaximumLikelihood, QuantificationMethod.Estimator.leastSquares),
                             (.leastSquares, .poissonMaximumLikelihood)] {
            let first = await openRoom()
            first.toggle("Mg")
            first.changeMethod { $0.estimator = other }
            let work = try stored(XCTUnwrap(first.work))
            let session = await openRoom()
            session.changeMethod { $0.estimator = own }
            await session.bind(next(), restoring: work).value
            XCTAssertEqual(session.method.estimator, other, "the file's")
            session.changeMethod { $0.sigmaK = 0.2 }
            session.changeMethod { $0.estimator = own }
            session.changeMethod { $0.estimator = other }         // there and back is still the file's
            await session.bind(EDXSessionTests.source()).value
            await session.settled()
            XCTAssertEqual(session.method.background, .flexible)
            XCTAssertEqual(session.method.estimator, own)
        }

        // Nor does the order of the file's polynomial come along under a background picked here.
        let eighth = await openRoom()
        eighth.changeMethod(background: .wholeRangePolynomial6) { $0.polynomialOrder = 8 }
        let ordered = await openRoom(restoring: try stored(XCTUnwrap(eighth.work)))
        XCTAssertEqual(ordered.method.polynomialOrder, 8)
        ordered.changeMethod(background: .flexible)
        await ordered.bind(next()).value
        ordered.changeMethod(background: .wholeRangePolynomial6)
        await ordered.settled()
        XCTAssertNil(ordered.method.polynomialOrder)

        // Started over, the file is as one without kept work.
        let over = await openRoom(restoring: kept)
        await over.startOver()?.value
        await over.settled()
        XCTAssertEqual(over.method.background, .flexible)
        XCTAssertNil(over.work)

        // Picked here, it is the person's and goes on, also where the file's work named the same.
        for background in [QuantificationMethod.Background.empiricalWithAlEdge, .wholeRangePolynomial6] {
            let session = await openRoom(restoring: kept)
            session.changeMethod(background: background)
            await session.bind(next()).value
            await session.settled()
            XCTAssertEqual(session.method.background, background)
            XCTAssertEqual(session.method.estimator, .leastSquares)
        }

        // Naming the file's background again changes nothing on that file, and its order and estimator stay with it.
        let poisson = await openRoom()
        poisson.changeMethod(background: .wholeRangePolynomial6) { $0.polynomialOrder = 8; $0.estimator = .poissonMaximumLikelihood }
        let again = await openRoom(restoring: try stored(XCTUnwrap(poisson.work)))
        again.changeMethod(background: .wholeRangePolynomial6) { $0.fitToKeV = 15 }
        XCTAssertEqual(again.method.polynomialOrder, 8)
        XCTAssertEqual(again.method.estimator, .poissonMaximumLikelihood)
        again.changeMethod { $0.sigmaK = 0.1 }
        await again.bind(next()).value
        await again.settled()
        XCTAssertEqual(again.method.background, .wholeRangePolynomial6)
        XCTAssertEqual(again.method.estimator, .leastSquares)
        XCTAssertNil(again.method.polynomialOrder)

        // Nor does its order come along when another background follows, and then the polynomial on the next file.
        let onward = await openRoom(restoring: try stored(XCTUnwrap(poisson.work)))
        onward.changeMethod(background: .wholeRangePolynomial6)
        onward.changeMethod(background: .flexible)
        await onward.bind(next()).value
        onward.changeMethod(background: .wholeRangePolynomial6)
        await onward.settled()
        XCTAssertNil(onward.method.polynomialOrder)

        // Polynomial and back to smooth before the file's record is read: the person has chosen, although nothing differs from the opened settings.
        let early = await openRoom()
        early.changeMethod(background: .wholeRangePolynomial6)
        early.changeMethod(background: .flexible)
        XCTAssertNotNil(early.work, "the app asks this before it chooses between restoring the record and adding it")
        XCTAssertTrue(early.complete(from: kept, on: try XCTUnwrap(early.source)))
        XCTAssertEqual(early.method.background, .flexible)
        XCTAssertEqual(early.method.estimator, .poissonMaximumLikelihood)
        await early.settled()
    }

    /// "Typed" chosen on the file before, with no factor typed, is not work on this one: the kept source of the k-factors comes back. Kept
    /// "Typed" without factors gives nothing back either, so a computed set stays. Mutation: an empty typed table counted as a change.
    @MainActor func testAnEmptyTypedTableFromTheFileBeforeGivesWay() async throws {
        let first = await openRoom()
        first.changeMethod { $0.beamEnergyKeV = 120 }
        let computed = try stored(XCTUnwrap(first.work))
        first.changeMethod { $0.kFactorSource = .typed }
        let empty = try stored(XCTUnwrap(first.work))

        let next = await openRoom()
        next.changeMethod { $0.kFactorSource = .typed }
        await next.bind(EDXSessionTests.source()).value
        await next.settled()
        XCTAssertEqual(next.method.kFactorSource, .typed)
        next.toggle("Mg")                                         // something done, so the record is added, not opened with
        XCTAssertTrue(next.complete(from: computed, on: try XCTUnwrap(next.source)))
        XCTAssertEqual(next.method.kFactorSource, .computed)
        XCTAssertEqual(next.method.beamEnergyKeV, 120)
        await next.settled()

        let other = await openRoom()
        other.toggle("Mg")
        XCTAssertTrue(other.complete(from: empty, on: try XCTUnwrap(other.source)))
        XCTAssertEqual(other.method.kFactorSource, .computed)
        await other.settled()
    }

    /// The person has opened the next file by the time the record is read; and with nothing done yet the record is restored whole. Mutations:
    /// `complete` not comparing the image; an untouched room left without its work.
    @MainActor func testLateWorkGoesOnlyOntoItsOwnImage() async throws {
        let first = await openRoom()
        first.toggle("Cu")
        let kept = try stored(XCTUnwrap(first.work)), slow = EDXSessionTests.source(), next = EDXSessionTests.source()
        let session = EDXSession(host: .test)
        await session.bind(slow).value
        await session.bind(next).value
        await session.settled()
        session.toggle("Zn")
        let own = session.work
        XCTAssertFalse(session.complete(from: kept, on: slow))
        XCTAssertEqual(session.work, own)
        await session.startOver()?.value
        await session.settled()
        XCTAssertNil(session.work, "precondition")
        XCTAssertTrue(session.complete(from: kept, on: next))
        await session.settled()
        XCTAssertEqual(session.work, kept)
    }

    /// A kept method this version cannot read stays in the work, but not over a Quantify already pressed. Work of a newer version is not
    /// used. Mutations: the unread method taken in any case; the newer work read.
    @MainActor func testKeptWorkThatCannotBeReadDoesNotReplaceARun() async throws {
        let first = await openRoom()
        first.toggle("Cu")
        var unread = try XCTUnwrap(first.work)
        unread.method = "{}"
        for isRun in [false, true] {
            let session = await openRoom()
            session.toggle("Zn")
            if isRun { await session.quantify()?.value; await session.settled() }
            XCTAssertTrue(session.complete(from: unread, on: try XCTUnwrap(session.source)))
            await session.settled()
            XCTAssertTrue(session.picks.contains { $0.symbol == "Cu" })
            XCTAssertEqual(session.work?.method == "{}", !isRun)
            XCTAssertEqual(session.work?.isQuantified, isRun)
        }
        var newer = unread
        newer.version = EDXWork.currentVersion + 1
        let session = await openRoom()
        session.toggle("Zn")
        let own = session.work
        XCTAssertFalse(session.complete(from: newer, on: try XCTUnwrap(session.source)))
        XCTAssertEqual(session.work, own)
    }

    /// At rest means that Auto ID has answered, also right after a start whose first pass is still running, and after another image took the
    /// room meanwhile; a room with no image is at rest. Mutation: the start not waited for, so that Auto ID had not begun.
    @MainActor func testTheRoomIsAtRestOnlyOnceAutoIDHasAnswered() async {
        let session = EDXSession(host: .test)
        await session.settled()
        for _ in 0..<20 {
            session.bind(EDXSessionTests.source())
            await session.settled()
            guard case .done = session.autoID else { return XCTFail("\(session.autoID)") }
        }
        session.startOver()
        let next = EDXSessionTests.source()
        Task { session.bind(next) }                               // runs once `settled()` waits
        await session.settled()
        XCTAssertTrue(session.source === next)
        guard case .done = session.autoID else { return XCTFail("\(session.autoID)") }
    }
}
