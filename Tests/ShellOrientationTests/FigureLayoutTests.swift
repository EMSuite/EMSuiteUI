//
//  FigureLayoutTests.swift
//  Role: regions, corner names in any room, the misorientation histogram and the exported figures.
//

import DiffractoCore
import DiffractoOrientation
import Foundation
@testable import ShellExport
@testable import ShellOrientation
import ShellMetal
import XCTest

nonisolated final class FigureLayoutTests: XCTestCase {
    private var regions: [(String, SphereRegion)] {
        laueNames.map { ($0, SphereRegion.sector(PointGroup.named($0)!)) }
            + SampleAxes.Side.allCases.map { ("hemisphere, X \($0)", .hemisphere(SampleAxes(x: $0, xName: "RD", yName: "TD"))) }
            + LaueClass.allCases.map { ("kit \($0)", OrientationKey(laueClass: $0).region) }
    }

    // MARK: Regions

    func testOutlinesAreFineClosedAndInsideTheirRegion() {
        for (name, region) in regions {
            XCTAssertGreaterThan(region.outline.count, 20, name)
            XCTAssertLessThan(region.outline.count, 700, name)
            for (a, b) in zip(region.outline, region.outline.dropFirst() + region.outline.prefix(1)) {
                XCTAssertLessThan(distance(a, b), 0.03, "\(name): a gap in the outline")
                XCTAssertGreaterThan(distance(a, b), 1e-6, "\(name): a point twice")
            }
            XCTAssertNotNil(region.direction(at: SphereRegion.place(of: region.middle)), "\(name): the arrow keys start in the middle")
            for corner in region.corners where corner.placement == .outside {
                XCTAssertLessThan(region.outline.map { distance($0, corner.place) }.min()!, 0.02, "\(name) \(corner.text)")
            }
        }
    }

    func testAPlaceBeyondTheEdgeGoesToTheNearestInside() {
        for (name, region) in regions {
            for a in stride(from: -1.4, through: 1.4, by: 0.1) {
                for b in stride(from: -1.4, through: 1.4, by: 0.1) {
                    let place = SIMD2(a, b), nearest = region.nearestPlace(to: place)
                    XCTAssertNotNil(region.direction(at: nearest), "\(name) \(place)")
                    if region.direction(at: place) != nil { XCTAssertLessThan(distance(place, nearest), 1e-6, name) }
                }
            }
        }
    }

    func testALineIsCutAtTheEdge() {
        let disk = SphereRegion.hemisphere()
        let parts = disk.clipped([SIMD2(-2, 0), SIMD2(2, 0)])
        XCTAssertEqual(parts.count, 1)
        XCTAssertEqual(parts[0].first!.x, -1, accuracy: 1e-6)
        XCTAssertEqual(parts[0].last!.x, 1, accuracy: 1e-6)
        XCTAssertTrue(disk.clipped([SIMD2(2, 0), SIMD2(3, 0)]).isEmpty)
        XCTAssertTrue(disk.clipped([]).isEmpty)
    }

    // MARK: Names

    /// The small key under or beside a map: every name stays, clear of the colours and of each other, and a line of names above and below is all
    /// they take from the height.
    func testTheSmallKeyKeepsItsNamesInARoomsStrip() {
        for laue in LaueClass.allCases {
            for setting in ThreeBarMSetting.allCases {
                var region = OrientationKey(laueClass: laue, setting: setting).region
                region.corners.removeAll { $0.placement == .inside }
                // Caption-sized names: a digit 6.6 points wide, a line 13 high; a bar takes no width of its own.
                let sizes = region.corners.map { CGSize(width: 6.6 * Double($0.text.count), height: 13) }
                for room in [CGSize(width: 4000, height: 66), CGSize(width: 4000, height: 84), CGSize(width: 160, height: 140)] {
                    let fit = FigureFit(region, sizes: sizes, in: room, gap: 2), place = "\(laue) \(setting) \(room.height) pt"
                    XCTAssertTrue(fit.showsNames, place)
                    // Exactly: a view that is a millionth of a point too high does not fit a strip of that height.
                    XCTAssertLessThanOrEqual(fit.used.width, room.width, place)
                    XCTAssertLessThanOrEqual(fit.used.height, room.height, place)
                    if room.width > 1000 { XCTAssertGreaterThanOrEqual(fit.picture.height, room.height - 32, place) }
                    let outline = region.outline.map(fit.point)
                    for (n, frame) in fit.labels.enumerated() {
                        XCTAssertFalse(FigureFit.touches(outline, frame), "\(place): \(region.corners[n].text)")
                        for other in fit.labels.dropFirst(n + 1) { XCTAssertFalse(frame.intersects(other), place) }
                    }
                }
            }
        }
    }

    /// From a phone-sized legend to a full pane, from small to the largest text: names inside the room, clear of the figure and each other.
    func testNamesNeverCoverTheFigureOrEachOther() {
        for (name, region) in regions {
            for room in [CGSize(width: 160, height: 130), CGSize(width: 320, height: 320), CGSize(width: 900, height: 500), CGSize(width: 300, height: 800)] {
                for type in [11.0, 17, 28] {
                    let sizes = region.corners.map { CGSize(width: Double($0.text.count) * 0.6 * type, height: 1.2 * type) }
                    let fit = FigureFit(region, sizes: sizes, in: room)
                    let place = "\(name) in \(room.width) x \(room.height), \(type) pt"
                    let whole = CGRect(origin: .zero, size: room).insetBy(dx: -0.01, dy: -0.01)
                    XCTAssertTrue(whole.contains(fit.picture), place)
                    XCTAssertGreaterThan(max(fit.picture.width / room.width, fit.picture.height / room.height), 0.4, place)
                    // Only a legend-sized room does without the names at the corners; the view lists them under the figure there.
                    XCTAssertTrue(fit.showsNames || (room.width < 200 && type > 11), place)
                    let outline = region.outline.map(fit.point)
                    for (n, frame) in fit.labels.enumerated() {
                        XCTAssertTrue(whole.contains(frame), "\(place): \(region.corners[n].text) at \(frame)")
                        for other in fit.labels.dropFirst(n + 1) { XCTAssertFalse(frame.intersects(other), place) }
                        guard region.corners[n].placement == .outside else { continue }
                        XCTAssertFalse(FigureFit.touches(outline, frame), "\(place): \(region.corners[n].text) on the figure")
                        let corner = fit.point(region.corners[n].place)
                        let reach = max(abs(frame.midX - corner.x) - frame.width / 2, abs(frame.midY - corner.y) - frame.height / 2)
                        XCTAssertLessThan(reach, 40, "\(place): \(region.corners[n].text) far from its corner")
                    }
                }
            }
        }
    }

    func testScreenAndPlaneAreEachOthersInverse() {
        let fit = FigureFit(.hemisphere(), sizes: [CGSize(width: 10, height: 12), CGSize(width: 10, height: 12)], in: CGSize(width: 300, height: 260))
        let place = SIMD2(0.3, -0.6), back = fit.place(fit.point(place))
        XCTAssertLessThan(distance(place, back), 1e-9)
        XCTAssertLessThan(fit.point(SIMD2(0, 1)).y, fit.point(SIMD2(0, -1)).y, "Y points up")
        XCTAssertEqual(FigureFit(.hemisphere(), sizes: [], in: .zero).picture.width, 0, accuracy: 1e-6)
    }

    // MARK: Misorientations

    func testHistogramSharesAndLimits() {
        let h = MisorientationHistogram(angles: [0.5, 1, 3, 14.9, 15, 40, 60, 62.8, .nan], binWidth: 5, lowest: 1, random: [10, 40, 45, 50])
        XCTAssertEqual(h.total, 7)
        XCTAssertEqual(h.bins.first?.range, 0..<5)
        XCTAssertEqual(h.bins.last?.range, 60..<65)
        XCTAssertEqual(h.bins.map(\.count), [2, 0, 1, 1, 0, 0, 0, 0, 1, 0, 0, 0, 2])
        XCTAssertEqual(h.bins.map(\.percent).reduce(0, +), 100, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(h.highAnglePercent), 400.0 / 7, accuracy: 1e-9)
        XCTAssertEqual(h.random?.reduce(0, +) ?? 0, 100, accuracy: 1e-9)
        XCTAssertEqual(h.bin(at: 61)?.count, 2)
        XCTAssertFalse(h.bins[2].isHighAngle)
        XCTAssertTrue(h.bins[3].isHighAngle)
    }

    func testHistogramOfNothingAndOfTheEnds() {
        let none = MisorientationHistogram(angles: [])
        XCTAssertEqual(none.total, 0)
        XCTAssertNil(none.highAnglePercent)
        XCTAssertEqual(none.bins.count, 1)
        XCTAssertEqual(none.spokenSummary, "no boundaries")
        // An angle on the last edge is counted, in a bin of its own.
        XCTAssertEqual(MisorientationHistogram(angles: [0, 60], binWidth: 2).total, 2)
        XCTAssertEqual(MisorientationHistogram(angles: [180], binWidth: 2).total, 1)
        let beyond = MisorientationHistogram(angles: [200, 20])
        XCTAssertEqual(beyond.total, 1)
        XCTAssertEqual(beyond.highAnglePercent, 100)
        XCTAssertTrue(beyond.spokenSummary.hasPrefix("1 boundary,"))
        XCTAssertEqual(MisorientationHistogram(angles: [5], binWidth: .nan).binWidth, 2.5)
    }

    // MARK: Exports

    func testExportedFiguresStayOnThePage() throws {
        let texture = try Reference.load().textures[0], lut = Colormaps.lutRGBA(.inferno, count: 256)
        let poles = try [[1, 0, 0], [1, 1, 0], [1, 1, 1]].map { try OrientationFigure.pole(texture.orientations, family: $0, lattice: texture.cell) }
        let points = try OrientationFigure.inversePole(texture.orientations, direction: SIMD3(0, 0, 1), name: "Z", content: .points)
        let angles = Directions().prefix(3000).map { 30 + 30 * $0.z }
        let scenes: [(String, FigureScene)] = [
            ("pole-figures", OrientationScene.figures(poles, title: "Rolling texture", lut: lut, style: FigureStyle(width: .mm140))),
            ("points", OrientationScene.figures([points], title: "Points", lut: lut)),
            ("misorientations", OrientationScene.misorientations(MisorientationHistogram(angles: angles, random: angles.map { $0 * 0.9 }), title: "Boundaries")),
        ] + laueNames.map { ("key-" + $0.replacingOccurrences(of: "/", with: "_"), OrientationScene.key(OrientationKey(PointGroup.named($0)!), title: $0)) }
        for (name, scene) in scenes {
            XCTAssertGreaterThan(scene.heightMM, 20, name)
            for layer in scene.layers {
                var used: [FigurePoint] = []
                switch layer {
                case .path(let path): used = path.points
                case .markers(let markers): used = markers.centers
                case .text(let text): used = [text.origin]
                case .raster(_, let frame): used = [FigurePoint(x: frame.x, y: frame.y), FigurePoint(x: frame.x + frame.width, y: frame.y + frame.height)]
                default: break
                }
                for p in used {
                    XCTAssertTrue(p.x >= -0.1 && p.x <= scene.widthPoints + 0.1 && p.y >= -0.1 && p.y <= scene.heightPoints + 0.1, "\(name): \(p)")
                }
            }
            // The drawings themselves, for looking at: SHELL_ORIENTATION_OUT names a folder.
            if let folder = ProcessInfo.processInfo.environment["SHELL_ORIENTATION_OUT"] {
                let svg = FigureRenderer.svg(scene, metadata: FigureMetadata(title: name, creator: "ShellOrientationTests"))
                try svg.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".svg"), atomically: true, encoding: .utf8)
            }
        }
    }

    /// A layout is asked how high it wants to be and is then given that height: the names stay where they were. In any other height it stays
    /// inside to half a point, unless the list of names alone takes more than two thirds.
    func testTheHeightAskedForIsTheHeightUsed() {
        var listed = 0, named = 0
        for name in laueNames {
            let region = SphereRegion.sector(PointGroup.named(name)!)
            for text in [12.0, 16, 23, 40] {
                let names = region.corners.map { CGSize(width: Double($0.text.count) * text * 0.55, height: text * 1.2) }
                let list = CGSize(width: 20 + (names.map(\.width).max() ?? 0), height: Double(names.count) * (text * 1.2 + 4) - 4)
                for width in stride(from: 90.0, through: 460, by: 17) {
                    let free = FigurePlacement(region, names: names, list: list, width: width, height: nil)
                    XCTAssertEqual(FigurePlacement(region, names: names, list: list, width: width, height: free.height), free)
                    XCTAssertEqual(free.listsNames, !free.fit.showsNames)
                    if free.listsNames { listed += 1 } else { named += 1 }
                    for height in [150.0, 300, 600] where Int(width) % 4 == 0 {
                        let given = FigurePlacement(region, names: names, list: list, width: width, height: height)
                        XCTAssertEqual(given.listsNames, !given.fit.showsNames)
                        XCTAssertLessThanOrEqual(given.height, max(height + 0.5, height / 3 + FigurePlacement.listGap + list.height + 1e-6), "\(name) \(text) \(width) \(height)")
                    }
                }
            }
        }
        XCTAssertGreaterThan(listed, 50)
        XCTAssertGreaterThan(named, 100)
    }

    /// A key as part of a map's figure stays between its corner and `below`, inside its width, and names what the key alone names.
    func testAKeyIsPartOfAnotherFigure() {
        let style = FigureStyle(width: .mm90)
        for laue in LaueClass.allCases {
            let key = OrientationKey(laueClass: laue), made = OrientationScene.parts(of: key, at: FigurePoint(x: 12, y: 300), side: 85, style: style)
            XCTAssertGreaterThan(made.below, 330, "\(laue)")
            XCTAssertLessThanOrEqual(made.below, 385.01, "\(laue)")
            var names: [String] = []
            for layer in made.layers {
                switch layer {
                case .text(let text): names.append(text.string)
                case .raster(_, let frame):
                    XCTAssertGreaterThanOrEqual(frame.x, 12, "\(laue)")
                    XCTAssertLessThanOrEqual(frame.x + frame.width, 97.01, "\(laue)")
                    XCTAssertGreaterThanOrEqual(frame.y, 300, "\(laue)")
                    XCTAssertLessThanOrEqual(frame.y + frame.height, made.below, "\(laue)")
                default: break
                }
            }
            XCTAssertEqual(names, key.region.corners.map(\.text), "\(laue)")
        }
    }

    /// Pictures of keys are kept under `id`, so two keys with other colours must not share one.
    func testKeysWithOtherColoursHaveOtherNames() {
        var rasters: [String: SphereRaster] = [:]
        for laue in LaueClass.allCases {
            for setting in ThreeBarMSetting.allCases {
                let key = OrientationKey(laueClass: laue, setting: setting), raster = key.raster(side: 48)
                if let other = rasters[key.id] { XCTAssertEqual(other, raster, "\(laue) \(setting)") }
                rasters[key.id] = raster
            }
        }
        for name in laueNames {
            let key = OrientationKey(PointGroup.named(name)!), raster = key.raster(side: 48)
            if let other = rasters[key.id] { XCTAssertEqual(other, raster, name) }
            rasters[key.id] = raster
        }
    }
}
