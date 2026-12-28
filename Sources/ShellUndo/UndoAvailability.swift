import Foundation
import Observation

// `UndoManager` cannot be observed, so buttons that show what it can do need this beside it.

/// Whether the window can undo and redo, and what, kept current for the undo buttons.
// `@MainActor` written out: see `UndoRecorder`.
@MainActor
@Observable
public final class UndoAvailability {
    public private(set) var canUndo = false
    public private(set) var canRedo = false
    /// "Undo Move FFT Box", in the system's words; "Undo" when there is nothing.
    public private(set) var undoTitle = "Undo"
    public private(set) var redoTitle = "Redo"

    @ObservationIgnored private weak var manager: UndoManager?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    public init() {}

    isolated deinit { stopObserving() }

    /// Follows the window's manager from now on; nil when the window has none.
    public func follow(_ manager: UndoManager?) {
        stopObserving()
        self.manager = manager
        refresh()
        guard let manager else { return }
        // Not `NSUndoManagerCheckpoint`: reading `canRedo` posts it.
        let names: [Notification.Name] = [.NSUndoManagerDidCloseUndoGroup, .NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange,
                                          .undoStepsForgotten]
        observers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: manager, queue: nil) { [weak self] _ in
                // An undo manager lives on the main thread and posts there.
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
    }

    public func undo() {
        guard let manager, manager.canUndo else { return refresh() }
        manager.undo()
    }

    public func redo() {
        guard let manager, manager.canRedo else { return refresh() }
        manager.redo()
    }

    /// Reads the manager again. Needed only after something else called its `removeAllActions`.
    public func refresh() {
        canUndo = manager?.canUndo ?? false
        canRedo = manager?.canRedo ?? false
        undoTitle = canUndo ? manager?.undoMenuItemTitle ?? "Undo" : "Undo"
        redoTitle = canRedo ? manager?.redoMenuItemTitle ?? "Redo" : "Redo"
    }

    private func stopObserving() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
    }
}
