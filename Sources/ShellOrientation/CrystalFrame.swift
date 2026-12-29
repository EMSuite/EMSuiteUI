//
//  CrystalFrame.swift
//  Role: how the axes of a crystal lie in the frame its orientations are given in. orix puts x along a, z along c* and the unique axis
//        along z; DiffractoKit's standard setting of a Laue class, which 4DSTEM Studio's maps carry, puts the unique axis of 2/m along
//        y (b) and has two settings of -3m. The sectors, symmetry and colours are orix's, so a direction is turned into orix's frame
//        first and out of it to be named.
//

import DiffractoCore
import DiffractoOrientation
import Foundation

public nonisolated struct CrystalFrame: Sendable {
    /// The Laue group, in orix's frame.
    public let laue: PointGroup
    /// From orix's crystal frame into this one.
    let turn: Rotation
    /// 2/m with its axis along b.
    let isUniqueB: Bool

    /// The frame of maps that carry orix's point groups, as Electron Microscopy Studio's EBSD maps do. A monoclinic group has its axis along
    /// c here, as in orix; a monoclinic phase described with b unique takes the other initialiser.
    public init(_ group: PointGroup) {
        // orix leaves the Laue group of "m" without a name.
        let made = group.laue
        laue = made.name == nil ? made.renamed(PointGroup.laueClassName(group.name)) : made
        turn = .identity
        isUniqueB = false
    }

    /// DiffractoKit's standard setting of a Laue class, as 4DSTEM Studio's maps have it.
    public init(laueClass: LaueClass, setting: ThreeBarMSetting = .threeBarOneM) {
        laue = PointGroup.named(laueClass.symbol) ?? .ci
        isUniqueB = laueClass == .twoOverM
        turn = switch laueClass {
        // orix's unique axis z is the kit's y, its x the kit's z: a third of a turn about [111].
        case .twoOverM: Rotation.fromAxisAngle(SIMD3(1, 1, 1), -120, degrees: true)
        case .threeBarM where setting == .threeBarOneM: Rotation.fromAxisAngle(SIMD3(0, 0, 1), -30, degrees: true)
        default: .identity
        }
    }

    var takesFourIndices: Bool { laue.system == "trigonal" || laue.system == "hexagonal" }

    /// Orientations that turn sample directions into this frame, as ones that turn them into orix's; points without one (zero or not
    /// finite, as an unindexed point has) are left out.
    func inOrixFrame(_ orientations: Orientations) -> Orientations {
        let back = turn.inverse
        let quaternions = orientations.quaternions.compactMap { q -> SIMD4<Double>? in
            Self.isOrientation(q) ? (back * Rotation(q)).q : nil
        }
        return Orientations(quaternions: quaternions, symmetry: laue)
    }

    static func isOrientation(_ quaternion: SIMD4<Double>) -> Bool {
        let length = (quaternion * quaternion).sum()
        return length.isFinite && length > 1e-12
    }

    /// The normals of a family of planes in orix's frame, made whole by the Laue group.
    func poles(family: [Int], lattice: CrystalLattice) throws -> [SIMD3<Double>] {
        try check(lattice)
        let one = try PoleFigures.poles(family: family.map(Double.init), lattice: lattice, group: PointGroup.named("1") ?? .ci)
        // The kit tells images apart by ten rounded decimals, and a turned normal can fall on either side of a rounding: a pole counted twice
        // would weigh twice.
        return PoleFigures.symmetrise(one.prefix(1).map { turn.inverse * $0 }, group: laue).reduce(into: []) { kept, pole in
            if !kept.contains(where: { Vector3.dot($0, pole) > 1 - 1e-12 }) { kept.append(pole) }
        }
    }

    /// Refuses a cell that lacks the Laue group's symmetry in this frame: turned about axes the cell does not have, its planes would land where
    /// the crystal has none. Up to 2 % is taken as the cell's measuring error, so a
    /// cell 20 times longer one way than another can pass a few degrees off a right angle.
    func check(_ lattice: CrystalLattice) throws {
        for plane in [SIMD3(1.0, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1)] {
            let normal = Miller(hkl: [plane], lattice: lattice).xyz[0]
            for element in laue.elements {
                let turned = turn * (element * (turn.inverse * normal)), hkl = lattice.hkl(cartesian: turned)
                let nearest = Miller(hkl: [SIMD3(hkl.x.rounded(), hkl.y.rounded(), hkl.z.rounded())], lattice: lattice).xyz[0]
                let gap = nearest - turned
                // In length too: a and b of an orthorhombic cell are at right angles, but not a cube's.
                guard Vector3.dot(gap, gap) < 0.02 * 0.02 * Vector3.dot(turned, turned) else { throw Refusal.cellLacksSymmetry }
            }
        }
    }

    public enum Refusal: Error, Equatable, Sendable, LocalizedError {
        case cellLacksSymmetry

        public var errorDescription: String? {
            "The unit cell does not have the crystal symmetry of the map, so the figure would show planes the crystal does not have. Check the phase's cell, for a monoclinic one whether its axis is b or c."
        }
    }
}
