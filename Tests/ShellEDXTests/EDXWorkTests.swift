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
        session.changeMethod { $0.background = .empiricalWithAlEdge }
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
        first.changeMethod { $0.background = .empiricalWithAlEdge; $0.thickness = .init(nanometres: 80, sigmaNanometres: 8) }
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
        await again.settled()
    }

    /// A file given work that was all taken back is still that file's work, or its owner would lose what was kept.
    /// Mutation: the settings compared after a restore.
    @MainActor func testRestoredSettingsAloneAreWork() async throws {
        let first = await openRoom()
        first.changeMethod { $0.background = .empiricalWithAlEdge }
        let work = try XCTUnwrap(first.work)
        await first.bind(EDXSessionTests.source(), restoring: try stored(work)).value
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

        let second = await openRoom(restoring: try stored(work))
        XCTAssertEqual(second.picks.map(\.symbol), symbols)
        XCTAssertTrue(second.picks.allSatisfy { $0.lines.isEmpty && $0.family == nil })
        XCTAssertEqual(second.pins.map(\.region), [.rectangle(Self.left)])
        XCTAssertEqual(second.lines.map(\.to), [PixelPoint(x: 2, y: 0.5)])
        XCTAssertNil(second.selectedLineID)
        XCTAssertEqual(second.region, .wholeMap)
        XCTAssertEqual(second.mapMode, .net)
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
        await session.restore(work)
        await session.settled()
        XCTAssertEqual(session.work, work)
        XCTAssertEqual(read.count, 1)
        session.close()
        XCTAssertEqual(read, [work, work])
        await session.restore(work)
        XCTAssertNil(session.source, "nothing to restore onto")
    }

    /// A method or a value from a newer version is not read as this one's: the elements stay without a fit made another way, and the
    /// newer value starts the room as if there were none.
    @MainActor func testANewerVersionIsNotRead() async throws {
        let first = await openRoom()
        await first.quantify()?.value
        await first.settled()
        var work = try XCTUnwrap(first.work)
        work.method = "{\"version\": 99}"
        let second = await openRoom(restoring: work)
        XCTAssertEqual(second.picks, first.picks)
        XCTAssertNil(second.fit)
        work.version = 99
        let third = await openRoom(restoring: work)
        XCTAssertNotEqual(third.autoID, .idle, "opened as a new file, with Auto ID")
        XCTAssertNil(third.work)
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
}
