//
//  CrystalTriadLayout.swift
//  Role: where the a, b, c triad in the pane's corner puts its lines and letters. Points, y down, as they are drawn; no view, so it is tested.
//

import CoreGraphics
import Foundation
import simd

/// The triad's lines and letters for one letter size. The ground is square and holds every letter whole, whichever way an axis points.
///
/// A letter stands at one distance from its axis' tip, straight on where that place is free. Down a zone axis it often is not: an axis along
/// the beam ends on the corner where the other two meet, and down [1 -1 0] a and b are one line. So each letter may stand anywhere on a circle
/// around its tip, and the three take the places that keep them off every line and off each other and turn them least from straight on.
/// While the crystal turns, a letter follows its axis and changes sides once where its place is taken.
nonisolated struct CrystalTriadLayout {
    struct Arm {
        let name: String
        let tip: CGPoint
        /// The middle of the letter.
        let letter: CGPoint
        /// Towards the viewer where positive.
        let depth: Double
    }

    /// The length of an axis that lies in the screen.
    static let length = 22.0

    let arms: [Arm]
    /// The side of the ground.
    let side: Double

    /// The half of the square a letter is given, for a font of this size: half a line's height and a little more.
    static func reach(letterSize: Double) -> Double { 0.75 * letterSize }
    /// From an axis' tip to the middle of its letter.
    static func gap(letterSize: Double) -> Double { 0.6 * letterSize }

    /// - Parameter letterSize: the font's size in points.
    init(cell: simd_double3x3, orientation: simd_double3x3, letterSize: Double) {
        side = 2 * (Self.length + Self.gap(letterSize: letterSize) + Self.reach(letterSize: letterSize))
        let middle = side / 2
        let r = CrystalTurn.viewRotation(orientation)
        let seen = [cell.columns.0, cell.columns.1, cell.columns.2].map { v -> SIMD3<Double> in
            let long = simd_length(v)
            return long > 0 ? r * (v / long) : SIMD3(0, 0, 0)
        }
        let flat = seen.map { SIMD2($0.x, $0.y) }
        let letters = Self.letters(flat, letterSize: letterSize)
        arms = ["a", "b", "c"].enumerated().map { i, name in
            let tip = flat[i] * Self.length
            return Arm(name: name, tip: CGPoint(x: middle + tip.x, y: middle - tip.y),
                       letter: CGPoint(x: middle + letters[i].x, y: middle - letters[i].y), depth: seen[i].z)
        }
    }

    /// One place a letter may take, and what speaks against it.
    private struct Place { let point: SIMD2<Double>; let cost: Double }

    /// The middles of the three letters from the corner, y up, for axes seen as `axes` (at most 1 long).
    private static func letters(_ axes: [SIMD2<Double>], letterSize: Double) -> [SIMD2<Double>] {
        let places = axes.indices.map { Self.places($0, axes: axes, letterSize: letterSize) }
        var best = Double.infinity
        var taken = [places[0][0].point, places[1][0].point, places[2][0].point]
        for a in places[0] where a.cost < best {
            for b in places[1] where a.cost + b.cost < best {
                let two = a.cost + b.cost + crowding(a.point, b.point, letterSize: letterSize)
                if two >= best { continue }
                for c in places[2] where two + c.cost < best {
                    let all = two + c.cost + crowding(a.point, c.point, letterSize: letterSize) + crowding(b.point, c.point, letterSize: letterSize)
                    if all < best { best = all; taken = [a.point, b.point, c.point] }
                }
            }
        }
        return taken
    }

    /// The places around the tip of axis `i`, 15° apart, the first straight on.
    private static func places(_ i: Int, axes: [SIMD2<Double>], letterSize: Double) -> [Place] {
        let own = axes[i], ownLength = simd_length(own)
        var free = SIMD2(0.0, 0.0)      // away from the other two axes
        for j in axes.indices where j != i { free -= axes[j] }
        free = simd_length(free) > 1e-6 ? simd_normalize(free) : SIMD2(-0.5.squareRoot(), 0.5.squareRoot())
        // An axis along the beam has no "straight on": its letter starts from the free side.
        let straight = ownLength > 1e-6 ? own / ownLength : free
        let start = atan2(straight.y, straight.x)
        return (0..<24).map { step -> Place in
            let angle = start + Double(step) * .pi / 12
            let way = SIMD2(cos(angle), sin(angle))
            let point = own * length + way * gap(letterSize: letterSize)
            var cost = ownLength * (1 - simd_dot(way, straight))
            cost += 0.05 * (1 - ownLength) * (1 - simd_dot(way, free))
            for axis in axes {
                let short = max(0, 0.55 - distance(from: point, toLineTo: axis * length) / letterSize)
                cost += 30 * short * short
            }
            // Of two places as good, the first: the same view always gives the same picture.
            return Place(point: point, cost: cost + 1e-6 * Double(step))
        }
    }

    /// What two letters this near each other cost.
    private static func crowding(_ p: SIMD2<Double>, _ q: SIMD2<Double>, letterSize: Double) -> Double {
        let short = max(0, 0.95 - simd_length(p - q) / letterSize)
        return 30 * short * short
    }

    /// From a point to the line from the corner to `tip`.
    static func distance(from p: SIMD2<Double>, toLineTo tip: SIMD2<Double>) -> Double {
        let square = simd_dot(tip, tip)
        guard square > 1e-12 else { return simd_length(p) }
        return simd_length(p - tip * min(max(simd_dot(p, tip) / square, 0), 1))
    }
}
