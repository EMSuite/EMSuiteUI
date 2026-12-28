// Snapshot tests for SwiftUI views, shared by MacEMUI and both apps (suite#137), on the Mac and on iPad: a view is drawn into a
// window at a fixed size, in light and in dark, at 2x, and compared with the PNG committed beside its test. A missing or changed
// picture fails the test and is written to the artifacts folder, which CI attaches to the pull request; the PR picture is then the
// snapshot, not a drive of the Mac.
//
// Pictures differ between macOS versions and between Macs (fonts, AppKit's controls), so the references are the ones CI
// draws on GitHub's macos-26 runner, and a test compares only where SNAPSHOTS=1 is set (that CI leg). Anywhere else the
// check reports `.skipped` and the test skips. No XCTest here, so an app target may link it; the test asserts the result.
//
// On iPad the same test compares with a picture of its own (`<name>.ipad.<appearance>.png`), drawn in the iPad Simulator, whose
// tests read and write this Mac's files. xcodebuild hands a variable to them when it is set as TEST_RUNNER_SNAPSHOTS=1.
//
// This file has what both platforms share. The drawing is in SnapshotRender+macOS.swift and SnapshotRender+iPadOS.swift.

import CoreGraphics
import Foundation
import ImageIO
import SwiftUI

/// The appearance a snapshot is drawn in; its raw value ends the picture's file name.
public nonisolated enum SnapshotAppearance: String, CaseIterable, Sendable {
    case light
    case dark
}

/// What one comparison found.
public nonisolated enum SnapshotResult: Equatable, Sendable {
    /// The picture matches its reference.
    case matched
    /// Not compared: snapshots are compared only where SNAPSHOTS=1 is set.
    case skipped(String)
    /// No reference is committed; the new picture was written to `written`.
    case recorded(written: String)
    /// The picture differs from its reference; the new one was written to `written`.
    case differs(String, written: String)
    /// The view could not be drawn.
    case failed(String)

    /// A sentence for the test's failure message, or nil when the result passes.
    public var failure: String? {
        switch self {
        case .matched, .skipped: nil
        case .recorded(let written):
            "No reference picture is committed. The new one is at \(written); review it and commit it beside the test."
        case .differs(let detail, let written):
            "The picture differs from its reference (\(detail)). The new one is at \(written)."
        case .failed(let detail): "The view could not be drawn: \(detail)"
        }
    }
}

public enum Snapshot {
    /// True where pictures are compared: SNAPSHOTS=1 (CI's macos-26 leg).
    public nonisolated static var isEnabled: Bool { ProcessInfo.processInfo.environment["SNAPSHOTS"] == "1" }

