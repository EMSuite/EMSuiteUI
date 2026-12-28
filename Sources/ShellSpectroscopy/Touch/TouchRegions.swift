//
//  TouchRegions.swift
//  Role: the rules a finger needs on a map that a pointer does not: how near counts as on, which drags a second finger has taken over,
//        a polygon's corners that buttons outside the picture can take back or finish, and the pixel a tap reads. No SwiftUI, so tests
//        hold them.
//

import CoreGraphics
import Foundation
import Observation

/// How near a press must be, in screen points, for what it may take hold of.
nonisolated enum RegionReach {
    /// A handle, a line or a polygon's first corner under a finger (`ipad-design/frame.md`: handles look 11 pt and answer within 24).
    static let touch: CGFloat = 24
    static let handle: CGFloat = 8
    static let closing: CGFloat = 9

    /// What a finger at `point` takes hold of. As `RegionEditing.hit`, but a handle's reach inside the region ends at a quarter of its
    /// short side: at 24 pt the eight handles would cover a small region whole and nothing be left to move it by.
    static func hit(_ geometry: RegionGeometry, at point: CGPoint, sx: CGFloat, sy: CGFloat, radius: CGFloat) -> RegionHit? {
        guard let hit = RegionEditing.hit(geometry, at: point, sx: sx, sy: sy, radius: radius) else { return nil }
        guard case .handle(let handle) = hit, let at = RegionEditing.handles(of: geometry).first(where: { $0.handle == handle })?.point else { return hit }
        let distance = hypot(CGFloat(at.x) * sx - point.x, CGFloat(at.y) * sy - point.y)
        let inside: Bool, side: CGFloat
        if case .line(let a, let b) = geometry {
            let ax = CGFloat(a.x) * sx, ay = CGFloat(a.y) * sy, dx = CGFloat(b.x) * sx - ax, dy = CGFloat(b.y) * sy - ay
            let along = (point.x - ax) * dx + (point.y - ay) * dy   // between the ends, not beyond one
            inside = along > 0 && along < dx * dx + dy * dy
            side = hypot(dx, dy)
        } else {
            let box = geometry.bounds
            inside = RegionEditing.contains(geometry, RegionPoint(x: Double(point.x / sx), y: Double(point.y / sy)), tolerance: 0)
            side = min(CGFloat(box.x1 - box.x0) * sx, CGFloat(box.y1 - box.y0) * sy)
        }
        return inside && distance > side / 4 ? .body : hit
    }

    /// Whether a tap reads the pixel under it: beside the regions and inside the selected one. On another region it selects that one, and a
    /// reading never changes the selection, which would run the fit again.
    static func readsPixel(tapped: UUID?, selected: UUID?) -> Bool { tapped == nil || tapped == selected }

    /// Whether the whole region is in the tile's view at this zoom.
    static func isInView(_ geometry: RegionGeometry, sx: CGFloat, sy: CGFloat, view: MapViewTransform, size: CGSize) -> Bool {
        let shown = (view.contentPoint(forTile: .zero, in: size), view.contentPoint(forTile: CGPoint(x: size.width, y: size.height), in: size))
        let box = geometry.bounds, rounding: CGFloat = 0.5
        return CGFloat(box.x0) * sx >= shown.0.x - rounding && CGFloat(box.y0) * sy >= shown.0.y - rounding
            && CGFloat(box.x1) * sx <= shown.1.x + rounding && CGFloat(box.y1) * sy <= shown.1.y + rounding
    }
}

/// Which one-finger drags a view may act on. A second finger takes the picture (zoom and pan), and the drag under the first one stays
/// ignored until it ends: the picture has moved under it. A drag is known by where it began.
nonisolated struct DragClaim: Equatable {
    private(set) var lostStart: CGPoint?

    mutating func takes(_ start: CGPoint, whileTwoFingers: Bool) -> Bool {
        if whileTwoFingers { lostStart = start }
        return lostStart != start
    }
}

/// The corners of a polygon being drawn. A class of its own, so the buttons beside the picture act on what the layer in it draws.
@MainActor
@Observable
final class PolygonSketch {
    private(set) var corners: [RegionPoint] = []

    var isEmpty: Bool { corners.isEmpty }
    var canClose: Bool { corners.count >= 3 }

    func add(_ corner: RegionPoint) { corners.append(corner) }
    func removeLast() { if !corners.isEmpty { corners.removeLast() } }
    func clear() { if !corners.isEmpty { corners = [] } }

    /// The finished polygon, and an empty sketch; nil below three corners, which stay.
    func close() -> [RegionPoint]? {
        guard canClose else { return nil }
        defer { corners = [] }
        return corners
    }
}

/// The pixel a finger reads on the maps. Every map marks it and shows its own value there: no pointer stands on one of them.
public struct MapTileProbe {
    /// The pixel to mark; nil for none.
    public var pixel: (x: Int, y: Int)?
    /// This map's name and value at the pixel ("Fe 12.3 wt%"), in the place of its name; nil keeps the name.
    public var reading: String?
    /// A tap on the picture, in scan pixels.
    public var onTap: (Int, Int) -> Void

    public init(pixel: (x: Int, y: Int)?, reading: String?, onTap: @escaping (Int, Int) -> Void) {
        self.pixel = pixel; self.reading = reading; self.onTap = onTap
    }
}
