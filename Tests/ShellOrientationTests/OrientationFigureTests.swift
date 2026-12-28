//
//  OrientationFigureTests.swift
//  Role: pole figures, inverse pole figures and their contours against orix, and against what a texture is.
//

import DiffractoCore
import DiffractoGeometry
import DiffractoOrientation
@testable import ShellOrientation
import ShellMetal
import XCTest

nonisolated final class OrientationFigureTests: XCTestCase {
    private func figures(_ texture: Reference.Texture, _ content: OrientationFigure.Content = .density()) throws
        -> (pole: OrientationFigure, inverse: OrientationFigure) {
        (try OrientationFigure.pole(texture.orientations, family: texture.family, lattice: texture.cell, content: content),
         OrientationFigure.inversePole(texture.orientations, direction: vector(texture.axis), name: "Z", lattice: texture.cell, content: content))
    }

    // MARK: orix's numbers

    func testAPoleFigureReadsOrixsDensityAtEveryBin() throws {
        for texture in try Reference.load().textures {
            let field = try XCTUnwrap(figures(texture).pole.density)
            XCTAssertEqual(field.peak, texture.poleMaximum, accuracy: 1e-6)
            for (direction, density) in zip(texture.poleDirections, texture.poleDensities) {
                XCTAssertEqual(field.value(at: vector(direction)), density, accuracy: 1e-6)
            }
        }
    }

    /// The figure is orix's density over what orix itself gives a sample without texture in the same bin; where that is 1, nearly
    /// everywhere, it is orix's density. (At the rolling texture's strongest bin, on the curved side, orix reads 7.99, a smoothing on the
    /// sphere itself 4.97, this 6.40.)
    func testAnInversePoleFigureIsOrixsDensityOverAnEvenSamples() throws {
        for texture in try Reference.load().textures {
            let field = try XCTUnwrap(figures(texture).inverse.density)
            var whole = 0
            for (n, direction) in texture.inverseDirections.enumerated() where texture.inverseFlat[n] > 0.25 {
                let made = field.value(at: vector(direction)), density = texture.inverseDensities[n], flat = texture.inverseFlat[n]
                XCTAssertEqual(made, density / flat, accuracy: 0.03 * max(density, 1), "\(texture.group) \(direction)")
                if abs(flat - 1) < 0.01 {
                    XCTAssertEqual(made, density, accuracy: 0.015 * max(density, 1), "\(texture.group) \(direction)")
                    whole += 1
                }
            }
            XCTAssertGreaterThan(whole, texture.inverseDirections.count / 2)
            XCTAssertEqual(field.peak, texture.inverseMaximumOverFlat, accuracy: 0.02 * field.peak)
        }
    }

    func testPointsLieWhereOrixPutsThem() throws {
        for texture in try Reference.load().textures {
            var few = texture.orientations
            few.quaternions = Array(few.quaternions.prefix(3))
            let pole = try OrientationFigure.pole(few, family: texture.family, lattice: texture.cell, content: .points)
            let inverse = OrientationFigure.inversePole(few, direction: vector(texture.axis), name: "Z", content: .points)
            for (made, expected) in [(pole.points, texture.polePoints), (inverse.points, texture.inversePolePoints)] {
                XCTAssertEqual(made.count, expected.count)
                for point in expected { XCTAssertTrue(made.contains { distance($0, SIMD2(point[0], point[1])) < 1e-6 }) }
            }
            XCTAssertEqual(pole.pointCaption, "3 orientations")
        }
    }

    // MARK: What a texture is

    /// 60 000 directions spread evenly over the sphere, as a sample without texture has them, read 1 up to the border in all eleven
    /// sectors. orix's own bins read 0.5 to 1.25 along m-3m's curved side.
    func testNoTextureIsOneEverywhere() {
        let count = 60_000
        // The Fibonacci lattice: no random numbers, so no noise of theirs.
        let even = (0..<count).map { n -> SIMD3<Double> in
            let z = 1 - (2 * Double(n) + 1) / Double(count), azimuth = Double(n) * Double.pi * (3 - 5.0.squareRoot())
            return Vector3.fromPolar(azimuth: azimuth, polar: acos(z))
        }
        for name in laueNames {
            let laue = PointGroup.named(name)!, region = SphereRegion.sector(laue)
            let field = DensityField(PoleDensityFunction.compute(even, symmetry: laue), sigma: 5)
            XCTAssertEqual(field.peak, 1, accuracy: 0.05, name)
            let places = Directions().prefix(300).map { laue.projectToFundamentalSector([$0])[0] }
                + region.outline.map { region.nearestDirection(to: $0) }
            for direction in places { XCTAssertEqual(field.value(at: direction), 1, accuracy: 0.05, "\(name) \(direction)") }
        }
    }

    /// The bins are wedges that meet in the centre: across it the picture must not jump.
    func testTheDensityIsContinuousThroughTheCentre() throws {
        let field = try XCTUnwrap(figures(Reference.load().textures[0]).pole.density)
        let middle = field.value(at: Vector3.z)
        for step in 0..<36 {
            let azimuth = Double(step) * 10 * .pi / 180
            let near = Vector3.fromPolar(azimuth: azimuth, polar: 1e-4)
            XCTAssertEqual(field.value(at: near), middle, accuracy: 1e-2 * max(field.peak, 1))
        }
    }

    /// One orientation, cube on the page: {100} poles at the centre and the four ends of the axes.
    func testACubeOrientationHasItsPolesOnTheAxes() throws {
        let cube = Orientations(quaternions: [SIMD4(1, 0, 0, 0)], symmetry: .oh)
        let points = try OrientationFigure.pole(cube, family: [1, 0, 0], lattice: .defaultLattice(system: "cubic"), content: .points).points
        XCTAssertEqual(points.count, 5)
        for expected in [SIMD2(0.0, 0.0), SIMD2(1, 0), SIMD2(-1, 0), SIMD2(0, 1), SIMD2(0, -1)] {
            XCTAssertTrue(points.contains { distance($0, expected) < 1e-9 }, "\(expected)")
        }
    }

    // MARK: Contours

    /// Every point of a line lies on its density, as finely as the lines' grid resolves it.
    func testContoursLieOnTheirDensity() throws {
        for texture in try Reference.load().textures {
            for figure in [try figures(texture).pole, try figures(texture).inverse] {
                let field = try XCTUnwrap(figure.density), levels = DensityField.levels(peak: field.peak)
                XCTAssertFalse(levels.isEmpty)
                for (level, lines) in zip(levels, field.contours(levels, in: figure.region)) {
                    XCTAssertFalse(lines.isEmpty, "\(level) of \(field.peak)")
                    let errors = lines.joined().compactMap { figure.region.direction(at: $0) }.map { abs(field.value(at: $0) - level) }.sorted()
                    XCTAssertLessThan(errors[errors.count * 9 / 10], 0.05 * field.peak, "\(figure.title) \(level)")
                }
            }
        }
    }

    func testACircleIsOneClosedLine() {
        let side = 41
        let samples = (0..<side * side).map { k -> Double in
            let x = Double(k % side) - 20, y = Double(k / side) - 20
            return 20 - (x * x + y * y).squareRoot()
        }
        let lines = ContourLines.trace(samples, columns: side, rows: side, level: 10)
        XCTAssertEqual(lines.count, 1)
        XCTAssertEqual(lines[0].first, lines[0].last)
        for p in lines[0] { XCTAssertEqual(distance(p, SIMD2(20, 20)), 10, accuracy: 0.05) }
        XCTAssertTrue(ContourLines.trace(samples, columns: side, rows: side, level: 50).isEmpty)
    }

    func testLevels() {
        XCTAssertEqual(DensityField.levels(peak: 1), [])
        XCTAssertEqual(DensityField.levels(peak: 2.4), [1, 1.5, 2])
        XCTAssertEqual(DensityField.levels(peak: 5.5), [1, 2, 3, 4, 5])
        XCTAssertEqual(DensityField.levels(peak: 40), [1, 2, 4, 8, 16, 32])
        XCTAssertEqual(DensityField.levels(peak: .nan), [])
    }

    // MARK: Pictures and readings

    func testTheSharedScaleGivesTheSameColourToTheSameDensity() throws {
        let lut = Colormaps.lutRGBA(.inferno, count: 256), texture = try Reference.load().textures[0]
        let pole = try figures(texture).pole, inverse = try figures(texture).inverse
        let top = OrientationFigure.sharedPeak([pole, inverse])
        XCTAssertEqual(top, max(pole.density!.peak, inverse.density!.peak))
        let raster = try XCTUnwrap(pole.raster(lut: lut, top: top, side: 201))
        XCTAssertEqual(raster.width, 201)
        for (column, row) in [(100, 100), (60, 120), (150, 90)] {
            let place = SIMD2((Double(column) + 0.5) / 201 * 2 - 1, 1 - (Double(row) + 0.5) / 201 * 2)
            let value = pole.density!.value(at: pole.region.direction(at: place)!) / top
            let expected = Int((value * 255).rounded()), offset = (row * 201 + column) * 4
            for channel in 0..<3 { XCTAssertEqual(Int(raster.rgba[offset + channel]), Int(lut[4 * expected + channel]), accuracy: 3) }
        }
        XCTAssertNil(try figures(texture, .points).pole.raster(lut: lut))
    }

    func testReadings() throws {
        let texture = try Reference.load().textures[0], locale = Locale(identifier: "en_US")
        let (pole, inverse) = try figures(texture)
        let centre = try XCTUnwrap(pole.reading(at: .zero, locale: locale))
        XCTAssertEqual(centre.place, "tilt 0°, azimuth 0°")
        XCTAssertTrue(try XCTUnwrap(centre.density).hasSuffix(" × random"))
        XCTAssertEqual(pole.reading(at: SIMD2(0, tan(Double.pi / 12)), locale: locale)?.place, "tilt 30°, azimuth 90°")
        XCTAssertNil(pole.reading(at: SIMD2(1.1, 0)))
        XCTAssertEqual(inverse.reading(at: SIMD2(0.366, 0.366), locale: locale)?.place, "[111]")
    }

    /// Orientations scattered by a few degrees round one.
    private func scattered(round axis: SIMD3<Double>, _ angle: Double, symmetry: PointGroup) -> Orientations {
        var directions = Directions()
        let centre = Rotation.fromAxisAngle(axis, angle, degrees: true)
        let all = (0..<3000).map { _ in
            (Rotation.fromAxisAngle(directions.next()!, 5 * (directions.next()!.z + directions.next()!.z), degrees: true) * centre).q
        }
        return Orientations(quaternions: all, symmetry: symmetry)
    }

    /// The line under a figure names the direction the texture was made with, not the middle of the bin it was counted in ([109]).
    func testTheSummaryNamesTheTexturesOwnDirection() {
        let titanium = CrystalLattice(a: 2.95, b: 2.95, c: 4.684, alpha: 90, beta: 90, gamma: 120)
        // The crystal axis along Z: none turned, [110] and [111] of a cube turned up, and the basal and prism planes of titanium.
        let cases: [(SIMD3<Double>, Double, PointGroup, CrystalLattice?, String)] = [
            (SIMD3(0, 0, 1), 0, .oh, nil, "[001]"),
            (SIMD3(0, 1, 0), 45, .oh, nil, "[101]"),
            (SIMD3(1, -1, 0), 54.7356, .oh, nil, "[111]"),
            (SIMD3(0, 0, 1), 0, .d6h, titanium, "[0001]"),
            (SIMD3(0, 1, 0), 90, .d6h, titanium, "[21\u{0305}1\u{0305}0]"),
        ]
        for (axis, angle, group, lattice, name) in cases {
            let figure = OrientationFigure.inversePole(scattered(round: axis, angle, symmetry: group), direction: Vector3.z, name: "Z", lattice: lattice)
            XCTAssertTrue(figure.summary.hasSuffix(" at \(name)"), "\(figure.summary), made as \(name)")
        }
    }

    /// orix's smoothing thins out a pole in the middle; a figure with one there says so, others do not.
    func testAPoleInTheMiddleIsMarkedAsTooLow() throws {
        let cube = scattered(round: Vector3.z, 0, symmetry: .oh), cell = CrystalLattice.defaultLattice(system: "cubic")
        let poles = try [[1, 0, 0], [1, 1, 1]].map { try OrientationFigure.pole(cube, family: $0, lattice: cell) }
        let middle = try XCTUnwrap(poles[0].density).value(at: Vector3.z), rim = try XCTUnwrap(poles[0].density).value(at: Vector3.x)
        XCTAssertGreaterThan(rim, 3 * middle, "the reason for the note: both are the same pole")
        XCTAssertTrue(try XCTUnwrap(OrientationFigure.centreNote([poles[0]])).contains("the centre of the pole figures"))
        XCTAssertNil(OrientationFigure.centreNote([poles[1]]), "{111} of a cube has nothing in the middle")
        XCTAssertTrue(try XCTUnwrap(OrientationFigure.centreNote([.inversePole(cube, direction: Vector3.z, name: "Z")])).contains("[001]"))
        XCTAssertEqual(OrientationFigure.caption(poles, contours: false), "\(3000.formatted()) orientations, smoothed by 5°")
        XCTAssertNil(OrientationFigure.caption([.inversePole(cube, direction: Vector3.z, name: "Z", content: .points)], contours: true))
    }

    // MARK: 4DSTEM Studio's crystal frame

    /// A point of an inverse pole figure lies where the key beside it has the same direction, in every class of the kit's setting.
    func testAnInversePoleFigureAgreesWithItsKeyInTheKitsSetting() throws {
        let turned = Orientations(quaternions: Directions().prefix(40).enumerated().map { n, axis in
            Rotation.fromAxisAngle(axis, Double(n * 9), degrees: true).q
        }, symmetry: .ci)
        for laue in LaueClass.allCases {
            for setting in [ThreeBarMSetting.threeBarOneM, .threeBarMOne] {
                let crystal = CrystalFrame(laueClass: laue, setting: setting), key = OrientationKey(crystal)
                let figure = OrientationFigure.inversePole(turned, direction: Vector3.x, name: "X", crystal: crystal, content: .points)
                XCTAssertEqual(figure.points.count, 40)
                XCTAssertEqual(figure.region.corners, key.region.corners)
                for (point, q) in zip(figure.points, turned.quaternions) {
                    let place = try XCTUnwrap(key.place(of: Rotation(q) * Vector3.x))
                    XCTAssertLessThan(distance(point, place), 1e-6, "\(laue) \(setting)")
                }
            }
        }
    }

    /// {110} of a monoclinic cell with b unique is (110), (1-10) and their opposites; every pole is the normal of one of them.
    func testAMonoclinicFamilyHoldsOnlyPlanesOfTheCrystal() throws {
        let cell = CrystalLattice(a: 5.2, b: 5.2, c: 5.3, alpha: 90, beta: 110, gamma: 90)
        let normals = [[1, 1, 0], [1, -1, 0], [-1, 1, 0], [-1, -1, 0]].map { Miller(hkl: [vector($0)], lattice: cell).xyz[0] }.map(Vector3.unit)
        let tilt = Rotation.fromAxisAngle(SIMD3(1, 2, 0.5), 33, degrees: true), one = Orientations(quaternions: [tilt.q], symmetry: .ci)
        let expected = normals.map { tilt.inverse * $0 }.filter { $0.z >= 0 }.map(SphereRegion.place)
        let figure = try OrientationFigure.pole(one, family: [1, 1, 0], lattice: cell, crystal: CrystalFrame(laueClass: .twoOverM), content: .points)
        XCTAssertEqual(figure.points.count, expected.count)
        for place in expected { XCTAssertTrue(figure.points.contains { distance($0, place) < 1e-9 }) }
        // In orix's frame the twofold axis is along c, where this cell has none: refused, not drawn wrong.
        let orixs = Orientations(quaternions: [tilt.q], symmetry: .named("2/m")!)
        XCTAssertThrowsError(try OrientationFigure.pole(orixs, family: [1, 1, 0], lattice: cell)) {
            XCTAssertEqual($0 as? CrystalFrame.Refusal, .monoclinicAxis)
        }
    }

    /// The {10-10} poles of a -3m crystal in the kit's default setting are the lattice's own, not turned by the 30 degrees between settings.
    func testAThreeBarMFamilyLiesOnItsLattice() throws {
        let corundum = CrystalLattice(a: 4.76, b: 4.76, c: 12.99, alpha: 90, beta: 90, gamma: 120), one = Orientations(quaternions: [SIMD4(1, 0, 0, 0)], symmetry: .ci)
        let figure = try OrientationFigure.pole(one, family: [1, 0, -1, 0], lattice: corundum, crystal: CrystalFrame(laueClass: .threeBarM), content: .points)
        XCTAssertEqual(figure.points.count, 6)
        let normal = Vector3.unit(try Miller(hkil: [SIMD4(1, 0, -1, 0)], lattice: corundum).xyz[0])
        XCTAssertTrue(figure.points.contains { distance($0, SphereRegion.place(of: normal)) < 1e-9 })
    }

    /// Points of a map without an orientation (zero or not a number) are neither drawn nor counted.
    func testUnindexedPointsAreLeftOut() throws {
        let some = Orientations(quaternions: [SIMD4(1, 0, 0, 0), SIMD4(repeating: .nan), .zero], symmetry: .oh)
        for content in [OrientationFigure.Content.points, .density()] {
            let inverse = OrientationFigure.inversePole(some, direction: Vector3.z, name: "Z", content: content)
            XCTAssertEqual(inverse.totalOrientations, 1)
            XCTAssertTrue(inverse.points.allSatisfy { $0.x.isFinite && $0.y.isFinite })
            XCTAssertEqual(try OrientationFigure.pole(some, family: [1, 1, 1], lattice: .defaultLattice(system: "cubic"), content: content).totalOrientations, 1)
        }
        XCTAssertEqual(OrientationFigure.inversePole(some, direction: Vector3.z, name: "Z").density?.value(at: SIMD3(.nan, 0, 1)), 0)
    }

    func testALargeMapIsSampledAndSaysSo() throws {
        let count = 20_000
        let many = Orientations(quaternions: Directions().prefix(count).map { SIMD4(1, $0.x, $0.y, $0.z) / 2.0.squareRoot() }, symmetry: .oh)
        let figure = OrientationFigure.inversePole(many, direction: Vector3.z, name: "Z", content: .points)
        XCTAssertEqual(figure.points.count, OrientationFigure.pointLimit)
        XCTAssertEqual(figure.shownOrientations, OrientationFigure.pointLimit)
        XCTAssertTrue(figure.pointCaption.contains(" of "))
        XCTAssertEqual(OrientationFigure.sampled(many, limit: 500).quaternions, OrientationFigure.sampled(many, limit: 500).quaternions)
        XCTAssertEqual(Set(OrientationFigure.sampled(many, limit: 5000).quaternions).count, 5000)
    }

    func testNoOrientationsDrawAnEmptyFigure() throws {
        let none = Orientations(quaternions: [], symmetry: .oh)
        for content in [OrientationFigure.Content.density(), .points] {
            let figure = try OrientationFigure.pole(none, family: [1, 1, 1], lattice: .defaultLattice(system: "cubic"), content: content)
            XCTAssertTrue(figure.points.isEmpty)
            XCTAssertEqual(figure.density?.peak ?? 0, 0)
            if figure.density != nil { XCTAssertNotNil(figure.raster(lut: Colormaps.lutRGBA(.inferno, count: 256), side: 32)) }
        }
        XCTAssertThrowsError(try OrientationFigure.pole(none, family: [1, 1], lattice: .defaultLattice(system: "cubic")))
    }
}