    /// Where new and changed pictures go: SNAPSHOT_ARTIFACTS, else a folder in the temporary directory.
    public static var artifactsFolder: URL {
        if let path = ProcessInfo.processInfo.environment["SNAPSHOT_ARTIFACTS"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.temporaryDirectory.appendingPathComponent("snapshots", isDirectory: true)
    }

    /// The picture's file name: `<name>.<appearance>.png` on the Mac, `<name>.ipad.<appearance>.png` on iPad.
    static func pictureName(_ name: String, appearance: SnapshotAppearance) -> String {
        #if os(macOS)
        "\(name).\(appearance.rawValue).png"
        #else
        "\(name).ipad.\(appearance.rawValue).png"
        #endif
    }

    /// Draws `view` at `size` points in `appearance` and compares it with the picture named `pictureName(_:appearance:)` in
    /// `<folder of testFile>/__Snapshots__/<testFile name>/`.
    ///
    /// SNAPSHOT_RECORD=1 also writes the new picture over the reference (a deliberate change).
    public static func verify<V: View>(_ view: V, named name: String, size: CGSize, appearance: SnapshotAppearance,
                                       testFile: StaticString = #filePath) -> SnapshotResult {
        guard isEnabled else { return notCompared }
        return verdict(on: render(view, size: size, appearance: appearance), named: name, appearance: appearance, testFile: testFile)
    }

    /// The same for a view that makes its pictures in tasks: it gets `settling` seconds in which they run. An async test holds the main
    /// actor while it draws, so no task of the view runs in the synchronous form, however long that waits.
    public static func verify<V: View>(_ view: V, named name: String, size: CGSize, appearance: SnapshotAppearance,
                                       settling: TimeInterval, testFile: StaticString = #filePath) async -> SnapshotResult {
        guard isEnabled else { return notCompared }
        return verdict(on: await render(view, size: size, appearance: appearance, settling: settling), named: name, appearance: appearance, testFile: testFile)
    }

    private static var notCompared: SnapshotResult { .skipped("snapshots are compared only where SNAPSHOTS=1 is set") }

    private static func verdict(on png: Data?, named name: String, appearance: SnapshotAppearance, testFile: StaticString) -> SnapshotResult {
        let file = URL(fileURLWithPath: "\(testFile)")
        let group = file.deletingPathExtension().lastPathComponent
        let fileName = pictureName(name, appearance: appearance)
        let reference = file.deletingLastPathComponent().appendingPathComponent("__Snapshots__", isDirectory: true)
            .appendingPathComponent(group, isDirectory: true).appendingPathComponent(fileName)
        let written = artifactsFolder.appendingPathComponent(group, isDirectory: true).appendingPathComponent(fileName)

        guard let png else {
            return .failed("no bitmap for \(fileName)")
        }
        return check(png, against: reference, writingTo: written,
                     record: ProcessInfo.processInfo.environment["SNAPSHOT_RECORD"] == "1")
    }

    /// Compares a drawn picture with the one at `reference`. A new or changed picture is written to `written`, and with `record`
    /// over the reference too.
    static func check(_ png: Data, against reference: URL, writingTo written: URL, record: Bool) -> SnapshotResult {
        guard let old = try? Data(contentsOf: reference) else {
            if let problem = write(png, to: written, alsoTo: record ? reference : nil) { return .failed(problem) }
            return .recorded(written: written.path)
        }
        if old == png { return .matched }
        guard let detail = compare(png, old) else { return .matched }
        if let problem = write(png, to: written, alsoTo: record ? reference : nil) { return .failed(problem) }
        return .differs(detail, written: written.path)
    }

    /// Nil when two PNGs show the same picture: the same size, and no more than 0.1 % of the pixels with a channel more
    /// than 8 of 255 apart (anti-aliased text edges move by a few counts between runs of the same image). Else what differs.
    public static func compare(_ new: Data, _ old: Data) -> String? {
        guard let a = pixels(new), let b = pixels(old) else { return "a picture does not decode" }
        guard a.width == b.width, a.height == b.height else {
            return "size \(a.width) x \(a.height) px, reference \(b.width) x \(b.height) px"
        }
        var differing = 0
        for pixel in 0 ..< a.width * a.height {
            for channel in 0 ..< 4 where abs(Int(a.bytes[pixel * 4 + channel]) - Int(b.bytes[pixel * 4 + channel])) > 8 {
                differing += 1
                break
            }
        }
        let allowed = a.width * a.height / 1000
        return differing <= allowed ? nil : "\(differing) of \(a.width * a.height) pixels differ, \(allowed) allowed"
    }

    private static func pixels(_ png: Data) -> (width: Int, height: Int, bytes: [UInt8])? {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let width = image.width, height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? (width, height, bytes) : nil
    }

    /// Writes `png` to `url` (and to `also` when set); nil on success, else why not.
    private static func write(_ png: Data, to url: URL, alsoTo also: URL?) -> String? {
        do {
            for target in [url, also].compactMap({ $0 }) {
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try png.write(to: target)
            }
            return nil
        } catch {
            return "could not write \(url.path): \(error.localizedDescription)"
        }
    }
}
