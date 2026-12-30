// Snapshots of the orientation figures: pole figures with a probe, an inverse pole figure of single orientations, figures linked to a map, five
// colour keys and the misorientation chart; on the iPad the pole figures at the largest text size too. They compare only on CI's macos-26 leg
// (SNAPSHOTS=1), as the shared views' do; the iPad's are drawn in its Simulator and looked at. The data are the synthetic textures of `Reference`.

import DiffractoOrientation
import ShellMetal
@testable import ShellOrientation
import ShellSnapshotTesting
import SwiftUI
import XCTest

nonisolated final class OrientationSnapshotTests: XCTestCase {
    @MainActor private func check(_ view: some View, _ name: String, _ size: CGSize, file: StaticString = #filePath, line: UInt = #line) {
        for appearance in SnapshotAppearance.allCases {
            let result = Snapshot.verify(view.padding(20), named: name, size: size, appearance: appearance, testFile: file)
            if let failure = result.failure { XCTFail(failure, file: file, line: line) }
        }
    }

    @MainActor private func panel(_ figure: OrientationFigure, top: Double, probe: SIMD2<Double>? = nil, radius: Double? = nil, marks: [SIMD2<Double>] = [])
        -> OrientationFigurePanel {
        let made = figure.drawn(lut: Colormaps.lutRGBA(.inferno, count: 256), top: top, contours: true)
        return OrientationFigurePanel(figure: figure, top: top, colormap: .inferno, showsContours: true, probe: .constant(probe),
                                      radius: radius.map { .constant($0) }, marks: marks, drawing: SphereDrawing(raster: made.raster, lines: made.lines, points: figure.points))
    }

    @MainActor private func skipUnlessCompared() throws {
        try XCTSkipUnless(Snapshot.isEnabled, "snapshots are compared only where SNAPSHOTS=1 is set (CI's macos-26 leg)")
    }

    @MainActor func testPoleFigures() throws {
        try skipUnlessCompared()
        let texture = try Reference.load().textures[0]
        let figures = try [[1, 0, 0], [1, 1, 1]].map { try OrientationFigure.pole(texture.orientations, family: $0, lattice: texture.cell) }
            + [try OrientationFigure.inversePole(texture.orientations, direction: SIMD3(0, 0, 1), name: "Z", content: .points)]
        let top = OrientationFigure.sharedPeak(figures)
        let view = VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 28) {
                panel(figures[0], top: top, probe: SIMD2(0.35, 0.2))
                panel(figures[1], top: top)
                panel(figures[2], top: top)
            }
            DensityBar(top: top, colormap: .inferno)
        }
        check(view, "pole-figures", CGSize(width: 1000, height: 460))
        // The Mac draws text at one size whatever this says.
        #if os(iOS)
        check(view.dynamicTypeSize(.accessibility3), "pole-figures-large-text", CGSize(width: 1000, height: 560))
        #endif
    }

    /// Linked to a map whose X runs down: a wide circle at the rim that comes in on the other side, a small one with its handle beside it, one
    /// folded back into the sector; the poles of one map point on each.
    @MainActor func testLinkedFigures() throws {
        try skipUnlessCompared()
        let texture = try Reference.load().textures[0], axes = SampleAxes(x: .down)
        let figures = [try OrientationFigure.pole(texture.orientations, family: [1, 0, 0], lattice: texture.cell, axes: axes),
                       try OrientationFigure.pole(texture.orientations, family: [1, 1, 1], lattice: texture.cell, content: .points, axes: axes),
                       try OrientationFigure.inversePole(texture.orientations, direction: SIMD3(0, 0, 1), name: "Z")]
        let probes = [(SIMD2(0.85, 0.2), 20.0), (SIMD2(-0.3, 0.3), 4), (SIMD2(0.2, 0.03), 8)], top = OrientationFigure.sharedPeak(figures)
        let view = HStack(alignment: .top, spacing: 28) {
            ForEach(0..<3, id: \.self) { n in
                self.panel(figures[n], top: top, probe: probes[n].0, radius: probes[n].1, marks: figures[n].poles(ofMapPoint: 0).compactMap(figures[n].place(of:)))
            }
        }
        check(view, "linked-figures", CGSize(width: 1000, height: 420))
    }

    @MainActor func testKeys() throws {
        try skipUnlessCompared()
        let view = HStack(alignment: .top, spacing: 28) {
            ForEach(["m-3m", "6/mmm", "2/m", "-1"], id: \.self) { name in
                let key = OrientationKey(PointGroup.named(name)!)
                OrientationKeyView(key, title: "Along Z", selected: SIMD3(1, 0.4, 2), drawing: SphereDrawing(raster: key.raster(side: 640)))
            }
        }
        check(view, "keys", CGSize(width: 1000, height: 320))
        // On a plate too narrow for names beside the key they stand in a list under it.
        let small = OrientationKey(PointGroup.named("m-3")!)
        check(OrientationKeyView(small, title: nil, selected: nil, drawing: SphereDrawing(raster: small.raster(side: 640))), "key-small",
              CGSize(width: 116, height: 300))
    }

    /// The small key of every crystal class, as high as the strip under a map leaves it, and the picked point on it, below at a corner of the key,
    /// where nothing may cut its mark.
    @MainActor func testSmallKeys() throws {
        try skipUnlessCompared()
        let view = VStack(alignment: .leading, spacing: 20) {
            ForEach([88.0, 70], id: \.self) { height in
                HStack(alignment: .top, spacing: 12) {
                    ForEach(["m-3m", "m-3", "6/mmm", "6/m", "-3m", "-3", "4/mmm", "4/m", "mmm", "2/m", "-1"], id: \.self) { name in
                        let key = OrientationKey(PointGroup.named(name)!)
                        SmallOrientationKey(key, height: height, selected: height > 80 ? SIMD3(1, 0.4, 2) : SIMD3(0, 0, 1), image: SphereDrawing.image(key.raster(side: 640)))
                    }
                }
            }
        }
        check(view, "small-keys", CGSize(width: 1400, height: 240))
    }

    @MainActor func testMisorientations() throws {
        try skipUnlessCompared()
        // Bell-shaped by adding even numbers: a peak at 42 and a shoulder of small angles.
        var directions = Directions()
        let random = (0..<4000).map { _ in 42 + 10 * (directions.next()!.z + directions.next()!.z) }
        let measured = random.prefix(2500).map { $0 } + (0..<900).map { _ in 2 + 6 * abs(directions.next()!.z) }
        check(MisorientationChart(MisorientationHistogram(angles: measured, lowest: 2, random: random)), "misorientations", CGSize(width: 620, height: 400))
        check(MisorientationChart(MisorientationHistogram(angles: [])), "misorientations-empty", CGSize(width: 620, height: 300))
    }
}
