//
//  EDXHonestResultsTests.swift
//  What the results of the EDS room say about their own numbers: an element the fit did not find, and a composition without an
//  absorption correction. On EDXSessionTests' planted Al-Mg-Si image.
//

import XCTest
import SpectroEDX
@testable import ShellEDXModel
@testable import ShellSpectroscopy

nonisolated final class EDXHonestResultsTests: XCTestCase {
    private let german = Locale(identifier: "de_DE")

    @MainActor private func fitted() async throws -> PooledQuantification {
        let session = EDXSession(host: .test)
        await session.bind(EDXSessionTests.source()).value
        await session.settled()
        await session.quantify()?.value
        await session.settled()
        return try XCTUnwrap(session.fit, session.fitFailure ?? "no fit")
    }

    /// An element the fit holds at 0 says "not detected"; its net keeps the 0 and the σ, and no percent is read out for it.
    @MainActor func testAnElementHeldAtZeroIsNotDetected() async throws {
        var fit = try await fitted()
        XCTAssertFalse(EDXRoomFormat.fitRows(fit).contains { $0.atPercent == EDXRoomFormat.notDetected }, "every planted element is found")
        fit.rows[0].atBound = true; fit.rows[0].net = 0; fit.rows[0].atomicPercent = 0; fit.rows[0].weightPercent = 0
        let row = EDXRoomFormat.fitRows(fit)[0]
        XCTAssertEqual(row.atPercent, "not detected")
        XCTAssertEqual(row.wtPercent, "–")
        XCTAssertNil(row.wtValue)
        XCTAssertTrue(row.net.hasPrefix("0"), row.net)
        XCTAssertEqual(row.note?.contains("not detected"), true)
        XCTAssertNotEqual(EDXRoomFormat.fitRows(fit)[1].atPercent, "not detected")
    }

    /// Without a composition there is no percent to replace.
    @MainActor func testWithoutACompositionTheDashStays() async throws {
        var fit = try await fitted()
        fit.rows[0].atBound = true; fit.rows[0].atomicPercent = nil; fit.rows[0].weightPercent = nil
        XCTAssertEqual(EDXRoomFormat.fitRows(fit)[0].atPercent, "–")
    }

    func testARegionWithoutTheElementSaysSo() {
        XCTAssertEqual(EDXRoomFormat.regionPercent(0), "not detected")
        XCTAssertEqual(EDXRoomFormat.regionPercent(12.34, locale: german), "12,3")
        XCTAssertEqual(EDXRoomFormat.regionPercent(nil), "–")
        XCTAssertEqual(EDXRoomFormat.regionPercent(19, locale: german), "19,0", "the results say 19,0 too")
        let english = Locale(identifier: "en_US")
        XCTAssertEqual(EDXRoomFormat.plusMinus(3.4567, 0.0996, locale: english), "3.46 \u{00B1} 0.10", "two digits after rounding (EMSuiteUI#387)")
        XCTAssertEqual(EDXRoomFormat.plusMinus(12.34, 9.96, locale: english), "12 \u{00B1} 10")
        XCTAssertEqual(EDXRoomFormat.plusMinus(12.34, 0.31, locale: english), "12.34 \u{00B1} 0.31")
        XCTAssertEqual(EDXRoomFormat.regionPercent(0.0412, locale: german), "0,041")
    }

    /// The caveat stands while absorption is off or was refused, and goes when it was applied or there is no composition.
    @MainActor func testTheCaveatGoesWithTheCorrection() async throws {
        var fit = try await fitted()
        XCTAssertTrue(fit.hasAbundance)
        fit.absorption = .off
        XCTAssertNotNil(EDXRoomFormat.absorptionCaveat(fit))
        fit.absorption = .refused("no thickness")
        XCTAssertNotNil(EDXRoomFormat.absorptionCaveat(fit))
        fit.absorption = .applied("4 segments")
        XCTAssertNil(EDXRoomFormat.absorptionCaveat(fit))
        fit.absorption = .off; fit.abundanceRefusal = "no k-factor"
        XCTAssertNil(EDXRoomFormat.absorptionCaveat(fit))
    }

    /// The elements on soft lines are named, only where the direction is known.
    func testTheCaveatNamesTheSoftLines() {
        let general = "Absorption in the specimen is not corrected."
        let o = (element: "O", keV: 0.525), n = (element: "N", keV: 0.392), ni = (element: "Ni", keV: 7.478)
        XCTAssertEqual(EDXRoomFormat.absorptionCaveat(lines: [o, ni], isComputedK: true), "O reads low: absorption in the specimen is not corrected.")
        XCTAssertEqual(EDXRoomFormat.absorptionCaveat(lines: [n, o, ni], isComputedK: true), "N and O read low: absorption in the specimen is not corrected.")
        XCTAssertEqual(EDXRoomFormat.absorptionCaveat(lines: [o, ni], isComputedK: false), general, "typed k-factors may hold a standard's absorption")
        XCTAssertEqual(EDXRoomFormat.absorptionCaveat(lines: [ni], isComputedK: true), general)
        XCTAssertEqual(EDXRoomFormat.absorptionCaveat(lines: [n, o], isComputedK: true), general, "both soft: which one reads low is not known")
        XCTAssertEqual(EDXRoomFormat.shortAbsorptionCaveat("N and O read low: absorption in the specimen is not corrected."), "N and O read low")
        XCTAssertEqual(EDXRoomFormat.shortAbsorptionCaveat(general), "Absorption not corrected")
    }
}
