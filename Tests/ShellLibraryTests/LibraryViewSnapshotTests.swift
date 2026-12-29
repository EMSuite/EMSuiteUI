//
//  LibraryViewSnapshotTests.swift
//  Pictures of the library in light and dark: the page and the panel with every state a row can have, the first launch, a folder, the largest
//  text. Compared only on CI's macos-26 leg (CONTRIBUTING.md, Snapshot tests).
//

import CoreGraphics
import Foundation
import ShellSnapshotTesting
import SwiftUI
import Testing
@testable import ShellLibrary

@MainActor @Suite(.enabled(if: Snapshot.isEnabled, "snapshots are compared only where SNAPSHOTS=1 is set"))
struct LibraryViewSnapshotTests {
    private func check(_ view: some View, _ name: String, _ size: CGSize) {
        for appearance in SnapshotAppearance.allCases {
            let result = Snapshot.verify(view, named: name, size: size, appearance: appearance)
            if let failure = result.failure { Issue.record(Comment(rawValue: failure)) }
        }
    }

    // MARK: Pictures that look like data, drawn here

    enum Motif { case lattice, pattern, grains }

    private func picture(_ motif: Motif) -> CGImage {
        let side = 240
        let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: motif == .lattice ? 0.35 : 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        switch motif {
        case .lattice, .pattern:
            let step = motif == .lattice ? 12.0 : 34.0
            for row in -20...20 {
                for column in -20...20 {
                    let x = 120 + Double(column) * step + Double(row) * step * 0.4, y = 120 + Double(row) * step * 0.9
                    let far = ((x - 120) * (x - 120) + (y - 120) * (y - 120)).squareRoot()
                    let radius = motif == .lattice ? 3.5 : max(1, 9 - far / 14)
                    context.setFillColor(CGColor(gray: motif == .lattice ? 0.75 : max(0.15, 1 - far / 150), alpha: 1))
                    context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
                }
            }
        case .grains:
            for index in 0..<36 {
                let hue = Double((index * 7) % 36) / 36 * 6
                context.setFillColor(CGColor(srgbRed: max(0, min(1, abs(hue - 3) - 1)), green: max(0, min(1, 2 - abs(hue - 2))),
                                             blue: max(0, min(1, 2 - abs(hue - 4))), alpha: 1))
                context.fill(CGRect(x: index % 6 * 40, y: index / 6 * 40, width: 40, height: 40))
            }
        }
        return context.makeImage()!
    }

    private func examples(_ cache: LibraryPictureCache) -> [LibraryExample] {
        [("Nanofibre, high resolution", "TEM image", Motif.lattice), ("GaAs nanowire", "Diffraction pattern", .pattern), ("Nickel", "EBSD scan", .grains)]
            .map { name, kind, motif in
                let url = URL(string: "example:/\(kind.prefix(2))")!
                cache[.bundled(url)] = picture(motif)
                return LibraryExample(name: name, kind: kind, picture: url) {}
            }
    }

    /// A library in the middle of its life: one file open, one downloading, one gone, one that needs its folder.
    private func busy(_ cache: LibraryPictureCache) async -> LibraryModel {
        let world = World(device: .iPad), home = "/lab/2026/"
        let opened = Date(timeIntervalSince1970: 1_709_290_000)
        func file(_ name: String, _ kind: String, _ motif: Motif?, partners: [String] = []) -> LibraryFile {
            let file = LibraryFile(path: home + name, bookmark: Data((home + name).utf8),
                                   partners: partners.map { LibraryFile.Partner(path: home + $0, bookmark: nil) }, kind: kind, opened: opened)
            if let motif { cache[.kept(file.id, version: 0)] = picture(motif) }
            return file
        }
        let open = file("fibre_hires_0041.dm4", "TEM image", .lattice), cloud = file("gold_standard_200kV.dm4", "Diffraction pattern", .pattern)
        let gone = file("nickel_600C.h5oina", "EBSD scan", .grains), half = file("Merlin/scan_256x256.mib", "4D-STEM scan", nil, partners: ["Merlin/scan_256x256.hdr"])
        for one in [open, half] { world.add(one.path) }
        world.add(cloud.path, bytes: 2_400_000_000, elsewhere: true)
        world.gate = AsyncStream { _ in }
        let folder = LibraryFolder(path: "/lab/2026/Tilt", bookmark: Data("/lab/2026/Tilt".utf8))
        let model = LibraryModel(recents: LibraryRecents(contents: .init(files: [open, cloud, gone, half, file("overview_12kx.dm4", "TEM image", .lattice)], folders: [folder])),
                                 extensions: ["dm4"], sets: LibraryFileSet.fourDSTEMStudio, system: world.system, ownFolder: URL(fileURLWithPath: "/own"),
                                 examples: examples(cache), host: LibraryHost { _ in LibraryOpened(kind: "") })
        model.openFile = open.id
        await model.open(gone)?.value
        await model.open(half)?.value
        model.open(cloud)
        for _ in 0..<1000 where model.stage(of: cloud.id) != .downloading(bytes: 2_400_000_000) { try? await Task.sleep(for: .milliseconds(1)) }
        #expect(model.problems[gone.id] == .gone)
        #expect(model.problems[half.id]?.remedy == .chooseFolder)
        #expect(model.stage(of: cloud.id) == .downloading(bytes: 2_400_000_000))
        return model
    }

