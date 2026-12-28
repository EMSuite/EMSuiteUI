//
//  DensityField.swift
//  Role: a pole density made drawable. DiffractoKit counts poles in orix's bins (equal steps of azimuth and of the cosine of the
//        tilt), which seen from above are long thin wedges round the centre. This reads the density between the bin centres, so the
//        picture is smooth where the numbers are, and equals the kit's number at every bin centre.
//
//  AN INVERSE POLE FIGURE'S BORDER. orix folds the directions into the sector, counts and smooths them there, and folds what the
//  smoothing carried across the border back in, bin by bin. In m-3m and m-3 the bins folded back over the curved border do not fall
//  one to one: a sample with NO texture reads 0.5 to 1.25 along it instead of 1. Each bin is therefore divided by what a sample
//  without texture gives in the same steps: 1 inside the sector, where the figure stays orix's, and within 4 % of it along the
//  straight borders of the other nine groups. Pole figures are not folded and are drawn as they are.
//

import DiffractoGeometry
import DiffractoOrientation
import Foundation

public nonisolated struct DensityField: Sendable {
    /// The largest density of a bin, the top of the colour scale.
    public let peak: Double
    /// The middle of that bin, or the middle of the figure for a bin of the innermost ring; nil without a density.
    public let peakDirection: SIMD3<Double>?
    /// How far that bin reaches from there, in radians.
    let peakReach: Double
    /// Whether much of the density lies within 15° of the middle. The kit smooths in steps of azimuth, as orix does, and there a step is
    /// much less than a degree on the sphere: a pole of 5° spread reads 4.7 in the middle and 26 at the rim, 22 at both if smoothed on
    /// the sphere.
    let isThinnedInTheMiddle: Bool
    private let grid: EqualAreaGrid
    /// Azimuth-major, as the kit's: the density, and what a sample without texture gives the bin (1 everywhere in a pole figure).
    private let density: [Double]
    private let flat: [Double]
    /// The two in the middle of the figure, over the whole innermost ring.
    private let centre: (density: Double, flat: Double)

    /// A bin that a sample without texture fills less than this is a sliver outside the sector; it does not set the scale.
    private static let sliver = 0.25

    /// `sigma` is the smoothing `map` was made with, in degrees.
    public init(_ map: PoleDensityMap, sigma: Double) {
        grid = map.grid
        density = map.values.map { $0.isFinite ? $0 : 0 }
        if let symmetry = map.symmetry {
            flat = PoleDensityFunction.density(counts: Self.shares(of: symmetry, resolution: map.grid.resolution / 2, hemisphere: map.grid.hemisphere),
                                               resolution: map.grid.resolution, sigma: sigma, hemisphere: map.grid.hemisphere, symmetry: symmetry).values
        } else {
            flat = [Double](repeating: 1, count: map.values.count)
        }
        var peak = 0.0, strongest: Int?
        for k in density.indices where !map.mask[k] && flat[k] > Self.sliver && density[k] / flat[k] > peak {
            peak = density[k] / flat[k]
            strongest = k
        }
        self.peak = peak
        if let strongest {
            let i = strongest / grid.polarBins, j = strongest % grid.polarBins
            let azimuth = (grid.azimuthEdges[i] + grid.azimuthEdges[i + 1]) / 2, polar = (grid.polarEdges[j] + grid.polarEdges[j + 1]) / 2
            let direction = j == 0 ? Vector3.z : Vector3.fromPolar(azimuth: azimuth, polar: polar)
            peakDirection = direction
            peakReach = Vector3.angle(direction, Vector3.fromPolar(azimuth: grid.azimuthEdges[i], polar: grid.polarEdges[j + 1]))
        } else {
            peakDirection = nil
            peakReach = 0
        }
        var thinned = false
        for k in density.indices where !map.mask[k] && flat[k] > Self.sliver && density[k] / flat[k] > 2 {
            if grid.polarEdges[k % grid.polarBins] < 15 * .pi / 180 { thinned = true }
        }
        isThinnedInTheMiddle = thinned
        var middle = (density: 0.0, flat: 0.0)
        for i in 0..<grid.azimuthBins {
            middle.density += density[i * grid.polarBins]
            middle.flat += flat[i * grid.polarBins]
        }
        centre = (middle.density / Double(grid.azimuthBins), middle.flat / Double(grid.azimuthBins))
    }

    /// How much of each bin lies in the sector, 0 to 1: what an even sample counts there.
    private static func shares(of symmetry: PointGroup, resolution: Double, hemisphere: EqualAreaGrid.Hemisphere) -> [Double] {
        let grid = EqualAreaGrid(resolution: resolution, hemisphere: hemisphere), normals = symmetry.fundamentalSector.normals
        let first = cos(grid.polarEdges[0]), step = (cos(grid.polarEdges[grid.polarBins]) - first) / Double(grid.polarBins)
        // Azimuth and cosine of the tilt in bins: equal steps of both are equal areas.
        func inside(_ i: Double, _ j: Double) -> Bool {
            let azimuth = i / Double(grid.azimuthBins) * 2 * .pi, z = first + j * step, ring = max(1 - z * z, 0).squareRoot()
            let v = SIMD3(ring * cos(azimuth), ring * sin(azimuth), z)
            return normals.allSatisfy { Vector3.dot($0, v) >= 0 }
        }
        let columns = grid.polarBins + 1
        let nodes = (0...grid.azimuthBins).flatMap { i in (0..<columns).map { inside(Double(i), Double($0)) } }
        var out = [Double](repeating: 0, count: grid.binCount)
        for i in 0..<grid.azimuthBins {
            for j in 0..<grid.polarBins {
                let corners = [nodes[i * columns + j], nodes[i * columns + j + 1], nodes[(i + 1) * columns + j], nodes[(i + 1) * columns + j + 1]]
                if corners.allSatisfy(\.self) {
                    out[i * grid.polarBins + j] = 1
                } else if corners.contains(true) || inside(Double(i) + 0.5, Double(j) + 0.5) {
                    let parts = 8
                    let hits = (0..<parts * parts).count {
                        inside(Double(i) + (Double($0 % parts) + 0.5) / Double(parts), Double(j) + (Double($0 / parts) + 0.5) / Double(parts))
                    }
                    out[i * grid.polarBins + j] = Double(hits) / Double(parts * parts)
                }
            }
        }
        return out
    }

    /// The density at a direction of the figure, in multiples of a random distribution; 0 where nothing was counted.
    public func value(at direction: SIMD3<Double>) -> Double {
        let (azimuth, polar) = EqualAreaGrid.angles(direction)
        guard azimuth.isFinite, polar.isFinite else { return 0 }
        let columns = grid.polarBins, rows = grid.azimuthBins
        // The place among the bin centres: across in azimuth, outwards in the cosine of the tilt.
        let across = azimuth / (2 * .pi) * Double(rows) - 0.5
        let out = (1 - abs(cos(polar))) * Double(columns) - 0.5
        let left = Int(across.rounded(.down)), weight = across - Double(left)
        let i0 = (left % rows + rows) % rows, i1 = (i0 + 1) % rows

        func ring(_ j: Int) -> (density: Double, flat: Double) {
            let a = i0 * columns + j, b = i1 * columns + j
            return (density[a] * (1 - weight) + density[b] * weight, flat[a] * (1 - weight) + flat[b] * weight)
        }
        let inner: (density: Double, flat: Double), outer: (density: Double, flat: Double), share: Double
        if out < 0 {
            // Inside the innermost ring every azimuth runs together: from the ring to its mean, along the tilt.
            inner = centre
            outer = ring(0)
            share = min(acos(min(abs(cos(polar)), 1)) / acos(1 - 0.5 / Double(columns)), 1)
        } else {
            let j = min(Int(out), columns - 1)
            inner = ring(j)
            outer = ring(min(j + 1, columns - 1))
            share = min(out - Double(j), 1)
        }
        let below = inner.flat * (1 - share) + outer.flat * share
        guard below > 1e-9 else { return 0 }
        return (inner.density * (1 - share) + outer.density * share) / below
    }

    // MARK: Contours

    /// The densities to draw lines at, in multiples of random: 1 (no texture) and upwards, few enough to count.
    public static func levels(peak: Double) -> [Double] {
        guard peak.isFinite, peak > 1 else { return [] }
        let all: [Double] = if peak <= 3 { [1, 1.5, 2, 2.5] } else if peak <= 6 { [1, 2, 3, 4, 5] }
            else { Array(sequence(first: 1.0) { $0 * 2 }.prefix { $0 < peak }) }
        return all.filter { $0 < peak * 0.98 }
    }

    /// Whether a line at `level` is drawn dark: on the bright end of the colours, whichever colours they are.
    static func inkIsDark(at level: Double, top: Double, lut: [UInt8]) -> Bool {
        let last = lut.count / 4 - 1
        guard last > 0, top > 0 else { return false }
        let k = 4 * Int(min(max(level / top, 0), 1) * Double(last))
        return 0.2126 * Double(lut[k]) + 0.7152 * Double(lut[k + 1]) + 0.0722 * Double(lut[k + 2]) > 115
    }

    /// The line of equal density `level` in the stereographic plane, as polylines (closed ones end where they start). Drawn over the
    /// region's bounding box; the caller cuts it at the outline.
    public func contours(_ levels: [Double], in region: SphereRegion, cells: Int = 160) -> [[[SIMD2<Double>]]] {
        let step = max(region.width, region.height) / Double(max(cells, 8))
        let columns = Int((region.width / step).rounded(.up)) + 1, rows = Int((region.height / step).rounded(.up)) + 1
        var samples = [Double](repeating: 0, count: columns * rows)
        for row in 0..<rows {
            for column in 0..<columns {
                let place = SIMD2(region.x.lowerBound + Double(column) * step, region.y.lowerBound + Double(row) * step)
                samples[row * columns + column] = value(at: region.nearestDirection(to: place))
            }
        }
        return levels.map { level in
            ContourLines.trace(samples, columns: columns, rows: rows, level: level).map { line in
                line.map { SIMD2(region.x.lowerBound + $0.x * step, region.y.lowerBound + $0.y * step) }
            }
        }
    }
}
