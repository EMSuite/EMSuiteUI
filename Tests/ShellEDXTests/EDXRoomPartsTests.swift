//
//  EDXRoomPartsTests.swift
//  Role: what the EDS room says and lists when a window takes it apart (EMSuiteUI#385): the sentence of the bottom line, and the regions under
//        results that may already be theirs. The parts on screen are in EDXRoomSnapshotTests.
//

import XCTest
import SpectroEDX
@testable import ShellEDXModel
@testable import ShellSpectroscopy

nonisolated final class EDXRoomPartsTests: XCTestCase {
    private func row(_ name: String, atomicPercent: [Double]? = [40, 60]) -> EDXPins.Row {
        EDXPins.Row(pin: EDXPin(name: name, region: .rectangle(PixelRect(x0: 0, y0: 0, x1: 2, y1: 2))), pixels: 208, counts: 45213,
                    elements: ["Mg", "Al"], net: [8928, 26713], weightPercent: atomicPercent, atomicPercent: atomicPercent)
    }

    /// Results of 9617 net counts of Mg and a table under them with 8928 for the same region were two answers to one question.
    func testTheOnlyRegionIsNotListedUnderItsOwnResults() {
        let one = row("Region 1"), other = row("Region 2")
        let own = EDXRegionRows([one], resultsOf: one.pin.id, hasFit: true)
        XCTAssertEqual(own.listed, [])
        XCTAssertEqual(own.only, one)
        XCTAssertEqual(EDXRoomFormat.regionSize(one), "\(EDXRoomFormat.counts(208)) pixels · \(EDXRoomFormat.counts(45213)) counts")

        for id in [other.pin.id, nil] {
            let elsewhere = EDXRegionRows([one], resultsOf: id, hasFit: true)
            XCTAssertEqual(elsewhere.listed, [one], "the results are of something else, the whole map for one")
            XCTAssertNil(elsewhere.only)
        }
        XCTAssertEqual(EDXRegionRows([one, other], resultsOf: one.pin.id, hasFit: true).listed, [one, other], "several are compared")
    }

    func testTheWindowsNetStandsOnlyWhereNoFitGivesAnother() {
        let one = row("Region 1"), other = row("Region 2")
        XCTAssertFalse(EDXRegionRows([one, other], resultsOf: nil, hasFit: true).showsNet)
        XCTAssertTrue(EDXRegionRows([one, other], resultsOf: nil, hasFit: false).showsNet)
        let bare = [row("Region 1", atomicPercent: nil), row("Region 2", atomicPercent: nil)]
        XCTAssertTrue(EDXRegionRows(bare, resultsOf: nil, hasFit: true).showsNet, "without at% the net counts are all there is to compare")
        XCTAssertEqual(EDXRegionStack.numbers(of: one, showsNet: false, locale: Locale(identifier: "en_US")).map(\.name), ["Pixels", "Counts", "Mg at%", "Al at%"])
    }

    func testTheSentenceSaysTheNextThingOrWhatTheNumbersLack() {
        func said(_ tool: RegionTool = .pointer, hasElements: Bool = true, failure: String? = nil, caveat: String? = nil) -> EDXRoomSentence {
            .made(tool: tool, hint: "hint", hasElements: hasElements, failure: failure, caveat: caveat)
        }
        XCTAssertEqual(said().text, "hint")
        XCTAssertFalse(said().isWarning)
        XCTAssertEqual(said(caveat: "the density is too low").text, "The density is too low")
        XCTAssertTrue(said(caveat: "the density is too low").isWarning)
        XCTAssertEqual(said(hasElements: false).text, EDXRoomFormat.noElementsDetail)
        XCTAssertEqual(said(failure: "no counts", caveat: "low").text, "no counts")
        XCTAssertEqual(said(.ellipse, failure: "no counts", caveat: "low").text, "hint", "whoever draws reads how")
    }
}
