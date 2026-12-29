//
//  LibraryShelfTests.swift
//  What the app keeps itself, simulations, among the files: the order, opening, a new one, names, and Remove with its Undo.
//

#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import Testing
@testable import ShellLibrary

@MainActor @Suite struct LibraryShelfTests {
    /// The app's store of simulations.
    @MainActor final class Store {
        var items: [LibraryKept] = []
        var opened: [UUID] = [], renamed: [String] = []
        var refusal: (any Error)?
        /// What `begin` answers.
        var new: UUID?
        var canBringBack = true
        /// An opening waits here until the test lets it go on, also when it was cancelled.
        var gate: AsyncStream<Void>?
        var isShown: UUID?

        func add(_ name: String, _ day: Double) -> LibraryKept {
            let item = LibraryKept(id: UUID(), name: name, kind: "Simulation", opened: Date(timeIntervalSince1970: day * 86400))
            items.append(item)
            return item
        }

        private func open(_ id: UUID) async throws {
            if let gate { await Task { for await _ in gate { break } }.value }
            if let refusal { throw refusal }
            opened.append(id)
        }

        private func rename(_ id: UUID, _ name: String) {
            renamed.append(name)
            if let index = items.firstIndex(where: { $0.id == id }) { items[index].name = name }
        }

        private func remove(_ id: UUID) -> (@MainActor () -> Void)? {
            isShown = model?.openFile
            let gone = items.filter { $0.id == id }
            items.removeAll { $0.id == id }
            guard canBringBack else { return nil }
            return { self.items += gone }
        }

        private func duplicate(_ id: UUID) -> UUID? {
            items.first { $0.id == id }.map { add($0.name + " 2", 20).id }
        }

        private func begin() throws -> UUID? {
            if let refusal { throw refusal }
            return new
        }

        var shelf: LibraryShelf {
            LibraryShelf(newTitle: "New Simulation", begin: { try self.begin() }, items: { self.items }, open: { try await self.open($0) },
                         rename: { self.rename($0, $1) }, duplicate: { self.duplicate($0) }, remove: { self.remove($0) })
        }

        weak var model: LibraryModel?
    }

    private func file(_ name: String, day: Double?) -> LibraryFile {
        LibraryFile(path: "/lab/" + name, bookmark: nil, opened: day.map { Date(timeIntervalSince1970: $0 * 86400) })
    }

    private func model(_ store: Store, _ files: [LibraryFile] = [], world: World = World(), opens: @escaping @MainActor (LibraryAccess) async throws -> LibraryOpened = { _ in LibraryOpened(kind: "") }) -> LibraryModel {
        let model = LibraryModel(recents: LibraryRecents(contents: .init(files: files)), extensions: ["dm4", "emsim"], sets: [], system: world.system,
                                 shelf: store.shelf, host: LibraryHost(open: opens))
        store.model = model
        return model
    }

    private func names(_ model: LibraryModel) -> [String] {
        model.recent.map { row in
            switch row {
            case .file(let file): file.name
            case .kept(let item): item.name
            case .removed(let removed): "(\(removed.item.name))"
            }
        }
    }

    @Test func theyStandAmongTheFilesByDate() {
        let store = Store()
        _ = store.add("old", 1)
        _ = store.add("new", 9)
        _ = store.add("middle", 5)
        #expect(names(model(store)) == ["new", "middle", "old"])
        #expect(names(model(store, [file("a", day: 7), file("b", day: 3)])) == ["new", "a", "middle", "b", "old"])
        #expect(names(model(Store(), [file("a", day: 7)])) == ["a"])
    }

    /// Files from an older version's list have no date, and files that wait have the one they were picked at.
    @Test func whatWasMadeLastStandsFirst() {
        let store = Store(), old = model(store, [file("a", day: nil), file("b", day: nil)])
        _ = store.add("Silicon", 1)
        #expect(names(old) == ["Silicon", "a", "b"])
        let model = model(store, [file("a", day: 3)])
        model.recents.add(waiting: [file("waits", day: nil), file("a", day: 3), file("too", day: nil)])
        #expect(names(model) == ["waits", "a", "too", "Silicon"])
        store.items.append(LibraryKept(id: UUID(), name: "Now", kind: "Simulation", opened: Date().addingTimeInterval(1)))
        #expect(names(model) == ["Now", "waits", "a", "too", "Silicon"])
    }

