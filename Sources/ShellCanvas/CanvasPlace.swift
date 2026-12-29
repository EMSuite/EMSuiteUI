//
//  CanvasPlace.swift
//  Role: where the text and the buttons of a mark stand on screen: the text beside the mark, the buttons under the text; both off the
//        mark's lines and handles where there is room, off what the app lays over the picture, and always inside the pane's clear part.
//

import ShellControls
import SwiftUI

nonisolated enum CanvasPlace {
    /// From the mark to its text, in points: clear of a handle.
    static let gap: CGFloat = 12
    /// From the text to the buttons.
    static let buttonGap: CGFloat = 8
    /// Nothing comes nearer to the clear part's edge.
    static let margin: CGFloat = 6

    /// The mark's frame on screen; nil when none of it is in the pane.
    static func frame(of mark: CanvasMark, in geometry: CanvasGeometry) -> CGRect? {
        guard geometry.pointsPerPixel > 0, !mark.bounds.isNull else { return nil }
        let bounds = mark.bounds
        let (a, b) = (geometry.point(ofPixel: bounds.origin), geometry.point(ofPixel: CGPoint(x: bounds.maxX, y: bounds.maxY)))
        let frame = CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
        let pane = geometry.pane
        // Not `intersects`: a spot and a level line have an empty frame.
        guard frame.maxX >= 0, frame.maxY >= 0, frame.minX <= pane.width, frame.minY <= pane.height else { return nil }
        return frame
    }

    /// The frame of a mark's text of this size; nil when the mark is out of sight.
    static func value(_ size: CGSize, beside mark: CanvasMark, in geometry: CanvasGeometry) -> CGRect? {
        guard let frame = frame(of: mark, in: geometry) else { return nil }
        let points = mark.points.map(geometry.point(ofPixel:))
        let below = CGPoint(x: frame.midX, y: frame.maxY + gap + size.height / 2)
        let above = CGPoint(x: frame.midX, y: frame.minY - gap - size.height / 2)
        let centers: [CGPoint]
        switch mark.shape {
        case .spot:
            let aside = gap + 4 + size.width / 2
            centers = [CGPoint(x: frame.midX + aside, y: frame.midY), CGPoint(x: frame.midX - aside, y: frame.midY), below, above]
        case .line where points.count == 2:
            let middle = CGPoint(x: frame.midX, y: frame.midY), way = normal(points[0], points[1])
            let half = mark.strip == nil ? 0 : (mark.width ?? 0) / 2 * geometry.pointsPerPixel
            func beside(_ way: CGVector) -> CGPoint { away(from: CGPoint(x: middle.x + way.dx * half, y: middle.y + way.dy * half), along: way, size) }
            centers = [beside(way), beside(CGVector(dx: -way.dx, dy: -way.dy))]
        case .angle where points.count >= 2:
            let vertex = points[1], down = CGVector(dx: 0, dy: 1), up = CGVector(dx: 0, dy: -1)
            let arms = [points[0]] + points.dropFirst(2)
            let out = arms.map { direction($0, vertex) }.reduce(CGVector.zero) { CGVector(dx: $0.dx + $1.dx, dy: $0.dy + $1.dy) }
            let length = hypot(out.dx, out.dy)
            centers = [away(from: vertex, along: down, size), away(from: vertex, along: up, size)]
                + (length > 0.05 ? [away(from: vertex, along: CGVector(dx: out.dx / length, dy: out.dy / length), size)] : [])
        default: centers = [below, above]
        }
        return first(centers, size, off: lines(mark, points, geometry), in: geometry)
    }

    /// The frame of the selected mark's buttons: under its text, or where there is room about it. Nil when the mark is out of sight.
    static func buttons(_ size: CGSize, value: CGSize?, beside mark: CanvasMark, in geometry: CanvasGeometry) -> CGRect? {
        guard var frame = frame(of: mark, in: geometry) else { return nil }
        // The strip of a wide line reaches further than the line.
        for corner in mark.strip ?? [] { frame = frame.union(CGRect(origin: geometry.point(ofPixel: corner), size: .zero)) }
        let text = value.flatMap { self.value($0, beside: mark, in: geometry) }
        let near = text ?? frame
        let gap = text == nil ? gap : buttonGap
        let centers = [CGPoint(x: near.midX, y: near.maxY + gap + size.height / 2), CGPoint(x: near.midX, y: near.minY - gap - size.height / 2),
                       CGPoint(x: frame.midX, y: frame.minY - Self.gap - size.height / 2), CGPoint(x: frame.midX, y: frame.maxY + Self.gap + size.height / 2),
                       CGPoint(x: near.maxX + gap + size.width / 2, y: near.midY), CGPoint(x: near.minX - gap - size.width / 2, y: near.midY)]
        return first(centers, size, off: lines(mark, mark.points.map(geometry.point(ofPixel:)), geometry), besides: text, in: geometry)
    }

    // MARK: Finding room

    private struct Lines { var path: [CGPoint]; var handles: [CGPoint] }

    private static func lines(_ mark: CanvasMark, _ points: [CGPoint], _ geometry: CanvasGeometry) -> Lines {
        let handles = mark.handles.map(geometry.point(ofPixel:))
        if let strip = mark.strip?.map(geometry.point(ofPixel:)) { return Lines(path: points + strip + [strip[0]], handles: handles) }
        switch mark.shape {
        case .spot, .line, .angle: return Lines(path: points, handles: handles)
        case .rectangle, .ellipse, .outline: return Lines(path: handles + handles.prefix(1), handles: handles)
        }
    }

    /// The first place that is whole inside the clear part, off what lies over it, and covers neither the mark nor `other`; else the first,
    /// moved inside; and where something lies over that, the nearest to it that is off the cover.
    private static func first(_ centers: [CGPoint], _ size: CGSize, off lines: Lines, besides other: CGRect? = nil, in geometry: CanvasGeometry) -> CGRect {
        let clear = geometry.clear, room = clear.insetBy(dx: margin, dy: margin)
        func rect(_ center: CGPoint) -> CGRect { CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height) }
        func isCovered(_ place: CGRect) -> Bool { geometry.covered.contains(where: place.insetBy(dx: -margin, dy: -margin).intersects) }
        func hidesAHandle(_ place: CGRect) -> Bool { lines.handles.contains(where: place.insetBy(dx: -7, dy: -7).contains) }
        for place in centers.map(rect) where room.contains(place) && !isCovered(place) {
            if let other, place.intersects(other) { continue }
            let path = place.insetBy(dx: -3, dy: -3)
            if hidesAHandle(place) { continue }
            if zip(lines.path, lines.path.dropFirst()).contains(where: { crosses(path, $0, $1) }) { continue }
            return place
        }
        let inside = rect(clamped(centers[0], size, in: clear))
        guard isCovered(inside) else { return inside }
        // Along the covers' sides and where two of them meet, half a point off, so that rounding does not count as covered; and where the other
        // places come to stand inside.
        let off = CGSize(width: margin + 0.5 + size.width / 2, height: margin + 0.5 + size.height / 2)
        let columns = [inside.midX] + geometry.covered.flatMap { [$0.minX - off.width, $0.maxX + off.width] }
        let rows = [inside.midY] + geometry.covered.flatMap { [$0.minY - off.height, $0.maxY + off.height] }
        let grid = columns.flatMap { x in rows.map { CGPoint(x: x, y: $0) } }
        let open = (grid + centers.dropFirst()).map { rect(clamped($0, size, in: clear)) }.filter { !isCovered($0) }
            .sorted { distance($0, inside) < distance($1, inside) }
        let apart = open.filter { place in other.map { !place.intersects($0) } ?? true }
        return apart.first { !hidesAHandle($0) } ?? apart.first ?? open.first ?? inside
    }

    private static func distance(_ a: CGRect, _ b: CGRect) -> CGFloat { hypot(a.midX - b.midX, a.midY - b.midY) }

    /// Whether a line from `a` to `b` passes through `rect` (Liang and Barsky).
    static func crosses(_ rect: CGRect, _ a: CGPoint, _ b: CGPoint) -> Bool {
        var (from, to): (CGFloat, CGFloat) = (0, 1)
        let (dx, dy) = (b.x - a.x, b.y - a.y)
        for (step, room) in [(-dx, a.x - rect.minX), (dx, rect.maxX - a.x), (-dy, a.y - rect.minY), (dy, rect.maxY - a.y)] {
            if step == 0 { if room < 0 { return false } else { continue } }
            let t = room / step
            if step < 0 { from = max(from, t) } else { to = min(to, t) }
            if from > to { return false }
        }
        return true
    }

    private static func clamped(_ center: CGPoint, _ size: CGSize, in clear: CGRect) -> CGPoint {
        func clamp(_ x: CGFloat, _ half: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            high - low >= 2 * (half + margin) ? min(max(x, low + half + margin), high - half - margin) : (low + high) / 2
        }
        return CGPoint(x: clamp(center.x, size.width / 2, clear.minX, clear.maxX), y: clamp(center.y, size.height / 2, clear.minY, clear.maxY))
    }

    /// `gap` away from `point` towards `way`, measured to the edge of a text of this size.
    private static func away(from point: CGPoint, along way: CGVector, _ size: CGSize) -> CGPoint {
        let reach = gap + abs(way.dx) * size.width / 2 + abs(way.dy) * size.height / 2
        return CGPoint(x: point.x + way.dx * reach, y: point.y + way.dy * reach)
    }

    private static func direction(_ a: CGPoint, _ b: CGPoint) -> CGVector {
        let length = hypot(b.x - a.x, b.y - a.y)
        return length > 0 ? CGVector(dx: (b.x - a.x) / length, dy: (b.y - a.y) / length) : CGVector(dx: 0, dy: 1)
    }

    /// Square to the line and pointing down, or right for an upright one.
    private static func normal(_ a: CGPoint, _ b: CGPoint) -> CGVector {
        let along = direction(a, b)
        let normal = CGVector(dx: -along.dy, dy: along.dx)
        return normal.dy < -1e-9 || (abs(normal.dy) <= 1e-9 && normal.dx < 0) ? CGVector(dx: -normal.dx, dy: -normal.dy) : normal
    }
}

/// The plate of a mark's text: its word's size and what the plate adds.
nonisolated enum CanvasValue {
    static func plate(for word: CGSize) -> CGSize { CGSize(width: word.width + 2 * (PictureLook.labelPadding + 1), height: word.height + 4) }
}

/// Lays the first view, the buttons, beside a mark. The second, if there is one, is the mark's word, unseen: only its size counts.
struct BesideMark: Layout {
    let mark: CanvasMark
    let geometry: CanvasGeometry

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let buttons = subviews.first else { return }
        let size = buttons.sizeThatFits(.unspecified)
        let word = subviews.count > 1 ? CanvasValue.plate(for: subviews[1].sizeThatFits(.unspecified)) : nil
        guard let place = CanvasPlace.buttons(size, value: word, beside: mark, in: geometry) else { return }
        buttons.place(at: CGPoint(x: bounds.minX + place.midX, y: bounds.minY + place.midY), anchor: .center, proposal: ProposedViewSize(size))
        if subviews.count > 1 { subviews[1].place(at: bounds.origin, proposal: .unspecified) }
    }
}
