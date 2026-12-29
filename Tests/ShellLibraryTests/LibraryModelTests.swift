//
//  LibraryModelTests.swift
//  Files on their way into the app: picked, reopened after a restart, moved, gone, in iCloud, in pairs and in folders. In every test the
//  scopes begun and ended must match.
//

import Dispatch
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
        /// While true an opening goes no further, unless it is cancelled. The test says when it goes on: on a busy Mac a fixed time is over too soon.
        var isHeld = false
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
                while isHeld { try await Task.sleep(for: .milliseconds(1)) }
                try Task.checkCancellation()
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
        LibraryModel(recents: recents ?? LibraryRecents(device: world.device), pictures: pictures, extensions: ["dm4", "mib", "xml", "raw", "h5", "dat", "ang", "up1"], sets: sets,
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
        #expect(!model.isWorking && model.newcomers.isEmpty && model.problems.isEmpty)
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
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        world.gate = gate
        let model = model(world, app)
        let task = model.open(world.pick(scans + "/a.dm4"))
        for _ in 0..<500 where model.working?.stage == .reaching { try? await Task.sleep(for: .milliseconds(1)) }
        model.stop()
        #expect(!model.isWorking && model.rows.isEmpty)
        // Nobody lets the download go on: it ends because it was cancelled.
        await task?.value
        withExtendedLifetime(open) {}
        #expect(world.downloads.isEmpty)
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
        app.isHeld = true
        let model = model(world, app)
        let first = model.open(world.pick(scans + "/a.dm4"))
        for _ in 0..<5000 where app.running == 0 { try? await Task.sleep(for: .milliseconds(1)) }
        #expect(app.running == 1, "the first file is being opened")
        let second = model.open(world.pick(scans + "/b.dm4"))
        app.isHeld = false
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

    // MARK: Found by review

    /// An app that does not listen to the cancellation: the next opening still waits for its end.
    @Test func anAppThatCannotStopIsNotOverlapped() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4")
        world.add(scans + "/b.dm4")
        var log: [String] = []
        let model = LibraryModel(recents: LibraryRecents(device: .iPad), extensions: ["dm4"], sets: [], system: world.system, host: LibraryHost { access in
            log.append("begin " + access.url.lastPathComponent)
            await Task.detached { try? await Task.sleep(for: .milliseconds(60)) }.value
            log.append("end " + access.url.lastPathComponent)
            app.opened.append(access)
            return LibraryOpened(kind: "TEM image")
        })
        let first = model.open(world.pick(scans + "/a.dm4"))
        for _ in 0..<500 where log.isEmpty { try? await Task.sleep(for: .milliseconds(1)) }
        let second = model.open(world.pick(scans + "/b.dm4"))
        await first?.value
        await second?.value
        #expect(log == ["begin a.dm4", "end a.dm4", "begin b.dm4", "end b.dm4"])
        #expect(model.openFile == model.recents.files[0].id && model.recents.files[0].name == "b.dm4")
        app.closeAll()
        await settle(world)
    }

    @Test func aHeaderThatIsNotThereIsAskedForOnce() async {
        let world = World(), app = App(world)
        world.add(scans + "/s.mib")
        let model = model(world, app)
        await model.open(world.pick(scans + "/s.mib"))?.value
        #expect(model.problems[model.rows[0].id]?.remedy == .chooseFolder)
        await model.open(model.rows[0], in: world.pick(scans)[0])?.value
        #expect(model.problems[model.rows[0].id] == .incomplete("s.mib is read together with s.hdr, which is not in its folder. Copy it there and try again."))
        world.add(scans + "/s.hdr")
        await model.open(model.rows[0])?.value
        #expect(app.opened.count == 1)
        app.closeAll()
        await settle(world)
    }

    @Test func twoScansWithOneSettingsFileBothOpen() async {
        let world = World(), app = App(world)
        for name in ["A.dat", "Pattern.dat", "Setting.txt"] { world.add(scans + "/" + name) }
        let model = model(world, app, sets: LibraryFileSet.electronMicroscopyStudio)
        await model.open(world.pick(scans))?.value
        guard case .listed(let listing) = model.path.last?.content else { Issue.record("not listed"); return }
        for item in listing.items { await model.open(item)?.value }
        #expect(app.opened.map(\.partners.count) == [1, 1])
        model.leaveFolders()
        app.closeAll()
        await settle(world)
    }

    /// An SEM picture opens alone and asks for nothing; picked with its text file, or from an open folder, it has its scale.
    @Test func aPictureOpensAloneAndWithItsScaleWhereThatIsThere() async {
        let world = World(), app = App(world)
        for name in ["steel.bmp", "steel.txt", "b.tif"] { world.add(scans + "/" + name) }
        let model = model(world, app, sets: LibraryFileSet.electronMicroscopyStudio)
        await model.open(world.pick(scans + "/steel.bmp"))?.value
        await model.open(world.pick(scans + "/b.tif"))?.value
        #expect(app.opened.map(\.partners.count) == [0, 0])
        #expect(model.problems.isEmpty)
        await model.open(world.pick(scans + "/steel.bmp", scans + "/steel.txt"))?.value
        #expect(app.opened.last?.partners.map(\.lastPathComponent) == ["steel.txt"])
        #expect(model.recents.files.map(\.name) == ["steel.bmp", "b.tif"], "one row for both")
        app.closeAll()
        await settle(world)
    }

    /// Offline, with only the text file in iCloud: the picture is there and opens.
    @Test func aPictureOpensWhereItsTextDoesNotCome() async {
        let world = World(), app = App(world)
        world.add(scans + "/steel.bmp")
        world.add(scans + "/steel.txt", elsewhere: true)
        world.downloadError = URLError(.notConnectedToInternet)
        let model = model(world, app, sets: LibraryFileSet.electronMicroscopyStudio)
        await model.open(world.pick(scans + "/steel.bmp", scans + "/steel.txt"))?.value
        #expect(app.opened.map(\.partners.count) == [0])
        #expect(model.problems.isEmpty)
        world.downloadError = nil
        model.openFile = nil
        await model.open(model.rows[0])?.value
        #expect(app.opened.last?.partners.map(\.lastPathComponent) == ["steel.txt"], "the next opening asks again")
        app.closeAll()
        await settle(world)
    }

    /// notes.txt can be picked, because a picture's text file must be; without its picture it is nothing the app opens.
    @Test(arguments: [true, false]) func aTextWithoutItsPictureIsLeftOut(isFirst: Bool) async {
        let world = World(), app = App(world)
        for name in ["notes.txt", "steel.bmp", "iron.bmp", "iron.txt"] { world.add(scans + "/" + name) }
        let model = model(world, app, sets: LibraryFileSet.electronMicroscopyStudio)
        let pictures = world.pick(scans + "/steel.bmp", scans + "/iron.bmp", scans + "/iron.txt"), notes = world.pick(scans + "/notes.txt")
        await model.open(isFirst ? notes + pictures : pictures + notes)?.value
        #expect(app.opened.map(\.url.lastPathComponent) == ["steel.bmp"])
        #expect(Set(model.rows.map(\.name)) == ["steel.bmp", "iron.bmp"])
        #expect(model.rows.first { $0.name == "iron.bmp" }?.partners.count == 1)
        #expect(model.problems.isEmpty)
        app.closeAll()
        await settle(world)
    }

    /// Picked without any picture, the app says what is the matter, once.
    @Test func textsAloneAreSaidToBeNoPictures() async {
        let world = World(), app = App(world)
        for name in ["a.txt", "b.txt"] { world.add(scans + "/" + name) }
        app.refusal = LibraryProblem.refused("This is a text file.")
        let model = model(world, app, sets: LibraryFileSet.electronMicroscopyStudio)
        await model.open(world.pick(scans + "/a.txt", scans + "/b.txt"))?.value
        #expect(model.rows.map(\.name) == ["a.txt"])
        #expect(model.problems.values.map(\.sentence) == ["This is a text file."])
        #expect(model.recents.files.isEmpty)
        app.closeAll()
        await settle(world)
    }

    @Test func aRememberedFolderBringsThePicturesScale() async {
        let world = World(), app = App(world)
        for name in ["steel.bmp", "steel.txt"] { world.add(scans + "/" + name) }
        let model = model(world, app, sets: LibraryFileSet.electronMicroscopyStudio)
        await model.open(world.pick(scans))?.value
        await model.open(world.pick(scans + "/steel.bmp"))?.value
        #expect(app.opened.last?.partners.map(\.lastPathComponent) == ["steel.txt"])
        app.closeAll()
        await settle(world)
    }

    /// Maps of orix, ASTAR, MTEX or EMsoft have no patterns; with the folder open, a map with patterns opens with them.
    @Test func aMapOpensAloneAndWithItsPatternsWhereTheyAreThere() async {
        let world = World(), app = App(world)
        for name in ["orix.ang", "m.ang", "m.up1"] { world.add(scans + "/" + name) }
        let model = model(world, app, sets: LibraryFileSet.electronMicroscopyStudio)
        await model.open(world.pick(scans + "/orix.ang"))?.value
        await model.open(world.pick(scans))?.value
        guard case .listed(let listing) = model.path.last?.content else { Issue.record("not listed"); return }
        #expect(listing.items.map(\.name) == ["m.up1", "orix.ang"])
        await model.open(world.pick(scans + "/m.ang"))?.value
        #expect(app.opened.map(\.url.lastPathComponent) == ["orix.ang", "m.up1"])
        app.closeAll()
        await settle(world)
    }

    /// `.spc` is a spectrum of its own, `.raw` a scan of its own: the picked file is the one that opens.
    @Test(arguments: [("m.spc", ["m.spd"]), ("data.raw", ["session.xml"]), ("map_1.ser", ["map.emi", "map_2.ser"])])
    func thePickedFileIsTheOneThatOpens(name: String, others: [String]) async {
        let world = World(), app = App(world)
        for one in [name] + others { world.add(scans + "/" + one) }
        let model = model(world, app, sets: LibraryFileSet.electronMicroscopyStudio + LibraryFileSet.fourDSTEMStudio)
        await model.open(world.pick(scans))?.value
        await model.open(world.pick(scans + "/" + name))?.value
        #expect(app.opened.map(\.url.lastPathComponent) == [name])
        app.closeAll()
        await settle(world)
    }

    /// Try Again on a file that was never in the list: only its bookmark still has the access.
    @Test func tryingAgainKeepsTheAccess() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4", bytes: 12_000, elsewhere: true)
        world.free = 10
        let model = model(world, app)
        await model.open(world.pick(scans + "/a.dm4"))?.value
        let row = model.rows[0]
        #expect(model.problems[row.id]?.remedy == .tryAgain)
        world.free = 1_000_000
        world.restart()
        app.refusal = Damaged()
        await model.open(row)?.value
        #expect(model.problems[row.id]?.sentence == "a.dm4 is cut short.")
        app.refusal = nil
        world.restart()
        await model.open(model.rows[0])?.value
        #expect(app.opened.count == 1 && model.problems.isEmpty)
        app.closeAll()
        await settle(world)
    }

    @Test func tryingAgainAfterFindTakesTheFoundFile() async {
        let world = World(), app = App(world)
        world.add(scans + "/b.dm4", bytes: 100, elsewhere: true)
        world.free = 1
        let row = LibraryFile(path: scans + "/a.dm4", bookmark: Data((scans + "/a.dm4").utf8), kind: "TEM image", opened: Date())
        let model = model(world, app, recents: LibraryRecents(contents: .init(files: [row]), device: .iPad))
        await model.find(row, at: world.pick(scans + "/b.dm4")[0])?.value
        world.free = 1000
        world.restart()
        await model.open(row)?.value
        #expect(model.problems.isEmpty && model.recents.files.map(\.name) == ["b.dm4"])
        app.closeAll()
        await settle(world)
    }

    @Test func goingBackToTheOpenFileStopsTheOther() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4")
        world.add(scans + "/b.dm4", elsewhere: true)
        let (gate, go) = AsyncStream.makeStream(of: Void.self)
        world.gate = gate
        let model = model(world, app)
        await model.open(world.pick(scans + "/a.dm4"))?.value
        let task = model.open(world.pick(scans + "/b.dm4"))
        for _ in 0..<500 where model.working?.stage == .reaching { try? await Task.sleep(for: .milliseconds(1)) }
        model.open(model.recents.files[0])
        #expect(!model.isWorking)
        go.yield()
        await task?.value
        #expect(app.opened.map(\.url.lastPathComponent) == ["a.dm4"])
        #expect(model.openFile == model.recents.files[0].id)
        app.closeAll()
        await settle(world)
    }

    @Test func manyFilesLeaveTheOpenOneAndTheOlderOnes() async {
        let world = World(), app = App(world), paths = (0..<120).map { scans + "/f\($0).dm4" }
        for path in paths { world.add(path) }
        let old = LibraryFile(path: "/old/x.dm4", bookmark: nil, kind: "TEM image", opened: Date())
        let model = model(world, app, recents: LibraryRecents(contents: .init(files: [old]), device: .iPad))
        await model.open(paths.flatMap { world.pick($0) })?.value
        #expect(model.recents.files.first?.id == model.openFile)
        #expect(model.recents.files.prefix(3).map(\.name) == ["f0.dm4", "f1.dm4", "f2.dm4"])
        #expect(model.recents.files.count == LibraryRecents.waitingLimit + 2)
        #expect(model.recents.file(old.id) != nil)
        app.closeAll()
        await settle(world)
    }

    @Test func aDroppedFileThatFailsIsSaidOutsideTheFolder() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4")
        world.add("/other/s.mib")
        let model = model(world, app)
        await model.open(world.pick(scans))?.value
        await model.open(world.pick("/other/s.mib"))?.value
        #expect(model.path.isEmpty)
        #expect(model.problems[model.rows[0].id]?.remedy == .chooseFolder)
        #expect(model.panelWish(for: nil)?.isShown == true)
        await settle(world)
    }

    /// The row `s.mib` failed once; opened through `s.hdr`, it has nothing the matter any more.
    @Test func anOldErrorGoesWhenTheFileOpensAnotherWay() async {
        let world = World(), app = App(world)
        world.add(scans + "/s.mib")
        world.add(scans + "/s.hdr")
        let model = model(world, app)
        await model.open(world.pick(scans))?.value
        await model.open(world.pick(scans + "/s.mib"))?.value
        model.openFile = nil
        app.refusal = Damaged()
        await model.open(model.recents.files[0])?.value
        #expect(model.problems.count == 1)
        app.refusal = nil
        await model.open(world.pick(scans + "/s.hdr"))?.value
        #expect(model.problems.isEmpty && model.rows.count == 1)
        app.closeAll()
        await settle(world)
    }

    @Test func anEMPADHeaderGoesToTheAppWhichNamesTheData() async {
        let world = World(), app = App(world)
        world.add(scans + "/acquisition_1.xml")
        world.add(scans + "/scan_x256_y256.raw")
        app.refusal = LibraryNeedsFolder("acquisition_1.xml is the header of scan_x256_y256.raw.")
        let model = model(world, app)
        await model.open(world.pick(scans + "/acquisition_1.xml"))?.value
        #expect(model.problems[model.rows[0].id]?.remedy == .chooseFolder)
        app.refusal = nil
        await model.open(model.rows[0], in: world.pick(scans)[0])?.value
        #expect(app.opened.first?.url.lastPathComponent == "acquisition_1.xml")
        #expect(world.isHeld(scans + "/scan_x256_y256.raw"), "the app can read what the header names")
        app.closeAll()
        // Picked together they need no folder, and none after a restart.
        let pad = World(), padApp = App(pad)
        for name in ["acquisition_1.xml", "scan_x256_y256.raw"] { pad.add(scans + "/" + name) }
        let both = self.model(pad, padApp)
        await both.open(pad.pick(scans + "/scan_x256_y256.raw", scans + "/acquisition_1.xml"))?.value
        padApp.closeAll()
        both.openFile = nil
        pad.restart()
        await both.open(both.recents.files[0])?.value
        #expect(padApp.opened.first?.partners.map(\.lastPathComponent) == ["scan_x256_y256.raw"])
        #expect(padApp.readable == [true, true])
        padApp.closeAll()
        await settle(pad)
        await settle(world)
    }

    @Test func aHalfPairFoundUnderANewNameIsLookedForUnderIt() async {
        let world = World(), app = App(world)
        world.add(scans + "/new.mib")
        world.add(scans + "/new.hdr")
        let row = LibraryFile(path: scans + "/old.mib", bookmark: nil, kind: "4D-STEM scan", opened: Date())
        let model = model(world, app, recents: LibraryRecents(contents: .init(files: [row]), device: .iPad))
        await model.find(row, at: world.pick(scans + "/new.mib")[0])?.value
        #expect(model.problems[row.id]?.remedy == .chooseFolder)
        await model.open(model.recents.files[0], in: world.pick(scans)[0])?.value
        #expect(model.recents.files.map(\.name) == ["new.mib"] && model.recents.files[0].id == row.id)
        app.closeAll()
        await settle(world)
    }

    @Test func removingAllWhileSeveralOpenLeavesNone() async {
        let world = World(), app = App(world)
        for name in ["a", "b", "c"] { world.add(scans + "/\(name).dm4") }
        app.isHeld = true
        let model = model(world, app)
        let task = model.open(world.pick(scans + "/a.dm4", scans + "/b.dm4", scans + "/c.dm4"))
        for _ in 0..<5000 where app.running == 0 { try? await Task.sleep(for: .milliseconds(1)) }
        #expect(app.running == 1, "the first file is being opened")
        model.clear()
        app.isHeld = false
        await task?.value
        #expect(model.rows.isEmpty)
        app.closeAll()
        await settle(world)
    }

    @Test func ofSeveralEveryOneThatFailsKeepsItsRow() async {
        let world = World(device: .mac, home: "/Users/a"), app = App(world)
        for name in ["a", "b"] { world.add("/Users/a/\(name).dm4") }
        let model = LibraryModel(recents: LibraryRecents(device: .mac), extensions: ["dm4"], sets: [], system: world.system, host: LibraryHost(opensSeveral: true) { access in
            guard access.url.lastPathComponent == "b.dm4" else { throw Damaged() }
            app.opened.append(access)
            return LibraryOpened(kind: "TEM image")
        })
        await model.open(world.pick("/Users/a/a.dm4", "/Users/a/b.dm4"))?.value
        #expect(model.rows.map(\.name) == ["a.dm4", "b.dm4"])
        #expect(model.problems[model.rows[0].id]?.sentence == "a.dm4 is cut short.")
        app.closeAll()
        await settle(world)

        let pad = World(), padApp = App(pad)
        for name in ["a.mib", "a.hdr", "b.mib", "b.hdr"] { pad.add(scans + "/" + name) }
        let halves = self.model(pad, padApp)
        await halves.open(pad.pick(scans + "/a.mib", scans + "/b.mib"))?.value
        #expect(halves.rows.map(\.name) == ["a.mib", "b.mib"])
        #expect(halves.problems.count == 2)
        // Helping the one leaves the other; its folder is known now.
        await halves.open(halves.rows[0], in: pad.pick(scans)[0])?.value
        #expect(halves.rows.count == 2 && padApp.opened.count == 1)
        await halves.open(halves.rows.first { $0.name == "b.mib" }!)?.value
        #expect(padApp.opened.count == 2 && halves.problems.isEmpty)
        padApp.closeAll()
        await settle(pad)
    }

    @Test func aPairInARenamedFolderOpens() async {
        let world = World(), app = App(world)
        world.add("/f/Scans/s.mib")
        world.add("/f/Scans/s.hdr")
        let model = model(world, app)
        await model.open(world.pick("/f/Scans"))?.value
        guard case .listed(let listing) = model.path.last?.content else { Issue.record("not listed"); return }
        await model.open(listing.items[0])?.value
        app.closeAll()
        model.leaveFolders()
        model.openFile = nil
        world.moveFolder("/f/Scans", to: "/f/Gold")
        world.restart()
        await model.open(model.recents.files[0])?.value
        #expect(model.problems.isEmpty)
        #expect(app.readable == [true, true])
        #expect(model.recents.files[0].path == "/f/Gold/s.mib")
        app.closeAll()
        await settle(world)
    }

    /// More parts than get a bookmark each: after a restart their folder is asked for, in a sentence one can read.
    @Test func aLongSeriesAsksForItsFolderAfterARestart() async {
        let world = World(), app = App(world)
        let names = ["d.hdr"] + (1...150).map { "d\($0).mib" }
        for name in names { world.add(scans + "/" + name) }
        let model = model(world, app)
        await model.open(names.flatMap { world.pick(scans + "/" + $0) })?.value
        #expect(app.opened.first?.partners.count == 150)
        app.closeAll()
        model.openFile = nil
        world.restart()
        let row = model.recents.files[0]
        #expect(row.partners.allSatisfy { $0.bookmark == nil })
        await model.open(row)?.value
        #expect(model.problems[row.id]?.remedy == .chooseFolder)
        #expect((model.problems[row.id]?.sentence.count ?? 999) < 200)
        await model.open(row, in: world.pick(scans)[0])?.value
        #expect(app.opened.first?.partners.count == 150)
        app.closeAll()
        await settle(world)
    }

    @Test func aFolderThatWentIsNotCalledAFile() async {
        let world = World(), app = App(world)
        world.add(scans + "/Old/x.dm4")
        let model = model(world, app)
        await model.open(world.pick(scans))?.value
        guard case .listed(let listing) = model.path.last?.content else { Issue.record("not listed"); return }
        world.delete(scans + "/Old/x.dm4")
        world.delete(scans + "/Old")
        await model.open(listing.items[0])?.value
        #expect(model.path.last?.content == .failed(.gone))
        #expect(LibraryWords.folder("Old", .gone) == "“Old” was not found. It was moved or deleted, or its disk is not connected.")
        model.leaveFolders()
        await settle(world)
    }

    // MARK: The panel over the picture

    @Test func everyChosenFileSendsThePanelAway() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4")
        let model = model(world, app)
        await model.open(world.pick(scans + "/a.dm4"))?.value
        let first = model.panelWish(for: UUID())
        #expect(first?.isShown == false)
        await model.open(world.pick(scans + "/a.dm4"))?.value
        let second = model.panelWish(for: UUID())
        #expect(second?.isShown == false && second != first)
        model.open(model.recents.files[0])
        #expect(model.panelWish(for: UUID())?.isShown == false && model.panelWish(for: UUID()) != second, "also for the file that is open already")
        #expect(app.opened.count == 2)
        app.closeAll()
        await settle(world)
    }

    @Test func onlyThePanelOfTheWindowThatAskedComesAndGoes() async {
        let world = World(device: .mac, home: "/Users/a"), app = App(world)
        world.add("/Users/a/a.dm4")
        world.add("/Users/a/b.dm4")
        let model = model(world, app, opensSeveral: true)
        let one = UUID(), two = UUID()
        await model.open(world.pick("/Users/a/a.dm4"), from: one)?.value
        #expect(model.panelWish(for: one)?.isShown == false && model.panelWish(for: two) == nil)
        app.refusal = Damaged()
        await model.open(world.pick("/Users/a/b.dm4"), from: two)?.value
        #expect(model.panelWish(for: one)?.isShown == false && model.panelWish(for: two)?.isShown == true)
        // A folder looked through in one window while a file is on its way in the other.
        app.refusal = nil
        let opening = model.chosen(in: one).open(model.recents.files[0])
        await model.open(world.pick("/Users/a"), from: two)?.value
        await opening?.value
        #expect(model.panelWish(for: two)?.isShown == true)
        model.leaveFolders()
        app.closeAll()
        await settle(world)
    }

    /// Dropped on the picture while the panel is closed: without it nobody would see the folder, nor a download of an hour.
    @Test func thePanelComesForAFolderAndForADownload() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4", elsewhere: true)
        let model = model(world, app)
        let folder = model.open(world.pick(scans))
        #expect(model.panelWish(for: nil)?.isShown == true)
        await folder?.value
        let (gate, go) = AsyncStream.makeStream(of: Void.self)
        world.gate = gate
        let window = UUID(), opening = model.open(world.pick(scans + "/a.dm4"), from: window)
        for _ in 0..<500 where model.working?.stage != .downloading(bytes: 1000) { try? await Task.sleep(for: .milliseconds(1)) }
        #expect(model.panelWish(for: window)?.isShown == true)
        go.yield()
        await opening?.value
        #expect(model.panelWish(for: window)?.isShown == false)
        app.closeAll()
        await settle(world)
    }

    /// An app that can't stop puts the first file on screen while the second is still being downloaded.
    @Test func aLateFirstFileLeavesThePanelWithTheSecond() async {
        let world = World()
        world.add(scans + "/a.dm4")
        world.add(scans + "/b.dm4", elsewhere: true)
        let (gate, go) = AsyncStream.makeStream(of: Void.self)
        world.gate = gate
        var opened: [LibraryAccess] = []
        let model = LibraryModel(recents: LibraryRecents(device: .iPad), extensions: ["dm4"], sets: [], system: world.system, host: LibraryHost { access in
            await Task.detached { try? await Task.sleep(for: .milliseconds(60)) }.value
            opened.append(access)
            return LibraryOpened(kind: "TEM image")
        })
        let first = model.open(world.pick(scans + "/a.dm4"))
        for _ in 0..<500 where model.working?.stage != .opening { try? await Task.sleep(for: .milliseconds(1)) }
        let second = model.open(world.pick(scans + "/b.dm4"))
        await first?.value
        #expect(opened.count == 1 && model.isWorking)
        #expect(model.panelWish(for: nil)?.isShown != false)
        go.yield()
        await second?.value
        #expect(model.panelWish(for: nil)?.isShown == false)
        for access in opened { access.release() }
        await settle(world)
    }

    // MARK: Find, Stop and Try Again

    @Test func aStoppedFindLeavesTheRowItsFile() async {
        let world = World(), app = App(world)
        world.add(scans + "/b.dm4", elsewhere: true)
        let (gate, go) = AsyncStream.makeStream(of: Void.self)
        world.gate = gate
        let row = LibraryFile(path: scans + "/a.dm4", bookmark: Data((scans + "/a.dm4").utf8), kind: "TEM image", opened: Date())
        let model = model(world, app, recents: LibraryRecents(contents: .init(files: [row]), device: .iPad))
        await model.open(row)?.value
        #expect(model.problems[row.id] == .gone)
        let finding = model.find(row, at: world.pick(scans + "/b.dm4")[0])
        for _ in 0..<500 where model.working?.stage != .downloading(bytes: 1000) { try? await Task.sleep(for: .milliseconds(1)) }
        model.stop()
        await finding?.value
        #expect(model.problems[row.id] == .gone, "the row says again what it said")
        world.add(scans + "/a.dm4")   // its disk is back
        world.gate = nil
        await model.open(model.rows[0])?.value
        #expect(app.opened.map(\.url.lastPathComponent) == ["a.dm4"])
        withExtendedLifetime(go) {}
        app.closeAll()
        await settle(world)
    }

    @Test func aWrongFileFoundIsNotTriedAgain() async {
        let world = World(), app = App(world)
        world.add(scans + "/notes.pdf")
        let row = LibraryFile(path: scans + "/a.dm4", bookmark: Data((scans + "/a.dm4").utf8), kind: "TEM image", opened: Date())
        let model = model(world, app, recents: LibraryRecents(contents: .init(files: [row]), device: .iPad))
        app.refusal = Damaged()
        await model.find(row, at: world.pick(scans + "/notes.pdf")[0])?.value
        #expect(model.problems[row.id]?.remedy == .find)
        app.refusal = nil
        world.add(scans + "/a.dm4")
        await model.open(model.rows[0])?.value
        #expect(app.opened.map(\.url.lastPathComponent) == ["a.dm4"])
        #expect(model.recents.files.map(\.name) == ["a.dm4"])
        app.closeAll()
        await settle(world)
    }

    @Test func stoppingATryAgainKeepsTheRow() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4", elsewhere: true)
        world.downloadError = Damaged()
        let model = model(world, app)
        await model.open(world.pick(scans + "/a.dm4"))?.value
        world.downloadError = nil
        let (gate, go) = AsyncStream.makeStream(of: Void.self)
        world.gate = gate
        let again = model.open(model.rows[0])
        for _ in 0..<500 where model.working?.stage != .downloading(bytes: 1000) { try? await Task.sleep(for: .milliseconds(1)) }
        model.stop()
        await again?.value
        #expect(model.rows.map(\.name) == ["a.dm4"])
        #expect(model.problems[model.rows[0].id]?.remedy == .tryAgain)
        withExtendedLifetime(go) {}
        await settle(world)
    }

    @Test func tryingAgainKnowsWhatTheFileWas() async {
        let world = World(), app = App(world)
        world.add(scans + "/s.dm4", bytes: 100, elsewhere: true)
        world.free = 1
        let row = LibraryFile(path: scans + "/s.dm4", bookmark: nil, kind: "Spectrum", opened: Date(), pictureIsCurve: true)
        let model = model(world, app, recents: LibraryRecents(contents: .init(files: [row]), device: .iPad))
        await model.open(world.pick(scans + "/s.dm4"))?.value
        world.free = 1000
        await model.open(model.rows[0])?.value
        #expect(model.recents.files[0].pictureIsCurve)
        app.closeAll()
        await settle(world)
    }

    /// run3.mib without a run2.mib is no part of run1.mib's save: its row says what it lacks, and no other scan opens in its place.
    @Test(arguments: [["run.mib"], []]) func aScanAfterAGapDoesNotOpenAnother(_ more: [String]) async {
        let world = World(), app = App(world)
        for name in ["run.hdr", "run1.mib", "run3.mib"] + more { world.add(scans + "/" + name) }
        let folder = LibraryFolder(path: scans, bookmark: Data(scans.utf8))
        let model = model(world, app, recents: LibraryRecents(contents: .init(folders: [folder]), device: .iPad))
        await model.open(world.pick(scans + "/run3.mib"))?.value
        #expect(app.opened.isEmpty && model.problems.count == 1)
        await settle(world)
    }

    /// Two files out of the middle of a save, picked with its header on an iPad: the folder is asked for, and then the whole save opens once.
    @Test func aPartOfASaveAsksForTheFolder() async {
        let world = World(), app = App(world)
        for name in ["default.hdr"] + (1...5).map({ "default\($0).mib" }) { world.add(scans + "/" + name) }
        let model = model(world, app)
        await model.open(["default.hdr", "default3.mib", "default4.mib"].flatMap { world.pick(scans + "/" + $0) })?.value
        #expect(app.opened.isEmpty && !model.problems.isEmpty)
        #expect(model.problems.values.allSatisfy { $0.remedy == .chooseFolder })
        guard let first = model.newcomers.first else { return }
        await model.open(first, in: world.pick(scans)[0])?.value
        #expect(app.opened.map(\.url.lastPathComponent) == ["default1.mib"] && app.opened.first?.partners.count == 5)
        #expect(model.rows.map(\.name) == ["default1.mib"] && model.problems.isEmpty)
        app.closeAll()
        await settle(world)
    }

    // MARK: Several files at once

    /// Merlin's 64 files without their header, their folder known: one scan, one row, opened once.
    @Test(arguments: [LibraryPlace.Device.iPad, .mac]) func thePartsOfOneSaveAreOneFile(_ device: LibraryPlace.Device) async {
        let world = World(device: device), app = App(world)
        for name in ["default.hdr"] + (1...64).map({ "default\($0).mib" }) { world.add(scans + "/" + name) }
        let old = (0..<90).map { LibraryFile(path: "/old/\($0).dm4", bookmark: nil, kind: "TEM image", opened: Date()) }
        let folder = LibraryFolder(path: scans, bookmark: Data(scans.utf8))
        let model = model(world, app, recents: LibraryRecents(contents: .init(files: old, folders: [folder]), device: device), opensSeveral: device == .mac)
        await model.open((1...64).reversed().flatMap { world.pick(scans + "/default\($0).mib") })?.value
        #expect(app.opened.map(\.url.lastPathComponent) == ["default1.mib"])
        #expect(app.opened.first?.partners.count == 64)
        #expect(model.rows.count == 91 && model.rows[0].name == "default1.mib" && model.problems.isEmpty)
        app.closeAll()
        await settle(world)
    }

    /// Without the folder each part asks for it. Once it is given they are all open, as one.
    @Test func theFolderAnswersForEveryPart() async {
        let world = World(), app = App(world)
        for name in ["default.hdr"] + (1...5).map({ "default\($0).mib" }) { world.add(scans + "/" + name) }
        let model = model(world, app)
        await model.open((1...5).flatMap { world.pick(scans + "/default\($0).mib") })?.value
        #expect(model.newcomers.count == 5 && app.opened.isEmpty)
        await model.open(model.newcomers[2], in: world.pick(scans)[0])?.value
        #expect(model.rows.map(\.name) == ["default1.mib"] && model.problems.isEmpty)
        app.closeAll()
        await settle(world)
    }

    @Test func aWaitingHeaderKeepsWhatIsKnownOfItsScan() async {
        let world = World(), app = App(world)
        for name in ["a.dm4", "s.mib", "s.hdr"] { world.add(scans + "/" + name) }
        let date = Date(timeIntervalSince1970: 1000)
        let old = LibraryFile(path: scans + "/s.mib", bookmark: Data((scans + "/s.mib").utf8), kind: "4D-STEM scan", opened: date)
        let recents = LibraryRecents(contents: .init(files: [old], folders: [LibraryFolder(path: scans, bookmark: Data(scans.utf8))]), device: .iPad)
        let model = model(world, app, recents: recents)
        var gone: [UUID] = []
        recents.onForget = { gone += $0 }
        await model.open(world.pick(scans + "/a.dm4", scans + "/s.hdr"))?.value
        #expect(recents.files.map(\.name) == ["a.dm4", "s.mib"])
        #expect(recents.files.last?.id == old.id && recents.files.last?.kind == "4D-STEM scan" && recents.files.last?.opened == date)
        #expect(gone.isEmpty, "its picture stays")
        app.closeAll()
        await settle(world)
    }

    @Test(arguments: [false, true]) func stoppingTheFirstLeavesTheOthersInTheList(_ opensSeveral: Bool) async {
        let world = World(), app = App(world)
        for name in ["a", "b", "c"] { world.add(scans + "/\(name).dm4") }
        app.wait = .seconds(5)
        let model = model(world, app, opensSeveral: opensSeveral)
        let opening = model.open(world.pick(scans + "/a.dm4", scans + "/b.dm4", scans + "/c.dm4"))
        for _ in 0..<500 where model.working?.stage != .opening { try? await Task.sleep(for: .milliseconds(1)) }
        model.stop()
        await opening?.value
        #expect(model.rows.map(\.name) == ["b.dm4", "c.dm4"])
        world.restart()
        app.wait = nil
        await model.open(model.rows[0])?.value
        #expect(app.opened.count == 1, "with their access")
        app.closeAll()
        await settle(world)
    }

    /// Two calls before the first has begun, as when the system hands over files one by one.
    @Test func aChoiceThatWasOvertakenLeavesNothing() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4")
        world.add(scans + "/b.dm4")
        let model = model(world, app)
        let stopped = model.open(world.pick(scans + "/a.dm4"))
        model.stop()
        await stopped?.value
        #expect(!model.isWorking && model.rows.isEmpty)
        let first = model.open(world.pick(scans + "/a.dm4")), second = model.open(world.pick(scans + "/b.dm4"))
        await first?.value
        await second?.value
        #expect(model.rows.map(\.name) == ["b.dm4"] && !model.isWorking)
        let other = model.recents.remember(LibraryFile(path: scans + "/a.dm4", bookmark: Data((scans + "/a.dm4").utf8)))
        let row = model.open(other)
        model.open(model.recents.files[1])   // back to the open one
        await row?.value
        #expect(!model.isWorking)
        app.closeAll()
        await settle(world)
    }

    @Test func aFileRemovedWhileItWaitsIsNotOpened() async {
        let world = World(device: .mac, home: "/Users/a"), app = App(world)
        for name in ["a", "b", "c"] { world.add("/Users/a/\(name).dm4") }
        app.isHeld = true
        let model = model(world, app, opensSeveral: true)
        let opening = model.open(world.pick("/Users/a/a.dm4", "/Users/a/b.dm4", "/Users/a/c.dm4"))
        for _ in 0..<5000 where app.running == 0 { try? await Task.sleep(for: .milliseconds(1)) }
        #expect(app.running == 1, "the first file is being opened")
        model.remove(model.recents.files[0].id)
        app.isHeld = false
        await opening?.value
        #expect(app.opened.map(\.url.lastPathComponent) == ["a.dm4", "c.dm4"])
        app.closeAll()
        await settle(world)
    }

    /// The empty window's page gives way to the picture; what it could not open is said by the panel that comes with it.
    @Test func whatThePageCouldNotOpenIsSaidByThePanel() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4")
        world.add(scans + "/s.mib")
        let model = model(world, app)
        let window = UUID(), another = UUID()
        await model.open(world.pick(scans + "/a.dm4", scans + "/s.mib"), from: window)?.value
        #expect(app.opened.count == 1)
        #expect(model.hasMoreToSay(in: window) && !model.hasMoreToSay(in: another))
        #expect(model.panelWish(for: window)?.isShown == true)
        app.closeAll()
        await settle(world)
    }

    /// Remove All while the others are still being looked for on a slow disk.
    @Test func removedFilesDoNotComeBack() async {
        let world = World(), app = App(world)
        let names = (0..<40).map { "f\($0).dm4" }
        for name in names { world.add(scans + "/" + name) }
        let model = model(world, app)
        let opening = model.open(names.flatMap { world.pick(scans + "/" + $0) })
        for _ in 0..<500 where !model.isWorking { await Task.yield() }
        model.clear()
        await opening?.value
        #expect(model.rows.isEmpty)
        app.closeAll()
        await settle(world)
    }

    /// run.hdr beside run.mib and run1.mib: the header picked by itself is run.mib's, however the folder is listed.
    @Test(arguments: [false, true]) func aHeaderOpensTheScanOfItsOwnName(_ listsBackwards: Bool) async {
        let world = World(), app = App(world)
        world.listsBackwards = listsBackwards
        for name in ["run1.mib", "run2.mib", "run.mib", "run.hdr"] { world.add(scans + "/" + name) }
        let folder = LibraryFolder(path: scans, bookmark: Data(scans.utf8))
        let model = model(world, app, recents: LibraryRecents(contents: .init(folders: [folder]), device: .iPad))
        await model.open(world.pick(scans + "/run.hdr"))?.value
        #expect(app.opened.map(\.url.lastPathComponent) == ["run.mib"])
        app.closeAll()
        await settle(world)
    }

    /// An app that decodes a large frame in `picture` must not hold the window up: here it waits for the main actor, which has to be free.
    @Test func thePictureIsMadeOffTheMainActor() async {
        let world = World()
        world.add(scans + "/a.dm4")
        let (started, start) = AsyncStream.makeStream(of: Void.self), (ended, end) = AsyncStream.makeStream(of: Bool.self)
        let free = DispatchSemaphore(value: 0)
        var access: LibraryAccess?
        let pictures = LibraryPictures(folder: FileManager.default.temporaryDirectory.appending(path: "library-\(UUID())", directoryHint: .isDirectory))
        let model = LibraryModel(recents: LibraryRecents(device: .iPad), pictures: pictures, extensions: ["dm4"], sets: [], system: world.system,
                                 host: LibraryHost(picture: { _ in
                                     start.yield()
                                     end.yield(waits(for: free))
                                     return nil
                                 }) { access = $0; return LibraryOpened(kind: "TEM image") })
        await model.open(world.pick(scans + "/a.dm4"))?.value
        for await _ in started { break }
        free.signal()
        for await wasFree in ended { #expect(wasFree); break }
        access?.release()
        await settle(world)
    }

    @Test func stoppingAFailedExampleKeepsItsError() async {
        let world = World()
        var fails = true
        let example = LibraryExample(name: "Gold", kind: "Diffraction pattern", picture: nil) {
            if fails { throw Damaged() }
            try await Task.sleep(for: .seconds(5))
        }
        let model = LibraryModel(recents: LibraryRecents(device: .iPad), extensions: [], sets: [], system: world.system, examples: [example],
                                 host: LibraryHost { _ in LibraryOpened(kind: "") })
        await model.open(example)?.value
        #expect(model.problems[example.id] != nil)
        fails = false
        let again = model.open(example)
        for _ in 0..<500 where !model.isWorking { try? await Task.sleep(for: .milliseconds(1)) }
        model.stop()
        await again?.value
        #expect(model.problems[example.id] != nil && !model.isWorking)
    }

    // MARK: What a file is read with

    /// The header was thrown away and a corrected one saved in its place.
    @Test(arguments: [LibraryPlace.Device.iPad, .mac], [true, false]) func aHeaderInTheTrashIsNeverRead(_ device: LibraryPlace.Device, _ hasNew: Bool) async {
        let world = World(device: device), app = App(world)
        world.add(scans + "/s.mib")
        world.add(scans + "/s.hdr")
        let folder = LibraryFolder(path: scans, bookmark: Data(scans.utf8))
        let model = model(world, app, recents: LibraryRecents(contents: .init(folders: [folder]), device: device))
        await model.open(world.pick(scans + "/s.mib", scans + "/s.hdr"))?.value
        app.closeAll()
        model.openFile = nil
        world.restart()
        world.move(scans + "/s.hdr", to: "/var/mobile/.Trash/s.hdr")
        if hasNew { world.add(scans + "/s.hdr") }
        await model.open(model.recents.files[0])?.value
        #expect(app.opened.flatMap(\.partners).map(\.path) == (hasNew ? [scans + "/s.hdr"] : []))
        if device == .iPad, !hasNew { #expect(app.opened.isEmpty && model.problems.count == 1) }
        app.closeAll()
        await settle(world)
    }

    /// `old.xml` is called `new.xml` now, and the app asks for its folder: the file looked for there is `new.xml`.
    @Test func aRenamedFileIsLookedForUnderItsNewName() async {
        let world = World(), app = App(world)
        world.add(scans + "/old.xml")
        let row = LibraryFile(path: scans + "/old.xml", bookmark: Data((scans + "/old.xml").utf8), kind: "4D-STEM scan", opened: Date())
        let model = model(world, app, recents: LibraryRecents(contents: .init(files: [row]), device: .iPad))
        world.move(scans + "/old.xml", to: scans + "/new.xml")
        app.refusal = LibraryNeedsFolder("new.xml is read together with scan.raw.")
        await model.open(row)?.value
        app.refusal = nil
        await model.open(model.rows[0], in: world.pick(scans)[0])?.value
        #expect(model.problems.isEmpty && model.rows.map(\.name) == ["new.xml"])
        app.closeAll()
        await settle(world)
    }

    /// Twelve other folders later, the pair's own is not remembered any more.
    @Test func aPairOutlivesItsFolderInTheList() async {
        let world = World(), app = App(world)
        world.add(scans + "/s.mib")
        world.add(scans + "/s.hdr")
        let model = model(world, app)
        await model.open(world.pick(scans))?.value
        guard case .listed(let listing) = model.path.last?.content else { Issue.record("not listed"); return }
        await model.open(listing.items[0])?.value
        app.closeAll()
        model.openFile = nil
        for index in 0..<LibraryRecents.folderLimit {
            world.add("/f\(index)/x.dm4")
            await model.open(world.pick("/f\(index)"))?.value
        }
        model.leaveFolders()
        world.restart()
        await model.open(model.recents.files[0])?.value
        #expect(model.problems.isEmpty && app.opened.first?.partners.count == 1)
        app.closeAll()
        await settle(world)
    }

    @Test func patternsOpenWithoutTheMapThatWent() async {
        let world = World(), app = App(world)
        world.add(scans + "/m.ebsp")
        world.add(scans + "/m.ctf")
        let model = model(world, app, sets: LibraryFileSet.electronMicroscopyStudio)
        await model.open(world.pick(scans + "/m.ebsp", scans + "/m.ctf"))?.value
        app.closeAll()
        model.openFile = nil
        world.delete(scans + "/m.ctf")
        world.restart()
        await model.open(model.recents.files[0])?.value
        #expect(model.problems.isEmpty && app.opened.first?.partners.isEmpty == true)
        app.closeAll()
        await settle(world)
    }

    @Test func aFileSavedAnewIsNotTheOneInTheTrash() async {
        let world = World(device: .mac, home: "/Users/a"), app = App(world)
        world.add("/Users/a/a.dm4")
        let row = LibraryFile(path: "~/a.dm4", bookmark: Data("/Users/a/a.dm4".utf8), kind: "TEM image", opened: Date())
        let model = model(world, app, recents: LibraryRecents(contents: .init(files: [row]), device: .mac))
        world.move("/Users/a/a.dm4", to: "/Users/a/.Trash/a.dm4")
        world.add("/Users/a/a.dm4", openToAll: true)
        await model.open(row)?.value
        #expect(app.opened.map(\.url.path) == ["/Users/a/a.dm4"])
        app.closeAll()
        await settle(world)
    }

    /// `run_2.mib` is a scan of its own: opening `run.mib` for it would show another measurement under its name.
    @Test func aNumberedScanIsNotTakenForThePairBesideIt() async {
        let world = World(), app = App(world)
        for name in ["run.mib", "run.hdr", "run2.mib"] { world.add(scans + "/" + name) }
        let model = model(world, app)
        await model.open(world.pick(scans))?.value
        await model.open(world.pick(scans + "/run2.mib"))?.value
        #expect(app.opened.isEmpty)
        #expect(model.problems[model.rows[0].id] == .incomplete(LibraryWords.lacksPartners(of: "run2.mib", missing: ["its .hdr file"])))
        await settle(world)
    }

    @Test func theCloudSignGoesWithTheDownload() async {
        let world = World(), app = App(world)
        world.add(scans + "/c.dm4", elsewhere: true)
        let model = model(world, app)
        await model.open(world.pick(scans))?.value
        guard case .listed(let listing) = model.path.last?.content else { Issue.record("not listed"); return }
        #expect(model.entry(for: listing.items[0]).isElsewhere)
        await model.open(listing.items[0])?.value
        #expect(!model.entry(for: listing.items[0]).isElsewhere)
        #expect(model.entry(for: listing.items[0]).spoken.hasSuffix("Open now"))
        model.leaveFolders()
        app.closeAll()
        await settle(world)
    }

    @Test func aWaitingSpectrumKeepsItsCurve() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4")
        world.add(scans + "/s.dm4")
        let spectrum = LibraryFile(path: scans + "/s.dm4", bookmark: nil, kind: "Spectrum", opened: Date(), pictureIsCurve: true)
        let model = model(world, app, recents: LibraryRecents(contents: .init(files: [spectrum]), device: .iPad))
        await model.open(world.pick(scans + "/a.dm4", scans + "/s.dm4"))?.value
        #expect(model.recents.file(spectrum.id)?.pictureIsCurve == true)
        app.closeAll()
        await settle(world)
    }

    /// A strain map the app gave must not become the first pattern again.
    @Test func theFirstFrameNeverReplacesTheAppsPicture() async {
        let world = World(), app = App(world)
        world.add(scans + "/a.dm4")
        world.add(scans + "/b.dm4")
        let pictures = LibraryPictures(folder: FileManager.default.temporaryDirectory.appending(path: "pictures-\(UUID().uuidString)"))
        // Each file has a first frame of its own: 2 for a.dm4, 1 for b.dm4.
        let model = LibraryModel(recents: LibraryRecents(device: .iPad), pictures: pictures, extensions: ["dm4"], sets: [], system: world.system,
                                 host: LibraryHost(picture: { url in
                                     try? await Task.sleep(for: .milliseconds(30))
                                     return LibraryPicture(png: Data([url.lastPathComponent == "a.dm4" ? 2 : 1]))
                                 }) { access in
            app.opened.append(access)
            return LibraryOpened(kind: "TEM image")
        })
        await model.open(world.pick(scans + "/a.dm4"))?.value
        let id = model.recents.files[0].id
        model.setPicture(LibraryPicture(png: Data([9])), for: id)   // before the first frame is ready
        try? await Task.sleep(for: .milliseconds(80))
        #expect(pictures.png(for: id) == Data([9]))
        model.openFile = nil
        await model.open(model.recents.files[0])?.value
        try? await Task.sleep(for: .milliseconds(80))
        #expect(pictures.png(for: id) == Data([9]))
        // Another file found for the row brings its own.
        model.openFile = nil
        await model.find(model.recents.files[0], at: world.pick(scans + "/b.dm4")[0])?.value
        for _ in 0..<5000 where pictures.png(for: id) == nil { try? await Task.sleep(for: .milliseconds(1)) }   // a busy Mac took longer than 80 ms
        #expect(pictures.png(for: id) == Data([1]))
        app.closeAll()
        await settle(world)
    }

    /// Without a new picture (Merlin) the row shows none, not the other file's from the cache.
    @Test func anotherFileFoundDoesNotKeepTheOldPicture() async throws {
        let world = World(), app = App(world)
        world.add(scans + "/new.dm4")
        let pictures = LibraryPictures(folder: FileManager.default.temporaryDirectory.appending(path: "pictures-\(UUID().uuidString)"))
        let row = LibraryFile(path: scans + "/old.dm4", bookmark: nil, kind: "TEM image", opened: Date())
        try pictures.save(Data([7]), for: row.id)
        let model = model(world, app, recents: LibraryRecents(contents: .init(files: [row]), device: .iPad), pictures: pictures)
        let before = model.entry(for: row).picture
        await model.find(row, at: world.pick(scans + "/new.dm4")[0])?.value
        #expect(pictures.png(for: row.id) == nil)
        #expect(model.entry(for: model.recents.files[0]).picture != before)
        app.closeAll()
        await settle(world)
    }

    // MARK: Pictures

    /// Memory sticks repeat their names, and an app may finish a file that was stopped too late.
    @Test func aRowNeverShowsAnotherFilesPicture() async throws {
        let world = World(), app = App(world)
        let folder = FileManager.default.temporaryDirectory.appending(path: "library-\(UUID())", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let pictures = LibraryPictures(folder: folder)
        world.add(scans + "/a.dm4", bytes: 10)
        world.add(scans + "/b.dm4", bytes: 10)
        app.picture = LibraryPicture(png: Data([1]))
        let model = model(world, app, pictures: pictures)
        await model.open(world.pick(scans + "/a.dm4"))?.value
        let id = try #require(model.openFile)
        #expect(pictures.png(for: id) == Data([1]))
        app.picture = nil
        await model.open(world.pick(scans + "/a.dm4"))?.value
        #expect(pictures.png(for: id) == Data([1]), "the same file keeps it")
        world.add(scans + "/a.dm4", bytes: 999, modified: Date(timeIntervalSince1970: 1000))
        await model.open(world.pick(scans + "/a.dm4"))?.value
        #expect(model.openFile == id && pictures.png(for: id) == nil, "written over")
        try pictures.save(Data([1]), for: id)
        world.add(scans + "/a.dm4", bytes: 999, modified: Date(timeIntervalSince1970: 2000))
        await model.open(world.pick(scans + "/a.dm4"))?.value
        #expect(model.openFile == id && pictures.png(for: id) == nil, "written over with the same size")
        // Find, stopped while the app is opening: it finishes all the same.
        try pictures.save(Data([1]), for: id)
        world.add(scans + "/b.dm4", bytes: 999)
        var access: [LibraryAccess] = []
        let late = LibraryModel(recents: model.recents, pictures: pictures, extensions: ["dm4"], sets: [], system: world.system, host: LibraryHost {
            await Task.detached { try? await Task.sleep(for: .milliseconds(60)) }.value
            access.append($0)
            return LibraryOpened(kind: "TEM image")
        })
        let finding = late.find(late.recents.files[0], at: world.pick(scans + "/b.dm4")[0])
        for _ in 0..<500 where late.working?.stage != .opening { try? await Task.sleep(for: .milliseconds(1)) }
        late.stop()
        await finding?.value
        #expect(late.recents.files.map(\.name) == ["b.dm4"] && pictures.png(for: id) == nil)
        for one in access { one.release() }
        app.closeAll()
        await settle(world)
    }

    /// The list can't be read at this launch; it is there at the next one, and its pictures with it.
    @Test func picturesOutliveAListThatCannotBeRead() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "library-\(UUID())", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appending(path: "library.json", directoryHint: .isDirectory), withIntermediateDirectories: true)
        let pictures = LibraryPictures(folder: folder.appending(path: "Pictures", directoryHint: .isDirectory)), id = UUID()
        try pictures.save(Data([1]), for: id)
        let world = World(), app = App(world)
        _ = model(world, app, recents: LibraryRecents(store: LibraryStore(folder: folder)), pictures: pictures)
        #expect(pictures.png(for: id) != nil)
        _ = model(world, app, recents: LibraryRecents(device: .iPad), pictures: pictures)
        #expect(pictures.png(for: id) == nil, "one that belongs to no file goes")
    }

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

private nonisolated func waits(for free: DispatchSemaphore) -> Bool { free.wait(timeout: .now() + 2) == .success }
