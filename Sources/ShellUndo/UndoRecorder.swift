import Foundation

// Every change a person makes by hand, on the window's own `UndoManager`: Edit > Undo and ⌘Z on the Mac, those and the three-finger
// gestures on iPad. A drag is one step however many positions it went through, and so is a run of arrow keys.
//
// The rules, which the apps' first undo types set (MarkUndo, FFTRegionUndo, FFTSpotUndo, ScaleUndo, DiffractionUndo, EELSReferenceUndo and
// ReplaceUndo):
// - A step runs only where the state is as the step left it, on the same file. Otherwise it changes nothing, offers no redo and tells `onOutcome`.
// - A change that changed nothing registers nothing, and keeps the redo there was.
// - Without an undo manager (a test, the agent door) the change is made all the same.
// - A step holds small states, never pixels, and never keeps a closed file alive.

/// What became of an undo or a redo, for the app's status line and VoiceOver, and to show the room it happened in.
public nonisolated struct UndoOutcome: Equatable, Sendable {
    public enum Direction: Sendable { case undo, redo }

    public let direction: Direction
    public let name: UndoName
    /// False when the step no longer fitted. It is off the list then, and nothing was changed.
    public let ran: Bool

    /// "Undone: Move FFT Box", "Not undone: Move FFT Box no longer fits what is there now".
    public var sentence: String {
        let done = direction == .undo ? "undone" : "redone"
        return ran ? "\(done.capitalized): \(name.text)" : "Not \(done): \(name.text) no longer fits what is there now"
    }
}

/// What all recorders share, whatever they record.
private enum UndoShared {
    /// The step registered last. Gone once its manager has let go of it.
    static weak var lastStep: AnyObject?
    /// How to drop each drag that is going on.
    static var openDrags: [ObjectIdentifier: (UndoManager) -> Void] = [:]
}

/// The undo of one thing in one model: its marks, its FFT box, its detector. Keep it beside the model, as long as the model lives: when
/// the recorder goes, its steps go. The closures get the model as their argument and must not capture it. Always hand in the same window's
/// undo manager: with another one, the steps on the first are dropped. Each step is an undo of its own; to make one of several, put them
/// between the manager's `beginUndoGrouping()` and `endUndoGrouping()`. In the event of such a group, or of anything else the app
/// registers itself, whatever follows joins it in one undo, a step too. A group in which nothing changes can leave an undo that does
/// nothing, as the manager has it: open one only for a change.
// `@MainActor` is the module's default anyway, but without the word Swift 6.2 refuses the `isolated deinit` when a release build imports the module.
@MainActor
public final class UndoRecorder<Target: AnyObject, Change: UndoChange> {
    public typealias State = Change.State

    /// A state and the file it belongs to.
    public struct Snapshot {
        let state: State
        let scope: AnyHashable?
    }

