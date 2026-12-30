//
//  SpectrumCountAxisTests.swift
//  The EDS spectrum's count axis: round ticks and labels that fit the margin. Seen on a Velox map with 14 million counts in
//  its tallest channel: ticks at "3 617 202", "7 234 404", ... with the first digit cut off on the left.
//

import CoreGraphics
import ShellEDXModel
import XCTest
@testable import ShellSpectroscopy

nonisolated final class SpectrumCountAxisTests: XCTestCase {
    private let us = Locale(identifier: "en_US")

    func testTheCountTicksAreRound() {
        XCTAssertEqual(EDXSpectrumWindow.ticks(in: 0...4776), [0, 1000, 2000, 3000, 4000])
        XCTAssertEqual(EDXSpectrumWindow.ticks(in: 0...14_468_807), [0, 5_000_000, 10_000_000])
        XCTAssertEqual(EDXSpectrumWindow.ticks(in: 0...37), [0, 10, 20, 30])
    }

    func testAxisLabelsFitTheirMargin() {
        XCTAssertEqual(EDXRoomFormat.axisCounts(0, step: 5_000_000, locale: us), "0")
        XCTAssertEqual(EDXRoomFormat.axisCounts(10_000_000, step: 5_000_000, locale: us), "10\u{2009}M")
        XCTAssertEqual(EDXRoomFormat.axisCounts(2_500_000, step: 500_000, locale: us), "2.5\u{2009}M")
        XCTAssertEqual(EDXRoomFormat.axisCounts(500_000, step: 500_000, locale: us), "500\u{2009}k")
        XCTAssertEqual(EDXRoomFormat.axisCounts(150_000, step: 50_000, locale: us), "150\u{2009}k")
        XCTAssertEqual(EDXRoomFormat.axisCounts(4000, step: 1000, locale: us), "4000")
        XCTAssertEqual(EDXRoomFormat.axisCounts(2.5e6, step: 500_000, locale: Locale(identifier: "de_DE")), "2,5\u{2009}M")
        for (v, step) in [(10_000_000.0, 5_000_000.0), (950_000, 50_000), (90_000, 10_000), (9000, 1000)] {
            XCTAssertLessThanOrEqual(EDXRoomFormat.axisCounts(v, step: step, locale: us).count, 6, "\(v)")
        }
    }

    func testTheStrobePeakIsBelowTheFirstLineAnyoneQuantifies() {
        XCTAssertLessThan(EDXSpectrumWindow.strobeCeilingKeV, EDXRoomFormat.fitToMinimumKeV)
        XCTAssertGreaterThan(EDXSpectrumWindow.strobeCeilingKeV, 0)
    }

    /// The tallest line sets the top of the axis, never the strobe. Red before: with a region kept, the strobe in the region's spectrum did,
    /// and every line was a few pixels high.
    func testNoStrobeSetsTheTopOfTheAxis() {
        var counts = [Double](repeating: 10, count: 1000)   // 10 eV a channel
        for i in 0..<10 { counts[i] = 1_000_000 }
        counts[174] = 900
        let plot = EDXPlot(energyStart: 0, energyStep: 0.01, data: counts)
        let region = SpectrumLayer(id: "1", name: "Region 1", color: RegionPalette.color(at: 0), origin: 0, step: 0.01, counts: counts.map { $0 * 1.5 })
        func tallest(_ window: ClosedRange<Double>, _ layers: [SpectrumLayer]) -> Double {
            EDXSpectrumScale(window: window, area: CGRect(x: 0, y: 0, width: 400, height: 200)).tallest(of: plot, and: layers)
        }
        XCTAssertEqual(tallest(0...9.99, []), 900)
        XCTAssertEqual(tallest(0...9.99, [region]), 1350, "a region's line can be the tallest")
        XCTAssertEqual(tallest(2...3, [region]), 15, "a line outside the window does not count")
        XCTAssertEqual(tallest(0...0.08, [region]), 1, "in the strobe there is no line")
    }
}
