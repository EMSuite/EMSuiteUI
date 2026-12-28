//
//  MisorientationChart.swift
//  Role: the misorientation histogram as a chart: low-angle boundaries light, high-angle ones full, the curve of randomly turned grains
//        over them. A tap, or a drag along the angles, reads a bin.
//

import Charts
import Foundation
import SwiftUI

public struct MisorientationChart: View {
    private let histogram: MisorientationHistogram
    @State private var angle: Double?

    public init(_ histogram: MisorientationHistogram) {
        self.histogram = histogram
    }

    public var body: some View {
        if histogram.total == 0 {
            ContentUnavailableView("No boundaries", systemImage: "chart.bar",
                                   description: Text("Neighbouring points of the map do not differ by more than the smallest angle counted."))
        } else {
            let read = angle.flatMap(histogram.bin(at:))
            VStack(alignment: .leading, spacing: 10) {
                Text(read.map(reading) ?? "\(histogram.total.formatted()) boundaries")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(read == nil ? .secondary : .primary)
                chart(read)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 18) { legend }
                    VStack(alignment: .leading, spacing: 4) { legend }
                }
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
    }

    private func chart(_ read: MisorientationHistogram.Bin?) -> some View {
        let gap = histogram.binWidth * 0.05
        return Chart {
            ForEach(histogram.bins) { bin in
                RectangleMark(xStart: .value("From", bin.range.lowerBound + gap), xEnd: .value("To", bin.range.upperBound - gap),
                              yStart: .value("Boundaries", 0), yEnd: .value("Boundaries", bin.percent))
                    .foregroundStyle(Self.colour(highAngle: bin.isHighAngle))
                    .opacity(read == nil || read == bin ? 1 : 0.4)
            }
            if let random = histogram.random {
                ForEach(Array(zip(histogram.bins, random)), id: \.0.id) { bin, percent in
                    LineMark(x: .value("Angle", (bin.range.lowerBound + bin.range.upperBound) / 2), y: .value("Random", percent))
                        .foregroundStyle(.primary)
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                }
            }
        }
        .chartXScale(domain: histogram.bins[0].range.lowerBound...histogram.bins[histogram.bins.count - 1].range.upperBound)
        .chartXAxis { AxisMarks { _ in AxisTick(); AxisValueLabel() } }
        .chartYAxis { AxisMarks(position: .leading) { _ in AxisGridLine(); AxisValueLabel() } }
        .chartXAxisLabel("Misorientation angle (°)", position: .bottom, alignment: .center)
        .chartYAxisLabel("Boundaries (%)", position: .topLeading)
        .chartXSelection(value: $angle)
        .chartLegend(.hidden)
        .frame(minHeight: 200, idealHeight: 260)
        // One element with a summary: on macOS a Chart drops a label or value set on it (EMSuite/EMSuiteUI#68).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Misorientation angles")
        .accessibilityValue(histogram.spokenSummary)
    }

    @ViewBuilder private var legend: some View {
        if let high = histogram.highAnglePercent {
            LegendEntry("Low-angle \(share(100 - high))") { swatch(highAngle: false) }
            LegendEntry("High-angle, from \(histogram.highAngleFrom.formatted())°, \(share(high))") { swatch(highAngle: true) }
        }
        if histogram.random != nil {
            LegendEntry("Randomly turned grains") { Capsule().fill(.primary).frame(width: 16, height: 2) }
        }
    }

    private func swatch(highAngle: Bool) -> some View {
        RoundedRectangle(cornerRadius: 2).fill(Self.colour(highAngle: highAngle)).frame(width: 12, height: 12)
    }

    private static func colour(highAngle: Bool) -> Color { highAngle ? .blue : .blue.opacity(0.45) }

    private func share(_ percent: Double) -> String { percent.formatted(.number.precision(.fractionLength(0))) + " %" }

    /// "15 to 17.5°: 4.2 %, 126 boundaries, random 3.1 %".
    private func reading(_ bin: MisorientationHistogram.Bin) -> String {
        func percent(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) + " %" }
        var text = "\(bin.range.lowerBound.formatted()) to \(bin.range.upperBound.formatted())°: \(percent(bin.percent)), "
            + "\(bin.count.formatted()) boundar\(bin.count == 1 ? "y" : "ies")"
        if let random = histogram.random, let n = histogram.bins.firstIndex(of: bin) { text += ", random \(percent(random[n]))" }
        return text
    }
}

private struct LegendEntry<Mark: View>: View {
    private let text: String
    private let mark: Mark

    init(_ text: String, @ViewBuilder mark: () -> Mark) {
        self.text = text
        self.mark = mark()
    }

    var body: some View {
        HStack(spacing: 6) {
            mark
            Text(text)
        }
    }
}
