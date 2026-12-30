//
//  CrystalDrawing.swift
//  Role: a layout as finished triangles, ready for the renderer: balls (cut into wedges where atoms share a site), sticks, polyhedra
//        and the cell, each vertex with how open it lies (CrystalShading). Plain numbers, no RealityKit, so it is made off the main
//        actor and tested without a GPU. Positions are in Å around the layout's middle, in the crystal's frame.
//        One mesh per colour instead of one instance per atom: only so can each ball carry its own shading. The triangles per ball
//        fall as the atoms grow in number, because each is then small on the pane, and a slab of 20 000 atoms with their bonds takes under four million.
//

import simd

/// One mesh of one colour.
nonisolated struct CrystalSurface: Equatable, Sendable {
    /// How it is drawn.
    enum Finish: Equatable, Sendable {
        /// Lit, opaque: balls and sticks.
        case solid
        /// Lit, seen through: a polyhedron's faces.
        case glass(opacity: Double)
        /// One opaque colour without light, darker with depth: the cell and the polyhedra's edges.
        case line
    }

    var name: String
    /// sRGB, 0 to 1.
    var color: SIMD3<Double>
    var finish: Finish
    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    /// 1 where nothing is near, towards 0 where neighbours close the vertex in.
    var openness: [Float] = []
    /// Three indices per triangle, counter-clockwise seen from outside.
    var triangles: [UInt32] = []

    init(name: String, color: SIMD3<Double>, finish: Finish) { self.name = name; self.color = color; self.finish = finish }

    mutating func add(_ position: SIMD3<Float>, _ normal: SIMD3<Float>, _ open: Float) {
        positions.append(position); normals.append(normal); openness.append(open)
    }
}

