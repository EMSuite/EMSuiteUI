//
//  CanvasTouch.swift
//  Role: what fingers, a Pencil and a pointer do on a picture, as plain state over events, with no view and no clock, so made-up events test it.
//
//  - One finger draws with the tool in hand, or takes hold of the selected mark's handle. A second finger drops that and zooms.
//  - Without a tool the selected mark also moves by its outline. Any other mark needs a tap first: a drag beside it moves the picture.
//  - With `boxesMoveByInside` the selected rectangle or ellipse moves by its inside too, also with a tool in hand. A tap there is a tap: it
//    selects what is under it, and the spot tool sets its spot.
//  - A tap selects the mark under it, or nothing.
//  - The Pencil draws whatever the fingers do. While two fingers zoom, its point stays under its tip and the rest of the mark stays on the picture.
//  - A Pencil that lands while a finger draws takes over: the finger was the hand.
//  - An angle takes two touches: a drag draws the first arm from its end to the vertex, a tap or a second drag sets the other end.
//  - Once `fingersDraw` is off (iPad's "Only Draw with Apple Pencil"), a finger does what it does without a tool.
//

import CoreGraphics
import Foundation

/// What a finished gesture did, for the app's document and its undo. Nothing is reported while a gesture runs.
public nonisolated enum CanvasChange: Equatable, Sendable {
    case added(CanvasMark)
    case changed(from: CanvasMark, to: CanvasMark)
    case removed(CanvasMark)
}

