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
}
