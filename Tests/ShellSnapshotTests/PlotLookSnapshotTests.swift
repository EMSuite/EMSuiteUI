// Snapshots of the one look every plot has (`PlotLook`): the line profile, the histogram and the EDS spectrum as the rooms show them, and
// two charts that take the look through `plotAxes`, as the apps' own do. The data are made up and the same on every run. They compare only on
// CI's macos-26 leg (SNAPSHOTS=1), as the shared views' do.

import Charts
import Foundation
import ShellControls
import ShellEDXModel
import ShellSnapshotTesting
import SwiftUI
import XCTest
@testable import ShellSpectroscopy

nonisolated final class PlotLookSnapshotTests: XCTestCase {

    @MainActor private func check(_ name: String, size: CGSize, file: StaticString = #filePath, line: UInt = #line, _ view: some View) throws {
        try XCTSkipUnless(Snapshot.isEnabled, "snapshots are compared only where SNAPSHOTS=1 is set (CI's macos-26 leg)")
        for appearance in SnapshotAppearance.allCases {
            let result = Snapshot.verify(view, named: "plot-look-\(name)", size: size, appearance: appearance, testFile: file)
            if let failure = result.failure { XCTFail(failure, file: file, line: line) }
        }
    }

    // MARK: Profiles

    private static let elements: [(name: String, color: RegionColor, share: Double)] = [
        ("Al", RegionColor(red: 0.90, green: 0.62, blue: 0), 1), ("Mg", RegionColor(red: 0.34, green: 0.71, blue: 0.91), 0.42),
        ("Si", RegionColor(red: 0, green: 0.62, blue: 0.45), 0.3), ("Cu", RegionColor(red: 0.84, green: 0.37, blue: 0), 0.12),
        ("Mn", RegionColor(red: 0.8, green: 0.47, blue: 0.65), 0.06)
    ]

    /// Net counts across an edge 430 nm along a line of 1003 nm; behind it they scatter around zero.
    private static func profile(_ element: (name: String, color: RegionColor, share: Double)) -> ProfileSeries {
        let values = (0..<120).map { i -> Double in
            let x = Double(i) * 8.4286
            let edge = 1480 / (1 + exp((x - 430) / 22))
            return element.share * edge + 40 * sin(x / 9 + 7 * element.share)
        }
        return ProfileSeries(id: element.name, name: element.name, color: element.color, values: values, spacing: 8.4286)
    }

    /// One element: on its soft fill, down to a zero line with room for the scatter under it, the pointer's place, and a gap where nothing
    /// was measured, with one sample alone in it.
    @MainActor func testAProfile() throws {
        var element = Self.profile(Self.elements[0])
        for i in [30, 31, 33, 34] { element.values[i] = .nan }
        try check("profile", size: CGSize(width: 420, height: 190),
                  ProfileChart(series: [element], unit: "nm", valueTitle: "Net counts", pointerDistance: 500).padding())
    }

    /// Five elements in the size of the EDS room's inset: each named, the numbers clear of each other.
    @MainActor func testSeveralProfilesInASmallPlot() throws {
        try check("profiles-small", size: CGSize(width: 256, height: 148),
                  ProfileChart(series: Self.elements.map(Self.profile), unit: "nm", valueTitle: "Net counts").padding(8))
    }

    // MARK: The histogram

    /// 256 bins, a point wide each: one outline, grey outside the window.
    @MainActor func testAHistogram() throws {
        let counts = (0..<256).map { i -> Int in
            let x = Double(i)
            let matrix = 5200 * exp(-pow(x - 74, 2) / 500), grains = 1500 * exp(-pow(x - 168, 2) / 1400)
            return Int(matrix + grains + 60 * (1 + sin(x * 1.7)))
        }
        try check("histogram", size: CGSize(width: 290, height: 220),
                  HistogramChart(counts: counts, statistics: HistogramStatistics(minimum: 0, maximum: 4095, mean: 1402),
                                 rangeLo: .constant(0.14), rangeHi: .constant(0.78)).padding())
    }

    // MARK: Charts with the look's axes

    private struct Sample: Identifiable {
        let x: Double, y: Double
        var id: Double { x }
    }

    /// The four inks on one chart: counts on their fill, a fit over them, the background it stands on, and a marked place.
    @MainActor func testAChartWithEveryInk() throws {
        let background = stride(from: 0.0, through: 60, by: 0.5).map { Sample(x: $0, y: 900 * exp(-$0 / 28)) }
        let model = background.map { Sample(x: $0.x, y: $0.y + 2400 * exp(-pow($0.x - 24, 2) / 18)) }
        let measured = model.map { Sample(x: $0.x, y: $0.y + 1.6 * sqrt($0.y) * sin($0.x * 9.1)) }
        let y = PlotAxis.fitting("Intensity", (measured + model).map(\.y))
        let chart = Chart {
            ForEach(measured) { AreaMark(x: .value("Angle", $0.x), yStart: .value("Base", y.base), yEnd: .value("Intensity", $0.y)).plotFill() }
            ForEach(background) { LineMark(x: .value("Angle", $0.x), y: .value("Intensity", $0.y), series: .value("Curve", "background")).plotInk(.background) }
            ForEach(measured) { LineMark(x: .value("Angle", $0.x), y: .value("Intensity", $0.y), series: .value("Curve", "measured")).plotInk(.measured) }
            ForEach(model) { LineMark(x: .value("Angle", $0.x), y: .value("Intensity", $0.y), series: .value("Curve", "fit")).plotInk(.model) }
            RuleMark(x: .value("Angle", 24)).plotInk(.selected)
        }
        .plotAxes(x: .spanning("Scattering angle (mrad)", measured.map(\.x)), y: y,
                  key: [PlotKeyEntry("measured", ink: .measured), PlotKeyEntry("fit", ink: .model), PlotKeyEntry("background", ink: .background)])
        try check("every-ink", size: CGSize(width: 420, height: 230), chart.padding())
    }

    /// Four decades in a chart 120 points high, as an FFT's radial power is shown: a number on every second one.
    @MainActor func testALogChart() throws {
        let samples = (0..<400).map { i -> Sample in
            let q = 0.05 + Double(i) * 0.02
            let spot = 6e8 * exp(-pow(q - 4.9, 2) / 0.004)
            return Sample(x: q, y: 4e10 * exp(-1.7 * q) + 3e6 + spot)
        }
        let chart = Chart(samples) { LineMark(x: .value("q", $0.x), y: .value("Mean", $0.y)).plotInk(.measured) }
            .plotAxes(x: .spanning("Spatial frequency (1/nm)", samples.map(\.x)), y: .log("Mean |F|²", samples.map(\.y), about: 4))
        try check("log", size: CGSize(width: 300, height: 152), chart.padding())
    }

    // MARK: The EDS spectrum

    /// Lines (keV, peak counts) on a continuum, with a strobe peak at zero, 4096 channels of 5 eV.
    private static func spectrum(_ lines: [(energy: Double, height: Double)], continuum: Double, strobe: Double) -> EDXPlot {
        var seed: UInt64 = 11
        func noise() -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(seed >> 11) / Double(1 << 52) - 1
        }
        let energies = (0..<4096).map { Double($0) * 0.005 }
        let background = energies.map { $0 < 0.05 ? 0 : continuum * (1 - exp(-$0 * 2.2)) * (exp(-$0 / 2.6) + 0.04) }
        let model = zip(energies, background).map { energy, base -> Double in
            lines.reduce(base) { sum, line in
                let variance = 0.18 * (0.0036 * line.energy + 0.0035)
                return sum + line.height * exp(-pow(energy - line.energy, 2) / (2 * variance))
            }
        }
        let data = zip(energies, model).map { energy, counts -> Double in
            let scattered = max(counts + 1.7 * noise() * sqrt(counts), 0)
            return scattered + strobe * exp(-pow(energy / 0.03, 2))
        }
        return EDXPlot(energyStart: 0, energyStep: 0.005, data: data, background: background, model: model, fitChannels: 60..<4000)
    }

    @MainActor private func check(_ name: String, spectrum plot: EDXPlot, markers: [(String, Double)], onlyFitted: String, hasFit: Bool,
                                  layers: [SpectrumLayer] = [], state: EDXRoomState, line: UInt = #line) throws {
        let markers = markers.map { EDXMarker(symbol: $0.0, label: $0.0 + " Kα", energy: $0.1, quantified: $0.0 != onlyFitted) }
        try check(name, size: CGSize(width: 529, height: 290), line: line,
                  EDXSpectrumView(plot: plot, markers: markers, hasFit: hasFit, layers: layers, state: state))
    }

    private static func alloy() -> EDXPlot {
        spectrum([(0.525, 22_000), (1.254, 40_000), (1.487, 1_400_000), (1.74, 24_000), (5.9, 3000), (8.05, 33_000), (8.9, 4800), (15.78, 900)],
                 continuum: 14_000, strobe: 25_000)
    }
    private static let alloyLines = [("O", 0.525), ("Mg", 1.254), ("Al", 1.487), ("Si", 1.74), ("Mn", 5.9), ("Cu", 8.05), ("Zr", 15.78)]

    /// The names of a crowded alloy: symbols, each with a leader to its line, copper lighter because it is only fitted.
    @MainActor func testAFittedSpectrum() throws {
        let state = EDXRoomState()
        state.window = 0...20
        try check("spectrum-fitted", spectrum: Self.alloy(), markers: Self.alloyLines, onlyFitted: "Cu", hasFit: true, state: state)
    }

    /// The same spectrum closer: whole labels, and an aluminium peak that leaves the plot at the top, the pinned region's as well.
    @MainActor func testASpectrumZoomedIn() throws {
        let state = EDXRoomState(), alloy = Self.alloy()
        state.window = 0...4
        state.yZoom = 12
        let region = SpectrumLayer(id: "region", name: "Region 1", color: RegionPalette.color(at: 2), origin: 0, step: 0.005, counts: alloy.data.map { $0 * 0.6 })
        try check("spectrum-zoomed", spectrum: alloy, markers: Self.alloyLines, onlyFitted: "Cu", hasFit: true, layers: [region], state: state)
    }

    /// A device lamella, not fitted: the counts on their soft fill, the strobe peak cut off at the top.
    @MainActor func testASpectrumWithoutAFit() throws {
        let lamella = Self.spectrum([(0.525, 480_000), (0.85, 640_000), (1.19, 1_700_000), (1.74, 1_720_000), (3.3, 60_000), (7.47, 430_000), (8.05, 290_000),
                                     (8.26, 50_000), (9.25, 80_000), (9.88, 510_000), (10.98, 70_000)], continuum: 45_000, strobe: 9_000_000)
        let state = EDXRoomState()
        state.window = 0...20
        try check("spectrum", spectrum: lamella, markers: [("O", 0.525), ("Si", 1.74), ("Ni", 7.47), ("Cu", 8.05), ("Ge", 9.88)], onlyFitted: "Cu", hasFit: false,
                  state: state)
    }
}
