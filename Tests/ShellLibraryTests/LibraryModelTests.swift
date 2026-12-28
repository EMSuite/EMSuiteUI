//
//  LibraryModelTests.swift
//  Files on their way into the app: picked, reopened after a restart, moved, gone, in iCloud, in pairs and in folders. In every test the
//  scopes begun and ended must match.
//

import Foundation
import Testing
@testable import ShellLibrary

@MainActor @Suite struct LibraryModelTests {
    /// The app's side: keeps what it was handed, and can refuse.
    @MainActor final class App {
        var opened: [LibraryAccess] = []
        var refusal: (any Error)?
        var picture: LibraryPicture?
        var wait: Duration?
        /// The files the app could read at the moment it was asked to open them.
        var readable: [Bool] = []
        var running = 0, mostAtOnce = 0
        let world: World
        init(_ world: World) { self.world = world }

        func host(opensSeveral: Bool = false, first: LibraryPicture? = nil) -> LibraryHost {
            LibraryHost(opensSeveral: opensSeveral, picture: { _ in first }) { [self] access in
                running += 1
                mostAtOnce = max(mostAtOnce, running)
                defer { running -= 1 }
                readable.append(([access.url] + access.partners).allSatisfy { world.isHeld($0.path) })
                if let wait { try await Task.sleep(for: wait) }
                if let refusal { throw refusal }
                opened.append(access)
                return LibraryOpened(kind: "TEM image", picture: picture)
            }
        }

        func closeAll() {
            for access in opened { access.release() }
            opened = []
        }
    }

    private let scans = "/var/mobile/Library/Mobile Documents/com~apple~CloudDocs/Scans"

    private func model(_ world: World, _ app: App, recents: LibraryRecents? = nil, sets: [LibraryFileSet] = LibraryFileSet.fourDSTEMStudio,
                       opensSeveral: Bool = false, pictures: LibraryPictures? = nil, first: LibraryPicture? = nil, ownFolder: URL? = nil) -> LibraryModel {
        LibraryModel(recents: recents ?? LibraryRecents(device: world.device), pictures: pictures, extensions: ["dm4", "mib", "xml", "raw", "h5"], sets: sets,
                     system: world.system, ownFolder: ownFolder, host: app.host(opensSeveral: opensSeveral, first: first))
    }

    private func settle(_ world: World) async {
        for _ in 0..<200 where world.openScopes > 0 { await Task.yield(); try? await Task.sleep(for: .milliseconds(1)) }
        #expect(world.openScopes == 0, "a scope was left open")
        #expect(world.extraEnds == 0, "a scope was ended twice")
    }

    // MARK: Opening and opening again

