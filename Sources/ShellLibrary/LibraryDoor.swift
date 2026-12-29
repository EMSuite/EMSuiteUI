//
//  LibraryDoor.swift
//  Role: the way from a picked file, or from a row of the library after a restart, to a file the app may read: which folder grants
//        reach it, where it is now, which files belong to it, which of them are not on this device. Decisions over the system's answers
//        (`LibrarySystem`), off the main actor: a disk that is asleep or a server answers when it likes.
//

import Foundation

/// Why a file can't be opened now, and with it what the row offers.
public nonisolated enum LibraryProblem: Error, Hashable, Sendable {
    /// Moved or deleted, or on a disk an iPad can't name: Find.
    case gone
    case inTrash
    /// On this disk or server, which is not connected (macOS says which).
    case notConnected(String)
    /// It is there and the app may not read it: Find gives the access again.
    case notReadable
    /// Read together with other files the app can't reach: Choose Folder. The sentence says which.
    case needsFolder(String)
    /// Its folder is open to the app and a file it is read with is not in it.
    case incomplete(String)
    /// Not enough room for the download, or the download failed.
    case notDownloaded(String)
    /// The app's reader refused it, in its own words.
    case refused(String)
    /// The app's reader refused the file that Find brought: another one may be the right one.
    case notTheFile(String)

    public var sentence: String {
        switch self {
        case .gone: LibraryWords.gone
        case .inTrash: LibraryWords.inTrash
        case .notConnected(let volume): LibraryWords.notConnected(volume: volume)
        case .notReadable: LibraryWords.notReadable
        case .needsFolder(let sentence), .incomplete(let sentence), .notDownloaded(let sentence), .refused(let sentence),
             .notTheFile(let sentence): sentence
        }
    }

    /// What helps: another place for the file, the folder of its set, or trying again.
    public enum Remedy: Sendable { case find, chooseFolder, tryAgain }

    public var remedy: Remedy {
        switch self {
        case .gone, .inTrash, .notReadable, .notTheFile: .find
        case .needsFolder: .chooseFolder
        case .notConnected, .incomplete, .notDownloaded, .refused: .tryAgain
        }
    }
}

