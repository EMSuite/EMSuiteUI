//
//  ContourLines.swift
//  Role: lines of equal value through samples on a square grid (marching squares; Lorensen and Cline 1987, in the plane), joined into
//        polylines so a line is drawn as one stroke.
//

import Foundation

nonisolated enum ContourLines {
    /// The polylines of `level` in grid units (column, row). `samples` row-major; a saddle is split by the mean of its four corners.
    static func trace(_ samples: [Double], columns: Int, rows: Int, level: Double) -> [[SIMD2<Double>]] {
        guard columns > 1, rows > 1, samples.count == columns * rows else { return [] }
        // An edge of the grid by number: horizontal ones 2k, vertical ones 2k + 1, k the sample at its start.
        func crossing(_ edge: Int) -> SIMD2<Double> {
            let k = edge / 2, next = edge % 2 == 0 ? k + 1 : k + columns
            let a = samples[k], b = samples[next]
            let t = a == b ? 0.5 : min(max((level - a) / (b - a), 0), 1)
            let start = SIMD2(Double(k % columns), Double(k / columns))
            return edge % 2 == 0 ? start + SIMD2(t, 0) : start + SIMD2(0, t)
        }
        var neighbours: [Int: [Int]] = [:]
        var order: [Int] = []
        func join(_ a: Int, _ b: Int) {
            if neighbours[a] == nil { order.append(a) }
            if neighbours[b] == nil { order.append(b) }
            neighbours[a, default: []].append(b)
            neighbours[b, default: []].append(a)
        }
        for row in 0..<(rows - 1) {
            for column in 0..<(columns - 1) {
                let k = row * columns + column
                let corner = [samples[k], samples[k + 1], samples[k + columns + 1], samples[k + columns]]
                let above = corner.map { $0 >= level }
                let own = 2 * k, right = own + 3, upper = own + 2 * columns, edges = [own, right, upper, own + 1]
                let cut = (0..<4).filter { above[$0] != above[($0 + 1) % 4] }
                if cut.count == 2 {
                    join(edges[cut[0]], edges[cut[1]])
                } else if cut.count == 4 {
                    // The line goes round corners 1 and 3 when the middle belongs with corners 0 and 2, else round 0 and 2.
                    if (corner.reduce(0, +) / 4 >= level) == above[0] {
                        join(edges[0], edges[1])
                        join(edges[2], edges[3])
                    } else {
                        join(edges[3], edges[0])
                        join(edges[1], edges[2])
                    }
                }
            }
        }

        var lines: [[SIMD2<Double>]] = []
        var visited: Set<Int> = []
        func walk(from start: Int) {
            guard visited.insert(start).inserted else { return }
            var line = [start], here = start
            while let next = neighbours[here]?.first(where: { !visited.contains($0) }) {
                visited.insert(next)
                line.append(next)
                here = next
            }
            // A closed line comes back to where it began.
            if line.count > 2, neighbours[here]?.contains(start) == true { line.append(start) }
            if line.count > 1 { lines.append(line.map(crossing)) }
        }
        // Open lines from their ends first, then what is left is closed.
        for edge in order where neighbours[edge]?.count == 1 { walk(from: edge) }
        for edge in order { walk(from: edge) }
        return lines
    }
}
