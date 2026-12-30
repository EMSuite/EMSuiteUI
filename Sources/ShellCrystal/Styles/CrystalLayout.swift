//
//  CrystalLayout.swift
//  Role: where every ball of a scene sits and how large it is in the chosen style: the one answer the meshes, the camera, the
//        pointer and the element symbols share. Atoms that share a site (a solid solution: Al 0.8, Mg 0.2) are one ball here, cut into
//        wedges by occupancy, with a grey wedge for the vacant part; drawn as separate balls in one place, the larger hid the others.
//

import simd

/// One ball: one atom, or the atoms that share a site.
nonisolated struct CrystalBall: Equatable, Sendable {
    /// A share of the ball in one element's colour, or in the vacancy's (`atomicNumber` nil).
    struct Share: Equatable, Sendable {
        var atomicNumber: Int?
        var fraction: Double

        /// The fraction in whole percent; a trace is not nothing.
        var percent: String {
            let whole = Int((fraction * 100).rounded())
            return whole == 0 ? "<1" : whole == 100 ? ">99" : "\(whole)"
        }
    }

    /// Position in Å, crystal frame.
    var position: SIMD3<Double>
    /// Radius in Å.
    var radius: Double
    /// The scene's atoms in this ball, the most occupied first.
    var atoms: [Int]
    /// The wedges, the largest element first and the vacancy last; the fractions sum to 1.
    var shares: [Share]

    /// How much of the ball is atoms: 1 without a vacancy.
    var filled: Double { shares.reduce(0) { $0 + ($1.atomicNumber == nil ? 0 : $1.fraction) } }

    /// "Al · Aluminium", or for a shared site "Al 80 %, Mg 20 %": the hover chip's words.
    var words: String {
        if shares.count == 1 {
            return shares[0].atomicNumber.map { "\(CrystalElements.symbol(z: $0)) · \(CrystalElements.name(z: $0))" } ?? "vacant"
        }
        return shares.map { "\($0.atomicNumber.map(CrystalElements.symbol(z:)) ?? "vacant") \($0.percent) %" }.joined(separator: ", ")
    }
}

/// A polyhedron as planes, for what it hides.
nonisolated struct CrystalOpaqueSolid: Equatable, Sendable {
    /// The scene's atom inside.
    let centre: Int
    let middle: SIMD3<Double>
    let radius: Double
    /// Each face's outward normal, and its distance from the origin along it.
    let planes: [SIMD4<Double>]

    init(_ polyhedron: CrystalPolyhedron, atoms: [CrystalAtom]) {
        centre = polyhedron.centre
        let corners = polyhedron.corners.map { atoms[$0].position }
        let middle = corners.reduce(.zero, +) / Double(max(corners.count, 1))
        self.middle = middle
        radius = corners.map { simd_length($0 - middle) }.max() ?? 0
        planes = polyhedron.faces.map { face in
            let ring = face.map { atoms[$0].position }, inside = ring.reduce(.zero, +) / Double(max(ring.count, 1))
            var normal = SIMD3<Double>.zero
            for i in ring.indices { normal += simd_cross(ring[i] - inside, ring[(i + 1) % ring.count] - inside) }
            normal = simd_normalize(normal)
            return SIMD4(normal.x, normal.y, normal.z, simd_dot(normal, inside))
        }
    }

    /// How far along the ray from `start` in the unit direction `along` it meets the solid, or nil when it passes by.
    func entry(from start: SIMD3<Double>, along: SIMD3<Double>) -> Double? {
        let to = middle - start, t = simd_dot(to, along)
        guard simd_dot(to, to) - t * t <= radius * radius else { return nil }
        var enter = -Double.infinity, leave = Double.infinity
        for plane in planes {
            let normal = SIMD3(plane.x, plane.y, plane.z), towards = simd_dot(normal, along), gap = plane.w - simd_dot(normal, start)
            if towards < -1e-12 { enter = max(enter, gap / towards) } else if towards > 1e-12 { leave = min(leave, gap / towards) }
            else if gap < 0 { return nil }
        }
        return enter < leave && enter.isFinite ? enter : nil
    }
}

