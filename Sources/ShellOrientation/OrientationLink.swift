//
//  OrientationLink.swift
//  Role: a figure and the map it was made from, linked: which map points have a pole inside a ring on the figure, where the poles of one
//        map point lie, and the ring itself, a circle on the sphere.
//
//  Both ends of a plane normal are the same pole, so a ring near the rim of a pole figure leaves on one side and comes in on the other. In
//  an inverse pole figure every symmetric copy of a direction counts. What is drawn is the limit of what is found: a copy's circle shows only
//  where it lies outside the others, so no line runs through found points.
//

import CoreGraphics
import DiffractoGeometry
import DiffractoOrientation
import Foundation

/// What a probe on one of several figures points at.
public nonisolated struct OrientationProbe: Sendable, Equatable {
    /// `OrientationFigure.id`.
    public var figure: OrientationFigure.ID
    /// A direction of the sample on a pole figure, of the crystal on an inverse one, as `OrientationFigure.direction(at:)` gives it.
    public var direction: SIMD3<Double>

    public init(figure: OrientationFigure.ID, direction: SIMD3<Double>) {
        self.figure = figure
        self.direction = direction
    }
}

nonisolated extension OrientationFigure {
    /// The radius a ring can have, in degrees.
    public static let ringRange = 1.0...45.0

    static func ringRadius(_ degrees: Double) -> Double {
        degrees.isNaN ? ringRange.lowerBound : min(max(degrees, ringRange.lowerBound), ringRange.upperBound)
    }

    // MARK: Plane and direction

    /// The unit direction at a place of the figure, in the sample's frame on a pole figure and in the frame of the map's crystal on an
    /// inverse one; nil outside.
    public func direction(at place: SIMD2<Double>) -> SIMD3<Double>? {
        region.direction(at: place).map { frame.inverse * $0 }
    }

    /// Where a direction lies: its other end where that is the one shown, on an inverse pole figure its copy in the sector.
    public func place(of direction: SIMD3<Double>) -> SIMD2<Double>? {
        guard Vector3.dot(direction, direction).isFinite, Vector3.dot(direction, direction) > 0 else { return nil }
        return SphereRegion.place(of: shown(frame * Vector3.unit(direction)))
    }

    /// The end or copy of a direction of the figure's frame that lies in the region. One on the edge stays where it is: its copy may lie on
    /// the far side.
    private func shown(_ direction: SIMD3<Double>) -> SIMD3<Double> {
        if region.contains(direction) { return direction }
        if kind == .pole { return -direction }
        // The kit's search ends up to 0.1 degrees outside for one direction in a thousand of m-3.
        let copy = crystal.laue.projectToFundamentalSector([direction])[0]
        return region.nearestDirection(to: SphereRegion.place(of: copy))
    }

    /// The same axis everywhere the figure's symmetry puts it, both ends, in the figure's frame.
    private func copies(of direction: SIMD3<Double>) -> [SIMD3<Double>] {
        guard kind == .inversePole else { return [direction, -direction] }
        return crystal.laue.elements.reduce(into: []) { kept, element in
            let copy = element * direction
            if !kept.contains(where: { Vector3.dot($0, copy) > 1 - 1e-12 }) { kept.append(copy) }
        }
    }

    // MARK: Map points

    /// The strongest place of a density, as `direction(at:)` gives directions; nil without a density.
    public var strongestDirection: SIMD3<Double>? { density?.peakDirection.map { frame.inverse * $0 } }

    /// The map points with a pole within `radius` degrees (`ringRange`; what lies beyond is taken as its end, as the ring is drawn) of `direction`, by
    /// their place in the orientations the figure was made from, in order. A point without an orientation
    /// has none. About 10 ms for a map of 512 x 512 points, so call it off the main actor.
    public func mapPoints(within radius: Double, of direction: SIMD3<Double>) -> [Int] {
        guard Vector3.dot(direction, direction).isFinite, Vector3.dot(direction, direction) > 0 else { return [] }
        // An orientation takes a sample direction into the crystal; there it is compared with directions that are the same for all points.
        let limit = cos(Self.ringRadius(radius) * .pi / 180) - 1e-12
        let probed = Vector3.unit(direction), taken: SIMD3<Double>, targets: [SIMD3<Double>]
        if let sampleDirection {
            taken = sampleDirection
            targets = Self.axes(copies(of: frame * probed).map { frame.inverse * $0 })
        } else {
            taken = probed
            targets = Self.axes(poles)
        }
        return quaternions.indices.filter { n in
            guard CrystalFrame.isOrientation(quaternions[n]) else { return false }
            let there = Rotation(quaternions[n]) * taken
            return targets.contains { abs(Vector3.dot($0, there)) >= limit }
        }
    }

    /// Where the poles of map point `number` point in the sample, on an inverse pole figure the one direction in the sector: marks for
    /// `OrientationFigures`. A pole on the rim has both its ends. Empty for a point without an orientation.
    public func poles(ofMapPoint number: Int) -> [SIMD3<Double>] {
        guard quaternions.indices.contains(number), CrystalFrame.isOrientation(quaternions[number]) else { return [] }
        let orientation = Rotation(quaternions[number])
        if let sampleDirection {
            return [frame.inverse * shown(frame * (orientation * sampleDirection))]
        }
        return poles.map { orientation.inverse * $0 }.filter { $0.z >= -1e-9 }
    }

    /// One end of each axis.
    static func axes(_ directions: [SIMD3<Double>]) -> [SIMD3<Double>] {
        directions.reduce(into: []) { kept, one in if !kept.contains(where: { abs(Vector3.dot($0, one)) > 1 - 1e-12 }) { kept.append(one) } }
    }

    // MARK: The ring

    /// A ring as it shows on a figure.
    struct Ring: Sendable, Equatable {
        /// The parts of the circle round the probe itself.
        var own: [[SIMD2<Double>]] = []
        /// The parts its copies add.
        var copies: [[SIMD2<Double>]] = []
    }

    /// The limit of the places within `radius` degrees of a place of the figure or of a copy of it.
    func ring(round place: SIMD2<Double>, radius: Double) -> Ring {
        guard let middle = region.direction(at: place) else { return Ring() }
        let all = copies(of: middle), radius = Self.ringRadius(radius)
        var ring = Ring()
        for (n, one) in all.enumerated() {
            let others = all.indices.filter { $0 != n }.map { all[$0] }
            let parts = region.circle(round: one, radius: radius, outside: others)
            if Vector3.dot(one, middle) > 1 - 1e-12 { ring.own += parts } else { ring.copies += parts }
        }
        return ring
    }
}

