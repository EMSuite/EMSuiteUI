//
//  SecondSignalTests.swift
//  EMSuiteUI Q8: every state the shared EDS views tell by colour carries a second signal (a shape, a dash or a word), and the
//  styles follow Increase Contrast.
//

import SwiftUI
import XCTest
import ShellControls
@testable import ShellSpectroscopy

nonisolated final class SecondSignalTests: XCTestCase {

    // MARK: The periodic table

    /// Proposed and fit only were both plain outlines that differed in colour alone. Red before: there was no dash.
    func testProposedAndFitOnlyDifferByTheirOutlineNotOnlyItsColour() {
        XCTAssertFalse(PeriodicTable.dash(.suggested("quantify")).isEmpty, "proposed is dashed")
        XCTAssertTrue(PeriodicTable.dash(.fitOnly).isEmpty, "fit only is solid")
        XCTAssertNotEqual(PeriodicTable.dash(.suggested("fit only")), PeriodicTable.dash(.fitOnly))
    }

    func testIncreaseContrastThickensTheOutlinesAndLiftsTheDimAndTheWell() {
        XCTAssertGreaterThan(PeriodicTable.borderWidth(increasedContrast: true), PeriodicTable.borderWidth(increasedContrast: false))
        XCTAssertGreaterThan(PeriodicTable.unavailableInkOpacity(increasedContrast: true), PeriodicTable.unavailableInkOpacity(increasedContrast: false))
        XCTAssertGreaterThan(PeriodicTable.offWellOpacity(increasedContrast: true), PeriodicTable.offWellOpacity(increasedContrast: false))
        XCTAssertGreaterThanOrEqual(PeriodicTable.unavailableInkOpacity(increasedContrast: false), 0.35, "a dim symbol stays readable")
    }

    // MARK: The spectrum

    /// The spectrum, the continuum and the fit were three solid lines told apart by colour. Each now differs from every other by
    /// its dash or its fill, and the legend names them.
    func testEachCurveDiffersFromEveryOtherByItsShape() {
        let all = EDXSpectrumSeries.allCases
        XCTAssertEqual(all.map(\.title), ["spectrum", "continuum", "fit"])
        for (i, a) in all.enumerated() {
            for b in all[(i + 1)...] {
                XCTAssertTrue(a.dash != b.dash || a.isFilled != b.isFilled, "\(a.title) and \(b.title) differ by colour alone")
            }
        }
        XCTAssertGreaterThan(EDXSpectrumSeries.lineWidth(increasedContrast: true), EDXSpectrumSeries.lineWidth(increasedContrast: false))
    }

    /// The first two regions are orange and blue, as the fit and the spectrum are: beside them a fit that misses a peak looked like Region 1.
    /// Red under: the fit in the model's ink beside a region; the whole map's spectrum, or a hidden region's, in the measured blue.
    func testBesideRegionsAColourIsARegions() {
        func layer(_ i: Int, isTemporary: Bool = false) -> SpectrumLayer {
            SpectrumLayer(id: "\(i)", name: "\(i)", color: RegionPalette.color(at: i), origin: 0, step: 1, counts: [1, 2], isTemporary: isTemporary)
        }
        func inks(_ layers: [SpectrumLayer], plotLayer: String? = nil) -> EDXSpectrumInks {
            EDXSpectrumInks(layers: layers, plotLayer: plotLayer, hasFit: true, increasedContrast: false)
        }
        let compared = inks([layer(0), layer(1)], plotLayer: "1")
        for scheme in [ColorScheme.light, .dark] {
            for series in EDXSpectrumSeries.allCases {
                XCTAssertEqual(inks([]).color(of: series, in: scheme), series.ink.color(in: scheme), series.title)
                XCTAssertEqual(inks([layer(0, isTemporary: true)]).color(of: series, in: scheme), series.ink.color(in: scheme), "a pixel is no region")
            }
            XCTAssertEqual(compared.color(of: .spectrum, in: scheme), RegionPalette.color(at: 1).color, "the plot is that region's spectrum")
            let hidden = inks([layer(0)], plotLayer: "1"), wholeMap = inks([layer(0), layer(1)])
            for gray in [compared.color(of: .fit, in: scheme), hidden.color(of: .spectrum, in: scheme), wholeMap.color(of: .spectrum, in: scheme)] {
                let ink = RegionColor(gray, resolvedIn: EnvironmentValues())
                XCTAssertEqual(ink.red, ink.blue, accuracy: 0.03, "without a hue it is no region's")
            }
        }
        XCTAssertEqual(compared.style(of: .spectrum).lineWidth, compared.style(of: .fit).lineWidth + 1.5, "the spectrum shows on both sides of its fit")
        XCTAssertEqual(inks([]).style(of: .fit).lineWidth, EDXSpectrumSeries.lineWidth(increasedContrast: false), "alone the fit is a line like the spectrum's")
    }

    // MARK: The maps

    /// A computing map was told by its fading alone; the badge says it.
    func testABusyTileSaysSo() {
        XCTAssertEqual(EDXMapTileBusyBadge.text, "Updating…")
    }
}
