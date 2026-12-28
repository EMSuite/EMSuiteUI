//
//  LibraryRecents.swift
//  Role: the files and folders the library remembers, newest first, and their file on disk. One list for the whole app.
//
//        On disk it is one JSON file in Application Support, written whole and at once. A file that cannot be read back is set aside under
//        another name, not overwritten: it is a person's list of work.
//

import Foundation
import Observation

/// The library's list on disk.
public nonisolated struct LibraryStore: Sendable {
    public struct Contents: Codable, Hashable, Sendable {
        public var version = 1
        public var files: [LibraryFile]
        public var folders: [LibraryFolder]

        public init(files: [LibraryFile] = [], folders: [LibraryFolder] = []) {
            self.files = files
            self.folders = folders
        }

        /// Read one by one, so an entry this version cannot read costs that entry and not the list.
        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            version = try container.decode(Int.self, forKey: .version)
            files = try container.decode([Lenient<LibraryFile>].self, forKey: .files).compactMap(\.value)
            folders = try container.decode([Lenient<LibraryFolder>].self, forKey: .folders).compactMap(\.value)
        }

        private struct Lenient<Value: Decodable>: Decodable {
            let value: Value?
            init(from decoder: any Decoder) throws { value = try? Value(from: decoder) }
        }
    }

    public let folder: URL
    private var file: URL { folder.appending(path: "library.json") }

    public init(folder: URL) { self.folder = folder }

    /// Application Support/<bundle id>/Library.
    public static func standard(bundle: Bundle = .main) -> LibraryStore? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return LibraryStore(folder: support.appending(path: bundle.bundleIdentifier ?? "EMSuite", directoryHint: .isDirectory)
            .appending(path: "Library", directoryHint: .isDirectory))
    }

    /// Throws when the list is there and can't be read now (a disk error, an iPad not unlocked since its start): nothing may be written over it.
    public func load() throws -> Contents {
        guard FileManager.default.fileExists(atPath: file.path) else { return Contents() }
        let data = try Data(contentsOf: file)
        if let contents = try? JSONDecoder().decode(Contents.self, from: data) { return contents }
        let aside = folder.appending(path: "library-unreadable.json")
        try? FileManager.default.removeItem(at: aside)   // an older one set aside by this same line
        try? FileManager.default.moveItem(at: file, to: aside)
        return Contents()
    }

    public func save(_ contents: Contents) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(contents).write(to: file, options: .atomic)
    }
}

@MainActor @Observable
public final class LibraryRecents {
    /// Newest first.
    public private(set) var files: [LibraryFile]
    public private(set) var folders: [LibraryFolder]
    /// Where a file is, for the names that are there more than once. Made on every change, never while the list is drawn.
    public private(set) var places: [UUID: String] = [:]

    /// With pictures a longer list than a menu's eight is still quick to look through.
    public nonisolated static let fileLimit = 100
    /// Of many files picked at once, this many wait in the list; the older files keep the rest of it.
    public nonisolated static let waitingLimit = 50
    public nonisolated static let folderLimit = 12

    /// False when there is a list on disk that can't be read now: this one is empty and is not kept.
    @ObservationIgnored public let isLoaded: Bool
    @ObservationIgnored private let persist: (LibraryStore.Contents) -> Void
    /// Told the ids of files that left the list, so their pictures go too.
    @ObservationIgnored public var onForget: ([UUID]) -> Void = { _ in }
    @ObservationIgnored private let device: LibraryPlace.Device

    public convenience init(contents: LibraryStore.Contents = .init(), device: LibraryPlace.Device = .current,
                            persist: @escaping (LibraryStore.Contents) -> Void = { _ in }) {
        self.init(loaded: contents, device: device, persist: persist)
    }

    /// `loaded`: nil when the list can't be read now.
    private init(loaded: LibraryStore.Contents?, device: LibraryPlace.Device = .current, persist: @escaping (LibraryStore.Contents) -> Void) {
        let contents = loaded ?? .init()
        isLoaded = loaded != nil
        var paths = Set<String>(), ids = Set<UUID>()
        files = Array(contents.files.filter { paths.insert($0.path).inserted && ids.insert($0.id).inserted }.prefix(Self.fileLimit))
        folders = Array(contents.folders.filter { paths.insert($0.path).inserted && ids.insert($0.id).inserted }.prefix(Self.folderLimit))
        self.device = device
        self.persist = persist
        label()
    }

    /// The app's list, kept in `store`.
    public convenience init(store: LibraryStore) {
        // try? OK: without room to write, or beside a list that can't be read now, this one is right until the app ends.
        self.init(loaded: try? store.load(), persist: { try? store.save($0) })
    }

    public func file(_ id: UUID) -> LibraryFile? { files.first { $0.id == id } }

