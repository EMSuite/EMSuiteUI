//
//  LibraryModel.swift
//  Role: what the library is doing: the file on its way in (downloading, opening), what is the matter with a row, the folder being looked
//        through. Every way to a file goes through here, the picker, a drop, Open With, a row: `open(_:)`. The app gives one closure that
//        opens a file and says what it was.
//

import Foundation
import Observation

/// What the app says of a file it has opened.
public nonisolated struct LibraryOpened: Sendable {
    /// In the app's words: "TEM image", "Diffraction pattern", "EBSD scan".
    public var kind: String
    /// The file's picture for the library as PNG, where the app has a better one than the first frame (a map, a virtual image).
    public var picture: LibraryPicture?

    public init(kind: String, picture: LibraryPicture? = nil) {
        self.kind = kind
        self.picture = picture
    }
}

public nonisolated struct LibraryPicture: Sendable, Hashable {
    public var png: Data
    /// A curve (a spectrum) is shown whole; a picture fills its frame.
    public var isCurve: Bool

    public init(png: Data, isCurve: Bool = false) {
        self.png = png
        self.isCurve = isCurve
    }
}

/// Thrown by the app's opening when a file turns out to be read with others that only its folder reaches (an EMPAD header naming
/// another file). The row then offers Choose Folder.
public nonisolated struct LibraryNeedsFolder: Error, Sendable {
    public var sentence: String
    public init(_ sentence: String) { self.sentence = sentence }
}

/// Data that comes with the app, or that it computes: something to look at on the first launch.
public struct LibraryExample: Identifiable {
    public nonisolated let id: UUID
    public var name: String
    /// What it is, in the words of the rows: "Diffraction pattern".
    public var kind: String
    /// Its picture in the app's bundle (PNG or JPEG).
    public var picture: URL?
    public var pictureIsCurve: Bool
    /// Opens it and returns once it is on screen.
    public var open: @MainActor () async throws -> Void

    public init(name: String, kind: String, picture: URL?, pictureIsCurve: Bool = false, open: @escaping @MainActor () async throws -> Void) {
        id = UUID()
        self.name = name
        self.kind = kind
        self.picture = picture
        self.pictureIsCurve = pictureIsCurve
        self.open = open
    }
}

/// The app's side of the library.
public struct LibraryHost {
    /// Opens a file and returns once it is on screen. The app keeps the access while the file is open and releases it at the close.
    /// Throws what is wrong in words a person can use; `CancellationError` when the person stopped it.
    public var open: @MainActor (LibraryAccess) async throws -> LibraryOpened
    /// Files picked together are all opened (the Mac, a tab each). Without it the first is opened and the others wait in the library.
    /// Such an app may have several windows: it is also asked to open the file it shows already, and brings its window to the front.
    public var opensSeveral: Bool
    /// The picture of a file the app gave none for; nil where there is none. Runs off the main actor.
    public var picture: @Sendable (URL) async -> LibraryPicture?

    public init(opensSeveral: Bool = false, picture: @escaping @Sendable (URL) async -> LibraryPicture? = { _ in nil },
                open: @escaping @MainActor (LibraryAccess) async throws -> LibraryOpened) {
        self.open = open
        self.opensSeveral = opensSeveral
        self.picture = picture
    }
}

@MainActor @Observable
public final class LibraryModel {
    public nonisolated enum Stage: Sendable, Hashable {
        /// Looking for the file: said only when it takes a while.
        case reaching
        case downloading(bytes: Int64?)
        case opening
    }

    /// A folder being looked through.
    public struct Browsing: Identifiable {
        public nonisolated enum Content: Sendable, Hashable {
            case loading
            case listed(LibraryListing)
            case failed(LibraryProblem)
        }

        public let id = UUID()
        public fileprivate(set) var name: String
        public fileprivate(set) var url: URL?
        public fileprivate(set) var content: Content = .loading
        /// The access to the folder it began with, kept while it or one of its folders is on screen.
        fileprivate let scopes: LibraryScopes
    }

    public let recents: LibraryRecents
    public let pictures: LibraryPictures?
    /// The extensions the app opens, lower case.
    public let extensions: Set<String>
    public let examples: [LibraryExample]
    /// The app's own folder on an iPad ("On My iPad › the app"), where files arrive by cable or AirDrop. It needs no permission.
    public let ownFolder: URL?

