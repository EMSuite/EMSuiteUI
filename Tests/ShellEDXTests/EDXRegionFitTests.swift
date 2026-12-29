//
//  EDXRegionFitTests.swift
//  Role: the regions under the results have the numbers of their own fits (EMSuiteUI#385).
//

import XCTest
import SpectroCore
import SpectroEDX
@testable import ShellEDXModel

/// Each kept region has the numbers of its own fit in the table (EMSuiteUI#385): the ones the results show once it is chosen.
nonisolated final class EDXRegionFitTests: XCTestCase {
    @MainActor private func openRoom() async throws -> EDXSession {
        let session = EDXSession(host: .test)
        await session.bind(EDXSessionTests.source()).value
        await session.settled()
        return session
    }

    /// Red under: the table back on the line windows, or the fits of an older method kept.
    @MainActor func testEveryRegionHasTheNumbersOfItsOwnFit() async throws {
        let session = try await openRoom()
        let nx = try XCTUnwrap(session.source?.nx), ny = try XCTUnwrap(session.source?.ny)
        session.drawRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: ny))
        session.drawRectangle(PixelRect(x0: 1, y0: 0, x1: nx, y1: ny))
        await session.settled()
        XCTAssertEqual(session.pinRows.count, 2)
        XCTAssertTrue(session.pinRows.allSatisfy { $0.fitted == nil }, "nothing is fitted before Quantify")
        await session.quantify()?.value
        await session.settled()
        for pin in session.pins {
            let listed = try XCTUnwrap(session.pinRows.first { $0.pin.id == pin.id }?.fitted, pin.name)
            session.selectPin(pin.id)
            await session.settled()
            let fit = try XCTUnwrap(session.fit, session.fitFailure ?? "no fit")
            XCTAssertEqual(listed, EDXPins.Fitted(fit, elements: session.pinRows[0].elements), pin.name)
            XCTAssertTrue(fit.hasAbundance); XCTAssertNotNil(listed.atomicPercent[0])
        }
        // Another method: other numbers, for the region that is not chosen too.
        let before = session.pinRows.map(\.fitted)
        session.changeMethod { $0.background = .empiricalWithAlEdge }
        await session.settled()
        for (old, new) in zip(before, session.pinRows.map(\.fitted)) { XCTAssertNotNil(new); XCTAssertNotEqual(old, new) }
    }

    /// Two regions, quantified, and only the results landed: the other region's fit is still to come.
    @MainActor private func openWithARegionStillFitting() async throws -> EDXSession {
        let session = try await openRoom()
        let nx = try XCTUnwrap(session.source?.nx), ny = try XCTUnwrap(session.source?.ny)
        session.drawRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: ny))
        session.drawRectangle(PixelRect(x0: 1, y0: 0, x1: nx, y1: ny))
        await session.settled()
        await session.quantify()?.value
        for _ in 0 ..< 5000 where session.isChecking { try await Task.sleep(for: .milliseconds(2)) }
        XCTAssertNotNil(session.fit, session.fitFailure ?? "no fit")
        return session
    }

    /// Red under: Stop ending the regions' fits for good while the results stay, so that a region says "…" until something else changes.
    @MainActor func testStopLeavesNoRegionWithoutItsNumbers() async throws {
        let session = try await openWithARegionStillFitting()
        session.runAutoID()
        XCTAssertTrue(session.isBusy)
        session.stop()
        XCTAssertNotNil(session.fit, "Auto ID was stopped, not the results")
        await session.settled()
        XCTAssertEqual(session.pinRows.count, 2)
        XCTAssertFalse(session.isFittingRegions)
        XCTAssertTrue(session.pinRows.allSatisfy { $0.fitted?.atomicPercent.first != nil })
    }

    /// The export has the numbers on screen beside those of the line windows, and waits for the fits that are still running.
    @MainActor func testTheRegionsExportHasTheNumbersOnScreen() async throws {
        let session = try await openWithARegionStillFitting()
        let made = await session.pinsCSV()
        let csv = try XCTUnwrap(made)
        await session.settled()
        let lines = csv.split(separator: "\n").filter { !$0.hasPrefix("#") }.map { $0.split(separator: ",", omittingEmptySubsequences: false).map(String.init) }
        for row in session.pinRows {
            let cells = try XCTUnwrap(lines.first { $0.first == row.pin.name }), fitted = try XCTUnwrap(row.fitted)
            XCTAssertEqual(cells.count, lines[0].count)
            for (i, symbol) in row.elements.enumerated() {
                for (kind, value) in [("net", fitted.net[i]), ("wt", fitted.weightPercent[i]), ("at", fitted.atomicPercent[i])] {
                    let column = try XCTUnwrap(lines[0].firstIndex(of: "fit_\(kind)_\(symbol)"))
                    XCTAssertEqual(cells[column], value.map { String(format: "%.6g", $0) } ?? "", "\(row.pin.name) \(kind) \(symbol)")
                }
            }
        }
        XCTAssertEqual(EDXPins.parse(csv)?.map(\.region), session.pins.map(\.region), "it reads back")
    }

    /// Red under: an element taken out by hand and offered again by Auto ID counting as another fit, and Pin Region leaving the region without a
    /// row: both lost the fit's columns, for good.
    @MainActor func testTheExportKeepsTheFitsAfterAutoIDAndAfterPinRegion() async throws {
        let session = try await openRoom()
        let extra = try XCTUnwrap(["Cu", "Ti", "Fe"].first { symbol in !session.picks.contains { $0.symbol == symbol } })
        session.toggle(extra); session.toggle(extra)
        await session.settled()
        await session.quantify()?.value
        await session.settled()
        let whole = try XCTUnwrap(session.pinRegion())
        await session.settled()
        XCTAssertNotNil(session.pinRows.first { $0.pin.id == whole.id }?.fitted)
        session.renamePin(whole.id, to: "All of it")
        XCTAssertEqual(session.pinRows.map(\.pin.name), ["All of it"], "the table says the new name")
        session.runAutoID(explicit: true)
        let made = await session.pinsCSV()
        XCTAssertTrue(try XCTUnwrap(made).contains("fit_at_"))
    }

    /// Red under: the export taking the elements of now with the fits of before, which put one element's at% under another's name.
    @MainActor func testAnExportDuringAChangeIsOfTheRoomAfterIt() async throws {
        let session = try await openWithARegionStillFitting()
        await session.settled()
        let out = session.quantifiedSymbols[0]
        for change in [{ session.toggle(out) }, { session.toggle(out) }, { session.changeMethod { $0.background = .empiricalWithAlEdge } }] {
            // Another change is on its way when the export is asked for, and this one comes while it waits.
            session.changeMethod { $0.lockEnergyAxis = $0.lockEnergyAxis == true ? nil : true }
            let export = Task { await session.pinsCSV() }
            await Task.yield()
            change()
            let made = await export.value
            let csv = try XCTUnwrap(made)
            await session.settled()
            let again = await session.pinsCSV()
            XCTAssertEqual(csv, again, "as it is once everything has come to rest")
            XCTAssertTrue(session.quantifiedSymbols.allSatisfy { csv.contains("fit_at_\($0)") }, "the fits are in it")
        }
    }
}