nonisolated struct LibraryDoor: Sendable {
    let system: LibrarySystem
    let sets: [LibraryFileSet]

    /// A file the app may read now, or as soon as `elsewhere` is downloaded.
    struct Reached: Sendable {
        var access: LibraryAccess
        /// The entry as it is now: moved, its bookmarks made again.
        var file: LibraryFile
        var elsewhere: [URL]
        /// The bytes of `elsewhere`; nil when the service does not say.
        var bytesToLoad: Int64?
    }

    /// More files than this are reached again through their folder, not one by one. Up to here each has its own bookmark, also when its folder
    /// is remembered: the folder may leave the list before the file does.
    static let partnerBookmarkLimit = 100

    // MARK: Picked files

    /// Files the person has just picked, or a row of an opened folder. `id` keeps an entry that is found again.
    @concurrent
    func reach(_ pick: LibraryPick, folders: [LibraryFolder], id: UUID = UUID(), opened: Date? = nil) async throws -> Reached {
        let scopes = LibraryScopes(system)
        holdFolders(around: [pick.url], of: folders, in: scopes)
        for url in pick.all { scopes.hold(url) }
        let whole = try complete(pick)
        let stored = LibraryFile(id: id, path: LibraryPath.stored(whole.url.path(percentEncoded: false), home: system.home), bookmark: nil, opened: opened)
        return try reached(whole, file: stored, scopes: scopes, renew: true)
    }

    // MARK: Rows of the library

    @concurrent
    func reach(_ file: LibraryFile, folders: [LibraryFolder]) async throws -> Reached {
        let scopes = LibraryScopes(system)
        let old = URL(fileURLWithPath: LibraryPath.full(file.path, home: system.home))
        var isStale = file.bookmark == nil
        var url: URL
        if let resolved = file.bookmark.flatMap({ try? system.resolve($0) }) {
            url = resolved.url
            isStale = isStale || resolved.isStale
        } else {
            // The bookmark leads nowhere. The path may still: the app's own folder after an update, a file written anew under its name.
            url = old
            isStale = true
        }
        // A folder that was renamed has its files along: they are elsewhere now, and it is not where the list says.
        let hasMoved = stored(url) != file.path
        holdFolders(around: [old, url], of: folders, in: scopes, evenMoved: hasMoved)
        scopes.hold(url)
        if LibraryPath.isInTrash(url.path(percentEncoded: false)) {
            // Saved again under its name, and the old one thrown away: the new one is meant.
            guard canUse(old) else { throw LibraryProblem.inTrash }
            url = old
            isStale = true
        }
        let path = url.path(percentEncoded: false)
        guard (try? system.facts(url)) != nil else {
            if let volume = LibraryPath.volume(of: path), !system.isConnected(volume) { throw LibraryProblem.notConnected(volume) }
            throw LibraryProblem.gone
        }
        var pick = LibraryPick(url: url)
        for partner in file.partners {
            // A set that was moved as a whole: its files are beside the first one, wherever that is now.
            let beside = url.deletingLastPathComponent().appending(path: LibraryPath.name(partner.path))
            var there = beside
            if let resolved = partner.bookmark.flatMap({ try? system.resolve($0) }) {
                // One in the Trash was replaced: the file beside the lead is meant, never the old one.
                let isInTrash = LibraryPath.isInTrash(resolved.url.path(percentEncoded: false))
                if !isInTrash { there = resolved.url }
                isStale = isStale || resolved.isStale || isInTrash
            }
            scopes.hold(there)
            if canUse(there) {
                pick.partners.append(there)
            } else if !opensWithout(there, lead: url) {
                pick.missing.append(LibraryPath.name(partner.path))
            }
        }
        return try reached(try complete(pick), file: file, scopes: scopes, renew: isStale)
    }

    // MARK: The parts of both

    private func opensWithout(_ partner: URL, lead: URL) -> Bool {
        sets.contains { $0.opens(lead.pathExtension.lowercased(), without: partner.pathExtension.lowercased()) }
    }

    /// Begins the access of every remembered folder around one of `urls`. A folder that is not around them by its remembered path is asked
    /// where it is now only with `evenMoved`: each asking may wait for a disk.
    private func holdFolders(around urls: [URL], of folders: [LibraryFolder], in scopes: LibraryScopes, evenMoved: Bool = false) {
        let paths = urls.map(stored)
        for folder in folders where evenMoved || paths.contains(where: { LibraryPath.isInside($0, folder: folder.path) }) {
            guard let bookmark = folder.bookmark, let resolved = try? system.resolve(bookmark) else { continue }
            guard paths.contains(where: { LibraryPath.isInside($0, folder: stored(resolved.url)) }) else { continue }
            scopes.hold(resolved.url)
        }
    }

    /// Adds the files of the pick's set that lie beside it, where the app may list the folder. On an iPad a picked file's folder is
    /// closed to the app: then what is missing is asked for. On the Mac the app's own opening knows the ways to a file of the same name.
    private func complete(_ pick: LibraryPick) throws -> LibraryPick {
        let ext = pick.url.pathExtension.lowercased()
        guard !pick.missing.isEmpty || sets.contains(where: { ($0.leads + $0.others).contains(ext) }) else { return pick }
        var pick = pick, isListed = false
        let folder = pick.url.deletingLastPathComponent()
        if let beside = try? system.contents(folder) {
            let own = LibraryPath.plain(pick.url.path(percentEncoded: false))
            let groups = LibraryGrouping.picks(from: beside.filter { !$0.facts.isFolder }.map(\.url), sets: sets, inFolder: true)
            // The measurement this file leads, before one it is only read with; of those, the one of its own name (run.hdr is run.mib's first,
            // and also run1.mib's).
            let readWith = sets.contains { $0.alone.contains(ext) } ? [] : groups.filter { $0.partners.contains { LibraryPath.plain($0.path(percentEncoded: false)) == own } }
            let name = pick.url.deletingPathExtension().lastPathComponent.lowercased()
            let whole = groups.first { LibraryPath.plain($0.url.path(percentEncoded: false)) == own }
                ?? readWith.first { $0.url.deletingPathExtension().lastPathComponent.lowercased() == name } ?? readWith.first
            if let whole {
                // The app is handed the URLs the person picked where there are any: those carry the access.
                let picked = Dictionary(pick.all.map { (LibraryPath.plain($0.path(percentEncoded: false)), $0) }, uniquingKeysWith: { first, _ in first })
                var urls = whole.all.map { picked[LibraryPath.plain($0.path(percentEncoded: false))] ?? $0 }
                // What was picked with it stays with it (an EMPAD header and data of another name).
                urls += pick.partners.filter { !urls.contains($0) }
                isListed = urls.allSatisfy(canUse)
                if isListed { pick = LibraryPick(url: urls[0], partners: Array(urls.dropFirst()), missing: whole.missing) }
            }
        }
        if !pick.missing.isEmpty, system.device == .iPad {
            let name = LibraryPath.name(pick.url.path(percentEncoded: false))
            // Asked for once: with the folder open, a file that is not there is not there.
            throw isListed ? LibraryProblem.incomplete(LibraryWords.lacksPartners(of: name, missing: pick.missing))
                : LibraryProblem.needsFolder(LibraryWords.needsPartners(of: name, missing: pick.missing))
        }
        return pick
    }

    /// The app may read it, or will once it is downloaded.
    private func canUse(_ url: URL) -> Bool {
        guard let facts = try? system.facts(url) else { return false }
        return facts.isElsewhere || system.isReadable(url)
    }

    private func reached(_ pick: LibraryPick, file: LibraryFile, scopes: LibraryScopes, renew: Bool) throws -> Reached {
        guard let facts = try? system.facts(pick.url) else { throw LibraryProblem.gone }
        guard facts.isElsewhere || system.isReadable(pick.url) else { throw LibraryProblem.notReadable }
        let partners = pick.partners.map { (url: $0, facts: try? system.facts($0)) }
        var file = file
        let moved = file.path != stored(pick.url) || file.partners.map(\.path) != partners.map { stored($0.url) }
        file.path = stored(pick.url)
        file.modified = facts.modified
        // try? OK: without a bookmark the row is there after a restart and asks for the file once.
        if renew || moved {
            file.bookmark = (try? system.makeBookmark(pick.url)) ?? file.bookmark
            let single = partners.count <= Self.partnerBookmarkLimit
            file.partners = partners.map { LibraryFile.Partner(path: stored($0.url), bookmark: single ? try? system.makeBookmark($0.url) : nil) }
        }
        let all = [(url: pick.url, facts: Optional(facts))] + partners
        let sizes = all.compactMap { $0.facts?.bytes }
        file.bytes = sizes.isEmpty ? nil : sizes.reduce(0, +)
        let elsewhere = all.filter { $0.facts?.isElsewhere == true }
        let known = elsewhere.compactMap { $0.facts?.bytes }
        return Reached(access: LibraryAccess(url: pick.url, partners: pick.partners, scopes: scopes), file: file, elsewhere: elsewhere.map(\.url),
                       bytesToLoad: elsewhere.isEmpty || known.count < elsewhere.count ? nil : known.reduce(0, +))
    }

    private func stored(_ url: URL) -> String { LibraryPath.stored(url.path(percentEncoded: false), home: system.home) }

    // MARK: Downloads

    /// Brings what is missing to this device. The room is asked about first: a download of an hour must not end in "no space". A file the lead opens
    /// without, an SEM picture's text, is left out where it does not come (offline): the next opening asks for it again.
    @concurrent
    func fetch(_ reached: Reached) async throws -> Reached {
        guard let first = reached.elsewhere.first else { return reached }
        var reached = reached
        if let needs = reached.bytesToLoad, let free = system.freeSpace(first), free < needs {
            throw LibraryProblem.notDownloaded(LibraryWords.noSpace(needs: needs, free: free, device: system.device))
        }
        for url in reached.elsewhere {
            do {
                try await system.download(url)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try Task.checkCancellation()
                guard url != reached.access.url, opensWithout(url, lead: reached.access.url) else {
                    throw LibraryProblem.notDownloaded("The download failed: " + error.localizedDescription)
                }
                reached.access = reached.access.without(url)
            }
            try Task.checkCancellation()
        }
        return reached
    }

    // MARK: Folders

    /// `folder` with a bookmark, made while its access is held.
    @concurrent
    func remembered(_ folder: URL) async -> LibraryFolder {
        let scopes = LibraryScopes(system)
        scopes.hold(folder)
        defer { scopes.release() }
        return LibraryFolder(path: stored(folder), bookmark: try? system.makeBookmark(folder))
    }

    /// Where a remembered folder is now, its access held in `scopes`.
    @concurrent
    func reach(_ folder: LibraryFolder, scopes: LibraryScopes) async throws -> (url: URL, folder: LibraryFolder) {
        var folder = folder
        let old = URL(fileURLWithPath: LibraryPath.full(folder.path, home: system.home), isDirectory: true)
        let resolved = folder.bookmark.flatMap { try? system.resolve($0) }
        let url = resolved?.url ?? old
        scopes.hold(url)
        let path = url.path(percentEncoded: false)
        guard !LibraryPath.isInTrash(path) else { throw LibraryProblem.inTrash }
        guard (try? system.facts(url)) != nil else {
            if let volume = LibraryPath.volume(of: path + "/."), !system.isConnected(volume) { throw LibraryProblem.notConnected(volume) }
            throw LibraryProblem.gone
        }
        if resolved?.isStale != false { folder.bookmark = (try? system.makeBookmark(url)) ?? folder.bookmark }
        folder.path = stored(url)
        return (url, folder)
    }

    /// The file's name as it is now: a bookmark follows a file that was renamed.
    @concurrent
    func name(of file: LibraryFile) async -> String {
        guard let url = file.bookmark.flatMap({ try? system.resolve($0) })?.url, !LibraryPath.isInTrash(url.path(percentEncoded: false)) else { return file.name }
        return url.lastPathComponent
    }

    /// Whether `folder` holds a file of this name, in any case.
    @concurrent
    func holds(_ folder: URL, name: String) async -> URL? {
        let scopes = LibraryScopes(system)
        scopes.hold(folder)
        defer { scopes.release() }
        return (try? system.contents(folder))?.first { $0.url.lastPathComponent.caseInsensitiveCompare(name) == .orderedSame }?.url
    }

    /// What a folder has for this app: its folders, then its measurements, each by name as Finder and Files sort them.
    @concurrent
    func list(_ folder: URL, extensions: Set<String>) async throws -> LibraryListing {
        let found = try system.contents(folder)
        try Task.checkCancellation()
        let facts = Dictionary(found.map { ($0.url, $0.facts) }, uniquingKeysWith: { first, _ in first })
        // Every file goes into the grouping: a `.hdr` is no file the app opens by itself, and belongs to one it does.
        let picks = LibraryGrouping.picks(from: found.filter { !$0.facts.isFolder }.map(\.url), sets: sets, inFolder: true)
        var items = found.filter(\.facts.isFolder).map { LibraryListing.Item(pick: LibraryPick(url: $0.url), isFolder: true, modified: $0.facts.modified) }
        items += picks.filter { extensions.contains($0.url.pathExtension.lowercased()) }.map { pick in
            let own = pick.all.compactMap { facts[$0] }
            let sizes = own.compactMap(\.bytes)
            return LibraryListing.Item(pick: pick, isFolder: false, bytes: sizes.isEmpty ? nil : sizes.reduce(0, +), modified: own.first?.modified,
                                       isElsewhere: own.contains(where: \.isElsewhere))
        }
        items.sort { a, b in
            a.isFolder == b.isFolder ? a.name.localizedStandardCompare(b.name) == .orderedAscending : a.isFolder
        }
        return LibraryListing(url: folder, items: Array(items.prefix(LibraryListing.limit)), isCut: items.count > LibraryListing.limit)
    }
}

/// What a folder holds that the app opens.
public nonisolated struct LibraryListing: Sendable, Hashable {
    public struct Item: Sendable, Hashable, Identifiable {
        public var pick: LibraryPick
        public var isFolder: Bool
        public var bytes: Int64?
        public var modified: Date?
        public var isElsewhere: Bool

        init(pick: LibraryPick, isFolder: Bool, bytes: Int64? = nil, modified: Date? = nil, isElsewhere: Bool = false) {
            self.pick = pick
            self.isFolder = isFolder
            self.bytes = bytes
            self.modified = modified
            self.isElsewhere = isElsewhere
        }

        public var id: URL { pick.url }
        public var name: String { pick.url.lastPathComponent }
    }

    public var url: URL
    public var items: [Item]
    /// There were more than `limit`.
    public var isCut: Bool

    /// Rows a person can still look through; a folder with more is one to search in Files.
    public static let limit = 2000
}
