import Foundation

// What one undo step takes back, as a value: from one state to another, and only where the state is still the one the step left.

/// The difference a step made to `State`. A step can be run only on a state it fits, so nothing done since is lost.
public nonisolated protocol UndoChange<State> {
    associatedtype State
    /// Nil when the two states are the same: there is nothing to undo.
    init?(from: State, to: State)
    /// `state` with the change made to it, or nil when it no longer fits.
    func applied(to state: State) -> State?
}

/// The whole state at once, for a thing that is one value: the FFT box, a detector, a calibration ring and its scale. It fits only while
/// the state is exactly the one the step left.
public nonisolated struct ValueChange<State: Equatable>: UndoChange {
    public let from: State
    public let to: State

    public init?(from: State, to: State) {
        guard from != to else { return nil }
        self.from = from
        self.to = to
    }

    public func applied(to state: State) -> State? { state == from ? to : nil }
}

extension ValueChange: Sendable where State: Sendable {}

/// Items of a list that were added, removed, moved or changed, for marks, rings, spots and phases. It fits while those items are as the
/// step left them; all others are left alone, so an undo keeps a mark added or edited since. Ids are unique in a list. Where a removal
/// also changes another item (the next phase becomes the matrix), write the room's own change around this one, or an edit of that item
/// would stop the undo.
public nonisolated struct ListChange<Item: Identifiable & Equatable>: UndoChange {
    /// One edit of the list. A room whose list keeps books (a history, results per mark) runs these through its own methods, in order
    /// (`edits(on:)`).
    public enum Edit {
        case remove(Item.ID)
        case replace(Item)
        case insert(Item, at: Int)
    }

    private struct Place {
        let index: Int
        let item: Item
    }

    private let taken: [Place]
    private let put: [Place]
    private let replaced: [(from: Item, to: Item)]

    public init?(from: [Item], to: [Item]) {
        var taken: [Place] = [], put: [Place] = []
        for step in to.map(\.id).difference(from: from.map(\.id)) {
            switch step {
            case .remove(let index, _, _): taken.append(Place(index: index, item: from[index]))
            case .insert(let index, _, _): put.append(Place(index: index, item: to[index]))
            }
        }
        let gone = Set(taken.map(\.item.id))
        let new = Dictionary(to.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let replaced = from.compactMap { old -> (from: Item, to: Item)? in
            guard !gone.contains(old.id), let now = new[old.id], now != old else { return nil }
            return (old, now)
        }
        guard !(taken.isEmpty && put.isEmpty && replaced.isEmpty) else { return nil }
        self.taken = taken
        self.put = put.sorted { $0.index < $1.index }
        self.replaced = replaced
    }

    /// The edits that make the change to `state`, a list it fits: first what goes, then what changes, then what comes, each at its place,
    /// or at the end of a list that has become shorter.
    public func edits(on state: [Item]) -> [Edit] {
        let left = state.count - taken.count
        return taken.map { .remove($0.item.id) } + replaced.map { .replace($0.to) }
            + put.enumerated().map { .insert($1.item, at: min($1.index, left + $0)) }
    }

    public func applied(to state: [Item]) -> [Item]? {
        let now = Dictionary(state.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let gone = Set(taken.map(\.item.id))
        guard taken.allSatisfy({ now[$0.item.id] == $0.item }), replaced.allSatisfy({ now[$0.from.id] == $0.from }),
              put.allSatisfy({ now[$0.item.id] == nil || gone.contains($0.item.id) }) else { return nil }
        return edits(on: state).reduce(into: state) { list, edit in
            switch edit {
            case .remove(let id): list.removeAll { $0.id == id }
            case .replace(let item): if let index = list.firstIndex(where: { $0.id == item.id }) { list[index] = item }
            case .insert(let item, let index): list.insert(item, at: index)
            }
        }
    }
}
