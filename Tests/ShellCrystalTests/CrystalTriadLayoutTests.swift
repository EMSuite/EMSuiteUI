import CoreGraphics
import Foundation
import simd
import XCTest
@testable import ShellCrystal

/// The a, b, c triad: every letter whole, off every line and off the other letters, whichever way the crystal is turned.
nonisolated final class CrystalTriadLayoutTests: XCTestCase {
    /// The letter sizes of the Mac, of an iPad, and of an iPad at the largest text the triad takes.
    private static let letterSizes = [12.0, 16, 26]
    private static let cells: [(name: String, cell: simd_double3x3)] = [
        ("cubic", simd_double3x3(diagonal: [3.905, 3.905, 3.905])),
        ("hexagonal", simd_double3x3(columns: ([3.2, 0, 0], [-1.6, 2.7713, 0], [0, 0, 5.2]))),
        ("monoclinic 100°", simd_double3x3(columns: ([5, 0, 0], [0, 4, 0], [-1.0419, 0, 5.9088]))),
        ("monoclinic 120°", simd_double3x3(columns: ([5, 0, 0], [0, 4, 0], [-3, 0, 5.1962])))
    ]

    /// Every zone axis up to index 3. Red before: "a" under its axis lost its lower half down [0 0 1], where "c" lay on the corner; "a" and
    /// "b" were one blot down [1 -1 0]; "c" lay on a's line down [1 0 -2] of a cube.
    func testDownEveryZoneAxisEachLetterIsWholeAndByItself() {
        for (name, cell) in Self.cells {
            for h in -3...3 {
                for k in -3...3 {
                    for l in -3...3 where [h, k, l] != [0, 0, 0] {
                        let axis = cell * SIMD3(Double(h), Double(k), Double(l))
                        check(cell, Self.down(axis), letterSize: Self.letterSizes[(h + k + l + 9) % 3], "\(name) [\(h) \(k) \(l)]")
                    }
                }
            }
        }
    }

    /// The tilts between zone axes, all around [0 0 1]: an axis that leans over the corner keeps its letter clear of it.
    func testWhileTheCrystalTiltsEachLetterIsWholeAndByItself() {
        for (name, cell) in Self.cells {
            for around in stride(from: 0.0, to: 360, by: 15) {
                for tilt in stride(from: 1.0, through: 31, by: 3) {
                    let a = around * .pi / 180, t = tilt * .pi / 180
                    check(cell, Self.down([sin(t) * cos(a), sin(t) * sin(a), cos(t)]), letterSize: 12, "\(name), \(tilt)° towards \(around)°")
                }
            }
        }
    }

    /// Where nothing is in the way a letter goes straight on past its axis; the axis along the beam has its letter on the free side.
    func testDownCTheLettersStandWhereAReaderLooks() throws {
        let layout = CrystalTriadLayout(cell: Self.cells[0].cell, orientation: Self.down([0, 0, 1]), letterSize: 12)
        let middle = layout.side / 2, far = CrystalTriadLayout.length + CrystalTriadLayout.gap(letterSize: 12)
        var from = [String: SIMD2<Double>]()
        for arm in layout.arms { from[arm.name] = SIMD2(Double(arm.letter.x) - middle, Double(arm.letter.y) - middle) }
        let a = try XCTUnwrap(from["a"]), b = try XCTUnwrap(from["b"]), c = try XCTUnwrap(from["c"])
        XCTAssertEqual(simd_length(a), far, accuracy: 1e-6)
        XCTAssertEqual(simd_length(b), far, accuracy: 1e-6)
        XCTAssertEqual(simd_length(simd_normalize(c) + simd_normalize(a + b)), 0, accuracy: 1e-6, "c is opposite a and b: \(c)")
    }

    /// A cell with a vector of no length (a damaged file) still has places, not NaN.
    func testACellWithoutAThirdVectorStillHasPlaces() {
        let flat = simd_double3x3(columns: ([1, 0, 0], [0, 1, 0], [0, 0, 0]))
        let layout = CrystalTriadLayout(cell: flat, orientation: Self.down([1, 1, 1]), letterSize: 12)
        XCTAssertTrue(layout.arms.allSatisfy { $0.tip.x.isFinite && $0.tip.y.isFinite && $0.letter.x.isFinite && $0.letter.y.isFinite })
    }

    private static func down(_ axis: SIMD3<Double>) -> simd_double3x3 {
        let z = simd_normalize(axis)
        return CrystalTurn.lookingDown(z, up: abs(z.y) < 0.9 ? [0, 1, 0] : [1, 0, 0])
    }

    private func check(_ cell: simd_double3x3, _ orientation: simd_double3x3, letterSize size: Double, _ view: String, line: UInt = #line) {
        let layout = CrystalTriadLayout(cell: cell, orientation: orientation, letterSize: size)
        let middle = layout.side / 2, half = 0.6 * size     // half a line of the system font
        let letters = layout.arms.map { SIMD2(Double($0.letter.x) - middle, Double($0.letter.y) - middle) }
        for (i, arm) in layout.arms.enumerated() {
            XCTAssertLessThanOrEqual(max(abs(letters[i].x), abs(letters[i].y)) + half, middle,
                                     "\(arm.name) is cut off, \(view), \(size) pt", line: line)
            for other in layout.arms {
                let tip = SIMD2(Double(other.tip.x) - middle, Double(other.tip.y) - middle)
                // 0.4 of the size: half the width and half the height of a small letter are under 0.3.
                XCTAssertGreaterThan(CrystalTriadLayout.distance(from: letters[i], toLineTo: tip), 0.4 * size,
                                     "\(arm.name) lies on \(other.name)'s line, \(view), \(size) pt", line: line)
            }
            for j in 0..<i {
                XCTAssertGreaterThan(simd_length(letters[i] - letters[j]), 0.8 * size,
                                     "\(arm.name) lies on \(layout.arms[j].name), \(view), \(size) pt", line: line)
            }
        }
    }
}
