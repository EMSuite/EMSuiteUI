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
    /// What the app made of the file and keeps itself (`LibraryShelf`): an opened `.emsim` is a simulation of the app's own from then on. The file has
    /// been read, gets no row, and the access to it is given back.
    public var kept: UUID?

    public init(kind: String, picture: LibraryPicture? = nil, kept: UUID? = nil) {
        self.kind = kind
        self.picture = picture
        self.kept = kept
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
    public var picture: @concurrent @Sendable (URL) async -> LibraryPicture?

    public init(opensSeveral: Bool = false, picture: @escaping @concurrent @Sendable (URL) async -> LibraryPicture? = { _ in nil },
                open: @escaping @MainActor (LibraryAccess) async throws -> LibraryOpened) {
        self.open = open
        self.opensSeveral = opensSeveral
        self.picture = picture
    }
}

/// What the library asks of the panel it stands in: to come, because there is something to see or to say, or to leave the file to the person.
public nonisolated struct LibraryPanelWish: Sendable, Hashable {
    let number: Int
    public let isShown: Bool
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
    /// What the app keeps itself beside the files; nil in an app that has nothing of the kind.
    public let shelf: LibraryShelf?

    /// Picked files that are not in the list yet; they stand above the others while they open, or while something is the matter with them.
    public private(set) var newcomers: [LibraryFile] = []
    public private(set) var working: (id: UUID, stage: Stage)?
    public private(set) var problems: [UUID: LibraryProblem] = [:]
    /// Removed a moment ago: Undo stands in the place of each.
    public private(set) var removed: [LibraryRemoved] = []
    /// The file, the example or the app's own thing the app shows now. The app clears it when it closes it.
    public var openFile: UUID?
    /// The newest wish for each window's panel; under nil, for all of them, where the app did not say which window a file came through.
    private var wishes: [UUID?: LibraryPanelWish] = [:]
    /// The way into the folder on screen, the folder it began with first; empty while the files are shown.
    public private(set) var path: [Browsing] = []
    /// Counts up when a file's picture is made anew, so a view reads it again.
    public private(set) var pictureVersions: [UUID: Int] = [:]

    /// The button for a new one of the shelf's: what it is doing, and what went wrong, stand under this id.
    @ObservationIgnored let newOne = UUID()
    @ObservationIgnored private let host: LibraryHost
    @ObservationIgnored private let door: LibraryDoor
    @ObservationIgnored private var task: Task<Void, Never>?
    /// The newest opening: what an older one still brings in is dropped.
    @ObservationIgnored private var turn = 0
    /// Counts up at Remove All: files that were still being looked for are not put back.
    @ObservationIgnored private var timesCleared = 0
    /// The window the next choice comes from, and the one the running opening came from.
    @ObservationIgnored private var window: UUID?
    @ObservationIgnored private var openingWindow: UUID?
    /// What was the matter with the file on its way in before it was tried again: Stop brings it back.
    @ObservationIgnored private var problemBefore: LibraryProblem?
    /// The app's own opening. It is never overlapped: the next one waits until it has ended.
    @ObservationIgnored private var hostCall: Task<Void, Never>?
    @ObservationIgnored private var listing: Task<Void, Never>?
    /// The name of the file Find brought for a row, until it has opened: Choose Folder looks for that one, not for the old name.
    @ObservationIgnored private var foundNames: [UUID: String] = [:]
    /// A row's file as it was reached, until it has opened. Trying again starts from this: its bookmark is the access the person gave.
    @ObservationIgnored private var attempts: [UUID: LibraryFile] = [:]

    public init(recents: LibraryRecents, pictures: LibraryPictures? = nil, extensions: Set<String>, sets: [LibraryFileSet], system: LibrarySystem,
                ownFolder: URL? = nil, examples: [LibraryExample] = [], shelf: LibraryShelf? = nil, host: LibraryHost) {
        self.recents = recents
        self.pictures = pictures
        self.extensions = Set(extensions.map { $0.lowercased() })
        self.ownFolder = ownFolder
        self.examples = examples
        self.shelf = shelf
        self.host = host
        door = LibraryDoor(system: system, sets: sets)
        // Pictures of a list that can't be read now belong to files all the same.
        if recents.isLoaded { pictures?.keepOnly(Set(recents.files.map(\.id))) }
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

    // MARK: The panel

    /// The newest wish for the panel of `window`. A file that has opened sends away the panel it was chosen in, and no other window's.
    public func panelWish(for window: UUID?) -> LibraryPanelWish? {
        [wishes[window], wishes[nil]].compactMap(\.self).max { $0.number < $1.number }
    }

    /// For a panel that has just come on screen: the last choice in its window left a file with something the matter.
    func hasMoreToSay(in window: UUID) -> Bool { wishes[window]?.isShown == true && !isWorking && !problems.isEmpty }

    private func wish(_ isShown: Bool, in window: UUID?) {
        let last = wishes.values.map(\.number).max() ?? 0
        wishes[window] = LibraryPanelWish(number: last + 1, isShown: isShown)
    }

    /// The model for one choice made in `window`.
    func chosen(in window: UUID?) -> LibraryModel {
        self.window = window
        return self
    }

    // MARK: Opening

    /// Opens files that were picked, dropped or handed over by another app. A folder among them is looked through instead. `window` is the
    /// `libraryWindow` of the view they were dropped on: only its panel comes and goes with them.
    @discardableResult
    public func open(_ urls: [URL], from window: UUID? = nil) -> Task<Void, Never>? {
        self.window = window
        // A dropped or picked folder says so by its URL (Files, Finder and the picker end it with a slash).
        if let folder = urls.first(where: \.hasDirectoryPath) { return browse(folder) }
        // These come from elsewhere: what becomes of them is said among the files, not in the folder on screen.
        leaveFolders()
        return open(withoutStrays(LibraryGrouping.picks(from: urls, sets: door.sets)))
    }

    /// `picks` without the files that are only read with another and whose other one was not picked: a `notes.txt` beside pictures would stay as a
    /// row that never opens, or stand in the way of the pictures. Where nothing else was picked, the app says of the first what is the matter.
    private func withoutStrays(_ picks: [LibraryPick]) -> [LibraryPick] {
        let rest = picks.filter { pick in
            let ext = pick.url.pathExtension.lowercased()
            return extensions.contains(ext) || !pick.partners.isEmpty || !pick.missing.isEmpty || !door.sets.contains { $0.onlyReads(ext) }
        }
        return rest.isEmpty ? Array(picks.prefix(1)) : rest
    }

    /// Opens a row of a folder.
    @discardableResult
    public func open(_ item: LibraryListing.Item) -> Task<Void, Never>? {
        item.isFolder ? enter(item) : open([item.pick])
    }

    private func open(_ picks: [LibraryPick]) -> Task<Void, Never>? {
        guard let pick = picks.first else { return nil }
        return start { model, turn in
            let first = model.entry(for: pick)
            model.begin(first, .reaching)
            // The others stand in the library before the first one opens: Stop, or an app that refuses it, leaves them there.
            let others = await model.reachOthers(picks.dropFirst(), than: first, turn: turn)
            guard model.turn == turn else { return }
            let listed = Set(others.files.map(\.id)).intersection(model.recents.files.map(\.id))
            var opened = await model.run(first, turn: turn) { try await $0.reach(pick, folders: $1, id: $2.id, opened: $2.opened) }
            if model.host.opensSeveral {
                // The app has a window or a tab for each. Files that were read with an earlier one are open already; one that was in the list
                // and is not any more was removed meanwhile.
                for file in others.files where !opened.contains(file.path) {
                    guard model.turn == turn else { return }
                    guard !listed.contains(file.id) || model.recents.file(file.id) != nil else { continue }
                    opened.formUnion(await model.run(file, turn: turn) { try await $0.reach($2, folders: $1) })
                }
            }
            guard model.turn == turn, ([first.id] + others.files.map(\.id) + others.failed).contains(where: { model.problems[$0] != nil }) else { return }
            // One of them opened and sent the panel away; another has something to say.
            model.wish(true, in: model.openingWindow)
        }
    }

    /// Reaches the files picked with `first` and puts them in the list. A file that is read with one before it is no other file.
    private func reachOthers(_ picks: ArraySlice<LibraryPick>, than first: LibraryFile, turn: Int) async -> (files: [LibraryFile], failed: [UUID]) {
        var files: [LibraryFile] = [], failed: [UUID] = [], known = Set<String>()
        let cleared = timesCleared
        for pick in picks {
            guard host.opensSeveral || files.count + failed.count < LibraryRecents.waitingLimit else { break }
            let entry = entry(for: pick)
            guard !known.contains(entry.path) else { continue }
            do {
                let reached = try await door.reach(pick, folders: recents.folders, id: entry.id, opened: entry.opened)
                reached.access.release()
                var file = reached.file
                let paths = [file.path] + file.partners.map(\.path)
                let isNew = !known.contains(file.path) && !paths.contains(first.path)
                known.formUnion(paths)
                guard isNew else { continue }
                // The list may have the file under the name of its lead.
                file = file.inRow(of: recents.files.first { $0.path == file.path } ?? entry)
                dropPicture(ofFileReplacedBy: file)
                files.append(file)
            } catch {
                guard self.turn == turn else { continue }
                arrive(entry)
                problems[entry.id] = Self.problem(error)
                failed.append(entry.id)
            }
        }
        guard timesCleared == cleared else { return ([], []) }
        // Stopped meanwhile: they were picked all the same. Another file that was chosen since stays above them.
        recents.add(waiting: files, below: self.turn == turn ? nil : openFile)
        return (files, failed)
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
        openOwn(example.id) {
            try await example.open()
            return example.id
        }
    }

    /// Opens one the app keeps itself.
    @discardableResult
    public func open(_ item: LibraryKept) -> Task<Void, Never>? {
        guard let shelf else { return nil }
        return openOwn(item.id) {
            try await shelf.open(item.id)
            // Stopped and removed while the app was still at it.
            return shelf.items().contains { $0.id == item.id } ? item.id : nil
        }
    }

    /// Begins a new one.
    @discardableResult
    public func beginNew() -> Task<Void, Never>? {
        guard let shelf else { return nil }
        return openOwn(newOne) { try await shelf.begin() }
    }

    /// Opens what is no file. `open` returns the id of what is on screen then.
    private func openOwn(_ id: UUID, _ open: @escaping @MainActor () async throws -> UUID?) -> Task<Void, Never>? {
        guard host.opensSeveral || openFile != id || problems[id] != nil else { return stayHere() }
        return start { model, turn in
            model.problemBefore = model.problems[id]
            model.problems[id] = nil
            model.working = (id, .opening)
            do {
                guard let shown = try await model.hand(turn, open) else { return }
                model.openFile = shown
                if model.turn == turn { model.end(id, nil) }
            } catch {
                guard model.turn == turn else { return }
                if error is CancellationError { model.halt(id) } else { model.end(id, Self.ownProblem(error)) }
            }
        }
    }

    /// Back to what is on screen: what was on its way is no longer wanted.
    private func stayHere() -> Task<Void, Never>? {
        stop()
        wish(false, in: window)
        return nil
    }

    /// Find: the file of a row, picked again. The row keeps its place in the list and its picture.
    @discardableResult
    public func find(_ file: LibraryFile, at url: URL) -> Task<Void, Never>? {
        let pick = LibraryGrouping.picks(from: [url], sets: door.sets).first ?? LibraryPick(url: url)
        return start(keeping: file.id) { model, turn in
            model.foundNames[file.id] = url.lastPathComponent
            await model.run(file, turn: turn) { try await $0.reach(pick, folders: $1, id: $2.id, opened: $2.opened) }
        }
    }

    /// Choose Folder: the folder that holds the file and those it is read with. It is remembered, and the file opened.
    @discardableResult
    public func open(_ file: LibraryFile, in folder: URL) -> Task<Void, Never>? {
        start(keeping: file.id) { model, turn in
            model.begin(file, .reaching)
            let name: String
            if let found = model.foundNames[file.id] { name = found } else { name = await model.door.name(of: model.attempts[file.id] ?? file) }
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

    /// Stops the download or the opening that is running. The row is again what it was before.
    public func stop() {
        turn += 1
        task?.cancel()
        hostCall?.cancel()
        if let working { halt(working.id) }
    }

    private func halt(_ id: UUID) {
        working = nil
        problems[id] = problemBefore
        problemBefore = nil
        if foundNames.removeValue(forKey: id) != nil { attempts[id] = nil }
        for one in newcomers where problems[one.id] == nil { forget(one.id) }
    }

    /// `keeping`: the row this is about. Other newcomers that could not be opened make room.
    private func start(keeping kept: UUID? = nil, _ body: @escaping @MainActor (LibraryModel, Int) async -> Void) -> Task<Void, Never> {
        stop()
        openingWindow = window
        problems[newOne] = nil
        // One of several picked files may be waiting for its folder still: only a new choice of files sends them away.
        if kept == nil {
            for one in newcomers { forget(one.id) }
            newcomers = []
        }
        let turn = turn
        let task = Task {
            // Stopped, or another file chosen, before this one had begun.
            guard self.turn == turn else { return }
            await body(self, turn)
        }
        self.task = task
        return task
    }

    private func begin(_ file: LibraryFile, _ stage: Stage) {
        if working?.id != file.id { problemBefore = problems[file.id] }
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
        problemBefore = nil
        problems[id] = problem
        wish(problem != nil, in: openingWindow)
    }

    /// A file that Find brought and that is not the right one is not tried again: the row stands for the file it had, and offers Find.
    private func afterFinding(_ id: UUID, _ problem: LibraryProblem) -> LibraryProblem {
        guard foundNames[id] != nil else { return problem }
        switch problem {
        case .needsFolder, .notDownloaded: return problem
        default: break
        }
        foundNames[id] = nil
        attempts[id] = nil
        if case .refused(let sentence) = problem { return .notTheFile(sentence) }
        return problem
    }

    private typealias Reach = @Sendable (LibraryDoor, [LibraryFolder], LibraryFile) async throws -> LibraryDoor.Reached

    /// One file, from the row to the screen. Returns the paths it was read from, once they are known.
    @discardableResult
    private func run(_ file: LibraryFile, turn: Int, reach: Reach) async -> Set<String> {
        begin(file, .reaching)
        /// Known from here on: Stop forgets the name, and the app may finish all the same.
        let isFound = foundNames[file.id] != nil
        var paths = Set<String>()
        do {
            var reached = try await reach(door, recents.folders, file)
            guard self.turn == turn else {
                reached.access.release()
                return paths
            }
            paths = Set([reached.file.path] + reached.file.partners.map(\.path))
            reached.file.kind = file.kind
            reached.file.pictureIsCurve = file.pictureIsCurve
            attempts[file.id] = reached.file
            if !reached.elsewhere.isEmpty {
                working = (file.id, .downloading(bytes: reached.bytesToLoad))
                wish(true, in: openingWindow)
                do {
                    reached = try await door.fetch(reached)
                } catch {
                    reached.access.release()
                    throw error
                }
                guard self.turn == turn else {
                    reached.access.release()
                    return paths
                }
            }
            working = (file.id, .opening)
            let access = reached.access
            let opened: LibraryOpened
            do {
                guard let answer = try await hand(turn, { try await self.host.open(access) }) else {
                    access.release()
                    return paths
                }
                opened = answer
            } catch {
                access.release()
                throw error
            }
            if let own = opened.kept {
                access.release()
                // Also where the file had a row from before the app took such files over.
                forget(file.id)
                recents.remove(file.id)
                openFile = own
                if self.turn == turn { end(file.id, nil) }
                return paths
            }
            // Stopped too late: the app has the file open, so the library says so whatever came after.
            reached.file.kind = opened.kind
            reached.file.opened = Date()
            reached.file.pictureIsCurve = opened.picture?.isCurve ?? file.pictureIsCurve
            attempts[file.id] = nil
            foundNames[file.id] = nil
            dropPicture(ofFileReplacedBy: reached.file, isFound: isFound)
            let kept = recents.remember(reached.file)
            newcomers.removeAll { $0.id == file.id || $0.id == kept.id }
            // Files of this one that were picked by themselves and asked for its folder are open with it now.
            for one in newcomers where paths.contains(one.path) { forget(one.id) }
            openFile = kept.id
            problems[kept.id] = nil
            if self.turn == turn { end(file.id, nil) }
            keepPicture(opened.picture, of: kept, at: access.url)
        } catch is CancellationError {
            if self.turn == turn { halt(file.id) }
        } catch {
            if self.turn == turn { end(file.id, afterFinding(file.id, Self.problem(error))) }
        }
        return paths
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

    /// What the app keeps, or brings with it, is nowhere else: there is nothing to find, only to try again.
    private static func ownProblem(_ error: any Error) -> LibraryProblem {
        switch problem(error) {
        case .gone, .inTrash, .notReadable: .refused(LibraryWords.ownNotReadable)
        case let problem where problem.remedy != .tryAgain: .refused(problem.sentence)
        case let problem: problem
        }
    }

    // MARK: Pictures

    /// Another file in a row, found for it or written over it, does not keep the old one's picture.
    private func dropPicture(ofFileReplacedBy file: LibraryFile, isFound: Bool = false) {
        guard let old = recents.file(file.id) ?? recents.files.first(where: { $0.path == file.path }) else { return }
        // The same files with another size, or another date (services keep it to the second). Without the same files the size says nothing: half
        // a pair is smaller than the pair.
        let hasOtherSize = old.partners.map(\.path) == file.partners.map(\.path) && old.bytes != nil && file.bytes != nil && old.bytes != file.bytes
        let hasOtherDate = if let before = old.modified, let now = file.modified { abs(now.timeIntervalSince(before)) > 1 } else { false }
        let isRewritten = hasOtherSize || hasOtherDate
        guard isRewritten || isFound && old.name != file.name else { return }
        pictures?.remove([old.id])
        pictureVersions[old.id, default: 0] += 1
    }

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

    /// Removes one the app keeps itself. Undo stands in its place for `time`; after that it can't be brought back.
    public func remove(_ item: LibraryKept, undoFor time: Duration = .seconds(10)) {
        // On its way in it can be stopped, not removed: the app has it in its hands.
        guard let shelf, working?.id != item.id, let now = shelf.items().first(where: { $0.id == item.id }) else { return }
        forget(item.id)
        if openFile == item.id { openFile = nil }
        removed.removeAll { $0.id == item.id }
        guard let bringBack = shelf.remove(item.id) else { return }
        let one = LibraryRemoved(item: now, bringBack: bringBack)
        removed.append(one)
        Task { [weak self] in
            // try? OK: nobody cancels this one.
            try? await Task.sleep(for: time)
            self?.removed.removeAll { $0.removal == one.removal }
        }
    }

    public func undo(_ removed: LibraryRemoved) {
        guard self.removed.contains(where: { $0.removal == removed.removal }) else { return }
        self.removed.removeAll { $0.id == removed.id }
        removed.bringBack()
    }

    /// Takes all files and folders out of the library. What the app keeps itself stays: it is nowhere else.
    public func clear() {
        stop()
        timesCleared += 1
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
        // A folder that was dropped on the picture is looked through in the panel.
        wish(true, in: window)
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
