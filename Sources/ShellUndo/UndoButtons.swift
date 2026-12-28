import SwiftUI

/// Undo and Redo for a toolbar or a row of controls, with the system's symbols. VoiceOver and the pointer's help say what they take back
/// ("Undo Move FFT Box"). They bring no keyboard shortcut: ⌘Z and ⇧⌘Z belong to the Edit menu, which works on the same manager.
public struct UndoButtons: View {
    private let availability: UndoAvailability
    private let showsRedo: Bool
    private let side: CGFloat?

    /// - Parameters:
    ///   - showsRedo: False where there is no room for both (an iPad window under 700 pt); the keyboard and three fingers redo.
    ///   - side: The least width and height of a button, at least 44 for a finger. Nil in a toolbar, which sizes its own.
    public init(_ availability: UndoAvailability, showsRedo: Bool = true, side: CGFloat? = nil) {
        self.side = side
        self.availability = availability
        self.showsRedo = showsRedo
    }

    public var body: some View {
        button(availability.undoTitle, systemImage: "arrow.uturn.backward", identifier: "undo", action: availability.undo)
            .disabled(!availability.canUndo)
        if showsRedo {
            button(availability.redoTitle, systemImage: "arrow.uturn.forward", identifier: "redo", action: availability.redo)
                .disabled(!availability.canRedo)
        }
    }

    private func button(_ title: String, systemImage: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .frame(minWidth: side, minHeight: side)
                .contentShape(.rect)
        }
        .help(title)
        .accessibilityIdentifier(identifier)
    }
}

extension View {
    /// Keeps `availability` on this window's undo manager. Put it on the window's content, not inside its toolbar.
    public func followsWindowUndo(_ availability: UndoAvailability) -> some View { modifier(WindowUndoFollower(availability: availability)) }

    /// Ends the recorder's drag when the gesture's `@GestureState` flag goes back to false, or the view goes. A gesture the system cancels
    /// never calls `onEnded`; without this the next undo would take that drag
    /// back, or the next drag would join it.
    public func endsUndoDrag<Target, Change>(of recorder: UndoRecorder<Target, Change>, whenNoLonger dragging: Bool) -> some View {
        onChange(of: dragging) { _, now in
            if !now { recorder.endDrag() }
        }
        .onDisappear { recorder.endDrag() }
    }
}

private struct WindowUndoFollower: ViewModifier {
    let availability: UndoAvailability
    @Environment(\.undoManager) private var undoManager

    func body(content: Content) -> some View {
        content.onChange(of: undoManager.map(ObjectIdentifier.init), initial: true) { availability.follow(undoManager) }
    }
}
