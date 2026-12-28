//
//  EDXLineNamesTests.swift
//  The names of the marked lines over the EDS spectrum. Seen on an aluminium alloy: "O Kα", "Mg Kα", "Al Kα" and "Si Kα" stacked down through the
//  aluminium peak, the lower ones printed over the curve.
//

import CoreGraphics
import XCTest
@testable import ShellSpectroscopy

nonisolated final class EDXLineNamesTests: XCTestCase {
    /// About what 11 pt letters take.
    private func width(_ text: String, _ quantified: Bool) -> CGFloat { CGFloat(text.count) * 6.5 }

    /// Lines at `energies` (keV) on a plot 470 points wide that shows 0 to 20 keV.
    private func lines(_ energies: [(symbol: String, family: String, keV: CGFloat)], fitOnly: Set<String> = []) -> [EDXLineNames.Line] {
        energies.map { .init(x: $0.keV * 23.5, label: "\($0.symbol) \($0.family)", symbol: $0.symbol, quantified: !fitOnly.contains($0.symbol)) }
    }

    /// The names' left and right ends, in the order of the row.
    private func ends(_ names: [EDXLineNames.Name?]) -> [(left: CGFloat, right: CGFloat)] {
        names.compactMap { $0 }.map { ($0.middle - width($0.text, true) / 2, $0.middle + width($0.text, true) / 2) }
    }

    private func assertApart(_ names: [EDXLineNames.Name?], within bounds: ClosedRange<CGFloat>, line: UInt = #line) {
        let ends = ends(names)
        for (a, b) in zip(ends, ends.dropFirst()) { XCTAssertGreaterThanOrEqual(b.left - a.right, EDXLineNames.gap - 1e-9, "two names touch", line: line) }
        XCTAssertGreaterThanOrEqual(ends.first?.left ?? 0, bounds.lowerBound - 1e-9, "past the left end", line: line)
        XCTAssertLessThanOrEqual(ends.last?.right ?? 0, bounds.upperBound + 1e-9, "past the right end", line: line)
    }

    func testANameWithRoomStandsOverItsLine() {
        let names = EDXLineNames.names(of: lines([("Fe", "Kα", 6.4), ("Cu", "Kα", 8.05), ("Zr", "Kα", 15.8)]), within: 0...470, width: width)
        XCTAssertEqual(names.map { $0?.text }, ["Fe Kα", "Cu Kα", "Zr Kα"])
        XCTAssertEqual(names[2]?.middle ?? 0, 15.8 * 23.5, accuracy: 1e-9)
    }

    /// Ni, Cu, Pt and Ge push each other a little and keep the whole label.
    func testNeighboursMoveAsideAndKeepTheirLabels() {
        let marked = lines([("O", "Kα", 0.525), ("Si", "Kα", 1.74), ("Ni", "Kα", 7.47), ("Cu", "Kα", 8.05), ("Pt", "Lα", 9.44), ("Ge", "Kα", 9.88), ("Zr", "Kα", 15.78)])
        let names = EDXLineNames.names(of: marked, within: 0...470, width: width)
        XCTAssertEqual(names.map { $0?.text }, ["O Kα", "Si Kα", "Ni Kα", "Cu Kα", "Pt Lα", "Ge Kα", "Zr Kα"])
        assertApart(names, within: 0...470)
        for (line, name) in zip(marked, names) { XCTAssertLessThanOrEqual(abs(line.x - (name?.middle ?? .infinity)), EDXLineNames.reach) }
    }

    /// Mg, Al and Si lie within 12 points: whole labels would run far off to the side, so every line is named by its symbol.
    func testCrowdedLinesAreNamedByTheirSymbols() {
        let marked = lines([("O", "Kα", 0.525), ("Mg", "Kα", 1.25), ("Al", "Kα", 1.49), ("Si", "Kα", 1.74), ("Mn", "Kα", 5.9), ("Cu", "Kα", 8.05)])
        let names = EDXLineNames.names(of: marked, within: 0...470, width: width)
        XCTAssertEqual(names.map { $0?.text }, ["O", "Mg", "Al", "Si", "Mn", "Cu"])
        assertApart(names, within: 0...470)
        XCTAssertEqual(names.compactMap { $0?.middle }, names.compactMap { $0?.middle }.sorted(), "in the order of energy, so no two leaders cross")
    }

    /// On a very narrow plot the elements that are quantified keep their names longest, and as many of the others as there is room for.
    func testWithoutRoomTheQuantifiedElementsAreNamedFirst() {
        let marked = lines([("O", "Kα", 0.525), ("Al", "Kα", 1.49), ("Cu", "Kα", 1.6), ("Zr", "Lα", 2.0)], fitOnly: ["Cu", "O"])
        let names = EDXLineNames.names(of: marked, within: 0...50, width: width)
        XCTAssertEqual(names.map { $0?.text }, ["O", "Al", nil, "Zr"], "48.5 of 50 points: only the copper of the grid gives way")
        assertApart(names, within: 0...50)
        XCTAssertEqual(EDXLineNames.names(of: marked, within: 0...40, width: width).map { $0?.text }, [nil, "Al", nil, "Zr"])
        XCTAssertEqual(EDXLineNames.names(of: marked, within: 0...20, width: width).compactMap { $0?.text }.count, 1, "room for one")
        XCTAssertEqual(EDXLineNames.names(of: marked, within: 0...5, width: width), [nil, nil, nil, nil], "room for no word at all")
        XCTAssertEqual(EDXLineNames.names(of: [], within: 0...470, width: width), [])
    }

    /// A steel with twelve elements in a pane 280 points wide, and a glass with 25 in one of 500. Red before: one name too many for the row, and
    /// not one element was named.
    func testARowThatIsOneNameTooShortStillNamesAllTheOthers() {
        for (count, room) in [(12, CGFloat(226)), (25, 446), (40, 446)] {
            let marked = (0..<count).map { i in
                EDXLineNames.Line(x: room * CGFloat(i * i + 1) / CGFloat(count * count), label: "Xx Kα", symbol: "Xx", quantified: true)
            }
            let names = EDXLineNames.names(of: marked, within: 0...room, width: width)
            // A two-letter symbol takes 13 points and the gap after it 8.
            XCTAssertEqual(names.compactMap { $0 }.count, min(count, Int((room + 8) / 21)), "\(count) lines in \(room) points")
            assertApart(names, within: 0...room)
            XCTAssertNotNil(names[count - 1], "the lines crowd at low energies: the last one stands free and keeps its name")
        }
    }

    /// The row is the nearest one there is: no name or run of touching names can move either way without the row getting worse.
    func testTheRowIsAsNearToTheLinesAsItCanBe() throws {
        var state: UInt64 = 7
        func random(_ upTo: CGFloat) -> CGFloat {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return CGFloat(state >> 40) / CGFloat(1 << 24) * upTo
        }
        let bounds: ClosedRange<CGFloat> = 10...300
        func fits(_ middles: [CGFloat], _ widths: [CGFloat]) -> Bool {
            let ends = zip(middles, widths).map { (left: $0 - $1 / 2, right: $0 + $1 / 2) }
            return ends[0].left >= bounds.lowerBound - 1e-6 && ends[ends.count - 1].right <= bounds.upperBound + 1e-6
                && zip(ends, ends.dropFirst()).allSatisfy { $1.left - $0.right >= 5 - 1e-6 }
        }
        func cost(_ middles: [CGFloat], _ wanted: [CGFloat]) -> CGFloat { zip(middles, wanted).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) } }
        for _ in 0..<300 {
            let count = 1 + Int(random(8))
            let wanted = (0..<count).map { _ in random(330) }.sorted(), widths = (0..<count).map { _ in 8 + random(20) }
            let middles = try XCTUnwrap(EDXLineNames.spread(wanted, widths: widths, gap: 5, within: bounds))
            XCTAssertTrue(fits(middles, widths), "\(middles)")
            for from in 0..<count {
                for to in from..<count {
                    for step in [CGFloat(-0.01), 0.01] {
                        var moved = middles
                        for i in from...to { moved[i] += step }
                        guard fits(moved, widths) else { continue }
                        XCTAssertGreaterThan(cost(moved, wanted), cost(middles, wanted) - 1e-6, "\(from) to \(to) by \(step)")
                    }
                }
            }
        }
        XCTAssertNil(EDXLineNames.spread([1, 2, 3], widths: [100, 100, 100], gap: 5, within: bounds), "300 points and two gaps into 290")
    }
}
