import Foundation

// Every change a person makes by hand, on the window's own `UndoManager`: Edit > Undo and ⌘Z on the Mac, those and the three-finger
// gestures on iPad. A drag is one step however many positions it went through, and so is a run of arrow keys.
//
// The rules, which the apps' first undo types set (MarkUndo, FFTRegionUndo, FFTSpotUndo, ScaleUndo, DiffractionUndo, EELSReferenceUndo and
// ReplaceUndo):
// - A step runs only where the state is as the step left it, on the same file. Otherwise it changes nothing, offers no redo and says so.
// - A change that changed nothing registers nothing, and keeps the redo there was.
// - Without an undo manager (a test, the agent door) the change is made all the same.
// - A step holds small states, never pixels, and never keeps a closed file alive.

/// What became of an undo or a redo, for the app's status line and VoiceOver, and to show the room it happened in.
public nonisolated struct UndoOutcome: Equatable, Sendable {
    public enum Direction: Sendable { case undo, redo }
    /// Why a step could not run. It is off the list then, and nothing was changed.
    public enum Refusal: Sendable { case changedSince, otherFile }

    public let direction: Direction
    public let name: UndoName
    /// Nil when the step ran.
    public let refusal: Refusal?

    /// "Undone: Move FFT Box", "Not undone: Import Labels is from another file or image".
    public var sentence: String {
        let done = direction == .undo ? "undone" : "redone"
        return switch refusal {
        case nil: "\(done.capitalized): \(name.text)"
        case .otherFile: "Not \(done): \(name.text) is from another file or image"
        case .changedSince: "Not \(done): something else has changed since \(name.text)"
        }
    }
}

/// The undo of one thing in one model: its marks, its FFT box, its detector. Keep it beside the model, as long as the model lives: when
/// the recorder goes, its steps go. `read` and `write` get the model as their argument and must not capture it.
public final class UndoRecorder<Target: AnyObject, Change: UndoChange> {
    public typealias State = Change.State

    /// A state and the file it belongs to.
    public struct Snapshot {
        let state: State
        let scope: AnyHashable?
    }

    /// Called after each undo and redo, and for one that could not run.
    public var onOutcome: ((UndoOutcome) -> Void)?

    private final class Step {
        let name: UndoName
        let scope: AnyHashable?
        var change: Change

        init(name: UndoName, scope: AnyHashable?, change: Change) {
            self.name = name
            self.scope = scope
            self.change = change
        }
    }

    /// What the undo manager is given as the target. It keeps no strong reference to a target, so each registered step holds this, and a
    /// step whose recorder is gone finds nil here.
    private final class Token {
        weak var recorder: UndoRecorder?
    }

    private struct Drag {
        let name: (State, State) -> UndoName
        let before: Snapshot
        weak var manager: UndoManager?
    }

    private enum DragPhase {
        case none
        case open(Drag)
        /// An undo ran while the finger was down: the rest of that drag is ignored.
        case abandoned
    }

    private struct Nudge {
        let step: Step
        let before: Snapshot
        let after: State
        let time: TimeInterval
    }

    private weak var target: Target?
    private let scope: (Target) -> AnyHashable?
    private let read: (Target) -> State
    private let write: (Target, State, Change) -> Void
    private let token = Token()
    private weak var manager: UndoManager?
    private var phase = DragPhase.none
    private var lastNudge: Nudge?

    /// Seconds since start-up; a test sets its own.
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    /// Arrow keys closer together than this are one step.
    private static var nudgeGap: TimeInterval { 1 }

    /// - Parameters:
    ///   - scope: The file, image or spectrum the state belongs to; a step does nothing once it is another. An id, never the image.
    ///   - read: The state an undo brings back. Leave the selection and everything computed out of it.
    ///   - write: Makes the state the given one, by assigning it or by the change's edits, and asks for results again. It may refuse by
    ///     changing nothing.
    public init(_ target: Target, scope: @escaping (Target) -> AnyHashable? = { _ in nil }, read: @escaping (Target) -> State,
                write: @escaping (Target, State, Change) -> Void) {
        self.target = target
        self.scope = scope
        self.read = read
        self.write = write
        token.recorder = self
    }

    isolated deinit { forget() }

    // MARK: One change

    /// Makes a change in one go (a button, a typed value, ⌫) and registers it.
    public func perform(_ name: UndoName, in manager: UndoManager?, _ body: (Target) -> Void) {
        closeDrag()
        guard let target, let before = snapshot() else { return }
        body(target)
        register(name, since: before, in: manager)
    }

    /// The state now, for a change whose result comes later (Find Spots): take it at the start and `register` at the end.
    public func snapshot() -> Snapshot? { target.map { Snapshot(state: read($0), scope: scope($0)) } }

    /// Registers what changed since `before`. Nothing when nothing did, or when another file is open by now.
    public func register(_ name: UndoName, since before: Snapshot, in manager: UndoManager?) {
        lastNudge = nil
        _ = registerStep(name, since: before, in: manager)
    }

    // MARK: A drag

    public var isDragging: Bool { if case .open = phase { true } else { false } }

    /// One position of a drag, a slider or a held handle. The first one begins the step, `endDrag` registers it. Call it for each position
    /// and make the change in `body`: after an undo with the finger still down the rest of the drag is ignored.
    public func drag(_ name: UndoName, in manager: UndoManager?, _ body: (Target) -> Void) {
        drag({ _, _ in name }, in: manager, body)
    }

