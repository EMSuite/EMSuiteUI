//
//  DensityField.swift
//  Role: the density of poles or crystal directions over a figure, in multiples of a random distribution, ready to draw and to read.
//
//  THE SMOOTHING IS ON THE SPHERE, as in MTEX, not in orix's bins. Each direction is spread by the von Mises-Fisher kernel, the normal
//  distribution of the sphere, with 1/sigma^2 as its concentration, at both ends of its axis and at every place the Laue group takes it to.
//  Its mean over the sphere is known, so a sample without texture reads 1 everywhere, the borders of a sector included.
//
//  orix 0.15.0, and DiffractoKit's port of it, smooth over bins of azimuth and of the cosine of the tilt. Near the middle those are slivers
//  up to 8.5 degrees long: a cube texture's {100} pole reads 4.7 there and 26 at the rim, 22 at both here; a texture at [103] has its
//  maximum drawn at [001]. Along the curved border of m-3m and m-3 a sample without texture reads 0.5 to 1.25. Where orix's bins are as
//  wide as high, 53 degrees from the middle, both agree (`testTheDensityIsOrixsWhereItsBinsAreSquare`).
//
//  Delete the sum at the DiffractoKit version that has it (DiffractoKit issue 309); this type then only reads the kit's.
//

import DiffractoGeometry
import DiffractoOrientation
import Foundation

