//
//  FigureFit.swift
//  Role: where a region and its corner names go inside a given room: the region as large as the names leave it, no name on the figure, on
//        another name or outside the room. The names keep their size, so with larger text the figure gives way; where it would have to
//        give way too far, the names go and the caller writes them elsewhere (`showsNames`).
//

import CoreGraphics
import Foundation

public nonisolated struct FigureFit: Sendable, Equatable {
    /// The region's bounding box, y down from the room's top left.
    public let picture: CGRect
    /// The frame of each corner's name, in the order of `region.corners`; empty where the room is too small for them.
    public let labels: [CGRect]
    /// The figure and its names together.
    public var used: CGRect { labels.reduce(picture) { $0.union($1) } }
    /// Whether the names stand at their corners.
    public var showsNames: Bool { !labels.isEmpty }
    private let originX: Double
    private let originY: Double
    private let scale: Double

    /// `sizes` are the corner names' sizes; `gap` is the space between the outline and a name; without `named` the figure has the
    /// room to itself.
    public init(_ region: SphereRegion, sizes: [CGSize], in room: CGSize, gap: CGFloat = 4, named: Bool = true) {
        let sizes = region.corners.indices.map { $0 < sizes.count ? sizes[$0] : .zero }
        // The largest scale whose whole drawing, names included, fits; the need grows with the scale, so halving finds it.
        let full = max(Double(min(room.width / region.width, room.height / region.height)), 0)
        var low = 0.0, high = full
        for _ in 0..<40 {
            let middle = (low + high) / 2
            if Self.fits(region, sizes, scale: middle, gap: gap, in: room) { low = middle } else { high = middle }
        }
        var labels = Self.place(region, sizes, scale: low, gap: gap)
        // The figure is what people came for: names that leave it less than this part of the room are left out.
        if !named || low < Self.smallestShare * full || Self.overlaps(labels) {
            labels = []
            low = full
        }
        let body = CGRect(x: 0, y: 0, width: region.width * low, height: region.height * low)
        let all = labels.reduce(body) { $0.union($1) }
        let shift = CGPoint(x: (room.width - all.width) / 2 - all.minX, y: (room.height - all.height) / 2 - all.minY)
        picture = body.offsetBy(dx: shift.x, dy: shift.y)
        self.labels = labels.map { $0.offsetBy(dx: shift.x, dy: shift.y) }
        scale = low
        originX = Double(shift.x) - region.x.lowerBound * low
        originY = Double(shift.y) + region.y.upperBound * low
    }

    /// A place of the stereographic plane, on the screen.
    public func point(_ place: SIMD2<Double>) -> CGPoint {
        CGPoint(x: originX + place.x * scale, y: originY - place.y * scale)
    }

    /// The place under a point of the screen.
    public func place(_ point: CGPoint) -> SIMD2<Double> {
        guard scale > 0 else { return .zero }
        return SIMD2((Double(point.x) - originX) / scale, (originY - Double(point.y)) / scale)
    }

    // MARK: The names

    private static let smallestShare = 0.45

    private static func overlaps(_ frames: [CGRect]) -> Bool {
        frames.indices.contains { n in frames[(n + 1)...].contains { $0.intersects(frames[n]) } }
    }

    private static func fits(_ region: SphereRegion, _ sizes: [CGSize], scale: Double, gap: CGFloat, in room: CGSize) -> Bool {
        let all = place(region, sizes, scale: scale, gap: gap)
            .reduce(CGRect(x: 0, y: 0, width: region.width * scale, height: region.height * scale)) { $0.union($1) }
        return all.width <= room.width + 1e-6 && all.height <= room.height + 1e-6
    }

    /// The names' frames for a region drawn at `scale` with its bounding box at the origin.
    private static func place(_ region: SphereRegion, _ sizes: [CGSize], scale: Double, gap: CGFloat) -> [CGRect] {
        func screen(_ p: SIMD2<Double>) -> CGPoint { CGPoint(x: (p.x - region.x.lowerBound) * scale, y: (region.y.upperBound - p.y) * scale) }
        let outline = region.outline.map(screen)
        let middle = SIMD2((region.x.lowerBound + region.x.upperBound) / 2, (region.y.lowerBound + region.y.upperBound) / 2)
        var taken: [CGRect] = []
        return region.corners.enumerated().map { n, corner in
            let size = sizes[n], at = screen(corner.place)
            if corner.placement == .inside {
                // Under the mark in the middle of the picture.
                return CGRect(x: at.x - size.width / 2, y: at.y + gap + 2, width: size.width, height: size.height)
            }
            var away = corner.place - middle
            let length = (away * away).sum().squareRoot()
            away = length > 1e-9 ? away / length : SIMD2(1, 0)
            // Pushed outwards from the corner until it is clear of the outline and of the names before it: first straight along the way out
            // rounded to a side, then along the way out itself.
            let sides: [SIMD2<Double>] = abs(away.y) > 0.35 ? [SIMD2(0, away.y > 0 ? -1 : 1), SIMD2(away.x > 0 ? 1 : -1, 0)]
                : [SIMD2(away.x > 0 ? 1 : -1, 0), SIMD2(0, away.y > 0 ? -1 : 1)]
            var best: CGRect?
            for side in sides {
                let frame = CGRect(x: at.x + side.x * (size.width / 2 + gap) - size.width / 2,
                                   y: at.y + side.y * (size.height / 2 + gap) - size.height / 2, width: size.width, height: size.height)
                if !touches(outline, frame.insetBy(dx: -gap / 2, dy: -gap / 2)), !taken.contains(where: { $0.intersects(frame) }) {
                    best = frame
                    break
                }
            }
            if best == nil {
                let out = SIMD2(away.x, -away.y)
                for step in 0..<200 {
                    let reach = Double(gap) + Double(step) * 2
                    let centre = CGPoint(x: at.x + out.x * (reach + size.width / 2), y: at.y + out.y * (reach + size.height / 2))
                    let frame = CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height)
                    best = frame
                    if !touches(outline, frame.insetBy(dx: -gap / 2, dy: -gap / 2)), !taken.contains(where: { $0.intersects(frame) }) { break }
                }
            }
            let frame = best ?? .zero
            taken.append(frame)
            return frame
        }
    }

    /// Whether a frame touches the region: a point of the outline in it, or its centre inside the region.
    static func touches(_ outline: [CGPoint], _ frame: CGRect) -> Bool {
        guard let last = outline.last else { return false }
        var inside = false, previous = last
        let centre = CGPoint(x: frame.midX, y: frame.midY)
        for point in outline {
            // A long straight side has points only at its ends, so points along it are tried too.
            let steps = max(1, Int(max(abs(point.x - previous.x), abs(point.y - previous.y)) / 3))
            for step in 0..<steps {
                let t = Double(step) / Double(steps)
                if frame.contains(CGPoint(x: previous.x + (point.x - previous.x) * t, y: previous.y + (point.y - previous.y) * t)) { return true }
            }
            if (point.y > centre.y) != (previous.y > centre.y),
               centre.x < (previous.x - point.x) * (centre.y - point.y) / (previous.y - point.y) + point.x { inside.toggle() }
            previous = point
        }
        return inside
    }
}

