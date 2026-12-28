//
//  MillerText.swift
//  Role: crystal indices as a paper prints them: a bar over a negative index, no spaces, the bracket that says what they are. And as
//        VoiceOver should say them, because it reads a combining bar as nothing at all.
//

import DiffractoOrientation
import Foundation

public nonisolated enum MillerText {
    public enum Bracket: Sendable {
        /// `[uvw]`, `[UVTW]`: one crystal direction.
        case direction
        /// `(hkl)`, `(hkil)`: one plane.
        case plane
        /// `{hkl}`, `{hkil}`: a family of planes, what a pole figure shows.
        case family

        var marks: (open: String, close: String) {
            switch self {
            case .direction: ("[", "]")
            case .plane: ("(", ")")
            case .family: ("{", "}")
            }
        }
    }

    /// "[101̅0]". An index of two digits takes thin spaces around every index, so "[1 12 1]" is not read as "[1121]".
    public static func text(_ indices: [Int], _ bracket: Bracket = .direction) -> String {
        let marks = bracket.marks
        let separator = indices.contains { abs($0) > 9 } ? "\u{2009}" : ""
        let digits = indices.map { index in
            index < 0 ? String(-index).map { "\($0)\u{0305}" }.joined() : String(index)
        }
        return marks.open + digits.joined(separator: separator) + marks.close
    }

    /// "1 0 minus 1 0", for VoiceOver.
    public static func spoken(_ indices: [Int]) -> String {
        indices.map { $0 < 0 ? "minus \(-$0)" : String($0) }.joined(separator: " ")
    }

    /// The smallest whole indices closest to `direction` (Cartesian, in the crystal frame of `lattice`), as orix's `Miller.round` finds
    /// them: [uvw], or [UVTW] where the axes are hexagonal.
    public static func indices(of direction: SIMD3<Double>, lattice: CrystalLattice, fourIndices: Bool, maxIndex: Int = 9) -> [Int] {
        let miller = Miller(xyz: [direction], lattice: lattice, format: fourIndices ? .UVTW : .uvw)
        return whole(miller.rounded(maxIndex: maxIndex).coordinates[0])
    }

    /// The same for the plane whose normal `direction` is: (hkl) or (hkil).
    public static func planeIndices(of direction: SIMD3<Double>, lattice: CrystalLattice, fourIndices: Bool, maxIndex: Int = 9) -> [Int] {
        let miller = Miller(xyz: [direction], lattice: lattice, format: fourIndices ? .hkil : .hkl)
        return whole(miller.rounded(maxIndex: maxIndex).coordinates[0])
    }

    /// The unit direction of [uvw] or [UVTW]; nil for [000].
    static func direction(of indices: [Int], lattice: CrystalLattice) -> SIMD3<Double>? {
        let n = indices.map(Double.init)
        guard n.contains(where: { $0 != 0 }) else { return nil }
        if n.count == 4 { return (try? Miller(UVTW: [SIMD4(n[0], n[1], n[2], n[3])], lattice: lattice)).map { Vector3.unit($0.xyz[0]) } }
        return n.count == 3 ? Vector3.unit(Miller(uvw: [SIMD3(n[0], n[1], n[2])], lattice: lattice).xyz[0]) : nil
    }

    private static func whole(_ row: [Double]) -> [Int] {
        row.map { $0.isFinite && abs($0) < 1e6 ? Int($0.rounded()) : 0 }
    }
}
