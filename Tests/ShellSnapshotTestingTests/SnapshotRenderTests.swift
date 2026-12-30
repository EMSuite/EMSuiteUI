// Views drawn for real, on the Mac and in the iPad Simulator: the same view gives the same picture twice, and a small planted
// change is found. No reference pictures here, so it runs without SNAPSHOTS.

import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import XCTest
@testable import ShellSnapshotTesting

nonisolated final class SnapshotRenderTests: XCTestCase {
    private static let size = CGSize(width: 220, height: 160)

    /// A room's inspector in small: text, a switch, segments and a field, the controls the system draws.
    private struct Sample: View {
        var pixelSize = "0.135"
        var isOn = true
        var segment = 0
        var typed = "200 kV"

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                Text("Pixel size \(pixelSize) nm")
                Toggle("Scale bar", isOn: .constant(isOn))
                Picker("Contrast", selection: .constant(segment)) {
                    Text("Bright").tag(0)
                    Text("Dark").tag(1)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                TextField("Voltage", text: .constant(typed))
                    .textFieldStyle(.roundedBorder)
            }
            .padding(12)
        }
    }

    @MainActor private func picture(_ view: some View, size: CGSize = SnapshotRenderTests.size, _ appearance: SnapshotAppearance = .light,
                                    line: UInt = #line) throws -> Data {
        try XCTUnwrap(Snapshot.render(view, size: size, appearance: appearance), "the view was not drawn", line: line)
    }

    @MainActor func testTheSameViewGivesTheSamePictureTwice() throws {
        for appearance in SnapshotAppearance.allCases {
            XCTAssertNil(Snapshot.compare(try picture(Sample(), appearance), try picture(Sample(), appearance)), "\(appearance)")
        }
    }

    /// A view that makes its picture in a task shows it only where the drawing waits for the task: an async test holds the main actor.
    private struct MadeInATask: View {
        @State private var isMade = false
        var body: some View { Rectangle().fill(isMade ? Color.red : Color.blue).task { isMade = true } }
    }

    @MainActor func testATaskOfTheViewRunsBeforeAnAwaitedPicture() async throws {
        let size = CGSize(width: 40, height: 40)
        let drawn = await Snapshot.render(MadeInATask(), size: size, appearance: .light, settling: 0.5)
        XCTAssertNil(Snapshot.compare(try XCTUnwrap(drawn), try picture(Rectangle().fill(Color.red), size: size)))
    }

    /// One digit, and each control's state: a control the drawing left out would match whatever its state.
    @MainActor func testAPlantedChangeIsFound() throws {
        let label = CGSize(width: 160, height: 40)
        XCTAssertNotNil(Snapshot.compare(try picture(Text("0.135 nm").font(.title), size: label), try picture(Text("0.185 nm").font(.title), size: label)))
        let sample = try picture(Sample())
        XCTAssertNotNil(Snapshot.compare(try picture(Sample(isOn: false)), sample), "the switch")
        XCTAssertNotNil(Snapshot.compare(try picture(Sample(segment: 1)), sample), "the segments")
        XCTAssertNotNil(Snapshot.compare(try picture(Sample(typed: "")), sample), "the field")
    }

    @MainActor func testLightAndDarkAreDrawnOnTheirOwnGround() throws {
        let light = try Self.corner(try picture(Sample(), .light)), dark = try Self.corner(try picture(Sample(), .dark))
        XCTAssertGreaterThan(light, 200)
        XCTAssertLessThan(dark, 80)
    }

    @MainActor func testTwoPixelsPerPoint() throws {
        let image = try Self.image(try picture(Color.red, size: CGSize(width: 30, height: 20)))
        XCTAssertEqual([image.width, image.height], [60, 40])
    }

    #if os(iOS)
    /// White where the width is compact, black where it is regular.
    private struct WidthClass: View {
        @Environment(\.horizontalSizeClass) private var width
        var body: some View { width == .compact ? Color.white : Color.black }
    }

    @MainActor func testANarrowPictureIsCompact() throws {
        XCTAssertGreaterThan(try Self.corner(try picture(WidthClass(), size: CGSize(width: 390, height: 40))), 200)
        XCTAssertLessThan(try Self.corner(try picture(WidthClass(), size: CGSize(width: 820, height: 40))), 50)
        let set = WidthClass().environment(\.horizontalSizeClass, .regular)
        XCTAssertLessThan(try Self.corner(try picture(set, size: CGSize(width: 390, height: 40))), 50, "a view can set its own")
    }

    @MainActor func testTheLargestTextIsDrawnLarger() throws {
        let label = Text("0.135 nm")
        XCTAssertNotNil(Snapshot.compare(try picture(label.dynamicTypeSize(.accessibility5)), try picture(label)))
        XCTAssertNil(Snapshot.compare(try picture(label.dynamicTypeSize(.large)), try picture(label)), "the default, whatever the Simulator is set to")
    }
    #endif

    private static func image(_ png: Data) throws -> CGImage {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    /// The grey level, 0 to 255, of the picture's upper left corner.
    private static func corner(_ png: Data) throws -> Int {
        let image = try image(png)
        var level: UInt8 = 0
        try withUnsafeMutableBytes(of: &level) { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1,
                                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 1 - image.height, width: image.width, height: image.height))
        }
        return Int(level)
    }
}