    @Test func aPickedFileOpensAndIsRemembered() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4", bytes: 5000)
        let model = model(world, app)
        await model.open(world.pick(scans + "/a.dm4"))?.value
        #expect(app.readable == [true])
        #expect(model.recents.files.map(\.name) == ["a.dm4"])
        #expect(model.recents.files[0].kind == "TEM image")
        #expect(model.recents.files[0].bytes == 5000)
        #expect(model.openFile == model.recents.files[0].id)
        #expect(!model.isWorking && model.newcomer == nil && model.problems.isEmpty)
        #expect(world.isHeld(scans + "/a.dm4"), "the app keeps the access while the file is open")
        app.closeAll()
        await settle(world)
    }

    @Test func afterARestartTheRowOpensTheFileAgain() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4")
        let recents = LibraryRecents(device: .iPad)
        await model(world, app, recents: recents).open(world.pick(scans + "/a.dm4"))?.value
        app.closeAll()
        world.restart()
        let after = model(world, app, recents: recents)
        await after.open(recents.files[0])?.value
        #expect(app.readable == [true, true])
        #expect(after.problems.isEmpty)
        app.closeAll()
        await settle(world)
    }

    @Test func aMovedFileIsFollowedAndTheRowTakesItsNewName() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4")
        let model = model(world, app)
        await model.open(world.pick(scans + "/a.dm4"))?.value
        app.closeAll()
        model.openFile = nil
        let id = model.recents.files[0].id
        world.move(scans + "/a.dm4", to: scans + "/gold.dm4")
        world.restart()
        await model.open(model.recents.files[0])?.value
        #expect(model.recents.files.map(\.name) == ["gold.dm4"])
        #expect(model.recents.files[0].id == id)
        #expect(model.recents.files[0].bookmark == Data((scans + "/gold.dm4").utf8), "the bookmark is made again")
        app.closeAll()
        await settle(world)
    }

    @Test func aStaleBookmarkIsMadeAgain() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4")
        var file = LibraryFile(path: scans + "/a.dm4", bookmark: Data((scans + "/a.dm4").utf8))
        file.opened = Date(timeIntervalSince1970: 0)
        let recents = LibraryRecents(contents: .init(files: [file]), device: .iPad)
        world.makeStale(scans + "/a.dm4")
        await model(world, app, recents: recents).open(file)?.value
        let (_, isStale) = (try? world.system.resolve(recents.files[0].bookmark!)) ?? (URL(fileURLWithPath: "/"), true)
        #expect(!isStale)
        app.closeAll()
        await settle(world)
    }

    /// An app update gives the app's folder a new path; the bookmark may be lost with it.
    @Test func aFileInTheAppsOwnFolderIsFoundAfterAnUpdate() async {
        let world = World(home: "/var/mobile/Containers/Data/Application/NEW"), app = App(world)
        world.add("/var/mobile/Containers/Data/Application/NEW/Documents/a.dm4", openToAll: true)
        let file = LibraryFile(path: "~/Documents/a.dm4", bookmark: Data("/var/mobile/Containers/Data/Application/OLD/Documents/a.dm4".utf8))
        let model = model(world, app, recents: LibraryRecents(contents: .init(files: [file]), device: .iPad))
        await model.open(file)?.value
        #expect(app.opened.first?.url.path == "/var/mobile/Containers/Data/Application/NEW/Documents/a.dm4")
        app.closeAll()
        await settle(world)
    }

    // MARK: What can be the matter

    @Test func aDeletedFileKeepsItsRowAndSaysSo() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4")
        let model = model(world, app)
        await model.open(world.pick(scans + "/a.dm4"))?.value
        app.closeAll()
        model.openFile = nil
        world.delete(scans + "/a.dm4")
        world.restart()
        let file = model.recents.files[0]
        await model.open(file)?.value
        #expect(model.problems[file.id] == .gone)
        #expect(model.problems[file.id]?.remedy == .find)
        #expect(model.recents.files.count == 1)
        #expect(app.opened.isEmpty)
        // Find: another file takes the row's place.
        world.add(scans + "/b.dm4")
        await model.find(file, at: world.pick(scans + "/b.dm4")[0])?.value
        #expect(model.recents.files.map(\.id) == [file.id])
        #expect(model.recents.files[0].name == "b.dm4")
        #expect(model.problems.isEmpty)
        app.closeAll()
        await settle(world)
    }

    @Test func aDiskThatIsNotConnectedIsNamed() async {
        let world = World(device: .mac, home: "/Users/a"), app = App(world)
        let file = LibraryFile(path: "/Volumes/Lab SSD/a.dm4", bookmark: Data("/Volumes/Lab SSD/a.dm4".utf8))
        let model = model(world, app, recents: LibraryRecents(contents: .init(files: [file]), device: .mac))
        await model.open(file)?.value
        #expect(model.problems[file.id] == .notConnected("Lab SSD"))
        world.connect("Lab SSD")
        await model.open(file)?.value
        #expect(model.problems[file.id] == .gone, "the disk is there, the file is not")
        await settle(world)
    }

    @Test func aFileInTheTrashIsNotOpened() async {
        let world = World(device: .mac, home: "/Users/a"), app = App(world)
        world.add("/Users/a/a.dm4")
        let file = LibraryFile(path: "~/a.dm4", bookmark: Data("/Users/a/a.dm4".utf8))
        world.move("/Users/a/a.dm4", to: "/Users/a/.Trash/a.dm4")
        let model = model(world, app, recents: LibraryRecents(contents: .init(files: [file]), device: .mac))
        await model.open(file)?.value
        #expect(model.problems[file.id] == .inTrash)
        await settle(world)
    }

    @Test func aFileTheAppMayNoLongerReadIsNotCalledDeleted() async {
        let world = World(device: .mac, home: "/Users/a"), app = App(world)
        world.add("/Users/a/data/a.dm4")
        let file = LibraryFile(path: "~/data/a.dm4", bookmark: nil)
        let model = model(world, app, recents: LibraryRecents(contents: .init(files: [file]), device: .mac))
        await model.open(file)?.value
        #expect(model.problems[file.id] == .notReadable)
        await settle(world)
    }

    struct Damaged: LocalizedError { var errorDescription: String? { "a.dm4 is cut short." } }

    @Test func aRefusedFileIsNotRememberedAndSaysWhy() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4")
        app.refusal = Damaged()
        let model = model(world, app)
        await model.open(world.pick(scans + "/a.dm4"))?.value
        #expect(model.recents.files.isEmpty)
        #expect(model.rows.count == 1)
        #expect(model.problems[model.rows[0].id]?.sentence == "a.dm4 is cut short.")
        await settle(world)
        model.remove(model.rows[0].id)
        #expect(model.rows.isEmpty && model.problems.isEmpty)
    }

    // MARK: Files that belong together

    @Test func aPairPickedTogetherOpensAsOneAndAgainAfterARestart() async {
        let world = World(), app = App(world)
        world.add(scans + "/s.mib", bytes: 100)
        world.add(scans + "/s.hdr", bytes: 1)
        let model = model(world, app)
        await model.open(world.pick(scans + "/s.hdr", scans + "/s.mib"))?.value
        #expect(app.opened.first?.url.lastPathComponent == "s.mib")
        #expect(app.opened.first?.partners.map(\.lastPathComponent) == ["s.hdr"])
        #expect(model.recents.files.map(\.bytes) == [101])
        app.closeAll()
        model.openFile = nil
        world.restart()
        await model.open(model.recents.files[0])?.value
        #expect(app.readable == [true, true], "both files, not the first one only")
        app.closeAll()
        await settle(world)
    }

    @Test func halfAPairAsksForTheFolderAndOpensWithIt() async {
        let world = World(), app = App(world)
        world.add(scans + "/s.mib")
        world.add(scans + "/s.hdr")
        world.add("/elsewhere/x.dm4")
        let model = model(world, app)
        await model.open(world.pick(scans + "/s.mib"))?.value
        let row = model.rows[0]
        #expect(model.problems[row.id]?.remedy == .chooseFolder)
        #expect(model.problems[row.id]?.sentence.contains("s.hdr") == true)
        #expect(app.opened.isEmpty)
        await model.open(row, in: world.pick("/elsewhere")[0])?.value
        #expect(model.problems[row.id]?.sentence == LibraryWords.wrongFolder("elsewhere", name: "s.mib"))
        #expect(model.recents.folders.isEmpty)
        await model.open(row, in: world.pick(scans)[0])?.value
        #expect(app.opened.first?.partners.map(\.lastPathComponent) == ["s.hdr"])
        #expect(model.recents.folders.map(\.name) == ["Scans"])
        app.closeAll()
        model.openFile = nil
        await settle(world)
        // The folder is good after a restart, for its other files too.
        world.restart()
        await model.open(model.recents.files[0])?.value
        #expect(app.readable == [true, true])
        app.closeAll()
        await settle(world)
    }

    /// The Mac's app has its own ways to a file of the same name (related items, its folder panel).
    @Test func onTheMacHalfAPairGoesToTheApp() async {
        let world = World(device: .mac, home: "/Users/a"), app = App(world)
        world.add("/Users/a/s.mib")
        world.add("/Users/a/s.hdr")
        let model = model(world, app)
        await model.open(world.pick("/Users/a/s.mib"))?.value
        #expect(app.opened.count == 1)
        app.closeAll()
        await settle(world)
    }

    @Test func theAppCanAskForTheFolderItself() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.h5")
        app.refusal = LibraryNeedsFolder("a.h5 names b.raw.")
        let model = model(world, app)
        await model.open(world.pick(scans + "/a.h5"))?.value
        #expect(model.problems[model.rows[0].id] == .needsFolder("a.h5 names b.raw."))
        await settle(world)
    }

    // MARK: iCloud

    @Test func aFileInICloudIsDownloadedFirst() async {
        let world = World(), app = App(world)
        world.add(scans + "/s.mib", bytes: 2_000, elsewhere: true)
        world.add(scans + "/s.hdr", bytes: 10, elsewhere: true)
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        world.gate = gate
        let model = model(world, app)
        let task = model.open(world.pick(scans + "/s.mib", scans + "/s.hdr"))
        for _ in 0..<500 where model.stage(of: model.rows.first?.id ?? UUID()) != .downloading(bytes: 2_010) { try? await Task.sleep(for: .milliseconds(1)) }
        #expect(model.stage(of: model.rows[0].id) == .downloading(bytes: 2_010))
        open.yield(); open.yield()
        await task?.value
        #expect(world.downloads.count == 2)
        #expect(app.opened.count == 1)
        app.closeAll()
        await settle(world)
    }

    @Test func aDownloadCanBeStopped() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4", elsewhere: true)
        let (gate, _) = AsyncStream.makeStream(of: Void.self)
        world.gate = gate
        let model = model(world, app)
        let task = model.open(world.pick(scans + "/a.dm4"))
        for _ in 0..<500 where model.working?.stage == .reaching { try? await Task.sleep(for: .milliseconds(1)) }
        model.stop()
        #expect(!model.isWorking && model.rows.isEmpty)
        await task?.value
        #expect(app.opened.isEmpty && model.problems.isEmpty && model.recents.files.isEmpty)
        await settle(world)
    }

    @Test func tooLittleRoomIsSaidBeforeTheDownload() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4", bytes: 12_000, elsewhere: true)
        world.free = 3_000
        let model = model(world, app)
        await model.open(world.pick(scans + "/a.dm4"))?.value
        #expect(world.downloads.isEmpty)
        #expect(model.problems[model.rows[0].id]?.sentence.contains("12 kB") == true)
        #expect(model.problems[model.rows[0].id]?.remedy == .tryAgain)
        await settle(world)
    }

    @Test func aFailedDownloadSaysWhy() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4", elsewhere: true)
        world.downloadError = Damaged()
        let model = model(world, app)
        await model.open(world.pick(scans + "/a.dm4"))?.value
        #expect(model.problems[model.rows[0].id]?.sentence == "The download failed: a.dm4 is cut short.")
        await settle(world)
    }

    // MARK: Several files, and one after another

    @Test func ofSeveralFilesTheFirstOpensAndTheOthersWait() async {
        let world = World(), app = App(world)
        for name in ["a", "b", "c"] { world.add(scans + "/\(name).dm4") }
        let model = model(world, app)
        await model.open(world.pick(scans + "/a.dm4", scans + "/b.dm4", scans + "/c.dm4"))?.value
        #expect(app.opened.map(\.url.lastPathComponent) == ["a.dm4"])
        #expect(model.recents.files.map(\.name) == ["a.dm4", "b.dm4", "c.dm4"])
        #expect(model.recents.files[1].opened == nil)
        app.closeAll()
        await settle(world)
        world.restart()
        await model.open(model.recents.files[2])?.value
        #expect(app.readable == [true, true])
        app.closeAll()
        await settle(world)
    }

    @Test func theMacOpensThemAll() async {
        let world = World(device: .mac, home: "/Users/a"), app = App(world)
        world.add("/Users/a/a.dm4")
        world.add("/Users/a/b.dm4")
        let model = model(world, app, opensSeveral: true)
        await model.open(world.pick("/Users/a/a.dm4", "/Users/a/b.dm4"))?.value
        #expect(app.opened.count == 2)
        app.closeAll()
        await settle(world)
    }

    @Test func aSecondFileTakesTheFirstOnesPlaceAndNeverOverlapsIt() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4")
        world.add(scans + "/b.dm4")
        app.wait = .milliseconds(50)
        let model = model(world, app)
        let first = model.open(world.pick(scans + "/a.dm4"))
        for _ in 0..<500 where model.working?.stage != .opening { try? await Task.sleep(for: .milliseconds(1)) }
        let second = model.open(world.pick(scans + "/b.dm4"))
        await first?.value
        await second?.value
        #expect(app.opened.map(\.url.lastPathComponent) == ["b.dm4"])
        #expect(app.mostAtOnce == 1)
        #expect(model.recents.files.map(\.name) == ["b.dm4"])
        #expect(model.openFile == model.recents.files[0].id)
        app.closeAll()
        await settle(world)
    }

    @Test func theOpenFileIsNotOpenedAgain() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4")
        let model = model(world, app)
        await model.open(world.pick(scans + "/a.dm4"))?.value
        #expect(model.open(model.recents.files[0]) == nil)
        app.closeAll()
        await settle(world)
    }

    @Test func anExampleOpensAndSaysWhatIsWrong() async {
        let world = World(), app = App(world)
        var opened = 0
        let good = LibraryExample(name: "Gold", kind: "TEM image", picture: nil) { opened += 1 }
        let bad = LibraryExample(name: "Nickel", kind: "EBSD scan", picture: nil) { throw Damaged() }
        let model = LibraryModel(recents: LibraryRecents(device: .iPad), extensions: ["dm4"], sets: [], system: world.system, examples: [good, bad], host: app.host())
        await model.open(good)?.value
        #expect(opened == 1 && model.openFile == good.id && !model.isWorking)
        #expect(model.open(good) == nil)
        await model.open(bad)?.value
        #expect(model.problems[bad.id]?.sentence == "a.dm4 is cut short.")
        #expect(model.openFile == good.id, "what was open stays")
        #expect(model.recents.files.isEmpty && model.rows.isEmpty)
        world.add(scans + "/a.dm4")
        await model.open(world.pick(scans + "/a.dm4"))?.value
        #expect(model.openFile == model.recents.files[0].id)
        app.closeAll()
        await settle(world)
    }

    // MARK: Folders

    @Test func aFolderShowsItsMeasurementsAndOpensThem() async {
        let world = World(), app = App(world)
        for name in ["scan 10.dm4", "scan 2.dm4", "s.mib", "s.hdr", "notes.txt", "Old/x.dm4", "lone.hdr"] { world.add(scans + "/" + name) }
        world.add(scans + "/cloud.dm4", bytes: 7, elsewhere: true)
        let model = model(world, app)
        await model.open(world.pick(scans))?.value
        guard case .listed(let listing) = model.path.last?.content else { Issue.record("not listed"); return }
        #expect(listing.items.map(\.name) == ["Old", "cloud.dm4", "s.mib", "scan 2.dm4", "scan 10.dm4"])
        #expect(listing.items[2].pick.partners.map(\.lastPathComponent) == ["s.hdr"])
        #expect(listing.items[1].isElsewhere)
        #expect(model.recents.folders.map(\.name) == ["Scans"])
        await model.open(listing.items[2])?.value
        #expect(app.opened.first?.partners.count == 1)
        #expect(model.row(for: listing.items[2])?.id == model.openFile)
        #expect(model.row(for: listing.items[3]) == nil && model.row(for: listing.items[0]) == nil)
        // Deeper, back, and out.
        await model.open(listing.items[0])?.value
        #expect(model.path.map(\.name) == ["Scans", "Old"])
        model.back()
        #expect(model.path.map(\.name) == ["Scans"])
        #expect(world.isHeld(scans + "/scan 2.dm4"))
        model.leaveFolders()
        app.closeAll()
        await settle(world)
        // The file opened from the folder opens again after a restart.
        world.restart()
        model.openFile = nil
        await model.open(model.recents.files[0])?.value
        #expect(app.readable == [true, true])
        app.closeAll()
        await settle(world)
    }

    @Test func aRememberedFolderOpensAfterARestart() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4")
        let model = model(world, app)
        await model.open(world.pick(scans))?.value
        model.leaveFolders()
        world.restart()
        await model.browse(model.recents.folders[0]).value
        guard case .listed(let listing) = model.path.last?.content else { Issue.record("not listed"); return }
        #expect(listing.items.count == 1)
        world.delete(scans + "/a.dm4")
        world.delete(scans)
        model.leaveFolders()
        await model.browse(model.recents.folders[0]).value
        #expect(model.path.last?.content == .failed(.gone))
        model.leaveFolders()
        await settle(world)
    }

    @Test func theAppsOwnFolderNeedsNoPermission() async {
        let world = World(), app = App(world)
        world.add(world.home + "/Documents/a.dm4", openToAll: true)
        let model = model(world, app, ownFolder: URL(fileURLWithPath: world.home + "/Documents", isDirectory: true))
        await model.browseOwnFolder()?.value
        guard case .listed(let listing) = model.path.last?.content else { Issue.record("not listed"); return }
        #expect(listing.items.map(\.name) == ["a.dm4"])
        #expect(model.path.first?.name == "On My iPad")
        #expect(model.recents.folders.isEmpty)
        await settle(world)
    }

    // MARK: Pictures

    @Test func aFileGetsItsFirstPictureAndThenTheAppsBetterOne() async throws {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4")
        let pictures = LibraryPictures(folder: FileManager.default.temporaryDirectory.appending(path: "pictures-\(UUID().uuidString)"))
        let model = model(world, app, pictures: pictures, first: LibraryPicture(png: Data([1]), isCurve: true))
        await model.open(world.pick(scans + "/a.dm4"))?.value
        let id = model.recents.files[0].id
        for _ in 0..<500 where model.pictureVersions[id] == nil { try? await Task.sleep(for: .milliseconds(1)) }
        #expect(pictures.png(for: id) == Data([1]))
        #expect(model.recents.files[0].pictureIsCurve)
        model.setPicture(LibraryPicture(png: Data([2])), for: id)
        #expect(pictures.png(for: id) == Data([2]))
        #expect(model.pictureVersions[id] == 2)
        #expect(!model.recents.files[0].pictureIsCurve)
        model.remove(id)
        #expect(pictures.png(for: id) == nil, "a removed file leaves no picture behind")
        app.closeAll()
        await settle(world)
    }
}