    /// Called after each undo and redo, and for one that could not run.
    public var onOutcome: ((Target, UndoOutcome) -> Void)?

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
        /// Cancelled, or undone while the finger was down: the rest of that drag is ignored until its end.
        case abandoned
    }

    private struct Nudge {
        weak var step: Step?
        let before: Snapshot
        let after: State
        let time: TimeInterval
    }

    private weak var target: Target?
    private let scope: (Target) -> AnyHashable?
    private let read: (Target) -> State
    private let write: (Target, State, Change) -> Void
    private let commit: (Target) -> Void
    private let token = Token()
    private weak var manager: UndoManager?
    private var phase = DragPhase.none {
        didSet {
            UndoShared.openDrags[ObjectIdentifier(self)] = isDragging ? { [weak self] in self?.dropDrag(on: $0) } : nil
        }
    }
    private var lastNudge: Nudge?

    /// Seconds since start-up; a test sets its own.
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    /// Arrow keys closer together than this are one step.
    private static var nudgeGap: TimeInterval { 1 }

    /// - Parameters:
    ///   - scope: The file, image or spectrum the state belongs to; a step does nothing once it is another. An id, never the image.
    ///   - read: The state an undo brings back: what the person set. Leave the selection out. A result that comes in by itself and should
    ///     come back too (a spot's answer) may be in it if `==` ignores it; compared, its arrival would make the step unfit.
    ///   - write: Makes the state the given one, by assigning it or by the change's edits, and asks for results again. It may refuse by
    ///     changing nothing.
    ///   - commit: For a model that shows a drag before it takes it: takes what is shown now. Runs when a drag ends or is
    ///     cancelled on the file it began on.
    public init(_ target: Target, scope: @escaping (Target) -> AnyHashable? = { _ in nil }, read: @escaping (Target) -> State,
                write: @escaping (Target, State, Change) -> Void, commit: @escaping (Target) -> Void = { _ in }) {
        self.target = target
        self.scope = scope
        self.read = read
        self.write = write
        self.commit = commit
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

    /// The state now, to `register` from once the change is made. For a result that comes later (Find Spots) take it just before the result
    /// is put in, or at the start if that already clears something: what the person changes in between is taken back with the step.
    public func snapshot() -> Snapshot? { target.map { Snapshot(state: read($0), scope: scope($0)) } }

    /// Registers what changed since `before`. Nothing when nothing did, or when another file is open by now.
    public func register(_ name: UndoName, since before: Snapshot, in manager: UndoManager?) {
        _ = registerStep(name, since: before, in: manager)
    }

    // MARK: A drag

    public var isDragging: Bool { if case .open = phase { true } else { false } }

    /// One position of a drag, a slider or a held handle. The first one begins the step, `endDrag` registers it. Call it for each position
    /// and make the change in `body`: after a cancel, or an undo with the finger still down, the rest of the drag is ignored.
    /// A drag that never gets its `endDrag` is taken back by the next undo, so give the view `endsUndoDrag(of:whenNoLonger:)`.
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

    /// The finger or the button went up, or the system ended the gesture: the whole drag is one step. Harmless when there is no
    /// drag, so a canvas that is told when a gesture begins can call it there too, and nothing of the one before is left.
    public func endDrag() {
        closeDrag()
        phase = .none
    }

    /// The drag was not meant (a second finger came down to zoom, Esc): back to where it began, with nothing to undo. The rest of it is
    /// ignored until `endDrag`. Something else that changed the same state during the drag goes back with it.
    public func cancelDrag() {
        guard case .open(let drag) = phase else { return }
        phase = .abandoned
        guard let target, scope(target) == drag.before.scope else { return }
        commit(target)
        guard let change = Change(from: read(target), to: drag.before.state) else { return }
        write(target, drag.before.state, change)
    }

    private func dropDrag(on manager: UndoManager) {
        if case .open(let drag) = phase, drag.manager === manager { cancelDrag() }
    }

    private func closeDrag() {
        guard case .open(let drag) = phase else { return }
        phase = .none
        guard let target, scope(target) == drag.before.scope else { return }
        commit(target)
        register(drag.name(drag.before.state, read(target)), since: drag.before, in: drag.manager)
    }

    // MARK: Arrow keys

    /// One press of an arrow key, or one repeat of a held one. Presses with the same name less than a second apart are one step, unless a
    /// recorder registered another step, or anything else one with another name, or something was undone or changed, between them.
    public func nudge(_ name: UndoName, in manager: UndoManager?, _ body: (Target) -> Void) {
        closeDrag()
        guard let target, let before = snapshot() else { return }
        body(target)
        guard let after = snapshot() else { return }
        let time = now()
        if let last = lastNudge, let step = last.step, step === UndoShared.lastStep, step.name == name, step.scope == after.scope,
           time - last.time < Self.nudgeGap, let manager, manager === self.manager, !manager.canRedo, manager.undoActionName == name.text,
           Change(from: last.after, to: before.state) == nil, let back = Change(from: after.state, to: last.before.state) {
            step.change = back
            lastNudge = Nudge(step: step, before: last.before, after: after.state, time: time)
        } else if let step = registerStep(name, since: before, in: manager) {
            lastNudge = Nudge(step: step, before: before, after: after.state, time: time)
        }
    }

    // MARK: Forgetting

    /// Takes this thing's steps off the undo list. For a file that closes while its window stays.
    public func forget() {
        phase = .none
        lastNudge = nil
        dropSteps()
    }

    private func dropSteps() {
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
        if self.manager !== manager { dropSteps() }
        self.manager = manager
        inOwnGroup(on: manager) {
            manager.registerUndo(withTarget: token) { [token, weak manager] _ in
                // Undo comes from the menu, a key or a gesture, on the main thread.
                MainActor.assumeIsolated {
                    guard let manager else { return }
                    token.recorder?.run(step, on: manager)
                }
            }
            manager.setActionName(step.name.text)
        }
        UndoShared.lastStep = step
    }

    /// Runs `body` in an undo group of its own, closed when it returns. A manager that groups by event keeps the event's group open until
    /// the run loop turns, so two steps in one event, or two key presses the main thread got late, would be one undo. Inside a group that
    /// is open already the step goes into that one: the app's around several steps, the manager's while it undoes, or the event's when
    /// something else registered in this event. None of those is closed here: whoever opened a group ends it, and an app
    /// whose manager finds its event's group gone when the run loop turns is stopped.
    private func inOwnGroup(on manager: UndoManager, _ body: () -> Void) {
        guard manager.isUndoRegistrationEnabled, !manager.isUndoing, !manager.isRedoing, manager.groupingLevel == 0 else { return body() }
        let groupsByEvent = manager.groupsByEvent
        // Off until the group is closed: with it on, the manager opens its event's group around this one.
        manager.groupsByEvent = false
        manager.beginUndoGrouping()
        body()
        manager.endUndoGrouping()
        manager.groupsByEvent = groupsByEvent
    }

    private func run(_ step: Step, on manager: UndoManager) {
        for drop in UndoShared.openDrags.values { drop(manager) }
        let done = runs(step, on: manager)
        if let target { onOutcome?(target, UndoOutcome(direction: manager.isRedoing ? .redo : .undo, name: step.name, ran: done)) }
    }

    private func runs(_ step: Step, on manager: UndoManager) -> Bool {
        guard let target, scope(target) == step.scope else { return false }
        let current = read(target)
        guard let next = step.change.applied(to: current) else { return false }
        write(target, next, step.change)
        // Read again, not assumed: the way back starts from what the model made of it, and there is none if it refused.
        guard let back = Change(from: read(target), to: current) else { return false }
        // Registered while the manager is undoing, it becomes the redo (and, while redoing, the undo).
        put(Step(name: step.name, scope: step.scope, change: back), on: manager)
        return true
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
