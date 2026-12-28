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

    /// With the filter off the map is noisy and its contrast too weak, but it points the right way: a pixel's few counts are all it has.
    func testWithTheFilterOffTheDirectionIsRight() throws {
        let a = try alloy(others: 0.57)
        for mode in [EDXMapMode.weight, .atomic] {
            let result = drawn(a, mode, .off)
            XCTAssertLessThan(ratio(result.values, a.isDisc), 0.95, mode.title)
            XCTAssertNil(result.displayRange)
        }
    }

    /// An element that was picked and is not there has net counts around zero, often below: it takes no other element away.
    func testAnAbsentElementDoesNotBlankTheOthers() throws {
        let a = try alloy(others: 0.57, absent: true)
        let result = drawn(a, .weight, .mean3x3)
        XCTAssertLessThan(missing(result.values, a.isDisc), 0.02)
        XCTAssertEqual(ratio(result.values, a.isDisc), a.trueWeightRatio, accuracy: 0.05 * a.trueWeightRatio)
    }

    /// One element alone is all of it where there are counts enough to say so; nothing, or a stray count or two, is no composition.
    func testOneElementAloneNeedsMoreThanThreeCounts() throws {
        let setup = EDXQuantificationSetup(elements: ["Al", "Cu"], method: .cliffLorimer(kFactors: [1, 1], thicknessNm: nil))
        let composition = EDXDrawnComposition(netCounts: [[200, 4, 3, 0, 5], [0, -1, 0, 0, 5]], width: 5, height: 1, setup: setup)
        let maps = try XCTUnwrap(composition.maps(.off))
        XCTAssertEqual(Array(maps.weightPercent[0][0...1]), [100, 100])
        XCTAssertEqual(Array(maps.weightPercent[1][0...1]), [0, 0])
        XCTAssertTrue(maps.weightPercent[0][2].isNaN); XCTAssertTrue(maps.weightPercent[0][3].isNaN)
        XCTAssertEqual(maps.weightPercent[0][4], 50, accuracy: 1e-12)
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

    /// The session's tiles keep the kit's own pixels as their values and carry what they draw.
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
        let maps = try XCTUnwrap(session.quantMaps)
        XCTAssertEqual(session.shownTiles.map(\.values), maps.weightPercent)
        for tile in session.shownTiles {
            let values = try XCTUnwrap(tile.drawing?.values(.off), tile.symbol)
            XCTAssertEqual(values.count, tile.values.count)
        }
    }
}
