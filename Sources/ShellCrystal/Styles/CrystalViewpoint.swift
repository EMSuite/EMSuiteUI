//
//  CrystalViewpoint.swift
//  Role: the camera of a layout and where it puts each ball on the pane: parallel, or in perspective. One set of numbers for the
//        RealityKit camera, the hover chip, a tap and the element symbols, so they cannot disagree. The parallel case is
//        `CrystalProjection`'s arithmetic; in perspective the camera stands where the crystal's sphere just fits the shorter side.
//

import CoreGraphics
import simd

/// Where the atoms of a `CrystalLayout` land on a pane, in SwiftUI points (origin top left, y down).
nonisolated struct CrystalViewpoint: Sendable {
    let layout: CrystalLayout
    let size: CGSize
    let rotation: simd_double3x3
    /// The camera's distance from the crystal's middle in Å; nil in parallel projection.
    let distance: Double?
    /// Points per Å at the crystal's middle.
    let scale: Double

    /// The angle the pane's shorter side spans in perspective: a long lens, near enough to parallel that a cube still reads as one.
    static let fieldOfView = 30 * Double.pi / 180

    init(_ layout: CrystalLayout, orientation: simd_double3x3, size: CGSize) {
        self.layout = layout
        self.size = size
        rotation = CrystalTurn.viewRotation(orientation)
        let width = max(Double(size.width), 1), height = max(Double(size.height), 1)
        // Panes narrower than a tenth of their height keep the tenth, as the parallel camera does.
        let half = min(max(width, 0.1 * height), height) / 2
        let reach = layout.radius * CrystalProjection.margin
        if layout.appearance.perspective {
            // The sphere of radius `reach` touches the cone of the lens at this distance.
            let distance = reach / sin(Self.fieldOfView / 2)
            self.distance = distance
            scale = half / tan(Self.fieldOfView / 2) / distance
        } else {
            distance = nil
            scale = half / reach
        }
    }

    /// The lens's whole vertical angle in radians for a pane of this shape; nil in parallel projection.
    var verticalFieldOfView: Double? {
        guard distance != nil else { return nil }
        let aspect = max(Double(size.width) / max(Double(size.height), 1), 0.1)
        return 2 * atan(tan(Self.fieldOfView / 2) / min(aspect, 1))
    }

    /// The screen point of a crystal position, its depth in Å towards the viewer, and the points per Å there.
    func project(_ position: SIMD3<Double>) -> (point: CGPoint, depth: Double, scale: Double) {
        let v = rotation * (position - layout.centre)
        // Nothing drawn reaches the camera; the bound only keeps a stray position from dividing by zero.
        let s = distance.map { scale * $0 / max($0 - v.z, 0.05 * $0) } ?? scale
        return (CGPoint(x: Double(size.width) / 2 + v.x * s, y: Double(size.height) / 2 - v.y * s), v.z, s)
    }

    /// The radius in points at which ball `index` is seen.
    func seenRadius(_ index: Int) -> Double {
        let ball = layout.balls[index]
        guard let distance else { return ball.radius * scale }
        // A sphere shows a little more than its cross-section when seen from near.
        let away = simd_length(rotation * (ball.position - layout.centre) - SIMD3(0, 0, distance))
        return scale * distance * ball.radius / (max(away * away - ball.radius * ball.radius, 1e-6)).squareRoot()
    }

    /// The nearest opaque polyhedron at `point`: the depth of its face there, and the ball inside it. Nil while the polyhedra are glass.
    private func solid(at point: CGPoint) -> (depth: Double, ball: Int)? {
        guard !layout.opaque.isEmpty else { return nil }
        // The line of sight through `point`, in the crystal's frame.
        let x = (Double(point.x) - Double(size.width) / 2) / scale, y = (Double(size.height) / 2 - Double(point.y)) / scale
        let eye = distance.map { SIMD3(0, 0, $0) } ?? SIMD3(x, y, 2 * layout.radius)
        let sight = distance.map { simd_normalize(SIMD3(x, y, -$0)) } ?? SIMD3(0, 0, -1)
        let back = rotation.transpose, start = back * eye + layout.centre, along = back * sight
        var best: (t: Double, centre: Int)?
        for solid in layout.opaque {
            if let t = solid.entry(from: start, along: along), t < best?.t ?? .infinity { best = (t, solid.centre) }
        }
        return best.map { (eye.z + $0.t * sight.z, layout.ballOfAtom[$0.centre]) }
    }

    /// Whether an opaque polyhedron stands before ball `index` at its middle.
    private func isHidden(_ index: Int, _ seen: (point: CGPoint, depth: Double, scale: Double)) -> Bool {
        guard let solid = solid(at: seen.point) else { return false }
        return solid.depth > seen.depth + layout.balls[index].radius
    }

    /// The front-most ball that covers `point`, or nil. A ball smaller than `minimumReach` points is found within that reach. On the face
    /// of an opaque polyhedron it is the ball inside, which gives the face its colour.
    func ball(at point: CGPoint, minimumReach: Double = 5) -> Int? {
        var best: (index: Int, depth: Double)?
        for (i, ball) in layout.balls.enumerated() {
            let p = project(ball.position)
            guard Self.distance(p.point, point) <= max(seenRadius(i), minimumReach) else { continue }
            if best == nil || p.depth > best!.depth { best = (i, p.depth) }
        }
        guard let solid = solid(at: point) else { return best?.index }
        guard let best else { return solid.ball }
        // The ball's own front at the point: a corner stands out of the faces that meet in it.
        let seen = project(layout.balls[best.index].position), aside = Self.distance(seen.point, point) / seen.scale
        let front = seen.depth + max(layout.balls[best.index].radius * layout.balls[best.index].radius - aside * aside, 0).squareRoot()
        return solid.depth > front ? solid.ball : best.index
    }

    /// The ball a finger at `point` means: the one it covers, else the one with the nearest middle within `reach` points on the pane,
    /// half of Apple's smallest touch target.
    func ball(touchedAt point: CGPoint, reach: Double = 22) -> Int? {
        if let index = ball(at: point, minimumReach: 0) { return index }
        var near: [(index: Int, distance: Double, depth: Double)] = []
        for (i, ball) in layout.balls.enumerated() {
            let p = project(ball.position), d = Self.distance(p.point, point)
            if d <= reach, !isHidden(i, p) { near.append((i, d, p.depth)) }
        }
        guard let nearest = near.map(\.distance).min() else { return nil }
        // Atoms of one column share a middle: the front one, as everywhere here.
        return near.filter { $0.distance <= nearest + 0.5 }.max { $0.depth < $1.depth }?.index
    }

    /// The balls that carry a label under Differentiate Without Color: the nearest first, a ball whose middle a nearer one or an
    /// opaque polyhedron covers left out, at most `limit`.
    func labelledBalls(limit: Int = 300) -> [(index: Int, point: CGPoint)] {
        let nearestFirst = layout.balls.indices.map { (index: $0, seen: project(layout.balls[$0].position)) }
            .sorted { $0.seen.depth > $1.seen.depth }
        var shown: [(index: Int, point: CGPoint, radius: Double)] = []
        for (i, seen) in nearestFirst where shown.count < limit {
            let covered = shown.contains { s in
                let d = Self.distance(s.point, seen.point)
                return d * d < s.radius * s.radius * 0.8
            }
            if !covered, !isHidden(i, seen) { shown.append((i, seen.point, seenRadius(i))) }
        }
        return shown.map { (index: $0.index, point: $0.point) }
    }

    /// Whether the letters on ball `index` are black or white: whichever stands out more from the ball's colour as darkened by its depth.
    /// On a ball of one colour the better of the two is always at 4.5 to 1 or more.
    func takesBlackLetters(_ index: Int) -> Bool { Self.contrast(ofBlackOn: luminance(index)) >= Self.contrast(ofWhiteOn: luminance(index)) }

    /// The relative luminance (WCAG) of the middle of ball `index` in even light.
    func luminance(_ index: Int) -> Double {
        let ball = layout.balls[index]
        let depth = 0.5 - (rotation * (ball.position - layout.centre)).z / (2 * layout.radius)
        let colour = ball.shares.reduce(SIMD3<Double>.zero) { $0 + CrystalStudio.linear($1.atomicNumber.map(CrystalPalette.color(z:)) ?? CrystalDrawing.vacancy) * $1.fraction }
        return simd_dot(colour, [0.2126, 0.7152, 0.0722]) * CrystalStudio.shade(openness: 1, depth: depth)
    }

    static func contrast(ofBlackOn luminance: Double) -> Double { (luminance + 0.05) / 0.05 }
    static func contrast(ofWhiteOn luminance: Double) -> Double { 1.05 / (luminance + 0.05) }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
        let dx = Double(a.x - b.x), dy = Double(a.y - b.y)
        return (dx * dx + dy * dy).squareRoot()
    }
}
