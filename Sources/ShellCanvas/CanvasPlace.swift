//
//  CanvasPlace.swift
//  Role: where the text and the buttons of a mark stand on screen: beside it, off its handles, inside the pane.
//

import SwiftUI

nonisolated enum CanvasPlace {
    /// From the mark to what stands beside it, in points: clear of a handle.
    static let gap: CGFloat = 12
    /// Nothing comes nearer to the pane's edge.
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

    /// The centre of a mark's text: under the middle of a line, under a frame, right of a spot, outside an angle's vertex.
    static func value(of size: CGSize, beside mark: CanvasMark, in geometry: CanvasGeometry) -> CGPoint? {
        guard let frame = frame(of: mark, in: geometry) else { return nil }
        let points = mark.points.map(geometry.point(ofPixel:))
        var center = CGPoint(x: frame.midX, y: frame.maxY + gap + size.height / 2)
        switch mark.shape {
        case .spot:
            center = CGPoint(x: frame.maxX + gap + 4 + size.width / 2, y: frame.midY)
        case .line where points.count == 2:
            center = away(from: CGPoint(x: frame.midX, y: frame.midY), along: normal(points[0], points[1]), size)
        case .angle where points.count == 2:
            center = away(from: points[1], along: direction(points[0], points[1]), size)
        case .angle where points.count == 3:
            let (u, v) = (direction(points[0], points[1]), direction(points[2], points[1]))
            let out = CGVector(dx: u.dx + v.dx, dy: u.dy + v.dy)
            let length = hypot(out.dx, out.dy)
            // Arms in one line have no outside: either side does.
            center = away(from: points[1], along: length > 0.05 ? CGVector(dx: out.dx / length, dy: out.dy / length) : normal(points[0], points[2]), size)
        default: break
        }
        return clamped(center, size, in: geometry.pane)
    }

    /// The centre of the selected mark's buttons: above it, else below it and its text, else at the pane's top.
    static func actions(of size: CGSize, beside frame: CGRect, in pane: CGSize) -> CGPoint {
        let above = frame.minY - gap - size.height / 2
        let below = frame.maxY + gap + valueRoom + size.height / 2
        let y = above - size.height / 2 >= margin ? above : below + size.height / 2 <= pane.height - margin ? below : margin + size.height / 2
        return clamped(CGPoint(x: frame.midX, y: y), size, in: pane)
    }

    /// Room for one line of text under a mark.
    private static let valueRoom: CGFloat = 34

    private static func clamped(_ center: CGPoint, _ size: CGSize, in pane: CGSize) -> CGPoint {
        func clamp(_ x: CGFloat, _ half: CGFloat, _ length: CGFloat) -> CGFloat {
            length >= 2 * (half + margin) ? min(max(x, half + margin), length - half - margin) : length / 2
        }
        return CGPoint(x: clamp(center.x, size.width / 2, pane.width), y: clamp(center.y, size.height / 2, pane.height))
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

    /// Square to the line and pointing down, or right for an upright one: the buttons stand above.
    private static func normal(_ a: CGPoint, _ b: CGPoint) -> CGVector {
        let along = direction(a, b)
        let normal = CGVector(dx: -along.dy, dy: along.dx)
        return normal.dy < -1e-9 || (abs(normal.dy) <= 1e-9 && normal.dx < 0) ? CGVector(dx: -normal.dx, dy: -normal.dy) : normal
    }
}

/// Lays its one view beside a mark's frame, at the view's own size.
struct BesideMark: Layout {
    let frame: CGRect

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(bounds.size))
            let center = CanvasPlace.actions(of: size, beside: frame, in: bounds.size)
            view.place(at: CGPoint(x: bounds.minX + center.x, y: bounds.minY + center.y), anchor: .center, proposal: ProposedViewSize(size))
        }
    }
}