    @Test func aFileOnItsWayInStandsAboveAll() async {
        let store = Store(), model = model(store)
        store.items.append(LibraryKept(id: UUID(), name: "Now", kind: "Simulation", opened: Date()))
        await model.open([URL(fileURLWithPath: "/lab/gone.dm4")])?.value
        #expect(names(model) == ["gone.dm4", "Now"])
    }

    @Test func oneOpensAndIsNotOpenedTwice() async {
        let store = Store(), item = store.add("Silicon", 1), model = model(store)
        await model.open(item)?.value
        await model.open(item)?.value
        #expect(store.opened == [item.id])
        #expect(model.openFile == item.id)
        #expect(model.entry(for: item).isOpen)
        #expect(model.panelWish(for: nil)?.isShown == false, "the panel leaves")
    }

    /// Nothing was moved or deleted by the person, so Find would help nobody.
    @Test func whatCantBeOpenedOffersToTryAgain() async {
        let store = Store(), item = store.add("Silicon", 1), model = model(store)
        let refusals: [(any Error, String)] = [(CocoaError(.fileReadNoSuchFile), LibraryWords.ownNotReadable), (LibraryProblem.gone, LibraryWords.ownNotReadable),
                                               (LibraryNeedsFolder("The phase is not here."), "The phase is not here."), (LibraryProblem.refused("No."), "No.")]
        for (refusal, sentence) in refusals {
            store.refusal = refusal
            await model.open(item)?.value
            #expect(model.problems[item.id] == .refused(sentence))
            #expect(model.problems[item.id]?.remedy == .tryAgain)
        }
        store.refusal = nil
        await model.open(item)?.value
        #expect(model.problems[item.id] == nil)
        #expect(model.openFile == item.id)
    }

    @Test func aNewOneBeginsWithoutARow() async {
        let store = Store(), old = store.add("Silicon", 1), model = model(store)
        await model.open(old)?.value
        await model.beginNew()?.value
        #expect(model.openFile == nil, "no phase yet, nothing kept")
        let new = store.add("Silicon 2", 2)
        store.new = new.id
        await model.beginNew()?.value
        #expect(model.openFile == new.id)
        store.refusal = CocoaError(.fileWriteOutOfSpace)
        await model.beginNew()?.value
        #expect(model.problems[model.newOne]?.remedy == .tryAgain)
        #expect(model.openFile == new.id, "what was on screen is there still")
        #expect(names(model) == ["Silicon 2", "Silicon"])
        store.refusal = nil
        await model.open(old)?.value
        #expect(model.problems[model.newOne] == nil, "said until something else is chosen")
    }

    @Test func aNameIsTrimmedAndNeverEmpty() {
        let store = Store(), item = store.add("Silicon", 1), model = model(store)
        for name in ["  Silicon, thin edge\n", "", "   ", "Silicon, thin edge "] { model.rename(item, to: name) }
        #expect(store.renamed == ["Silicon, thin edge"])
        #expect(model.duplicate(item)?.name == "Silicon, thin edge 2")
        #expect(names(model) == ["Silicon, thin edge 2", "Silicon, thin edge"])
    }

    /// The name being changed: Escape drops what was typed, everything else keeps it.
    @Test func oneNameIsChangedAtATime() {
        let naming = LibraryNaming(), first = LibraryEntry.ID.known(UUID()), second = LibraryEntry.ID.known(UUID())
        var kept: [String] = []
        naming.begin(first, name: "Silicon") { kept.append("1 " + $0) }
        naming.text = "Silicon, thin"
        naming.begin(second, name: "Gold") { kept.append("2 " + $0) }
        #expect(kept == ["1 Silicon, thin"])
        // The first field leaves the screen after the second has come.
        naming.end(keeping: true, only: first)
        #expect(naming.id == second)
        naming.frame = CGRect(x: 10, y: 10, width: 100, height: 44)
        naming.tapped(at: CGPoint(x: 20, y: 20))
        #expect(naming.id == second)
        naming.text = "Gold 2"
        naming.end(keeping: false)
        naming.end(keeping: true, only: second)
        #expect(naming.id == nil)
        naming.begin(first, name: "Silicon, thin") { kept.append("3 " + $0) }
        naming.tapped(at: CGPoint(x: 20, y: 20))
        #expect(naming.id == nil)
        #expect(kept == ["1 Silicon, thin", "3 Silicon, thin"])
    }

