import XCTest
@testable import ShellMetal

/// EMSuite/EMSuiteUI#129: the LUTs are matplotlib's own tables, not a handful of interpolated anchors. Expected bytes are matplotlib
/// 3.9.2's `_viridis_data`, `_magma_data`, `_inferno_data`, `_cividis_data`, `_twilight_shifted_data` and `_RdBu_data` entries times
/// 255, rounded.
nonisolated final class ColormapTableTests: XCTestCase {
    private func rgb(_ kind: ColormapKind, _ i: Int) -> [UInt8] {
        let lut = Colormaps.lutRGBA(kind, count: 256)
        return Array(lut[(i * 4)..<(i * 4 + 3)])
    }

    func testViridisIsMatplotlibsTable() {
        XCTAssertEqual(rgb(.viridis, 0), [68, 1, 84])
        XCTAssertEqual(rgb(.viridis, 64), [59, 82, 139])
        XCTAssertEqual(rgb(.viridis, 255), [253, 231, 37])
    }

    func testInfernoIsMatplotlibsTable() {
        XCTAssertEqual(rgb(.inferno, 0), [0, 0, 4])
        XCTAssertEqual(rgb(.inferno, 64), [87, 16, 110])
        XCTAssertEqual(rgb(.inferno, 200), [251, 157, 7])
        XCTAssertEqual(rgb(.inferno, 255), [252, 255, 164])
    }

    func testMagmaIsMatplotlibsTable() {
        XCTAssertEqual(rgb(.magma, 0), [0, 0, 4])
        XCTAssertEqual(rgb(.magma, 64), [81, 18, 124])
        XCTAssertEqual(rgb(.magma, 200), [253, 152, 105])
        XCTAssertEqual(rgb(.magma, 255), [252, 253, 191])
    }

    func testCividisIsMatplotlibsTable() {
        XCTAssertEqual(rgb(.cividis, 0), [0, 34, 78])
        XCTAssertEqual(rgb(.cividis, 64), [67, 78, 108])
        XCTAssertEqual(rgb(.cividis, 200), [196, 180, 104])
        XCTAssertEqual(rgb(.cividis, 255), [254, 232, 56])
    }

    /// Twilight is matplotlib's twilight_shifted: over −π to π zero is light, −π/2 blue and +π/2 red. Its table has 510 colours; a LUT
    /// of 510 entries reads each one as it stands.
    func testTwilightIsMatplotlibsShiftedTable() {
        let lut = Colormaps.lutRGBA(.twilight, count: 510)
        func entry(_ i: Int) -> [UInt8] { Array(lut[(i * 4)..<(i * 4 + 3)]) }
        XCTAssertEqual(entry(0), [48, 20, 55])
        XCTAssertEqual(entry(127), [98, 118, 186])
        XCTAssertEqual(entry(254), [226, 217, 226])
        XCTAssertEqual(entry(382), [178, 86, 82])
        XCTAssertEqual(entry(509), [47, 20, 54])
    }

    /// Every entry, not only the ones named above: FNV-1a over the RGB bytes, the expected value computed from matplotlib 3.9.2's own
    /// tables by the script that wrote `ColormapTables`.
    func testEveryEntryIsMatplotlibs() {
        let expected: [(kind: ColormapKind, entries: Int, hash: UInt64)] = [
            (.viridis, 256, 0x1b8e_5490_518c_939b), (.magma, 256, 0x18a2_c8df_7018_d2be), (.inferno, 256, 0x0c17_1f89_5947_2839),
            (.cividis, 256, 0x7a7f_3ae5_6391_1aa6), (.twilight, 510, 0x643b_a146_8b97_8ed7),
        ]
        for map in expected {
            let lut = Colormaps.lutRGBA(map.kind, count: map.entries)
            var hash: UInt64 = 0xcbf2_9ce4_8422_2325
            for (i, byte) in lut.enumerated() where i % 4 != 3 { hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3 }
            XCTAssertEqual(hash, map.hash, "\(map.kind)")
        }
    }

    /// RdBu runs blue (low) to red (high) here, matplotlib's RdBu_r: its darkest ends included, white in the middle.
    func testRdBuRunsFromMatplotlibsDarkBlueToItsDarkRed() {
        XCTAssertEqual(rgb(.rdbu, 0), [5, 48, 97])
        XCTAssertEqual(rgb(.rdbu, 255), [103, 0, 31])
        let middle = Colormaps.sampleRGB(Colormaps.lutRGBA(.rdbu), 0.5)
        for channel in [middle.0, middle.1, middle.2] { XCTAssertEqual(Double(channel), 247, accuracy: 2, "white in the middle") }
    }

    /// −π and +π are the same angle. The sampler clamps at the LUT's ends and never wraps, so the two ends must be one colour by
    /// themselves: no channel is more than one step of 255 apart, less than between two neighbours inside the map.
    func testACyclicMapEndsInTheColourItStartsWith() {
        XCTAssertEqual(ColormapKind.allCases.filter(\.isCyclic), [.twilight])
        XCTAssertEqual(ColormapKind.nonCyclic.map(\.rawValue), ["gray", "viridis", "magma", "inferno", "cividis", "rdbu"], "what a picker offers for a value")
        XCTAssertFalse(ColormapKind.twilight.isDiverging)
        let lut = Colormaps.lutRGBA(.twilight)
        let start = Colormaps.sampleRGB(lut, 0), end = Colormaps.sampleRGB(lut, 1)
        for (a, b) in [(start.0, end.0), (start.1, end.1), (start.2, end.2)] { XCTAssertEqual(Double(a), Double(b), accuracy: 1) }
    }

    /// The order the pickers list, the words they show, and the raw values: preferences and exported pictures have saved those.
    func testTheOrderTheWordsAndTheSavedNames() {
        XCTAssertEqual(ColormapKind.allCases.map(\.rawValue), ["gray", "viridis", "magma", "inferno", "cividis", "rdbu", "twilight_shifted"])
        XCTAssertEqual(ColormapKind.allCases.map(\.displayName),
                       ["Gray", "Viridis", "Magma", "Inferno", "Cividis", "RdBu (diverging)", "Twilight (cyclic)"])
    }
}

