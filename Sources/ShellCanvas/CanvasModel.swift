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
    /// A pointer or the Pencil hovering over the picture; nil beside it.
    public private(set) var hover: CanvasHover?
    /// Called when a gesture, a key or an action has changed the marks: the place for undo and saving.
    @ObservationIgnored public var onChange: ((CanvasChange) -> Void)?

    @ObservationIgnored private var fingers = CanvasFingers()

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
        set { touch.tool = newValue }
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

    public func setPane(_ size: CGSize) {
        guard size != pane else { return }
        pane = size
        zoom.box = geometry.box
        zoom.update { $0.settle(in: geometry.box) }
        pictureMoved()
    }

    // MARK: What the app reads

    public var geometry: CanvasGeometry { CanvasGeometry(image: image, pane: pane, zoom: zoom.state) }

    /// The image point the touch works on, or the one under a hovering pointer: what a readout shows.
    public var focus: CGPoint? { touch.focus(in: geometry) ?? hover.flatMap { geometry.pixel(at: $0.location) } }

    // MARK: Changes without a touch

    public func removeSelection() { report(touch.removeSelection()) }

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
        }
    }

    func began(_ contact: CanvasContact) {
        if contact.source == .finger { fingers.land(contact, whilePencilDraws: touch.contact?.source == .pencil) }
        let drawing = touch.contact
        let takes = touch.began(contact, in: geometry)
        // A Pencil took over from a finger: that finger is a resting hand from now on.
        if takes, let drawing, drawing.source == .finger { fingers.rest(drawing.id) }
        if !takes, contact.source != .finger { fingers.land(contact, whilePencilDraws: false) }
        moveFingers()
    }

    func moved(_ contact: CanvasContact) {
        fingers.move(contact)
        touch.moved(contact, in: geometry)
        moveFingers()
    }

    /// Returns whether the touch changed a mark or the selection, so a double tap elsewhere can fit the picture.
    @discardableResult
    func ended(_ contact: CanvasContact) -> Bool {
        fingers.move(contact)
        moveFingers()
        let selected = touch.selection
        let change = touch.ended(contact, in: geometry)
        fingers.lift(contact.id)
        moveFingers()
        report(change)
        return change != nil || touch.selection != selected || touch.selection != nil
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
        zoom.pointer = next.map { CGPoint(x: $0.location.x - (pane.width - geometry.box.width) / 2, y: $0.location.y - (pane.height - geometry.box.height) / 2) }
    }

    /// The zoom changed by a button, a key, the wheel or a trackpad.
    public func pictureMoved() {
        if touch.isActive { touch.pictureMoved(to: geometry) }
    }

    private func moveFingers() {
        let before = zoom.state
        fingers.apply(to: zoom, drawing: touch.contact?.id, box: geometry.box, pane: pane)
        if zoom.state != before { pictureMoved() }
    }

    private func report(_ change: CanvasChange?) {
        if let change { onChange?(change) }
    }
}

/// The touches that move the picture: two fingers zoom and pan it together, one drags it.
nonisolated struct CanvasFingers {
    private var locations: [Int: CGPoint] = [:]
    /// Fingers of a hand that holds or rests beside the Pencil: alone they do nothing.
    private var resting: Set<Int> = []
    private var grip: Grip?

    private struct Grip: Equatable {
        var ids: Set<Int>
        var middle: CGPoint
        var spread: CGFloat
        /// A single finger moves the picture once it has moved as far as a drag.
        var holds: Bool
    }

    mutating func land(_ contact: CanvasContact, whilePencilDraws: Bool) {
        locations[contact.id] = contact.location
        if whilePencilDraws { resting.insert(contact.id) }
    }

    mutating func rest(_ id: Int) { resting.insert(id) }

    mutating func move(_ contact: CanvasContact) {
        if locations[contact.id] != nil { locations[contact.id] = contact.location }
    }

    mutating func lift(_ id: Int) {
        locations[id] = nil
        resting.remove(id)
    }

    /// Each time a finger lands or lifts, what is shown is kept and the fingers there now take hold anew, so the picture never jumps.
    @MainActor
    mutating func apply(to model: PaneZoomModel, drawing: Int?, box: CGSize, pane: CGSize) {
        // Only the first two count: a third finger must not shift the middle.
        var ids = Set(locations.keys.filter { $0 != drawing }.sorted().prefix(2))
        if ids.count == 1, !resting.isDisjoint(with: ids) { ids = [] }
        guard !ids.isEmpty else {
            if grip != nil { model.update { $0.settle(in: box) } }
            grip = nil
            return
        }
        let points = ids.sorted().compactMap { locations[$0] }
        let (middle, spread) = Self.measure(points)
        guard let held = grip, held.ids == ids else {
            model.update { $0.settle(in: box) }
            grip = Grip(ids: ids, middle: middle, spread: spread, holds: ids.count == 2 || grip != nil)
            return
        }
        if !held.holds {
            guard hypot(middle.x - held.middle.x, middle.y - held.middle.y) >= CanvasTouch.slop else { return }
            grip = Grip(ids: ids, middle: middle, spread: spread, holds: true)
            return
        }
        // The picture and its box share the pane's centre.
        let anchor = CGPoint(x: held.middle.x - pane.width / 2, y: held.middle.y - pane.height / 2)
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
