//
//  SphereRegion.swift
//  Role: the part of the sphere an orientation figure draws, in the stereographic projection orix uses (upper hemisphere, x to the
//        right, y up, the rim at radius 1): the whole hemisphere of a pole figure, or the fundamental sector of a Laue group for a
//        colour key and an inverse pole figure. Its outline, its named corners, and the way from a place in the plane to a direction
//        and back. The sectors and the projection are DiffractoKit's; this file only shapes them for drawing.
//

import DiffractoGeometry
import DiffractoOrientation
import Foundation

public nonisolated struct SphereRegion: Sendable, Equatable {
    /// A named place on the figure: a sector's corner, or an axis of a pole figure.
    public struct Corner: Sendable, Equatable {
        public enum Placement: Sendable, Equatable {
            /// Beside the outline, outside the figure.
            case outside
            /// In the middle of the picture, on it.
            case inside
        }

        /// "[101̅0]", "X".
        public var text: String
        /// "1 0 minus 1 0", "X".
        public var spoken: String
        /// Where it is, in the stereographic plane.
        public var place: SIMD2<Double>
        public var placement: Placement = .outside
    }

    /// The closed outline, counter-clockwise, without the first point repeated.
    public let outline: [SIMD2<Double>]
    /// The bounding box of the outline.
    public let x: ClosedRange<Double>
    public let y: ClosedRange<Double>
    public var corners: [Corner]
    /// Unit normals of the great circles that bound it, pointing in.
    let normals: [SIMD3<Double>]
    private let cornerDirections: [SIMD3<Double>]

    public var width: Double { x.upperBound - x.lowerBound }
    public var height: Double { y.upperBound - y.lowerBound }

    /// The direction in the middle of the region.
    public var middle: SIMD3<Double> {
        let sum = cornerDirections.reduce(normals.reduce(.zero, +) * 1e-3, +)
        return Vector3.unit(sum)
    }

    static let projection = StereographicProjection(pole: -1)

    // MARK: The two kinds

    /// The upper hemisphere, for a pole figure, with the sample's axes named where they meet the rim.
    public static func hemisphere(_ axes: SampleAxes = SampleAxes()) -> SphereRegion {
        let steps = 360
        let rim = (0..<steps).map { step -> SIMD2<Double> in
            let angle = 2 * Double.pi * Double(step) / Double(steps)
            return SIMD2(cos(angle), sin(angle))
        }
        return SphereRegion(outline: rim, normals: [Vector3.z], cornerDirections: [], corners: [
            Corner(text: axes.xName, spoken: axes.xName, place: axes.x.place),
            Corner(text: axes.yName, spoken: axes.yName, place: axes.y.place),
        ])
    }

    /// The fundamental sector of `group`'s Laue group, its corners named in orix's crystal frame (x along a, z along c*).
    public static func sector(_ group: PointGroup) -> SphereRegion { sector(CrystalFrame(group)) }

    /// The sector with its corners named in the crystal frame `crystal`. The corners of 2/m with b unique are plane normals: c* is not a
    /// lattice direction there.
    public static func sector(_ crystal: CrystalFrame) -> SphereRegion {
        let laue = crystal.laue
        let sector = laue.fundamentalSector
        let outline = thinned(projection.vectorToXY(sector.edges), keeping: projection.vectorToXY(sector.vertices))
        let lattice = CrystalLattice.defaultLattice(system: laue.system)
        let four = crystal.takesFourIndices

        // Named by the small whole indices of orix's own corner labels (`_get_ipf_axes_labels`: rounded up to index 2).
        func corner(_ v: SIMD3<Double>, plane: Bool, placement: Corner.Placement = .outside) -> Corner {
            let own = crystal.turn * v
            let indices = plane ? MillerText.planeIndices(of: own, lattice: lattice, fourIndices: four, maxIndex: 2)
                : MillerText.indices(of: own, lattice: lattice, fourIndices: four, maxIndex: 2)
            return Corner(text: MillerText.text(indices, plane ? .plane : .direction), spoken: MillerText.spoken(indices),
                          place: StereographicProjection.project(v, pole: -1), placement: placement)
        }
        var corners = sector.vertices.map { corner($0, plane: crystal.isUniqueB) }
        // orix leaves a sector with fewer than three corners half named (2/m) or without a name (-1): the pole in the middle is added.
        if sector.vertices.count == 2 { corners.append(corner(Vector3.z, plane: false)) }
        if sector.vertices.isEmpty {
            corners = [corner(Vector3.x, plane: false), corner(Vector3.z, plane: true, placement: .inside)]
        }
        return SphereRegion(outline: outline, normals: sector.normals.map(Vector3.unit), cornerDirections: sector.vertices, corners: corners)
    }

    private init(outline: [SIMD2<Double>], normals: [SIMD3<Double>], cornerDirections: [SIMD3<Double>], corners: [Corner]) {
        self.outline = outline
        self.normals = normals
        self.cornerDirections = cornerDirections
        self.corners = corners
        let xs = outline.map(\.x), ys = outline.map(\.y)
        x = (xs.min() ?? -1)...(xs.max() ?? 1)
        y = (ys.min() ?? -1)...(ys.max() ?? 1)
    }

    /// The outline without the points no eye can tell apart: the kit gives a thousand for each great circle.
    private static func thinned(_ points: [SIMD2<Double>], keeping corners: [SIMD2<Double>]) -> [SIMD2<Double>] {
        func distance(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { ((a - b) * (a - b)).sum().squareRoot() }
        func isCorner(_ p: SIMD2<Double>) -> Bool { corners.contains { distance($0, p) < 1e-9 } }
        var kept: [SIMD2<Double>] = []
        for point in points {
            guard let last = kept.last else { kept.append(point); continue }
            let gap = distance(last, point)
            if isCorner(point) {
                // A corner takes the place of a point just before it, so it stays sharp.
                if gap < 0.004, !isCorner(last) { kept.removeLast() }
                if kept.last.map({ distance($0, point) > 1e-9 }) ?? true { kept.append(point) }
            } else if gap >= 0.01 {
                kept.append(point)
            }
        }
        // The last points may have come round to the first.
        while kept.count > 3, distance(kept[0], kept[kept.count - 1]) < 0.004 {
            if isCorner(kept[kept.count - 1]) { kept.removeFirst() } else { kept.removeLast() }
        }
        return kept
    }

    // MARK: Plane and sphere

    /// The unit direction at a place of the plane; nil outside the region.
    public func direction(at place: SIMD2<Double>) -> SIMD3<Double>? {
        let v = Self.projection.xyToVector(place)
        return contains(v) ? v : nil
    }

    /// Whether a unit direction lies in the region or on its edge.
    func contains(_ direction: SIMD3<Double>) -> Bool { normals.allSatisfy { Vector3.dot($0, direction) > -1e-9 } }

    /// A direction that the crystal's symmetry has brought into the region, on the edge where it stopped just short of it: the kit's search ends up
    /// to 0.1 degrees outside for one direction in a thousand of m-3. Nil where it is not in the region at all: orix gives 312, 211 and m11
    /// the sector of a group with other axes, and a mark there would stand at a wrong place.
    func settled(_ folded: SIMD3<Double>) -> SIMD3<Double>? {
        if contains(folded) { return folded }
        let near = nearestDirection(to: Self.place(of: folded))
        return Vector3.angle(near, folded) < 0.01 ? near : nil
    }

    /// The unit direction at any place of the plane; beyond the circle it is on the lower hemisphere.
    static func anyDirection(at place: SIMD2<Double>) -> SIMD3<Double> { projection.xyToVector(place) }

    /// The direction at a place, or the nearest one inside for a place beyond the edge: what the pixels along the edge are coloured by,
    /// so a smooth edge never blends in a colour that is not the figure's.
    func nearestDirection(to place: SIMD2<Double>) -> SIMD3<Double> {
        var v = Self.projection.xyToVector(place)
        for _ in 0..<4 {
            var inside = true
            for n in normals where Vector3.dot(n, v) < 0 {
                v = Vector3.unit(v - Vector3.dot(n, v) * n)
                inside = false
            }
            if inside { return v }
        }
        if contains(v) { return v }
        return cornerDirections.max { Vector3.dot($0, v) < Vector3.dot($1, v) } ?? v
    }

    /// The nearest place inside the region, for a probe dragged beyond the edge.
    public func nearestPlace(to place: SIMD2<Double>) -> SIMD2<Double> {
        StereographicProjection.project(nearestDirection(to: place), pole: -1)
    }

    /// Where a direction of the upper hemisphere lies in the plane.
    public static func place(of direction: SIMD3<Double>) -> SIMD2<Double> {
        StereographicProjection.project(direction, pole: -1)
    }

    /// Degrees on the sphere between two places of the plane, also beyond the edge.
    func angle(from: SIMD2<Double>, to: SIMD2<Double>) -> Double {
        Vector3.angle(Self.anyDirection(at: from), Self.anyDirection(at: to)) * 180 / .pi
    }

    /// The parts of a line inside the region, each cut where it crosses the edge.
    public func clipped(_ line: [SIMD2<Double>]) -> [[SIMD2<Double>]] {
        var parts: [[SIMD2<Double>]] = [], part: [SIMD2<Double>] = []
        // A long straight piece may enter and leave between its ends, so it is walked in small steps.
        var fine: [SIMD2<Double>] = line.first.map { [$0] } ?? []
        for (a, b) in zip(line, line.dropFirst()) {
            let way = b - a, length = (way * way).sum().squareRoot(), steps = max(1, Int((length / 0.02).rounded(.up)))
            for step in 1...steps { fine.append(a + way * (Double(step) / Double(steps))) }
        }
        var previous: (place: SIMD2<Double>, inside: Bool)?
        for place in fine {
            let inside = direction(at: place) != nil
            if let previous, previous.inside != inside {
                let edge = edge(from: previous.inside ? previous.place : place, to: previous.inside ? place : previous.place)
                if inside { part = [edge] } else { part.append(edge) }
            }
            if inside {
                part.append(place)
            } else if !part.isEmpty {
                if part.count > 1 { parts.append(part) }
                part = []
            }
            previous = (place, inside)
        }
        if part.count > 1 { parts.append(part) }
        return parts
    }

    /// Where the way from a place inside to one outside crosses the edge.
    private func edge(from inside: SIMD2<Double>, to outside: SIMD2<Double>) -> SIMD2<Double> {
        var a = inside, b = outside
        for _ in 0..<30 {
            let middle = (a + b) / 2
            if direction(at: middle) == nil { b = middle } else { a = middle }
        }
        return a
    }

    /// The circles of constant tilt from the centre and the lines of constant azimuth, every `tilt` and `azimuth` degrees, each a
    /// polyline to be clipped to the outline.
    public func grid(tilt: Double, azimuth: Double) -> [[SIMD2<Double>]] {
        guard tilt > 0, azimuth > 0 else { return [] }
        let circles = stride(from: tilt, to: 89.9, by: tilt).map { degrees -> [SIMD2<Double>] in
            let radius = tan(degrees * .pi / 360)
            return (0...120).map { step in
                let angle = 2 * Double.pi * Double(step) / 120
                return SIMD2(radius * cos(angle), radius * sin(angle))
            }
        }
        let lines = stride(from: 0, to: 179.9, by: azimuth).map { degrees -> [SIMD2<Double>] in
            let angle = degrees * .pi / 180
            return [SIMD2(-cos(angle), -sin(angle)), SIMD2(cos(angle), sin(angle))]
        }
        return circles + lines
    }
}
