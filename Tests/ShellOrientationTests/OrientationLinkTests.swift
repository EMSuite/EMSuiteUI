//
//  OrientationLinkTests.swift
//  Role: a pole figure lies as the map lies, and a ring on a figure finds the map points a plain count over all poles finds.
//

import DiffractoCore
import DiffractoGeometry
import DiffractoOrientation
import ShellExport
import ShellMetal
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

    /// A map of 512 by 512 points, each orientation 64 times.
    func testALargeMapIsSearchedToItsLastPoint() throws {
        let few = even(4096, .d6h)
        let map = Orientations(quaternions: (0..<512 * 512).map { few.quaternions[$0 % 4096] }, symmetry: .d6h)
        func found(_ map: Orientations) throws -> [Int] {
            try OrientationFigure.pole(map, family: [1, 0, -1, 1], lattice: titanium, content: .points).mapPoints(within: 10, of: Vector3.z)
        }
        let once = try found(few)
        XCTAssertEqual(try found(map), (0..<64).flatMap { round in once.map { $0 + 4096 * round } })
    }

    func testARadiusOutsideTheRangeIsItsEnd() throws {
        let figure = try OrientationFigure.pole(even(500, .d6h), family: [0, 0, 0, 1], lattice: titanium, content: .points)
        XCTAssertEqual(figure.mapPoints(within: 0, of: Vector3.z), figure.mapPoints(within: 1, of: Vector3.z))
        XCTAssertEqual(figure.mapPoints(within: 80, of: Vector3.z), figure.mapPoints(within: 45, of: Vector3.z))
        XCTAssertEqual(OrientationFigure.ringRadius(.nan), 1)
        XCTAssertEqual(figure.mapPoints(within: 10, of: .zero), [])
    }

    /// A cube has two {100} axes in the plane of the figure, each with both ends on the rim, and one in its middle.
    func testAPoleOnTheRimIsMarkedAtBothEnds() throws {
        let cube = Orientations(quaternions: [SIMD4(1, 0, 0, 0)], symmetry: .oh)
        let marks = try OrientationFigure.pole(cube, family: [1, 0, 0], lattice: .defaultLattice(system: "cubic")).poles(ofMapPoint: 0)
        XCTAssertEqual(marks.count, 5)
        for end in [SIMD3(1.0, 0, 0), SIMD3(-1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, -1, 0), SIMD3(0, 0, 1)] {
            XCTAssertTrue(marks.contains { Vector3.dot($0, end) > 1 - 1e-12 }, "\(end)")
        }
    }

    /// Where the kit's search for the sector ends just outside it, the mark is moved in, so a probe set on it reads.
    func testEveryMarkLiesInsideItsFigure() throws {
        for group in ["m-3", "2/m", "-3", "6/mmm"] {
            let figure = try OrientationFigure.inversePole(even(20_000, PointGroup.named(group)!), direction: Vector3.z, name: "Z", content: .points)
            for number in 0..<20_000 {
                guard let mark = figure.poles(ofMapPoint: number).first, let place = figure.place(of: mark), figure.reading(at: place) != nil else {
                    return XCTFail("\(group), point \(number)")
                }
            }
        }
    }

    /// orix gives these three groups the sector of a group with other axes, so some directions have no copy in it. They have no mark; every mark
    /// there is stands at the map point's own direction. Red before: the nearest edge, up to 44 degrees away.
    func testAGroupWithAnotherGroupsSectorHasNoWrongMark() throws {
        for name in ["312", "211", "m11"] {
            let group = try XCTUnwrap(PointGroup.named(name))
            let figure = try OrientationFigure.inversePole(even(500, group), direction: Vector3.z, name: "Z", content: .points)
            var marked = 0
            for number in 0..<500 {
                guard let mark = figure.poles(ofMapPoint: number).first else { continue }
                marked += 1
                XCTAssertTrue(figure.mapPoints(within: 1, of: mark).contains(number), "\(name), point \(number)")
            }
            XCTAssertGreaterThan(marked, 100, name)
            XCTAssertLessThan(marked, 500, name)
        }
    }

    func testTheStrongestDirectionIsTheSamples() throws {
        let grain = Orientations(quaternions: [Rotation.fromAxisAngle(Vector3.y, 30, degrees: true).inverse.q], symmetry: .d6h)
        let figure = try OrientationFigure.pole(grain, family: [0, 0, 0, 1], lattice: titanium, axes: SampleAxes(x: .down))
        XCTAssertLessThan(Vector3.angle(try XCTUnwrap(figure.strongestDirection), SIMD3(0.5, 0, 0.75.squareRoot())) * 180 / .pi, 0.5)
        XCTAssertEqual(figure.mapPoints(within: 1, of: figure.strongestDirection!), [0])
    }

    // MARK: The ring

    /// Every place of the ring is `radius` degrees from its middle or a copy of it and inside the figure, and the parts add up to the whole
    /// circle: what leaves a pole figure on one side comes in on the other.
    func testTheRingIsACircleOnTheSphere() throws {
        let iron = CrystalLattice.defaultLattice(system: "cubic")
        let pole = try OrientationFigure.pole(even(1, .oh), family: [1, 1, 1], lattice: iron)
        for (place, radius, count) in [(SIMD2(0.0, 0.0), 10.0, 1), (SIMD2(0.3, -0.2), 20, 1), (SIMD2(0.95, 0.1), 15, 2), (SIMD2(1, 0), 30, 2)] {
            let ring = pole.ring(round: place, radius: radius), parts = ring.own + ring.copies
            XCTAssertEqual(ring.own.count, 1)
            XCTAssertEqual(parts.count, count, "\(place)")
            let middle = SphereRegion.anyDirection(at: place)
            for spot in parts.joined() {
                let direction = try XCTUnwrap(pole.region.direction(at: spot * 0.999_999))
                XCTAssertEqual(acos(min(abs(Vector3.dot(direction, middle)), 1)) * 180 / .pi, radius, accuracy: 0.01)
            }
            let length = parts.map { part in zip(part, part.dropFirst()).map { pole.region.angle(from: $0, to: $1) }.reduce(0, +) }.reduce(0, +)
            XCTAssertEqual(length, 360 * sin(radius * .pi / 180), accuracy: 0.5, "\(place)")
        }
        XCTAssertEqual(pole.ring(round: SIMD2(1.2, 0), radius: 10), OrientationFigure.Ring())
    }

    /// Round the corner of a cubic sector lies an eighth or a sixth of a circle, drawn once though several copies pass there.
    func testTheRingRoundACornerIsItsPartOfTheCircle() throws {
        let inverse = try OrientationFigure.inversePole(even(1, .oh), direction: Vector3.z, name: "Z")
        for (direction, share) in [(SIMD3(0.0, 0, 1), 1.0 / 8), (SIMD3(1, 1, 1), 1.0 / 6), (SIMD3(1, 0, 1), 1.0 / 4)] {
            let place = try XCTUnwrap(inverse.place(of: direction)), ring = inverse.ring(round: place, radius: 8)
            let length = (ring.own + ring.copies).map { part in zip(part, part.dropFirst()).map { inverse.region.angle(from: $0, to: $1) }.reduce(0, +) }.reduce(0, +)
            XCTAssertEqual(length, 360 * sin(8 * .pi / 180) * share, accuracy: 0.1, "\(direction)")
        }
    }

    /// The line drawn is the limit of what is found: on it every copy is `radius` away or more and one exactly that, just inside it is found and
    /// just outside it is not. Where mirrors bound the sector no copy adds a line.
    func testTheRingIsTheLimitOfWhatIsFound() throws {
        var directions = Directions(), added: [String: Int] = [:]
        for name in laueNames {
            let group = PointGroup.named(name)!
            let figure = try OrientationFigure.inversePole(even(1, group), direction: Vector3.z, name: "Z")
            for radius in [4.0, 15, 40] {
                for _ in 0..<40 {
                    let place = try XCTUnwrap(figure.place(of: directions.next()!)), middle = try XCTUnwrap(figure.region.direction(at: place))
                    let copies = group.laue.elements.map { $0 * middle }
                    func away(_ direction: SIMD3<Double>) -> Double { copies.map { Vector3.angle($0, direction) * 180 / .pi }.min()! }
                    let ring = figure.ring(round: place, radius: radius)
                    added[name, default: 0] += ring.copies.count
                    for part in ring.own + ring.copies {
                        for spot in part { XCTAssertEqual(away(SphereRegion.anyDirection(at: spot)), radius, accuracy: 1e-3, "\(name) \(radius)") }
                    }
                    // Walked along the figure's outline, found and not found change only where a line ends (but for a corner too small to see).
                    let ends = (ring.own + ring.copies).flatMap { [$0[0], $0[$0.count - 1]] }.map(SphereRegion.anyDirection)
                    let edge = figure.region.outline.map(SphereRegion.anyDirection)
                    for (a, b) in zip(edge, edge.dropFirst() + edge.prefix(1)) where min(away(a), away(b)) < radius && max(away(a), away(b)) > radius + 0.05 {
                        XCTAssertTrue(ends.contains { Vector3.angle($0, a) < Vector3.angle(a, b) + 0.02 }, "\(name) \(radius)")
                    }
                }
            }
        }
        for name in ["mmm", "4/mmm", "6/mmm", "m-3m"] { XCTAssertEqual(added[name], 0, name) }
        for name in ["2/m", "4/m", "-3", "6/m", "m-3"] { XCTAssertGreaterThan(added[name] ?? 0, 0, name) }
    }

    /// From the smallest ring to the largest the handle glides: on the ring where that shows, 44 points from the probe at least, inside the view,
    /// and never more than a finger's small step from where it was a degree before.
    func testTheHandleGlidesAlongTheGrowingRing() throws {
        var directions = Directions()
        let iron = CrystalLattice.defaultLattice(system: "cubic"), size = CGSize(width: 260, height: 230)
        let figures = [try OrientationFigure.pole(even(1, .oh), family: [1, 1, 1], lattice: iron)]
            + (try laueNames.map { try OrientationFigure.inversePole(even(1, PointGroup.named($0)!), direction: Vector3.z, name: "Z") })
        for figure in figures {
            let fit = FigureFit(figure.region, sizes: [], in: size, named: false)
            for _ in 0..<60 {
                let place = try XCTUnwrap(figure.place(of: directions.next()!)), probe = fit.point(place)
                var before: CGPoint?
                for radius in 1...45 {
                    let ring = figure.ring(round: place, radius: Double(radius)), on = fit.point(try XCTUnwrap(ring.handle))
                    let handle = RingHandle(probe: probe, handle: on, isOnRing: ring.isHandleOnRing)
                    let what = "\(figure.id) \(figure.region.corners.map(\.text)) \(radius) at \(place)"
                    XCTAssertGreaterThan(hypot(handle.place.x - probe.x, handle.place.y - probe.y), 43.9, what)
                    XCTAssertTrue(CGRect(origin: .zero, size: size).insetBy(dx: -12, dy: -12).contains(handle.place), "\(what): \(handle.place)")
                    if ring.isHandleOnRing {
                        XCTAssertEqual(handle.from, on)
                        // A last piece shorter than an eye can see is not drawn, so there may be none.
                        if let nearest = ring.own.joined().map({ p in hypot(fit.point(p).x - on.x, fit.point(p).y - on.y) }).min() {
                            XCTAssertLessThan(nearest, 6, "\(what): the handle stands off the ring")
                        }
                    } else {
                        XCTAssertEqual(handle.from, probe)
                        XCTAssertTrue(ring.own.isEmpty, "\(what): the ring still shows")
                    }
                    if let before { XCTAssertLessThan(hypot(handle.place.x - before.x, handle.place.y - before.y), 14, "\(what): the handle leaps") }
                    before = handle.place
                }
            }
        }
    }

    // MARK: Export

    /// The exported figure lies as the one on the screen: X under it, Y to its right.
    func testTheExportedFigureLiesAsTheMap() throws {
        let figure = try OrientationFigure.pole(even(200, .oh), family: [1, 0, 0], lattice: .defaultLattice(system: "cubic"), axes: SampleAxes(x: .down))
        let scene = OrientationScene.figures([figure], title: "Nickel", lut: Colormaps.lutRGBA(.inferno, count: 256))
        var names: [String: FigurePoint] = [:]
        for case .text(let text) in scene.layers where text.string == "X" || text.string == "Y" { names[text.string] = text.origin }
        let x = try XCTUnwrap(names["X"]), y = try XCTUnwrap(names["Y"])
        XCTAssertGreaterThan(x.y, y.y + 30)
        XCTAssertGreaterThan(y.x, x.x + 30)
    }
}
