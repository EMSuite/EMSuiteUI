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

    /// Seventeen elements of a mineral in a row of 250 points. The light elements crowd, so they give way first, and a two-letter name that
    /// goes after them often makes the room one of them needs. Red before: O stayed without its name beside 17 free points.
    func testANameThatFitsAfterAllStandsAgain() {
        let mineral = lines([("C", "Kα", 0.277), ("O", "Kα", 0.525), ("F", "Kα", 0.677), ("Na", "Kα", 1.041), ("Mg", "Kα", 1.254), ("Al", "Kα", 1.487), ("Si", "Kα", 1.74),
                             ("P", "Kα", 2.014), ("S", "Kα", 2.307), ("Cl", "Kα", 2.622), ("K", "Kα", 3.313), ("Ca", "Kα", 3.691), ("Ti", "Kα", 4.51), ("Cr", "Kα", 5.414),
                             ("Mn", "Kα", 5.898), ("Fe", "Kα", 6.403), ("Cu", "Kα", 8.047)], fitOnly: ["Cu"])
        var state: UInt64 = 11
        func random(_ upTo: CGFloat) -> CGFloat {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return CGFloat(state >> 40) / CGFloat(1 << 24) * upTo
        }
        var rows = [(mineral, CGFloat(250))]
        for _ in 0..<400 {
            let room = 60 + random(380)
            rows.append(((0..<(4 + Int(random(20)))).map { i in
                let symbol = random(2) < 1 ? "B" : "Cu"
                return EDXLineNames.Line(x: 0, label: "\(symbol) Kα", symbol: symbol, quantified: random(4) > 1)
            }, room))
            let places = rows[rows.count - 1].0.map { _ in random(room) }.sorted()
            for (i, x) in places.enumerated() { rows[rows.count - 1].0[i].x = x }
        }
        for (marked, room) in rows {
            let names = EDXLineNames.names(of: marked, within: 0...room, width: width)
            assertApart(names, within: 0...room)
            for i in marked.indices where names[i] == nil {
                let these = marked.indices.filter { names[$0] != nil || $0 == i }
                XCTAssertNil(EDXLineNames.spread(these.map { marked[$0].x }, widths: these.map { width(marked[$0].symbol, true) }, gap: EDXLineNames.gap,
                                                 within: 0...room), "\(marked[i].symbol) has room beside \(names.compactMap { $0?.text }) in \(room) points")
            }
        }
    }

    /// The row is laid out at every step of a zoom, and measuring a word is what it costs. Red before: 785 words for 25 elements.
    func testEachWordIsMeasuredOnce() {
        let marked = (0..<25).map { i in EDXLineNames.Line(x: CGFloat(i * i) / 3, label: "E\(i) Kα", symbol: "E\(i)", quantified: i % 5 > 0) }
        var measured: [String] = []
        let names = EDXLineNames.names(of: marked, within: 0...226) { text, quantified in
            measured.append(text)
            return width(text, quantified)
        }
        XCTAssertTrue(names.contains { $0 == nil }, "setup: not all of them fit")
        XCTAssertEqual(measured.sorted(), marked.flatMap { [$0.label, $0.symbol] }.sorted())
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
            let slack: CGFloat = 1e-6
            var right = bounds.lowerBound - 5
            for (middle, width) in zip(middles, widths) {
                guard middle - width / 2 - right >= 5 - slack else { return false }
                right = middle + width / 2
            }
            return right <= bounds.upperBound + slack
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