    /// Picked files that are not in the list yet; they stand above the others while they open, or while something is the matter with them.
    public private(set) var newcomers: [LibraryFile] = []
    public private(set) var working: (id: UUID, stage: Stage)?
    public private(set) var problems: [UUID: LibraryProblem] = [:]
    /// The file or the example the app shows now. The app clears it when it closes it.
    public var openFile: UUID?
    /// Counts up whenever a chosen file is on screen, one that was there already included: a panel over the picture has done its work.
    public private(set) var timesShown = 0
    /// Counts up whenever something is the matter with a file: a panel that is closed comes back to say it.
    public private(set) var timesFailed = 0
    /// The way into the folder on screen, the folder it began with first; empty while the files are shown.
    public private(set) var path: [Browsing] = []
    /// Counts up when a file's picture is made anew, so a view reads it again.
    public private(set) var pictureVersions: [UUID: Int] = [:]

    @ObservationIgnored private let host: LibraryHost
    @ObservationIgnored private let door: LibraryDoor
    @ObservationIgnored private var task: Task<Void, Never>?
    /// The newest opening: what an older one still brings in is dropped.
    @ObservationIgnored private var turn = 0
    /// The app's own opening. It is never overlapped: the next one waits until it has ended.
    @ObservationIgnored private var hostCall: Task<Void, Never>?
    @ObservationIgnored private var listing: Task<Void, Never>?
    /// The name a row's file was found under, until it has opened: Choose Folder looks for that one, not for the old name.
    @ObservationIgnored private var foundNames: [UUID: String] = [:]
    /// A row's file as it was reached, until it has opened. Trying again starts from this: its bookmark is the access the person gave.
    @ObservationIgnored private var attempts: [UUID: LibraryFile] = [:]

    public init(recents: LibraryRecents, pictures: LibraryPictures? = nil, extensions: Set<String>, sets: [LibraryFileSet], system: LibrarySystem,
                ownFolder: URL? = nil, examples: [LibraryExample] = [], host: LibraryHost) {
        self.recents = recents
        self.pictures = pictures
        self.extensions = Set(extensions.map { $0.lowercased() })
        self.ownFolder = ownFolder
        self.examples = examples
        self.host = host
        door = LibraryDoor(system: system, sets: sets)
        pictures?.keepOnly(Set(recents.files.map(\.id)))
        recents.onForget = { pictures?.remove($0) }
    }

    /// The rows: the newcomers, then the remembered files.
    public var rows: [LibraryFile] { newcomers + recents.files }

    /// The library's row for a file of the folder on screen, if there is one: it says what the file is doing and what is the matter with it.
    public func row(for item: LibraryListing.Item) -> LibraryFile? {
        guard !item.isFolder else { return nil }
        let path = LibraryPath.stored(item.pick.url.path(percentEncoded: false), home: door.system.home)
        return rows.first { $0.path == path }
    }

    public var isWorking: Bool { working != nil }
    public func stage(of id: UUID) -> Stage? { working?.id == id ? working?.stage : nil }

    // MARK: Opening

    /// Opens files that were picked, dropped or handed over by another app. A folder among them is looked through instead.
    @discardableResult
    public func open(_ urls: [URL]) -> Task<Void, Never>? {
        // A dropped or picked folder says so by its URL (Files, Finder and the picker end it with a slash).
        if let folder = urls.first(where: \.hasDirectoryPath) { return browse(folder) }
        // These come from elsewhere: what becomes of them is said among the files, not in the folder on screen.
        leaveFolders()
        return open(LibraryGrouping.picks(from: urls, sets: door.sets))
    }

    /// Opens a row of a folder.
    @discardableResult
    public func open(_ item: LibraryListing.Item) -> Task<Void, Never>? {
        item.isFolder ? enter(item) : open([item.pick])
    }

