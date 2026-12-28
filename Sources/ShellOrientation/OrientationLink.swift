//
//  OrientationLink.swift
//  Role: a figure and the map it was made from, linked: which map points have a pole inside a ring on the figure, where the poles of one
//        map point lie, and the ring itself, a circle on the sphere.
//
//  Both ends of a plane normal are the same pole, so a ring near the rim of a pole figure leaves on one side and comes in on the other. In
//  an inverse pole figure every symmetric copy of the ring counts, so one at the edge of the sector folds back into it.
//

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
        return kind == .pole ? -direction : crystal.laue.projectToFundamentalSector([direction])[0]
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

    /// The map points with a pole within `radius` degrees of `direction`, by their number in the map, in order. A point without an orientation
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

    /// The circle of `radius` degrees round a place of the figure as it shows: its parts inside, with the parts its copies add.
    func ring(round place: SIMD2<Double>, radius: Double) -> [[SIMD2<Double>]] {
        guard let middle = region.direction(at: place) else { return [] }
        return copies(of: middle).flatMap { region.circle(round: $0, radius: Self.ringRadius(radius)) }
    }
}

nonisolated extension SphereRegion {
    /// Where the circle of `radius` degrees round a place is met going left (`way` -1) or right (1) from it.
    func circleSide(of place: SIMD2<Double>, radius: Double, way: Double) -> SIMD2<Double> {
        let middle = Self.anyDirection(at: place), beside = Self.anyDirection(at: place + SIMD2(way * 1e-4, 0))
        let along = Vector3.unit(beside - Vector3.dot(beside, middle) * middle), angle = radius * .pi / 180
        return Self.place(of: cos(angle) * middle + sin(angle) * along)
    }

    /// The parts of the circle of `radius` degrees round `middle` that lie inside, each cut at the edge; a whole one ends where it starts.
    func circle(round middle: SIMD3<Double>, radius: Double) -> [[SIMD2<Double>]] {
        let steps = 180, angle = radius * .pi / 180
        let side = Vector3.unit(Vector3.perpendicular(middle)), other = Vector3.cross(middle, side)
        func on(_ step: Double) -> SIMD3<Double> {
            let turn = 2 * Double.pi * step / Double(steps)
            let across: SIMD3<Double> = cos(turn) * side + sin(turn) * other
            return cos(angle) * middle + sin(angle) * across
        }
        let inside = (0..<steps).map { contains(on(Double($0))) }
        guard let outside = inside.firstIndex(of: false) else { return [(0...steps).map { Self.place(of: on(Double($0 % steps))) }] }
        /// Where the circle crosses the edge between an inner and an outer step.
        func crossing(from inner: Double, to outer: Double) -> SIMD2<Double> {
            var a = inner, b = outer
            for _ in 0..<30 {
                let half = (a + b) / 2
                if contains(on(half)) { a = half } else { b = half }
            }
            return Self.place(of: on(a))
        }
        var parts: [[SIMD2<Double>]] = [], part: [SIMD2<Double>] = []
        for step in outside + 1...outside + steps {
            let isIn = inside[step % steps], wasIn = inside[(step - 1) % steps]
            if isIn, !wasIn { part = [crossing(from: Double(step), to: Double(step - 1))] }
            if isIn { part.append(Self.place(of: on(Double(step)))) }
            if !isIn, wasIn {
                part.append(crossing(from: Double(step - 1), to: Double(step)))
                parts.append(part)
            }
        }
        return parts
    }
}