public nonisolated struct DensityField: Sendable {
    /// The largest density in the region, the top of the colour scale.
    public private(set) var peak = 0.0
    /// Where it is in the figure's own frame; nil without a density.
    private(set) var peakDirection: SIMD3<Double>?

    /// The density on a square grid of the stereographic plane, row by row from the lower left, two steps beyond the region each way.
    private let samples: [Double]
    private let columns: Int
    private let rows: Int
    private let origin: SIMD2<Double>
    private let step: Double

    /// The smoothing a figure can have, in degrees.
    public static let sigmaRange = 1.0...30.0

    /// - Parameters:
    ///   - directions: The poles in the sample, or the sample direction in the crystals; either end of an axis.
    ///   - symmetry: The Laue group whose copies of every direction count too, for an inverse pole figure; nil for a pole figure, whose
    ///     poles are already the whole family.
    ///   - sigma: The kernel's width in degrees, within `sigmaRange`.
    public init(_ directions: [SIMD3<Double>], symmetry: PointGroup? = nil, in region: SphereRegion, sigma: Double = 5) {
        let width = min(max(sigma, Self.sigmaRange.lowerBound), Self.sigmaRange.upperBound) * .pi / 180
        // A quarter of the kernel in the middle of the figure, an eighth of it at the rim, where the plane is stretched twofold.
        let step = width / 8
        let columns = Int((region.width / step).rounded(.up)) + 5, rows = Int((region.height / step).rounded(.up)) + 5
        let origin = SIMD2(region.x.lowerBound - 2 * step, region.y.lowerBound - 2 * step)
        self.step = step
        self.columns = columns
        self.rows = rows
        self.origin = origin
        samples = Self.sum(Self.gathered(directions, symmetry: symmetry, cell: width / 5), turns: symmetry?.properSubgroup.elements ?? [.identity],
                           width: width, origin: origin, step: step, columns: columns, rows: rows)
        if let strongest = strongest(in: region) { (peak, peakDirection) = strongest }
    }

    // MARK: The sum

    /// Directions gathered in cells of about `cell` radians, each with its count and mean direction, so a large map costs no more than a full
    /// sphere of cells. The cell is a fifth of the kernel: what is lost of the directions' spread inside it is less than 1 % of the density.
    private static func gathered(_ directions: [SIMD3<Double>], symmetry: PointGroup?, cell: Double) -> [(direction: SIMD3<Double>, count: Double)] {
        let rings = max(Int((.pi / 2 / cell).rounded(.up)), 1)
        let ringHeight = Double.pi / 2 / Double(rings)
        let sizes = (0..<rings).map { ring -> Int in
            let round = 2 * Double.pi * sin((Double(ring) + 0.5) * ringHeight)
            return max(Int((round / cell).rounded(.up)), 1)
        }
        var starts = [0]
        for size in sizes { starts.append(starts[starts.count - 1] + size) }
        var sums = [SIMD4<Double>](repeating: .zero, count: starts[rings])
        let finite = directions.filter { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && Vector3.dot($0, $0) > 0 }
        // Copies of one direction fall into one cell when they are first taken to the sector.
        for direction in symmetry?.projectToFundamentalSector(finite) ?? finite {
            let v = Vector3.unit(direction.z < 0 ? -direction : direction)
            let ring = min(Int(acos(min(v.z, 1)) / ringHeight), rings - 1), size = sizes[ring]
            let signed: Double = atan2(v.y, v.x) / (2 * Double.pi), turn = signed < 0 ? signed + 1 : signed
            let place = min(Int(turn * Double(size)), size - 1)
            sums[starts[ring] + place] += SIMD4(v, 1)
        }
        return sums.filter { $0.w > 0 }.map { (Vector3.unit(SIMD3($0.x, $0.y, $0.z)), $0.w) }
    }

    /// The kernel of every cell at every place of the grid. The part of the sphere a kernel reaches is a circle in the stereographic plane,
    /// so only the places in the square round that circle are visited. Beyond four widths lies less than 0.4 % of the kernel, 0.03 % of a narrow one.
    private static func sum(_ cells: [(direction: SIMD3<Double>, count: Double)], turns: [Rotation], width: Double, origin: SIMD2<Double>, step: Double,
                            columns: Int, rows: Int) -> [Double] {
        var out = [Double](repeating: 0, count: columns * rows)
        let total = cells.reduce(0) { $0 + $1.count } * Double(turns.count)
        guard total > 0 else { return out }
        let concentration = 1 / (width * width), reach = min(4 * width, .pi)
        // The kernel over its mean on the sphere, half at each end of the axis.
        let height = concentration / (1 - exp(-2 * concentration)) / total, limit = cos(reach)
        let nodes = (0..<columns * rows).map { k -> SIMD3<Double> in
            let steps = SIMD2(Double(k % columns), Double(k / columns))
            return SphereRegion.anyDirection(at: origin + step * steps)
        }
        // The tilt of the grid's farthest corner: what cannot reach that is left out.
        let across = max(abs(origin.x), abs(origin.x + step * Double(columns))), up = max(abs(origin.y), abs(origin.y + step * Double(rows)))
        let farthest = 2 * atan((across * across + up * up).squareRoot())
        for cell in cells {
            let weight = cell.count * height
            for turn in turns {
                let axis = turn * cell.direction
                for end in [axis, -axis] {
                    let tilt = Vector3.polar(end)
                    if tilt - reach > farthest { continue }
                    var across = 0..<columns, up = 0..<rows
                    if tilt + reach < 0.95 * .pi {
                        let near = tan((tilt - reach) / 2), far = tan((tilt + reach) / 2), ring = (end.x * end.x + end.y * end.y).squareRoot()
                        let way = ring > 0 ? SIMD2(end.x, end.y) / ring : .zero
                        let centre: SIMD2<Double> = (near + far) / 2 * way, middle: SIMD2<Double> = (centre - origin) / step
                        let radius: Double = (far - near) / 2 / step
                        across = across.clamped(to: Int(max(middle.x - radius, 0))..<Int(max(middle.x + radius + 1, 0)) + 1)
                        up = up.clamped(to: Int(max(middle.y - radius, 0))..<Int(max(middle.y + radius + 1, 0)) + 1)
                    }
                    for row in up {
                        for k in row * columns + across.lowerBound..<row * columns + across.upperBound {
                            let cosine = Vector3.dot(nodes[k], end)
                            if cosine > limit { out[k] += weight * exp(concentration * (cosine - 1)) }
                        }
                    }
                }
            }
        }
        return out
    }

    /// The largest density of the region and its place, between the grid's places too.
    private func strongest(in region: SphereRegion) -> (density: Double, direction: SIMD3<Double>)? {
        var best = (density: 0.0, place: SIMD2<Double>.zero)
        for k in samples.indices where samples[k] > best.density {
            let place = origin + step * SIMD2(Double(k % columns), Double(k / columns))
            if region.direction(at: place) != nil { best = (samples[k], place) }
        }
        for place in region.outline {
            let density = value(at: place)
            if density > best.density { best = (density, place) }
        }
        guard best.density > 0 else { return nil }
        var stride = step / 2
        while stride > step / 200 {
            let around = [SIMD2(stride, 0), SIMD2(-stride, 0), SIMD2(0, stride), SIMD2(0, -stride)].map { region.nearestPlace(to: best.place + $0) }
            let next = around.map { (density: value(at: $0), place: $0) }.max { $0.density < $1.density }
            if let next, next.density > best.density { best = next } else { stride /= 2 }
        }
        return (best.density, region.nearestDirection(to: best.place))
    }

    // MARK: Reading it

    /// The density at a direction of the figure, or at the other end of its axis; 0 outside.
    public func value(at direction: SIMD3<Double>) -> Double {
        value(at: SphereRegion.place(of: direction.z < 0 ? -direction : direction))
    }

    /// Between the grid's places by cubic convolution (Catmull-Rom), which passes through them.
    private func value(at place: SIMD2<Double>) -> Double {
        let at = (place - origin) / step
        guard at.x >= 1, at.y >= 1, at.x < Double(columns - 2), at.y < Double(rows - 2) else { return 0 }
        let column = Int(at.x), row = Int(at.y)
        func weights(_ t: Double) -> SIMD4<Double> {
            let before: Double = ((2 - t) * t - 1) * t, here: Double = (3 * t - 5) * t * t + 2
            let next: Double = ((4 - 3 * t) * t + 1) * t, after: Double = (t - 1) * t * t
            return SIMD4(before, here, next, after) / 2
        }
        let across = weights(at.x - Double(column)), up = weights(at.y - Double(row))
        var sum = 0.0
        for j in 0..<4 {
            let k = (row + j - 1) * columns + column - 1
            sum += up[j] * (across * SIMD4(samples[k], samples[k + 1], samples[k + 2], samples[k + 3])).sum()
        }
        return max(sum, 0)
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
