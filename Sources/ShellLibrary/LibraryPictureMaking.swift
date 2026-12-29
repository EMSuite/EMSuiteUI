//
//  LibraryPictureMaking.swift
//  Role: pictures for the library, from an image the app has drawn or from a file's first frame through FormatoKit's `Peek`, drawn as the
//        Finder's thumbnail is (`QuickLookRendering`).
//

import CoreGraphics
import Foundation
import FormatoPeek
import ImageIO
import ShellQuickLook
import UniformTypeIdentifiers

public nonisolated extension LibraryPicture {
    /// An image the app has drawn (a map, a virtual image), made small enough to keep.
    init?(_ image: CGImage, isCurve: Bool = false) {
        let scale = min(1, Double(LibraryPictures.side) / Double(max(image.width, image.height, 1)))
        let width = max(1, Int(Double(image.width) * scale)), height = max(1, Int(Double(image.height) * scale))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let small = context.makeImage(), let png = Self.png(small) else { return nil }
        self.init(png: png, isCurve: isCurve)
    }

    /// The first frame of a file; nil for a kind `Peek` does not read (EMPAD, Merlin): there the app gives a picture of its own.
    @concurrent
    static func firstFrame(of url: URL) async -> LibraryPicture? {
        // try? OK: a file without a picture shows a symbol; the app has just opened it, so there is nothing to report.
        guard let frame = try? Peek.thumbnailFrame(url: url, maxPixels: LibraryPictures.side), !Task.isCancelled else { return nil }
        let side = Double(LibraryPictures.side)
        guard let image = QuickLookRendering.image(for: frame, within: CGSize(width: side, height: side)), let png = png(image) else { return nil }
        return LibraryPicture(png: png, isCurve: frame.kind == .spectrum)
    }

    private static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
