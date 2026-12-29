//
//  CanvasModel.swift
//  Role: one picture's canvas: the marks and the tool on one side, the zoom on the other, and every touch given to exactly one of them.
//        The view only reports where touches are; tests report made-up ones.
//

import CoreGraphics
import Observation
import ShellControls

@MainActor
@Observable
public final class CanvasModel {
    /// The marks, the tool in hand and the selection.
    public private(set) var touch: CanvasTouch
    /// The picture's zoom, shared with the zoom buttons and View > Zoom.
    @ObservationIgnored public let zoom: PaneZoomModel
    /// The picture in pixels.
    public private(set) var image: CGSize
    public private(set) var pane: CGSize = .zero
    private var fit: CGRect?
    private var clear: CGRect?
    private var covered: [CGRect] = []
    /// A pointer or the Pencil hovering over the picture; nil beside it.
    public private(set) var hover: CanvasHover?
    /// Called when a gesture, a key or an action has changed the marks: the place for undo and saving.
    @ObservationIgnored public var onChange: ((CanvasChange) -> Void)?

    /// Called when a press of the Pencil asks for the tools, with the Pencil's place in the pane's points where it is known.
    @ObservationIgnored public var onPalette: ((CGPoint?) -> Void)?

    @ObservationIgnored private var fingers = CanvasFingers()
    /// The tool before the one in hand; the outer nil until there was one.
    @ObservationIgnored private var previousTool: CanvasShape??

    public init(image: CGSize, marks: [CanvasMark] = [], tool: CanvasShape? = nil, zoom: PaneZoomModel? = nil) {
        self.image = image
        self.touch = CanvasTouch(marks: marks, tool: tool)
        self.zoom = zoom ?? PaneZoomModel()
    }

    // MARK: What the app sets

    public var marks: [CanvasMark] {
        get { touch.marks }
        set { touch.setMarks(newValue) }
    }

    public var tool: CanvasShape? {
        get { touch.tool }
        set {
            guard newValue != touch.tool else { return }
            previousTool = .some(touch.tool)
            touch.tool = newValue
        }
    }

    public var selection: CanvasMark.ID? {
        get { touch.selection }
        set { touch.select(newValue) }
    }

    /// False: only the Pencil and a pointer draw, and one finger moves the picture. The view follows the iPad's own setting.
    public var fingersDraw: Bool {
        get { touch.fingersDraw }
        set { touch.fingersDraw = newValue }
    }

    /// True: a rectangle or an ellipse is as wide as it is high, in image pixels, once it is drawn or a corner of it is dragged. Its points
    /// are then the corner that stays and the one in hand.
    public var boxesAreSquare: Bool {
        get { touch.boxesAreSquare }
        set { touch.boxesAreSquare = newValue }
    }

    /// True: the selected rectangle or ellipse also moves by its inside, with or without a tool, and a tap inside one selects it.
    public var boxesMoveByInside: Bool {
        get { touch.boxesMoveByInside }
        set { touch.boxesMoveByInside = newValue }
    }

    /// The view's size, with the places in it as `CanvasGeometry` takes them. `PictureCanvas` calls it.
    public func setPane(_ size: CGSize, fit: CGRect? = nil, clear: CGRect? = nil, covered: [CGRect] = []) {
        if covered != self.covered { self.covered = covered }
        guard size != pane || fit != self.fit || clear != self.clear else { return }
        pane = size
        self.fit = fit
        self.clear = clear
        zoom.box = geometry.box
        zoom.update { $0.settle(in: geometry.box) }
        pictureMoved()
    }

    // MARK: What the app reads

    public var geometry: CanvasGeometry { CanvasGeometry(image: image, pane: pane, fit: fit, clear: clear, covered: covered, zoom: zoom.state) }

    /// The image point the touch works on, or the one under a hovering pointer: what a readout shows.
    public var focus: CGPoint? { touch.focus(in: geometry) ?? hover.flatMap { geometry.pixel(at: $0.location) } }

    // MARK: Changes without a touch

