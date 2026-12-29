//
//  LibraryShelf.swift
//  Role: what the app keeps itself and that is no file of the person's: a simulation. The app owns the store and gives the library its list and what
//        can be done with an entry; the library shows the entries among the recent files, with Rename, Duplicate and Remove, and offers Undo
//        after Remove for a while, in the place of the row.
//

import Foundation

/// One thing the app keeps itself.
public nonisolated struct LibraryKept: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    /// What it is, in the words of the rows: "Simulation".
    public var kind: String
    /// When it was last opened or changed: it stands among the files by this date.
    public var opened: Date
    /// Its picture in the app's own folder (PNG or JPEG).
    public var picture: URL?
    /// Counts up when the picture was written again, so that the row reads it again.
    public var pictureVersion: Int

    public init(id: UUID, name: String, kind: String, opened: Date, picture: URL? = nil, pictureVersion: Int = 0) {
        self.id = id
        self.name = name
        self.kind = kind
        self.opened = opened
        self.picture = picture
        self.pictureVersion = pictureVersion
    }
}

/// The app's side of what it keeps itself. An app without such a thing gives no shelf, and its library has files only.
public struct LibraryShelf {
    /// The button's title: "New Simulation".
    public var newTitle: String
    /// Opens the page for a new one, and returns once it is on screen. Returns the id of the new one, or nil while there is nothing to keep yet; the app then
    /// sets `LibraryModel.openFile` when there is.
    public var begin: @MainActor () async throws -> UUID?
    /// All of them, in any order. Read while the list is drawn: from an `@Observable` store the rows follow it by themselves.
    public var items: @MainActor () -> [LibraryKept]
    /// Opens one and returns once it is on screen.
    public var open: @MainActor (UUID) async throws -> Void
    /// The name is trimmed, not empty and not the one it has.
    public var rename: @MainActor (UUID, String) -> Void
    /// Returns the id of the copy; the list goes to it, and VoiceOver says its name.
    public var duplicate: @MainActor (UUID) -> UUID?
    /// Deletes it at once, and closes it where it is on screen. Returns what brings it back, which the library keeps for as long as it offers Undo;
    /// nil where it can't be brought back.
    public var remove: @MainActor (UUID) -> (@MainActor () -> Void)?

    public init(newTitle: String, begin: @escaping @MainActor () async throws -> UUID?, items: @escaping @MainActor () -> [LibraryKept],
                open: @escaping @MainActor (UUID) async throws -> Void, rename: @escaping @MainActor (UUID, String) -> Void,
                duplicate: @escaping @MainActor (UUID) -> UUID?, remove: @escaping @MainActor (UUID) -> (@MainActor () -> Void)?) {
        self.newTitle = newTitle
        self.begin = begin
        self.items = items
        self.open = open
        self.rename = rename
        self.duplicate = duplicate
        self.remove = remove
    }
}

/// One that was removed, for as long as Undo stands in its place.
public struct LibraryRemoved: Identifiable {
    public let item: LibraryKept
    /// It may be removed, brought back and removed again: each time has its own.
    let removal = UUID()
    let bringBack: @MainActor () -> Void

    public nonisolated var id: UUID { item.id }
}

/// A row under Recent.
public enum LibraryRecent: Identifiable {
    case file(LibraryFile)
    case kept(LibraryKept)
    case removed(LibraryRemoved)

    public nonisolated var id: UUID {
        switch self {
        case .file(let file): file.id
        case .kept(let item): item.id
        case .removed(let removed): removed.id
        }
    }
}

extension LibraryModel {
    /// The rows under Recent: the files in the order they have, and what the app keeps itself between them by its date. Files on their way in stand above all.
    public var recent: [LibraryRecent] {
        let kept = (shelf?.items() ?? []).map { ($0, LibraryRecent.kept($0)) }
        // Undone by the app itself, or not gone at all: then the row is there.
        let here = Set(kept.map(\.0.id))
        let gone = removed.filter { !here.contains($0.id) }.map { ($0.item, LibraryRecent.removed($0)) }
        var left = (kept + gone).sorted { ($0.0.opened, $0.0.id.uuidString) > ($1.0.opened, $1.0.id.uuidString) }[...]
        var recent = newcomers.map(LibraryRecent.file)
        for file in recents.files {
            while let next = left.first, next.0.opened > file.placed {
                recent.append(next.1)
                left.removeFirst()
            }
            recent.append(.file(file))
        }
        return recent + left.map(\.1)
    }

    public func entry(for item: LibraryKept) -> LibraryEntry {
        let stage = stage(of: item.id)
        return LibraryEntry(id: .known(item.id), name: item.name, line: stage.map(LibraryEntry.words) ?? item.kind,
                            picture: item.picture.map { .own($0, version: item.pictureVersion) } ?? .symbol("atom"),
                            isOpen: openFile == item.id, isWorking: stage != nil, problem: problems[item.id])
    }

    /// Gives one the app keeps another name. An empty one, or the one it has, changes nothing.
    public func rename(_ item: LibraryKept, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let shelf, !name.isEmpty, let now = shelf.items().first(where: { $0.id == item.id }), now.name != name else { return }
        shelf.rename(item.id, name)
    }

    /// Returns the copy.
    @discardableResult
    public func duplicate(_ item: LibraryKept) -> LibraryKept? {
        guard let shelf, let copy = shelf.duplicate(item.id) else { return nil }
        return shelf.items().first { $0.id == copy }
    }
}
