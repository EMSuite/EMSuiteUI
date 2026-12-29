import CoreGraphics
import Foundation
import Metal
import simd
import XCTest
@testable import ShellCrystal

/// The styles as RealityKit draws them, on a machine with a Metal device. Each picture also goes to the folder of new snapshots
/// (SNAPSHOT_ARTIFACTS), so CI shows it on the pull request; nothing is compared with a reference, because GPUs differ.
nonisolated final class CrystalStyledRenderTests: XCTestCase {
    private static let pixels = 512

    /// SrTiO3, a = 3.905 Å: Sr on the corners, Ti in the middle, O on the faces; bonds Ti-O and Sr-O.
    private static let titanate: CrystalCoordination = {
        let sites = [CrystalSite(fractional: [0, 0, 0], atomicNumber: 38), CrystalSite(fractional: [0.5, 0.5, 0.5], atomicNumber: 22),
                     CrystalSite(fractional: [0.5, 0.5, 0], atomicNumber: 8), CrystalSite(fractional: [0.5, 0, 0.5], atomicNumber: 8),
                     CrystalSite(fractional: [0, 0.5, 0.5], atomicNumber: 8)]
        var bonds: [CrystalBondInput] = []
        for (o, axis) in [(2, SIMD3(0, 0, 1)), (3, SIMD3(0, 1, 0)), (4, SIMD3(1, 0, 0))] {
            bonds.append(CrystalBondInput(from: 1, to: o, image: .zero))
            bonds.append(CrystalBondInput(from: 1, to: o, image: axis))
        }
        return .unitCell(cell: simd_double3x3(diagonal: [3.905, 3.905, 3.905]), sites: sites, bonds: bonds, repeats: [2, 2, 2])
    }()

    /// The view shows and says what the reader chose; a view given a plain scene stays as it was.
    @MainActor func testTheViewFollowsTheAppearance() {
        func view(_ appearance: CrystalAppearance) -> CrystalView {
            CrystalView(Self.titanate, appearance: appearance, orientation: Self.tilted, accessibilityLabel: "")
        }
        let plain = CrystalView(Self.titanate.scene, orientation: Self.tilted, accessibilityLabel: "")
        XCTAssertNil(plain.appearance)
        XCTAssertEqual(view(CrystalAppearance()).scene, plain.scene)
        XCTAssertEqual(view(CrystalAppearance()).spokenValue, plain.spokenValue, "the usual style and lens need no words")
        // The octahedra on the cell's faces are completed with oxygens outside it.
        let polyhedra = view(CrystalAppearance(style: .polyhedra, perspective: true))
        XCTAssertEqual(polyhedra.scene, Self.titanate.completed)
        XCTAssertTrue(polyhedra.spokenValue.contains(" polyhedra, "), polyhedra.spokenValue)
        XCTAssertTrue(polyhedra.spokenValue.hasSuffix(", perspective"), polyhedra.spokenValue)
    }

    private static let tilted = CrystalTurn.lookingDown([1, 0.32, 0.24], up: [0, 0, 1])

    @MainActor private func picture(_ coordination: CrystalCoordination, _ appearance: CrystalAppearance, orientation: simd_double3x3 = tilted,
                                    showsUnitCell: Bool = true, named name: String) async throws -> CGImage {
        try XCTSkipUnless(MTLCreateSystemDefaultDevice() != nil, "no Metal device on this machine")
        let drawn = await CrystalPicture.image(coordination, appearance: appearance, orientation: orientation, showsUnitCell: showsUnitCell,
                                               width: Self.pixels, height: Self.pixels)
        let image = try XCTUnwrap(drawn, "RealityKit drew nothing")
        if let folder = ProcessInfo.processInfo.environment["SNAPSHOT_ARTIFACTS"], !folder.isEmpty {
            let group = URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent("CrystalStyledRenderTests", isDirectory: true)
            try? FileManager.default.createDirectory(at: group, withIntermediateDirectories: true)
            CrystalRenderTests.write(image, to: group.appendingPathComponent(name + ".png").path)
        }
        return image
    }

    /// The mean colour of a square of `side` pixels around a point of the picture (origin top left), 0 to 255.
    private static func mean(_ pixels: [SIMD3<Double>], at point: CGPoint, side: Int = 9) -> SIMD3<Double> {
        var sum = SIMD3<Double>.zero, count = 0.0
        for y in (Int(point.y) - side / 2)...(Int(point.y) + side / 2) { for x in (Int(point.x) - side / 2)...(Int(point.x) + side / 2)
            where (0..<Self.pixels).contains(x) && (0..<Self.pixels).contains(y) {
            sum += pixels[y * Self.pixels + x]; count += 1
        }}
        return sum / max(count, 1)
    }

    private static func brightness(_ c: SIMD3<Double>) -> Double { simd_dot(c, [0.2126, 0.7152, 0.0722]) }

    /// Every style through both lenses covers part of the pane, neither black nor burnt out.
    @MainActor func testEveryStyleIsDrawn() async throws {
        for style in CrystalStyle.allCases {
            for perspective in [false, true] {
                let name = "titanate-\(style.rawValue)" + (perspective ? "-perspective" : "")
                let image = try await picture(Self.titanate, CrystalAppearance(style: style, perspective: perspective), named: name)
                let pixels = CrystalRenderTests.rgb(image), stage = pixels[0]
                let covered = pixels.filter { simd_length($0 - stage) > 24 }
                XCTAssertGreaterThan(Double(covered.count) / Double(pixels.count), 0.08, "\(name): the crystal covers part of the pane")
                let burnt = covered.filter { $0.min() > 250 }
                XCTAssertLessThan(Double(burnt.count) / Double(covered.count), 0.05, "\(name): highlights stay small")
                let mean = covered.map(Self.brightness).reduce(0, +) / Double(covered.count)
                XCTAssertGreaterThan(mean, 45, "\(name): the light reaches the crystal")
                XCTAssertLessThan(mean, 215, "\(name): the light does not bleach it")
            }
        }
    }

    /// The picture agrees with the numbers the pointer uses, and the front ball is brighter than the back one: each of two silicon atoms side by
    /// side, 12 Å apart in depth, shows silicon's colour at its projected point.
    @MainActor func testTheFrontBallIsBrighterThanTheBackOne() async throws {
        let scene = CrystalScene(atoms: [CrystalAtom(position: [-4, 0, 6], atomicNumber: 14), CrystalAtom(position: [4, 0, -6], atomicNumber: 14)])
        let coordination = CrystalCoordination(scene)
        let orientation = CrystalTurn.lookingDown([0, 0, 1], up: [0, 1, 0])
        for perspective in [false, true] {
            let appearance = CrystalAppearance(style: .spaceFilling, perspective: perspective)
            let image = try await picture(coordination, appearance, orientation: orientation, named: "depth" + (perspective ? "-perspective" : ""))
            let pixels = CrystalRenderTests.rgb(image)
            let size = CGSize(width: Self.pixels, height: Self.pixels)
            let viewpoint = CrystalViewpoint(CrystalLayout(coordination, appearance: appearance), orientation: orientation, size: size)
            let seen = scene.atoms.map { viewpoint.project($0.position) }
            let front = seen[0].depth > seen[1].depth ? 0 : 1
            let bright = Self.brightness(Self.mean(pixels, at: seen[front].point)), dim = Self.brightness(Self.mean(pixels, at: seen[1 - front].point))
            XCTAssertGreaterThan(dim, Self.brightness(pixels[0]) + 15, "a ball is where the numbers say")
            XCTAssertGreaterThan(bright, dim * 1.15, "depth dims the far ball")
        }
    }

    /// The light comes from the upper left and leaves no side black. Which way round the surroundings lie, the lamp hides here: that is read off the picture.
    @MainActor func testTheLightComesFromTheUpperLeft() async throws {
        let one = CrystalCoordination(CrystalScene(atoms: [CrystalAtom(position: .zero, atomicNumber: 14)]))
        let image = try await picture(one, CrystalAppearance(style: .spaceFilling), orientation: matrix_identity_double3x3, named: "one-ball")
        let pixels = CrystalRenderTests.rgb(image), middle = Double(Self.pixels) / 2, off = middle * 0.55
        func at(_ x: Double, _ y: Double) -> Double { Self.brightness(Self.mean(pixels, at: CGPoint(x: middle + x * off, y: middle + y * off))) }
        XCTAssertGreaterThan(at(-1, -1), at(1, 1) * 1.1, "upper left against lower right")
        XCTAssertGreaterThan(at(0, -1), at(0, 1) * 1.1, "above against below")
        XCTAssertGreaterThan(at(1, 1), Self.brightness(pixels[0]) + 15, "no side is black")
    }

    /// A shared site shows its elements side by side, and a wide picture keeps the crystal whole.
    @MainActor func testAWidePictureAndASharedSite() async throws {
        let scene = CrystalScene(atoms: [CrystalAtom(position: .zero, atomicNumber: 13, occupancy: 0.5), CrystalAtom(position: .zero, atomicNumber: 29, occupancy: 0.3)])
        _ = try await picture(CrystalCoordination(scene), CrystalAppearance(), orientation: matrix_identity_double3x3, named: "shared-site")
        let wide = await CrystalPicture.image(Self.titanate, appearance: CrystalAppearance(style: .polyhedra), orientation: Self.tilted, width: 600, height: 300)
        let image = try XCTUnwrap(wide)
        XCTAssertEqual(image.width, 600)
        XCTAssertEqual(image.height, 300)
        // The stage as this picture shows it: its corner, which no crystal reaches.
        let pixels = CrystalRenderTests.rgb(image), stage = pixels[0]
        for x in 0..<600 { for y in [0, 299] { XCTAssertLessThan(simd_length(pixels[y * 600 + x] - stage), 12, "nothing is cut off") } }
    }
}