/// A scene laid out in one style: balls, the bonds between them and the sphere that holds everything.
nonisolated struct CrystalLayout: Equatable, Sendable {
    let scene: CrystalScene
    let polyhedra: [CrystalPolyhedron]
    private(set) var appearance: CrystalAppearance
    let showsUnitCell: Bool
    let balls: [CrystalBall]
    /// For each atom of the scene, its ball.
    let ballOfAtom: [Int]
    /// The polyhedra as solids nobody sees through; empty while they are glass.
    let opaque: [CrystalOpaqueSolid]
    /// The middle of the picture, and the radius around it that holds every ball and the cell.
    let centre: SIMD3<Double>
    let radius: Double

    /// Lays out `coordination`. In the style `polyhedra` without any polyhedron the balls and sticks are drawn.
    init(_ coordination: CrystalCoordination, appearance: CrystalAppearance = CrystalAppearance(), showsUnitCell: Bool = true) {
        self.init(scene: coordination.scene(for: appearance.style), polyhedra: coordination.polyhedra, appearance: appearance, showsUnitCell: showsUnitCell)
    }

    init(scene: CrystalScene, polyhedra: [CrystalPolyhedron] = [], appearance: CrystalAppearance = CrystalAppearance(),
                showsUnitCell: Bool = true) {
        // A damaged file's atom without a position is left out, and with it the polyhedra, which count atoms by index.
        let whole = Self.finite(scene)
        let polyhedra = whole.atoms.count == scene.atoms.count ? polyhedra : []
        let scene = whole
        self.scene = scene
        self.appearance = appearance
        self.showsUnitCell = showsUnitCell
        let shown = appearance.style == .polyhedra ? polyhedra : []
        self.polyhedra = shown

        let sharedAtoms = Self.sharedSites(scene)
        var ballOfAtom = [Int](repeating: 0, count: scene.atoms.count)
        var balls: [CrystalBall] = []
        balls.reserveCapacity(sharedAtoms.count)
        for atoms in sharedAtoms {
            for a in atoms { ballOfAtom[a] = balls.count }
            balls.append(CrystalBall(position: scene.atoms[atoms[0]].position, radius: 0, atoms: atoms, shares: Self.shares(atoms, in: scene)))
        }
        self.ballOfAtom = ballOfAtom

        switch appearance.style {
        case .ballAndStick:
            for i in balls.indices { balls[i].radius = Self.mean(balls[i], CrystalElements.ballRadius(z:)) }
        case .spaceFilling:
            for i in balls.indices { balls[i].radius = Self.mean(balls[i], CrystalElements.covalentRadius(z:)) }
            let scale = Self.touchingScale(balls, cell: scene.outline == nil ? scene.cell : nil)
            for i in balls.indices { balls[i].radius *= scale }
        case .polyhedra:
            var role = [Double](repeating: shown.isEmpty ? 1 : Self.looseScale, count: balls.count)
            for p in shown { for c in p.corners { role[ballOfAtom[c]] = Self.cornerScale } }
            for p in shown { role[ballOfAtom[p.centre]] = Self.centreScale }
            for i in balls.indices { balls[i].radius = Self.mean(balls[i], CrystalElements.ballRadius(z:)) * role[i] }
        }
        self.balls = balls
        opaque = shown.count <= Self.mostGlass ? [] : shown.map { CrystalOpaqueSolid($0, atoms: scene.atoms) }

        let centre = scene.centre
        self.centre = centre
        var r = 0.0
        for b in balls { r = max(r, simd_length(b.position - centre) + b.radius) }
        if let cell = scene.cell, scene.outline == nil || balls.isEmpty {
            for corner in CrystalScene.unitCorners { r = max(r, simd_length(cell * corner - centre)) }
        }
        if let outline = scene.outline { r = max(r, simd_length(outline) / 2) }
        self.radius = max(r, 1)
    }

    private static func finite(_ scene: CrystalScene) -> CrystalScene {
        func isWhole(_ p: SIMD3<Double>) -> Bool { p.x.isFinite && p.y.isFinite && p.z.isFinite }
        guard !scene.atoms.allSatisfy({ isWhole($0.position) }) else { return scene }
        var out = scene, place = [Int?](repeating: nil, count: scene.atoms.count)
        out.atoms = []
        for (i, atom) in scene.atoms.enumerated() where isWhole(atom.position) { place[i] = out.atoms.count; out.atoms.append(atom) }
        out.bonds = scene.bonds.compactMap { bond in
            guard place.indices.contains(bond.a), place.indices.contains(bond.b), let a = place[bond.a], let b = place[bond.b] else { return nil }
            return CrystalBond(a, b)
        }
        return out
    }

    /// The same layout through the other lens: no ball moves, so the meshes stay as they are.
    func seen(inPerspective perspective: Bool) -> CrystalLayout {
        var out = self
        out.appearance.perspective = perspective
        return out
    }

    /// In a polyhedron the solid is what counts: its atoms step back.
    static let centreScale = 0.7, cornerScale = 0.5, looseScale = 0.8

    /// More polyhedra than this are opaque: so many layers of glass would only be fog.
    static let mostGlass = 160

    /// Atoms closer than this, in Å, share a site: the file gives them the same coordinates.
    static let sharedDistance = 0.05
    /// An occupancy this close to 1 is full: three times 0.33 is.
    static let full = 0.985

    /// The atoms of each ball.
    static func sharedSites(_ scene: CrystalScene) -> [[Int]] {
        let grid = CrystalNeighbourGrid(scene.atoms.map(\.position), edge: 1)
        var taken = [Bool](repeating: false, count: scene.atoms.count)
        var out: [[Int]] = []
        for i in scene.atoms.indices where !taken[i] {
            var group: [Int] = []
            grid.forEach(near: scene.atoms[i].position, within: sharedDistance) { j, _ in
                if !taken[j] { taken[j] = true; group.append(j) }
            }
            out.append(group.sorted { (scene.atoms[$1].occupancy, $0) < (scene.atoms[$0].occupancy, $1) })
        }
        return out
    }

    /// The wedges of the atoms that share a ball: one per element, by occupancy. Occupancies above 1 in sum are scaled down to it.
    static func shares(_ atoms: [Int], in scene: CrystalScene) -> [CrystalBall.Share] {
        var parts: [Int: Double] = [:]
        for a in atoms { parts[scene.atoms[a].atomicNumber, default: 0] += min(max(scene.atoms[a].occupancy, 0), 1) }
        let sum = parts.values.reduce(0, +)
        guard sum > 0 else { return [CrystalBall.Share(atomicNumber: nil, fraction: 1)] }
        let whole = sum >= full ? sum : 1
        var out = parts.filter { $0.value > 0 }.map { CrystalBall.Share(atomicNumber: $0.key, fraction: $0.value / whole) }
            .sorted { ($1.fraction, $0.atomicNumber ?? 0) < ($0.fraction, $1.atomicNumber ?? 0) }
        if sum < full { out.append(CrystalBall.Share(atomicNumber: nil, fraction: 1 - sum)) }
        return out
    }

    /// The mean of a radius over the elements in a ball, by their shares; a vacancy has none of its own.
    private static func mean(_ ball: CrystalBall, _ radius: (Int) -> Double) -> Double {
        var sum = 0.0, weight = 0.0
        for share in ball.shares { if let z = share.atomicNumber { sum += radius(z) * share.fraction; weight += share.fraction } }
        return weight > 0 ? sum / weight : CrystalElements.ballRadius(z: 0)
    }

    /// The factor on the covalent radii at which the first two neighbours touch, so no two balls overlap. Neighbours
    /// across the faces of `cell` count, drawn or not. Two partly filled places closer than their radii that hold one atom at most
    /// between them (a split site, Li hopping between two) are never both there and do not count; nor do pairs closer than half the sum
    /// of their radii.
    static func touchingScale(_ balls: [CrystalBall], cell: simd_double3x3? = nil) -> Double {
        guard balls.count > 1 || cell != nil, let largest = balls.map(\.radius).max() else { return 1 }
        let reach = 2 * largest * touchingLimits.upperBound
        let grid = CrystalNeighbourGrid(balls.map(\.position), edge: reach)
        var scale = Double.infinity
        var shifts = [SIMD3<Double>.zero]
        if let cell, cell.determinant.isFinite, abs(cell.determinant) > 1e-9 {
            for x in -1...1 { for y in -1...1 { for z in -1...1 where (x, y, z) != (0, 0, 0) { shifts.append(cell * SIMD3(Double(x), Double(y), Double(z))) } } }
        }
        for ball in balls { for shift in shifts {
            grid.forEach(near: ball.position + shift, within: reach) { j, d in
                guard d > 0 else { return }          // itself
                let ratio = d / (ball.radius + balls[j].radius)
                let filled = ball.filled + balls[j].filled
                let exclusive = ball.filled < full && balls[j].filled < full && filled < 2 - full && ratio < 0.9
                if ratio > 0.5, !exclusive { scale = min(scale, ratio) }
            }
        }}
        return min(max(scale, touchingLimits.lowerBound), touchingLimits.upperBound)
    }

    /// Bounds of `touchingScale`: atoms far apart (a molecule beside empty space) do not grow without end.
    static let touchingLimits = 0.5...1.7
}