/// Everything the renderer draws for one layout.
nonisolated struct CrystalDrawing: Equatable, Sendable {
    let surfaces: [CrystalSurface]
    /// The radius in Å of the sphere around the origin that holds it all.
    let radius: Double
    /// What VoiceOver and the legend say of it.
    let words: CrystalDrawnWords

    /// Bond radius in Å, as `CrystalEntities.bondRadius`.
    static let bondRadius: Float = 0.16
    /// The colour of the vacant part of a shared site: a neutral grey no element has.
    static let vacancy = SIMD3<Double>(0.40, 0.41, 0.43)
    /// The faces of a polyhedron, and how many polyhedra are drawn as glass, each its own surface so that the renderer sorts them back
    /// to front. More would hide each other anyway: then they are opaque, in one surface per element.
    static let faceOpacity = 0.62, mostGlass = CrystalLayout.mostGlass

    /// Draws `layout`. `increasedContrast` thickens the cell and brightens it.
    init(_ layout: CrystalLayout, increasedContrast: Bool = false) {
        let detail = Detail(balls: layout.balls.count)
        var solids = SolidSet()
        let around = CrystalShading.neighbours(of: layout.balls, centre: layout.centre, limit: detail.blockers)
        let sticks = Self.sticks(layout)
        Self.addBalls(layout, sticks: sticks, around: around, detail: detail, to: &solids)
        Self.addSticks(layout, sticks: sticks, around: around, detail: detail, to: &solids)
        var surfaces = solids.surfaces
        surfaces += Self.polyhedra(layout)
        if layout.showsUnitCell, let box = layout.scene.box {
            surfaces.append(Self.cell(box, layout: layout, increasedContrast: increasedContrast))
        }
        self.surfaces = surfaces.filter { !$0.triangles.isEmpty }
        radius = layout.radius
        words = CrystalDrawnWords(layout, sticks: sticks.count)
    }

    /// Lays `coordination` out and draws it, off the main actor.
    @concurrent static func make(_ coordination: CrystalCoordination, appearance: CrystalAppearance, showsUnitCell: Bool,
                                 increasedContrast: Bool) async -> (layout: CrystalLayout, drawing: CrystalDrawing) {
        let layout = CrystalLayout(coordination, appearance: appearance, showsUnitCell: showsUnitCell)
        return (layout, CrystalDrawing(layout, increasedContrast: increasedContrast))
    }

    var triangleCount: Int { surfaces.reduce(0) { $0 + $1.triangles.count / 3 } }

    /// How finely a scene of so many balls is drawn.
    struct Detail: Equatable {
        /// Subdivisions of the ball's icosahedron: 5 120, 1 280, 320 or 80 triangles.
        let subdivisions: Int
        /// The bands of latitude of a ball cut into wedges: as fine as the round ones.
        var rings: Int { [6, 8, 12, 24, 36][min(subdivisions, 4)] }
        /// The sides of a stick.
        let sides: Int
        /// The neighbours that shade a ball.
        let blockers: Int

        init(balls: Int) {
            switch balls {
            case ...80: (subdivisions, sides, blockers) = (4, 24, 40)
            case ...800: (subdivisions, sides, blockers) = (3, 16, 28)
            case ...4000: (subdivisions, sides, blockers) = (2, 10, 16)
            default: (subdivisions, sides, blockers) = (1, 6, 10)
            }
        }
    }

    // MARK: - Balls

    /// Lit surfaces by colour, in the order first met.
    private struct SolidSet {
        var surfaces: [CrystalSurface] = []
        private var index: [String: Int] = [:]

        /// The surface for element `z` (nil: a vacancy) as ball or stick.
        mutating func slot(z: Int?, stick: Bool) -> Int {
            let name = (stick ? "bonds-" : "atoms-") + (z.map(String.init) ?? "vacant")
            if let known = index[name] { return known }
            let colour = z.map(CrystalPalette.color(z:)) ?? CrystalDrawing.vacancy
            index[name] = surfaces.count
            surfaces.append(CrystalSurface(name: name, color: stick ? colour * CrystalPalette.bondShade : colour, finish: .solid))
            return surfaces.count - 1
        }
    }

    private static func addBalls(_ layout: CrystalLayout, sticks: [CrystalBond], around: (blockers: [CrystalShading.Blocker], ranges: [Range<Int>]),
                                 detail: Detail, to solids: inout SolidSet) {
        let unit = CrystalMesh.icosphere(subdivisions: detail.subdivisions)
        // A stick darkens the ring where it enters the ball: two beads of its thickness stand for it.
        var beads = [[CrystalShading.Blocker]](repeating: [], count: layout.balls.count)
        for s in sticks {
            for (from, to) in [(s.a, s.b), (s.b, s.a)] {
                let start = SIMD3<Float>(layout.balls[from].position - layout.centre)
                let along = simd_normalize(SIMD3<Float>(layout.balls[to].position - layout.balls[from].position))
                for step: Float in [0.06, 0.30] {
                    beads[from].append(CrystalShading.Blocker(centre: start + along * (Float(layout.balls[from].radius) + step), radius: bondRadius))
                }
            }
        }
        for (i, ball) in layout.balls.enumerated() {
            let centre = SIMD3<Float>(ball.position - layout.centre), radius = Float(ball.radius)
            let blockers = around.blockers[around.ranges[i]] + beads[i]
            func add(_ n: SIMD3<Float>, to surface: inout CrystalSurface) {
                let p = centre + n * radius
                surface.add(p, n, CrystalShading.openness(at: p, normal: n, among: blockers))
            }
            if ball.shares.count == 1 {
                let slot = solids.slot(z: ball.shares[0].atomicNumber, stick: false)
                let base = UInt32(solids.surfaces[slot].positions.count)
                for n in unit.vertices { add(n, to: &solids.surfaces[slot]) }
                solids.surfaces[slot].triangles += unit.triangles.map { $0 + base }
            } else {
                // The wedges go round twice: seen from any side, half a turn is in sight, and it holds every element.
                var turn = 0.0
                for share in ball.shares + ball.shares {
                    let slot = solids.slot(z: share.atomicNumber, stick: false)
                    let wedge = wedge(from: turn, to: turn + share.fraction / 2, rings: detail.rings)
                    turn += share.fraction / 2
                    let base = UInt32(solids.surfaces[slot].positions.count)
                    for n in wedge.vertices { add(n, to: &solids.surfaces[slot]) }
                    solids.surfaces[slot].triangles += wedge.triangles.map { $0 + base }
                }
            }
        }
    }

    /// The part of the unit sphere between two longitudes, given as shares of a full turn, from pole to pole along z; `rings` bands
    /// of latitude. Vertices are the normals too.
    static func wedge(from start: Double, to end: Double, rings: Int) -> (vertices: [SIMD3<Float>], triangles: [UInt32]) {
        let columns = max(1, Int(((end - start) * Double(2 * rings)).rounded(.up)))
        var vertices: [SIMD3<Float>] = [], triangles: [UInt32] = []
        for ring in 0...rings {
            let polar = Double(ring) / Double(rings) * .pi
            for column in 0...columns {
                let angle = (start + (end - start) * Double(column) / Double(columns)) * 2 * .pi
                vertices.append(SIMD3(Float(sin(polar) * cos(angle)), Float(sin(polar) * sin(angle)), Float(cos(polar))))
            }
        }
        let row = UInt32(columns + 1)
        for ring in 0..<UInt32(rings) { for column in 0..<UInt32(columns) {
            let a = ring * row + column, b = a + 1, c = a + row, d = c + 1
            if ring > 0 { triangles += [a, c, b] }                        // the first and last band are single triangles
            if ring < UInt32(rings) - 1 { triangles += [b, c, d] }
        }}
        return (vertices, triangles)
    }

    // MARK: - Sticks

    /// The bonds to draw, as pairs of balls: none in space filling, and none inside a polyhedron.
    static func sticks(_ layout: CrystalLayout) -> [CrystalBond] {
        guard layout.appearance.style != .spaceFilling else { return [] }
        var inside = Set<CrystalBond>()
        for p in layout.polyhedra { for c in p.corners { inside.insert(CrystalBond(layout.ballOfAtom[p.centre], layout.ballOfAtom[c])) } }
        var seen = Set<CrystalBond>(), out: [CrystalBond] = []
        for bond in layout.scene.bonds where layout.ballOfAtom.indices.contains(bond.a) && layout.ballOfAtom.indices.contains(bond.b) {
            let pair = CrystalBond(layout.ballOfAtom[bond.a], layout.ballOfAtom[bond.b])
            let length = simd_length(layout.balls[pair.a].position - layout.balls[pair.b].position)
            if length > 1e-6, !inside.contains(pair), seen.insert(pair).inserted { out.append(pair) }
        }
        return out
    }

    /// Each bond as two halves in the colours of its balls, as VESTA draws it.
    private static func addSticks(_ layout: CrystalLayout, sticks: [CrystalBond], around: (blockers: [CrystalShading.Blocker], ranges: [Range<Int>]),
                                  detail: Detail, to solids: inout SolidSet) {
        for s in sticks {
            for (from, to) in [(s.a, s.b), (s.b, s.a)] {
                let ball = layout.balls[from], other = layout.balls[to]
                let start = SIMD3<Float>(ball.position - layout.centre), end = SIMD3<Float>(other.position - layout.centre)
                let half = simd_length(end - start) / 2, along = (end - start) / (2 * half)
                // From where the stick's whole rim is inside the ball to the middle; a ball that reaches past it leaves nothing to draw.
                let first = Float(max(ball.radius * ball.radius - Double(bondRadius * bondRadius), 0).squareRoot()) * 0.9
                guard first < half else { continue }
                let own = CrystalShading.Blocker(centre: start, radius: Float(ball.radius))
                let blockers = [own] + around.blockers[around.ranges[from]].prefix(6)
                let slot = solids.slot(z: ball.shares.first { $0.atomicNumber != nil }?.atomicNumber, stick: true)
                // Closer rings near the ball, where the shading changes.
                let stops: [Float] = detail.sides >= 16 ? [0, 0.08, 0.2, 0.4, 0.7, 1] : detail.sides >= 10 ? [0, 0.25, 1] : [0, 1]
                tube(from: start, along: along, stops: stops.map { first + (half - first) * $0 }, radius: bondRadius, sides: detail.sides,
                     into: &solids.surfaces[slot]) { p, n in CrystalShading.openness(at: p, normal: n, among: blockers[...]) }
            }
        }
    }

    /// An open tube along the unit vector `along`, a ring of vertices at each of `stops` (distances from `from`).
    static func tube(from: SIMD3<Float>, along: SIMD3<Float>, stops: [Float], radius: Float, sides: Int, into surface: inout CrystalSurface,
                     openness: (SIMD3<Float>, SIMD3<Float>) -> Float) {
        let helper: SIMD3<Float> = abs(along.x) < 0.9 ? [1, 0, 0] : [0, 1, 0]
        let u = simd_normalize(simd_cross(along, helper)), v = simd_cross(along, u)
        let base = UInt32(surface.positions.count), n = UInt32(sides)
        for stop in stops {
            for side in 0..<sides {
                let angle = Float(side) / Float(sides) * 2 * .pi
                let normal = u * cos(angle) + v * sin(angle)
                let p = from + along * stop + normal * radius
                surface.add(p, normal, openness(p, normal))
            }
        }
        for ring in 0..<UInt32(max(stops.count - 1, 0)) { for side in 0..<n {
            let a = base + ring * n + side, b = base + ring * n + (side + 1) % n
            surface.triangles += [a, b, a + n, b, b + n, a + n]
        }}
    }

    // MARK: - Polyhedra and cell

    private static func polyhedra(_ layout: CrystalLayout) -> [CrystalSurface] {
        guard !layout.polyhedra.isEmpty else { return [] }
        let glass = layout.polyhedra.count <= mostGlass
        let edgeRadius = max(0.022, Float(layout.radius) * 0.0022)
        var faces: [CrystalSurface] = [], faceSlot: [Int: Int] = [:]
        var edges: [CrystalSurface] = [], edgeSlot: [Int: Int] = [:]
        var drawnEdges = Set<CrystalBond>()
        for p in layout.polyhedra {
            let z = layout.balls[layout.ballOfAtom[p.centre]].shares.first { $0.atomicNumber != nil }?.atomicNumber ?? 0
            let colour = CrystalPalette.color(z: z)
            func at(_ atom: Int) -> SIMD3<Float> { SIMD3<Float>(layout.scene.atoms[atom].position - layout.centre) }
            let slot: Int
            if !glass, let known = faceSlot[z] { slot = known } else {
                slot = faces.count
                faceSlot[z] = slot
                faces.append(CrystalSurface(name: "polyhedra-\(z)", color: colour, finish: glass ? .glass(opacity: faceOpacity) : .solid))
            }
            for face in p.faces {
                let corners = face.map(at)
                let middle = corners.reduce(.zero, +) / Float(corners.count)
                var normal = SIMD3<Float>.zero
                for i in corners.indices { normal += simd_cross(corners[i] - middle, corners[(i + 1) % corners.count] - middle) }
                normal = simd_normalize(normal)
                let base = UInt32(faces[slot].positions.count)
                for c in corners { faces[slot].add(c, normal, 1) }
                for i in 1..<UInt32(corners.count - 1) { faces[slot].triangles += [base, base + i, base + i + 1] }
                for i in face.indices where drawnEdges.insert(CrystalBond(face[i], face[(i + 1) % face.count])).inserted {
                    let a = at(face[i]), b = at(face[(i + 1) % face.count])
                    if edgeSlot[z] == nil {
                        edgeSlot[z] = edges.count
                        // The element's colour, half way to white: the edge reads on its own faces and on the stage.
                        edges.append(CrystalSurface(name: "edges-\(z)", color: (colour + 1) / 2, finish: .line))
                    }
                    let length = simd_length(b - a)
                    guard length > 0 else { continue }
                    tube(from: a, along: (b - a) / length, stops: [0, length], radius: edgeRadius, sides: 6, into: &edges[edgeSlot[z]!]) { _, _ in 1 }
                }
            }
        }
        return faces + edges
    }

    /// The twelve edges of the cell (or of a slab's outline), with round corners. A large scene is seen from farther away, so its edges
    /// are thicker in Å and stay a line on the pane.
    private static func cell(_ box: simd_double3x3, layout: CrystalLayout, increasedContrast: Bool) -> CrystalSurface {
        // A quarter of the stage in its colour, not in its opacity: a line seen through would have to be sorted among the glass.
        let colour = increasedContrast ? CrystalPalette.cellEdge : CrystalPalette.cellEdge * 0.75 + CrystalPalette.stage * 0.25
        var surface = CrystalSurface(name: "cell", color: colour, finish: .line)
        let radius = max(0.035, Float(layout.radius) * 0.003) * (increasedContrast ? 1.7 : 1)
        let corners = CrystalScene.unitCorners.map { SIMD3<Float>(box * $0 - layout.centre) }
        for (i, j) in CrystalScene.unitEdges {
            let length = simd_length(corners[j] - corners[i])
            guard length > 0 else { continue }
            tube(from: corners[i], along: (corners[j] - corners[i]) / length, stops: [0, length], radius: radius, sides: 10, into: &surface) { _, _ in 1 }
        }
        let ball = CrystalMesh.icosphere(subdivisions: 1)
        for corner in corners {
            let base = UInt32(surface.positions.count)
            for n in ball.vertices { surface.add(corner + n * radius, n, 1) }
            surface.triangles += ball.triangles.map { $0 + base }
        }
        return surface
    }

    // MARK: - Depth

    /// Writes where each vertex of `surface` reads the shade table: across, how open it lies; down, how far back it is when the crystal is turned
    /// by `orientation`. Called for every turn, so it is one dot product per vertex.
    static func writeShade(of surface: CrystalSurface, radius: Double, orientation: simd_double3x3, into out: UnsafeMutableBufferPointer<SIMD2<Float>>) {
        // The view's z axis in the crystal frame is the orientation's third column.
        let towards = SIMD3<Float>(orientation.columns.2 / (2 * max(radius, 1e-6)))
        let n = min(out.count, surface.positions.count)
        for i in 0..<n {
            let depth = 0.5 - simd_dot(surface.positions[i], towards)
            // RealityKit counts v from the bottom row of a picture; the table's front row is on top.
            out[i] = SIMD2(CrystalStudio.coordinate(surface.openness[i]), 1 - CrystalStudio.coordinate(depth))
        }
    }
}
