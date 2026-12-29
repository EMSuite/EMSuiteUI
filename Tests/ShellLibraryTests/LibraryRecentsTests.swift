//
//  LibraryRecentsTests.swift
//  The remembered files, their file on disk and their pictures.
//

import Foundation
import Testing
@testable import ShellLibrary

@MainActor @Suite struct LibraryRecentsTests {
    private func file(_ name: String, id: UUID = UUID()) -> LibraryFile { LibraryFile(id: id, path: "~/" + name, bookmark: Data(name.utf8), kind: "TEM image", opened: Date(timeIntervalSince1970: 1)) }

    private func folder() -> URL { FileManager.default.temporaryDirectory.appending(path: "library-\(UUID().uuidString)", directoryHint: .isDirectory) }

    @Test func theNewestIsFirstAndAFileIsThereOnce() {
        let recents = LibraryRecents(device: .mac)
        let a = recents.remember(file("a.dm4"))
        recents.remember(file("b.dm4"))
        let again = recents.remember(file("a.dm4"))
        #expect(recents.files.map(\.name) == ["a.dm4", "b.dm4"])
        #expect(again.id == a.id, "the same path keeps its id, and with it its picture")
    }

    @Test func theOldestLeavesWithItsPicture() {
        let recents = LibraryRecents(device: .mac)
        var forgotten: [UUID] = []
        recents.onForget = { forgotten += $0 }
        let first = recents.remember(file("0.dm4"))
        for n in 1...LibraryRecents.fileLimit { recents.remember(file("\(n).dm4")) }
        #expect(recents.files.count == LibraryRecents.fileLimit)
        #expect(forgotten == [first.id])
    }

    @Test func aFileMovedOntoAnotherReplacesIt() {
        let recents = LibraryRecents(device: .mac)
        let a = recents.remember(file("a.dm4"))
        recents.remember(file("b.dm4"))
        recents.update(a.id) { $0.path = "~/b.dm4" }
        #expect(recents.files.map(\.id) == [a.id])
    }

    @Test func namesThatAreThereTwiceGetTheirPlace() {
        let recents = LibraryRecents(device: .mac)
        let a = recents.remember(LibraryFile(path: "~/a/scan.dm4", bookmark: nil)), b = recents.remember(LibraryFile(path: "~/b/scan.dm4", bookmark: nil))
        #expect(recents.places == [a.id: "This Mac › a", b.id: "This Mac › b"])
        recents.remove(b.id)
        #expect(recents.places.isEmpty)
    }

    @Test func theListComesBackAfterARestart() throws {
        let store = LibraryStore(folder: folder())
        let recents = LibraryRecents(store: store)
        recents.remember(file("a.dm4"))
        recents.remember(LibraryFolder(path: "~/data", bookmark: Data([1])))
        let after = LibraryRecents(store: store)
        #expect(after.files == recents.files)
        #expect(after.folders == recents.folders)
    }

    @Test func aDamagedListIsSetAsideNotOverwritten() throws {
        let store = LibraryStore(folder: folder())
        try FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
        try Data("{ not a list".utf8).write(to: store.folder.appending(path: "library.json"))
        let recents = LibraryRecents(store: store)
        #expect(recents.files.isEmpty)
        recents.remember(file("a.dm4"))
        #expect(try String(contentsOf: store.folder.appending(path: "library-unreadable.json"), encoding: .utf8) == "{ not a list")
        #expect(LibraryRecents(store: store).files.count == 1)
    }

    /// An iPad that was not unlocked since its start, a disk error: the list is there, and nothing is written over it.
    @Test func aListThatCannotBeReadNowIsLeftAlone() throws {
        let store = LibraryStore(folder: folder())
        // A folder in its place: there, and no data to read.
        let place = store.folder.appending(path: "library.json", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        #expect(throws: (any Error).self) { try store.load() }
        let recents = LibraryRecents(store: store)
        recents.remember(file("a.dm4"))
        #expect(recents.files.count == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.folder.path) == ["library.json"])
    }

    @Test func aFileThatWaitsTwiceIsThereOnce() {
        let recents = LibraryRecents(device: .iPad)
        let open = recents.remember(file("a.dm4"))
        recents.add(waiting: [file("a.dm4"), file("b.dm4"), file("b.dm4")], below: open.id)
        #expect(recents.files.map(\.name) == ["a.dm4", "b.dm4"])
        #expect(recents.files[0].id == open.id)
    }

    /// A later version may write an entry this one can't read.
    @Test func oneBadEntryCostsOneEntry() throws {
        let store = LibraryStore(folder: folder())
        LibraryRecents(store: store).remember(file("a.dm4"))
        let url = store.folder.appending(path: "library.json")
        let text = try String(contentsOf: url, encoding: .utf8)
        try Data(text.replacingOccurrences(of: "\"files\":[", with: "\"files\":[{\"id\":7},").utf8).write(to: url)
        #expect(LibraryRecents(store: store).files.map(\.name) == ["a.dm4"])
    }

    @Test func theOldListIsTakenOverBelowWhatIsThere() {
        let recents = LibraryRecents(device: .mac)
        recents.remember(file("a.dm4"))
        recents.adopt([file("b.dm4"), file("a.dm4"), file("c.dm4")])
        #expect(recents.files.map(\.name) == ["a.dm4", "b.dm4", "c.dm4"])
    }

    @Test func nothingIsWrittenWhereNothingChanged() {
        var saves = 0
        let recents = LibraryRecents(device: .mac, persist: { _ in saves += 1 })
        recents.remove(UUID())
        recents.clear()
        recents.update(UUID()) { $0.kind = "x" }
        recents.adopt([])
        #expect(saves == 0)
    }

    @Test func picturesGoWithTheirFiles() throws {
        let pictures = LibraryPictures(folder: folder())
        let kept = UUID(), gone = UUID()
        try pictures.save(Data([1]), for: kept)
        try pictures.save(Data([2]), for: gone)
        let other = pictures.folder.appending(path: "notes.png")
        try Data([3]).write(to: other)
        pictures.keepOnly([kept])
        #expect(pictures.png(for: kept) == Data([1]))
        #expect(pictures.png(for: gone) == nil)
        #expect(FileManager.default.fileExists(atPath: other.path), "a file it did not make stays")
    }
}
