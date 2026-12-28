//
//  CrystalShading.swift
//  Role: the soft darkening where balls and sticks come close to each other. It shows which atom is in front of which without any
//        line, and it does not depend on how the crystal is turned, so it is computed once per scene and stored with each vertex.
//        Each neighbour is a sphere; how much of a surface point's view it blocks has a closed form (the cosine-weighted
//        solid angle of a sphere cut by the horizon: Quilez, "Sphere ambient occlusion", 2006; derivation in Snyder, "Area Light
//        Sources for Real-Time Graphics", MSR-TR-96-11, 1996). Several neighbours multiply, which counts overlapping ones once at most.
//

import simd

nonisolated enum CrystalShading {
    /// A sphere that blocks light: its centre and radius in Å.
    struct Blocker: Equatable {
        var centre: SIMD3<Float>
        var radius: Float
    }

    /// Neighbours farther than this, in Å, do not darken: a crystal goes on for ever, and all of it would turn black.
    static let reach: Float = 5

    /// The share (0 to 1) of the light arriving at a surface point with unit normal `normal` that a sphere blocks. `offset` leads
    /// from the point to the sphere's centre.
    static func blocked(offset: SIMD3<Float>, normal: SIMD3<Float>, radius: Float) -> Float {
        let d = simd_length(offset)
        guard d > radius * 1.0001 else { return simd_dot(offset, normal) > 0 ? 1 : 0 }   // inside or touching the sphere
        let cosine = simd_dot(offset, normal) / d
        let h = d / radius, h2 = h * h
        if cosine * h <= -1 { return 0 }                    // wholly below the horizon
        if cosine * h >= 1 { return cosine / h2 }           // wholly above it
        let s = (h2 - 1).squareRoot()
        let k = (max(0, 1 - h2 * cosine * cosine)).squareRoot()
        let sine = (max(1e-9, 1 - cosine * cosine)).squareRoot()
        let a = cosine * acos(min(1, max(-1, -cosine * s / sine))) - k * s
        return min(1, max(0, (a / h2 + atan2(k, s)) / .pi))
    }

    /// How open (1 free, 0 closed in) a surface point is among `blockers`. The far ones fade out towards `reach`.
    static func openness(at point: SIMD3<Float>, normal: SIMD3<Float>, among blockers: ArraySlice<Blocker>) -> Float {
        var open: Float = 1
        for b in blockers {
            let offset = b.centre - point
            let d2 = simd_length_squared(offset) / (reach * reach)
            guard d2 < 1 else { continue }
            open *= 1 - blocked(offset: offset, normal: normal, radius: b.radius) * (1 - d2)
        }
        return open
    }

    /// For every ball, the balls around it that block the most light, strongest first and at most `limit`, in one array with a range
    /// per ball.
    static func neighbours(of balls: [CrystalBall], centre: SIMD3<Double>, limit: Int) -> (blockers: [Blocker], ranges: [Range<Int>]) {
        let grid = CrystalNeighbourGrid(balls.map(\.position), edge: Double(reach))
        var blockers: [Blocker] = [], ranges: [Range<Int>] = []
        for (i, ball) in balls.enumerated() {
            var near: [(weight: Double, index: Int)] = []
            grid.forEach(near: ball.position, within: Double(reach)) { j, d in
                guard j != i, d > 1e-6 else { return }
                near.append((balls[j].radius * balls[j].radius / (d * d) * (1 - d * d / Double(reach * reach)), j))
            }
            // The index breaks ties, so one scene is shaded the same way every time.
            near.sort { ($1.weight, $0.index) < ($0.weight, $1.index) }
            let start = blockers.count
            for n in near.prefix(limit) {
                blockers.append(Blocker(centre: SIMD3<Float>(balls[n.index].position - centre), radius: Float(balls[n.index].radius)))
            }
            ranges.append(start..<blockers.count)
        }
        return (blockers, ranges)
    }
}