/// EMSuite/EMSuiteUI#129: the 256-entry LUT is built once per colormap, not on every colorbar body or tile redraw.
nonisolated final class ColormapLUTCacheTests: XCTestCase {
    func testThe256EntryLUTIsBuiltOnce() {
        for kind in ColormapKind.allCases {
            let a = Colormaps.lutRGBA(kind), b = Colormaps.lutRGBA(kind, count: 256)
            let sameStorage = a.withUnsafeBufferPointer { pa in b.withUnsafeBufferPointer { pb in pa.baseAddress == pb.baseAddress } }
            XCTAssertTrue(sameStorage, "\(kind): one shared table")
            XCTAssertEqual(Colormaps.lutRGBA(kind, count: 44).count, 44 * 4, "other sizes are still built on request")
        }
    }
}

/// No data must not look like a value of the map. Red before: every map had the one dark gray, which lies 6.7 (CIEDE2000) from an entry in
/// the lower half of Cividis.
nonisolated final class ColormapNoDataTests: XCTestCase {
    private typealias Lab = (l: Double, a: Double, b: Double)

    /// CIE L*a*b* under D65 of an sRGB colour, 0 to 1.
    private func lab(_ red: Double, _ green: Double, _ blue: Double) -> Lab {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        func f(_ t: Double) -> Double { t > 216.0 / 24389 ? cbrt(t) : (24389.0 / 27 * t + 16) / 116 }
        let (r, g, b) = (linear(red), linear(green), linear(blue))
        let x = f((0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047)
        let y = f(0.2126729 * r + 0.7151522 * g + 0.0721750 * b)
        let z = f((0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883)
        return (116 * y - 16, 500 * (x - y), 200 * (y - z))
    }

    /// CIEDE2000 (Sharma, Wu and Dalal 2005, doi:10.1002/col.20070).
    private func difference(_ one: Lab, _ two: Lab) -> Double {
        func rad(_ degrees: Double) -> Double { degrees * .pi / 180 }
        func hue(_ a: Double, _ b: Double) -> Double { a == 0 && b == 0 ? 0 : (atan2(b, a) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360) }
        let mean = (hypot(one.a, one.b) + hypot(two.a, two.b)) / 2, stretch = 1.5 - 0.5 * sqrt(pow(mean, 7) / (pow(mean, 7) + pow(25, 7)))
        let (a1, a2) = (stretch * one.a, stretch * two.a), (c1, c2) = (hypot(stretch * one.a, one.b), hypot(stretch * two.a, two.b))
        let (h1, h2) = (hue(a1, one.b), hue(a2, two.b)), gray = c1 * c2 == 0
        var turn = gray ? 0 : h2 - h1
        if turn > 180 { turn -= 360 } else if turn < -180 { turn += 360 }
        let hMean = gray ? h1 + h2 : abs(h1 - h2) <= 180 ? (h1 + h2) / 2 : (h1 + h2 + (h1 + h2 < 360 ? 360 : -360)) / 2
        let (l, c) = ((one.l + two.l) / 2, (c1 + c2) / 2)
        let t = 1 - 0.17 * cos(rad(hMean - 30)) + 0.24 * cos(rad(2 * hMean)) + 0.32 * cos(rad(3 * hMean + 6)) - 0.2 * cos(rad(4 * hMean - 63))
        let dl = (two.l - one.l) / (1 + 0.015 * pow(l - 50, 2) / sqrt(20 + pow(l - 50, 2))), dc = (c2 - c1) / (1 + 0.045 * c)
        let dh = 2 * sqrt(c1 * c2) * sin(rad(turn / 2)) / (1 + 0.015 * c * t)
        let blue = -2 * sqrt(pow(c, 7) / (pow(c, 7) + pow(25, 7))) * sin(rad(60 * exp(-pow((hMean - 275) / 25, 2))))
        return sqrt(dl * dl + dc * dc + dh * dh + blue * dc * dh)
    }

    /// Three pairs of the paper's table.
    func testTheFormulaGivesThePublishedDifferences() {
        XCTAssertEqual(difference((50, 2.6772, -79.7751), (50, 0, -82.7485)), 2.0425, accuracy: 1e-4)
        XCTAssertEqual(difference((50, 2.5, 0), (73, 25, -18)), 27.1492, accuracy: 1e-4)
        XCTAssertEqual(difference((60.2574, -34.0099, 36.2677), (60.4626, -34.1751, 39.4387)), 1.2644, accuracy: 1e-4)
    }

    /// Every map but gray, which holds every gray there is.
    func testNoDataIsFarFromEveryValueOfTheMap() throws {
        for kind in ColormapKind.allCases where kind != .gray {
            let none = kind.noDataRGB, lut = Colormaps.lutRGBA(kind, count: 256).map { Double($0) / 255 }
            let here = lab(Double(none.x), Double(none.y), Double(none.z))
            let nearest = try XCTUnwrap((0..<256).map { difference(here, lab(lut[$0 * 4], lut[$0 * 4 + 1], lut[$0 * 4 + 2])) }.min())
            XCTAssertGreaterThan(nearest, 12, "\(kind)")
            XCTAssertLessThan(abs(none.x - none.z), 0.03, "\(kind): a gray, as the key calls it")
        }
    }

    /// The other maps keep the gray a reader of both apps knows.
    func testOnlyCividisHasALighterGray() {
        for kind in ColormapKind.allCases {
            XCTAssertEqual(kind.noDataRGB.x, kind == .cividis ? 0.78 : 0.32, "\(kind)")
        }
    }
}