    private func empty(_ cache: LibraryPictureCache) -> LibraryModel {
        LibraryModel(recents: LibraryRecents(), extensions: ["dm4"], sets: [], system: World().system, examples: examples(cache),
                     host: LibraryHost { _ in LibraryOpened(kind: "") })
    }

    // MARK: The tests

    @Test func thePage() async {
        let cache = LibraryPictureCache(), model = await busy(cache)
        check(LibraryView(model: model, cache: cache), "page", CGSize(width: 1000, height: 1180))
        model.stop()
    }

    @Test func thePanel() async {
        let cache = LibraryPictureCache(), model = await busy(cache)
        check(LibraryView(model: model, close: {}, cache: cache), "panel", CGSize(width: LibraryView.panelWidth, height: 1180))
        check(LibraryView(model: model, close: {}, cache: cache).environment(\.dynamicTypeSize, .accessibility2), "panel-large-text",
              CGSize(width: LibraryView.panelWidth, height: 1180))
        model.stop()
    }

    /// Over a picture, in a window on its side, upright, and narrow beside another app.
    @Test func thePanelOverAPicture() async {
        let cache = LibraryPictureCache(), model = await busy(cache)
        for (name, size) in [("wide", CGSize(width: 1194, height: 834)), ("upright", CGSize(width: 834, height: 1194)), ("narrow", CGSize(width: 375, height: 834))] {
            let image = Image(decorative: picture(.lattice), scale: 1).resizable().scaledToFill().frame(width: size.width, height: size.height).clipped()
            check(image.libraryPanel(isPresented: .constant(true), model: model) { LibraryView(model: model, cache: cache) }, "panel-over-" + name, size)
        }
        model.stop()
    }

    @Test func theFirstLaunch() {
        let cache = LibraryPictureCache(), model = empty(cache)
        check(LibraryView(model: model, cache: cache), "first-launch", CGSize(width: 1000, height: 560))
        check(LibraryView(model: model, close: {}, cache: cache), "first-launch-panel", CGSize(width: LibraryView.panelWidth, height: 900))
    }

    /// Simulations among the files: the button for a new one, three dots at each, and Undo where one was removed.
    @Test func whatTheAppKeepsItself() {
        let cache = LibraryPictureCache(), day = Date(timeIntervalSince1970: 1_709_290_000)
        func kept(_ name: String, _ motif: Motif?, hours: Double) -> LibraryKept {
            let url = motif.map { _ in URL(string: "kept:/\(Int(hours))")! }
            if let url, let motif { cache[.own(url, version: 0)] = picture(motif) }
            return LibraryKept(id: UUID(), name: name, kind: "Simulation", opened: day.addingTimeInterval(hours * 3600), picture: url)
        }
        let silicon = kept("Silicon, thin edge", .lattice, hours: 3), second = kept("Silicon 2", .pattern, hours: 2), gold = kept("Gold", nil, hours: -1)
        var items = [silicon, second, gold]
        let shelf = LibraryShelf(newTitle: "New Simulation", begin: { nil }, items: { items }, open: { _ in }, rename: { _, _ in }, duplicate: { _ in nil }, remove: { id in
            items.removeAll { $0.id == id }
            return {}
        })
        let file = LibraryFile(path: "/lab/fibre_hires_0041.dm4", bookmark: nil, kind: "TEM image", opened: day)
        cache[.kept(file.id, version: 0)] = picture(.lattice)
        let model = LibraryModel(recents: LibraryRecents(contents: .init(files: [file])), extensions: ["dm4"], sets: [], system: World().system, shelf: shelf,
                                 host: LibraryHost { _ in LibraryOpened(kind: "") })
        model.openFile = silicon.id
        model.remove(second, undoFor: .seconds(600))
        check(LibraryView(model: model, close: {}, cache: cache), "own-panel", CGSize(width: LibraryView.panelWidth, height: 560))
        check(LibraryView(model: model, cache: cache), "own-page", CGSize(width: 1000, height: 460))
    }

    @Test func aFolder() async {
        let world = World()
        let old = Date(timeIntervalSince1970: 1_709_290_000)
        for name in ["scan_1.mib", "scan_1.hdr", "overview.dm4", "Old/a.dm4"] { world.add("/lab/" + name, bytes: 34_000_000, modified: old) }
        world.add("/lab/tilt_series_with_a_long_name_0042.dm4", bytes: 2_400_000_000, modified: old, elsewhere: true)
        let model = LibraryModel(recents: LibraryRecents(), extensions: ["dm4", "mib"], sets: LibraryFileSet.fourDSTEMStudio, system: world.system,
                                 host: LibraryHost { _ in LibraryOpened(kind: "") })
        await model.browse(world.pick("/lab")[0]).value
        check(LibraryView(model: model, cache: LibraryPictureCache()), "folder", CGSize(width: LibraryView.panelWidth, height: 460))
        model.leaveFolders()
    }
}
