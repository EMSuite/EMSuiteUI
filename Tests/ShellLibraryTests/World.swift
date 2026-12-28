//
//  World.swift
//  A stand-in for the system under the library: files that can be moved, deleted, put on a disk that is taken out or into iCloud, and the
//  sandbox's rule that a file is read only while a scope that reaches it is held. It counts every scope begun and ended.
//

import Foundation
@testable import ShellLibrary

nonisolated final class World: @unchecked Sendable {   // everything under the lock
    struct Item { var facts: LibraryFacts; var isOpenToAll = false }

    private let lock = NSLock()
    private var items: [String: Item] = [:]
    /// Where a bookmark's file has gone: bookmarks follow moved files.
    private var moves: [String: String] = [:]
    private var stale: Set<String> = []
    private var held: [String: Int] = [:]
    private var grants: Set<String> = []
    private var disks: Set<String> = []
    private(set) var downloads: [String] = []
    private(set) var extraEnds = 0
    var free: Int64 = 1_000_000_000_000
    var downloadError: (any Error)?
    /// A download waits here until the test lets it go on.
    var gate: AsyncStream<Void>?
    /// A folder is listed from Z to A.
    var listsBackwards = false
    let device: LibraryPlace.Device
    let home: String

    init(device: LibraryPlace.Device = .iPad, home: String = "/var/mobile/Containers/Data/Application/A1") {
        self.device = device
        self.home = home
    }

    func add(_ path: String, bytes: Int64 = 1000, modified: Date? = nil, elsewhere: Bool = false, openToAll: Bool = false) {
        lock.withLock {
            items[path] = Item(facts: LibraryFacts(bytes: bytes, modified: modified, isElsewhere: elsewhere), isOpenToAll: openToAll)
            var folder = LibraryPath.folder(of: path)
            while folder != "/", items[folder] == nil {
                items[folder] = Item(facts: LibraryFacts(isFolder: true), isOpenToAll: openToAll)
                folder = LibraryPath.folder(of: folder)
            }
        }
    }

    /// The person picks these: the URLs carry a scope from now on.
    func pick(_ paths: String...) -> [URL] {
        lock.withLock { grants.formUnion(paths) }
        return paths.map { path in scoped(path, isFolder: lock.withLock { items[path]?.facts.isFolder == true }) }
    }

    /// On an iPad the access is in the URL that was picked or resolved: one made from the same path has none. The query tells them apart here.
    private func scoped(_ path: String, isFolder: Bool) -> URL {
        let url = URL(fileURLWithPath: path, isDirectory: isFolder)
        return device == .iPad ? URL(string: url.absoluteString + "?scope")! : url
    }

    func move(_ path: String, to new: String) {
        lock.withLock { items[new] = items.removeValue(forKey: path); moves[path] = new }
    }

    /// Renames a folder with everything in it.
    func moveFolder(_ folder: String, to new: String) {
        lock.withLock {
            for path in items.keys where LibraryPath.isInside(path, folder: folder) {
                let there = new + path.dropFirst(folder.count)
                items[there] = items.removeValue(forKey: path)
                moves[path] = there
            }
        }
    }

    func delete(_ path: String) { lock.withLock { _ = items.removeValue(forKey: path) } }
    func makeStale(_ path: String) { lock.withLock { _ = stale.insert(path) } }
    func connect(_ disk: String) { lock.withLock { _ = disks.insert(disk) } }

    /// The app ends: no scope is held and no picked URL is good any more. Bookmarks are.
    func restart() { lock.withLock { held = [:]; grants = [] } }

    var openScopes: Int { lock.withLock { held.values.reduce(0, +) } }
    func isHeld(_ path: String) -> Bool { lock.withLock { reaches(path) } }

    private func reaches(_ path: String) -> Bool {
        items[path]?.isOpenToAll == true || held.contains { $0.value > 0 && LibraryPath.isInside(path, folder: $0.key) }
    }

    var system: LibrarySystem {
        LibrarySystem(
            makeBookmark: { [self] url in
                try lock.withLock {
                    let path = plain(url)
                    guard items[path] != nil, reaches(path) else { throw CocoaError(.fileReadNoPermission) }
                    stale.remove(path)
                    return Data(path.utf8)
                }
            },
            resolve: { [self] data in
                try lock.withLock {
                    let old = String(decoding: data, as: UTF8.self), path = moves[old] ?? old
                    guard items[path] != nil else { throw CocoaError(.fileNoSuchFile) }
                    grants.insert(path)
                    return (scoped(path, isFolder: items[path]!.facts.isFolder), stale.contains(old))
                }
            },
            begin: { [self] url in
                lock.withLock {
                    guard grants.contains(plain(url)), device == .mac || url.query() == "scope" else { return false }
                    held[plain(url), default: 0] += 1
                    return true
                }
            },
            end: { [self] url in
                lock.withLock {
                    if held[plain(url), default: 0] > 0 { held[plain(url)]! -= 1 } else { extraEnds += 1 }
                }
            },
            isReadable: { [self] url in lock.withLock { items[plain(url)] != nil && reaches(plain(url)) } },
            facts: { [self] url in
                try lock.withLock {
                    guard let item = items[plain(url)], device == .mac || reaches(plain(url)) else { throw CocoaError(.fileReadNoSuchFile) }
                    return item.facts
                }
            },
            contents: { [self] folder in
                try lock.withLock {
                    let path = plain(folder)
                    guard items[path]?.facts.isFolder == true else { throw CocoaError(.fileReadNoSuchFile) }
                    guard reaches(path) else { throw CocoaError(.fileReadNoPermission) }
                    return items.filter { LibraryPath.folder(of: $0.key) == path && $0.key != path }
                        .sorted { listsBackwards ? $0.key > $1.key : $0.key < $1.key }
                        .map { (URL(fileURLWithPath: $0.key, isDirectory: $0.value.facts.isFolder), $0.value.facts) }
                }
            },
            download: { [self] url in
                if let gate { for await _ in gate { break } }
                try Task.checkCancellation()
                if let downloadError { throw downloadError }
                lock.withLock { items[plain(url)]?.facts.isElsewhere = false; downloads.append(plain(url)) }
            },
            freeSpace: { [self] _ in free },
            isConnected: { [self] name in lock.withLock { disks.contains(name) } },
            home: home, device: device)
    }

    private func plain(_ url: URL) -> String { LibraryPath.plain(url.path(percentEncoded: false)) }
}
