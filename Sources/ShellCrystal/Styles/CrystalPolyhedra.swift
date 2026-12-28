//
//  CrystalPolyhedra.swift
//  Role: coordination polyhedra for the crystal view, from the bonds the app hands over (DiffractoKit's). An atom is the centre of a
//        polyhedron when it has four or more neighbours that span a solid and it is the cation among them (`isCation`). A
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

/// A structure's scene, and the same scene completed for its polyhedra.
public nonisolated struct CrystalCoordination: Equatable, Sendable {
    /// The unit cell as `CrystalScene.unitCell` lays it out: what ball and stick and space filling draw.
    public let scene: CrystalScene
    /// The scene of the polyhedra: the unit cell's atoms, then those outside it that complete a solid, without the sticks of the large
    /// ions between the solids. The same as `scene` when there is no polyhedron.
    public let completed: CrystalScene
    /// The polyhedra, as indices into the atoms of `completed`.
    public let polyhedra: [CrystalPolyhedron]

    /// A scene without polyhedra: a slab, a molecule.
    public init(_ scene: CrystalScene) { self.init(scene: scene, completed: scene, polyhedra: []) }

    init(scene: CrystalScene, completed: CrystalScene, polyhedra: [CrystalPolyhedron]) {
        self.scene = scene; self.completed = completed; self.polyhedra = polyhedra
    }

    /// What `style` draws; for the legend and the spoken counts too.
    public func scene(for style: CrystalStyle) -> CrystalScene { style == .polyhedra ? completed : scene }

    /// The fewest neighbours that span a solid.
    static let fewestCorners = 4
    /// The most: the largest shells in crystals have 24. More come from a cell typed in the wrong unit, where all atoms are neighbours.
    static let mostCorners = 24
    /// Places with more neighbours than this are the large ions between the polyhedra (Sr in SrTiO3 has 12): their solids would hide
    /// the others, so they stay balls unless the structure has no smaller polyhedron.
    static let mostCornersBesideOthers = 8

    /// One unit cell as `CrystalScene.unitCell` lays it out, with its polyhedra and the atoms that complete them. Without any
    /// polyhedron (an element, flat squares, or no bonds) `polyhedra` is empty: the app then offers the style disabled. A site
    /// without a position marks a damaged structure, which is not drawn at all rather than with an atom missing unseen.
    /// Meant to be called off the main actor: a cell of thousands of sites takes a second.
    public static func unitCell(cell: simd_double3x3, sites: [CrystalSite], bonds: [CrystalBondInput],
                                repeats: SIMD3<Int> = .one) -> CrystalCoordination {
        guard sites.allSatisfy(hasPosition) else { return CrystalCoordination(.empty) }
        guard isSolid(cell) else { return CrystalCoordination(CrystalScene.unitCell(cell: cell, sites: sites, bonds: bonds, repeats: repeats)) }
        // Sites a hair apart would else part company at the cell's faces, where only the one at 0 is drawn again at 1.
        let sites = Places(cell: cell, sites: sites).aligned(sites)
        let plain = CrystalScene.unitCell(cell: cell, sites: sites, bonds: bonds, repeats: repeats)
        let average = averaged(sites, cell: cell)
        let shells = Shells(cell: cell, sites: average, bonds: bonds)
        guard !shells.solids.isEmpty else { return CrystalCoordination(plain) }
        let places = shells.places
        var scene = average == sites ? plain : CrystalScene.unitCell(cell: cell, sites: average, bonds: bonds, repeats: repeats)

        // Every drawn atom by its site and the lattice shift from the site's wrapped coordinates.
        struct Image: Hashable { let site: Int; let shift: SIMD3<Int> }
        let wrapped = average.map { CrystalScene.wrapped($0.fractional) }
        let inverse = cell.inverse
        var drawn: [Image: Int] = [:]
        var shifts: [SIMD3<Int>] = []
        for (i, atom) in scene.atoms.enumerated() {
            let s = (inverse * atom.position - wrapped[atom.site]).rounded(.toNearestOrAwayFromZero)
            let shift = SIMD3(Int(s.x), Int(s.y), Int(s.z))
            shifts.append(shift)
            drawn[Image(site: atom.site, shift: shift)] = i
        }
        /// The atoms at a place in the cell `shift`, drawn now if they were not; the first site's comes first.
        func atoms(at place: Int, shift: SIMD3<Int>) -> [Int] {
            places.members[place].map { site in
                let image = Image(site: site, shift: shift &- places.offset[site])
                if let known = drawn[image] { return known }
                let index = scene.atoms.count
                drawn[image] = index
                scene.atoms.append(CrystalAtom(position: cell * (wrapped[site] + SIMD3<Double>(image.shift)),
                                               atomicNumber: sites[site].atomicNumber, occupancy: sites[site].occupancy, site: site))
                return index
            }
        }

        var polyhedra: [CrystalPolyhedron] = []
        // A stick to the centre of a solid, but not to its corner, would pierce a face: Ca-P in apatite.
        func standsAlone(_ atom: Int) -> Bool {
            let place = places.of[scene.atoms[atom].site]
            return shells.large.contains(place) || shells.solids[place] != nil
        }
        var lines = Set<CrystalBond>()
        for centre in shifts.indices {
            let place = places.of[scene.atoms[centre].site]
            // One solid per place, however many sites share it.
            guard places.members[place][0] == scene.atoms[centre].site, let faces = shells.solids[place] else { continue }
            let corners = shells.neighbours[place].map { atoms(at: $0.place, shift: shifts[centre] &+ $0.shift)[0] }
            polyhedra.append(CrystalPolyhedron(centre: centre, corners: corners, faces: faces.map { $0.map { corners[$0] } }))
            for corner in corners { lines.insert(CrystalBond(centre, corner)) }
        }
        // The other bonds, now that every corner is there: S-S in pyrite runs between corners, often outside the cell.
        let wraps = average.map { CrystalScene.wrapShift($0.fractional) }
        let images = Dictionary(grouping: drawn.keys, by: \.site)
        for bond in bonds where sites.indices.contains(bond.from) && sites.indices.contains(bond.to) {
            let step = bond.image &- wraps[bond.from] &+ wraps[bond.to]
            for image in images[bond.from] ?? [] {
                guard let a = drawn[image], let b = drawn[Image(site: bond.to, shift: image.shift &+ step)], a != b,
                      !standsAlone(a), !standsAlone(b) else { continue }
                lines.insert(CrystalBond(a, b))
            }
        }
        scene.bonds = lines.sorted { ($0.a, $0.b) < ($1.a, $1.b) }
        return CrystalCoordination(scene: plain, completed: scene, polyhedra: polyhedra)
    }

    /// Whether the structure has any polyhedron to draw, without laying it out: whether the app offers the style. Work for the moment
    /// a structure arrives, not for a view's `body`, and off the main actor for a cell of thousands of sites.
    public static func hasPolyhedra(cell: simd_double3x3, sites: [CrystalSite], bonds: [CrystalBondInput]) -> Bool {
        isSolid(cell) && sites.allSatisfy(hasPosition)
            && !Shells(cell: cell, sites: averaged(sites, cell: cell), bonds: bonds).solids.isEmpty
    }

    private static func isSolid(_ cell: simd_double3x3) -> Bool { cell.determinant.isFinite && abs(cell.determinant) > 1e-9 }

    /// Whether the coordinates are numbers that can be counted in whole cells.
    private static func hasPosition(_ site: CrystalSite) -> Bool {
        (0..<3).allSatisfy { abs(site.fractional[$0]) < 1e6 }     // false for NaN too
    }

    /// The places of a cell: a solid solution is written as several sites with the same coordinates, which are one place for an atom.
    struct Places {
        /// Each site's place.
        private(set) var of: [Int] = []
        /// The sites at each place, the first in the list first.
        private(set) var members: [[Int]] = []
        /// The whole cells between a site's wrapped coordinates and those of its place's first site: 0.999 and 0.001 are neighbours.
        private(set) var offset: [SIMD3<Int>] = []

        init(cell: simd_double3x3, sites: [CrystalSite]) {
            let wrapped = sites.map { CrystalScene.wrapped($0.fractional) }
            let near = CrystalLayout.sharedDistance
            let grid = CrystalNeighbourGrid(wrapped.map { cell * $0 }, edge: 1)
            // The rows of the inverse are one over the distances between the cell's faces: how far `near` is in each coordinate.
            let inverse = cell.inverse.transpose
            let margin = near * SIMD3(simd_length(inverse.columns.0), simd_length(inverse.columns.1), simd_length(inverse.columns.2))
            for s in sites.indices {
                let w = wrapped[s]
                // A site beside a face is also looked for beyond the opposite one.
                func shifts(_ i: Int) -> [Double] { [0] + (w[i] < margin[i] ? [1] : []) + (w[i] > 1 - margin[i] ? [-1] : []) }
                var found: Int?
                for x in shifts(0) { for y in shifts(1) { for z in shifts(2) {
                    grid.forEach(near: cell * (w + SIMD3(x, y, z)), within: near) { j, d in
                        if j < s, d < near, members[of[j]][0] == j { found = min(found ?? of[j], of[j]) }
                    }
                }}}
                if let found {
                    let whole = (w - wrapped[members[found][0]]).rounded(.toNearestOrAwayFromZero)
                    of.append(found); offset.append(SIMD3(Int(whole.x), Int(whole.y), Int(whole.z))); members[found].append(s)
                } else {
                    of.append(members.count); offset.append(.zero); members.append([s])
                }
            }
        }

        /// The sites with the coordinates of their place's first site, each in the cell it was written in, so bonds stay true.
        func aligned(_ sites: [CrystalSite]) -> [CrystalSite] {
            sites.indices.map { s in
                var site = sites[s]
                let first = sites[members[of[s]][0]].fractional
                site.fractional = first + (site.fractional - first).rounded(.toNearestOrAwayFromZero)
                return site
            }
        }
    }

    /// How close, in Å, two partly filled places are one atom's and not two bonded ones: below any bond their elements could have (N-O
    /// 1.25, C-C 1.34, N-N 1.10, a peroxide's O-O 1.45). A cation and an anion, or hydrogen and another, are never one atom.
    static func splitDistance(_ a: [Int], _ b: [Int]) -> Double {
        guard a.contains(1) == b.contains(1), a.contains(where: formsAnions) == b.contains(where: formsAnions) else { return 0 }
        guard !Set(a).isDisjoint(with: b) else { return 0.8 }
        return (a + b).contains { (5...7).contains($0) } ? 1.05 : 1.4
    }

    /// The sites with the halves (or quarters) of each split atom moved to their middle, weighted by occupancy, so that they are one place.
    /// A disordered oxygen written as four positions is one corner of the solids, not four. Each stays in the cell it was written in.
    static func averaged(_ sites: [CrystalSite], cell: simd_double3x3) -> [CrystalSite] {
        guard sites.contains(where: { $0.occupancy < CrystalLayout.full }) else { return sites }
        let places = Places(cell: cell, sites: sites)
        let wrapped = places.members.map { CrystalScene.wrapped(sites[$0[0]].fractional) }
        let filled = places.members.map { $0.reduce(0) { $0 + min(max(sites[$1].occupancy, 0), 1) } }
        let elements = places.members.map { $0.map { sites[$0].atomicNumber } }
        var out = sites
        var left = places.members.indices.filter { filled[$0] < CrystalLayout.full }.sorted { (filled[$1], $0) < (filled[$0], $1) }
        while let first = left.first {
            // Each position of the atom, at its image beside the first.
            var atom: [(place: Int, at: SIMD3<Double>, shift: SIMD3<Double>)] = []
            var sum = 0.0
            for place in left where sum + filled[place] <= 1.05 {       // four times 0.26 is one atom too
                let shift = (wrapped[first] - wrapped[place]).rounded(.toNearestOrAwayFromZero), at = wrapped[place] + shift
                guard atom.allSatisfy({
                    let d = simd_length(cell * ($0.at - at))
                    return d < 1.4 && d < splitDistance(elements[$0.place], elements[place])
                }) else { continue }
                atom.append((place, at, shift)); sum += filled[place]
            }
            left.removeAll { place in place == first || atom.contains { $0.place == place } }
            guard atom.count > 1, sum > 0 else { continue }
            let middle = atom.reduce(SIMD3<Double>.zero) { $0 + $1.at * (filled[$1.place] / sum) }
            let round = (middle * 1e9).rounded(.toNearestOrAwayFromZero) / 1e9            // 0 is 0, not just below it in the next cell
            for part in atom {
                for s in places.members[part.place] {
                    out[s].fractional = round - part.shift + (sites[s].fractional - wrapped[part.place]).rounded(.toNearestOrAwayFromZero)
                }
            }
        }
        return out
    }

    struct Neighbour: Hashable { let place: Int; let shift: SIMD3<Int> }

    /// Who has which neighbours, and whose neighbours span a solid.
    struct Shells {
        let places: Places
        /// Each place's neighbours, relative to wrapped coordinates.
        let neighbours: [[Neighbour]]
        /// The places that carry a polyhedron, with the faces of it as indices into `neighbours`.
        let solids: [Int: [[Int]]]
        /// The large ions between the polyhedra. They stand alone: a dozen sticks each would hide the solids.
        let large: Set<Int>

        init(cell: simd_double3x3, sites: [CrystalSite], bonds: [CrystalBondInput]) {
            let places = Places(cell: cell, sites: sites)
            let wrapped = places.members.map { CrystalScene.wrapped(sites[$0[0]].fractional) }
            let elements = places.members.map { $0.map { sites[$0].atomicNumber } }
            let neighbours = CrystalCoordination.withoutCationPairs(CrystalCoordination.neighbours(sites: sites, bonds: bonds, places: places),
                                                                    elements: elements)
            var solids: [Int: [[Int]]] = [:]
            for place in places.members.indices
            where neighbours[place].count <= mostCorners
                && CrystalCoordination.isCation(elements[place], among: neighbours[place].map { elements[$0.place] }) {
                let faces = CrystalCoordination.hull(neighbours[place].map { cell * (wrapped[$0.place] + SIMD3<Double>($0.shift)) })
                if !faces.isEmpty { solids[place] = faces }      // four in one plane, as around Cu in CuO, span none: sticks show them
            }
            let small = solids.filter { neighbours[$0.key].count <= mostCornersBesideOthers }
            self.places = places
            self.neighbours = neighbours
            self.solids = small.isEmpty ? solids : small
            large = small.isEmpty ? [] : Set(solids.keys).subtracting(small.keys)
        }
    }

    /// A bond counts for both of its ends, whichever way it was reported, and once for all sites that share a place.
    static func neighbours(sites: [CrystalSite], bonds: [CrystalBondInput], places: Places) -> [[Neighbour]] {
        let wraps = sites.map { CrystalScene.wrapShift($0.fractional) }
        var out = [[Neighbour]](repeating: [], count: places.members.count)
        var seen = [Set<Neighbour>](repeating: [], count: places.members.count)
        func add(_ from: Int, _ to: Int, _ shift: SIMD3<Int>) {
            if from == to, shift == .zero { return }
            let n = Neighbour(place: to, shift: shift)
            if seen[from].insert(n).inserted { out[from].append(n) }
        }
        for bond in bonds where sites.indices.contains(bond.from) && sites.indices.contains(bond.to) {
            let shift = bond.image &- wraps[bond.from] &+ wraps[bond.to] &+ places.offset[bond.to] &- places.offset[bond.from]
            add(places.of[bond.from], places.of[bond.to], shift)
            add(places.of[bond.to], places.of[bond.from], .zero &- shift)
        }
        return out
    }

    /// The shells without bonds between two cations that share an anion. A table of cut-off lengths also joins Ca to P in a phosphate and
    /// Ba to S in a sulphate; those are no corners. Two places are such a pair when each has a neighbour more electronegative than both and
    /// the anions around the more electronegative one make it a cation: hydrogen with one, any other with three or with as many as it has
    /// other neighbours. As in CoAsS, with one S and three Co, stays a corner.
    static func withoutCationPairs(_ neighbours: [[Neighbour]], elements: [[Int]]) -> [[Neighbour]] {
        let values = elements.map { $0.map { electronegativity(z: $0) ?? 0 } }
        let highest = values.map { $0.max() ?? 0 }, lowest = values.map { $0.min() ?? 0 }
        let strongest = neighbours.map { $0.map { lowest[$0.place] }.max() ?? 0 }
        let isCentre = neighbours.indices.map { place in
            let anions = neighbours[place].count { lowest[$0.place] > highest[place] }
            return anions >= 3 || (anions > 0 && (elements[place].allSatisfy { $0 == 1 } || 2 * anions >= neighbours[place].count))
        }
        return neighbours.indices.map { place in
            neighbours[place].filter { n in
                let upper = highest[place] > highest[n.place] ? place : n.place
                return min(strongest[place], strongest[n.place]) <= highest[upper] || !isCentre[upper]
            }
        }
    }

    /// Whether a place with these elements is a cation among its neighbours: four or more, each element there more electronegative than
    /// each here. Pauling's scale puts some metals above phosphorus or tellurium (Pt, W, Mo, Pb), so against the elements of the nitrogen,
    /// oxygen and fluorine groups any other is the cation, and one of these is a centre only among its own kind, as P in a phosphate.
    static func isCation(_ own: [Int], among shell: [[Int]]) -> Bool {
        guard shell.count >= fewestCorners, let highest = own.map({ electronegativity(z: $0) ?? .infinity }).max() else { return false }
        let others = shell.joined()
        let anions = others.allSatisfy(formsAnions)
        if own.contains(where: formsAnions) { if !anions { return false } } else if anions { return true }
        return others.allSatisfy { (electronegativity(z: $0) ?? 0) > highest }
    }

    /// Groups 15 to 17.
    static func formsAnions(z: Int) -> Bool {
        switch z { case 7...9, 15...17, 33...35, 51...53, 83...85: true; default: false }
    }

    /// The convex hull of a few points (at most `mostCorners`): its faces as rings of indices, counter-clockwise
    /// seen from outside. Points in one plane share a face, so a cube has six, not twelve. Empty when the points span no solid, or none that closes (points on top of each other in a damaged file).
    static func hull(_ points: [SIMD3<Double>]) -> [[Int]] {
        // A measured structure's square is never quite flat: 2 % of the shell's radius counts as one plane. Where two such planes share part
        // of an uneven hexagon the solid does not close, and a stricter plane cuts it into smaller faces.
        for flatness in [0.02, 0.004, 0.0005] { if let faces = closedHull(points, flatness: flatness) { return faces } }
        return []
    }

    /// The hull with faces as flat as `flatness` times the shell's radius; empty for no solid, nil when the faces do not close.
    private static func closedHull(_ points: [SIMD3<Double>], flatness: Double) -> [[Int]]? {
        guard points.count >= fewestCorners else { return [] }
        let middle = points.reduce(.zero, +) / Double(points.count)
        let reach = points.map { simd_length($0 - middle) }.max() ?? 0
        guard reach > 1e-6 else { return [] }
        let flat = flatness * reach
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
            var round = ring.sorted { p, q in
                let a = points[p] - centre, b = points[q] - centre
                return atan2(simd_dot(a, v), simd_dot(a, u)) < atan2(simd_dot(b, v), simd_dot(b, u))
            }
            // A point inside the face is no corner of it: the ring would fold back there.
            while round.count > 3, let inner = round.indices.first(where: { i in
                let before = points[round[(i + round.count - 1) % round.count]], after = points[round[(i + 1) % round.count]]
                let side = after - before, length = simd_length(side)
                return length > 0 && simd_dot(simd_cross(side, points[round[i]] - before), normal) > flat * length
            }) { round.remove(at: inner) }
            faces.append(round)
        }}}
        // Two nearly equal planes can each claim a subset of one face; the larger ring holds the smaller.
        let sets = faces.map(Set.init)
        let whole = faces.indices.filter { i in !sets.indices.contains { $0 != i && sets[i].isStrictSubset(of: sets[$0]) } }.map { faces[$0] }
        // In a closed solid every edge is walked once in each direction.
        var walked: [SIMD2<Int>: Int] = [:]
        for face in whole { for i in face.indices { walked[SIMD2(face[i], face[(i + 1) % face.count]), default: 0] += 1 } }
        return walked.allSatisfy { $0.value == 1 && walked[SIMD2($0.key.y, $0.key.x)] == 1 } ? whole : nil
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
