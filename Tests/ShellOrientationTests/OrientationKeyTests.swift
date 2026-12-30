//
//  OrientationKeyTests.swift
//  Role: the colour keys against orix and pyxem: colours, corners, names; and that the key a map is drawn beside is the map's own.
//

import DiffractoCore
import DiffractoOrientation
@testable import ShellOrientation
import XCTest

nonisolated final class OrientationKeyTests: XCTestCase {
    func testColoursAreOrixs() throws {
        let reference = try Reference.load()
        XCTAssertEqual(Set(reference.keys.keys), Set(laueNames))
        for (name, expected) in reference.keys {
            let key = OrientationKey(try XCTUnwrap(PointGroup.named(name)))
            for (direction, colour) in zip(expected.directions, expected.colours) {
                let made = key.colour(of: vector(direction))
                for channel in 0..<3 { XCTAssertEqual(made[channel], colour[channel], accuracy: 1e-7, "\(name) \(direction)") }
            }
        }
    }

    /// A map is painted by its point group, not by the Laue group: the key of every group orix has shows the map's colours under the group's
    /// Laue symbol. Red before: "m", whose Laue group orix leaves without a name, was called "-1".
    func testEveryPointGroupsKeyIsItsMaps() throws {
        for group in PointGroup.groups + ["2", "m", "32"].compactMap(PointGroup.named) {
            let key = OrientationKey(group), kit = DirectionColorKeyTSL(group), name = group.name ?? ""
            XCTAssertEqual(key.laueSymbol, PointGroup.laueClassName(name), name)
            for n in 0..<100 {
                let z = 1 - (Double(n) + 0.5) / 50, turn = 2.4 * Double(n), r = (1 - z * z).squareRoot()
                let direction = SIMD3(r * cos(turn), r * sin(turn), z)
                let shown = key.colour(of: direction), painted = kit.color(of: [direction])[0]
                for channel in 0..<3 { XCTAssertEqual(shown[channel], painted[channel], accuracy: 1e-12, "\(name) \(direction)") }
                // A dot on the key stands on its colours; only three groups whose sector is another one's leave some directions without a dot.
                guard let place = key.place(of: direction) else { XCTAssertTrue(["312", "211", "m11"].contains(name), "\(name) \(direction)"); continue }
                let near = SphereRegion.place(of: key.region.nearestDirection(to: place)) - place
                XCTAssertLessThan((near * near).sum(), 1e-4, "\(name) \(direction)")
            }
        }
    }

    func testCornersAreNamedAndPlacedAsPyxemDoes() throws {
        for (name, expected) in try Reference.load().keys {
            let corners = SphereRegion.sector(try XCTUnwrap(PointGroup.named(name))).corners
            for (n, indices) in expected.labels.enumerated() {
                XCTAssertEqual(corners[n].text, MillerText.text(indices), name)
                XCTAssertLessThan(distance(corners[n].place, SIMD2(expected.corners[n][0], expected.corners[n][1])), 1e-9, name)
            }
        }
        // orix names two corners of 2/m and none of -1; the rest is ours.
        XCTAssertEqual(SphereRegion.sector(.named("2/m")!).corners.map(\.text), ["[100]", "[1\u{0305}00]", "[001]"])
        XCTAssertEqual(SphereRegion.sector(.named("-1")!).corners.map(\.text), ["[100]", "(001)"])
    }

    /// The colours of a 4DSTEM map are `CrystalOrientationSymmetry.ipfColor` in the kit's own crystal frame; the key must agree there.
    func testAKeyInTheKitsSettingIsTheMapsOwn() throws {
        for laue in LaueClass.allCases {
            for setting in [ThreeBarMSetting.threeBarOneM, .threeBarMOne] {
                let key = OrientationKey(laueClass: laue, setting: setting), map = CrystalOrientationSymmetry(laueClass: laue, setting: setting)
                for direction in Directions().prefix(60) {
                    let expected = try map.ipfColor(direction: direction, key: .orix), made = key.colour(of: direction)
                    for channel in 0..<3 { XCTAssertEqual(made[channel], Double(expected[channel]), accuracy: 2e-6, "\(laue) \(setting)") }
                }
            }
        }
    }

    func testTheMonoclinicKeyOfTheKitsSettingNamesItsUniqueAxisB() {
        let texts = OrientationKey(laueClass: .twoOverM).region.corners.map(\.text)
        XCTAssertEqual(texts, ["(001)", "(001\u{0305})", "[010]"])
    }

    /// A touched place gives a direction whose colour is the pixel's and whose own place is where the finger is.
    func testPlaceAndDirectionAreEachOthersInverse() throws {
        var keys = laueNames.map { OrientationKey(PointGroup.named($0)!) }
        keys += LaueClass.allCases.map { OrientationKey(laueClass: $0) }
        for key in keys {
            var tried = 0
            for direction in Directions().prefix(80) {
                let place = try XCTUnwrap(key.place(of: direction))
                guard let back = key.direction(at: place) else { XCTFail("\(key.laueSymbol): folded outside the sector"); continue }
                XCTAssertLessThan(distance(try XCTUnwrap(key.place(of: back)), place), 1e-6, key.laueSymbol)
                let a = key.colour(of: direction), b = key.colour(of: back)
                XCTAssertLessThan(((a - b) * (a - b)).sum(), 1e-9, key.laueSymbol)
                tried += 1
            }
            XCTAssertGreaterThan(tried, 60)
        }
        XCTAssertNil(OrientationKey(.oh).place(of: .zero))
        XCTAssertNil(OrientationKey(.oh).place(of: SIMD3(.nan, 0, 1)))
        XCTAssertNil(OrientationKey(.oh).direction(at: SIMD2(-0.3, 0.2)))
    }

    func testPictureShowsTheCornersColours() throws {
        let key = OrientationKey(.oh), raster = key.raster(side: 256)
        XCTAssertEqual(max(raster.width, raster.height), 256)
        XCTAssertEqual(raster.rgba.count, raster.width * raster.height * 4)
        // [001] red at the bottom left, [101] green at the bottom right, [111] blue at the top right.
        func pixel(_ column: Int, _ row: Int) -> [UInt8] { Array(raster.rgba[(row * raster.width + column) * 4..<(row * raster.width + column) * 4 + 4]) }
        let red = pixel(1, raster.height - 1), green = pixel(raster.width - 1, raster.height - 1)
        XCTAssertGreaterThan(Int(red[0]), Int(red[1]) + 200)
        XCTAssertGreaterThan(Int(green[1]), Int(green[0]) + 150)
        XCTAssertEqual(key.spokenColours, "1 1 1 blue, 1 0 1 green, 0 0 1 red")
    }

    func testIndicesOfATouchedDirection() {
        let cubic = OrientationKey(.oh)
        XCTAssertEqual(cubic.indices(near: SIMD3(1, 2, 3)), [1, 2, 3])
        // Without its axes a tetragonal cell's angles say nothing about its indices.
        XCTAssertNil(OrientationKey(.named("4/mmm")!).indices(near: SIMD3(1, 0, 1)))
        let titanium = CrystalLattice(a: 2.95, b: 2.95, c: 4.684, alpha: 90, beta: 90, gamma: 120)
        XCTAssertEqual(OrientationKey(.d6h, lattice: titanium).indices(near: SIMD3(1, 0, 0)), [2, -1, -1, 0])
    }

    func testThePickedPointIsSpokenBeforeTheKey() {
        let key = OrientationKey(PointGroup.oh)
        XCTAssertEqual(key.spoken(selected: SIMD3(0, -1, 0)), "picked point 0 minus 1 0 red; " + key.spokenColours)
        XCTAssertEqual(key.spoken(selected: nil), key.spokenColours)
        XCTAssertEqual(OrientationKey(PointGroup.d6h).spoken(selected: SIMD3(0, 0, 1)), "picked point red; " + OrientationKey(PointGroup.d6h).spokenColours)
    }

    func testMillerText() {
        XCTAssertEqual(MillerText.text([1, 0, -1, 0]), "[101\u{0305}0]")
        XCTAssertEqual(MillerText.text([1, 1, -2, 0], .family), "{112\u{0305}0}")
        XCTAssertEqual(MillerText.text([1, 12, -1], .plane), "(1\u{2009}12\u{2009}1\u{0305})")
        XCTAssertEqual(MillerText.spoken([1, 0, -1, 0]), "1 0 minus 1 0")
    }

    func testTheSymbolsBarIsPrintedAndSpoken() {
        let expected = ["-1": ("1\u{0305}", "bar 1"), "2/m": ("2/m", "2 over m"), "mmm": ("mmm", "m m m"), "-3m": ("3\u{0305}m", "bar 3 m"),
                        "6/mmm": ("6/mmm", "6 over m m m"), "m-3m": ("m3\u{0305}m", "m bar 3 m")]
        for (name, (text, spoken)) in expected {
            let key = OrientationKey(PointGroup.named(name)!)
            XCTAssertEqual(key.laueText, text)
            XCTAssertEqual(key.spokenLaueSymbol, spoken)
        }
    }
}