    /// Puts a file first. One of the same id or the same path is replaced and keeps its id, and with it its picture. Returns it as kept.
    @discardableResult
    public func remember(_ file: LibraryFile) -> LibraryFile {
        var kept = file
        let old = files.first { $0.id == file.id } ?? files.first { $0.path == file.path }
        if let old, old.id != file.id {
            kept = LibraryFile(id: old.id, path: file.path, bookmark: file.bookmark, partners: file.partners, kind: file.kind.isEmpty ? old.kind : file.kind,
                               bytes: file.bytes, opened: file.opened ?? old.opened, pictureIsCurve: old.pictureIsCurve)
        }
        let doubles = files.filter { $0.id != kept.id && $0.path == kept.path }.map(\.id)
        files.removeAll { $0.id == kept.id || $0.path == kept.path }
        files.insert(kept, at: 0)
        let dropped = files.dropFirst(Self.fileLimit).map(\.id)
        files = Array(files.prefix(Self.fileLimit))
        save()
        forget(doubles + dropped)
        return kept
    }

    /// Puts files that wait to be opened below the open one, or first, in their order. A file the list has already keeps its id, and what is
    /// known of it.
    public func add(waiting: [LibraryFile], below open: UUID? = nil) {
        var paths = Set(files.filter { $0.id == open }.map(\.path))
        let new = waiting.filter { $0.id != open && paths.insert($0.path).inserted }.prefix(Self.waitingLimit).map { file in
            guard let old = files.first(where: { $0.path == file.path }) else { return file }
            return LibraryFile(id: old.id, path: file.path, bookmark: file.bookmark ?? old.bookmark, partners: file.partners, kind: old.kind,
                               bytes: file.bytes, opened: old.opened, pictureIsCurve: old.pictureIsCurve)
        }
        guard !new.isEmpty else { return }
        let ids = Set(new.map(\.id)), before = Set(files.map(\.id))
        files.removeAll { ids.contains($0.id) }
        files.insert(contentsOf: new, at: (files.firstIndex { $0.id == open }).map { $0 + 1 } ?? 0)
        files = Array(files.prefix(Self.fileLimit))
        save()
        forget(Array(before.subtracting(files.map(\.id))))
    }

    /// Changes a file where it stands (a bookmark made again, a name after a move). Nothing for one that is not in the list.
    public func update(_ id: UUID, _ change: (inout LibraryFile) -> Void) {
        guard let index = files.firstIndex(where: { $0.id == id }) else { return }
        var file = files[index]
        change(&file)
        guard file != files[index] else { return }
        files[index] = file
        // Moved onto a path the list had already: that older entry is the same file now.
        let doubles = files.filter { $0.id != id && $0.path == file.path }.map(\.id)
        files.removeAll { doubles.contains($0.id) }
        save()
        forget(doubles)
    }

    public func remove(_ id: UUID) {
        guard files.contains(where: { $0.id == id }) else { return }
        files.removeAll { $0.id == id }
        save()
        forget([id])
    }

    /// Takes over what an older version of the app remembered (Open Recent's list), below what is here already. The old list stays where it was.
    public func adopt(_ older: [LibraryFile]) {
        var paths = Set(files.map(\.path))
        let new = older.filter { paths.insert($0.path).inserted }
        guard !new.isEmpty else { return }
        files = Array((files + new).prefix(Self.fileLimit))
        save()
    }

    @discardableResult
    public func remember(_ folder: LibraryFolder) -> LibraryFolder {
        var kept = folder
        if let old = folders.first(where: { $0.path == folder.path }) { kept = LibraryFolder(id: old.id, path: folder.path, bookmark: folder.bookmark ?? old.bookmark) }
        folders.removeAll { $0.id == kept.id || $0.path == kept.path }
        folders.insert(kept, at: 0)
        folders = Array(folders.prefix(Self.folderLimit))
        save()
        return kept
    }

    public func updateFolder(_ id: UUID, _ change: (inout LibraryFolder) -> Void) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        var folder = folders[index]
        change(&folder)
        guard folder != folders[index] else { return }
        folders[index] = folder
        folders.removeAll { $0.id != id && $0.path == folder.path }
        save()
    }

    public func removeFolder(_ id: UUID) {
        guard folders.contains(where: { $0.id == id }) else { return }
        folders.removeAll { $0.id == id }
        save()
    }

    /// Forgets every file and folder. The files themselves are not touched.
    public func clear() {
        guard !files.isEmpty || !folders.isEmpty else { return }
        let ids = files.map(\.id)
        files = []
        folders = []
        save()
        forget(ids)
    }

    private func save() {
        if isLoaded { persist(LibraryStore.Contents(files: files, folders: folders)) }
        label()
    }

    private func label() {
        let byPath = LibraryPlace.labels(for: files.map(\.path), device: device)
        places = Dictionary(uniqueKeysWithValues: files.compactMap { file in byPath[file.path].map { (file.id, $0) } })
    }

    private func forget(_ ids: [UUID]) { if !ids.isEmpty { onForget(ids) } }
}