nonisolated extension SphereRegion {
    /// The parts of the circle of `radius` degrees round `middle` that lie in the region and no closer than that to one of `others`; a whole one
    /// ends where it starts.
    func circle(round middle: SIMD3<Double>, radius: Double, outside others: [SIMD3<Double>] = []) -> [[SIMD2<Double>]] {
        let angle = radius * .pi / 180, round = 2 * Double.pi
        let side = Vector3.unit(Vector3.perpendicular(middle)), other = Vector3.cross(middle, side)
        // Every edge is a great circle and every other ring a small one, and each hides one stretch of this circle, whose ends are known.
        var shown = [(from: 0.0, to: round)]
        func hide(where plane: SIMD3<Double>, isBelow least: Double) {
            let across: Double = sin(angle) * Vector3.dot(plane, side), up: Double = sin(angle) * Vector3.dot(plane, other)
            let swing: Double = (across * across + up * up).squareRoot(), level: Double = cos(angle) * Vector3.dot(plane, middle) - least
            if level >= swing { return }
            if level <= -swing { shown = []; return }
            let half: Double = acos(level / swing), begin: Double = atan2(up, across) + Double.pi - half
            // The hidden stretch, once where it begins inside the round and once a round earlier.
            let start: Double = begin - round * (begin / round).rounded(.down)
            for from in [start, start - round] {
                let to = from + 2 * half
                var left: [(from: Double, to: Double)] = []
                for part in shown {
                    if part.from < min(part.to, from) { left.append((part.from, min(part.to, from))) }
                    if max(part.from, to) < part.to { left.append((max(part.from, to), part.to)) }
                }
                shown = left
            }
        }
        for normal in normals { hide(where: normal, isBelow: -1e-9) }
        for one in others { hide(where: -one, isBelow: -cos(angle) - 1e-12) }
        // A part that runs over the start of the round is one part.
        if shown.count > 1, let first = shown.first, let last = shown.last, first.from == 0, last.to == round {
            shown[0].from = last.from - round
            shown.removeLast()
        }
        // A sliver no eye can see is left where a copy passes the edge within a rounding.
        return shown.filter { $0.to - $0.from > 1e-3 }.map { part in
            let length: Double = part.to - part.from, parts: Double = (length * 90 / Double.pi).rounded(.up)
            let steps = max(Int(parts), 1)
            return (0...steps).map { step -> SIMD2<Double> in
                let turn: Double = part.from + length * Double(step) / Double(steps)
                let across: SIMD3<Double> = cos(turn) * side + sin(turn) * other
                let along: SIMD3<Double> = cos(angle) * middle
                let on: SIMD3<Double> = along + sin(angle) * across
                return Self.place(of: on)
            }
        }
    }
}

/// Where the handle that widens a ring stands on the screen.
nonisolated struct RingHandle: Equatable {
    /// The handle.
    var place: CGPoint
    /// Where a line to it begins, so it is seen to belong to the ring: the handle's own place where it stands on the ring.
    var from: CGPoint
    /// Whether the ring is so small that a mark in its middle would fill it.
    var hidesMiddle: Bool

    /// Two targets of 44 points closer than this lie on each other.
    static let apart: CGFloat = 44

    /// - Parameters:
    ///   - probe: The ring's middle.
    ///   - ring: The parts of the probe's own circle that show.
    ///   - outline: The figure's, for a ring round all of it, which does not show.
    init(probe: CGPoint, ring: [[CGPoint]], outline: [CGPoint]) {
        let across = outline.map(\.x)
        // The side of the probe where more of the figure is.
        let way: CGFloat = probe.x > ((across.min() ?? 0) + (across.max() ?? 0)) / 2 ? -1 : 1
        func distance(_ point: CGPoint) -> CGFloat { hypot(point.x - probe.x, point.y - probe.y) }
        func level(_ point: CGPoint) -> CGFloat { way * (point.x - probe.x) / max(distance(point), 0.01) }
        // Round the whole figure the ring was last seen at the farthest place of the outline, so the handle stays there.
        let shown = ring.joined().max { level($0) < level($1) }, on = shown ?? outline.max { distance($0) < distance($1) } ?? probe
        from = ring.isEmpty ? probe : on
        let reach = distance(on)
        hidesMiddle = !ring.isEmpty && reach < 10
        guard reach < Self.apart else { place = on; return }
        // Too close to the probe to be told from it: further out the same way.
        let stretch = Self.apart / max(reach, 0.01)
        place = CGPoint(x: probe.x + (on.x - probe.x) * stretch, y: probe.y + (on.y - probe.y) * stretch)
    }
}