    private func open(_ picks: [LibraryPick]) -> Task<Void, Never>? {
        guard !picks.isEmpty else { return nil }
        return start { model, turn in
            for (index, pick) in picks.enumerated() where index == 0 || model.host.opensSeveral {
                guard model.turn == turn else { return }
                await model.run(model.entry(for: pick), turn: turn) { try await $0.reach(pick, folders: $1, id: $2.id, opened: $2.opened) }
            }
            guard model.turn == turn, !model.host.opensSeveral, picks.count > 1 else { return }
            // The app shows one file at a time: the others wait in the library, below the one that was opened.
            var waiting: [LibraryFile] = []
            for pick in picks.dropFirst().prefix(LibraryRecents.waitingLimit) {
                let entry = model.entry(for: pick)
                do {
                    let reached = try await model.door.reach(pick, folders: model.recents.folders, id: entry.id, opened: entry.opened)
                    reached.access.release()
                    guard model.turn == turn else { return }
                    var file = reached.file
                    file.kind = entry.kind
                    file.pictureIsCurve = entry.pictureIsCurve
                    waiting.append(file)
                } catch {
                    guard model.turn == turn else { return }
                    model.arrive(entry)
                    model.problems[entry.id] = Self.problem(error)
                    model.timesFailed += 1
                }
            }
            model.recents.add(waiting: waiting, below: model.openFile)
        }
    }

    /// The entry a picked file has already, or a new one.
    private func entry(for pick: LibraryPick) -> LibraryFile {
        let path = LibraryPath.stored(pick.url.path(percentEncoded: false), home: door.system.home)
        return recents.files.first { $0.path == path } ?? LibraryFile(path: path, bookmark: nil)
    }

    /// Opens a row of the library; the file the app shows already is not read again.
    @discardableResult
    public func open(_ file: LibraryFile) -> Task<Void, Never>? {
        guard host.opensSeveral || openFile != file.id || problems[file.id] != nil else { return stayHere() }
        let file = attempts[file.id] ?? file
        return start(keeping: file.id) { model, turn in await model.run(file, turn: turn) { try await $0.reach($2, folders: $1) } }
    }

    @discardableResult
    public func open(_ example: LibraryExample) -> Task<Void, Never>? {
        guard host.opensSeveral || openFile != example.id || problems[example.id] != nil else { return stayHere() }
        return start { model, turn in
            model.problems[example.id] = nil
            model.working = (example.id, .opening)
            do {
                guard try await model.hand(turn, { try await example.open() }) != nil else { return }
                model.openFile = example.id
                model.timesShown += 1
                if model.turn == turn { model.end(example.id, nil) }
            } catch {
                if model.turn == turn { model.end(example.id, error is CancellationError ? nil : Self.problem(error)) }
            }
        }
    }

    /// Back to what is on screen: what was on its way is no longer wanted.
    private func stayHere() -> Task<Void, Never>? {
        stop()
        timesShown += 1
        return nil
    }

    /// Find: the file of a row, picked again. The row keeps its place in the list and its picture.
    @discardableResult
    public func find(_ file: LibraryFile, at url: URL) -> Task<Void, Never>? {
        let pick = LibraryGrouping.picks(from: [url], sets: door.sets).first ?? LibraryPick(url: url)
        foundNames[file.id] = url.lastPathComponent
        return start(keeping: file.id) { model, turn in await model.run(file, turn: turn) { try await $0.reach(pick, folders: $1, id: $2.id, opened: $2.opened) } }
    }

    /// Choose Folder: the folder that holds the file and those it is read with. It is remembered, and the file opened.
    @discardableResult
    public func open(_ file: LibraryFile, in folder: URL) -> Task<Void, Never>? {
        start(keeping: file.id) { model, turn in
            model.begin(file, .reaching)
            let name = model.foundNames[file.id] ?? file.name
            guard let there = await model.door.holds(folder, name: name) else {
                guard model.turn == turn else { return }
                model.end(file.id, .needsFolder(LibraryWords.wrongFolder(folder.lastPathComponent, name: name)))
                return
            }
            let remembered = await model.door.remembered(folder)
            guard model.turn == turn else { return }
            model.recents.remember(remembered)
            let pick = LibraryPick(url: there)
            await model.run(file, turn: turn) { try await $0.reach(pick, folders: $1, id: $2.id, opened: $2.opened) }
        }
    }

    /// Stops the download or the opening that is running.
    public func stop() {
        turn += 1
        task?.cancel()
        hostCall?.cancel()
        if let working { end(working.id, nil) }
        newcomers.removeAll { problems[$0.id] == nil }
    }

