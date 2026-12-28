//
//  StateDrawing.swift
//  Role: the quiet drawing over an empty pane's words: what will stand here once there is data. An image, a pattern, a spectrum, a map, a
//        scan. Plain geometry, no view: `StateDrawingView` strokes it, and a test can look at it. Computed, not stored as pictures, so it is
//        sharp at every size and takes the window's colour in light and dark.
//

import Foundation

public nonisolated enum StateDrawing: String, CaseIterable, Sendable {
    /// Atom columns of two grains.
    case image
    /// Spots around a centre, fading outwards.
    case pattern
    /// Peaks on a background.
    case spectrum
    /// Grains.
    case map
    /// A scan: one small pattern at each point.
    case scan

    struct Point: Equatable, Sendable {
        var x: Double
        var y: Double
    }

    /// One stroke or dot. `strength` is 0...1, the share of the drawing's ink.
    enum Mark: Equatable, Sendable {
        case dot(Point, radius: Double, strength: Double)
        case area([Point], strength: Double)
        case line([Point], width: Double, strength: Double)

        var strength: Double {
            switch self {
            case .dot(_, _, let s), .area(_, let s), .line(_, _, let s): s
            }
        }
    }

    /// The drawing's own coordinates; the view scales them.
    static let width = 176.0
    static let height = 112.0

    /// The marks in the order a scan reads them, top row first, so a wait can fill the drawing as the file arrives.
    /// Computed once for each drawing: a view asks again at every redraw.
    var marks: [Mark] { Self.all[self] ?? [] }

    private static let all: [StateDrawing: [Mark]] = Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.drawn()) })

    private func drawn() -> [Mark] {
        switch self {
        case .image: Self.lattice()
        case .pattern: Self.spots()
        case .spectrum: Self.peaks()
        case .map: Self.grains()
        case .scan: Self.scanned()
        }
    }

    // MARK: The five

    /// Two lattices that meet along a slanted boundary, fading towards the edge of the picture.
    private static func lattice() -> [Mark] {
        let centre = Point(x: width / 2, y: height / 2)
        var dots: [(Point, Double)] = []
        for (angle, side) in [(0.10, 1.0), (0.52, -1.0)] {
            let a = 11.0, (c, s) = (cos(angle), sin(angle))
            for i in -14...14 {
                for j in -14...14 {
                    let u = (Double(i) + 0.5 * Double(j)) * a, v = Double(j) * a * 0.866
                    let p = Point(x: centre.x + u * c - v * s, y: centre.y + u * s + v * c)
                    // The boundary runs from the lower left to the upper right; each grain keeps clear of it.
                    let across = (p.x - centre.x - 6) * 0.94 + (p.y - centre.y) * 0.34
                    guard across * side < -3.2 else { continue }
                    let fade = 1 - pow(pow(abs(p.x - centre.x) / 84, 4) + pow(abs(p.y - centre.y) / 52, 4), 0.5)
                    if fade > 0.1 { dots.append((p, min(fade * 1.15, 1) * (side > 0 ? 1 : 0.62))) }
                }
            }
        }
        return dots.sorted { $0.0.y < $1.0.y }.map { .dot($0.0, radius: 2.5, strength: $0.1) }
    }

    private static func spots() -> [Mark] {
        let centre = Point(x: width / 2, y: height / 2)
        var marks: [Mark] = []
        for h in -6...6 {
            for k in -6...6 where (h, k) != (0, 0) {
                let x = Double(h) * 17 + Double(k) * 4.6, y = Double(k) * 16.4 - Double(h) * 4.8
                guard abs(y) < 52, hypot(x, y) < 74 else { continue }
                let reach = exp(-pow(hypot(x, y) / 46, 2))
                // Weak and strong rows, as a real structure has them.
                let strength = ((h + k) % 2 == 0 ? 1 : 0.5) * (0.2 + 0.8 * reach)
                marks.append(.dot(Point(x: centre.x + x, y: centre.y + y), radius: 1.5 + 2.7 * reach, strength: strength))
            }
        }
        marks.append(.dot(centre, radius: 6, strength: 1))
        return marks.sorted { top($0) < top($1) }
    }

    private static func peaks() -> [Mark] {
        let base = height - 12, left = 8.0, right = width - 8
        let lines: [(place: Double, spread: Double, height: Double)] = [
            (0.13, 0.012, 34), (0.24, 0.013, 76), (0.29, 0.013, 24), (0.52, 0.016, 47), (0.565, 0.016, 15), (0.80, 0.019, 20),
        ]
        func signal(_ t: Double) -> Double {
            var sum = 17 * exp(-t * 2.6) * (1 - exp(-t * 26))
            for line in lines {
                let off = (t - line.place) / line.spread
                sum += line.height * exp(-off * off / 2)
            }
            return sum
        }
        let curve = (0...220).map { i -> Point in
            let t = Double(i) / 220
            return Point(x: left + t * (right - left), y: base - signal(t))
        }
        return [.area(curve + [Point(x: right, y: base), Point(x: left, y: base)], strength: 0.24),
                .line(curve, width: 1.6, strength: 0.95),
                .line([Point(x: left, y: base), Point(x: right, y: base)], width: 1, strength: 0.4)]
    }

    /// Cells around fixed seeds, each cut out of the frame by the half-way line to every other seed.
    private static func grains() -> [Mark] {
        let seeds: [(Double, Double, Double)] = [
            (18, 20, 0.34), (54, 12, 0.72), (92, 24, 0.26), (128, 10, 0.55), (162, 28, 0.38), (34, 52, 0.60), (70, 46, 0.44), (110, 54, 0.80),
            (146, 58, 0.24), (12, 84, 0.46), (50, 88, 0.28), (84, 82, 0.62), (120, 94, 0.40), (160, 92, 0.68),
        ]
        let frame = [Point(x: 4, y: 4), Point(x: width - 4, y: 4), Point(x: width - 4, y: height - 4), Point(x: 4, y: height - 4)]
        return seeds.enumerated().map { index, seed in
            var cell = frame
            for (other, rival) in seeds.enumerated() where other != index {
                let normal = Point(x: rival.0 - seed.0, y: rival.1 - seed.1)
                let length = hypot(normal.x, normal.y)
                // Short of half way: the gap between two cells is the grain boundary.
                let limit = length / 2 - 1.1
                cell = clip(cell) { ((($0.x - seed.0) * normal.x + ($0.y - seed.1) * normal.y) / length) - limit }
            }
            return .area(cell, strength: seed.2)
        }
        .sorted { top($0) < top($1) }
    }

    /// The part of a polygon where `side` is not positive.
    private static func clip(_ polygon: [Point], _ side: (Point) -> Double) -> [Point] {
        var kept: [Point] = []
        for (i, a) in polygon.enumerated() {
            let b = polygon[(i + 1) % polygon.count], (da, db) = (side(a), side(b))
            if da <= 0 { kept.append(a) }
            if (da < 0 && db > 0) || (da > 0 && db < 0) {
                let t = da / (da - db)
                kept.append(Point(x: a.x + t * (b.x - a.x), y: a.y + t * (b.y - a.y)))
            }
        }
        return kept
    }

    private static func scanned() -> [Mark] {
        var marks: [Mark] = []
        let (columns, rows, pitch) = (7, 4, 25.0)
        let (left, top) = ((width - Double(columns) * pitch) / 2, (height - Double(rows) * pitch) / 2)
        for row in 0..<rows {
            for column in 0..<columns {
                let centre = Point(x: left + (Double(column) + 0.5) * pitch, y: top + (Double(row) + 0.5) * pitch)
                marks.append(.area(square(around: centre, half: 10.8), strength: 0.13))
                // The lattice turns slowly from left to right, and one part of the scan is another crystal.
                let turn = Double(column) * 0.05, spots = column + row > 5 ? 4 : 6
                for spot in 0..<spots {
                    let angle = turn + Double(spot) * 2 * .pi / Double(spots)
                    marks.append(.dot(Point(x: centre.x + 7 * cos(angle), y: centre.y + 7 * sin(angle)), radius: 1.15, strength: 0.62))
                }
                marks.append(.dot(centre, radius: 2, strength: 1))
            }
        }
        return marks
    }

    /// A square with rounded corners.
    private static func square(around c: Point, half: Double) -> [Point] {
        let r = 3.0, inner = half - r
        return [(1.0, 1.0, 0.0), (-1, 1, 1), (-1, -1, 2), (1, -1, 3)].flatMap { corner in
            (0...4).map { step in
                let angle = (corner.2 + Double(step) / 4) * .pi / 2
                return Point(x: c.x + corner.0 * inner + r * cos(angle), y: c.y + corner.1 * inner + r * sin(angle))
            }
        }
    }

    private static func top(_ mark: Mark) -> Double {
        switch mark {
        case .dot(let p, _, _): p.y
        case .area(let points, _), .line(let points, _, _): points.map(\.y).min() ?? 0
        }
    }

    // MARK: Filling

    /// How strongly mark `index` of `count` is drawn while a file arrives: what has been read stands in full, the rest is a hint of it.
    /// A drawing of few marks (the spectrum) does not fill.
    static func share(of index: Int, in count: Int, filled fraction: Double?) -> Double {
        guard let fraction, count > 12 else { return 1 }
        return Double(index) < fraction * Double(count) ? 1 : 0.28
    }
}
