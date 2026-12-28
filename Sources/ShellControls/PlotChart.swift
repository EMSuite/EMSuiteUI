//
//  PlotChart.swift
//  Role: the shared look on a Swift Charts chart: its axes (`plotAxes`), its marks (`plotInk`, `plotFill`) and the key that names its
//        curves. What the axes span and say is worked out in `PlotAxis`; Charts is told all of it and picks no number itself.
//

import Charts
import SwiftUI

// MARK: - The axes

extension View {
    /// Gives the chart in this view the axes every plot has: the vertical one's numbers on the left with its name over them, the horizontal
    /// one's name centred under its numbers, a quiet line at each height and a stronger one at zero. No vertical lines, no box.
    ///
    ///     Chart(samples) { sample in
    ///         LineMark(x: .value("Distance", sample.distance), y: .value("Counts", sample.counts)).plotInk(.measured)
    ///     }
    ///     .plotAxes(x: .spanning("Distance (nm)", samples.map(\.distance)), y: .fitting("Counts", samples.map(\.counts)))
    ///
    /// It goes straight on the chart, before a frame, a selection or a spoken label. It sets both scales and both axes, so the chart needs
    /// none of its own (`chartXScale`, `chartYAxis` …). The space over the plot holds the vertical axis's name: a word on a rule (`annotation`)
    /// belongs beside the rule, inside the plot.
    ///
    /// - Parameter key: The curves' names, at the trailing end over the plot, where there is more than one curve.
    public func plotAxes(x: PlotAxis, y: PlotAxis, key: [PlotKeyEntry] = []) -> some View {
        modifier(PlotAxes(x: x, y: y, key: key))
    }
}

private struct PlotAxes: ViewModifier {
    let x: PlotAxis
    let y: PlotAxis
    let key: [PlotKeyEntry]

    func body(content: Content) -> some View {
        // The top number stands half over the plot's edge, so the name keeps more than a line's distance from it.
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                Text(y.name).font(PlotLook.nameFont).foregroundStyle(.secondary).lineLimit(1).layoutPriority(1)
                if !key.isEmpty { PlotKey(key).frame(maxWidth: .infinity, alignment: .trailing) }
            }
            // The marks' values carry the axes' names, and the chart's own label says what the curves are.
            .accessibilityHidden(true)
            content
                .chartXScale(domain: x.domain, range: .plotDimension(startPadding: 0, endPadding: roomAfterTheAxis), type: x.scale)
                .chartYScale(domain: y.domain, type: y.scale)
                .chartXAxis { horizontal }
                .chartYAxis { vertical }
                .chartXAxisLabel(position: .bottom, alignment: .center, spacing: 2) {
                    Text(x.name).font(PlotLook.nameFont).foregroundStyle(.secondary)
                }
        }
        .dynamicTypeSize(...PlotLook.largestText)
    }

    /// The last number is centred under its tick, so at the very end of the axis half of it stands beyond the data. The plot keeps that room
    /// inside the chart's own frame, where nothing cuts the number off, and the quiet lines run on across it. A plot narrower than 150 pt has
    /// no room for these numbers in any case.
    private var roomAfterTheAxis: CGFloat {
        guard let last = x.ticks.last else { return 4 }
        return max(CGFloat(last.label.count) * PlotLook.digitWidth / 2 - CGFloat(1 - x.share(of: last.value)) * 150, 4)
    }

    private var horizontal: some AxisContent {
        AxisMarks(position: .bottom, values: x.ticks.map(\.value)) { value in
            AxisTick(length: PlotLook.tickLength, stroke: StrokeStyle(lineWidth: PlotLook.gridWidth))
                .foregroundStyle(PlotRule.base)
            // Centred under its tick; by itself Charts writes it beside its tick and drops the last one. On a narrow plot of long numbers
            // ("12500.25") some give way rather than touch, the last never: it says where the axis ends.
            AxisValueLabel(x.label(at: value.index), anchor: .top,
                           collisionResolution: .greedy(priority: value.index == x.ticks.count - 1 ? 1 : 0, minimumSpacing: 4),
                           verticalSpacing: PlotLook.tickLength + 2)
                .font(PlotLook.numberFont)
                .foregroundStyle(.secondary)
        }
    }

    @AxisContentBuilder private var vertical: some AxisContent {
        AxisMarks(position: .leading, values: y.ticks.map(\.value)) { value in
            AxisGridLine(stroke: StrokeStyle(lineWidth: PlotLook.gridWidth))
                .foregroundStyle(PlotRule.grid)
            // Greedy: on a plot dragged very low, every second number goes rather than all of them touching.
            AxisValueLabel(y.label(at: value.index), anchor: .trailing, collisionResolution: .greedy, horizontalSpacing: 6)
                .font(PlotLook.numberFont)
                .foregroundStyle(.secondary)
        }
        AxisMarks(position: .leading, values: [y.base]) { _ in
            AxisGridLine(stroke: StrokeStyle(lineWidth: PlotLook.baseWidth))
                .foregroundStyle(PlotRule.base)
        }
    }
}

