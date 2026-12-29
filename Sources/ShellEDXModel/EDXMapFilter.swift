// The display filter of the quantified maps (wt%, at%, thickness), the kernel mac4DSTEM's Filter row offers: a 3 × 3 average (the default) or a
// Gaussian of σ 1 px, from ImagoKit's `SeparableFilters`. It is applied for the picture a tile DRAWS, never to the numbers: the status-line readout, the
// exports and the results use the raw values. It pools the net counts, and the composition is made from those (`EDXDrawnComposition`). A missing value
// (NaN) is skipped by the kernel (the average of its finite neighbours is taken, normalised by the finite weights) and stays NaN itself, drawn as the
// scale's bottom. The colour scale of a filtered map is a display range, the 1st to the 99th percentile of the drawn map. A net map, which is never
// filtered, has one too: 0 to its brightest structure (`netRange`).
import Foundation
import ImagoFilters
import os

package nonisolated enum EDXMapFilter: String, CaseIterable, Identifiable, Sendable {
    case off, mean3x3, gaussian1px

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .off: "Off"
        case .mean3x3: "3 × 3 average"
        case .gaussian1px: "Gaussian σ 1 px"
        }
    }

    /// The kernel as a tile's tag names it.
    package var isOn: Bool { self != .off }

    /// How many pixels' counts the kernel's weighted mean stands for: one over the sum of its squared weights (4πσ² for the Gaussian).
    var pooledPixels: Double {
        switch self {
        case .off: 1
        case .mean3x3: 9
        case .gaussian1px: 4 * .pi
        }
    }

    /// `values` (row-major, `width` × `height`) through the kernel; unchanged when off or when the shape is wrong.
    package func apply(_ values: [Double], width: Int, height: Int) -> [Double] {
        guard isOn, width > 0, height > 0, values.count == width * height else { return values }
        let data = values.map { $0.isFinite ? $0 : 0 }, mask = values.map { $0.isFinite ? 1.0 : 0.0 }
        func smooth(_ a: [Double]) -> [Double]? {
            switch self {
            case .off: a
            case .mean3x3: try? SeparableFilters.uniformFilter(a, rows: height, columns: width, size: (row: 3, column: 3))
            case .gaussian1px: try? SeparableFilters.gaussianFilter(a, rows: height, columns: width, sigma: (row: 1, column: 1))
            }
        }
        guard let num = smooth(data), let den = smooth(mask) else { return values }
        return values.indices.map { values[$0].isFinite && den[$0] > 1e-12 ? num[$0] / den[$0] : .nan }
    }

    /// The `low` to `high` percentiles (fractions, linear between ranks as NumPy does) of the finite values; nil when there are none or no span.
    package static func displayRange(of values: [Double], low: Double = 0.01, high: Double = 0.99) -> ClosedRange<Double>? {
        let sorted = values.filter(\.isFinite).sorted()
        guard let first = sorted.first, let last = sorted.last, last > first else { return nil }
        func percentile(_ q: Double) -> Double {
            let position = q * Double(sorted.count - 1), i = Int(position.rounded(.down)), j = min(i + 1, sorted.count - 1)
            return sorted[i] + (sorted[j] - sorted[i]) * (position - Double(i))
        }
        let lo = percentile(low), hi = percentile(high)
        return hi > lo ? lo...hi : first...last
    }

    /// What a net map is drawn over: 0 to its brightest structure. Over the whole range one hot pixel left a weak element black, and a percentile
    /// alone would cut a small particle or a thin line. So at most 0.2 % of the pixels lie above the top, and it is never below the largest count
    /// that a neighbour reaches too: two pixels are a structure, one is not. A map of fewer than 500 pixels keeps its largest value, since one of
    /// its pixels can be a whole particle. nil where nothing but single pixels is above 0.
    package static func netRange(of values: [Double], width: Int, height: Int) -> ClosedRange<Double>? {
        let sorted = values.filter(\.isFinite).sorted()
        guard !sorted.isEmpty, width > 0, values.count == width * height else { return nil }
        var top = max(sorted[sorted.count - 1 - sorted.count / 500], 0)
        for index in values.indices where values[index] > top {
            let (y, x) = index.quotientAndRemainder(dividingBy: width)
            for row in max(y - 1, 0)...min(y + 1, height - 1) {
                for column in max(x - 1, 0)...min(x + 1, width - 1) where row != y || column != x {
                    let beside = values[row * width + column]
                    if beside > top, beside.isFinite { top = min(beside, values[index]) }
                }
            }
        }
        return top > 0 ? 0...top : nil
    }
}

