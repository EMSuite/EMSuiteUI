//
//  OrientationLinkTests.swift
//  Role: a pole figure lies as the map lies, and a ring on a figure finds the map points a plain count over all poles finds.
//

import DiffractoCore
import DiffractoGeometry
import DiffractoOrientation
@testable import ShellOrientation
import XCTest

nonisolated final class OrientationLinkTests: XCTestCase {
    private let titanium = CrystalLattice(a: 2.95, b: 2.95, c: 4.684, alpha: 90, beta: 90, gamma: 120)

    /// `count` orientations without a pattern, the same ones each time.
    private func even(_ count: Int, _ symmetry: PointGroup) -> Orientations {
        var directions = Directions()
        return Orientations(quaternions: (0..<count).map { _ in
            (Rotation.fromAxisAngle(directions.next()!, 180 * directions.next()!.z, degrees: true) * Rotation.fromAxisAngle(directions.next()!, 77, degrees: true)).q
        }, symmetry: symmetry)
    }

    // MARK: How the figure lies

    /// A grain whose c axis leans 30 degrees towards sample X shows its basal pole on the side of the figure X points to, with Y a quarter
    /// turn counter-clockwise from it.
    func testAPoleLeansTheWayTheMapDoes() throws {
        let towardsX = Rotation.fromAxisAngle(Vector3.y, 30, degrees: true).inverse
        XCTAssertGreaterThan((towardsX.inverse * Vector3.z).x, 0.49, "the grain of the test leans towards X")
        let grain = Orientations(quaternions: [towardsX.q], symmetry: .d6h), out = tan(Double.pi / 12)
        let places: [(SampleAxes.Side, SIMD2<Double>, SampleAxes.Side)] = [
            (.right, SIMD2(out, 0), .up), (.up, SIMD2(0, out), .left), (.left, SIMD2(-out, 0), .down), (.down, SIMD2(0, -out), .right),
        ]
        for (side, place, y) in places {
            let axes = SampleAxes(x: side, xName: "RD", yName: "TD")
            XCTAssertEqual(axes.y, y)
            let points = try OrientationFigure.pole(grain, family: [0, 0, 0, 1], lattice: titanium, content: .points, axes: axes)
            XCTAssertEqual(points.points.count, 1)
            XCTAssertLessThan(distance(points.points[0], place), 1e-9, "\(side)")
            let figure = try OrientationFigure.pole(grain, family: [0, 0, 0, 1], lattice: titanium, axes: axes)
            XCTAssertLessThan(distance(SphereRegion.place(of: try XCTUnwrap(figure.density?.peakDirection)), place), 0.01, "\(side)")
            // The names stand where the axes meet the rim, and the reading is the sample's, however the figure lies.
            for (name, direction) in [("RD", Vector3.x), ("TD", Vector3.y)] {
                let corner = try XCTUnwrap(figure.region.corners.first { $0.text == name })
                XCTAssertLessThan(distance(corner.place, try XCTUnwrap(figure.place(of: direction))), 1e-9, "\(name), \(side)")
            }
            XCTAssertEqual(figure.reading(at: place)?.place, "tilt 30°, azimuth 0°")
            XCTAssertEqual(figure.summary.components(separatedBy: " at ").last, "tilt 30°, azimuth 0°")
        }
    }

    func testAFigureIsReadAndMarkedInTheMapsOwnFrames() throws {
        let iron = CrystalLattice.defaultLattice(system: "cubic")
        for figure in [try OrientationFigure.pole(even(1, .oh), family: [1, 1, 1], lattice: iron, axes: SampleAxes(x: .down)),
                       try OrientationFigure.inversePole(even(1, .oh), direction: Vector3.z, name: "Z")] {
            for place in [SIMD2(0.2, 0.1), SIMD2(0.35, 0.3)] {
                let direction = try XCTUnwrap(figure.direction(at: place))
                XCTAssertLessThan(distance(try XCTUnwrap(figure.place(of: direction)), place), 1e-9)
                XCTAssertLessThan(distance(try XCTUnwrap(figure.place(of: -direction)), place), 1e-9, "either end")
            }
            XCTAssertNil(figure.direction(at: SIMD2(1.2, 0)))
            XCTAssertNil(figure.place(of: .zero))
            XCTAssertNil(figure.place(of: SIMD3(.nan, 0, 1)))
        }
        // On the rim a direction stays at its own end.
        let pole = try OrientationFigure.pole(even(1, .oh), family: [1, 0, 0], lattice: iron)
        XCTAssertLessThan(distance(try XCTUnwrap(pole.place(of: SIMD3(1, 0, -1e-12))), SIMD2(1, 0)), 1e-9)
    }

    // MARK: Map points

    /// Every pole of every point against every end or copy of the ring's middle, one by one.
    func testTheRingFindsThePointsAPlainCountFinds() throws {
        let kit = CrystalFrame(laueClass: .twoOverM), iron = CrystalLattice.defaultLattice(system: "cubic")
        let monoclinic = CrystalLattice(a: 5.1, b: 5.2, c: 5.3, alpha: 90, beta: 99, gamma: 90)
        let cases: [(PointGroup, CrystalLattice, [Int], CrystalFrame?)] = [
            (.oh, iron, [1, 1, 1], nil), (.d6h, titanium, [1, 0, -1, 1], nil), (PointGroup.named("2/m")!, monoclinic, [1, 1, 0], kit),
        ]
        for (group, lattice, family, crystal) in cases {
            var map = even(3000, group)
            map.quaternions[7] = .zero
            map.quaternions[8] = SIMD4(repeating: .nan)
            map.quaternions[9] *= 3
            let frame = crystal ?? CrystalFrame(group), axis = Vector3.unit(SIMD3(0.3, -0.2, 0.9))
            let pole = try OrientationFigure.pole(map, family: family, lattice: lattice, crystal: crystal, content: .points, axes: SampleAxes(x: .down))
            let inverse = try OrientationFigure.inversePole(map, direction: axis, name: "A", lattice: lattice, crystal: crystal, content: .points)
            let poles = try frame.poles(family: family, lattice: lattice).map { frame.turn * $0 }
            for (middle, radius) in [(SIMD3(0.2, 0.5, 0.8), 10.0), (SIMD3(0.9, 0.1, 0.05), 5), (SIMD3(0, 0, 1), 25)] {
                let middle = Vector3.unit(middle), limit = cos(radius * .pi / 180)
                let copies = frame.laue.elements.map { frame.turn * ($0 * (frame.turn.inverse * middle)) }
                var byPole: [Int] = [], byInverse: [Int] = []
                for (n, q) in map.quaternions.enumerated() where n != 7 && n != 8 {
                    let turn = Rotation(q)
                    if poles.contains(where: { Vector3.dot(turn.inverse * $0, middle) >= limit || Vector3.dot(turn.inverse * $0, -middle) >= limit }) { byPole.append(n) }
                    if copies.contains(where: { Vector3.dot(turn * axis, $0) >= limit }) { byInverse.append(n) }
                }
                XCTAssertEqual(pole.mapPoints(within: radius, of: middle), byPole, "\(family) \(radius)")
                XCTAssertEqual(inverse.mapPoints(within: radius, of: middle), byInverse, "\(group.name ?? "") \(radius)")
                XCTAssertGreaterThan(byPole.count, 0)
                XCTAssertLessThan(byPole.count, 3000)
            }
        }
    }

    /// The poles marked for a point are found again by a ring round each, and lie where the figure draws that point.
    func testAMapPointIsFoundAtItsOwnPoles() throws {
        var map = even(50, .d6h)
        map.quaternions[3] = .zero
        let one = Orientations(quaternions: [map.quaternions[12]], symmetry: .d6h), axes = SampleAxes(x: .down)
        let figures = [try OrientationFigure.pole(map, family: [1, 0, -1, 0], lattice: titanium, axes: axes),
                       try OrientationFigure.inversePole(map, direction: Vector3.x, name: "X", lattice: titanium)]
        let drawn = [try OrientationFigure.pole(one, family: [1, 0, -1, 0], lattice: titanium, content: .points, axes: axes).points,
                     try OrientationFigure.inversePole(one, direction: Vector3.x, name: "X", content: .points).points]
        for (figure, points) in zip(figures, drawn) {
            let marks = figure.poles(ofMapPoint: 12)
            XCTAssertEqual(marks.count, points.count)
            for mark in marks {
                XCTAssertTrue(figure.mapPoints(within: 1, of: mark).contains(12))
                let place = try XCTUnwrap(figure.place(of: mark))
                XCTAssertTrue(points.contains { distance($0, place) < 1e-9 })
            }
            XCTAssertEqual(figure.poles(ofMapPoint: 3), [], "a point without an orientation")
            XCTAssertEqual(figure.poles(ofMapPoint: 50), [])
            XCTAssertEqual(figure.poles(ofMapPoint: -1), [])
        }
    }

    /// A finger drags the ring over a map of 512 by 512 points.
    func testALargeMapIsSearchedWhileAFingerMoves() throws {
        let few = even(4096, .d6h).quaternions
        let map = Orientations(quaternions: (0..<512 * 512).map { few[$0 % 4096] }, symmetry: .d6h)
        let figure = try OrientationFigure.pole(map, family: [1, 0, -1, 1], lattice: titanium, content: .points)
        let clock = ContinuousClock()
        let time = clock.measure { XCTAssertGreaterThan(figure.mapPoints(within: 10, of: Vector3.z).count, 0) }
        print("512 x 512 points searched in \(time)")
    }

    // MARK: The ring

    /// Every place of the ring is `radius` degrees from its middle or a copy of it and inside the figure, and the parts add up to the whole
    /// circle: what leaves a pole figure on one side comes in on the other.
    func testTheRingIsACircleOnTheSphere() throws {
        let iron = CrystalLattice.defaultLattice(system: "cubic")
        let pole = try OrientationFigure.pole(even(1, .oh), family: [1, 1, 1], lattice: iron)
        for (place, radius, count) in [(SIMD2(0.0, 0.0), 10.0, 1), (SIMD2(0.3, -0.2), 20, 1), (SIMD2(0.95, 0.1), 15, 2), (SIMD2(1, 0), 30, 2)] {
            let parts = pole.ring(round: place, radius: radius)
            XCTAssertEqual(parts.count, count, "\(place)")
            let middle = SphereRegion.anyDirection(at: place)
            for spot in parts.joined() {
                let direction = try XCTUnwrap(pole.region.direction(at: spot * 0.999_999))
                XCTAssertEqual(acos(min(abs(Vector3.dot(direction, middle)), 1)) * 180 / .pi, radius, accuracy: 0.01)
            }
            let length = parts.map { part in zip(part, part.dropFirst()).map { pole.region.angle(from: $0, to: $1) }.reduce(0, +) }.reduce(0, +)
            XCTAssertEqual(length, 360 * sin(radius * .pi / 180), accuracy: 0.5, "\(place)")
        }
        XCTAssertEqual(pole.ring(round: SIMD2(1.2, 0), radius: 10).count, 0)
    }

    /// Round the corner of a cubic sector lies an eighth or a sixth of a circle, the same for each copy: drawn once.
    func testTheRingFoldsBackIntoTheSector() throws {
        let inverse = try OrientationFigure.inversePole(even(1, .oh), direction: Vector3.z, name: "Z")
        for (direction, share) in [(SIMD3(0.0, 0, 1), 1.0 / 8), (SIMD3(1, 1, 1), 1.0 / 6), (SIMD3(1, 0, 1), 1.0 / 4)] {
            let place = try XCTUnwrap(inverse.place(of: direction)), parts = inverse.ring(round: place, radius: 8)
            let length = parts.map { part in zip(part, part.dropFirst()).map { inverse.region.angle(from: $0, to: $1) }.reduce(0, +) }.reduce(0, +)
            XCTAssertEqual(length, 360 * sin(8 * .pi / 180) * share, accuracy: 0.1, "\(direction)")
        }
        // Near the edge between [001] and [101] the mirror image of the ring comes in beside it.
        let near = try XCTUnwrap(inverse.place(of: SIMD3(0.2, 0.02, 1)))
        XCTAssertEqual(inverse.ring(round: near, radius: 4).count, 2)
    }

    func testTheHandleStandsOnTheRing() {
        let region = SphereRegion.hemisphere()
        for (place, way) in [(SIMD2(0.0, 0.0), 1.0), (SIMD2(0.8, 0.3), -1), (SIMD2(-0.5, -0.5), 1)] {
            for radius in [2.0, 20, 45] {
                let side = region.circleSide(of: place, radius: radius, way: way)
                XCTAssertEqual(region.angle(from: place, to: side), radius, accuracy: 1e-6)
                XCTAssertGreaterThan((side.x - place.x) * way, 0)
            }
        }
        XCTAssertEqual(OrientationFigure.ringRadius(0), 1)
        XCTAssertEqual(OrientationFigure.ringRadius(80), 45)
        XCTAssertEqual(OrientationFigure.ringRadius(.nan), 1)
    }
}
