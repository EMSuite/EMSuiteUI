//
//  LibraryEntry.swift
//  Role: one file, example or folder as the library shows it, whether as a row or as a card: plain values made from the model, so both forms say
//        the same thing and a picture test can draw any state.
//

import Foundation

public nonisolated struct LibraryEntry: Identifiable, Hashable, Sendable {
    public enum Picture: Hashable, Sendable {
        /// The library's own, read again when `version` goes up.
        case kept(UUID, version: Int)
        case bundled(URL)
        /// Of something the app keeps itself, read again when `version` goes up.
        case own(URL, version: Int)
        /// An SF Symbol where there is no picture.
        case symbol(String)
    }

    /// A UUID for a file or an example, the file's URL inside a folder.
    public enum ID: Hashable, Sendable { case known(UUID), url(URL) }

    public var id: ID
    public var name: String
    /// "TEM image · Yesterday", or what the file is doing.
    public var line: String
    public var place: String?
    public var picture: Picture
    public var pictureIsCurve = false
    public var isOpen = false
    /// On its way in: the picture shows a spinner and the row a Stop button.
    public var isWorking = false
    public var isElsewhere = false
    public var problem: LibraryProblem?

    public init(id: ID, name: String, line: String, place: String? = nil, picture: Picture, pictureIsCurve: Bool = false, isOpen: Bool = false,
                isWorking: Bool = false, isElsewhere: Bool = false, problem: LibraryProblem? = nil) {
        self.id = id
        self.name = name
        self.line = line
        self.place = place
        self.picture = picture
        self.pictureIsCurve = pictureIsCurve
        self.isOpen = isOpen
        self.isWorking = isWorking
        self.isElsewhere = isElsewhere
        self.problem = problem
    }

    /// Everything VoiceOver says of it, in one breath.
    public var spoken: String {
        var line = line
        if isElsewhere { line += " · not on this device" }
        if isOpen { line += " · " + LibraryWords.isOpen }
        return LibraryWords.spoken(name: name, line: line, place: place, problem: problem?.sentence)
    }

    static func words(for stage: LibraryModel.Stage) -> String {
        switch stage {
        case .reaching: LibraryWords.looking
        case .downloading(let bytes): LibraryWords.downloading(bytes: bytes)
        case .opening: LibraryWords.opening
        }
    }

    /// A symbol for a file without a picture, by what is known of it.
    static func symbol(isCurve: Bool) -> String { isCurve ? "waveform.path.ecg" : "photo" }
}

extension LibraryModel {
    /// A remembered file, or the one on its way in.
    public func entry(for file: LibraryFile) -> LibraryEntry {
        let stage = stage(of: file.id), version = pictureVersions[file.id] ?? 0
        return LibraryEntry(id: .known(file.id), name: file.name, line: stage.map(LibraryEntry.words) ?? LibraryWords.line(for: file),
                            place: recents.places[file.id], picture: .kept(file.id, version: version), pictureIsCurve: file.pictureIsCurve,
                            isOpen: openFile == file.id, isWorking: stage != nil, problem: problems[file.id])
    }

    public func entry(for example: LibraryExample) -> LibraryEntry {
        let stage = stage(of: example.id)
        return LibraryEntry(id: .known(example.id), name: example.name, line: stage.map(LibraryEntry.words) ?? example.kind,
                            picture: example.picture.map { .bundled($0) } ?? .symbol(LibraryEntry.symbol(isCurve: example.pictureIsCurve)),
                            pictureIsCurve: example.pictureIsCurve, isOpen: openFile == example.id, isWorking: stage != nil, problem: problems[example.id])
    }

    /// A file or folder of the folder on screen. A file the library knows shows its picture and what it is doing.
    public func entry(for item: LibraryListing.Item) -> LibraryEntry {
        var entry = LibraryEntry(id: .url(item.id), name: item.name, line: LibraryWords.line(for: item),
                                 picture: .symbol(item.isFolder ? "folder" : LibraryEntry.symbol(isCurve: false)), isElsewhere: item.isElsewhere)
        guard let file = row(for: item) else { return entry }
        let known = self.entry(for: file)
        entry.picture = known.picture
        entry.pictureIsCurve = known.pictureIsCurve
        entry.isOpen = known.isOpen
        entry.isWorking = known.isWorking
        entry.problem = known.problem
        // The listing was made before the file was downloaded.
        if known.isOpen { entry.isElsewhere = false }
        if known.isWorking || !entry.isElsewhere && !file.kind.isEmpty { entry.line = known.line }
        return entry
    }
}
