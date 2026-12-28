// The comparison of two pictures and what becomes of a new, a changed and an unchanged one, on planted pictures: no window, no
// SNAPSHOTS, so it runs everywhere.

import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import XCTest
@testable import ShellSnapshotTesting

nonisolated final class SnapshotComparisonTests: XCTestCase {

    /// A PNG of `width` x `height` pixels, all `gray` except `changed` pixels set to white.
    private static func png(width: Int = 100, height: Int = 50, gray: UInt8 = 120, changed: Int = 0, by step: UInt8 = 255) throws -> Data {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for pixel in 0 ..< width * height {
            let value = pixel < changed ? UInt8(min(255, Int(gray) + Int(step))) : gray
            for channel in 0 ..< 3 { bytes[pixel * 4 + channel] = value }
        }
        let provider = try XCTUnwrap(CGDataProvider(data: Data(bytes) as CFData))
        let image = try XCTUnwrap(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                          space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                                          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                          provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }

    @MainActor func testTheSamePictureMatches() throws {
        XCTAssertNil(Snapshot.compare(try Self.png(), try Self.png()))
    }

    @MainActor func testSmallChannelNoiseMatches() throws {
        XCTAssertNil(Snapshot.compare(try Self.png(changed: 5000, by: 6), try Self.png()))
    }

    @MainActor func testAFewChangedPixelsMatchAndMoreDiffer() throws {
        XCTAssertNil(Snapshot.compare(try Self.png(changed: 5), try Self.png()))
        XCTAssertNotNil(Snapshot.compare(try Self.png(changed: 6), try Self.png()))
    }

    @MainActor func testAnotherSizeDiffers() throws {
        XCTAssertNotNil(Snapshot.compare(try Self.png(width: 101), try Self.png()))
    }

    @MainActor func testSkippedWithoutTheSwitch() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["SNAPSHOTS"] == "1", "the switch is set here")
        let result = Snapshot.verify(Text("x"), named: "x", size: CGSize(width: 10, height: 10), appearance: .light)
        XCTAssertNil(result.failure)
        guard case .skipped = result else { return XCTFail("expected .skipped, got \(result)") }
    }

    /// A first picture is written out and fails, with SNAPSHOT_RECORD it becomes the reference, the same one then passes, and a
    /// changed one fails, is written out and leaves the reference alone.
    @MainActor func testANewPictureIsRecordedAndAChangedOneIsFound() throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appending(path: "SnapshotComparisonTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? files.removeItem(at: folder) }
        let reference = folder.appending(path: "references/view.light.png"), written = folder.appending(path: "artifacts/view.light.png")
        let first = try Self.png(), changed = try Self.png(changed: 6)

        XCTAssertEqual(Snapshot.check(first, against: reference, writingTo: written, record: false), .recorded(written: written.path))
        XCTAssertEqual(try Data(contentsOf: written), first)
        XCTAssertFalse(files.fileExists(atPath: reference.path), "only SNAPSHOT_RECORD writes a reference")

        _ = Snapshot.check(first, against: reference, writingTo: written, record: true)
        XCTAssertEqual(Snapshot.check(first, against: reference, writingTo: written, record: false), .matched)

        let result = Snapshot.check(changed, against: reference, writingTo: written, record: false)
        guard case .differs = result else { return XCTFail("expected .differs, got \(result)") }
        XCTAssertNotNil(result.failure)
        XCTAssertEqual(try Data(contentsOf: written), changed)
        XCTAssertEqual(try Data(contentsOf: reference), first)
    }

    /// The Mac's pictures keep the names they have; iPad's stand beside them.
    @MainActor func testEachPlatformHasItsOwnPictures() {
        #if os(macOS)
        XCTAssertEqual(Snapshot.pictureName("scale-bar", appearance: .dark), "scale-bar.dark.png")
        #else
        XCTAssertEqual(Snapshot.pictureName("scale-bar", appearance: .dark), "scale-bar.ipad.dark.png")
        #endif
    }
}
