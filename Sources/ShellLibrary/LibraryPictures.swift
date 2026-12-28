//
//  LibraryPictures.swift
//  Role: the small pictures of the library on disk, one PNG per file. In Caches: the system may clear them when space is short, and the next
//        opening of a file makes its picture again. A picture shows a person's data, so it goes when its file leaves the library.
//

import Foundation

public nonisolated struct LibraryPictures: Sendable {
    /// The longer side a picture is kept at, in pixels: a 240 pt card at the iPad's and the Mac's 2x.
    public static let side = 480

    public let folder: URL

    public init(folder: URL) { self.folder = folder }

    /// Caches/<bundle id>/Library pictures.
    public static func standard(bundle: Bundle = .main) -> LibraryPictures? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        return LibraryPictures(folder: caches.appending(path: bundle.bundleIdentifier ?? "EMSuite", directoryHint: .isDirectory)
            .appending(path: "Library pictures", directoryHint: .isDirectory))
    }

    private func url(_ id: UUID) -> URL { folder.appending(path: id.uuidString + ".png") }

    public func png(for id: UUID) -> Data? { try? Data(contentsOf: url(id)) }

    public func save(_ png: Data, for id: UUID) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try png.write(to: url(id), options: .atomic)
    }

    public func remove(_ ids: [UUID]) {
        for id in ids { try? FileManager.default.removeItem(at: url(id)) }   // try? OK: one that is not there is gone already
    }

    /// Removes the pictures of files the library no longer has (the app ended between the two). Only files this made: `<id>.png`.
    public func keepOnly(_ ids: Set<UUID>) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        remove(names.filter { $0.hasSuffix(".png") }.compactMap { UUID(uuidString: String($0.dropLast(4))) }.filter { !ids.contains($0) })
    }
}