public nonisolated struct CanvasTouch: Equatable, Sendable {
    public private(set) var marks: [CanvasMark] = []
    public private(set) var selection: CanvasMark.ID?
    /// What a touch draws; nil: it moves the picture, and a mark can still be selected and then moved.
    public var tool: CanvasShape? { didSet { if tool != oldValue { unfinished = nil } } }
    public var fingersDraw = true
    /// A rectangle or an ellipse is as wide as it is high, in image pixels, once it is drawn or a corner of it is dragged.
    public var boxesAreSquare = false
    /// The selected rectangle or ellipse also moves by its inside, and a tap inside one selects it.
    public var boxesMoveByInside = false

    /// The mark being drawn or changed, as it stands under the finger.
    public private(set) var live: CanvasMark?
    /// An angle with one arm, waiting for its second end.
    public private(set) var unfinished: CanvasMark?
    private var active: Active?
    private var fingers: Set<Int> = []
    /// From the second finger until all have lifted, fingers only zoom.
    private var fingersZoom = false
    /// A touch that moves the picture, while it can still be a tap.
    private var tap: Tap?

    private struct Tap: Equatable {
        var id: Int
        var start: CGPoint
    }

    private struct Active: Equatable {
        enum Action: Equatable {
            case draw
            /// `grab`: from the finger to the handle, in points, so the handle does not jump under the finger.
            case handle(Int, grab: CGSize)
            case move(from: CGPoint)
        }

        var contact: CanvasContact
        var start: CGPoint
        var action: Action
        /// The mark as it was; nil for a new one.
        var original: CanvasMark?
        /// The freehand path, or a dragged mark's first point.
        var path: [Step] = []
        /// Whether the touch has moved far enough to be a drag, over the screen or, when the picture moves under it, over the picture.
        var isDrag = false
    }

    /// One point of a path, with what a later correction of it needs.
    private struct Step: Equatable {
        var pixel: CGPoint
        var contact: CanvasContact
        var pointsPerPixel: CGFloat
    }

    public init(marks: [CanvasMark] = [], tool: CanvasShape? = nil) {
        self.marks = marks
        self.tool = tool
    }

    /// How near a touch must be to a handle or an outline, in points. A finger's reach is half a 44-point target.
    static func reach(_ source: CanvasContact.Source) -> CGFloat { source == .finger ? 22 : 10 }
    /// A touch that moves less is a tap, in points.
    static let slop: CGFloat = 4

    /// Whether a mark is being drawn or changed.
    public var isActive: Bool { active != nil }
    /// The marks as they are drawn now, the live one in its place.
    var shown: [CanvasMark] {
        guard let live = live ?? unfinished else { return marks }
        return marks.contains { $0.id == live.id } ? marks.map { $0.id == live.id ? live : $0 } : marks + [live]
    }

    /// The touch that draws or changes a mark.
    public var contact: CanvasContact? { active?.contact }

    /// The image point the touch works on, for the loupe and a readout; nil when none does or a whole mark moves.
    public func focus(in geometry: CanvasGeometry) -> CGPoint? {
        guard let active, let pixel = target(of: active, in: geometry) else { return nil }
        if case .move = active.action { return nil }
        return geometry.clamped(pixel)
    }

    // MARK: Events

    /// Returns whether the canvas takes the touch; if not, it moves the picture.
    public mutating func began(_ contact: CanvasContact, in geometry: CanvasGeometry) -> Bool {
        tap = nil
        if contact.source == .finger {
            fingers.insert(contact.id)
            if fingers.count > 1 {
                fingersZoom = true
                if active?.contact.source == .finger { drop() }
            }
            guard !fingersZoom, active == nil else { return false }
        } else if active != nil {
            guard active?.contact.source == .finger else { return false }
            drop()
        }
        guard let action = action(for: contact, in: geometry), let pixel = geometry.pixel(at: contact.location) else {
            tap = Tap(id: contact.id, start: contact.location)
            return false
        }
        active = action
        if case .draw = action.action, let shape = tool {
            let start = geometry.clamped(pixel)
            active?.path = [Step(pixel: start, contact: contact, pointsPerPixel: geometry.pointsPerPixel)]
            if var angle = unfinished {
                angle.points.append(start)
                live = angle
            } else {
                live = CanvasMark(shape: shape, points: shape == .spot || shape == .outline ? [start] : [start, start])
            }
        } else {
            live = action.original
        }
        return true
    }

    /// A finger that is no first one: the next beside it zooms and takes no mark, also once the Pencil has lifted.
    mutating func rests(_ contact: CanvasContact) {
        fingers.insert(contact.id)
        if fingers.count > 1 { fingersZoom = true }
    }

    public mutating func moved(_ contact: CanvasContact, in geometry: CanvasGeometry) {
        if let tap, tap.id == contact.id, hypot(contact.location.x - tap.start.x, contact.location.y - tap.start.y) >= Self.slop { self.tap = nil }
        guard let current = active, current.contact.id == contact.id else { return }
        active?.contact = contact
        noticeDrag(in: geometry)
        follow(in: geometry, extends: true)
    }

    /// The picture zoomed or moved under a resting touch: the point it works on stays under it.
    public mutating func pictureMoved(to geometry: CanvasGeometry) {
        noticeDrag(in: geometry)
        follow(in: geometry, extends: false)
    }

    /// The measured place of an estimated point. Once the touch has lifted, its mark stays as it is.
    public mutating func corrected(_ contact: CanvasContact, in geometry: CanvasGeometry) {
        guard let estimate = contact.estimate, let current = active, current.contact.id == contact.id,
              let index = current.path.firstIndex(where: { $0.contact.estimate == estimate }) else { return }
        let step = current.path[index]
        let pixel = geometry.clamped(CGPoint(x: step.pixel.x + (contact.location.x - step.contact.location.x) / step.pointsPerPixel,
                                             y: step.pixel.y + (contact.location.y - step.contact.location.y) / step.pointsPerPixel))
        active?.path[index] = Step(pixel: pixel, contact: contact, pointsPerPixel: step.pointsPerPixel)
        if live?.shape == .outline {
            live?.points = active?.path.map(\.pixel) ?? []
        } else if index == 0, let mark = live, mark.points.count == 2 {
            if boxesAreSquare, mark.isBox {
                follow(in: geometry, extends: false)
            } else {
                live?.points[0] = pixel
            }
        }
    }

    /// Returns what the gesture did; nil when it did nothing to the marks (a tap that selects).
    public mutating func ended(_ contact: CanvasContact, in geometry: CanvasGeometry) -> CanvasChange? {
        defer { lift(contact) }
        moved(contact, in: geometry)
        if tap?.id == contact.id, unfinished == nil { selection = self.mark(under: contact, in: geometry)?.id }
        guard active?.contact.id == contact.id else { return nil }
        guard let active, let mark = live else { return nil }
        defer { drop() }
        if let original = active.original {
            if !active.isDrag, boxesMoveByInside, original.isBox, case .move = active.action { return tapped(contact, in: geometry) }
            selection = original.id
            // A square whose corner went away and came back has its two points the other way round, and is the same box.
            let isChanged = original.isBox ? mark.bounds != original.bounds : mark != original
            guard active.isDrag, isChanged, let index = marks.firstIndex(where: { $0.id == original.id }) else { return nil }
            marks[index] = mark
            return .changed(from: original, to: mark)
        }
        if mark.shape == .angle, mark.points.count == 3 {
            // An end on the vertex is no angle: the first arm waits on.
            guard hypot(mark.points[2].x - mark.points[1].x, mark.points[2].y - mark.points[1].y) * geometry.pointsPerPixel >= Self.slop else { return nil }
            unfinished = nil
            return add(mark)
        }
        guard active.isDrag || mark.shape == .spot else {
            // A tap with a drawing tool selects the mark under it, or nothing.
            selection = self.mark(under: contact, in: geometry)?.id
            return nil
        }
        if mark.shape == .angle {
            guard mark.points[0] != mark.points[1] else { return nil }
            unfinished = mark
            selection = nil   // or its handles would catch the second end
            return nil
        }
        return Self.finished(mark, in: geometry).map { add($0) }
    }

    /// A tap inside the selected box, which a drag would have moved.
    private mutating func tapped(_ contact: CanvasContact, in geometry: CanvasGeometry) -> CanvasChange? {
        if tool == .spot, draws(contact), let pixel = geometry.pixel(at: contact.location) {
            return add(CanvasMark(shape: .spot, points: [geometry.clamped(pixel)]))
        }
        selection = mark(under: contact, in: geometry)?.id
        return nil
    }

    private mutating func add(_ mark: CanvasMark) -> CanvasChange {
        marks.append(mark)
        selection = mark.id
        return .added(mark)
    }

    /// The system took the touch away: nothing it did stays.
    public mutating func cancelled(_ contact: CanvasContact) {
        if active?.contact.id == contact.id { drop() }
        lift(contact)
    }

    // MARK: Without a touch

    /// The app's marks changed (undo, another view): a gesture on a mark that is gone ends.
    public mutating func setMarks(_ marks: [CanvasMark]) {
        guard marks != self.marks else { return }
        self.marks = marks
        dropUnfinished()
        if let original = active?.original, !marks.contains(original) { drop() }
        if let selection, !marks.contains(where: { $0.id == selection }) { self.selection = nil }
    }

    public mutating func select(_ id: CanvasMark.ID?) {
        selection = marks.contains { $0.id == id } ? id : nil
        if selection != nil { dropUnfinished() }
    }

    /// Gives up an angle that has only one arm.
    public mutating func dropUnfinished() {
        guard unfinished != nil else { return }
        unfinished = nil
        if live?.shape == .angle, active?.original == nil { drop() }
    }

    public mutating func removeSelection() -> CanvasChange? {
        guard let index = marks.firstIndex(where: { $0.id == selection }) else { return nil }
        if active?.original?.id == selection { drop() }
        selection = nil
        return .removed(marks.remove(at: index))
    }

    /// Moves the selected mark, or one handle of it, by image pixels: the arrow keys and VoiceOver.
    public mutating func nudge(by delta: CGSize, handle: Int? = nil, in image: CGSize) -> CanvasChange? {
        guard !isActive, let index = marks.firstIndex(where: { $0.id == selection }) else { return nil }
        let original = marks[index]
        var mark = original
        if let handle, original.handles.indices.contains(handle) {
            let at = original.handles[handle]
            let hand = CGPoint(x: min(max(at.x + delta.width, 0), image.width), y: min(max(at.y + delta.height, 0), image.height))
            if boxesAreSquare, mark.isBox {
                // A step on one axis alone sets the side, or a square could never shrink by it.
                let stays = original.handles[(handle + 2) % 4]
                var corner = hand
                if delta.height == 0 { corner.y = stays.y + (at.y < stays.y ? -1 : 1) * abs(hand.x - stays.x) }
                if delta.width == 0 { corner.x = stays.x + (at.x < stays.x ? -1 : 1) * abs(hand.y - stays.y) }
                mark.points = CanvasMark.square(from: stays, to: corner, in: image)
            } else {
                mark.moveHandle(handle, to: hand)
            }
        } else {
            mark = original.moved(by: delta, in: image)
        }
        guard mark != original else { return nil }
        marks[index] = mark
        return .changed(from: original, to: mark)
    }

    // MARK: Inside

    /// Whether this touch draws with the tool in hand.
    private func draws(_ contact: CanvasContact) -> Bool { tool != nil && (contact.source != .finger || fingersDraw) }

    /// A handle of the selected mark first, then its inside where boxes move by it, then the tool in hand; without a tool, or with a finger
    /// that does not draw, the selected mark's outline. Never another mark: it would move unnoticed.
    private func action(for contact: CanvasContact, in geometry: CanvasGeometry) -> Active? {
        guard let pixel = geometry.pixel(at: contact.location) else { return nil }
        let reach = Self.reach(contact.source)
        let selected = marks.first { $0.id == selection }
        if let mark = selected {
            let near = mark.handles.enumerated().map { index, handle -> (Int, CGSize) in
                let at = geometry.point(ofPixel: handle)
                return (index, CGSize(width: at.x - contact.location.x, height: at.y - contact.location.y))
            }
            .min { hypot($0.1.width, $0.1.height) < hypot($1.1.width, $1.1.height) }
            let inside = boxesMoveByInside && mark.holds(pixel)
            // The corners of a small box leave its middle free, or it could not be moved at all.
            let hold = inside ? min(reach, min(mark.bounds.width, mark.bounds.height) * geometry.pointsPerPixel / 3) : reach
            if let near, hypot(near.1.width, near.1.height) <= hold {
                return Active(contact: contact, start: contact.location, action: .handle(near.0, grab: near.1), original: mark)
            }
            if inside { return Active(contact: contact, start: contact.location, action: .move(from: pixel), original: mark) }
        }
        if draws(contact) {
            let inside = CGRect(origin: .zero, size: geometry.image).insetBy(dx: -reach / geometry.pointsPerPixel, dy: -reach / geometry.pointsPerPixel)
            return inside.contains(pixel) ? Active(contact: contact, start: contact.location, action: .draw, original: nil) : nil
        }
        guard let selected, selected.distance(to: pixel) * geometry.pointsPerPixel <= reach else { return nil }
        return Active(contact: contact, start: contact.location, action: .move(from: pixel), original: selected)
    }

    /// The mark whose outline is nearest to the touch and within its reach; the one drawn last wins a tie. Where boxes move by their inside,
    /// else the smallest box around the touch.
    private func mark(under contact: CanvasContact, in geometry: CanvasGeometry) -> CanvasMark? {
        guard let pixel = geometry.pixel(at: contact.location) else { return nil }
        let near = marks.reversed().map { ($0, $0.distance(to: pixel) * geometry.pointsPerPixel) }
        if let found = near.filter({ $0.1 <= Self.reach(contact.source) }).min(by: { $0.1 < $1.1 }) { return found.0 }
        guard boxesMoveByInside else { return nil }
        return marks.reversed().filter { $0.holds(pixel) }.min { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
    }

    private mutating func noticeDrag(in geometry: CanvasGeometry) {
        guard let current = active, !current.isDrag else { return }
        let origin = (current.path.first?.pixel).map(geometry.point(ofPixel:)) ?? current.start
        let at = current.contact.location
        if hypot(at.x - origin.x, at.y - origin.y) >= Self.slop { active?.isDrag = true }
    }

    private func target(of active: Active, in geometry: CanvasGeometry) -> CGPoint? {
        var point = active.contact.location
        if case .handle(_, let grab) = active.action { point.x += grab.width; point.y += grab.height }
        return geometry.pixel(at: point)
    }

    private mutating func follow(in geometry: CanvasGeometry, extends: Bool) {
        guard let active, var mark = live, let pixel = target(of: active, in: geometry) else { return }
        let inside = geometry.clamped(pixel)
        switch active.action {
        case .draw:
            switch mark.shape {
            case .spot: mark.points = [inside]
            case .rectangle where boxesAreSquare, .ellipse where boxesAreSquare:
                guard let start = active.path.first?.pixel else { return }
                mark.points = CanvasMark.square(from: start, to: inside, in: geometry.image)
            case .line, .rectangle, .ellipse, .angle: mark.points[mark.points.count - 1] = inside
            case .outline:
                guard extends else { return }
                if active.path.last?.pixel != inside {
                    self.active?.path.append(Step(pixel: inside, contact: active.contact, pointsPerPixel: geometry.pointsPerPixel))
                }
                mark.points = self.active?.path.map(\.pixel) ?? []
            }
        case .handle(let index, _):
            guard active.isDrag, let original = active.original else { return }
            mark = original
            if boxesAreSquare, original.isBox {
                mark.points = CanvasMark.square(from: original.handles[(index + 2) % 4], to: inside, in: geometry.image)
            } else {
                mark.moveHandle(index, to: inside)
            }
        case .move(let from):
            guard active.isDrag, let original = active.original else { return }
            mark = original.moved(by: CGSize(width: pixel.x - from.x, height: pixel.y - from.y), in: geometry.image)
        }
        live = mark
    }

    /// The mark as it is kept; nil for one too small to be meant.
    private static func finished(_ mark: CanvasMark, in geometry: CanvasGeometry) -> CanvasMark? {
        var mark = mark
        if mark.shape == .outline {
            let (drawn, tolerance) = (mark.points, 1.5 / geometry.pointsPerPixel)
            mark.points = CanvasMark.simplified(drawn, tolerance: tolerance)
            // Drawn round to where it began: the last vertex would lie on the first.
            if mark.points.count > 3, let first = mark.points.first, let last = mark.points.last,
               hypot(first.x - last.x, first.y - last.y) * geometry.pointsPerPixel < slop * 3 { mark.points.removeLast() }
            guard mark.points.count > 2 else { return nil }
            mark.points = CanvasMark.widened(mark.points, toAreaOf: drawn, limit: tolerance, in: geometry.image)
        }
        let frame = mark.bounds
        if mark.shape == .rectangle || mark.shape == .ellipse, frame.width <= 0 || frame.height <= 0 { return nil }
        if mark.shape == .line, mark.points[0] == mark.points[1] { return nil }
        return mark
    }

    private mutating func drop() {
        active = nil
        live = nil
    }

    private mutating func lift(_ contact: CanvasContact) {
        if tap?.id == contact.id { tap = nil }
        fingers.remove(contact.id)
        if fingers.isEmpty { fingersZoom = false }
    }
}
