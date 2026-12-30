// What a wt%, at% or thickness map DRAWS (EMSuiteUI#357). The numbers stay the kit's, pixel by pixel: the readout, the results and the exported
// tables never read this. A pixel with few counts often has no composition of its own: one element alone was counted, or a net count fell below
// zero. Drawn as 0 %, such pixels made an aluminium matrix darker than precipitates poorer in aluminium, and averaging finished compositions
// afterwards kept the fault. So for the picture the counts come first and the composition second, as with Velox's pre-filter:
//   1. the filter's kernel runs over the net counts;
//   2. a pooled count below zero is "not detected": 0 for that element, the others keep theirs (the kit's rule for EELS, SpectroKit#81);
//   3. an element seen alone is 100 %, as exSpy has it;
//   4. a pixel whose pooled counts of all elements together are not more than `fewCounts` has no composition: empty parts of the scan stay
//      dark. The rule looks at the sum, so it favours no element.
// With the filter off the same rules run on each pixel's own counts.
import Foundation
import ImagoFilters
import SpectroCore
import SpectroEDX
import os

/// The drawn maps of one composition pass, made when first asked for a filter and kept for the last filter asked. Safe from any thread: the
/// tiles of a pass share one computation, so a second tile waits for it instead of making it again.
package nonisolated final class EDXDrawnComposition: Sendable {
    /// Seeing nothing has a 95 % upper limit of 3 counts (Poisson): on no more than that a pixel does not say what it is made of.
    package static let fewCounts = 3.0
    /// The filter's running sums leave round-off of about 1e-14 of the counts beside a specimen.
    private static let roundOff = 1e-6

    /// What the tiles take from the kit's result; its iterations, atoms and refusal texts are not kept.
    package struct Maps: Sendable {
        package var weightPercent: [[Double]]
        package var atomicPercent: [[Double]]
        package var massThickness: [Double]?
    }

    private let netCounts: [[Double]]
    private let width: Int
    private let height: Int
    private let setup: EDXQuantificationSetup
    private let kept = OSAllocatedUnfairLock<(filter: EDXMapFilter, maps: Maps?)?>(initialState: nil)

    /// `netCounts`: the maps the pass quantified, one per element of `setup`, row-major.
    package init(netCounts: [[Double]], width: Int, height: Int, setup: EDXQuantificationSetup) {
        self.netCounts = netCounts; self.width = width; self.height = height; self.setup = setup
    }

    /// The composition of the counts pooled by `filter`; NaN where there were too few. nil when the kit refuses the whole pass.
    /// `cancelled` is asked between chunks of pixels; a cancelled computation is not kept.
    package func maps(_ filter: EDXMapFilter, cancelled: @Sendable () -> Bool = { false }) -> Maps? {
        kept.withLock { kept in
            if let kept, kept.filter == filter { return kept.maps }
            let made = make(filter, cancelled: cancelled)
            if made == nil, cancelled() { return nil }
            kept = (filter, made)
            return made
        }
    }

    private func make(_ filter: EDXMapFilter, cancelled: @Sendable () -> Bool) -> Maps? {
        var pooled = netCounts.map { map in filter.apply(map, width: width, height: height).map { $0 < 0 ? 0 : $0 } }
        var setup = setup
        // The dose methods read a pixel's counts against its dose, so they take the mean of the pooled pixels. Cliff-Lorimer reads ratios
        // only: it takes the sum, which is what the kit's floor of 0.1 counts for a line is meant for.
        var isRatio = false
        if case .cliffLorimer = setup.method {
            isRatio = true
            setup.singleLine = .exspyHundredPercent
            let pixels = filter.pooledPixels
            for e in pooled.indices { for p in pooled[e].indices { pooled[e][p] *= pixels } }
        }
        guard let result = try? EDXQuantification.quantifyMaps(intensityMaps: pooled, rows: height, columns: width, setup: setup, cancelled: cancelled) else { return nil }
        var maps = Maps(weightPercent: result.weightPercent, atomicPercent: result.atomicPercent, massThickness: result.massThickness)
        let counts = pooledTotal(filter)
        for p in counts.indices where !(counts[p] > Self.fewCounts + Self.roundOff) {
            for e in maps.weightPercent.indices { maps.weightPercent[e][p] = .nan; maps.atomicPercent[e][p] = .nan }
            // With a dose the thickness of an almost empty pixel is a small number, and right; Cliff-Lorimer's comes from the composition.
            if isRatio { maps.massThickness?[p] = .nan }
        }
        return maps
    }

    /// The net counts of all elements in the 3 × 3 pixels around each pixel (in the pixel itself with the filter off), none from beyond the
    /// edge, where `EDXMapFilter.apply` mirrors the map. The Gaussian takes the same nine: its weighted sum is no number of counts, and its
    /// tails would draw a bright specimen several pixels too large.
    private func pooledTotal(_ filter: EDXMapFilter) -> [Double] {
        var total = [Double](repeating: 0, count: width * height)
        for map in netCounts { for p in total.indices where map[p].isFinite { total[p] += map[p] } }
        guard filter.isOn, let mean = try? SeparableFilters.uniformFilter(total, rows: height, columns: width, size: (row: 3, column: 3), mode: .constant) else { return total }
        return mean.map { $0 * 9 }
    }
}

/// Which of a pass's drawn maps a tile shows.
package nonisolated struct EDXTileDrawing: Sendable {
    package let composition: EDXDrawnComposition
    package let element: Int
    package let mode: EDXMapMode

    package init(composition: EDXDrawnComposition, element: Int, mode: EDXMapMode) {
        self.composition = composition; self.element = element; self.mode = mode
    }

    package func values(_ filter: EDXMapFilter) -> [Double]? {
        guard let maps = composition.maps(filter) else { return nil }
        switch mode {
        case .net: return nil
        case .weight: return maps.weightPercent[element]
        case .atomic: return maps.atomicPercent[element]
        case .massThickness: return maps.massThickness
        }
    }

    /// What a figure says under the picture: how the counts were pooled and how many pixels still have no composition.
    package func note(_ filter: EDXMapFilter) -> String? {
        guard let values = values(filter) else { return nil }
        let source = switch filter {
        case .off: "Drawn from each pixel's counts"
        case .mean3x3: "Drawn from the counts of 3 \u{00D7} 3 px"
        case .gaussian1px: "Drawn from counts pooled with a Gaussian of \u{03C3} 1 px"
        }
        let empty = values.count { !$0.isFinite }
        let alone = mode == .massThickness ? "" : ", 100 % where only one element was counted"
        return source + ", negative counts as 0" + alone + (empty > 0 ? "; \(empty) of \(values.count) pixels without a composition \(empty == 1 ? "is" : "are") black" : "")
    }
}
