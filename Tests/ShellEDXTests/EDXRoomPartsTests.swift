//
//  EDXRoomPartsTests.swift
//  Role: what the EDS room says and lists when a window takes it apart (EMSuiteUI#385): the bottom line's words, and the regions under
//        results that may already be theirs. The parts on screen are in EDXRoomSnapshotTests.
//

import XCTest
import SpectroEDX
@testable import ShellEDXModel
@testable import ShellSpectroscopy

nonisolated final class EDXRoomPartsTests: XCTestCase {
    private let english = Locale(identifier: "en_US")

    private func row(_ name: String, windows: [Double]? = [40, 60], fitted: [Double?]? = [25, 75]) -> EDXPins.Row {
        var row = EDXPins.Row(pin: EDXPin(name: name, region: .rectangle(PixelRect(x0: 0, y0: 0, x1: 2, y1: 2))), pixels: 208, counts: 45213,
                              elements: ["Mg", "Al"], net: [8928, 26713], weightPercent: windows, atomicPercent: windows)
        row.fitted = fitted.map { EDXPins.Fitted(net: [9617, 27128], atomicPercent: $0) }
        return row
    }

    // MARK: The regions

    func testTheOnlyRegionIsNotListedUnderItsOwnResults() {
        let one = row("Region 1"), other = row("Region 2")
        let own = EDXRegionRows([one], resultsOf: one.pin.id, hasFit: true)
        XCTAssertEqual(own.listed, [])
        XCTAssertEqual(own.only?.pin, one.pin)
        for id in [other.pin.id, nil] {
            let elsewhere = EDXRegionRows([one], resultsOf: id, hasFit: true)
            XCTAssertEqual(elsewhere.listed.map(\.pin), [one.pin], "the results are of something else, the whole map for one")
            XCTAssertNil(elsewhere.only)
        }
        XCTAssertEqual(EDXRegionRows([one, other], resultsOf: one.pin.id, hasFit: true).listed.count, 2, "several are compared")
    }

    /// Results of 9617 net counts of Mg over a table with 8928 for the same region were two answers to one question, and so were two at%.
    func testBesideAFitEveryNumberIsTheFits() {
        let rows = [row("Region 1"), row("Region 2", fitted: nil)]
        let fitted = EDXRegionRows(rows, resultsOf: nil, hasFit: true)
        XCTAssertFalse(fitted.showsNet)
        XCTAssertEqual(fitted.numbers(of: fitted.listed[0], locale: english).map(\.value), ["208", "45213", "25.0", "75.0"])
        XCTAssertEqual(fitted.numbers(of: fitted.listed[1], locale: english).map(\.value), ["208", "45213", "…", "…"],
                       "still fitting: never the windows' numbers meanwhile")

        let refused = EDXRegionRows([row("Region 1", fitted: [nil, nil]), row("Region 2", fitted: [nil, nil])], resultsOf: nil, hasFit: true)
        XCTAssertTrue(refused.showsNet, "without at% the net counts are all there is to compare")
        XCTAssertEqual(refused.listed[0].net, [9617, 27128])

        let before = EDXRegionRows(rows, resultsOf: nil, hasFit: false)
        XCTAssertTrue(before.showsNet && before.hasComposition)
        XCTAssertEqual(before.listed[1].net, [8928, 26713])
        XCTAssertEqual(before.listed[1].atomicPercent, [40, 60])
    }

    func testVoiceOverTellsANumberToComeFromNone() {
        XCTAssertEqual(EDXRegionRows.spokenPercent(nil, isFitting: true), "still fitting")
        XCTAssertEqual(EDXRegionRows.spokenPercent(nil, isFitting: false), "none")
        XCTAssertEqual(EDXRegionRows.spokenPercent(62.34, isFitting: false), "62.3")
        XCTAssertEqual(EDXRegionRows.spokenPercent(0.04, isFitting: false), "0.04")
        var none = row("Region 1", fitted: [nil, 75])
        none.fitted?.net[0] = nil
        let regions = EDXRegionRows([none, row("Region 2", fitted: nil)], resultsOf: nil, hasFit: true)
        XCTAssertEqual(regions.numbers(of: regions.listed[0], locale: english).map(\.spoken), ["208", "45213", "none", "75.0"])
        XCTAssertEqual(regions.numbers(of: regions.listed[1], locale: english).map(\.spoken), ["208", "45213", "still fitting", "still fitting"])
    }

    // MARK: The sentence

    private func said(_ change: (inout EDXRoomSentence.Facts) -> Void) -> EDXRoomSentence {
        var facts = EDXRoomSentence.Facts()
        facts.hint = "hint"; facts.region = "Region 1"; facts.size = "208 pixels · 45213 counts"
        change(&facts)
        return EDXRoomSentence(facts, locale: english)
    }

    func testTheHeadlineIsTheResult() {
        let composition: [(symbol: String, atomicPercent: Double?)] = [("O", 0), ("Mg", 22.7), ("Al", 62.3), ("Si", 14.9), ("Cu", 0.1), ("Fe", nil)]
        XCTAssertEqual(said { $0.composition = composition }, EDXRoomSentence(.result, "Region 1: Al 62.3, Mg 22.7, Si 14.9 at% and 1 more"), "three of four are not the whole")
        XCTAssertEqual(said { $0.composition = Array(composition.prefix(4)) }.title, "Region 1: Al 62.3, Mg 22.7, Si 14.9 at%")
        XCTAssertEqual(said { $0.composition = composition; $0.caveat = "the density is too low" },
                       EDXRoomSentence(.check, "Region 1: Al 62.3, Mg 22.7, Si 14.9 at% and 1 more", detail: "The density is too low."))
        XCTAssertEqual(said { $0.composition = [("O", nil)]; $0.refusal = "no k-factor" }, EDXRoomSentence(.check, "Region 1: at% not computed", detail: "No k-factor."))
        XCTAssertEqual(said { $0.composition = [("O", nil)]; $0.refusal = "a bulk sample"; $0.isIntensitiesOnly = true },
                       EDXRoomSentence(.result, "Region 1: line intensities only", detail: "A bulk sample."))
        XCTAssertEqual(said { _ in }, EDXRoomSentence(.result, "Region 1: 208 pixels · 45213 counts"), "before Quantify")
    }

    func testWithoutAResultItSaysWhatToDoOrWhatFailed() {
        XCTAssertEqual(said { $0.hasElements = false }, EDXRoomSentence(.empty, EDXRoomFormat.noElementsDetail))
        XCTAssertEqual(said { $0.failure = "no counts"; $0.composition = [("O", 100)] }, EDXRoomSentence(.check, "No counts"))
        XCTAssertEqual(said { $0.isFitting = true; $0.composition = [("O", 100)] }, EDXRoomSentence(.working, "Region 1: fitting"), "the fit on screen is of before")
        XCTAssertEqual(said { $0.size = nil; $0.isSumming = true }.status, .working)
        XCTAssertEqual(said { $0.size = nil; $0.isSumming = true; $0.hasElements = false }.status, .working, "just opened: Auto ID follows")
        XCTAssertEqual(said { $0.size = nil }, EDXRoomSentence(.check, "Region 1: stopped before its spectrum was summed"), "nothing runs")
        XCTAssertEqual(said { $0.hasImage = false; $0.hasElements = false }, EDXRoomSentence(.empty, "Open a spectrum image"))
        XCTAssertEqual(said { $0.opening = "Opening Si.emd"; $0.composition = [("O", 100)] }, EDXRoomSentence(.working, "Opening Si.emd"))
        XCTAssertEqual(said { $0.hasElements = false; $0.isAutoIDRunning = true }, EDXRoomSentence(.working, "Auto ID is looking for elements"))
        XCTAssertEqual(said { $0.hasElements = false; $0.autoIDFailure = "no beam energy" },
                       EDXRoomSentence(.check, "No beam energy", detail: "Pick elements in the periodic table."), "Auto ID cannot help there")
        XCTAssertEqual(said { $0.tool = .ellipse; $0.failure = "no counts" }, EDXRoomSentence(.empty, "hint"), "whoever draws reads how")
    }
}
