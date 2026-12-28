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
         try OrientationFigure.inversePole(texture.orientations, direction: vector(texture.axis), name: "Z", lattice: texture.cell, content: content))
    }

    // MARK: Python's numbers

    /// Smoothed on the sphere pole by pole, with orix's poles and symmetry: the gathering in cells and the grid may take 1 % of it.
    func testTheDensityIsTheSumOverOrixsPoles() throws {
        for texture in try Reference.load().textures {
            let (pole, inverse) = try figures(texture)
            for (field, directions, densities) in [(pole.density!, texture.poleDirections, texture.poleDensities),
                                                   (inverse.density!, texture.inverseDirections, texture.inverseDensities)] {
                for (direction, density) in zip(directions, densities) {
                    XCTAssertEqual(field.value(at: vector(direction)), density, accuracy: 0.01 * max(density, 1), "\(texture.group) \(direction)")
                }
                XCTAssertGreaterThan(field.peak, 0.99 * densities.max()!)
            }
        }
    }

    /// orix smooths by 5 bins of azimuth and 5 of the cosine of the tilt. 53 degrees from the middle both are 4 degrees on the sphere, and its
    /// density is this one with 4 degrees, but for the bins growing narrower or lower over the kernel's reach: up to 0.06 here.
    func testTheDensityIsOrixsWhereItsBinsAreSquare() throws {
        for texture in try Reference.load().textures {
            let field = try XCTUnwrap(figures(texture, .density(sigma: 4)).pole.density)
            for (direction, density) in zip(texture.squareBins, texture.squareBinDensities) {
                XCTAssertEqual(field.value(at: vector(direction)), density, accuracy: 0.08 * max(density, 1), "\(texture.group) \(direction)")
            }
        }
    }

    func testPointsLieWhereOrixPutsThem() throws {
        for texture in try Reference.load().textures {
            var few = texture.orientations
            few.quaternions = Array(few.quaternions.prefix(3))
            let pole = try OrientationFigure.pole(few, family: texture.family, lattice: texture.cell, content: .points)
            let inverse = try OrientationFigure.inversePole(few, direction: vector(texture.axis), name: "Z", content: .points)
            for (made, expected) in [(pole.points, texture.polePoints), (inverse.points, texture.inversePolePoints)] {
                XCTAssertEqual(made.count, expected.count)
                for point in expected { XCTAssertTrue(made.contains { distance($0, SIMD2(point[0], point[1])) < 1e-6 }) }
            }
            XCTAssertEqual(pole.pointCaption, "3 orientations")
        }
    }

    // MARK: What a texture is

    /// One direction alone: the kernel's height, which is known, falling off as a normal distribution of its width.
    func testOneDirectionIsTheKernel() {
        for (sigma, tilt) in [(5.0, 0.0), (5, 3), (5, 18), (5, 90), (1, 40), (12, 70)] {
            let axis = Vector3.fromPolar(azimuth: 0.7, polar: tilt * .pi / 180), width = sigma * .pi / 180, height = 1 / (width * width)
            let field = DensityField([axis], in: .hemisphere(), sigma: sigma)
            XCTAssertEqual(field.peak, height, accuracy: 0.005 * height)
            XCTAssertLessThan(min(Vector3.angle(field.peakDirection!, axis), Vector3.angle(field.peakDirection!, -axis)), 0.02 * width)
            let beside = Rotation.fromAxisAngle(Vector3.unit(SIMD3(-axis.y, axis.x, axis.x * axis.y + 0.001)), sigma, degrees: true) * axis
            // All round it alike: a pole beside the middle is a round spot, not orix's hourglass.
            for turn in stride(from: 0.0, to: 360, by: 30) {
                let around = Rotation.fromAxisAngle(axis, turn, degrees: true) * beside, expected = height * exp((Vector3.dot(around, axis) - 1) * height)
                XCTAssertEqual(field.value(at: around), expected, accuracy: 0.005 * height, "\(sigma) \(tilt) \(turn)")
            }
        }
    }

    /// 60 000 directions spread evenly over the sphere, as a sample without texture has them, read 1 up to the border in the pole figure and
    /// in all eleven sectors. orix's bins read 0.5 to 1.25 along m-3m's curved side.
    func testNoTextureIsOneEverywhere() {
        let count = 60_000
        // The Fibonacci lattice: no random numbers, so no noise of theirs.
        let turn = Double.pi * (3 - 5.0.squareRoot())
        let even = (0..<count).map { n -> SIMD3<Double> in
            let place = Double(n) + 0.5, z = 1 - 2 * place / Double(count), azimuth = Double(n) * turn
            return Vector3.fromPolar(azimuth: azimuth, polar: acos(z))
        }
        for name in laueNames {
            let laue = PointGroup.named(name)!, region = SphereRegion.sector(laue), field = DensityField(even, symmetry: laue, in: region)
            XCTAssertEqual(field.peak, 1, accuracy: 0.02, name)
            let places = Directions().prefix(300).map { laue.projectToFundamentalSector([$0])[0] }
                + region.outline.map { region.nearestDirection(to: $0) }
            for direction in places { XCTAssertEqual(field.value(at: direction), 1, accuracy: 0.02, "\(name) \(direction)") }
        }
        let field = DensityField(even, in: .hemisphere())
        for direction in Directions().prefix(300) { XCTAssertEqual(field.value(at: direction), 1, accuracy: 0.02) }
    }

    /// The five {100} poles of a cube texture are one pole seen five times. orix reads 4.7 in the middle and 26 at the rim.
    func testAPoleReadsTheSameInTheMiddleAndAtTheRim() throws {
        let cube = scattered(round: Vector3.z, 0, symmetry: .oh), cell = CrystalLattice.defaultLattice(system: "cubic")
        let field = try XCTUnwrap(OrientationFigure.pole(cube, family: [1, 0, 0], lattice: cell).density), middle = field.value(at: Vector3.z)
        for rim in [Vector3.x, -Vector3.x, Vector3.y, -Vector3.y] { XCTAssertEqual(field.value(at: rim), middle, accuracy: 0.1 * middle) }
    }

    /// Nothing, or nothing that can be used, is no density and no place.
    func testNoDirectionsAreNoDensity() {
        for none in [[], [SIMD3<Double>.zero], [SIMD3(.nan, 0, 1)]] {
            let field = DensityField(none, symmetry: .oh, in: .sector(PointGroup.oh))
            XCTAssertEqual(field.peak, 0)
            XCTAssertNil(field.peakDirection)
            XCTAssertEqual(field.value(at: Vector3.z), 0)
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

    /// The line under a figure names the direction the texture was made with, near the middle too, where the maximum of orix's bins is
    /// drawn at [001] for all of [103], [104], [105] and [115]. The density it prints is the one the probe reads there.
    func testTheSummaryNamesTheTexturesOwnDirection() throws {
        let titanium = CrystalLattice(a: 2.95, b: 2.95, c: 4.684, alpha: 90, beta: 90, gamma: 120)
        func tilt(_ h: Double, _ l: Double) -> Double { atan2(h, l) * 180 / .pi }
        let alongX = SIMD3(0.0, -1, 0), alongXY = SIMD3(1.0, -1, 0), diagonal = 2.0.squareRoot()
        let cases: [(SIMD3<Double>, Double, PointGroup, CrystalLattice?, String)] = [
            (Vector3.z, 0, .oh, nil, "[001]"), (alongX, tilt(1, 5), .oh, nil, "[105]"), (alongX, tilt(1, 4), .oh, nil, "[104]"),
            (alongX, tilt(1, 3), .oh, nil, "[103]"), (alongX, tilt(1, 2), .oh, nil, "[102]"), (alongX, 45, .oh, nil, "[101]"),
            (alongXY, tilt(diagonal, 5), .oh, nil, "[115]"), (alongXY, tilt(diagonal, 1), .oh, nil, "[111]"),
            (Vector3.z, 0, .d6h, titanium, "[0001]"), (alongX, 90, .d6h, titanium, "[21\u{0305}1\u{0305}0]"),
        ]
        for (axis, angle, group, lattice, name) in cases {
            let figure = try OrientationFigure.inversePole(scattered(round: axis, angle, symmetry: group), direction: Vector3.z, name: "Z", lattice: lattice)
            XCTAssertTrue(figure.summary.hasSuffix(" at \(name)"), "\(figure.summary), made as \(name)")
            let density = try XCTUnwrap(figure.density)
            XCTAssertEqual(density.value(at: density.peakDirection!), density.peak, accuracy: 1e-6)
        }
    }

    /// A basal pole tilted a little, as in rolled magnesium and titanium, is found where it is.
    func testTheStrongestPlaceOfATiltedPole() throws {
        let titanium = CrystalLattice(a: 2.95, b: 2.95, c: 4.684, alpha: 90, beta: 90, gamma: 120)
        for tilt in [5.0, 10, 15, 20, 25] {
            let texture = scattered(round: Vector3.x, tilt, symmetry: .d6h)
            let field = try XCTUnwrap(OrientationFigure.pole(texture, family: [0, 0, 0, 1], lattice: titanium).density)
            let own = Rotation.fromAxisAngle(Vector3.x, tilt, degrees: true).inverse * Vector3.z
            XCTAssertLessThan(Vector3.angle(field.peakDirection!, own) * 180 / .pi, 1)
        }
    }

    func testTheCaptionSaysHowTheDensityWasMade() throws {
        let cube = scattered(round: Vector3.z, 0, symmetry: .oh), cell = CrystalLattice.defaultLattice(system: "cubic")
        let pole = try OrientationFigure.pole(cube, family: [1, 0, 0], lattice: cell)
        XCTAssertEqual(OrientationFigure.caption([pole], contours: false), "\(3000.formatted()) orientations, smoothed by 5° on the sphere")
        XCTAssertTrue(try XCTUnwrap(OrientationFigure.caption([pole], contours: true)).contains(", contours at 1, 2, 4, 8, 16"))
        XCTAssertNil(OrientationFigure.caption([try .inversePole(cube, direction: Vector3.z, name: "Z", content: .points)], contours: true))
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
                let figure = try OrientationFigure.inversePole(turned, direction: Vector3.x, name: "X", crystal: crystal, content: .points)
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
            XCTAssertEqual($0 as? CrystalFrame.Refusal, .cellLacksSymmetry)
        }
        XCTAssertThrowsError(try OrientationFigure.inversePole(orixs, direction: Vector3.z, name: "Z", lattice: cell))
        // Neither does any other cell under a symmetry it lacks; a cell measured a little off its symmetry is drawn.
        let rhombohedral = CrystalLattice(a: 5, b: 5, c: 5, alpha: 55, beta: 55, gamma: 55), nearly = CrystalLattice(a: 4.05, b: 4.06, c: 4.05, alpha: 90, beta: 90.1, gamma: 90)
        XCTAssertThrowsError(try OrientationFigure.pole(one, family: [1, 0, 0], lattice: rhombohedral, crystal: CrystalFrame(laueClass: .threeBarM)))
        for (a, b, c) in [(4.0, 5.0, 6.0), (4, 4, 5.8), (5.09, 6.74, 4.52)] {
            let unlike = CrystalLattice(a: a, b: b, c: c, alpha: 90, beta: 90, gamma: 90)
            XCTAssertThrowsError(try OrientationFigure.pole(one, family: [1, 1, 0], lattice: unlike, crystal: CrystalFrame(PointGroup.oh)), "\(a) \(b) \(c)")
        }
        XCTAssertNoThrow(try OrientationFigure.pole(one, family: [1, 0, 0], lattice: nearly, crystal: CrystalFrame(PointGroup.oh)))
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
            let inverse = try OrientationFigure.inversePole(some, direction: Vector3.z, name: "Z", content: content)
            XCTAssertEqual(inverse.totalOrientations, 1)
            XCTAssertTrue(inverse.points.allSatisfy { $0.x.isFinite && $0.y.isFinite })
            XCTAssertEqual(try OrientationFigure.pole(some, family: [1, 1, 1], lattice: .defaultLattice(system: "cubic"), content: content).totalOrientations, 1)
        }
        XCTAssertEqual(try OrientationFigure.inversePole(some, direction: Vector3.z, name: "Z").density?.value(at: SIMD3(.nan, 0, 1)), 0)
    }

    func testALargeMapIsSampledAndSaysSo() throws {
        let count = 20_000
        let many = Orientations(quaternions: Directions().prefix(count).map { SIMD4(1, $0.x, $0.y, $0.z) / 2.0.squareRoot() }, symmetry: .oh)
        let figure = try OrientationFigure.inversePole(many, direction: Vector3.z, name: "Z", content: .points)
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