/// How a figure and its names fill a width: the names at their corners, or listed under the figure where they would leave it too small.
nonisolated struct FigurePlacement: Sendable, Equatable {
    var fit: FigureFit
    /// Whether the names are listed under the figure.
    var listsNames: Bool
    /// The height of it all; the figure starts at the top.
    var height: CGFloat

    /// Room round the picture for the half of the outline's stroke that lies outside it.
    static let margin: CGFloat = 2
    static let listGap: CGFloat = 8

    /// - Parameters:
    ///   - names: The sizes of the corner names.
    ///   - list: The size of the list of them.
    ///   - height: The height offered; nil for as high as it needs.
    init(_ region: SphereRegion, names: [CGSize], list: CGSize, width: CGFloat, height: CGFloat?) {
        self.init(region, names: names, list: list, width: width, height: width, isHighAsNeeded: true)
        // A layout is asked for its height and then given it: that must not move the names. Any other height is filled.
        if let height, abs(height - self.height) > 0.5 {
            self.init(region, names: names, list: list, width: width, height: height, isHighAsNeeded: false)
        }
    }

    private init(_ region: SphereRegion, names: [CGSize], list: CGSize, width: CGFloat, height: CGFloat, isHighAsNeeded: Bool) {
        func fit(_ height: CGFloat, named: Bool) -> FigureFit {
            FigureFit(region, sizes: names, in: CGSize(width: max(width - 2 * Self.margin, 0), height: max(height - 2 * Self.margin, 0)), named: named)
        }
        let whole = fit(height, named: true)
        guard !whole.showsNames else {
            (self.fit, listsNames, self.height) = (whole, false, whole.used.height + 2 * Self.margin)
            return
        }
        // The list comes on top of a figure as high as it likes. In a given height the figure keeps a third, below which it shows nothing; a
        // list that needs more than the rest runs over, and the caller gives such a figure more height.
        let bare = isHighAsNeeded ? whole : fit(max(height - list.height - Self.listGap, height / 3), named: false)
        (self.fit, listsNames, self.height) = (bare, true, bare.used.height + 2 * Self.margin + Self.listGap + list.height)
    }
}
