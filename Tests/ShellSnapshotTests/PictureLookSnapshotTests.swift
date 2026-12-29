// Snapshots of what the apps draw over a picture (`PictureLook`), on the three pictures that are hard to read on: a dark pattern with a few
// bright disks, a strain map that is nearly white, and a grey lattice image. They compare only on CI's macos-26 leg (SNAPSHOTS=1), as the
// shared views' do.

import CoreGraphics
import Foundation
import ShellControls
import ShellMetal
import ShellSnapshotTesting
import SwiftUI
import XCTest

nonisolated final class PictureLookSnapshotTests: XCTestCase {

    private enum Ground: String, CaseIterable {
        case pattern = "dark-pattern", strain = "white-map", lattice = "gray-lattice"

        /// Red, green and blue (0...1) of the picture at `x`, `y`, in points from its centre.
        func color(_ x: Double, _ y: Double) -> SIMD3<Double> {
            switch self {
            case .pattern:
                // Disks of 14 points on a 48-point square lattice, fainter outwards.
                let (i, j) = ((x / 48).rounded(), (y / 48).rounded())
                let inside = hypot(x - i * 48, y - j * 48) < 14
                return SIMD3(repeating: inside ? min(1.3 * exp(-(i * i + j * j) / 14), 1) : 0.03)
            case .strain:
                // RdBu near its white middle, bluer to the left and redder to the right.
                let v = x / 420
                return v < 0 ? SIMD3(1 + 1.6 * v, 1 + 0.9 * v, 1) : SIMD3(1, 1 - 1.4 * v, 1 - 1.8 * v)
            case .lattice:
                return SIMD3(repeating: 0.5 + 0.22 * cos(2 * .pi * x / 11) + 0.22 * cos(2 * .pi * (x / 2 + y * 0.866) / 11))
            }
        }

        func image(width: Int, height: Int) throws -> CGImage {
            var bytes = [UInt8](repeating: 255, count: width * height * 4)
            for y in 0 ..< height {
                for x in 0 ..< width {
                    let rgb = color(Double(x) - Double(width) / 2, Double(y) - Double(height) / 2)
                    for channel in 0 ..< 3 { bytes[(y * width + x) * 4 + channel] = UInt8(min(max(rgb[channel], 0), 1) * 255) }
                }
            }
            let provider = try XCTUnwrap(CGDataProvider(data: Data(bytes) as CFData))
            return try XCTUnwrap(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                         provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        }
    }

    private static let size = CGSize(width: 520, height: 340)

    /// Everything of the look at once: a name, the zoom badge, a key, the scale bar, a colour bar, every mark and both kinds of label.
    @MainActor private static func picture(_ ground: Ground) throws -> some View {
        let image = try ground.image(width: Int(size.width), height: Int(size.height))
        return Image(decorative: image, scale: 1)
            .overlay {
                Canvas { context, size in
                    let centre = CGPoint(x: size.width / 2, y: size.height / 2)
                    func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> Path {
                        Path(ellipseIn: CGRect(x: centre.x + x - radius, y: centre.y + y - radius, width: 2 * radius, height: 2 * radius))
                    }
                    func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: centre.x + x, y: centre.y + y) }
                    context.stroke(circle(0, 0, 80), with: .color(MarkInk.guide.color), lineWidth: 1)
                    context.strokeOnPicture(circle(0, -48, 16), with: MarkInk.measure.color, width: PictureLook.selectedMarkWidth)
                    context.strokeOnPicture(Path(CGRect(x: centre.x - 132, y: centre.y + 58, width: 70, height: 44)), with: MarkInk.region.color, width: 2)
                    // Spots at the probe's size and at the marks' own; a dot inside its ring where found and predicted lie apart.
                    context.drawSpots(.found, at: [at(48, 0), at(-48, 0), at(0, 48)], radius: 16)
                    context.drawSpots(.found, at: [at(96, 48), at(96, -48)])
                    context.drawSpots(.unexplained, at: [at(48, 48), at(72, 26)])
                    context.drawSpots(.predicted, at: [at(51, -2), at(-96, 0), at(-96, -48), at(96, 0)])
                    context.drawPoint(at: at(0, 0))
                    context.drawPoint(at: at(130, 40), color: .white, reach: 11, width: 2)
                    // A label on its plate, beside its mark.
                    let word = context.resolve(Text("2.35 Å").font(PictureLook.labelFont).foregroundStyle(.white))
                    let box = word.measure(in: size)
                    let plate = CGRect(x: centre.x + 70, y: centre.y - 34, width: box.width + 2 * PictureLook.labelPadding, height: box.height + 2)
                    context.fillLabelPlate(plate)
                    context.draw(word, in: plate.insetBy(dx: PictureLook.labelPadding, dy: 1))
                    // Many small ones, straight on the picture.
                    context.labelsOnPicture { layer in
                        for (text, x, y) in [("200", 48, 0), ("020", 0, -48), ("2\u{0305}00", -48, 0), ("02\u{0305}0", 0, 48)] as [(String, CGFloat, CGFloat)] {
                            layer.draw(Text(text).font(PictureLook.labelFont).foregroundStyle(.white), at: CGPoint(x: centre.x + x, y: centre.y + y + 22))
                        }
                    }
                }
                .pictureMarks()
            }
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Strain ε\(Text("xx").baselineOffset(-3))").pictureLabelPlate()
                    PictureKey("Indexed as") {
                        PictureKeyRow("Al") { PictureSwatch(.blue) }
                        PictureKeyRow("Mg₂Si") { PictureSwatch(.orange) }
                        PictureKeyRow("Found") { SpotMarkSample(.found) }
                        PictureKeyRow("Not explained") { SpotMarkSample(.unexplained) }
                        PictureKeyRow("Predicted") { SpotMarkSample(.predicted) }
                    }
                }
                .padding(8)
            }
            .overlay(alignment: .topTrailing) { PictureZoomBadge(zoom: 2.5).padding(8) }
            .overlay {
                PaneFooter {
                    ScaleBar(unitsPerPoint: ground == .pattern ? 0.071 : 0.31, unitLabel: ground == .pattern ? "nm⁻¹" : "nm")
                } trailing: {
                    switch ground {
                    case .pattern: Colorbar(colormap: .gray, low: 0, high: 87_500, unitLabel: "counts", gamma: 0.5)
                    case .strain: Colorbar(colormap: .rdbu, low: -0.00853, high: 0.0147, unitLabel: "strain", marksZero: true, showsMasked: true)
                    case .lattice: Colorbar(colormap: .viridis, low: 0, high: 1.25e7, unitLabel: "counts")
                    }
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
    }

    /// The pictures, and the rule behind them: a picture is dark ground in both appearances, so what stands on it looks the same in both.
    @MainActor private func check(_ ground: Ground, file: StaticString = #filePath, line: UInt = #line) throws {
        try XCTSkipUnless(Snapshot.isEnabled, "snapshots are compared only where SNAPSHOTS=1 is set (CI's macos-26 leg)")
        let view = try Self.picture(ground)
        for appearance in SnapshotAppearance.allCases {
            let result = Snapshot.verify(view, named: "picture-look-\(ground.rawValue)", size: Self.size, appearance: appearance, testFile: file)
            if let failure = result.failure { XCTFail(failure, file: file, line: line) }
        }
        let light = try XCTUnwrap(Snapshot.render(view, size: Self.size, appearance: .light))
        let dark = try XCTUnwrap(Snapshot.render(view, size: Self.size, appearance: .dark))
        XCTAssertNil(Snapshot.compare(light, dark), "the window's appearance changed something on the picture", file: file, line: line)
    }

    /// What a phase, a second phase and double diffraction predict, from the weakest spot to the strongest, on dark and on a bright disk, with
    /// their key.
    @MainActor func testPredictedSpots() throws {
        try XCTSkipUnless(Snapshot.isEnabled, "snapshots are compared only where SNAPSHOTS=1 is set (CI's macos-26 leg)")
        let rows: [(mark: SpotMark, hollow: Bool, name: String)] = [
            (.predicted, false, "Al"), (.predicted, true, "Al, double diffraction"), (.secondPhase, false, "β″"), (.secondPhase, true, "β″, double diffraction"),
        ]
        let strengths = [0, 0.05, 0.2, 0.5, 1]
        let view = Canvas { context, _ in
            for (row, kind) in rows.enumerated() {
                let points = strengths.indices.map { CGPoint(x: 24 + 32 * CGFloat($0), y: 22 + 32 * CGFloat(row)) }
                for (point, strength) in zip(points, strengths) {
                    context.fill(Path(ellipseIn: CGRect(x: point.x - 10, y: point.y - 10, width: 20, height: 20)), with: .color(white: 0.1 + 0.9 * strength))
                }
                context.drawSpots(kind.mark, at: points, strengths: strengths, hollow: kind.hollow)
            }
        }
        .pictureMarks()
        .overlay(alignment: .trailing) {
            PictureKey {
                ForEach(rows.indices, id: \.self) { row in
                    PictureKeyRow(rows[row].name) { SpotMarkSample(rows[row].mark, hollow: rows[row].hollow) }
                }
            }
            .padding(8)
        }
        .frame(width: 400, height: 140)
        .background(.black)
        for appearance in SnapshotAppearance.allCases {
            let result = Snapshot.verify(view, named: "picture-predicted-spots", size: CGSize(width: 400, height: 140), appearance: appearance)
            if let failure = result.failure { XCTFail(failure) }
        }
    }

    /// The ground beside a white map and a dark pattern with their hairline, and the marks' key as a pane's header shows it.
    @MainActor func testTheStage() throws {
        try XCTSkipUnless(Snapshot.isEnabled, "snapshots are compared only where SNAPSHOTS=1 is set (CI's macos-26 leg)")
        let pictures = try [Ground.pattern, .strain].map { try $0.image(width: 160, height: 120) }
        let key: [(mark: SpotMark, words: String)] = [(.found, "53 of 66 explained"), (.unexplained, "unexplained"), (.predicted, "predicted")]
        let view = VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("Pattern").font(.headline)
                ForEach(key, id: \.mark) { entry in
                    HStack(spacing: 4) { SpotMarkSample(entry.mark); Text(entry.words) }
                }
            }
            HStack(spacing: 12) { ForEach(pictures.indices, id: \.self) { Image(decorative: pictures[$0], scale: 1).pictureEdge() } }
        }
        .padding(12)
        .background(PictureStage())
        for appearance in SnapshotAppearance.allCases {
            let result = Snapshot.verify(view, named: "picture-stage", size: CGSize(width: 420, height: 180), appearance: appearance)
            if let failure = result.failure { XCTFail(failure) }
        }
    }

    @MainActor func testOnADarkPattern() throws { try check(.pattern) }
    @MainActor func testOnAWhiteStrainMap() throws { try check(.strain) }
    @MainActor func testOnAGrayLattice() throws { try check(.lattice) }
}