    /// As `drag(_:in:_:)`, named at the end from the states before and after ("Move FFT Box" or "Resize FFT Box").
    public func drag(_ name: @escaping (_ before: State, _ after: State) -> UndoName, in manager: UndoManager?, _ body: (Target) -> Void) {
        guard let target else { return }
        switch phase {
        case .abandoned: return
        case .open: break
        case .none:
            guard let before = snapshot() else { return }
            phase = .open(Drag(name: name, before: before, manager: manager))
        }
        body(target)
    }

    /// The finger or the button went up, or the system ended the gesture: the whole drag is one step. Harmless when there is no drag.
    public func endDrag() {
        closeDrag()
        phase = .none
    }

    /// The drag was not meant (a second finger came down to zoom, Esc): back to where it began, with nothing to undo.
    public func cancelDrag() {
        if case .open(let drag) = phase { revert(to: drag.before) }
        phase = .none
    }

    private func closeDrag() {
        guard case .open(let drag) = phase else { return }
        phase = .none
        guard let after = snapshot() else { return }
        register(drag.name(drag.before.state, after.state), since: drag.before, in: drag.manager)
    }

    private func revert(to before: Snapshot) {
        guard let target, scope(target) == before.scope, let change = Change(from: read(target), to: before.state) else { return }
        write(target, before.state, change)
    }

    // MARK: Arrow keys

    /// One press of an arrow key, or one repeat of a held one. Presses with the same name less than a second apart are one step, unless
    /// something else changed or was undone between them.
    public func nudge(_ name: UndoName, in manager: UndoManager?, _ body: (Target) -> Void) {
        closeDrag()
        guard let target, let before = snapshot() else { return }
        body(target)
        guard let after = snapshot() else { return }
        let time = now()
        if let last = lastNudge, last.step.name == name, last.step.scope == after.scope, time - last.time < Self.nudgeGap,
           let manager, manager === self.manager, manager.canUndo, !manager.canRedo,
           Change(from: last.after, to: before.state) == nil, let back = Change(from: after.state, to: last.before.state) {
            last.step.change = back
            lastNudge = Nudge(step: last.step, before: last.before, after: after.state, time: time)
        } else if let step = registerStep(name, since: before, in: manager) {
            lastNudge = Nudge(step: step, before: before, after: after.state, time: time)
        }
    }

    // MARK: Forgetting

    /// Takes this thing's steps off the undo list. For a file that closes while its window stays.
    public func forget() {
        phase = .none
        lastNudge = nil
        guard let manager else { return }
        manager.removeAllActions(withTarget: token)
        NotificationCenter.default.post(name: .undoStepsForgotten, object: manager)
    }

    // MARK: Steps

    private func registerStep(_ name: UndoName, since before: Snapshot, in manager: UndoManager?) -> Step? {
        guard let manager, let now = snapshot(), now.scope == before.scope, let change = Change(from: now.state, to: before.state)
        else { return nil }
        let step = Step(name: name, scope: now.scope, change: change)
        put(step, on: manager)
        return step
    }

    private func put(_ step: Step, on manager: UndoManager) {
        if self.manager !== manager { self.manager?.removeAllActions(withTarget: token) }
        self.manager = manager
        manager.registerUndo(withTarget: token) { [token, weak manager] _ in
            // Undo comes from the menu, a key or a gesture, on the main thread.
            MainActor.assumeIsolated {
                guard let manager else { return }
                token.recorder?.run(step, on: manager)
            }
        }
        manager.setActionName(step.name.text)
    }

    private func run(_ step: Step, on manager: UndoManager) {
        lastNudge = nil
        if case .open(let drag) = phase {
            revert(to: drag.before)
            phase = .abandoned
        }
        let direction: UndoOutcome.Direction = manager.isRedoing ? .redo : .undo
        func say(_ refusal: UndoOutcome.Refusal?) { onOutcome?(UndoOutcome(direction: direction, name: step.name, refusal: refusal)) }
        guard let target, scope(target) == step.scope else { return say(.otherFile) }
        let current = read(target)
        guard let next = step.change.applied(to: current) else { return say(.changedSince) }
        write(target, next, step.change)
        // Read again, not assumed: the way back starts from what the model made of it.
        guard let back = Change(from: read(target), to: current) else { return say(.changedSince) }
        // Registered while the manager is undoing, it becomes the redo (and, while redoing, the undo).
        put(Step(name: step.name, scope: step.scope, change: back), on: manager)
        say(nil)
    }
}

extension UndoRecorder {
    /// For a state that is one property of the model and needs nothing else done when it is set.
    public convenience init(_ target: Target, scope: @escaping (Target) -> AnyHashable? = { _ in nil },
                            _ property: ReferenceWritableKeyPath<Target, State>) {
        self.init(target, scope: scope, read: { $0[keyPath: property] }, write: { target, state, _ in target[keyPath: property] = state })
    }
}

extension Notification.Name {
    /// Steps were taken off an undo manager, which itself says nothing about it.
    nonisolated static let undoStepsForgotten = Notification.Name("EMSuiteUI.undoStepsForgotten")
}
