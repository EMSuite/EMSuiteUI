// What a wt%, at% or thickness map DRAWS (EMSuiteUI#357). The numbers stay the kit's, pixel by pixel: the readout, the results and the exports
// never read this. A pixel with few counts often has no composition of its own: one element alone was counted, or a net count fell below zero.
// Drawn as 0 %, such pixels made an aluminium matrix darker than precipitates poorer in aluminium, and averaging finished compositions
// afterwards kept the fault. So for the picture the counts come first and the composition second, as Velox's pre-filter does:
//   1. the filter's kernel runs over the net counts;
//   2. a pooled count at or below zero is "not detected": 0 for that element, the others keep theirs (the kit's rule for EELS, SpectroKit#81);
//   3. one element seen alone is 100 %, as exSpy has it, but only on more than `loneCounts` counts, so an empty part of the scan stays dark.
// With the filter off the same rules run on each pixel's own counts.
import Foundation
import SpectroCore
import SpectroEDX
import os

/// The drawn maps of one composition pass, made when first asked for a filter and kept for the last filter asked. Safe from any thread: the
/// tiles of a pass share one computation, so a second tile waits for it instead of making it again.
package nonisolated final class EDXDrawnComposition: Sendable {
    /// No count at all has a 95 % upper limit of 3 (Poisson). On more counts than that the element seen is the larger part of the pixel.
    package static let loneCounts = 3.0
    /// The kit's (and exSpy's) floor for a line in Cliff-Lorimer.
    private static let lineFloor = 0.1

    private let netCounts: [[Double]]
    private let width: Int
    private let height: Int
    private let setup: EDXQuantificationSetup
    private let kept = OSAllocatedUnfairLock<(filter: EDXMapFilter, maps: EDXQuantificationMaps?)?>(initialState: nil)

    /// `netCounts`: the maps the pass quantified, one per element of `setup`, row-major.
    package init(netCounts: [[Double]], width: Int, height: Int, setup: EDXQuantificationSetup) {
        self.netCounts = netCounts; self.width = width; self.height = height; self.setup = setup
    }

    /// The composition of the counts pooled by `filter`; NaN where nothing was detected. nil when the kit refuses the whole pass.
    package func maps(_ filter: EDXMapFilter) -> EDXQuantificationMaps? {
        kept.withLock { kept in
            if let kept, kept.filter == filter { return kept.maps }
            let made = make(filter)
            kept = (filter, made)
            return made
        }
    }

    private func make(_ filter: EDXMapFilter) -> EDXQuantificationMaps? {
        var pooled = netCounts.map { map in filter.apply(map, width: width, height: height).map { $0 < 0 ? 0 : $0 } }
        var setup = setup
        // The dose methods read a pixel's counts against its dose, so they take the mean of the pooled pixels. Cliff-Lorimer reads ratios
        // only: it takes the sum, whose counts the kit's floor and `loneCounts` are meant for.
        if case .cliffLorimer = setup.method {
            setup.singleLine = .exspyHundredPercent
            let pixels = filter.pooledPixels
            for e in pooled.indices { for p in pooled[e].indices { pooled[e][p] *= pixels } }
            for p in 0..<(width * height) {
                var seen = 0, counts = 0.0
                for e in pooled.indices where pooled[e][p] > Self.lineFloor { seen += 1; counts += pooled[e][p] }
                // NaN: the kit gives such a pixel no composition, and it stays out of the display range.
                if seen == 0 || (seen == 1 && counts <= Self.loneCounts) { pooled[0][p] = .nan }
            }
        }
        // Not cancelled half-way: another tile of the same pass is waiting for it.
        return try? EDXQuantification.quantifyMaps(intensityMaps: pooled, rows: height, columns: width, setup: setup, cancelled: { false })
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
        return mode == .massThickness ? maps.massThickness : EDXQuantMaps.values(maps, element: element, mode: mode)
    }
}
