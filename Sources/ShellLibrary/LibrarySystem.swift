//
//  LibrarySystem.swift
//  Role: the questions the library asks the system, as values a test can stand in for: bookmarks, the scope that lets a sandboxed app
//        read a file, what a file is and whether its bytes are on this device. The app's answers are `LibrarySystem.live`.
//

import Foundation

/// What the system says of a file without reading it.
public nonisolated struct LibraryFacts: Sendable, Hashable {
    public var isFolder: Bool
    public var bytes: Int64?
    public var modified: Date?
    /// The file is in iCloud or at another service and its bytes are not on this device.
    public var isElsewhere: Bool

    public init(isFolder: Bool = false, bytes: Int64? = nil, modified: Date? = nil, isElsewhere: Bool = false) {
        self.isFolder = isFolder
        self.bytes = bytes
        self.modified = modified
        self.isElsewhere = isElsewhere
    }
}

public nonisolated struct LibrarySystem: Sendable {
    /// A bookmark that opens `url` again after a restart; made while its scope is held.
    public var makeBookmark: @Sendable (URL) throws -> Data
    /// Where a bookmark leads now, without mounting a disk or asking anything, and whether it should be made again.
    public var resolve: @Sendable (Data) throws -> (url: URL, isStale: Bool)
    /// Begins the access a picked or resolved URL carries; false when it carries none (then nothing is ended either).
    public var begin: @Sendable (URL) -> Bool
    public var end: @Sendable (URL) -> Void
    /// Whether the app may read the file or folder at a URL.
    public var isReadable: @Sendable (URL) -> Bool
    public var facts: @Sendable (URL) throws -> LibraryFacts
    /// The files and folders in a folder, hidden ones left out.
    public var contents: @Sendable (URL) throws -> [(url: URL, facts: LibraryFacts)]
    /// Brings a file's bytes to this device; throws `CancellationError` when its task is cancelled.
    public var download: @Sendable (URL) async throws -> Void
    /// The bytes free for a file at `url`.
    public var freeSpace: @Sendable (URL) -> Int64?
    /// Whether a disk of this name is connected. Only asked for paths under `/Volumes`.
    public var isConnected: @Sendable (String) -> Bool
    public var home: String
    public var device: LibraryPlace.Device

    public init(makeBookmark: @escaping @Sendable (URL) throws -> Data,
                resolve: @escaping @Sendable (Data) throws -> (url: URL, isStale: Bool),
                begin: @escaping @Sendable (URL) -> Bool,
                end: @escaping @Sendable (URL) -> Void,
                isReadable: @escaping @Sendable (URL) -> Bool,
                facts: @escaping @Sendable (URL) throws -> LibraryFacts,
                contents: @escaping @Sendable (URL) throws -> [(url: URL, facts: LibraryFacts)],
                download: @escaping @Sendable (URL) async throws -> Void,
                freeSpace: @escaping @Sendable (URL) -> Int64?,
                isConnected: @escaping @Sendable (String) -> Bool,
                home: String = NSHomeDirectory(),
                device: LibraryPlace.Device = .current) {
        self.makeBookmark = makeBookmark
        self.resolve = resolve
        self.begin = begin
        self.end = end
        self.isReadable = isReadable
        self.facts = facts
        self.contents = contents
        self.download = download
        self.freeSpace = freeSpace
        self.isConnected = isConnected
        self.home = home
        self.device = device
    }
}

/// The right to read one measurement: its files, and the scopes that let the app read them.
///
/// The app keeps it as long as the file is open, because a reader comes back to its file long after the opening, and calls `release()`
/// when the file is closed. A forgotten one ends with its last reference.
public nonisolated final class LibraryAccess: Sendable {
    /// The file to open.
    public let url: URL
    /// The files it is read with, beside it.
    public let partners: [URL]
    private let scopes: LibraryScopes

    init(url: URL, partners: [URL] = [], scopes: LibraryScopes) {
        self.url = url
        self.partners = partners
        self.scopes = scopes
    }

    public func release() { scopes.release() }

    /// The same access, to be released once, without one of the files the lead is read with.
    func without(_ partner: URL) -> LibraryAccess { LibraryAccess(url: url, partners: partners.filter { $0 != partner }, scopes: scopes) }
}

/// Scopes begun and not yet ended. Each is ended once, however often it is released: the system counts, and an extra end would take
/// the file away from another window that has it open.
nonisolated final class LibraryScopes: @unchecked Sendable {   // `held` is only touched under the lock
    private let lock = NSLock()
    private var held: [URL] = []
    private let end: @Sendable (URL) -> Void
    private let begin: @Sendable (URL) -> Bool

    init(_ system: LibrarySystem) {
        begin = system.begin
        end = system.end
    }

    func hold(_ url: URL) {
        guard begin(url) else { return }
        lock.withLock { held.append(url) }
    }

    func release() {
        let urls = lock.withLock {
            defer { held = [] }
            return held
        }
        for url in urls.reversed() { end(url) }
    }

    deinit { release() }
}
