import Foundation
import XCTest
@testable import ShellUndo

nonisolated struct Point: Equatable, Sendable { var x: Double, y: Double }

/// A mark as the Image room keeps it.
nonisolated struct Mark: Identifiable, Equatable, Sendable {
    var id: Int
    var points: [Point] = [Point(x: 0, y: 0), Point(x: 10, y: 0)]
    var width = 1

    var outline: UndoOutline { .points(points.map { ($0.x, $0.y) }) }
}

nonisolated struct Box: Equatable, Sendable {
    var x: Double, y: Double, side: Double

    var outline: UndoOutline { .box(x: x, y: y, width: side, height: side) }
}

final class Picture {
    var file: Int? = 1
    var marks: [Mark] = []
    var box: Box? = Box(x: 10, y: 10, side: 64)
}

@MainActor func makeManager() -> UndoManager {
    let manager = UndoManager()
    manager.groupsByEvent = false
    return manager
}

/// What `body` registers is one undo: a group of the test's own around it.
@MainActor func act(_ manager: UndoManager, _ body: () -> Void) {
    manager.beginUndoGrouping()
    body()
    manager.endUndoGrouping()
}

/// One event of the app: a group it left open is closed when the run loop turns. A recorder leaves none open.
@MainActor func event(_ manager: UndoManager, _ body: () -> Void) {
    body()
    for _ in 0..<100 where manager.groupingLevel > 0 { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
}

@MainActor func boxRecorder(_ picture: Picture) -> UndoRecorder<Picture, ValueChange<Box?>> {
    UndoRecorder(picture, scope: { $0.file }, \.box)
}

@MainActor func markRecorder(_ picture: Picture) -> UndoRecorder<Picture, ListChange<Mark>> {
    UndoRecorder(picture, scope: { $0.file }, \.marks)
}