    @Test func undoStandsInThePlaceOfOneThatWasRemoved() async {
        let store = Store(), item = store.add("Silicon", 5), other = store.add("Gold", 4)
        let model = model(store, [file("a", day: 7), file("b", day: 3)])
        await model.open(item)?.value
        model.remove(item)
        #expect(store.isShown == nil, "it is not on screen any more when the app is told")
        model.remove(other)
        #expect(names(model) == ["a", "(Silicon)", "(Gold)", "b"])
        model.undo(model.removed[0])
        #expect(names(model) == ["a", "Silicon", "(Gold)", "b"])
        #expect(model.openFile == nil)
    }

    @Test func undoLeavesAfterItsTime() async {
        let store = Store(), item = store.add("Silicon", 5), model = model(store)
        model.remove(item, undoFor: .milliseconds(1))
        let late = model.removed[0]
        for _ in 0..<2000 where !model.removed.isEmpty { try? await Task.sleep(for: .milliseconds(1)) }
        #expect(names(model) == [])
        model.undo(late)
        #expect(store.items.isEmpty, "the time is over")
    }

    /// The time of a first Remove does not end the Undo of a second.
    @Test func eachRemoveHasItsOwnTime() async {
        let store = Store(), item = store.add("Silicon", 5), short = store.add("Gold", 4), model = model(store)
        model.remove(item, undoFor: .milliseconds(1))
        model.undo(model.removed[0])
        model.remove(item, undoFor: .seconds(600))
        model.remove(short, undoFor: .milliseconds(30))
        for _ in 0..<2000 where model.removed.count > 1 { try? await Task.sleep(for: .milliseconds(1)) }
        #expect(names(model) == ["(Silicon)"])
    }

    @Test func whatCantComeBackOffersNoUndo() {
        let store = Store(), item = store.add("Silicon", 5), model = model(store)
        store.canBringBack = false
        model.remove(item)
        #expect(names(model) == [])
    }

    @Test func whileItOpensItIsNotRemoved() async {
        let store = Store(), item = store.add("Silicon", 5), model = model(store)
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        store.gate = gate
        let task = model.open(item)
        for _ in 0..<2000 where model.stage(of: item.id) == nil { await Task.yield() }
        model.remove(item)
        #expect(names(model) == ["Silicon"])
        // Stopped, then removed, while the app is still at it: it must not be said to be on screen afterwards.
        model.stop()
        model.remove(item)
        open.finish()
        await task?.value
        #expect(names(model) == ["(Silicon)"])
        #expect(model.openFile == nil)
    }

    @Test func removeAllLeavesThemAlone() {
        let store = Store()
        _ = store.add("Silicon", 5)
        let model = model(store, [file("a", day: 7)])
        model.clear()
        #expect(names(model) == ["Silicon"])
    }

    /// An opened .emsim becomes a simulation of the app's own; the file is only read.
    @Test func aFileTheAppTakesOverHasNoRow() async {
        let world = World(), store = Store(), item = store.add("Silicon", 5)
        world.add("/lab/s.emsim")
        let model = model(store, world: world) { _ in LibraryOpened(kind: "Simulation", kept: item.id) }
        await model.open(world.pick("/lab/s.emsim"))?.value
        #expect(names(model) == ["Silicon"])
        #expect(model.openFile == item.id)
        #expect(!model.isWorking)
        #expect(model.panelWish(for: nil)?.isShown == false)
        #expect(world.openScopes == 0)
        #expect(world.extraEnds == 0)
    }
}
