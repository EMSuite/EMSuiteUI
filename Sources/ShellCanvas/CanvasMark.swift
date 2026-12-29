//
//  CanvasMark.swift
//  Role: one thing drawn on a picture, by its points in image pixels. What it means (a length, a region, a label) is the app's.
//

import CoreGraphics
import Foundation

/// What a tool draws.
public nonisolated enum CanvasShape: String, CaseIterable, Sendable, Codable {
    case spot, line, rectangle, ellipse
    /// A closed outline, drawn freehand.
    case outline
    /// Two arms from one vertex.
    case angle
}

public nonisolated struct CanvasMark: Identifiable, Equatable, Sendable, Codable {
    public var id: UUID
    public var shape: CanvasShape
    /// Image pixels: a spot's one point, a line's two ends, two opposite corners of a rectangle or of an ellipse's frame, an outline's vertices,
    /// an angle's first end, its vertex and its second end. An angle still being drawn has only the first two.
    public var points: [CGPoint]
    /// How wide the strip is that a line's profile averages over, in image pixels; nil or 1: the line alone. Other shapes ignore it. The
    /// strip is only shown: a touch takes the line by its ends and its middle as before.
    public var width: CGFloat?

    public init(id: UUID = UUID(), shape: CanvasShape, points: [CGPoint], width: CGFloat? = nil) {
        self.id = id
        self.shape = shape
        self.points = points
        self.width = width
    }

    /// The strip's four corners, half its width to each side of the line; nil for a line without one.
    public var strip: [CGPoint]? {
        guard shape == .line, points.count == 2, let width, width > 1 else { return nil }
        let (a, b) = (points[0], points[1])
        let length = hypot(b.x - a.x, b.y - a.y)
        guard length > 0 else { return nil }
        let (x, y) = ((a.y - b.y) / length * width / 2, (b.x - a.x) / length * width / 2)
        return [CGPoint(x: a.x + x, y: a.y + y), CGPoint(x: b.x + x, y: b.y + y), CGPoint(x: b.x - x, y: b.y - y), CGPoint(x: a.x - x, y: a.y - y)]
    }

    /// The frame of all points.
    public var bounds: CGRect {
        guard let first = points.first else { return .null }
        return points.dropFirst().reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
    }

    /// Whether this mark, changed from `other`, still is the same: a box can have its two points the other way round.
    func isSame(as other: CanvasMark) -> Bool { isBox && other.isBox && shape == other.shape ? bounds == other.bounds : self == other }

    /// A rectangle or an ellipse with both its corners.
    var isBox: Bool { (shape == .rectangle || shape == .ellipse) && points.count == 2 }

    // MARK: Handles

    /// Where the mark can be taken hold of, in image pixels. A rectangle and an ellipse have all four corners, clockwise from the first point.
    public var handles: [CGPoint] {
        guard isBox else { return points }
        let (a, b) = (points[0], points[1])
        return [a, CGPoint(x: b.x, y: a.y), b, CGPoint(x: a.x, y: b.y)]
    }

    /// Moves one handle to `pixel`; the opposite corner of a rectangle stays.
    public mutating func moveHandle(_ index: Int, to pixel: CGPoint) {
        guard handles.indices.contains(index) else { return }
        guard shape == .rectangle || shape == .ellipse else { points[index] = pixel; return }
        switch index {
        case 0: points[0] = pixel
        case 1: points[1].x = pixel.x; points[0].y = pixel.y
        case 2: points[1] = pixel
        default: points[0].x = pixel.x; points[1].y = pixel.y
        }
    }

    /// The mark moved by `delta` pixels, as far as it stays inside the picture whole.
    public func moved(by delta: CGSize, in image: CGSize) -> CanvasMark {
        let frame = bounds
        guard !frame.isNull else { return self }
        let dx = min(max(delta.width, -frame.minX), max(image.width - frame.maxX, -frame.minX))
        let dy = min(max(delta.height, -frame.minY), max(image.height - frame.maxY, -frame.minY))
        var mark = self
        mark.points = points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
        return mark
    }

    /// The square a drag from one corner to `hand` gives, as the corner that stays and the one in hand: as wide as the drag is long on its
    /// longer axis, and moved into the picture where the other axis has no room for it.
    static func square(from corner: CGPoint, to hand: CGPoint, in image: CGSize) -> [CGPoint] {
        let (dx, dy) = (hand.x - corner.x, hand.y - corner.y)
        let side = min(max(abs(dx), abs(dy)), image.width, image.height)
        func ends(_ start: CGFloat, _ way: CGFloat, _ length: CGFloat) -> (CGFloat, CGFloat) {
            let low = min(max(way < 0 ? start - side : start, 0), length - side)
            return way < 0 ? (low + side, low) : (low, low + side)
        }
        let (x, y) = (ends(corner.x, dx, image.width), ends(corner.y, dy, image.height))
        return [CGPoint(x: x.0, y: y.0), CGPoint(x: x.1, y: y.1)]
    }

    // MARK: Finding it

    /// Whether `pixel` lies inside a rectangle or an ellipse; no other shape has an inside to take hold of.
    func holds(_ pixel: CGPoint) -> Bool {
        let frame = bounds
        guard isBox, frame.width > 0, frame.height > 0 else { return false }
        let (x, y) = (abs(pixel.x - frame.midX) * 2 / frame.width, abs(pixel.y - frame.midY) * 2 / frame.height)
        return shape == .rectangle ? max(x, y) <= 1 : x * x + y * y <= 1
    }

    /// The distance from `pixel` to what is drawn, in image pixels: to the outline, not to the inside.
    public func distance(to pixel: CGPoint) -> CGFloat {
        guard let first = points.first else { return .infinity }
        switch shape {
        case .spot: return hypot(pixel.x - first.x, pixel.y - first.y)
        case .line, .angle: return Self.distance(pixel, along: points)
        case .rectangle, .outline: return Self.distance(pixel, along: handles + [handles[0]])
        case .ellipse:
            let frame = bounds
            let steps = 72
            return Self.distance(pixel, along: (0...steps).map { step in
                let angle = CGFloat(step) / CGFloat(steps) * 2 * .pi
                return CGPoint(x: frame.midX + cos(angle) * frame.width / 2, y: frame.midY + sin(angle) * frame.height / 2)
            })
        }
    }

    private static func distance(_ p: CGPoint, along path: [CGPoint]) -> CGFloat {
        guard path.count > 1 else { return path.first.map { hypot(p.x - $0.x, p.y - $0.y) } ?? .infinity }
        return zip(path, path.dropFirst()).map { distance(p, from: $0, to: $1) }.min() ?? .infinity
    }

    private static func distance(_ p: CGPoint, from a: CGPoint, to b: CGPoint) -> CGFloat {
        let (dx, dy) = (b.x - a.x, b.y - a.y)
        let length = dx * dx + dy * dy
        let t = length > 0 ? min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / length, 0), 1) : 0
        return hypot(p.x - a.x - t * dx, p.y - a.y - t * dy)
    }

    // MARK: Freehand

    /// The fewest vertices that keep a freehand path within `tolerance` pixels (Ramer, Douglas and Peucker), so its handles can be used.
    static func simplified(_ path: [CGPoint], tolerance: CGFloat) -> [CGPoint] {
        guard path.count > 2 else { return path }
        var keep = [Bool](repeating: false, count: path.count)
        keep[0] = true
        keep[path.count - 1] = true
        var open = [(0, path.count - 1)]
        while let (from, to) = open.popLast() {
            var farthest = (index: from, distance: tolerance)
            for i in from + 1 ..< max(to, from + 1) {
                let d = distance(path[i], from: path[from], to: path[to])
                if d > farthest.distance { farthest = (i, d) }
            }
            if farthest.index != from {
                keep[farthest.index] = true
                open.append((from, farthest.index))
                open.append((farthest.index, to))
            }
        }
        return zip(path, keep).filter(\.1).map(\.0)
    }

    /// The area a closed path encloses, in square pixels; negative when it runs the other way round.
    static func signedArea(_ path: [CGPoint]) -> CGFloat {
        guard path.count > 2 else { return 0 }
        var twice: CGFloat = 0
        for i in path.indices {
            let (a, b) = (path[i], path[(i + 1) % path.count])
            twice += a.x * b.y - b.x * a.y
        }
        return twice / 2
    }

    /// The vertices of a thinned path lie on the drawn one, so its sides cut every bulge and it encloses too little. This moves all sides
    /// outward by the same small way, at most `limit`, until the area is the drawn one again.
    static func widened(_ vertices: [CGPoint], toAreaOf drawn: [CGPoint], limit: CGFloat, in image: CGSize) -> [CGPoint] {
        let wanted = signedArea(drawn)
        let round: CGFloat = wanted < 0 ? -1 : 1
        let count = vertices.count
        /// Outward from each vertex, as far as its two sides need to move by one; a sharp corner moves by two at most.
        let outward: [CGPoint] = vertices.indices.map { i in
            func normal(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
                let length = hypot(b.x - a.x, b.y - a.y)
                return length > 0 ? CGPoint(x: round * (b.y - a.y) / length, y: round * (a.x - b.x) / length) : .zero
            }
            let before = normal(vertices[(i + count - 1) % count], vertices[i])
            let after = normal(vertices[i], vertices[(i + 1) % count])
            let (x, y) = (before.x + after.x, before.y + after.y)
            let square = x * x + y * y
            return square >= 1 ? CGPoint(x: 2 * x / square, y: 2 * y / square) : CGPoint(x: x, y: y)
        }
        func moved(by way: CGFloat) -> [CGPoint] {
            zip(vertices, outward).map { CGPoint(x: min(max($0.x + $1.x * way, 0), image.width), y: min(max($0.y + $1.y * way, 0), image.height)) }
        }
        var around: CGFloat = 0
        for i in 0..<count { around += hypot(vertices[(i + 1) % count].x - vertices[i].x, vertices[(i + 1) % count].y - vertices[i].y) }
        guard around > 0 else { return vertices }
        var way: CGFloat = 0
        for _ in 0..<6 {
            let missing = (wanted - signedArea(moved(by: way))) * round
            way = min(max(way + missing / around, -limit), limit)
        }
        return moved(by: way)
    }
}
