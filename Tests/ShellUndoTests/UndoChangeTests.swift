//
//  UndoChangeTests.swift
//  A step as a value (plan 2.25): it takes back what it did and nothing else, and refuses a state it does not fit.
//

import XCTest
@testable import ShellUndo

nonisolated final class UndoChangeTests: XCTestCase {
    private func list(_ ids: Int...) -> [Mark] { ids.map { Mark(id: $0) } }

    func testTheSameStateIsNoChange() {
        XCTAssertNil(ValueChange(from: 3, to: 3))
        XCTAssertNil(ListChange(from: list(1, 2), to: list(1, 2)))
        XCTAssertNil(ListChange<Mark>(from: [], to: []))
    }

    func testAValueFitsOnlyTheStateItStartsFrom() throws {
        let change = try XCTUnwrap(ValueChange(from: 3, to: 5))
        XCTAssertEqual(change.applied(to: 3), 5)
        XCTAssertNil(change.applied(to: 4))
    }

    /// Every change between two lists of up to four marks, one of them edited or not: applied it gives exactly the other list.
    func testAListChangeReachesTheOtherListWhateverChanged() throws {
        func arrangements(_ ids: [Int]) -> [[Int]] {
            [[]] + ids.flatMap { first in arrangements(ids.filter { $0 != first }).map { [first] + $0 } }
        }
        let all = arrangements([1, 2, 3, 4])
        XCTAssertEqual(all.count, 65)
        for from in all {
            for to in all {
                for edited in [0, 2] {
                    let before = from.map { Mark(id: $0) }, after = to.map { Mark(id: $0, width: $0 == edited ? 7 : 1) }
                    guard let change = ListChange(from: before, to: after) else { XCTAssertEqual(before, after); continue }
                    XCTAssertEqual(change.applied(to: before), after, "\(from) to \(to), edited \(edited)")
                }
            }
        }
    }

    func testAMarkAddedOrEditedSinceIsKept() throws {
        let removal = try XCTUnwrap(ListChange(from: list(1, 3), to: list(1, 2, 3)))
        var now = list(1, 3, 4)
        now[0].width = 9
        let back = try XCTUnwrap(removal.applied(to: now))
        XCTAssertEqual(back.map(\.id), [1, 2, 3, 4], "back in its place, the new one still there")
        XCTAssertEqual(back[0].width, 9, "and the other's edit")
    }

    func testAListChangeRefusesWhatItsMarksAreNoLonger() throws {
        let change = try XCTUnwrap(ListChange(from: list(1, 2), to: [Mark(id: 1, width: 5), Mark(id: 3)]))
        XCTAssertNotNil(change.applied(to: list(1, 2)))
        XCTAssertNil(change.applied(to: list(1)), "the mark to take away is gone")
        XCTAssertNil(change.applied(to: [Mark(id: 1), Mark(id: 2, width: 3)]), "or was changed")
        XCTAssertNil(change.applied(to: [Mark(id: 1, width: 2), Mark(id: 2)]), "so was the mark to change")
        XCTAssertNil(change.applied(to: list(1, 2, 3)), "the mark to put back is there already")
    }

    func testAShorterListTakesTheMarkAtItsEnd() throws {
        let change = try XCTUnwrap(ListChange(from: list(1, 2), to: list(1, 2, 3)))
        XCTAssertEqual(change.applied(to: list(1))?.map(\.id), [1, 3])
    }
}
