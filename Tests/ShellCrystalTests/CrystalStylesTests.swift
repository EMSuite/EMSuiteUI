import CoreGraphics
import simd
import XCTest
@testable import ShellCrystal

/// The styles of the crystal view (EMSuiteUI#202) without a screen: radii, shared sites, polyhedra, the perspective camera, the soft
/// shading and the finished meshes.
nonisolated final class CrystalStylesTests: XCTestCase {

    // MARK: - Fixtures

    /// Bonds by distance between two kinds of atoms (or within one), each reported once from the lower site.
    static func bonds(_ sites: [CrystalSite], cell: simd_double3x3, _ pair: (Int, Int), cutoff: Double) -> [CrystalBondInput] {
        var out: [CrystalBondInput] = []
        for (i, a) in sites.enumerated() { for (j, b) in sites.enumerated() {
            guard (a.atomicNumber, b.atomicNumber) == pair else { continue }
            for x in -2...2 { for y in -2...2 { for z in -2...2 {
                let d = simd_length(cell * (b.fractional + SIMD3(Double(x), Double(y), Double(z)) - a.fractional))
                if d > 0.01, d < cutoff { out.append(CrystalBondInput(from: i, to: j, image: [x, y, z])) }
            }}}
        }}
        return out
    }

    static func cubic(_ a: Double) -> simd_double3x3 { simd_double3x3(diagonal: SIMD3(repeating: a)) }
    static let fcc: [SIMD3<Double>] = [[0, 0, 0], [0, 0.5, 0.5], [0.5, 0, 0.5], [0.5, 0.5, 0]]

    static func compound(_ a: Double, _ parts: [(z: Int, at: [SIMD3<Double>])], bonded: [(Int, Int, Double)]) -> CrystalCoordination {
        let sites = parts.flatMap { part in part.at.map { CrystalSite(fractional: $0, atomicNumber: part.z) } }
        let cell = cubic(a)
        return .unitCell(cell: cell, sites: sites, bonds: bonded.flatMap { bonds(sites, cell: cell, ($0.0, $0.1), cutoff: $0.2) })
    }

    static let titanate = compound(3.905, [(38, [[0, 0, 0]]), (22, [[0.5, 0.5, 0.5]]), (8, [[0.5, 0.5, 0], [0.5, 0, 0.5], [0, 0.5, 0.5]])],
                                   bonded: [(22, 8, 2.1), (38, 8, 2.9)])
    static let magnesia = compound(4.212, [(12, fcc), (8, fcc.map { $0 + [0.5, 0.5, 0.5] })], bonded: [(12, 8, 2.3)])
    static let fluorite = compound(5.463, [(20, fcc), (9, fcc.flatMap { [$0 + 0.25, $0 + 0.75] })], bonded: [(20, 9, 2.5)])
    static let blende = compound(5.409, [(30, fcc), (16, fcc.map { $0 + 0.25 })], bonded: [(30, 16, 2.5)])

    static func layout(_ c: CrystalCoordination, _ style: CrystalStyle, perspective: Bool = false) -> CrystalLayout {
        CrystalLayout(c, appearance: CrystalAppearance(style: style, perspective: perspective))
    }

    // MARK: - Layout

    /// Ball and stick keeps the radii and the framing the view has today.
    func testBallAndStickIsLaidOutAsToday() {
        let si = CrystalGeometryTests.silicon()
        let layout = CrystalLayout(scene: si)
        XCTAssertEqual(layout.balls.count, 18)
        XCTAssertEqual(layout.radius, si.boundingRadius, accuracy: 1e-12)
        XCTAssertEqual(layout.centre, si.centre)
        for ball in layout.balls { XCTAssertEqual(ball.radius, CrystalElements.ballRadius(z: 14), accuracy: 1e-12) }
        XCTAssertEqual(CrystalDrawing.sticks(layout), si.bonds)
        XCTAssertEqual(CrystalLayout(scene: .empty).radius, 1)
    }

    /// Space filling: the closest neighbours touch and no two balls overlap; no bond is drawn.
    func testSpaceFillingBallsTouchAndNeverOverlap() {
        let si = CrystalLayout(scene: CrystalGeometryTests.silicon(), appearance: CrystalAppearance(style: .spaceFilling))
        XCTAssertEqual(si.balls[0].radius, CrystalGeometryTests.siA * 3.0.squareRoot() / 8, accuracy: 1e-9, "half the Si-Si distance")
        XCTAssertTrue(CrystalDrawing.sticks(si).isEmpty)
        for c in [Self.titanate, Self.magnesia, Self.fluorite, Self.blende] {
            let balls = Self.layout(c, .spaceFilling).balls
            var closest = Double.infinity
            for i in balls.indices { for j in balls.indices where j > i {
                closest = min(closest, simd_length(balls[i].position - balls[j].position) - balls[i].radius - balls[j].radius)
            }}
            XCTAssertEqual(closest, 0, accuracy: 1e-9)
        }
        // One atom has no neighbour to touch; two far apart stop growing.
        XCTAssertEqual(CrystalLayout(scene: CrystalScene(atoms: [CrystalAtom(position: .zero, atomicNumber: 14)]),
                                     appearance: CrystalAppearance(style: .spaceFilling)).balls[0].radius, 1.11, accuracy: 1e-9)
        let far = CrystalScene(atoms: [CrystalAtom(position: .zero, atomicNumber: 14), CrystalAtom(position: [9, 0, 0], atomicNumber: 14)])
        XCTAssertEqual(CrystalLayout(scene: far, appearance: CrystalAppearance(style: .spaceFilling)).balls[0].radius, 1.11 * 1.7, accuracy: 1e-9)
    }

    /// Atoms on one site are one ball: wedges by occupancy, the vacancy last, and every atom finds its ball.
    func testASharedSiteIsOneBall() {
        let scene = CrystalScene(atoms: [
            CrystalAtom(position: [0, 0, 0], atomicNumber: 12, occupancy: 0.2), CrystalAtom(position: [0, 0, 0], atomicNumber: 13, occupancy: 0.7),
            CrystalAtom(position: [3, 0, 0], atomicNumber: 14), CrystalAtom(position: [0, 3, 0], atomicNumber: 29, occupancy: 0.5),
            CrystalAtom(position: [0, 3, 0.01], atomicNumber: 47, occupancy: 0.5),
        ], bonds: [CrystalBond(0, 2), CrystalBond(1, 2)])
        let layout = CrystalLayout(scene: scene)
        XCTAssertEqual(layout.balls.count, 3)
        XCTAssertEqual(layout.ballOfAtom, [0, 0, 1, 2, 2])
        XCTAssertEqual(layout.balls[0].atoms, [1, 0], "the most occupied first")
        XCTAssertEqual(layout.balls[0].shares.map(\.atomicNumber), [13, 12, nil])
        XCTAssertEqual(layout.balls[0].shares.map(\.fraction).reduce(0, +), 1, accuracy: 1e-12)
        XCTAssertEqual(layout.balls[0].words, "Al 70 %, Mg 20 %, vacant 10 %")
        XCTAssertEqual(layout.balls[1].words, "Si · Silicon")
        XCTAssertEqual(layout.balls[2].words, "Cu 50 %, Ag 50 %")
        XCTAssertEqual(CrystalDrawing.sticks(layout), [CrystalBond(0, 1)], "two bonds of one pair of balls are one stick")
        // Occupancies that add up to more than 1 are scaled, never drawn past a full turn.
        let odd = CrystalScene(atoms: [CrystalAtom(position: .zero, atomicNumber: 13, occupancy: 0.9), CrystalAtom(position: .zero, atomicNumber: 12, occupancy: 0.9)])
        XCTAssertEqual(CrystalLayout(scene: odd).balls[0].shares.map(\.fraction), [0.5, 0.5])
    }

    // MARK: - Polyhedra

    /// SrTiO3: one TiO6 octahedron; Sr with its 12 neighbours stays a ball. Every atom was in the cell already.
    func testStrontiumTitanateShowsItsOctahedron() throws {
        let c = Self.titanate
        XCTAssertEqual(c.polyhedra.count, 1)
        let p = try XCTUnwrap(c.polyhedra.first)
        XCTAssertEqual(c.completed.atoms[p.centre].atomicNumber, 22)
        XCTAssertEqual(p.corners.count, 6)
        XCTAssertEqual(p.faces.count, 8)
        XCTAssertTrue(p.faces.allSatisfy { $0.count == 3 })
        XCTAssertEqual(c.completed.atoms.count, 15)
        // Ti's bonds lie inside the solid, and the twelve of each Sr would hide it.
        XCTAssertTrue(CrystalDrawing.sticks(Self.layout(c, .polyhedra)).isEmpty)
        XCTAssertEqual(CrystalDrawing.sticks(Self.layout(c, .ballAndStick)).count, 30, "ball and stick keeps every bond")
    }

    /// MgO: a cation on the cell's corner has only 3 of its 6 neighbours in the cell; the others are added, so no half octahedron is drawn.
    func testPolyhedraAreCompletedAcrossTheCellsFaces() {
        let c = Self.magnesia
        XCTAssertEqual(c.polyhedra.count, 14, "every drawn Mg")
        for p in c.polyhedra {
            XCTAssertEqual(p.faces.count, 8)
            for corner in p.corners { XCTAssertEqual(simd_length(c.completed.atoms[corner].position - c.completed.atoms[p.centre].position), 2.106, accuracy: 1e-9) }
        }
        XCTAssertGreaterThan(c.completed.atoms.count, 27)
        let places = Set(c.completed.atoms.map { SIMD3<Int>(Int(($0.position.x * 100).rounded()), Int(($0.position.y * 100).rounded()), Int(($0.position.z * 100).rounded())) })
        XCTAssertEqual(places.count, c.completed.atoms.count, "no atom twice")
        XCTAssertTrue(c.completed.atoms[27...].allSatisfy { $0.atomicNumber == 8 }, "only anions are added")
    }

    /// CaF2 cubes with six square faces, ZnS tetrahedra; the anion never is a centre.
    func testCubesAndTetrahedra() {
        XCTAssertEqual(Set(Self.fluorite.polyhedra.map(\.faces.count)), [6])
        XCTAssertTrue(Self.fluorite.polyhedra.allSatisfy { $0.faces.allSatisfy { $0.count == 4 } })
        XCTAssertEqual(Set(Self.blende.polyhedra.map(\.faces.count)), [4])
        for c in [Self.fluorite, Self.blende] {
            XCTAssertEqual(Set(c.polyhedra.map { c.completed.atoms[$0.centre].atomicNumber }).count, 1)
        }
    }

    /// An element has no cation: the scene is the plain cell, and the app can tell beforehand.
    func testAnElementHasNoPolyhedra() {
        let sites = CrystalGeometryTests.diamond.map { CrystalSite(fractional: $0, atomicNumber: 14) }
        let bonds = CrystalGeometryTests.bonds(CrystalGeometryTests.diamond, a: CrystalGeometryTests.siA, cutoff: 2.6)
        let cell = Self.cubic(CrystalGeometryTests.siA)
        let c = CrystalCoordination.unitCell(cell: cell, sites: sites, bonds: bonds)
        XCTAssertEqual(c, CrystalCoordination(CrystalGeometryTests.silicon()))
        XCTAssertFalse(CrystalCoordination.hasPolyhedra(cell: cell, sites: sites, bonds: bonds))
        XCTAssertFalse(CrystalCoordination.hasPolyhedra(cell: cell, sites: [], bonds: [CrystalBondInput(from: 0, to: 3)]))
        // Asked for polyhedra all the same, it draws balls and sticks.
        XCTAssertEqual(CrystalDrawing.sticks(Self.layout(c, .polyhedra)).count, 16)
    }

    /// Site coordinates outside 0 to 1 and bonds reported from either end give the same polyhedra.
    func testPolyhedraDoNotDependOnHowTheBondsAreWritten() {
        let shift = SIMD3<Double>(1, -2, 0)
        let sites = [CrystalSite(fractional: [0.5, 0.5, 0.5], atomicNumber: 22), CrystalSite(fractional: SIMD3(0.5, 0.5, 0) + shift, atomicNumber: 8),
                     CrystalSite(fractional: [0.5, 0, 0.5], atomicNumber: 8), CrystalSite(fractional: [0, 0.5, 0.5], atomicNumber: 8)]
        let cell = Self.cubic(3.905)
        func far(_ s: [CrystalSite], _ pair: (Int, Int)) -> [CrystalBondInput] {
            var out: [CrystalBondInput] = []
            for (i, a) in s.enumerated() { for (j, b) in s.enumerated() where (a.atomicNumber, b.atomicNumber) == pair {
                for x in -4...4 { for y in -4...4 { for z in -4...4 where simd_length(cell * (b.fractional + SIMD3(Double(x), Double(y), Double(z)) - a.fractional)) < 2.1 {
                    out.append(CrystalBondInput(from: i, to: j, image: [x, y, z]))
                }}}
            }}
            return out
        }
        for pair in [(22, 8), (8, 22)] {
            let c = CrystalCoordination.unitCell(cell: cell, sites: sites, bonds: far(sites, pair))
            XCTAssertEqual(c.polyhedra.map(\.corners.count), [6])
            XCTAssertEqual(c.completed.atoms.count, 7)
        }
    }

    /// Ball and stick and space filling draw the plain cell, whatever the polyhedra need.
    func testOnlyThePolyhedraDrawTheCompletedScene() {
        for c in [Self.titanate, Self.magnesia] {
            XCTAssertEqual(Self.layout(c, .ballAndStick).scene, c.scene)
            XCTAssertEqual(Self.layout(c, .spaceFilling).scene, c.scene)
            XCTAssertEqual(Self.layout(c, .polyhedra).scene, c.completed)
        }
        XCTAssertEqual(Self.magnesia.scene.atoms.count, 27)
        XCTAssertEqual(Self.titanate.scene.bonds.count, 30)
    }

    /// Sites that share a place, as in an oxynitride or a solid solution on the cation site, are one corner or one centre. The second
    /// site is written one cell away and a hair off, as files do.
    func testSharedSitesMakeOnePolyhedron() throws {
        let o: [SIMD3<Double>] = [[0.5, 0.5, 0], [0.5, 0, 0.5], [0, 0.5, 0.5]]
        let hair = SIMD3<Double>(-0.0004, 0, 1)
        let sites = [CrystalSite(fractional: .zero, atomicNumber: 38), CrystalSite(fractional: [0.5, 0.5, 0.5], atomicNumber: 22, occupancy: 0.5),
                     CrystalSite(fractional: SIMD3(0.5, 0.5, 0.5) + hair, atomicNumber: 40, occupancy: 0.5)]
            + o.map { CrystalSite(fractional: $0, atomicNumber: 8, occupancy: 0.67) } + o.map { CrystalSite(fractional: $0 + hair, atomicNumber: 7, occupancy: 0.33) }
        let cell = Self.cubic(3.905)
        let bonds = [(22, 8), (22, 7), (40, 8), (40, 7)].flatMap { Self.bonds(sites, cell: cell, $0, cutoff: 2.1) }
            + [(38, 8), (38, 7)].flatMap { Self.bonds(sites, cell: cell, $0, cutoff: 2.9) }
        let c = CrystalCoordination.unitCell(cell: cell, sites: sites, bonds: bonds)
        XCTAssertEqual(c.polyhedra.count, 1, "one solid, around the shared Ti and Zr")
        let p = try XCTUnwrap(c.polyhedra.first)
        XCTAssertEqual(p.corners.count, 6)
        XCTAssertEqual(p.faces.count, 8)
        let layout = Self.layout(c, .polyhedra)
        for corner in p.corners { XCTAssertEqual(Set(layout.balls[layout.ballOfAtom[corner]].shares.map(\.atomicNumber)), [8, 7]) }
        for surface in CrystalDrawing(layout).surfaces {
            XCTAssertTrue(surface.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }, surface.name)
            XCTAssertTrue(surface.normals.allSatisfy { abs(simd_length($0) - 1) < 1e-3 }, surface.name)
        }
    }

    /// Four neighbours in one plane span no solid (PdO, tetragonal, 3.03 and 5.33 Å): nothing is offered, nothing is added; beside true
    /// solids the flat site keeps its sticks.
    func testFlatSquaresAreNoPolyhedra() {
        let cell = simd_double3x3(diagonal: [3.03, 3.03, 5.33])
        let sites = [CrystalSite(fractional: [0, 0, 0], atomicNumber: 46), CrystalSite(fractional: [0.5, 0.5, 0.5], atomicNumber: 46),
                     CrystalSite(fractional: [0, 0.5, 0.25], atomicNumber: 8), CrystalSite(fractional: [0, 0.5, 0.75], atomicNumber: 8)]
        let bonds = Self.bonds(sites, cell: cell, (46, 8), cutoff: 2.2)
        XCTAssertEqual(bonds.count, 8, "four around each Pd")
        XCTAssertFalse(CrystalCoordination.hasPolyhedra(cell: cell, sites: sites, bonds: bonds))
        let c = CrystalCoordination.unitCell(cell: cell, sites: sites, bonds: bonds)
        XCTAssertEqual(c, CrystalCoordination(.unitCell(cell: cell, sites: sites, bonds: bonds)))

        // A flat Cu on the corner beside an octahedral Ti in the middle.
        let mixed = [CrystalSite(fractional: [0, 0, 0], atomicNumber: 29), CrystalSite(fractional: [0.5, 0.5, 0.5], atomicNumber: 22),
                     CrystalSite(fractional: [0.5, 0, 0], atomicNumber: 8), CrystalSite(fractional: [0, 0.5, 0], atomicNumber: 8),
                     CrystalSite(fractional: [0.5, 0.5, 0.25], atomicNumber: 8), CrystalSite(fractional: [0.5, 0.5, 0.75], atomicNumber: 8),
                     CrystalSite(fractional: [0.5, 0, 0.5], atomicNumber: 8), CrystalSite(fractional: [0, 0.5, 0.5], atomicNumber: 8)]
        let box = simd_double3x3(diagonal: [3.9, 3.9, 7.8])
        let d = CrystalCoordination.unitCell(cell: box, sites: mixed, bonds: Self.bonds(mixed, cell: box, (29, 8), cutoff: 2.1) + Self.bonds(mixed, cell: box, (22, 8), cutoff: 2.1))
        XCTAssertEqual(Set(d.polyhedra.map { d.completed.atoms[$0.centre].atomicNumber }), [22])
        let bonded = Set(d.completed.bonds.flatMap { [$0.a, $0.b] })
        XCTAssertEqual(bonded.count, d.completed.atoms.count, "no atom floats")
        XCTAssertFalse(CrystalDrawing.sticks(Self.layout(d, .polyhedra)).isEmpty, "Cu keeps its sticks")
    }

    /// Metals that Pauling puts above phosphorus or tellurium do not become corners of a solid around it; P in a phosphate is a centre.
    func testAnAnionIsNoCentreAmongMetals() {
        XCTAssertFalse(CrystalCoordination.isCation([52], among: Array(repeating: [82], count: 6)), "Te among Pb")
        XCTAssertFalse(CrystalCoordination.isCation([15], among: Array(repeating: [74], count: 6)), "P among W")
        XCTAssertTrue(CrystalCoordination.isCation([15], among: Array(repeating: [8], count: 4)), "P among O")
        XCTAssertTrue(CrystalCoordination.isCation([14], among: Array(repeating: [8, 7], count: 4)), "Si among shared O and N")
        XCTAssertFalse(CrystalCoordination.isCation([14, 8], among: Array(repeating: [8], count: 4)), "one element of the place is no cation")
        XCTAssertFalse(CrystalCoordination.isCation([22], among: Array(repeating: [8], count: 3)))
    }

    /// The hull: faces with outward rings, squares kept whole also when slightly bent, nothing for points in one plane.
    func testHullFacesAreWholeAndTurnOutwards() {
        let cube = CrystalScene.unitCorners
        var bent = cube
        bent[4] += [0.004, -0.003, 0.005]
        let cuboctahedron: [SIMD3<Double>] = [[1, 1, 0], [1, -1, 0], [-1, 1, 0], [-1, -1, 0], [1, 0, 1], [1, 0, -1], [-1, 0, 1], [-1, 0, -1],
                                              [0, 1, 1], [0, 1, -1], [0, -1, 1], [0, -1, -1]]
        for (points, sizes) in [(cube, [4: 6]), (bent, [4: 6]), (cuboctahedron, [3: 8, 4: 6])] {
            let faces = CrystalCoordination.hull(points)
            XCTAssertEqual(Dictionary(grouping: faces, by: \.count).mapValues(\.count), sizes)
            let middle = points.reduce(.zero, +) / Double(points.count)
            var edges: [SIMD2<Int>: Int] = [:]
            for f in faces {
                let normal = simd_cross(points[f[1]] - points[f[0]], points[f[2]] - points[f[1]])
                XCTAssertGreaterThan(simd_dot(normal, points[f[0]] - middle), 0)
                for i in f.indices { edges[[f[i], f[(i + 1) % f.count]], default: 0] += 1 }
            }
            for (e, n) in edges { XCTAssertEqual(n, 1); XCTAssertEqual(edges[[e.y, e.x]], 1, "each edge joins two faces") }
        }
        XCTAssertTrue(CrystalCoordination.hull([[0, 0, 0], [1, 0, 0], [0, 1, 0], [1, 1, 0]]).isEmpty)
        XCTAssertTrue(CrystalCoordination.hull(Array(repeating: [1, 1, 1], count: 5)).isEmpty)
    }

    // MARK: - Shading

    /// The closed form against a count of random directions, for spheres above, cut by and below the horizon.
    func testBlockedLightAgreesWithCounting() {
        var state: UInt64 = 42
        func random() -> Double {   // SplitMix64, so the test is the same every time
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
        }
        var rays: [SIMD3<Double>] = []
        for _ in 0..<40_000 {   // cosine-weighted about z
            let r = random().squareRoot(), a = random() * 2 * .pi
            rays.append([r * cos(a), r * sin(a), (1 - r * r).squareRoot()])
        }
        for (offset, radius) in [([0, 0, 2], 1.0), ([1.5, 0, 1], 0.8), ([2, 0, 0], 1), ([1.2, 0, 0.1], 1), ([1.5, 0, -0.6], 1), ([0, 1.05, 0.2], 1),
                                 ([1.5, 0, -1.4], 1), ([0, 0, -3], 1)] as [(SIMD3<Double>, Double)] {
            let hit = rays.count { ray in
                let along = simd_dot(ray, offset)
                return along > 0 && simd_length_squared(offset) - along * along < radius * radius
            }
            let got = CrystalShading.blocked(offset: SIMD3<Float>(offset), normal: [0, 0, 1], radius: Float(radius))
            XCTAssertEqual(Double(got), Double(hit) / Double(rays.count), accuracy: 0.01, "\(offset), radius \(radius)")
        }
        XCTAssertEqual(CrystalShading.blocked(offset: [0, 0, 0.5], normal: [0, 0, 1], radius: 1), 1, "inside")
    }

    /// Touching balls darken each other where they meet and leave their free sides bright; an atom alone has no shade.
    func testShadeGathersWhereBallsMeet() throws {
        let pair = CrystalScene(atoms: [CrystalAtom(position: .zero, atomicNumber: 14), CrystalAtom(position: [2.35, 0, 0], atomicNumber: 14)])
        let s = try XCTUnwrap(CrystalDrawing(CrystalLayout(scene: pair, appearance: CrystalAppearance(style: .spaceFilling))).surfaces.first)
        let half = s.positions.count / 2
        for i in 0..<half {
            if s.normals[i].x > 0.98 { XCTAssertLessThan(s.openness[i], 0.2) }
            if s.normals[i].x < -0.1 { XCTAssertEqual(s.openness[i], 1, accuracy: 1e-5) }
        }
        let alone = CrystalDrawing(CrystalLayout(scene: CrystalScene(atoms: [CrystalAtom(position: .zero, atomicNumber: 14)])))
        XCTAssertEqual(alone.surfaces[0].openness.min(), 1)
    }

    /// The strongest blockers come first however few there are: a stick is shaded by the first six, which around titanium are its oxygens.
    func testTheStrongestBlockersComeFirst() {
        let a = 3.905, sr = [SIMD3(0.0, 0, 0), SIMD3(a, 0, 0), SIMD3(0, a, 0), SIMD3(0, 0, a), SIMD3(a, a, 0), SIMD3(a, 0, a), SIMD3(0, a, a), SIMD3(a, a, a)]
        let o = [SIMD3(a / 2, a / 2, 0), SIMD3(a / 2, 0, a / 2), SIMD3(0, a / 2, a / 2), SIMD3(a / 2, a / 2, a), SIMD3(a / 2, a, a / 2), SIMD3(a, a / 2, a / 2)]
        let atoms = [CrystalAtom(position: [a / 2, a / 2, a / 2], atomicNumber: 22)] + sr.map { CrystalAtom(position: $0, atomicNumber: 38) }
            + o.map { CrystalAtom(position: $0, atomicNumber: 8) }
        let layout = CrystalLayout(scene: CrystalScene(atoms: atoms))
        let around = CrystalShading.neighbours(of: layout.balls, centre: layout.centre, limit: 40)
        let middle = SIMD3<Float>(layout.balls[0].position - layout.centre)
        let first = around.blockers[around.ranges[0]].prefix(6)
        XCTAssertEqual(first.count, 6)
        for b in first { XCTAssertEqual(Double(simd_distance(b.centre, middle)), a / 2, accuracy: 1e-4) }
    }

    /// The table: brighter with openness and towards the front, white only at its best corner, and never black.
    func testShadeTable() {
        let n = CrystalStudio.shadeSize, table = CrystalStudio.shadeTable()
        XCTAssertEqual(table.count, n * n * 4)
        func at(_ row: Int, _ column: Int) -> UInt8 { table[(row * n + column) * 4] }
        XCTAssertEqual(at(0, n - 1), 255)
        for i in 1..<n {
            XCTAssertGreaterThanOrEqual(at(0, i), at(0, i - 1))
            XCTAssertLessThanOrEqual(at(i, n - 1), at(i - 1, n - 1))
        }
        XCTAssertGreaterThan(at(n - 1, 0), 60)
        XCTAssertEqual(CrystalStudio.coordinate(0), 0.5 / Float(n), accuracy: 1e-7)
        XCTAssertEqual(CrystalStudio.coordinate(1), 1 - 0.5 / Float(n), accuracy: 1e-6)
    }

    /// Depth follows the turn: the atom towards the reader reads the front of the table, whichever side of the crystal it is.
    func testDepthFollowsTheTurn() throws {
        let layout = CrystalLayout(scene: CrystalScene(atoms: [CrystalAtom(position: [0, 0, -4], atomicNumber: 14), CrystalAtom(position: [0, 0, 4], atomicNumber: 14)]))
        let drawing = CrystalDrawing(layout), s = try XCTUnwrap(drawing.surfaces.first), half = s.positions.count / 2
        for (direction, front) in [(SIMD3<Double>(0, 0, 1), 1), ([0, 0, -1], 0)] {
            var uv = [SIMD2<Float>](repeating: .zero, count: s.positions.count)
            uv.withUnsafeMutableBufferPointer {
                CrystalDrawing.writeShade(of: s, radius: drawing.radius, orientation: CrystalTurn.lookingDown(direction, up: [0, 1, 0]), into: $0)
            }
            // The table's front row is the top of the picture: v near 1.
            let means = [uv[..<half], uv[half...]].map { $0.reduce(0) { $0 + $1.y } / Float(half) }
            XCTAssertGreaterThan(means[front], 0.85)
            XCTAssertLessThan(means[1 - front], 0.15)
            XCTAssertTrue(uv.allSatisfy { $0.x > 0 && $0.x < 1 && $0.y > 0 && $0.y < 1 })
        }
    }

    /// The light: the key lamp at the upper left in front, no side black, and matt white under it bright but not blown out.
    func testTheStudioLightsEverySide() {
        func arriving(_ normal: SIMD3<Double>) -> Double {
            let w = 128, h = 64
            var sum = 0.0
            for row in 0..<h {
                let weight = cos((0.5 - (Double(row) + 0.5) / Double(h)) * .pi) * (2 * .pi / Double(w)) * (.pi / Double(h)) / .pi
                for column in 0..<w {
                    let d = CrystalStudio.direction(column: column, row: row, width: w, height: h)
                    sum += max(0, simd_dot(d, normal)) * weight * CrystalStudio.light(from: d).y
                }
            }
            return sum
        }
        let key = arriving(CrystalStudio.key.direction), front = arriving([0, 0, 1]), dark = arriving(simd_normalize([0.5, -0.8, 0.3]))
        XCTAssertGreaterThan(key, 0.8); XCTAssertLessThan(key, 1.45)
        XCTAssertGreaterThan(front, 0.4)
        XCTAssertGreaterThan(dark, 0.15)
        XCTAssertGreaterThan(key, 2 * dark, "the light has a side")
        // The picture of the surroundings: up is its top row, and no value passes the peak it is divided by.
        XCTAssertGreaterThan(CrystalStudio.direction(column: 0, row: 0, width: 128, height: 64).y, 0.99)
        XCTAssertGreaterThan(CrystalStudio.direction(column: 96, row: 32, width: 128, height: 64).x, 0.99)
        for x in stride(from: -1.0, through: 1, by: 0.1) { for y in stride(from: -1.0, through: 1, by: 0.1) { for z in [-1.0, 1] {
            let c = CrystalStudio.light(from: simd_normalize([x, y, z]))
            XCTAssertLessThanOrEqual(max(c.x, c.y, c.z), CrystalStudio.peak)
        }}}
        XCTAssertEqual(CrystalStudio.surroundings(width: 8, height: 4).count, 128)
    }

    // MARK: - Meshes

    /// Every lit triangle faces outwards, every normal has length 1, and the balls of a shared site close to a whole sphere.
    func testMeshesAreWoundOutwards() {
        let shared = CrystalCoordination(CrystalScene(atoms: [CrystalAtom(position: .zero, atomicNumber: 13, occupancy: 0.6),
                                                                     CrystalAtom(position: .zero, atomicNumber: 12, occupancy: 0.3)]))
        for (c, style) in [(Self.titanate, CrystalStyle.ballAndStick), (Self.magnesia, .polyhedra), (Self.blende, .spaceFilling), (shared, .ballAndStick)] {
            for s in CrystalDrawing(Self.layout(c, style)).surfaces {
                XCTAssertEqual(s.positions.count, s.normals.count); XCTAssertEqual(s.positions.count, s.openness.count)
                XCTAssertEqual(s.triangles.count % 3, 0)
                var inwards = 0
                for t in stride(from: 0, to: s.triangles.count, by: 3) {
                    let i = s.triangles[t..<t + 3].map(Int.init)
                    let n = simd_cross(s.positions[i[1]] - s.positions[i[0]], s.positions[i[2]] - s.positions[i[0]])
                    if simd_dot(n, s.normals[i[0]] + s.normals[i[1]] + s.normals[i[2]]) <= 0 { inwards += 1 }
                }
                XCTAssertEqual(inwards, 0, "\(s.name), \(style)")
                XCTAssertTrue(s.normals.allSatisfy { abs(simd_length($0) - 1) < 1e-4 }, s.name)
                XCTAssertTrue(s.openness.allSatisfy { $0 >= 0 && $0 <= 1 }, s.name)
            }
        }
        let wedges = CrystalDrawing(Self.layout(shared, .ballAndStick)).surfaces
        XCTAssertEqual(wedges.map(\.name), ["atoms-13", "atoms-12", "atoms-vacant"])
        let area = wedges.map { s in
            stride(from: 0, to: s.triangles.count, by: 3).reduce(0.0) { sum, t in
                let i = s.triangles[t..<t + 3].map(Int.init)
                return sum + Double(simd_length(simd_cross(s.positions[i[1]] - s.positions[i[0]], s.positions[i[2]] - s.positions[i[0]]))) / 2
            }
        }
        let whole = area.reduce(0, +)
        for (got, expected) in zip(area, [0.6, 0.3, 0.1]) { XCTAssertEqual(got / whole, expected, accuracy: 0.002) }
        XCTAssertEqual(whole, 4 * .pi * pow(CrystalLayout(shared).balls[0].radius, 2), accuracy: 0.02 * whole)
    }

    /// Glass faces are one surface per polyhedron, so the renderer can sort them; very many are opaque and share a surface.
    func testManyPolyhedraAreOpaque() {
        XCTAssertEqual(CrystalDrawing(Self.layout(Self.magnesia, .polyhedra)).surfaces.count { $0.name == "polyhedra-12" }, 14)
        let sites = Self.fcc.map { CrystalSite(fractional: $0, atomicNumber: 12) } + Self.fcc.map { CrystalSite(fractional: $0 + [0.5, 0.5, 0.5], atomicNumber: 8) }
        let cell = Self.cubic(4.212)
        let block = CrystalCoordination.unitCell(cell: cell, sites: sites, bonds: Self.bonds(sites, cell: cell, (12, 8), cutoff: 2.3), repeats: [3, 3, 3])
        XCTAssertGreaterThan(block.polyhedra.count, CrystalDrawing.mostGlass)
        let faces = CrystalDrawing(Self.layout(block, .polyhedra)).surfaces.filter { $0.name == "polyhedra-12" }
        XCTAssertEqual(faces.map(\.finish), [.solid])
    }

    /// A 24 000-atom slab stays under two million triangles; a cell of a few atoms gets the finest balls.
    func testLargeScenesAreDrawnCoarser() {
        let n = 29
        var atoms: [CrystalAtom] = []
        for x in 0..<n { for y in 0..<n { for z in 0..<n { atoms.append(CrystalAtom(position: SIMD3(Double(x), Double(y), Double(z)) * 2.5, atomicNumber: 13)) } } }
        let slab = CrystalScene(atoms: atoms, outline: SIMD3(repeating: 2.5 * Double(n)))
        XCTAssertLessThan(CrystalDrawing(CrystalLayout(scene: slab)).triangleCount, 2_000_000)
        XCTAssertEqual(CrystalDrawing.Detail(balls: 18).subdivisions, 4)
        for (balls, triangles) in [(80, 5120), (800, 1280), (4000, 320)] {
            XCTAssertLessThan(balls * triangles, 1_300_000)
            XCTAssertEqual(CrystalMesh.icosphere(subdivisions: CrystalDrawing.Detail(balls: balls).subdivisions).triangles.count / 3, triangles)
        }
    }

    /// The cell's lines get thicker under Increase Contrast, and in Å with the size of the scene.
    func testCellLines() throws {
        func cell(_ layout: CrystalLayout, _ contrast: Bool) throws -> CrystalSurface {
            try XCTUnwrap(CrystalDrawing(layout, increasedContrast: contrast).surfaces.first { $0.name == "cell" })
        }
        let si = CrystalLayout(scene: CrystalGeometryTests.silicon())
        XCTAssertEqual(try cell(si, true).color, CrystalPalette.cellEdge)
        XCTAssertLessThan(try cell(si, false).color.max(), CrystalPalette.cellEdge.max(), "quieter without it")
        XCTAssertGreaterThan(try XCTUnwrap(cell(si, true).positions.map(\.x).max()), try XCTUnwrap(cell(si, false).positions.map(\.x).max()))
        XCTAssertNil(CrystalDrawing(CrystalLayout(scene: CrystalGeometryTests.silicon(), showsUnitCell: false)).surfaces.first { $0.name == "cell" })
    }

    // MARK: - Camera

    private static let pane = CGSize(width: 640, height: 480)

    /// In parallel projection every point, hover and label is where `CrystalProjection` puts it.
    func testTheParallelViewpointIsTheProjectionOfToday() {
        let scene = Self.titanate.scene, orientation = CrystalTurn.lookingDown([2, 1, 5], up: [0, 1, 0])
        for size in [Self.pane, CGSize(width: 300, height: 700), CGSize(width: 30, height: 700)] {
            let old = CrystalProjection(scene: scene, orientation: orientation, size: size)
            let new = CrystalViewpoint(CrystalLayout(scene: scene), orientation: orientation, size: size)
            XCTAssertEqual(new.scale, old.scale, accuracy: 1e-9)
            for atom in scene.atoms {
                let a = old.project(atom.position), b = new.project(atom.position)
                XCTAssertEqual(a.point.x, b.point.x, accuracy: 1e-9); XCTAssertEqual(a.point.y, b.point.y, accuracy: 1e-9)
                XCTAssertEqual(a.depth, b.depth, accuracy: 1e-9)
                XCTAssertEqual(old.atom(at: a.point, in: scene), new.ball(at: a.point))
            }
            XCTAssertEqual(old.labelledAtoms(in: scene).map(\.index), new.labelledBalls().map(\.index))
        }
    }

    /// In perspective nearer atoms are larger, the middle stays the middle, and in any turn everything stays on the pane and clear of the camera.
    func testPerspectiveFitsThePane() throws {
        for size in [Self.pane, CGSize(width: 300, height: 700)] {
            for direction in [SIMD3<Double>(1, 1, 1), [1, 0, 0], [3, 1, 2]] {
                let p = CrystalViewpoint(Self.layout(Self.magnesia, .spaceFilling, perspective: true),
                                         orientation: CrystalTurn.lookingDown(direction, up: [0, 0, 1]), size: size)
                let middle = p.project(p.layout.centre).point
                XCTAssertEqual(middle.x, size.width / 2, accuracy: 1e-9); XCTAssertEqual(middle.y, size.height / 2, accuracy: 1e-9)
                XCTAssertGreaterThan(try XCTUnwrap(p.distance), 2 * p.layout.radius)
                for (i, ball) in p.layout.balls.enumerated() {
                    let at = p.project(ball.position).point, r = p.seenRadius(i)
                    XCTAssertGreaterThan(at.x - r, 0); XCTAssertLessThan(at.x + r, size.width)
                    XCTAssertGreaterThan(at.y - r, 0); XCTAssertLessThan(at.y + r, size.height)
                }
            }
        }
        let layout = CrystalLayout(scene: CrystalScene(atoms: [CrystalAtom(position: [0, 0, -3], atomicNumber: 14), CrystalAtom(position: [0, 0, 3], atomicNumber: 14)]),
                                   appearance: CrystalAppearance(perspective: true))
        let p = CrystalViewpoint(layout, orientation: matrix_identity_double3x3, size: Self.pane)
        XCTAssertGreaterThan(p.seenRadius(1), 1.2 * p.seenRadius(0))
        XCTAssertEqual(p.ball(at: CGPoint(x: 320, y: 240)), 1, "the front one")
    }

    /// The camera RealityKit gets draws what the numbers say: its vertical angle and distance give the same scale in the middle.
    func testTheLensMatchesTheScale() throws {
        for size in [Self.pane, CGSize(width: 300, height: 700)] {
            let p = CrystalViewpoint(Self.layout(Self.blende, .ballAndStick, perspective: true), orientation: matrix_identity_double3x3, size: size)
            let angle = try XCTUnwrap(p.verticalFieldOfView), distance = try XCTUnwrap(p.distance)
            XCTAssertEqual(size.height / 2 / (tan(angle / 2) * distance), p.scale, accuracy: 1e-9)
        }
    }

    /// A finger finds an atom within the same points on the pane at the front and at the back, whatever the lens.
    func testATouchReachesTheSamePointsAtEveryDepth() {
        let scene = CrystalScene(atoms: [CrystalAtom(position: [-20, 0, 25], atomicNumber: 8), CrystalAtom(position: [20, 0, -25], atomicNumber: 8)])
        for perspective in [false, true] {
            let p = CrystalViewpoint(CrystalLayout(scene: scene, appearance: CrystalAppearance(perspective: perspective)),
                                     orientation: matrix_identity_double3x3, size: Self.pane)
            for i in 0...1 {
                let at = p.project(scene.atoms[i].position).point
                XCTAssertEqual(p.ball(touchedAt: CGPoint(x: at.x, y: at.y + 21)), i)
                XCTAssertNil(p.ball(touchedAt: CGPoint(x: at.x, y: at.y + 23)))
                XCTAssertNil(p.ball(at: CGPoint(x: at.x, y: at.y + 12)))
            }
        }
    }

    /// VoiceOver hears of what is drawn. Red before: the sticks of ball and stick were counted in every style.
    func testTheSpokenValueCountsWhatIsDrawn() {
        func words(_ c: CrystalCoordination, _ style: CrystalStyle) -> String { CrystalDrawing(Self.layout(c, style)).words.value }
        let atoms = "15 atoms: 8 strontium, 6 oxygen, 1 titanium"
        XCTAssertEqual(words(Self.titanate, .ballAndStick), atoms + ", 30 bonds, unit cell shown")
        XCTAssertEqual(words(Self.titanate, .ballAndStick), CrystalDescription.value(Self.titanate.scene, showsUnitCell: true), "as without a style")
        XCTAssertEqual(words(Self.titanate, .spaceFilling), atoms + ", unit cell shown, space filling")
        XCTAssertEqual(words(Self.titanate, .polyhedra), atoms + ", 1 polyhedron, unit cell shown")
        let slab = CrystalCoordination(Self.titanate.scene)
        XCTAssertEqual(words(slab, .polyhedra), words(slab, .ballAndStick), "without polyhedra, ball and stick is drawn")
        XCTAssertEqual(words(CrystalCoordination(.empty), .ballAndStick), "No atoms")
    }

    /// (Mg0.8Fe0.2)O and one with vacancies: a shared site is one ball and one entry, each stick counts once. Red before: 14 magnesium,
    /// 14 iron and 108 bonds were counted, an 80:20 solution heard as equal parts.
    func testASharedSiteIsSpokenOfAsOne() {
        func rockSalt(_ metals: [(z: Int, occupancy: Double)]) -> CrystalDrawnWords {
            let sites = metals.flatMap { m in Self.fcc.map { CrystalSite(fractional: $0, atomicNumber: m.z, occupancy: m.occupancy) } }
                + Self.fcc.map { CrystalSite(fractional: $0 + [0.5, 0.5, 0.5], atomicNumber: 8) }
            let cell = Self.cubic(4.24)
            let bonds = metals.flatMap { Self.bonds(sites, cell: cell, ($0.z, 8), cutoff: 2.3) }
            return CrystalDrawing(Self.layout(.unitCell(cell: cell, sites: sites, bonds: bonds), .ballAndStick)).words
        }
        let solution = rockSalt([(12, 0.8), (26, 0.2)])
        XCTAssertEqual(solution.value, "27 sites: 14 of 80 % magnesium and 20 % iron, 13 oxygen, 54 bonds, unit cell shown")
        XCTAssertFalse(solution.showsVacancy)
        let deficient = rockSalt([(26, 0.9)])
        XCTAssertEqual(deficient.value, "27 sites: 14 of 90 % iron and 10 % vacant, 13 oxygen, 54 bonds, unit cell shown")
        XCTAssertTrue(deficient.showsVacancy)
    }

    /// The view's one VoiceOver element speaks for the pane: the atoms to come, then what is drawn with the lens, or that it failed.
    func testTheViewSpeaksForThePane() {
        func spoken(_ report: CrystalPaneReport, perspective: Bool = false) -> String {
            report.spoken(before: Self.titanate.scene, showsUnitCell: false, perspective: perspective)
        }
        let words = CrystalDrawing(Self.layout(Self.titanate, .polyhedra)).words
        XCTAssertEqual(spoken(.drawing), CrystalDescription.value(Self.titanate.scene, showsUnitCell: false))
        XCTAssertEqual(spoken(.drawn(words)), words.value)
        XCTAssertEqual(spoken(.drawn(words), perspective: true), words.value + ", perspective")
        XCTAssertEqual(spoken(.failed, perspective: true), "The crystal could not be drawn.")
    }

    /// A dimmed Polyhedra says why on the control itself.
    func testTheStylesHelpSaysWhyThereAreNoPolyhedra() {
        XCTAssertEqual(CrystalStyle.ballAndStick.help(noPolyhedra: nil), CrystalStyle.ballAndStick.help)
        XCTAssertEqual(CrystalStyle.ballAndStick.help(noPolyhedra: "No polyhedra: a slab."), "Small balls joined by bonds. No polyhedra: a slab.")
    }

    /// The words and the saved form.
    func testAppearanceIsPlainData() throws {
        let saved = try JSONEncoder().encode(CrystalAppearance(style: .polyhedra, perspective: true))
        XCTAssertEqual(try JSONDecoder().decode(CrystalAppearance.self, from: saved), CrystalAppearance(style: .polyhedra, perspective: true))
        XCTAssertEqual(CrystalStyle.allCases.map(\.title), ["Ball and Stick", "Space Filling", "Polyhedra"])
    }

    // MARK: - Lens and spin

    /// The other lens leaves every ball where it is, so a pane keeps its meshes.
    func testTheLensMovesNoBall() {
        let layout = CrystalLayout(scene: CrystalGeometryTests.silicon())
        let near = layout.seen(inPerspective: true)
        XCTAssertTrue(near.appearance.perspective)
        XCTAssertEqual(near.balls, layout.balls)
        XCTAssertEqual(near.seen(inPerspective: false), layout)
    }

    /// A spin starts and ends exactly, goes the short way and never bends the axes.
    func testASpinGoesTheShortWay() {
        let start = CrystalTurn.lookingDown([0, 0, 1], up: [0, 1, 0]), end = CrystalTurn.lookingDown([1, 1, 0], up: [0, 0, 1])
        let whole = CrystalTurn.angle(from: start, to: end)
        var spin = CrystalSpin(from: start, to: end, duration: 0.35)
        XCTAssertLessThan(CrystalTurn.angle(from: start, to: spin.orientation), 1e-6)
        var last = 0.0
        for _ in 0..<20 {
            spin.advance(by: 0.0175)
            let now = spin.orientation
            let done = CrystalTurn.angle(from: start, to: now), left = CrystalTurn.angle(from: now, to: end)
            XCTAssertEqual(done + left, whole, accuracy: 1e-6, "on the shortest way")
            XCTAssertGreaterThanOrEqual(done, last - 1e-9)
            XCTAssertEqual(now.determinant, 1, accuracy: 1e-9)
            last = done
        }
        spin.advance(by: 0.01)
        XCTAssertTrue(spin.isOver)
        XCTAssertEqual(spin.orientation, end)
    }

    // MARK: - From the review

    /// Every element of a shared ball is in sight from every side, not only along the cell's axis.
    func testASharedBallShowsItsElementsFromEverySide() {
        let scene = CrystalScene(atoms: [CrystalAtom(position: .zero, atomicNumber: 13, occupancy: 0.8), CrystalAtom(position: .zero, atomicNumber: 12, occupancy: 0.2)])
        let surfaces = CrystalDrawing(CrystalLayout(scene: scene)).surfaces
        XCTAssertEqual(surfaces.count, 2)
        for step in 0..<24 {
            let angle = Float(step) / 24 * 2 * .pi
            for view in [SIMD3<Float>(cos(angle), sin(angle), 0), [0, cos(angle), sin(angle)], [0, 0, 1]] {
                // The area each colour covers in the picture: its triangles that face the reader, foreshortened.
                let seen = surfaces.map { s in
                    stride(from: 0, to: s.triangles.count, by: 3).reduce(Float.zero) { sum, t in
                        let a = s.positions[Int(s.triangles[t])], b = s.positions[Int(s.triangles[t + 1])], c = s.positions[Int(s.triangles[t + 2])]
                        return sum + max(simd_dot(simd_cross(b - a, c - a), view), 0)
                    }
                }
                // At worst Mg's wedge of 36° lies half on each edge of the disc: 1 - cos 18° = 4.9 %.
                XCTAssertGreaterThan(seen.min()! / seen.reduce(0, +), 0.045, "seen from \(view)")
            }
        }
    }

    /// A stick's open end lies inside its ball, also inside the small balls of a polyhedron's corners.
    func testSticksBeginInsideTheirBalls() throws {
        for (z, style) in [(8, CrystalStyle.ballAndStick), (1, .ballAndStick), (14, .polyhedra)] {
            let scene = CrystalScene(atoms: [CrystalAtom(position: .zero, atomicNumber: z), CrystalAtom(position: [2.4, 0, 0], atomicNumber: z)], bonds: [CrystalBond(0, 1)])
            let layout = CrystalLayout(scene: scene, appearance: CrystalAppearance(style: style))
            let stick = try XCTUnwrap(CrystalDrawing(layout).surfaces.first { $0.name.hasPrefix("bonds") })
            let ball = SIMD3<Float>(layout.balls[0].position - layout.centre)
            XCTAssertLessThan(try XCTUnwrap(stick.positions.map { simd_length($0 - ball) }.min()), Float(layout.balls[0].radius))
        }
        // The corner of a solid that also bonds outside it: C with a stick to O, O a corner of CaO6.
        let r = 0.5 * CrystalElements.ballRadius(z: 8), rim = max(r * r - 0.16 * 0.16, 0).squareRoot() * 0.9
        XCTAssertLessThan((rim * rim + 0.16 * 0.16).squareRoot(), r)
    }

    /// The symbols under Differentiate Without Color read on every element, near and far.
    func testSymbolsReadOnEveryBall() {
        for z in 1...103 {
            let scene = CrystalScene(atoms: [CrystalAtom(position: [0, 0, -9], atomicNumber: z), CrystalAtom(position: .zero, atomicNumber: z), CrystalAtom(position: [0, 0, 9], atomicNumber: z)])
            let v = CrystalViewpoint(CrystalLayout(scene: scene), orientation: matrix_identity_double3x3, size: CGSize(width: 300, height: 300))
            for i in 0..<3 {
                let y = v.luminance(i)
                XCTAssertGreaterThan(v.takesBlackLetters(i) ? CrystalViewpoint.contrast(ofBlackOn: y) : CrystalViewpoint.contrast(ofWhiteOn: y), 4.5)
            }
            XCTAssertGreaterThan(v.luminance(2), v.luminance(0), "the far one is darker")
        }
    }

    /// An atom without a position is left out instead of stopping the app; one far away does not either.
    func testDamagedPositionsDoNotCrash() {
        let scene = CrystalScene(atoms: [CrystalAtom(position: .zero, atomicNumber: 14, occupancy: 0.5), CrystalAtom(position: [.nan, 0, 0], atomicNumber: 8),
                                         CrystalAtom(position: [2, 0, 0], atomicNumber: 6), CrystalAtom(position: [1e15, 0, 0], atomicNumber: 6)], bonds: [CrystalBond(0, 1), CrystalBond(0, 2)])
        for style in CrystalStyle.allCases {
            let layout = CrystalLayout(scene: scene, appearance: CrystalAppearance(style: style))
            XCTAssertEqual(layout.balls.count, 3)
            XCTAssertEqual(layout.scene.bonds, [CrystalBond(0, 1)])
            XCTAssertFalse(CrystalDrawing(layout).surfaces.isEmpty)
        }
    }

    /// The chip stays whole inside the pane and off the pointer and the finger wherever there is room.
    func testTheChipStaysInsideThePane() {
        let pane = CGSize(width: 400, height: 300)
        for chip in [CGSize(width: 90, height: 26), CGSize(width: 240, height: 60)] {
            for x in stride(from: 0.0, through: 400, by: 20) { for y in stride(from: 0.0, through: 300, by: 20) { for finger in [false, true] {
                let point = CGPoint(x: x, y: y)
                let o = CrystalChipPlace.origin(of: chip, beside: point, underFinger: finger, in: pane)
                XCTAssertGreaterThanOrEqual(min(o.x, o.y), 6)
                XCTAssertLessThanOrEqual(o.x + chip.width, 394)
                XCTAssertLessThanOrEqual(o.y + chip.height, 294)
                let covers = o.x < x && x < o.x + chip.width && o.y < y && y < o.y + chip.height
                XCTAssertFalse(covers, "\(chip) covers \(point)")
            }}}
        }
        XCTAssertEqual(CrystalChipPlace.origin(of: CGSize(width: 90, height: 30), beside: .zero, underFinger: true, in: CGSize(width: 40, height: 20),
                                               clearOf: .zero), CGPoint(x: 6, y: 6))
        XCTAssertEqual(CrystalChipPlace.widest(in: CGSize(width: 120, height: 90)), 108)
    }

    /// iPad has a menu button in the upper left corner, drawn over the chip: the name stands beside it, or below it in a narrow pane,
    /// still whole and still not under the finger. Red before: the corner was unknown to the styled pane, and the name lay under it.
    func testTheChipKeepsClearOfTheMenuButton() {
        let corner = CGSize(width: 54, height: 54)
        for (pane, chip) in [(CGSize(width: 400, height: 300), CGSize(width: 90, height: 28)), (CGSize(width: 400, height: 300), CGSize(width: 240, height: 60)),
                             (CGSize(width: 200, height: 300), CGSize(width: 180, height: 40))] {
            for x in stride(from: 0.0, through: pane.width, by: 10) { for y in stride(from: 0.0, through: pane.height, by: 10) { for finger in [false, true] {
                let o = CrystalChipPlace.origin(of: chip, beside: CGPoint(x: x, y: y), underFinger: finger, in: pane, clearOf: corner)
                XCTAssertFalse(o.x < corner.width && o.y < corner.height, "\(chip) at \(o) lies under the button, pointed at \(x), \(y)")
                XCTAssertGreaterThanOrEqual(min(o.x, o.y), 6)
                XCTAssertLessThanOrEqual(o.x + chip.width, pane.width - 6)
                XCTAssertLessThanOrEqual(o.y + chip.height, pane.height - 6)
                XCTAssertFalse(o.x < x && x < o.x + chip.width && o.y < y && y < o.y + chip.height, "\(chip) covers \(x), \(y)")
            }}}
        }
        XCTAssertEqual(CrystalChipPlace.origin(of: CGSize(width: 90, height: 28), beside: CGPoint(x: 60, y: 80), underFinger: true,
                                               in: CGSize(width: 400, height: 300), clearOf: corner), CGPoint(x: 54, y: 22))
    }

    /// Fluorapatite, P6_3/m, a = 9.367 Å, c = 6.884 Å (Hughes, Cameron and Crowley 1989), with every bond the kit's table of cut-offs
    /// gives, Ca-P among them: the phosphate groups are tetrahedra, no P is a corner, and no stick runs to a P from outside.
    func testApatiteShowsItsPhosphates() {
        let sixfold: (Double, Double) -> [SIMD2<Double>] = { x, y in [[x, y], [-y, x - y], [y - x, -x]] }
        /// x, y, 1/4 and its images under the screw axis, on the mirror.
        func mirror(_ x: Double, _ y: Double) -> [SIMD3<Double>] {
            sixfold(x, y).flatMap { [SIMD3($0.x, $0.y, 0.25), SIMD3(-$0.x, -$0.y, 0.75)] }
        }
        func general(_ x: Double, _ y: Double, _ z: Double) -> [SIMD3<Double>] {
            sixfold(x, y).flatMap { [SIMD3($0.x, $0.y, z), SIMD3(-$0.x, -$0.y, z + 0.5), SIMD3(-$0.x, -$0.y, -z), SIMD3($0.x, $0.y, 0.5 - z)] }
        }
        let parts: [(Int, [SIMD3<Double>])] = [
            (20, [[1.0 / 3, 2.0 / 3, 0.0011], [2.0 / 3, 1.0 / 3, 0.5011], [2.0 / 3, 1.0 / 3, -0.0011], [1.0 / 3, 2.0 / 3, 0.4989]]),
            (20, mirror(-0.00712, 0.24227)), (15, mirror(0.36895, 0.3985)), (8, mirror(0.4849, 0.3273)), (8, mirror(0.4667, 0.5875)),
            (8, general(0.2575, 0.3421, 0.0705)), (9, [[0, 0, 0.25], [0, 0, 0.75]]),
        ]
        let sites = parts.flatMap { part in part.1.map { CrystalSite(fractional: $0, atomicNumber: part.0) } }
        XCTAssertEqual(sites.count, 42, "Ca10 (PO4)6 F2")
        let a = 9.367, cell = simd_double3x3(columns: ([a, 0, 0], [-a / 2, a * 3.0.squareRoot() / 2, 0], [0, 0, 6.884]))
        let bonds = [(20, 8, 2.8), (20, 9, 2.6), (20, 15, 3.41), (15, 8, 1.8)].flatMap { Self.bonds(sites, cell: cell, ($0.0, $0.1), cutoff: $0.2) }
        XCTAssertTrue(bonds.contains { sites[$0.from].atomicNumber == 20 && sites[$0.to].atomicNumber == 15 }, "the table joins Ca and P")
        let c = CrystalCoordination.unitCell(cell: cell, sites: sites, bonds: bonds)
        func z(_ atom: Int) -> Int { c.completed.atoms[atom].atomicNumber }
        let phosphates = c.polyhedra.filter { z($0.centre) == 15 }
        XCTAssertGreaterThanOrEqual(phosphates.count, 6)
        for p in phosphates { XCTAssertEqual(p.corners.map(z), [8, 8, 8, 8]); XCTAssertEqual(p.faces.count, 4) }
        XCTAssertFalse(c.polyhedra.contains { $0.corners.contains { z($0) == 15 } })
        XCTAssertFalse(c.completed.bonds.contains { Set([z($0.a), z($0.b)]) == [20, 15] })
        XCTAssertTrue(c.scene.bonds.contains { Set([z($0.a), z($0.b)]) == [20, 15] }, "ball and stick shows the bonds it was given")
    }

    /// Mo and W are cations beside Te, though Pauling puts them above it.
    func testAMetalIsTheCationBesideTellurium() {
        XCTAssertTrue(CrystalCoordination.isCation([42], among: Array(repeating: [52], count: 6)))
        XCTAssertTrue(CrystalCoordination.isCation([74], among: Array(repeating: [52, 34], count: 6)))
        XCTAssertFalse(CrystalCoordination.isCation([8], among: Array(repeating: [15], count: 4)), "O among P")
    }

    /// A site split into two halves 0.9 Å apart does not shrink the crystal around it; two full atoms that close would.
    func testASplitSiteDoesNotShrinkTheCrystal() {
        func scale(_ occupancy: Double) -> Double {
            let scene = CrystalScene(atoms: [CrystalAtom(position: .zero, atomicNumber: 14), CrystalAtom(position: [2.35, 0, 0], atomicNumber: 14),
                                             CrystalAtom(position: [0, 6, 0], atomicNumber: 8, occupancy: occupancy), CrystalAtom(position: [0, 6.9, 0], atomicNumber: 8, occupancy: occupancy)])
            return CrystalLayout(scene: scene, appearance: CrystalAppearance(style: .spaceFilling)).balls[0].radius / 1.11
        }
        XCTAssertEqual(scale(0.5), 2.35 / 2.22, accuracy: 1e-9)
        XCTAssertEqual(scale(0.8), 0.9 / 1.32, accuracy: 1e-9)
    }

    /// Two sites a hair apart on a cell face are one full ball on both faces; two written as full share it; a trace is named.
    func testSharedPlacesOnTheCellsFaces() {
        let sites = [CrystalSite(fractional: [0, 0.5, 0.5], atomicNumber: 13, occupancy: 0.5), CrystalSite(fractional: [1.0004, 0.5, -0.5], atomicNumber: 12, occupancy: 0.5)]
        let balls = Self.layout(.unitCell(cell: Self.cubic(4), sites: sites, bonds: []), .ballAndStick).balls
        XCTAssertEqual(balls.map(\.words), ["Mg 50 %, Al 50 %", "Mg 50 %, Al 50 %"])
        let full = CrystalScene(atoms: [CrystalAtom(position: .zero, atomicNumber: 13), CrystalAtom(position: .zero, atomicNumber: 12)])
        XCTAssertEqual(CrystalLayout(scene: full).balls.map(\.shares.count), [2])
        let doped = CrystalScene(atoms: [CrystalAtom(position: .zero, atomicNumber: 14, occupancy: 0.998), CrystalAtom(position: .zero, atomicNumber: 5, occupancy: 0.002)])
        XCTAssertEqual(CrystalLayout(scene: doped).balls[0].words, "Si >99 %, B <1 %")
    }

    func testDamagedSitesDoNotCrash() {
        for damaged in [Double.nan, .infinity, 1e300] {
            let sites = [CrystalSite(fractional: [damaged, 0, 0], atomicNumber: 14), CrystalSite(fractional: .zero, atomicNumber: 8)]
            XCTAssertFalse(CrystalCoordination.hasPolyhedra(cell: Self.cubic(4), sites: sites, bonds: [CrystalBondInput(from: 0, to: 1)]))
            XCTAssertEqual(CrystalCoordination.unitCell(cell: Self.cubic(4), sites: sites, bonds: []), CrystalCoordination(.empty))
        }
    }

    /// A lattice typed in nm where Å belong makes every atom a neighbour of every other: no polyhedron, and no wait.
    func testACellInTheWrongUnitHasNoPolyhedra() {
        let sites = [CrystalSite(fractional: .zero, atomicNumber: 38), CrystalSite(fractional: [0.5, 0.5, 0.5], atomicNumber: 22)]
            + [[0.5, 0.5, 0], [0.5, 0, 0.5], [0, 0.5, 0.5]].map { CrystalSite(fractional: $0, atomicNumber: 8) }
        let bonds = Self.bonds(sites, cell: Self.cubic(0.3905), (22, 8), cutoff: 1.6)
        XCTAssertGreaterThan(bonds.count, 200)
        XCTAssertFalse(CrystalCoordination.hasPolyhedra(cell: Self.cubic(0.3905), sites: sites, bonds: bonds))
    }

    /// Cobaltite, CoAsS (as ullmannite, P2_13, a = 5.58 Å): As has S beside it and is still a corner around Co.
    func testCobaltiteKeepsItsOctahedra() {
        func fourfold(_ x: Double, _ z: Int) -> [CrystalSite] {
            [[x, x, x], [0.5 - x, -x, 0.5 + x], [-x, 0.5 + x, 0.5 - x], [0.5 + x, 0.5 - x, -x]].map { CrystalSite(fractional: $0, atomicNumber: z) }
        }
        let sites = fourfold(0, 27) + fourfold(0.385, 33) + fourfold(0.615, 16)
        let bonds = [(27, 33), (27, 16), (33, 16)].flatMap { Self.bonds(sites, cell: Self.cubic(5.58), $0, cutoff: 2.6) }
        let c = CrystalCoordination.unitCell(cell: Self.cubic(5.58), sites: sites, bonds: bonds)
        XCTAssertFalse(c.polyhedra.isEmpty)
        for p in c.polyhedra {
            XCTAssertEqual(c.completed.atoms[p.centre].atomicNumber, 27)
            XCTAssertEqual(p.corners.map { c.completed.atoms[$0].atomicNumber }.sorted(), [16, 16, 16, 33, 33, 33])
            XCTAssertEqual(p.faces.count, 8)
        }
    }

    /// Cubic zirconia with each oxygen written as four positions around it (32f, x = 0.28): Zr sits in a cube of eight, not in a body of
    /// 32 corners, and the plain cell keeps every position.
    func testASplitOxygenIsOneCorner() {
        let faces: [SIMD3<Double>] = [.zero, [0.5, 0.5, 0], [0.5, 0, 0.5], [0, 0.5, 0.5]]
        let signs: [SIMD3<Double>] = [-1.0, 1.0].flatMap { x in [-1.0, 1.0].flatMap { y in [-1.0, 1.0].map { z in SIMD3(x, y, z) } } }
        let sites = faces.map { CrystalSite(fractional: $0, atomicNumber: 40) }
            + faces.flatMap { f in signs.map { CrystalSite(fractional: f + $0 * 0.28, atomicNumber: 8, occupancy: 0.24) } }
        let cell = Self.cubic(5.14), bonds = Self.bonds(sites, cell: cell, (40, 8), cutoff: 2.75)
        XCTAssertEqual(bonds.count, 4 * 32)
        let c = CrystalCoordination.unitCell(cell: cell, sites: sites, bonds: bonds)
        XCTAssertTrue(CrystalCoordination.hasPolyhedra(cell: cell, sites: sites, bonds: bonds))
        XCTAssertEqual(c.scene.atoms.count { $0.atomicNumber == 8 }, 32)
        for p in c.polyhedra {
            XCTAssertEqual(p.corners.count, 8)
            XCTAssertEqual(p.faces.map(\.count), [4, 4, 4, 4, 4, 4])
            for corner in p.corners {
                let d = simd_length(c.completed.atoms[corner].position - c.completed.atoms[p.centre].position)
                XCTAssertEqual(d, 5.14 * 3.0.squareRoot() / 4, accuracy: 1e-6)
            }
        }
        XCTAssertEqual(Set(Self.layout(c, .polyhedra).balls.map(\.words)), ["Zr · Zirconium", "O 96 %, vacant 4 %"])
    }

    /// Titanium spread over eight positions around the middle (BaTiO3) is one octahedron, not eight in one place.
    func testASplitCentreIsOnePolyhedron() {
        let signs: [SIMD3<Double>] = [-1.0, 1.0].flatMap { x in [-1.0, 1.0].flatMap { y in [-1.0, 1.0].map { z in SIMD3(x, y, z) } } }
        let sites = signs.map { CrystalSite(fractional: [0.5, 0.5, 0.5] + $0 * 0.02, atomicNumber: 22, occupancy: 0.125) }
            + [[0.5, 0.5, 0], [0.5, 0, 0.5], [0, 0.5, 0.5]].map { CrystalSite(fractional: $0, atomicNumber: 8) }
        let c = CrystalCoordination.unitCell(cell: Self.cubic(4), sites: sites, bonds: Self.bonds(sites, cell: Self.cubic(4), (22, 8), cutoff: 2.4))
        XCTAssertEqual(c.polyhedra.count, 1)
        XCTAssertEqual(c.polyhedra.first?.corners.count, 6)
    }

    /// Hexagonal zinc: the closest neighbours lie across the cell's faces, where the cell draws nothing.
    func testBallsTouchTheirNeighboursInTheNextCell() {
        let a = 2.665, cell = simd_double3x3(columns: ([a, 0, 0], [-a / 2, a * 3.0.squareRoot() / 2, 0], [0, 0, 4.947]))
        let sites = [CrystalSite(fractional: [1.0 / 3, 2.0 / 3, 0.25], atomicNumber: 30), CrystalSite(fractional: [2.0 / 3, 1.0 / 3, 0.75], atomicNumber: 30)]
        for repeats in [SIMD3<Int>.one, [2, 2, 2]] {
            let c = CrystalCoordination.unitCell(cell: cell, sites: sites, bonds: [], repeats: repeats)
            XCTAssertEqual(Self.layout(c, .spaceFilling).balls[0].radius, a / 2, accuracy: 1e-9)
        }
    }

    /// Copper with every second atom missing at random: neighbours at the full distance are neighbours.
    func testAHalfFilledMetalStillTouches() {
        let sites = [[0, 0, 0], [0.5, 0.5, 0], [0.5, 0, 0.5], [0, 0.5, 0.5]].map { CrystalSite(fractional: $0, atomicNumber: 29, occupancy: 0.5) }
        let c = CrystalCoordination.unitCell(cell: Self.cubic(3.615), sites: sites, bonds: [])
        XCTAssertEqual(Self.layout(c, .spaceFilling).balls[0].radius, 3.615 / 8.0.squareRoot(), accuracy: 1e-9)
    }

    /// Three thirds written with two decimals leave no vacancy, and an empty site is called one.
    func testThirdsAreAFullSite() {
        let third = CrystalScene(atoms: [25, 27, 28].map { CrystalAtom(position: .zero, atomicNumber: $0, occupancy: 0.33) })
        XCTAssertEqual(CrystalLayout(scene: third).balls[0].words, "Mn 33 %, Co 33 %, Ni 33 %")
        XCTAssertEqual(CrystalLayout(scene: CrystalScene(atoms: [CrystalAtom(position: .zero, atomicNumber: 8, occupancy: 0)])).balls[0].words, "vacant")
    }

    /// A point inside a face is left out of its ring, which would else fold back.
    func testAPointInsideAFaceIsNoCorner() {
        let cube: [SIMD3<Double>] = [-1.0, 1.0].flatMap { x in [-1.0, 1.0].flatMap { y in [-1.0, 1.0].map { z in SIMD3(x, y, z) } } }
        XCTAssertEqual(CrystalCoordination.hull(cube + [[0.3, 0.2, 1]]).map(\.count), [4, 4, 4, 4, 4, 4])
    }

    /// Hydroxyapatite's OH points up or down at random, so its hydrogens are two half ones side by side: no corner around Ca.
    func testAHalfHydrogenIsNoCorner() {
        let calcium: [Int] = [20], oxygen: [Int] = [8], hydrogen: [Int] = [1, 1]
        func n(_ place: Int) -> CrystalCoordination.Neighbour { .init(place: place, shift: .zero) }
        let shells = CrystalCoordination.withoutCationPairs([[n(1), n(2)], [n(0), n(2)], [n(0), n(1)]], elements: [calcium, oxygen, hydrogen])
        XCTAssertEqual(shells, [[n(1)], [n(0), n(2)], [n(1)]])
    }

    /// Every hull is closed, or there is none: points on top of each other, as damaged files have them, give no torn solid.
    func testAHullIsClosedOrEmpty() {
        let cube: [SIMD3<Double>] = [-1.0, 1.0].flatMap { x in [-1.0, 1.0].flatMap { y in [-1.0, 1.0].map { z in SIMD3(x, y, z) } } }
        var random = SystemRandomNumberGenerator()
        for _ in 0..<200 {
            let points = (cube + cube).map { $0 + SIMD3<Double>.random(in: -0.05...0.05, using: &random) }
            let faces = CrystalCoordination.hull(points)
            for face in faces { for i in face.indices {
                let a = face[i], b = face[(i + 1) % face.count]
                XCTAssertEqual(faces.count { f in f.indices.contains { f[$0] == b && f[($0 + 1) % f.count] == a } }, 1)
            }}
        }
    }

    /// Bonded atoms that are both half there are two atoms: N and O of a disordered nitrate, two carbons of a disordered ring. The halves
    /// of one oxygen, or a bromine and an iodine a hair apart, are one.
    func testBondedHalfAtomsStayTwo() {
        func moved(_ a: Int, _ b: Int, apart d: Double) -> Bool {
            let sites = [CrystalSite(fractional: [0.5, 0.5, 0.5], atomicNumber: a, occupancy: 0.5),
                         CrystalSite(fractional: [0.5 + d / 10, 0.5, 0.5], atomicNumber: b, occupancy: 0.5)]
            let out = CrystalCoordination.averaged(sites, cell: Self.cubic(10))
            XCTAssertTrue(out == sites || simd_length(out[0].fractional - out[1].fractional) < 1e-9)
            return out != sites
        }
        XCTAssertFalse(moved(7, 8, apart: 1.25), "nitrate")
        XCTAssertFalse(moved(6, 6, apart: 1.34), "a double bond")
        XCTAssertFalse(moved(7, 7, apart: 1.10), "nitrogen")
        XCTAssertFalse(moved(8, 1, apart: 0.6), "hydroxide")
        XCTAssertFalse(moved(3, 8, apart: 0.5), "a cation and an anion")
        XCTAssertTrue(moved(8, 8, apart: 1.3), "one oxygen")
        XCTAssertTrue(moved(6, 6, apart: 0.6), "one carbon")
        XCTAssertTrue(moved(35, 53, apart: 0.2), "a mixed halide")
    }

    /// Pyrite, FeS2 (Pa-3, a = 5.418 Å, x = 0.385): the S-S pairs run between the octahedra, and each has its stick, also where an end is
    /// a corner outside the cell.
    func testPyriteKeepsItsSulphurPairs() {
        let x = 0.385, a = 5.418
        let iron: [SIMD3<Double>] = [.zero, [0.5, 0.5, 0], [0.5, 0, 0.5], [0, 0.5, 0.5]]
        let half: [SIMD3<Double>] = [[x, x, x], [0.5 - x, -x, 0.5 + x], [-x, 0.5 + x, 0.5 - x], [0.5 + x, 0.5 - x, -x]]
        let sulphur = half + half.map { SIMD3<Double>.zero - $0 }
        let sites = iron.map { CrystalSite(fractional: $0, atomicNumber: 26) } + sulphur.map { CrystalSite(fractional: $0, atomicNumber: 16) }
        let bonds = [(26, 16), (16, 16)].flatMap { Self.bonds(sites, cell: Self.cubic(a), $0, cutoff: 2.5) }
        let c = CrystalCoordination.unitCell(cell: Self.cubic(a), sites: sites, bonds: bonds)
        XCTAssertEqual(Set(c.polyhedra.map(\.corners.count)), [6])
        let atoms = c.completed.atoms, lines = Set(c.completed.bonds)
        var pairs = 0
        for i in atoms.indices where atoms[i].atomicNumber == 16 {
            for j in atoms.indices where j > i && atoms[j].atomicNumber == 16 && simd_length(atoms[i].position - atoms[j].position) < 2.5 {
                pairs += 1
                XCTAssertTrue(lines.contains(CrystalBond(i, j)))
            }
        }
        XCTAssertGreaterThan(pairs, 4)
    }

    /// An uneven hexagonal prism is still a closed solid.
    func testAnUnevenPrismIsASolid() {
        let prism: [SIMD3<Double>] = (0..<6).flatMap { k -> [SIMD3<Double>] in
            let angle = Double(k) * .pi / 3
            return [[cos(angle), sin(angle), -0.6], [cos(angle), sin(angle), 0.6]]
        }
        var random = SystemRandomNumberGenerator()
        for _ in 0..<500 {
            XCTAssertFalse(CrystalCoordination.hull(prism.map { $0 + SIMD3<Double>.random(in: -0.03...0.03, using: &random) }).isEmpty)
        }
    }

    /// In a block of opaque octahedra no hidden atom is named: walking from a labelled ball towards the viewer meets no solid, and a point
    /// on a face names the magnesium inside.
    func testOpaqueSolidsHideWhatIsBehindThem() {
        let sites = Self.fcc.map { CrystalSite(fractional: $0, atomicNumber: 12) } + Self.fcc.map { CrystalSite(fractional: $0 + [0.5, 0.5, 0.5], atomicNumber: 8) }
        let cell = Self.cubic(4.212)
        let block = CrystalCoordination.unitCell(cell: cell, sites: sites, bonds: Self.bonds(sites, cell: cell, (12, 8), cutoff: 2.3), repeats: [3, 3, 3])
        let turned = CrystalTurn.turned(matrix_identity_double3x3, by: CrystalTurn.rotation(angle: 0.4, axis: [1, 0, 0]) * CrystalTurn.rotation(angle: 0.3, axis: [0, 1, 0]))
        for perspective in [false, true] {
            let layout = Self.layout(block, .polyhedra, perspective: perspective)
            let view = CrystalViewpoint(layout, orientation: turned, size: Self.pane)
            // An octahedron of the block: |x| + |y| + |z| below the bond length.
            let centres = layout.polyhedra.map { layout.scene.atoms[$0.centre].position }
            func isInside(_ p: SIMD3<Double>) -> Bool { centres.contains { let d = p - $0; return abs(d.x) + abs(d.y) + abs(d.z) < 2.106 - 1e-6 } }
            let back = view.rotation.transpose
            let labels = view.labelledBalls()
            XCTAssertGreaterThan(labels.count, 10)
            for label in labels {
                let ball = layout.balls[label.index], own = view.rotation * (ball.position - layout.centre)
                let away = view.distance.map { simd_normalize(SIMD3(0, 0, $0) - own) } ?? SIMD3(0, 0, 1)
                for step in 0..<200 {
                    let p = ball.position + back * away * (ball.radius + 0.02 + Double(step) * 0.15)
                    XCTAssertFalse(isInside(p), "ball \(label.index) is behind a face")
                }
            }
            // The middle of a face that looks at the viewer, on the octahedron nearest to them.
            let front = centres.max { view.project($0).depth < view.project($1).depth }!
            let normal = [-1.0, 1.0].flatMap { x in [-1.0, 1.0].flatMap { y in [-1.0, 1.0].map { SIMD3(x, y, $0) } } }
                .max { view.project(front + $0).depth < view.project(front + $1).depth }!
            let point = view.project(front + normal * 2.106 / 3).point
            for found in [view.ball(at: point), view.ball(touchedAt: point)] {
                XCTAssertEqual(found.map { layout.balls[$0].position }, front)
            }
            XCTAssertNil(view.ball(at: CGPoint(x: 1, y: 1)))
        }
    }

    /// Finding shared places does not compare every site with every other: 8 000 sites, a third of them on cell faces, in well under a second.
    func testPlacesOfALargeCell() {
        let n = 20
        var sites: [CrystalSite] = []
        for x in 0..<n { for y in 0..<n { for z in 0..<n { sites.append(CrystalSite(fractional: SIMD3(Double(x), Double(y), Double(z)) / Double(n), atomicNumber: 13)) } } }
        sites.append(CrystalSite(fractional: [0.9995, 0.0003, 0.5], atomicNumber: 12))
        let start = ContinuousClock.now
        let places = CrystalCoordination.Places(cell: Self.cubic(50), sites: sites)
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(2))
        XCTAssertEqual(places.members.count, 8000)
        XCTAssertEqual(places.members[places.of[8000]], [10, 8000])
        XCTAssertEqual(places.offset[8000], [1, 0, 0])
    }
}