    /// Deletes the selected mark, or gives up an angle that has only one arm.
    public func removeSelection() {
        if touch.unfinished != nil { touch.dropUnfinished() } else { report(touch.removeSelection()) }
    }

    /// Whether `removeSelection()` has something to remove.
    public var canRemove: Bool { selection != nil || touch.unfinished != nil }

    /// Moves the selected mark, or one of its handles, by whole or part pixels.
    public func nudge(by delta: CGSize, handle: Int? = nil) { report(touch.nudge(by: delta, handle: handle, in: image)) }

    // MARK: Touches

    public func handle(_ event: CanvasEvent) {
        switch event {
        case .began(let contact): began(contact)
        case .moved(let contact): moved(contact)
        case .ended(let contact): ended(contact)
        case .cancelled(let contact): cancelled(contact)
        case .corrected(let contact): touch.corrected(contact, in: geometry)
        case .hovered(let hover): hovered(hover)
        case .pressed(let press): pressed(press)
        }
    }

    /// While a mark is being drawn a press does nothing: a hand that draws also squeezes.
    private func pressed(_ press: CanvasPencilPress) {
        guard !touch.isActive else { return }
        switch press.wish {
        case .nothing: break
        case .palette: onPalette?(press.location ?? hover?.location)
        // There is no eraser: a mark is taken in hand and deleted. So this puts the tool down and takes it up again.
        case .eraser where tool != nil: tool = nil
        case .eraser, .previousTool: if let previousTool { tool = previousTool }
        }
    }

    func began(_ contact: CanvasContact) {
        if contact.source == .finger { fingers.land(contact, whilePenDraws: touch.contact.map { $0.source != .finger } ?? false) }
        if contact.source != .finger { fingers.penLands() }
        // A hand beside a Pencil that moves the picture is no first finger: it takes no mark and draws none.
        if contact.source == .finger, fingers.hasPen { touch.rests(contact); return moveFingers() }
        let takes = touch.began(contact, in: geometry)
        if !takes, contact.source != .finger { fingers.land(contact, whilePenDraws: false) }
        moveFingers()
    }

    func moved(_ contact: CanvasContact) {
        fingers.move(contact)
        touch.moved(contact, in: geometry)
        moveFingers()
    }

    /// Returns whether the touch changed a mark, found one, or was a hand at rest; a double tap that did none of these fits the picture.
    @discardableResult
    func ended(_ contact: CanvasContact) -> Bool {
        fingers.move(contact)
        moveFingers()
        let rested = fingers.isResting(contact.id)
        let change = touch.ended(contact, in: geometry)
        fingers.lift(contact.id)
        moveFingers()
        report(change)
        return rested || change != nil || touch.selection != nil || touch.unfinished != nil
    }

    func cancelled(_ contact: CanvasContact) {
        touch.cancelled(contact)
        fingers.lift(contact.id)
        moveFingers()
    }

    private func hovered(_ next: CanvasHover?) {
        let pixel = next.flatMap { geometry.pixel(at: $0.location) }
        let over = pixel.map { CGRect(origin: .zero, size: image).contains($0) } ?? false
        hover = over ? next : nil
        zoom.pointer = next.map { geometry.inBox($0.location) }
    }

    /// The zoom changed by a button, a key, the wheel or a trackpad.
    public func pictureMoved() {
        if touch.isActive { touch.pictureMoved(to: geometry) }
    }

    private func moveFingers() {
        let before = zoom.state
        fingers.apply(to: zoom, drawing: touch.contact?.id, geometry: geometry)
        if zoom.state != before { pictureMoved() }
    }

    private func report(_ change: CanvasChange?) {
        if let change { onChange?(change) }
    }
}

