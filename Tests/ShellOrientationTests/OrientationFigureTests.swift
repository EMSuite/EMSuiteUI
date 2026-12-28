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

    /// With nothing probed the line under a figure names the strongest place, and that place reads the top of the scale.
    func testTheSummaryNamesTheStrongestPlace() throws {
        for texture in try Reference.load().textures {
            for figure in [try figures(texture).pole, try figures(texture).inverse] {
                let field = try XCTUnwrap(figure.density), direction = try XCTUnwrap(field.peakDirection)
                XCTAssertEqual(field.value(at: direction), field.peak, accuracy: 0.03 * field.peak)
                let reading = try XCTUnwrap(figure.reading(at: SphereRegion.place(of: direction)))
                XCTAssertTrue(figure.summary.hasSuffix(reading.place), figure.summary)
            }
        }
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