    /// `keeping`: the row this is about. Other newcomers that could not be opened make room.
    private func start(keeping kept: UUID? = nil, _ body: @escaping @MainActor (LibraryModel, Int) async -> Void) -> Task<Void, Never> {
        stop()
        // One of several picked files may be waiting for its folder still: only a new choice of files sends them away.
        if kept == nil {
            for one in newcomers { forget(one.id) }
            newcomers = []
        }
        let turn = turn
        let task = Task { await body(self, turn) }
        self.task = task
        return task
    }

    private func begin(_ file: LibraryFile, _ stage: Stage) {
        problems[file.id] = nil
        arrive(file)
        working = (file.id, stage)
    }

    private func arrive(_ file: LibraryFile) {
        if recents.file(file.id) == nil, !newcomers.contains(where: { $0.id == file.id }) { newcomers.append(file) }
    }

    /// What the model alone knows of a file that leaves.
    private func forget(_ id: UUID) {
        newcomers.removeAll { $0.id == id }
        problems[id] = nil
        pictureVersions[id] = nil
        foundNames[id] = nil
        attempts[id] = nil
    }

    private func end(_ id: UUID, _ problem: LibraryProblem?) {
        if working?.id == id { working = nil }
        problems[id] = problem
        if problem != nil { timesFailed += 1 }
    }

    private typealias Reach = @Sendable (LibraryDoor, [LibraryFolder], LibraryFile) async throws -> LibraryDoor.Reached

    /// One file, from the row to the screen.
    private func run(_ file: LibraryFile, turn: Int, reach: Reach) async {
        begin(file, .reaching)
        do {
            var reached = try await reach(door, recents.folders, file)
            guard self.turn == turn else { return reached.access.release() }
            attempts[file.id] = reached.file
            if !reached.elsewhere.isEmpty {
                working = (file.id, .downloading(bytes: reached.bytesToLoad))
                do {
                    try await door.fetch(reached)
                } catch {
                    reached.access.release()
                    throw error
                }
                guard self.turn == turn else { return reached.access.release() }
            }
            working = (file.id, .opening)
            let access = reached.access
            let opened: LibraryOpened
            do {
                guard let answer = try await hand(turn, { try await self.host.open(access) }) else { return access.release() }
                opened = answer
            } catch {
                access.release()
                throw error
            }
            // Stopped too late: the app has the file open, so the library says so whatever came after.
            reached.file.kind = opened.kind
            reached.file.opened = Date()
            reached.file.pictureIsCurve = opened.picture?.isCurve ?? file.pictureIsCurve
            // Another file was found for this row: the old one's picture is not its picture.
            attempts[file.id] = nil
            if foundNames.removeValue(forKey: file.id) != nil, let old = recents.file(file.id),
               old.name != reached.file.name || old.bytes != nil && old.bytes != reached.file.bytes {
                pictures?.remove([file.id])
                pictureVersions[file.id, default: 0] += 1
            }
            let kept = recents.remember(reached.file)
            newcomers.removeAll { $0.id == file.id || $0.id == kept.id }
            openFile = kept.id
            problems[kept.id] = nil
            timesShown += 1
            if self.turn == turn { end(file.id, nil) }
            keepPicture(opened.picture, of: kept, at: access.url)
        } catch is CancellationError {
            if self.turn == turn {
                end(file.id, nil)
                newcomers.removeAll { $0.id == file.id }
            }
        } catch {
            if self.turn == turn { end(file.id, Self.problem(error)) }
        }
    }

    /// Hands an opening to the app once its last one has ended; nil when a newer one came meanwhile and it was not begun.
    private func hand<Answer: Sendable>(_ turn: Int, _ open: @escaping @MainActor () async throws -> Answer) async throws -> Answer? {
        await hostCall?.value
        guard self.turn == turn else { return nil }
        let call = Task { try await open() }
        hostCall = Task { _ = await withTaskCancellationHandler { await call.result } onCancel: { call.cancel() } }
        return try await call.value
    }

    static func problem(_ error: any Error) -> LibraryProblem {
        switch error {
        case let problem as LibraryProblem: problem
        case let folder as LibraryNeedsFolder: .needsFolder(folder.sentence)
        case let error as CocoaError where [.fileNoSuchFile, .fileReadNoSuchFile].contains(error.code): .gone
        case let error as CocoaError where error.code == .fileReadNoPermission: .notReadable
        default: .refused(error.localizedDescription)
        }
    }

    // MARK: Pictures

