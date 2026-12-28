//
//  SpectrumTabs.swift
//  Role: the profile view of a spectroscopy room's lower block (design 2026-10-22 §2.2): the values along a line drawn on a map, as a chart. The room
//        supplies the series; the chart is shared.
//

import Charts
import ShellControls
import SwiftUI

/// One profile along a line: a value per sample, `spacing` apart (in `unit`, e.g. nm, or pixels when the scan is uncalibrated).
public nonisolated struct ProfileSeries: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var color: RegionColor
    public var values: [Double]
    public var spacing: Double

    public init(id: String, name: String, color: RegionColor, values: [Double], spacing: Double) {
        self.id = id; self.name = name; self.color = color; self.values = values; self.spacing = spacing
    }

    /// The distance of sample `i` from the line's start.
    public func distance(of i: Int) -> Double { Double(i) * spacing }

    /// The line's length in `spacing` units: the distance of the last sample.
    public var length: Double { values.isEmpty ? 0 : distance(of: values.count - 1) }

    /// One plotted point: the sample's index and value.
    public struct Point: Equatable, Sendable {
        public var index: Int
        public var value: Double
    }

    /// The samples the chart draws: every sample when there are at most `2 × buckets`, otherwise the lowest and highest sample of each of
    /// `buckets` equal runs, in their order along the line (min-max decimation, as `SpectrumLayerPlot.columns` thins a spectrum), so a
    /// narrow peak or dip is never dropped and a long line costs at most `2 × buckets` marks. NaN samples are skipped in a thinned run.
    public func plotted(buckets: Int = 512) -> [Point] {
        let n = values.count
        guard buckets > 0, n > 2 * buckets else { return values.enumerated().map { Point(index: $0.offset, value: $0.element) } }
        var out: [Point] = []
        out.reserveCapacity(2 * buckets)
        for k in 0..<buckets {
            let from = k * n / buckets, to = (k + 1) * n / buckets   // [from, to)
            var lo: Int?, hi: Int?
            for i in from..<to where !values[i].isNaN {
                if lo.map({ values[i] < values[$0] }) ?? true { lo = i }
                if hi.map({ values[i] > values[$0] }) ?? true { hi = i }
            }
            guard let lo, let hi else { continue }
            for i in lo == hi ? [lo] : [min(lo, hi), max(lo, hi)] { out.append(Point(index: i, value: values[i])) }
        }
        return out
    }

    /// The drawn samples in unbroken runs: a sample without a value ends one, whether it is drawn itself or was thinned out. Drawn run by
    /// run, a curve and its fill leave a gap where nothing was measured.
    func runs(buckets: Int = 512) -> [[Point]] {
        var runs: [[Point]] = []
        var next: Int?   // the sample after the last one drawn, while its run goes on
        for point in plotted(buckets: buckets) {
            guard point.value.isFinite else { next = nil; continue }
            if let from = next, values[from ..< point.index].allSatisfy(\.isFinite) { runs[runs.count - 1].append(point) } else { runs.append([point]) }
            next = point.index + 1
        }
        return runs
    }
}

/// The profile along a line, in the look every plot has (`plotAxes`): distance on x, from the line's start to its end, and one line per series in the series'
/// own colour (an element's, say). A single series stands on a soft fill; several are named over the plot. `pointerDistance` marks where the pointer is on the
/// map's line.
public struct ProfileChart: View {
    private let series: [ProfileSeries]
    private let unit: String
    private let valueTitle: String
    private let pointerDistance: Double?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    public init(series: [ProfileSeries], unit: String, valueTitle: String = "Value", pointerDistance: Double? = nil) {
        self.series = series
        self.unit = unit
        self.valueTitle = valueTitle
        self.pointerDistance = pointerDistance
    }

    public var body: some View {
        if series.allSatisfy({ $0.values.isEmpty }) {
            ContentUnavailableView("No profile", systemImage: "chart.xyaxis.line",
                                   description: Text("Draw a line on a map to see the profile along it."))
                .accessibilityIdentifier("profile.empty")
        } else {
            let y = PlotAxis.fitting(valueTitle, series.flatMap(\.values), about: 4)
            let increased = contrast == .increased
            Chart {
                if let only = series.first, series.count == 1 {
                    ForEach(Array(only.runs().enumerated()), id: \.offset) { run, points in
                        ForEach(points, id: \.index) { p in
                            AreaMark(x: .value("Distance", only.distance(of: p.index)), yStart: .value("Base", y.base), yEnd: .value(valueTitle, p.value),
                                     series: .value("Run", run))
                                .foregroundStyle(PlotLook.fill(ink(of: only)))
                                .alignsMarkStylesWithPlotArea()
                        }
                    }
                }
                ForEach(series) { s in
                    // A long line is thinned to its per-run extremes: one mark per sample made every redraw cost the line's length.
                    ForEach(Array(s.runs().enumerated()), id: \.offset) { run, points in
                        ForEach(points, id: \.index) { p in
                            LineMark(x: .value("Distance", s.distance(of: p.index)), y: .value(valueTitle, p.value), series: .value("Series", "\(s.id) \(run)"))
                                .foregroundStyle(ink(of: s))
                                .lineStyle(PlotInk.measured.stroke(increasedContrast: increased))
                                .interpolationMethod(.linear)
                        }
                        // Between two gaps a sample can stand alone (a map with few counts has many): a line of one point is none.
                        if points.count == 1, let alone = points.first {
                            PointMark(x: .value("Distance", s.distance(of: alone.index)), y: .value(valueTitle, alone.value))
                                .foregroundStyle(ink(of: s))
                                .symbolSize(12)
                        }
                    }
                }
                if let pointerDistance {
                    RuleMark(x: .value("Pointer", pointerDistance)).plotInk(.selected, increasedContrast: increased)
                }
            }
            .chartLegend(.hidden)
            .plotAxes(x: .spanning("Distance (\(unit))", [0] + series.map(\.length), about: 4), y: y,
                      key: series.count > 1 ? series.map { PlotKeyEntry($0.name, style: ink(of: $0)) } : [])
            // On macOS a Chart reaches the accessibility tree as a group of its x bins and drops a label or value set on it; one element that
            // ignores the marks carries the summary (EMSuite/EMSuiteUI#68).
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("profile.chart")
            .accessibilityLabel("Profile along the line")
            .accessibilityValue(Self.summary(series, unit: unit, valueTitle: valueTitle))
        }
    }

    /// The series' colour; a neutral one of the window's own tone turns to the other end of the grey scale.
    private func ink(of series: ProfileSeries) -> Color { SpectrumLayerPlot.ink(of: series.color, in: colorScheme).line.color }

    /// What VoiceOver reads: the axes with their units, then each series with its range.
    nonisolated static func summary(_ series: [ProfileSeries], unit: String, valueTitle: String = "Value") -> String {
        let ranges = series.compactMap { s -> String? in
            let measured = s.values.filter(\.isFinite)
            guard let lo = measured.min(), let hi = measured.max() else { return nil }
            return "\(s.name): \(lo.formatted(.number.precision(.significantDigits(1...3)))) to \(hi.formatted(.number.precision(.significantDigits(1...3)))) over \(s.length.formatted(.number.precision(.significantDigits(1...3)))) \(unit)"
        }
        return "\(valueTitle) against distance (\(unit)). " + ranges.joined(separator: "; ")
    }
}
