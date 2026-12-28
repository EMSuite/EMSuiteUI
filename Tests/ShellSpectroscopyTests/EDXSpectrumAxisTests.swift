//
//  EDXSpectrumAxisTests.swift
//  The energy axis under the EDS spectrum: how far a zoom goes in, and where its numbers stand.
//

import CoreGraphics
import ShellControls
import XCTest
@testable import ShellSpectroscopy

nonisolated final class EDXSpectrumAxisTests: XCTestCase {

    /// Red before: with channels of 0.2 eV a zoom at zero reached −0.0004 to 0.0004 keV, and the axis read "−4 … 4". The starts lie close
    /// round zero, where the numbers are smallest, and over the whole spectrum.
    func testNoZoomGoesInUntilTheEnergiesLoseTheirPowerOfTen() {
        XCTAssertEqual(EDXSpectrumWindow.leastSpan(energyStep: 0.01), 0.02, "two channels of an ordinary spectrum, as before")
        let domain = -0.5...40.0
        let nearZero: [Double] = (0..<170).map { -0.002 + Double($0) * 0.00003 }
        let everywhere: [Double] = (0..<170).map { domain.lowerBound + Double($0) * 0.2383 }
        for step in [0.0002, 0.001, 0.005, 0.01] {
            let least = EDXSpectrumWindow.leastSpan(energyStep: step)
            for start in nearZero + everywhere {
                for zoom in 0..<24 {
                    let span = least * pow(1.3, Double(zoom)) * 0.7
                    let window = EDXSpectrumWindow.clamp(start...(start + span), domain: domain, minimumSpan: least)
                    let ticks = EDXSpectrumWindow.ticks(in: window)
                    guard ticks.count >= 2 else { XCTFail("\(window) has \(ticks.count) numbers"); continue }
                    XCTAssertEqual(PlotAxis.words(ticks, step: ticks[1] - ticks[0]).power, 0, "\(window)")
                }
            }
        }
    }

    /// 12.025 to 12.055 keV on a narrow pane: seven numbers of 38 points, 36.7 apart. Red before: every one was drawn, each over the next.
    func testNumbersThatWouldTouchGiveWay() throws {
        let ticks = (0..<7).map { 52 + CGFloat($0) * 36.7 }, widths = Array(repeating: CGFloat(38), count: 7), end = ticks[6] + 8
        let places = EDXSpectrumWindow.numberPlaces(ticks: ticks, widths: widths, end: end)
        XCTAssertEqual(places.map { $0 != nil }, [true, false, true, false, true, false, true])
        XCTAssertEqual(places[2], ticks[2], "under its tick")
        XCTAssertEqual(try XCTUnwrap(places[6]) + 19, end, accuracy: 1e-9, "the last one stays on the canvas")
        let drawn = places.compactMap { $0 }
        for (a, b) in zip(drawn, drawn.dropFirst()) { XCTAssertGreaterThanOrEqual(b - a, 38 + 4) }
    }

    /// The last number is moved in from the end of the canvas: onto the one before it where they stand close.
    func testTheLastNumberIsNotPushedOntoItsNeighbour() {
        XCTAssertEqual(EDXSpectrumWindow.numberPlaces(ticks: [100, 142], widths: [36, 36], end: 150), [100, nil])
        XCTAssertEqual(EDXSpectrumWindow.numberPlaces(ticks: [100, 142], widths: [30, 30], end: 150), [100, 135])
    }

    func testWithRoomEveryEnergyIsWrittenUnderItsTick() {
        let ticks: [CGFloat] = [52, 160, 268, 376, 484]
        XCTAssertEqual(EDXSpectrumWindow.numberPlaces(ticks: ticks, widths: [7, 7, 13, 13, 13], end: 492), ticks)
        XCTAssertEqual(EDXSpectrumWindow.numberPlaces(ticks: [], widths: [], end: 492), [])
    }
}