    /// Gives a file a new picture: the app calls it when a result shows the file better than its first frame.
    public func setPicture(_ picture: LibraryPicture, for id: UUID) {
        guard recents.file(id) != nil, let pictures else { return }
        // try? OK: without room for it the row keeps its sign.
        try? pictures.save(picture.png, for: id)
        recents.update(id) { $0.pictureIsCurve = picture.isCurve }
        pictureVersions[id, default: 0] += 1
    }

    /// The app's own picture, or the file's first frame, made after the file is open: a file no reader has been through yet is never
    /// read for its picture.
    private func keepPicture(_ picture: LibraryPicture?, of file: LibraryFile, at url: URL) {
        if let picture { return setPicture(picture, for: file.id) }
        // A picture that is there may be the app's own, of a result: the first frame never replaces one.
        guard let pictures, pictures.png(for: file.id) == nil else { return }
        let make = host.picture, scopes = LibraryScopes(door.system)
        scopes.hold(url)
        Task {
            let picture = await make(url)
            scopes.release()
            if let picture, pictures.png(for: file.id) == nil { setPicture(picture, for: file.id) }
        }
    }

    // MARK: The list

    /// Takes a file out of the library. The file itself is not touched.
    public func remove(_ id: UUID) {
        if working?.id == id { stop() }
        forget(id)
        recents.remove(id)
    }

    public func clear() {
        stop()
        newcomers = []
        problems = [:]
        pictureVersions = [:]
        foundNames = [:]
        attempts = [:]
        recents.clear()
    }

    // MARK: Folders

    /// Looks through a folder that was picked or dropped, and remembers it.
    @discardableResult
    public func browse(_ folder: URL) -> Task<Void, Never> {
        list(folder.lastPathComponent) { model, scopes in
            scopes.hold(folder)
            let kept = await model.door.remembered(folder)
            return (folder, kept)
        }
    }

    @discardableResult
    public func browse(_ folder: LibraryFolder) -> Task<Void, Never> {
        list(folder.name) { model, scopes in try await model.door.reach(folder, scopes: scopes) }
    }

    /// Looks through the app's own folder.
    @discardableResult
    public func browseOwnFolder() -> Task<Void, Never>? {
        guard let ownFolder else { return nil }
        return list(LibraryWords.ownFolder(device: door.system.device)) { _, _ in (ownFolder, nil) }
    }

    private func enter(_ item: LibraryListing.Item) -> Task<Void, Never>? {
        guard let scopes = path.last?.scopes else { return browse(item.pick.url) }
        return show(Browsing(name: item.name, url: item.pick.url, scopes: scopes)) { _ in item.pick.url }
    }

    /// Back to the folder before, or to the files.
    public func back() {
        listing?.cancel()
        if !path.isEmpty { path.removeLast() }
    }

    public func leaveFolders() {
        listing?.cancel()
        path = []
    }

    /// Reads the folder on screen again: a file may have arrived.
    @discardableResult
    public func refresh() -> Task<Void, Never>? {
        guard let last = path.last, let url = last.url else { return nil }
        return read(last.id) { _ in url }
    }

    private typealias Arrive = @MainActor (LibraryModel, LibraryScopes) async throws -> (url: URL, folder: LibraryFolder?)

    private func list(_ name: String, arrive: @escaping Arrive) -> Task<Void, Never> {
        let scopes = LibraryScopes(door.system)
        path = []
        return show(Browsing(name: name, scopes: scopes)) { model in
            let (url, folder) = try await arrive(model, scopes)
            if let folder { model.recents.remember(folder) }
            return url
        }
    }

    private func show(_ browsing: Browsing, url: @escaping @MainActor (LibraryModel) async throws -> URL) -> Task<Void, Never> {
        path.append(browsing)
        return read(browsing.id, url: url)
    }

    private func read(_ id: UUID, url: @escaping @MainActor (LibraryModel) async throws -> URL) -> Task<Void, Never> {
        listing?.cancel()
        let task = Task {
            let content: Browsing.Content
            var found: URL?
            do {
                let url = try await url(self)
                found = url
                content = .listed(try await door.list(url, extensions: extensions))
            } catch {
                content = .failed(Self.problem(error))
            }
            guard !Task.isCancelled, let index = path.firstIndex(where: { $0.id == id }) else { return }
            path[index].url = found ?? path[index].url
            path[index].content = content
        }
        listing = task
        return task
    }
}