extension PlotAxis {
    fileprivate var scale: ScaleType { isLog ? .log : .linear }
    fileprivate func label(at index: Int) -> String { ticks.indices.contains(index) ? ticks[index].label : "" }
}

// MARK: - The marks

extension ChartContent {
    /// Draws a line, a rule or points in the ink of what they stand for: its colour, its width, its dash.
    public nonisolated func plotInk(_ ink: PlotInk, increasedContrast: Bool = false) -> some ChartContent {
        foregroundStyle(ink).lineStyle(ink.stroke(increasedContrast: increasedContrast))
    }

    /// The soft fill of an `AreaMark` under a measured curve. It fades over the plot's height, not the mark's, so two curves on one plot
    /// fade alike.
    public nonisolated func plotFill(_ ink: PlotInk = .measured) -> some ChartContent {
        foregroundStyle(PlotFill(ink)).alignsMarkStylesWithPlotArea()
    }
}

// MARK: - The key

/// One curve in a plot's key: its name and the line it is drawn with.
public nonisolated struct PlotKeyEntry: Identifiable, Sendable {
    public let name: String
    let style: AnyShapeStyle
    let line: StrokeStyle

    public var id: String { name }

    /// For a curve with a colour of its own (an element's, a phase's).
    public init(_ name: String, style: some ShapeStyle, line: StrokeStyle = PlotInk.measured.stroke()) {
        self.name = name
        self.style = AnyShapeStyle(style)
        self.line = line
    }

    public init(_ name: String, ink: PlotInk) {
        self.init(name, style: ink, line: ink.stroke())
    }
}

/// The names of a plot's curves, each after a short piece of its line: on one row, on two or three where the plot is narrow.
public struct PlotKey: View {
    private let entries: [PlotKeyEntry]

    public init(_ entries: [PlotKeyEntry]) {
        self.entries = entries
    }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            rows(of: entries.count)
            rows(of: (entries.count + 1) / 2)
            rows(of: (entries.count + 2) / 3)
        }
        .font(PlotLook.numberFont)
        .foregroundStyle(.secondary)
    }

    private func rows(of length: Int) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            ForEach(Array(stride(from: 0, to: entries.count, by: max(length, 1))), id: \.self) { start in
                HStack(spacing: 10) {
                    ForEach(entries[start ..< min(start + length, entries.count)]) { entry in
                        HStack(spacing: 4) {
                            PlotKeyLine().stroke(entry.style, style: entry.line).frame(width: 14, height: PlotLook.rowHeight)
                            Text(entry.name).lineLimit(1).fixedSize()
                        }
                    }
                }
            }
        }
    }
}

/// A short piece of a curve, across the middle of its frame.
private nonisolated struct PlotKeyLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}
