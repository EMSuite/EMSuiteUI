//
//  EDXLowCountMapsTests.swift
//  What the wt% and at% maps draw at low counts (EMSuiteUI#357), on a made-up aluminium alloy: a matrix of 90 at% Al with discs of 70 at% Al,
//  0.57 net counts per pixel of all other elements together, Poisson counts from a fixed seed. The aluminium-poor discs must be the darker
//  part of the aluminium map. Before the fix they were the brighter one, because a pixel without a composition was drawn as 0 %.
//

import XCTest
import SpectroCore
import SpectroEDX
@testable import ShellEDXModel
@testable import ShellSpectroscopy

nonisolated final class EDXLowCountMapsTests: XCTestCase {
    private static let elements = ["Al", "Cu", "Mg", "Zn", "Si"]
    private static let matrix = [90.0, 4, 3, 2, 1], disc = [70.0, 20, 5, 4, 1]
    private static let side = 256

    /// SplitMix64: the same counts on every machine.
    private struct Random {
        var state: UInt64
        mutating func uniform() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((z ^ (z >> 31)) >> 11) / 9_007_199_254_740_992
        }
        /// Knuth's product of uniforms: the means here are below 20.
        mutating func poisson(_ mean: Double) -> Double {
            let limit = exp(-mean)
            var product = uniform(), n = 0.0
            while product > limit { product *= uniform(); n += 1 }
            return n
        }
    }

    private struct Alloy {
        var net: [[Double]]
        var isDisc: [Bool]
        /// The weight share of aluminium that the discs have of the matrix's, and the same in at%.
        var trueWeightRatio: Double
        var trueAtomicRatio: Double
        var setup: EDXQuantificationSetup
    }

    /// `others`: net counts per matrix pixel of every element but aluminium together. All k are 1, so counts go as wt%. Each line stands on a
    /// background of 1 % of the counts, measured in two side windows and taken off, so a net count can be negative. `absent`: a sixth element
    /// is picked that is not in the sample.
    private func alloy(others: Double, absent: Bool = false) throws -> Alloy {
        let side = Self.side
        let matrix = try EDXQuantification.atomicToWeight(Self.matrix, elements: Self.elements).map { $0 / 100 }
        let disc = try EDXQuantification.atomicToWeight(Self.disc, elements: Self.elements).map { $0 / 100 }
        let total = others / (1 - matrix[0]), background = 0.01 * total
        var random = Random(state: 357)
        var isDisc = [Bool](repeating: false, count: side * side)
        for y in 0..<side { for x in 0..<side { let dx = x % 64 - 32, dy = y % 64 - 32; isDisc[y * side + x] = dx * dx + dy * dy <= 144 } }
        let elements = Self.elements + (absent ? ["Fe"] : [])
        let net = elements.indices.map { e in
            isDisc.map { inDisc -> Double in
                let signal = e < matrix.count ? total * (inDisc ? disc[e] : matrix[e]) : 0
                let peak = random.poisson(signal + background), sides = random.poisson(background)
                return peak - sides
            }
        }
        return Alloy(net: net, isDisc: isDisc, trueWeightRatio: disc[0] / matrix[0], trueAtomicRatio: 70.0 / 90,
                     setup: EDXQuantificationSetup(elements: elements, method: .cliffLorimer(kFactors: elements.map { _ in 1 }, thicknessNm: nil)))
    }

    /// The mean of a drawn map in the discs over the mean in the matrix, a missing pixel drawn as the bottom of the scale, 0.
    private func ratio(_ drawn: [Double], _ isDisc: [Bool]) -> Double {
        func mean(_ wanted: Bool) -> Double {
            let v = zip(drawn, isDisc).filter { $0.1 == wanted }.map { $0.0.isFinite ? $0.0 : 0 }
            return v.reduce(0, +) / Double(v.count)
        }
        return mean(true) / mean(false)
    }

    private func missing(_ drawn: [Double], _ isDisc: [Bool]) -> Double {
        let matrix = zip(drawn, isDisc).filter { !$0.1 }.map(\.0)
        return Double(matrix.filter { !$0.isFinite }.count) / Double(matrix.count)
    }

    private func drawn(_ a: Alloy, _ mode: EDXMapMode, _ filter: EDXMapFilter, raw: [Double] = []) -> EDXFilteredMaps.Result {
        let composition = EDXDrawnComposition(netCounts: a.net, width: Self.side, height: Self.side, setup: a.setup)
        return EDXFilteredMaps.make(filter: filter, values: raw, width: Self.side, height: Self.side,
                                    drawing: EDXTileDrawing(composition: composition, element: 0, mode: mode))
    }

    /// The fault itself: the kit's pixels, averaged afterwards, draw the aluminium-poor discs brighter than the matrix.
    func testAveragingFinishedCompositionsTurnsTheMapAround() throws {
        let a = try alloy(others: 0.57)
        let raw = try EDXQuantification.quantifyMaps(intensityMaps: a.net, rows: Self.side, columns: Self.side, setup: a.setup)
        for values in [raw.weightPercent[0], raw.atomicPercent[0]] {
            let before = EDXMapFilter.mean3x3.apply(values, width: Self.side, height: Self.side)
            XCTAssertGreaterThan(ratio(before, a.isDisc), 1.05)
            XCTAssertGreaterThan(missing(before, a.isDisc), 0.4)
        }
    }

    /// Drawn from the pooled counts the discs are as dark as they should be, and hardly a pixel is missing.
    func testTheAluminiumPoorDiscsAreTheDarkOnes() throws {
        for others in [0.57, 3] {
            let a = try alloy(others: others)
            for filter in [EDXMapFilter.mean3x3, .gaussian1px] {
                for (mode, expected) in [(EDXMapMode.weight, a.trueWeightRatio), (.atomic, a.trueAtomicRatio)] {
                    let result = drawn(a, mode, filter)
                    XCTAssertEqual(ratio(result.values, a.isDisc), expected, accuracy: 0.05 * expected, "\(mode.title), \(filter.title), \(others) counts")
                    XCTAssertLessThan(missing(result.values, a.isDisc), 0.02)
                    XCTAssertEqual(result.displayRange, EDXMapFilter.displayRange(of: result.values), "the window is the drawn map's")
                }
            }
        }
    }

    /// With the filter off the map is noisy, but it points the right way, at fewer counts too: the pixels left empty are those with few counts of
    /// all elements together, not those where aluminium is alone.
    func testWithTheFilterOffTheDirectionIsRight() throws {
        for others in [0.2, 0.57] {
            let a = try alloy(others: others)
            for mode in [EDXMapMode.weight, .atomic] {
                let result = drawn(a, mode, .off)
                XCTAssertLessThan(ratio(result.values, a.isDisc), 0.95, "\(mode.title), \(others) counts")
                XCTAssertNil(result.displayRange)
            }
        }
    }

    /// An element that was picked and is not there has net counts around zero, often below: it takes no other element away.
    func testAnAbsentElementDoesNotBlankTheOthers() throws {
        let a = try alloy(others: 0.57, absent: true)
        let result = drawn(a, .weight, .mean3x3)
        XCTAssertLessThan(missing(result.values, a.isDisc), 0.02)
        XCTAssertEqual(ratio(result.values, a.isDisc), a.trueWeightRatio, accuracy: 0.05 * a.trueWeightRatio)
    }

    /// The setups of the three methods, with factors that only have to be positive.
    private var setups: [EDXQuantificationSetup] {
        [EDXQuantificationSetup(elements: ["Al", "Cu"], method: .cliffLorimer(kFactors: [1, 1], thicknessNm: nil)),
         EDXQuantificationSetup(elements: ["Al", "Cu"], method: .zeta(zetaFactors: [500, 700]), beamCurrentNA: 1, liveTimeSeconds: 0.1),
         EDXQuantificationSetup(elements: ["Al", "Cu"], method: .crossSection(sectionsBarn: [8, 9], probeAreaNm2: 1), beamCurrentNA: 1, liveTimeSeconds: 0.1)]
    }

    /// An element alone is all of it. A pixel with three counts or fewer, of whatever elements, says nothing and stays dark, with every method.
    func testAPixelNeedsMoreThanThreeCounts() throws {
        for setup in setups {
            let composition = EDXDrawnComposition(netCounts: [[200, 5, 3, 0, 2, 5], [0, -1, 0, 0, 1, 5]], width: 6, height: 1, setup: setup)
            let maps = try XCTUnwrap(composition.maps(.off))
            for percent in [maps.weightPercent, maps.atomicPercent] {
                for p in 0...1 {
                    XCTAssertEqual(percent[0][p], 100, accuracy: 1e-9)
                    XCTAssertEqual(percent[1][p], 0, accuracy: 1e-9)
                }
                for p in 2...4 { XCTAssertTrue(percent[0][p].isNaN && percent[1][p].isNaN, "pixel \(p)") }
                XCTAssertTrue(percent[0][5] > 0 && percent[1][5] > 0)
            }
        }
    }

    /// Three counts pooled from three pixels are three, whatever the filter's round-off, and an edge or a corner does not count them twice.
    func testPooledCountsAreCountedOnce() throws {
        let side = 12
        for setup in setups {
            for (spots, isSeen) in [([(5, 5), (6, 6), (5, 6)], false), ([(5, 5), (6, 6), (5, 6), (6, 5)], true), ([(0, 0), (0, 0), (0, 0)], false), ([(0, 5), (0, 5), (0, 6)], false)] {
                var al = [Double](repeating: 0, count: side * side)
                for (y, x) in spots { al[y * side + x] += 1 }
                let composition = EDXDrawnComposition(netCounts: [al, [Double](repeating: 0, count: side * side)], width: side, height: side, setup: setup)
                let map = try XCTUnwrap(composition.maps(.mean3x3)).weightPercent[0]
                XCTAssertEqual(map.contains { $0.isFinite }, isSeen, "\(spots)")
            }
        }
    }

    /// The Gaussian's weights and tails make no counts: a lone pixel with three stays dark, and a bright specimen grows by one pixel, not by four.
    func testTheGaussianNeitherInventsCountsNorEnlargesASpecimen() throws {
        let side = 32, none = [Double](repeating: 0, count: side * side)
        for setup in setups {
            var lone = none; lone[10 * side + 10] = 3
            let dark = try XCTUnwrap(EDXDrawnComposition(netCounts: [lone, none], width: side, height: side, setup: setup).maps(.gaussian1px))
            XCTAssertFalse(dark.weightPercent[0].contains { $0.isFinite })
            let bright = none.indices.map { p in (12..<20).contains(p % side) && (12..<20).contains(p / side) ? 5000.0 : 0 }
            for filter in [EDXMapFilter.mean3x3, .gaussian1px] {
                let maps = try XCTUnwrap(EDXDrawnComposition(netCounts: [bright, none], width: side, height: side, setup: setup).maps(filter))
                XCTAssertEqual(maps.weightPercent[0].filter(\.isFinite).count, 100, "8 px and one more on every side: \(filter.title)")
            }
        }
    }

    /// Beside a specimen the empty part of the scan has no composition, with every method: neither the filter's round-off nor a stray count makes one.
    func testVacuumStaysDark() throws {
        let side = 96
        var random = Random(state: 7)
        let net = [40.0, 10].map { mean in
            (0..<side * side).map { p -> Double in p % side < side / 2 ? random.poisson(mean / 4) : random.poisson(0.01) - random.poisson(0.01) }
        }
        for setup in setups {
            let composition = EDXDrawnComposition(netCounts: net, width: side, height: side, setup: setup)
            for filter in EDXMapFilter.allCases {
                let map = try XCTUnwrap(composition.maps(filter)).weightPercent[0]
                let vacuum = map.indices.filter { $0 % side > side / 2 + 4 }
                XCTAssertLessThan(Double(vacuum.filter { map[$0].isFinite }.count) / Double(vacuum.count), 0.005, filter.title)
                XCTAssertTrue(map.indices.filter { $0 % side < side / 2 - 1 }.allSatisfy { filter == .off || map[$0].isFinite }, "the specimen is drawn")
            }
        }
    }

    /// The dose methods read counts against a pixel's dose: their pooled counts are a mean, so an even specimen keeps its mass thickness.
    func testTheThicknessOfAnEvenSpecimenIsNotMultiplied() throws {
        let setup = EDXQuantificationSetup(elements: ["Al", "Cu"], method: .zeta(zetaFactors: [500, 700]), beamCurrentNA: 1, liveTimeSeconds: 0.1)
        let net = [[Double](repeating: 40, count: 25), [Double](repeating: 10, count: 25)]
        let raw = try XCTUnwrap(EDXQuantification.quantifyMaps(intensityMaps: net, rows: 5, columns: 5, setup: setup).massThickness)
        let composition = EDXDrawnComposition(netCounts: net, width: 5, height: 5, setup: setup)
        for filter in EDXMapFilter.allCases {
            let mass = try XCTUnwrap(EDXTileDrawing(composition: composition, element: 0, mode: .massThickness).values(filter))
            for (a, b) in zip(mass, raw) { XCTAssertEqual(a, b, accuracy: 1e-9 * b, filter.title) }
        }
    }

    /// The words under a figure's map say where the picture comes from and how many pixels are still empty.
    func testTheNoteCountsTheEmptyPixels() {
        let composition = EDXDrawnComposition(netCounts: [[200, 0, 5], [10, 0, 5]], width: 3, height: 1, setup: setups[0])
        let drawing = EDXTileDrawing(composition: composition, element: 0, mode: .weight)
        XCTAssertEqual(drawing.note(.off), "Drawn from each pixel's counts, negative counts as 0, 100 % where only one element was counted; 1 of 3 pixels without a composition is black")
        XCTAssertEqual(drawing.note(.mean3x3), "Drawn from the counts of 3 \u{00D7} 3 px, negative counts as 0, 100 % where only one element was counted")
    }

    /// What a tile shows: the drawn values, a scale that reaches the largest of them, and the drawn map's window.
    func testATileDrawsTheCompositionAndNotItsNumbers() throws {
        let composition = EDXDrawnComposition(netCounts: [[200, 30, 5], [0, 10, 5]], width: 3, height: 1, setup: setups[0])
        let drawing = EDXTileDrawing(composition: composition, element: 0, mode: .weight)
        let raw = [Double.nan, 75, 50]
        let memo = EDXFilteredMaps()
        for kept in [nil, (maps: memo, symbol: "Al", version: 1)] {
            let off = EDXTileDisplay.make(values: raw, width: 3, height: 1, top: 75, filter: .off, stored: nil, drawing: drawing, memo: kept)
            XCTAssertEqual(off.values[0], 100, "seen alone")
            XCTAssertEqual(off.upper, 100)
            let on = EDXTileDisplay.make(values: raw, width: 3, height: 1, top: 75, filter: .mean3x3, stored: nil, drawing: drawing, memo: kept)
            XCTAssertEqual(on.values, try XCTUnwrap(drawing.values(.mean3x3)))
            let range = try XCTUnwrap(EDXMapFilter.displayRange(of: on.values))
            XCTAssertEqual(on.fallback.low, range.lowerBound / on.upper, accuracy: 1e-12)
            XCTAssertEqual(on.fallback.high, range.upperBound / on.upper, accuracy: 1e-12)
        }
        XCTAssertEqual(memo.lastFilter, .mean3x3, "the next pass is made ready for it")
    }

    /// The session's tiles keep the kit's own pixels as their values, to the bit, and the room draws them from the counts.
    @MainActor func testTheNumbersOfATileStayTheKits() async throws {
        let session = EDXSession(host: .test)
        await session.bind(EDXSessionTests.source()).value
        await session.settled()
        var draft = EDXTypedKDraft(elements: session.quantifiedSymbols, current: session.method)
        for i in draft.rows.indices { draft.rows[i].k = 1 }
        draft.source = "test"
        session.commitTypedK(draft, date: "2026-12-28")
        session.setMapMode(.weight)
        await session.settled()
        let symbols = session.shownTiles.map(\.symbol)
        let net = try symbols.map { s in try XCTUnwrap(session.tiles.first { $0.symbol == s }).values }
        let kit = try EDXQuantification.quantifyMaps(intensityMaps: net, rows: 1, columns: 2, setup: EDXQuantificationSetup(
            elements: symbols, method: .cliffLorimer(kFactors: symbols.map { _ in 1 }, thicknessNm: nil)))
        for (e, tile) in session.shownTiles.enumerated() {
            XCTAssertEqual(tile.values.map(\.bitPattern), kit.weightPercent[e].map(\.bitPattern), tile.symbol)
            let drawing = try XCTUnwrap(tile.drawing, tile.symbol)
            XCTAssertEqual(drawing.element, e); XCTAssertEqual(drawing.mode, .weight)
        }
    }
}
