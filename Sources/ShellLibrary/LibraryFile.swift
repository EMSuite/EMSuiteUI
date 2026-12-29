//
//  LibraryFile.swift
//  Role: what the library remembers of a file the app opened: its name, what it is, when it was opened, and what opens it again after
//        a restart (bookmarks: its own, those of the files it is read with, and the folder it came from). Plain values, no system calls.
//

import Foundation

/// One file of the library. A pair or a set of files that are read together (`scan.mib` with `scan.hdr`) is one of these.
public nonisolated struct LibraryFile: Codable, Identifiable, Hashable, Sendable {
    /// A file the first one is read with.
    public struct Partner: Codable, Hashable, Sendable {
        /// Its path as `LibraryPath.stored` writes it.
        public var path: String
        public var bookmark: Data?

        public init(path: String, bookmark: Data?) {
            self.path = path
            self.bookmark = bookmark
        }
    }

    /// The library's own id. Not the path: an iPad app's folder gets a new path with every update, and a file may be renamed.
    public let id: UUID
    /// Where the file was when it was last opened, as `LibraryPath.stored` writes it.
    public var path: String
    public var bookmark: Data?
    public var partners: [Partner]
    /// What the file is, in the app's words ("TEM image", "EBSD scan"); empty until the app has opened it.
    public var kind: String
    public var bytes: Int64?
    /// When the file was last written, as it was opened: a file written over has another date, and perhaps the same size.
    public var modified: Date?
    /// When the app last opened it; nil for a file that was picked with others and not opened yet.
    public var opened: Date?
    /// When it was picked with others and put into the list to wait; nil for one an older version of the app remembered.
    public var listed: Date?
    /// The picture is a curve (a spectrum): shown whole, where a micrograph fills its frame.
    public var pictureIsCurve: Bool

    public init(id: UUID = UUID(), path: String, bookmark: Data?, partners: [Partner] = [], kind: String = "", bytes: Int64? = nil,
                modified: Date? = nil, opened: Date? = nil, listed: Date? = nil, pictureIsCurve: Bool = false) {
        self.id = id
        self.path = path
        self.bookmark = bookmark
        self.partners = partners
        self.kind = kind
        self.bytes = bytes
        self.modified = modified
        self.opened = opened
        self.listed = listed
        self.pictureIsCurve = pictureIsCurve
    }

    /// This file in the row of `old`: with its id, and so its picture, and what is known of it only there.
    func inRow(of old: LibraryFile) -> LibraryFile {
        LibraryFile(id: old.id, path: path, bookmark: bookmark ?? old.bookmark, partners: partners, kind: kind.isEmpty ? old.kind : kind, bytes: bytes,
                    modified: modified, opened: opened ?? old.opened, listed: listed ?? old.listed, pictureIsCurve: old.pictureIsCurve)
    }

    public var name: String { LibraryPath.name(path) }

    /// Since when it has its place in the list.
    var placed: Date { max(opened ?? .distantPast, listed ?? .distantPast) }
}

/// A folder the person opened: its files can be opened without asking again, after a restart too.
public nonisolated struct LibraryFolder: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public var path: String
    public var bookmark: Data?

    public init(id: UUID = UUID(), path: String, bookmark: Data?) {
        self.id = id
        self.path = path
        self.bookmark = bookmark
    }

    public var name: String { LibraryPath.name(path) }
}

/// Paths as the library keeps them.
///
/// On an iPad an app's own folder is `/var/mobile/Containers/Data/Application/<number>/Documents`, and the number changes with every
/// update. A path in the app's home is therefore kept as `~/Documents/…` and read back against the home of today.
public nonisolated enum LibraryPath {
    public static func stored(_ path: String, home: String = NSHomeDirectory()) -> String {
        let path = plain(path), home = plain(home)
        if path == home { return "~" }
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    public static func full(_ stored: String, home: String = NSHomeDirectory()) -> String {
        if stored == "~" { return plain(home) }
        return stored.hasPrefix("~/") ? plain(home) + stored.dropFirst(1) : stored
    }

    /// The path without the `/private` that iPadOS puts in front in some answers and not in others, and without a closing slash.
    static func plain(_ path: String) -> String {
        var path = path.hasPrefix("/private/var/") ? String(path.dropFirst("/private".count)) : path
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return path
    }

    public static func name(_ path: String) -> String { path.split(separator: "/").last.map(String.init) ?? path }

    static func folder(of path: String) -> String {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).dropLast()
        let folder = parts.joined(separator: "/")
        return folder.isEmpty ? "/" : folder
    }

    /// Whether `path` is `folder` or lies in it, however deep.
    static func isInside(_ path: String, folder: String) -> Bool {
        path == folder || path.hasPrefix(folder == "/" ? "/" : folder + "/")
    }

    static func isInTrash(_ path: String) -> Bool {
        path.split(separator: "/").contains { $0 == ".Trash" || $0 == ".Trashes" }
    }

    /// The volume of a path under `/Volumes`, by name.
    static func volume(of path: String) -> String? {
        let parts = path.split(separator: "/")
        return parts.count >= 3 && parts[0] == "Volumes" ? String(parts[1]) : nil
    }
}
