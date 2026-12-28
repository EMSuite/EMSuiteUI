//
//  MisorientationHistogram.swift
//  Role: how the angles between neighbouring orientations are distributed: the share of boundaries in each bin, the low-angle and
//        high-angle parts, and the curve a sample of randomly turned grains would give, to compare with. The angles come from
//        DiffractoKit (`NeighbourMisorientation`, `Misorientations.reduced().angles`, disorientations as orix gives them).
//

import DiffractoOrientation
import Foundation

public nonisolated struct MisorientationHistogram: Sendable, Equatable {
    public struct Bin: Sendable, Equatable, Identifiable {
        /// Degrees.
        public let range: Range<Double>
        public let count: Int
        /// Of all counted boundaries, in percent.
        public let percent: Double
        /// A bin from `highAngleFrom` up.
        public let isHighAngle: Bool

        public var id: Double { range.lowerBound }
    }

    public let bins: [Bin]
    /// The number of angles counted: finite, from `lowest` to 180°.
    public let total: Int
    /// Degrees per bin.
    public let binWidth: Double
    /// Where a boundary starts to be a high-angle one, 15° by custom (Brandon 1966).
    public let highAngleFrom: Double
    /// The share of counted boundaries at or above `highAngleFrom`, in percent; nil without any.
    public let highAnglePercent: Double?
    /// The same bins for randomly turned grains, percent in each; nil where the caller has none.
    public let random: [Double]?

    /// `angles` in degrees, 0 to 180. Angles below `lowest` are left out (within a grain, neighbours differ by the measurement's noise alone).
    /// Bins of 2.5° so that 15° is an edge between two of them.
    /// `random` is a sample of angles between random orientations of the same phase; it is scaled over the same range.
    public init(angles: [Double], binWidth: Double = 2.5, lowest: Double = 0, highAngleFrom: Double = 15, random: [Double]? = nil) {
        let width = binWidth.isFinite && binWidth > 0 ? max(binWidth, 0.05) : 2.5
        let lowest = lowest.isFinite ? max(lowest, 0) : 0
        let counted = angles.filter { $0.isFinite && $0 >= lowest && $0 <= 180 }
        let reference = random?.filter { $0.isFinite && $0 >= lowest && $0 <= 180 }
        // The bins end after the largest angle of either; no pair of crystals differs by more than 180°.
        let largest = min(max(counted.max() ?? 0, reference?.max() ?? 0), 180)
        let first = (lowest / width).rounded(.down)
        let last = max((largest / width).rounded(.down) + 1, first + 1)
        let edges = stride(from: first, through: last, by: 1).map { $0 * width }
        let histogram = AngleHistogram(values: counted, edges: edges)
        let total = histogram.counts.reduce(0, +)
        bins = histogram.counts.enumerated().map { n, count in
            Bin(range: edges[n]..<edges[n + 1], count: count, percent: total > 0 ? 100 * Double(count) / Double(total) : 0,
                isHighAngle: edges[n] >= highAngleFrom - 1e-9)
        }
        self.total = total
        self.binWidth = width
        self.highAngleFrom = highAngleFrom
        highAnglePercent = total > 0 ? 100 * Double(counted.count { $0 >= highAngleFrom }) / Double(total) : nil
        if let reference, !reference.isEmpty {
            let counts = AngleHistogram(values: reference, edges: edges).counts
            let sum = Double(max(counts.reduce(0, +), 1))
            self.random = counts.map { 100 * Double($0) / sum }
        } else {
            self.random = nil
        }
    }

    /// The bin an angle falls in.
    public func bin(at angle: Double) -> Bin? { bins.first { $0.range.contains(angle) } }

    /// "1,200 boundaries".
    public var countText: String { "\(total.formatted()) boundar\(total == 1 ? "y" : "ies")" }

    /// "62 % high-angle (from 15°)".
    public var highAngleText: String? {
        highAnglePercent.map { "\($0.formatted(.number.precision(.fractionLength(0)))) % high-angle (from \(highAngleFrom.formatted())°)" }
    }

    /// The chart in one sentence, for VoiceOver.
    public var spokenSummary: String {
        guard let top = bins.max(by: { $0.percent < $1.percent }), total > 0 else { return "no boundaries" }
        let peak = "most between \(top.range.lowerBound.formatted()) and \(top.range.upperBound.formatted()) degrees"
        return "\(countText), \(peak)" + (highAngleText.map { ", " + $0 } ?? "")
    }
}