/// The touches that move the picture: two fingers zoom and pan it together, one drags it.
nonisolated struct CanvasFingers {
    private var locations: [Int: CGPoint] = [:]
    /// Those of them that are a Pencil or a pointer.
    private var pens: Set<Int> = []
    /// Fingers of a hand that holds or rests beside the Pencil: alone they do nothing, two that landed after it zoom.
    private var resting: Set<Int> = []
    /// Fingers that lay there when the Pencil or a pointer landed: the hand that holds it. They do nothing until they lift.
    private var hand: Set<Int> = []
    private var grip: Grip?

    private struct Grip: Equatable {
        var ids: Set<Int>
        var middle: CGPoint
        var spread: CGFloat
        /// A single finger moves the picture once it has moved as far as a drag.
        var holds: Bool
        /// Two fingers have moved, so they are not a hand at rest.
        var hasMoved = false
    }

    mutating func land(_ contact: CanvasContact, whilePenDraws: Bool) {
        locations[contact.id] = contact.location
        if contact.source != .finger { pens.insert(contact.id) } else if whilePenDraws || !pens.isEmpty { resting.insert(contact.id) }
    }

    /// Every finger already there is a hand at rest, but for two that are zooming: they go on.
    mutating func penLands() {
        let there = Set(locations.keys).subtracting(pens)
        resting.formUnion(there)
        if let grip, grip.ids.count == 2, grip.hasMoved { hand.formUnion(there.subtracting(grip.ids)) } else { hand.formUnion(there) }
    }

    var hasPen: Bool { !pens.isEmpty }

    func isResting(_ id: Int) -> Bool { resting.contains(id) }

    mutating func move(_ contact: CanvasContact) {
        if locations[contact.id] != nil { locations[contact.id] = contact.location }
    }

    mutating func lift(_ id: Int) {
        locations[id] = nil
        pens.remove(id)
        resting.remove(id)
        hand.remove(id)
    }

    /// Each time a finger lands or lifts, what is shown is kept and the fingers there now take hold anew, so the picture never jumps.
    @MainActor
    mutating func apply(to model: PaneZoomModel, drawing: Int?, geometry: CanvasGeometry) {
        let box = geometry.box
        // Only the first two count: a third finger must not shift the middle.
        var ids = Set(locations.keys.filter { $0 != drawing && !hand.contains($0) && !pens.contains($0) }.sorted().prefix(2))
        if ids.count == 1, !resting.isDisjoint(with: ids) { ids = [] }
        if ids.count < 2, let pen = pens.min() { ids = [pen] }
        guard !ids.isEmpty else {
            if grip != nil { model.update { $0.settle(in: box) } }
            grip = nil
            return
        }
        let points = ids.sorted().compactMap { locations[$0] }
        let (middle, spread) = Self.measure(points)
        guard let held = grip, held.ids == ids else {
            model.update { $0.settle(in: box) }
            // One of two zooming fingers goes on at once; a touch that comes in place of another may still be a tap.
            let goesOn = grip.map { $0.holds && !$0.ids.isDisjoint(with: ids) } ?? false
            grip = Grip(ids: ids, middle: middle, spread: spread, holds: ids.count == 2 || goesOn)
            return
        }
        if !held.holds {
            guard hypot(middle.x - held.middle.x, middle.y - held.middle.y) >= CanvasTouch.slop else { return }
            grip = Grip(ids: ids, middle: middle, spread: spread, holds: true)
            return
        }
        if abs(spread - held.spread) >= CanvasTouch.slop || hypot(middle.x - held.middle.x, middle.y - held.middle.y) >= CanvasTouch.slop {
            grip?.hasMoved = true
        }
        let anchor = geometry.anchor(for: held.middle)
        let magnification = held.spread > 0 && spread > 0 ? spread / held.spread : 1
        model.update {
            $0.touch(magnification: magnification, anchor: anchor,
                     translation: CGSize(width: middle.x - held.middle.x, height: middle.y - held.middle.y), in: box)
        }
    }

    private static func measure(_ points: [CGPoint]) -> (middle: CGPoint, spread: CGFloat) {
        guard points.count == 2 else { return (points.first ?? .zero, 0) }
        return (CGPoint(x: (points[0].x + points[1].x) / 2, y: (points[0].y + points[1].y) / 2),
                hypot(points[0].x - points[1].x, points[0].y - points[1].y))
    }
}
