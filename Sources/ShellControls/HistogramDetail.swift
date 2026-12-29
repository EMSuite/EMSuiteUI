//
//  HistogramDetail.swift
//  Role: what a histogram is counted from when it shows a part of its range, and which part that is. A camera's one hot pixel stretches
//        the range a thousandfold: drawn over all of it, the image is a single bar at the left with both handles of the contrast window
//        on top of each other, and nobody can set the contrast by hand. Pure numbers; `HistogramChart` draws them.
//

import Foundation

/// The values of an image in a form that any part of their range is counted from at once, so that the chart can follow the contrast window
/// while the window is moved. The caller makes it beside the image, off the main actor.
public nonisolated struct HistogramDetail: Sendable, Equatable {
    private enum Source: Sendable, Equatable {
        case levels([UInt32])
        case sample([Float])
    }

    private let source: Source

    /// An image of whole numbers: how many values are at each one, from the lowest of the range to the highest. Nothing is lost.
    public init(levels: [UInt32]) { source = .levels(levels) }

    /// Any other image: values in rising order, as fractions of the range. A sample taken evenly over the image is enough to draw.
    public init(sorted fractions: [Float]) { source = .sample(fractions) }

    /// The levels of an image of whole numbers, or the sample of any other image, which has none.
    public init(levels: [UInt32], orSorted fractions: [Float]) {
        self = levels.isEmpty ? HistogramDetail(sorted: fractions) : HistogramDetail(levels: levels)
    }

    /// Whether every value is counted, so that the whole range is drawn from here as well.
    public var isComplete: Bool {
        if case .levels = source { true } else { false }
    }

    /// The values in each of `bins` equal steps over `part` of the range (fractions of it). A whole number's values are spread evenly over
    /// the room between it and the next. Counted at a point, the 256 levels of an 8-bit image fell two into one of 96 bins and three into
    /// the next: a comb, which a microscopist reads as an image whose contrast was stretched before it was saved.
    public func counts(in part: ClosedRange<Float>, bins: Int) -> [Double] {
        guard bins > 0 else { return [] }
        let start = Double(part.lowerBound), step = (Double(part.upperBound) - start) / Double(bins)
        switch source {
        case .levels(let levels):
            let all = Double(levels.count)
            return (0..<bins).map { bin in
                let from = max((start + Double(bin) * step) * all, 0), to = min((start + Double(bin + 1) * step) * all, all)
                guard to > from else { return 0 }
                return (Int(from)..<min(Int(to.rounded(.up)), levels.count)).reduce(0) { sum, level in
                    let shared = min(to, Double(level + 1)) - max(from, Double(level))
                    return sum + Double(levels[level]) * max(shared, 0)
                }
            }
        case .sample(let values):
            /// How many values lie under `edge`, or on it too where the part ends.
            func under(_ edge: Double, closed: Bool) -> Int {
                var low = 0, high = values.count
                while low < high {
                    let middle = (low + high) / 2, value = Double(values[middle])
                    if value < edge || (closed && value == edge) { low = middle + 1 } else { high = middle }
                }
                return low
            }
            let edges = (0...bins).map { edge in
                edge == bins ? under(Double(part.upperBound), closed: true) : under(start + Double(edge) * step, closed: false)
            }
            return (0..<bins).map { Double(edges[$0 + 1] - edges[$0]) }
        }
    }
}

/// Which part of the data's range a histogram shows (fractions of the range).
public nonisolated enum HistogramPart {
    /// All of it: every histogram without a `HistogramDetail`, and one whose contrast window is not a small part of the range.
    public static let whole: ClosedRange<Float> = 0...1

    /// The part for a contrast window from `low` to `high`, where `last` is the part shown before. A window of a quarter of the range or
    /// more is seen well in the whole. Around a smaller one the chart shows the window and half its width on either side, where the values
    /// lie that it could take in. `last` stays as long as the window sits well in it, so that the chart does not move under a handle that
    /// was just let go; a window dragged to the part's end, or to less than an eighth of it, gets a new one.
    public static func around(low: Float, high: Float, last: ClosedRange<Float>? = nil) -> ClosedRange<Float> {
        let low = max(low, 0), high = min(high, 1), width = high - low
        guard width > 0 else { return last ?? whole }
        if let last {
            let room = last.upperBound - last.lowerBound, margin = room / 50
            let isClearBelow = last.lowerBound <= 0 || low >= last.lowerBound + margin
            let isClearAbove = last.upperBound >= 1 || high <= last.upperBound - margin
            if isClearBelow, isClearAbove, width >= room / 8 { return last }
        }
        return width >= 0.25 ? whole : max(low - width / 2, 0)...min(high + width / 2, 1)
    }

    /// Where `fraction` of the range lies on a chart of `part`, from 0 at its left end to 1 at its right.
    public static func place(of fraction: Float, in part: ClosedRange<Float>) -> Float {
        let room = part.upperBound - part.lowerBound
        return room > 0 ? (fraction - part.lowerBound) / room : 0
    }

    /// The fraction of the range that lies at `place` of a chart of `part`.
    public static func fraction(at place: Float, in part: ClosedRange<Float>) -> Float {
        part.lowerBound + min(max(place, 0), 1) * (part.upperBound - part.lowerBound)
    }
}