/// The values each map tile draws and their display range, made once per tile picture (MacEMUI#158).
/// A tile's picture is made again on every contrast or gamma tick, and the filter and the percentile sort ran again each time (twice a
/// map for a colour mix) though neither depends on the window. Kept by the session, one entry per map symbol: a newer version or another
/// filter replaces it, so what is held is at most one filtered copy of each shown map (a composition tile's shares the storage of its pass,
/// `EDXDrawnComposition`, a net map's that of its tile). Safe from any thread (the pictures are made off the main actor); the work runs outside this lock.
package nonisolated final class EDXFilteredMaps: Sendable {
    package struct Result: Sendable, Equatable {
        /// The values the tile draws: a composition from the pooled counts, else the values through the filter.
        package var values: [Double]
        /// What the drawn values are shown over: the 1st to 99th percentile with the filter on, a net map's `netRange`; nil for a composition with the
        /// filter off (its whole range) or with no span.
        package var displayRange: ClosedRange<Double>?

        package init(values: [Double], displayRange: ClosedRange<Double>?) { self.values = values; self.displayRange = displayRange }
    }

    private struct Entry: Sendable {
        var version: Int
        var filter: EDXMapFilter
        var count: Int
        var result: Result
    }

    private let entries = OSAllocatedUnfairLock(initialState: [String: Entry]())
    private let computed = OSAllocatedUnfairLock(initialState: 0)
    private let asked = OSAllocatedUnfairLock(initialState: EDXMapFilter.mean3x3)

    /// The filter a composition tile was last drawn with: the next pass makes its pictures ready for it. The room's default until then.
    package var lastFilter: EDXMapFilter { asked.withLock { $0 } }

    package init() {}

    /// How many times a result was made rather than found (tests).
    package var computeCount: Int { computed.withLock { $0 } }

    /// What a tile draws, made afresh. `drawing`: a composition tile's, whose picture comes from the counts and not from `values`.
    package static func make(filter: EDXMapFilter, values: [Double], width: Int, height: Int, drawing: EDXTileDrawing? = nil) -> Result {
        let drawn = drawing?.values(filter) ?? filter.apply(values, width: width, height: height)
        if filter.isOn { return Result(values: drawn, displayRange: EDXMapFilter.displayRange(of: drawn)) }
        return Result(values: drawn, displayRange: drawing == nil ? EDXMapFilter.netRange(of: drawn, width: width, height: height) : nil)
    }

    /// The drawn values and window of map `symbol` at `version`, made only when this symbol, version and filter were not asked before.
    /// A composition with the filter off is not kept here: there is no window to find, and it keeps its own maps.
    package func result(symbol: String, version: Int, filter: EDXMapFilter, values: [Double], width: Int, height: Int,
                        drawing: EDXTileDrawing? = nil) -> Result {
        if drawing != nil { asked.withLock { $0 = filter } }
        guard filter.isOn || drawing == nil else { return Self.make(filter: filter, values: values, width: width, height: height, drawing: drawing) }
        if let hit = entries.withLock({ entries -> Result? in
            guard let e = entries[symbol], e.version == version, e.filter == filter, e.count == values.count else { return nil }
            return e.result
        }) { return hit }
        let result = Self.make(filter: filter, values: values, width: width, height: height, drawing: drawing)
        computed.withLock { $0 += 1 }
        entries.withLock { $0[symbol] = Entry(version: version, filter: filter, count: values.count, result: result) }
        return result
    }
}
