//
//  CrystalNeighbourGrid.swift
//  Role: which points lie near a point, without comparing all with all: a slab has 20 000 atoms.
//

import simd

/// Points sorted into cubes of one edge length; a search looks only into the cubes it touches.
nonisolated struct CrystalNeighbourGrid {
    private let points: [SIMD3<Double>]
    private let edge: Double
    private var cubes: [SIMD3<Int32>: [Int32]] = [:]

    /// `edge` is best the usual search radius.
    init(_ points: [SIMD3<Double>], edge: Double) {
        self.points = points
        self.edge = max(edge, 1e-3)
        for (i, p) in points.enumerated() { cubes[cube(p), default: []].append(Int32(i)) }
    }

    private func cube(_ p: SIMD3<Double>) -> SIMD3<Int32> {
        let q = simd_clamp((p / edge).rounded(.down), SIMD3(repeating: -1e9), SIMD3(repeating: 1e9))
        return SIMD3(Int32(q.x), Int32(q.y), Int32(q.z))
    }

    /// Calls `body` with the index and the distance of every point within `radius` of `p`, `p` itself included when it is one.
    func forEach(near p: SIMD3<Double>, within radius: Double, _ body: (Int, Double) -> Void) {
        let lo = cube(p - radius), hi = cube(p + radius)
        for x in lo.x...hi.x { for y in lo.y...hi.y { for z in lo.z...hi.z {
            for i in cubes[SIMD3(x, y, z)] ?? [] {
                let d = simd_length(points[Int(i)] - p)
                if d <= radius { body(Int(i), d) }
            }
        }}}
    }
}
