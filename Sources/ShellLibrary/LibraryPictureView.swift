//
//  LibraryPictureView.swift
//  Role: the picture of a row or a card. Decoded off the main actor at the size it is kept at, and held in a small cache, so a list that
//        scrolls back does not blink.
//

import CoreGraphics
import Foundation
import ImageIO
import SwiftUI

@MainActor
final class LibraryPictureCache {
    private let images = NSCache<NSString, CGImage>()

    init() { images.countLimit = 80 }

    subscript(_ picture: LibraryEntry.Picture) -> CGImage? {
        get { images.object(forKey: Self.key(picture)) }
        set { if let newValue { images.setObject(newValue, forKey: Self.key(picture)) } }
    }

    private static func key(_ picture: LibraryEntry.Picture) -> NSString {
        switch picture {
        case .kept(let id, let version): "\(id.uuidString)/\(version)" as NSString
        case .bundled(let url): url.absoluteString as NSString
        case .own(let url, let version): "\(url.absoluteString)/\(version)" as NSString
        case .symbol(let name): name as NSString
        }
    }

    /// Reads and decodes a picture; nil where there is none or it can't be read.
    @concurrent
    nonisolated static func read(_ picture: LibraryEntry.Picture, from pictures: LibraryPictures?) async -> CGImage? {
        let data: Data? = switch picture {
        case .kept(let id, _): pictures?.png(for: id)
        case .bundled(let url), .own(let url, _): try? Data(contentsOf: url)
        case .symbol: nil
        }
        guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceShouldCacheImmediately: true,
                                        kCGImageSourceThumbnailMaxPixelSize: LibraryPictures.side]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

extension EnvironmentValues {
    @Entry var libraryPictures: LibraryPictures?
    @Entry var libraryPictureCache: LibraryPictureCache?
}

extension EnvironmentValues {
    /// The window's part in the library, set by `.libraryWindow()`, else by `.libraryPanel` for what it covers. For a drop:
    /// `library.open(urls, from: libraryWindow)`.
    @Entry public var libraryWindow: UUID?
    /// Set by the panel, which stays while its library has the file picker open.
    @Entry var libraryIsPicking: Binding<Bool>?
    /// The name being changed in the panel the library stands in: Escape ends it, and only then the panel.
    @Entry var libraryNaming: LibraryNaming?
    /// The panel the library stands in, which its close button sends away.
    @Entry var libraryIsPresented: Binding<Bool>?
}

/// The picture on its dark ground, filling the frame it is given; a curve is shown whole.
struct LibraryPictureView: View {
    let entry: LibraryEntry
    let radius: CGFloat
    /// The symbol's size where there is no picture.
    let symbol: Font

    @Environment(\.libraryPictures) private var pictures
    @Environment(\.libraryPictureCache) private var cache
    @State private var image: CGImage?

    var body: some View {
        // The frame decides the size and the picture fills it: an overlay, so a tall picture can't push the row open.
        Rectangle()
            .fill(shown == nil ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.black))
            .overlay {
                if let shown {
                    Image(decorative: shown, scale: 1)
                        .resizable()
                        .interpolation(.medium)
                        .aspectRatio(contentMode: entry.pictureIsCurve ? .fit : .fill)
                } else {
                    Image(systemName: fallback).font(symbol).foregroundStyle(.secondary)
                }
            }
            .overlay {
                if entry.isWorking {
                    ZStack {
                        Color.black.opacity(0.45)
                        ProgressView().controlSize(.small).environment(\.colorScheme, .dark)
                    }
                }
            }
            .clipShape(.rect(cornerRadius: radius))
            .overlay {
                // An edge, so a dark picture keeps its shape on a dark ground.
                RoundedRectangle(cornerRadius: radius).strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
            }
            .accessibilityHidden(true)
            .task(id: entry.picture) {
                if let kept = cache?[entry.picture] { image = kept; return }
                let read = await LibraryPictureCache.read(entry.picture, from: pictures)
                guard !Task.isCancelled else { return }
                cache?[entry.picture] = read
                image = read
            }
    }

    private var shown: CGImage? { cache?[entry.picture] ?? image }

    private var fallback: String {
        if case .symbol(let name) = entry.picture { name } else { LibraryEntry.symbol(isCurve: entry.pictureIsCurve) }
    }
}
