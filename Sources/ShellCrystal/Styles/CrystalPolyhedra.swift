//
//  CrystalPolyhedra.swift
//  Role: coordination polyhedra for the crystal view, from the bonds the app hands over (DiffractoKit's). An atom is the centre of a
//        polyhedron when it has four or more neighbours and each of them is more electronegative (the cation among its anions). A
//        polyhedron is only true with every corner, and corners often lie outside the drawn cell, so `CrystalCoordination.unitCell`
//        lays out the cell as `CrystalScene.unitCell` does and adds the missing neighbours, as VESTA does.
//        Drawing data, no number a user reads: which neighbours count was decided by the bonds.
//        Electronegativity: Pauling's scale as pymatgen's periodic table carries it.
//

import simd

/// One coordination polyhedron: a centre, its corners and the hull they span, all as indices into the scene's atoms.
public nonisolated struct CrystalPolyhedron: Equatable, Sendable {
    public var centre: Int
    public var corners: [Int]
    /// The hull's faces, each a ring of corners counter-clockwise seen from outside; corners in one plane share a face.
    public var faces: [[Int]]
}

/// A scene together with its polyhedra.
public nonisolated struct CrystalCoordination: Equatable, Sendable {
    /// The unit cell's atoms, then the neighbours outside it that complete a polyhedron.
    public var scene: CrystalScene
    public var polyhedra: [CrystalPolyhedron]

    public init(scene: CrystalScene, polyhedra: [CrystalPolyhedron]) { self.scene = scene; self.polyhedra = polyhedra }

    /// The fewest neighbours that span a solid.
    static let fewestCorners = 4
    /// Sites with more neighbours than this are the large ions between the polyhedra (Sr in SrTiO3 has 12): their solids would hide
    /// the others, so they stay balls unless the structure has no smaller polyhedron.
    static let mostCornersBesideOthers = 8

    /// One unit cell as `CrystalScene.unitCell` lays it out, with its polyhedra and the atoms that complete them. Without any
    /// polyhedron (an element, or no bonds) the scene is that of `CrystalScene.unitCell` and `polyhedra` is empty: the app then
    /// offers the style disabled.
    public static func unitCell(cell: simd_double3x3, sites: [CrystalSite], bonds: [CrystalBondInput],
                                repeats: SIMD3<Int> = .one) -> CrystalCoordination {
        var scene = CrystalScene.unitCell(cell: cell, sites: sites, bonds: bonds, repeats: repeats)
        let neighbours = neighbours(sites: sites, bonds: bonds)
        let centres = centreSites(sites: sites, neighbours: neighbours)
        guard !centres.isEmpty, abs(cell.determinant) > 1e-9 else { return CrystalCoordination(scene: scene, polyhedra: []) }
        // The large ions between the polyhedra stand alone: a dozen sticks each would hide the solids.
        let large = cationSites(sites: sites, neighbours: neighbours).subtracting(centres)

        // Every drawn atom by its site and the lattice shift from the site's wrapped coordinates.
        struct Image: Hashable { let site: Int; let shift: SIMD3<Int> }
        let wrapped = sites.map { CrystalScene.wrapped($0.fractional) }
        let inverse = cell.inverse
        var drawn: [Image: Int] = [:]
        var shifts: [SIMD3<Int>] = []
        for (i, atom) in scene.atoms.enumerated() {
            let s = (inverse * atom.position - wrapped[atom.site]).rounded(.toNearestOrAwayFromZero)
            let shift = SIMD3(Int(s.x), Int(s.y), Int(s.z))
            shifts.append(shift)
            drawn[Image(site: atom.site, shift: shift)] = i
        }

        var polyhedra: [CrystalPolyhedron] = []
        var lines = Set(scene.bonds.filter { !large.contains(scene.atoms[$0.a].site) && !large.contains(scene.atoms[$0.b].site) })
        for centre in shifts.indices where centres.contains(scene.atoms[centre].site) {
            var corners: [Int] = []
            for n in neighbours[scene.atoms[centre].site] {
                let image = Image(site: n.site, shift: shifts[centre] &+ n.shift)
                if let known = drawn[image] {
                    corners.append(known)
                } else {
                    let site = sites[n.site]
                    drawn[image] = scene.atoms.count
                    corners.append(scene.atoms.count)
                    scene.atoms.append(CrystalAtom(position: cell * (wrapped[n.site] + SIMD3<Double>(image.shift)),
                                                   atomicNumber: site.atomicNumber, occupancy: site.occupancy, site: n.site))
                }
            }
            let faces = hull(corners.map { scene.atoms[$0].position })
            guard !faces.isEmpty else { continue }
            polyhedra.append(CrystalPolyhedron(centre: centre, corners: corners, faces: faces.map { $0.map { corners[$0] } }))
            for corner in corners { lines.insert(CrystalBond(centre, corner)) }
        }
        guard !polyhedra.isEmpty else {
            return CrystalCoordination(scene: .unitCell(cell: cell, sites: sites, bonds: bonds, repeats: repeats), polyhedra: [])
        }
        scene.bonds = lines.sorted { ($0.a, $0.b) < ($1.a, $1.b) }
        return CrystalCoordination(scene: scene, polyhedra: polyhedra)
    }

    /// Whether the structure has any polyhedron to draw, without laying it out: whether the app offers the style.
    public static func hasPolyhedra(sites: [CrystalSite], bonds: [CrystalBondInput]) -> Bool {
        !centreSites(sites: sites, neighbours: neighbours(sites: sites, bonds: bonds)).isEmpty
    }

    struct Neighbour: Hashable { let site: Int; let shift: SIMD3<Int> }

    /// Each site's neighbours, relative to wrapped coordinates. A bond counts for both of its ends, whichever way it was reported.
    static func neighbours(sites: [CrystalSite], bonds: [CrystalBondInput]) -> [[Neighbour]] {
        let wraps = sites.map { CrystalScene.wrapShift($0.fractional) }
        var out = [[Neighbour]](repeating: [], count: sites.count)
        var seen = [Set<Neighbour>](repeating: [], count: sites.count)
        func add(_ from: Int, _ to: Int, _ shift: SIMD3<Int>) {
            let n = Neighbour(site: to, shift: shift)
            if from == to, shift == .zero { return }
            if seen[from].insert(n).inserted { out[from].append(n) }
        }
        for bond in bonds where sites.indices.contains(bond.from) && sites.indices.contains(bond.to) {
            let shift = bond.image &- wraps[bond.from] &+ wraps[bond.to]
            add(bond.from, bond.to, shift)
            add(bond.to, bond.from, .zero &- shift)
        }
        return out
    }

    /// The sites that carry a polyhedron.
    static func centreSites(sites: [CrystalSite], neighbours: [[Neighbour]]) -> Set<Int> {
        let cations = cationSites(sites: sites, neighbours: neighbours)
        let small = cations.filter { neighbours[$0].count <= mostCornersBesideOthers }
        return small.isEmpty ? cations : small
    }

    /// The sites whose neighbours, four or more, all are more electronegative.
    private static func cationSites(sites: [CrystalSite], neighbours: [[Neighbour]]) -> Set<Int> {
        Set(sites.indices.filter { s in
            guard let own = electronegativity(z: sites[s].atomicNumber), neighbours[s].count >= fewestCorners else { return false }
            return neighbours[s].allSatisfy { n in
                electronegativity(z: sites[n.site].atomicNumber).map { $0 > own } ?? false
            }
        })
    }

    /// The convex hull of a few points (a coordination shell has at most some 24): its faces as rings of indices, counter-clockwise
    /// seen from outside. Points in one plane share a face, so a cube has six, not twelve. Empty when the points span no solid.
    static func hull(_ points: [SIMD3<Double>]) -> [[Int]] {
        guard points.count >= fewestCorners else { return [] }
        let middle = points.reduce(.zero, +) / Double(points.count)
        let reach = points.map { simd_length($0 - middle) }.max() ?? 0
        guard reach > 1e-6 else { return [] }
        // A measured structure's square is never quite flat: 2 % of the shell's radius counts as one plane.
        let flat = 0.02 * reach
        var faces: [[Int]] = []
        var found = Set<[Int]>()
        for i in points.indices { for j in points.indices where j > i { for k in points.indices where k > j {
            let cross = simd_cross(points[j] - points[i], points[k] - points[i])
            guard simd_length(cross) > 1e-3 * reach * reach else { continue }
            var normal = simd_normalize(cross)
            let heights = points.map { simd_dot($0 - points[i], normal) }
            let highest = heights.max() ?? 0, lowest = heights.min() ?? 0
            if highest > flat, lowest < -flat { continue }             // points on both sides: an inner plane
            if highest <= flat, lowest >= -flat { return [] }          // every point in one plane: no solid
            if highest > flat { normal = -normal }
            let ring = points.indices.filter { abs(heights[$0]) <= flat }
            guard found.insert(ring).inserted else { continue }
            // Sort around the face's middle, in the plane, counter-clockwise about the outward normal.
            let centre = ring.reduce(SIMD3<Double>.zero) { $0 + points[$1] } / Double(ring.count)
            let u = simd_normalize(points[ring[0]] - centre), v = simd_cross(normal, u)
            faces.append(ring.sorted { p, q in
                let a = points[p] - centre, b = points[q] - centre
                return atan2(simd_dot(a, v), simd_dot(a, u)) < atan2(simd_dot(b, v), simd_dot(b, u))
            })
        }}}
        // Two nearly equal planes can each claim a subset of one face; the larger ring holds the smaller.
        let sets = faces.map(Set.init)
        return faces.indices.filter { i in !sets.indices.contains { $0 != i && sets[i].isStrictSubset(of: sets[$0]) } }.map { faces[$0] }
    }

    /// Pauling electronegativity of element `z`; nil where the scale has no value (He, Ne, Ar and from Rf on).
    static func electronegativity(z: Int) -> Double? {
        guard pauling.indices.contains(z - 1), pauling[z - 1] > 0 else { return nil }
        return pauling[z - 1]
    }

    private static let pauling: [Double] = [
        2.20, 0, 0.98, 1.57, 2.04, 2.55, 3.04, 3.44, 3.98, 0,                          // H to Ne
        0.93, 1.31, 1.61, 1.90, 2.19, 2.58, 3.16, 0,                                   // Na to Ar
        0.82, 1.00, 1.36, 1.54, 1.63, 1.66, 1.55, 1.83, 1.88, 1.91, 1.90, 1.65,        // K to Zn
        1.81, 2.01, 2.18, 2.55, 2.96, 3.00,                                            // Ga to Kr
        0.82, 0.95, 1.22, 1.33, 1.60, 2.16, 1.90, 2.20, 2.28, 2.20, 1.93, 1.69,        // Rb to Cd
        1.78, 1.96, 2.05, 2.10, 2.66, 2.60,                                            // In to Xe
        0.79, 0.89,                                                                    // Cs, Ba
        1.10, 1.12, 1.13, 1.14, 1.13, 1.17, 1.20, 1.20, 1.10, 1.22, 1.23, 1.24, 1.25, 1.10, 1.27,  // La to Lu
        1.30, 1.50, 2.36, 1.90, 2.20, 2.20, 2.28, 2.54, 2.00,                          // Hf to Hg
        1.62, 2.33, 2.02, 2.00, 2.20, 2.20,                                            // Tl to Rn
        0.70, 0.90,                                                                    // Fr, Ra
        1.10, 1.30, 1.50, 1.38, 1.36, 1.28, 1.30, 1.30, 1.30, 1.30, 1.30, 1.30, 1.30, 1.30, 1.30,  // Ac to Lr
    ]
}
