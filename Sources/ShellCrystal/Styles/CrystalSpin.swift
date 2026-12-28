//
//  CrystalSpin.swift
//  Role: the turn from one orientation to another when it is set from outside (a typed zone axis, Return to Zone Axis, Index), frame by
//        frame: the shortest way round, slow at both ends. RealityKit could move the entity by itself, but the shade by depth has to
//        follow every step.
//

import simd

nonisolated struct CrystalSpin {
    private let from: simd_quatd, to: simd_quatd
    private let end: simd_double3x3
    private let duration: Double
    private var time = 0.0

    init(from start: simd_double3x3, to end: simd_double3x3, duration: Double) {
        from = simd_quatd(CrystalTurn.orthonormalized(start))
        to = simd_quatd(CrystalTurn.orthonormalized(end))
        self.end = end
        self.duration = max(duration, 1e-3)
    }

    var isOver: Bool { time >= duration }

    /// The orientation now; exactly the end's once the spin is over.
    var orientation: simd_double3x3 {
        guard !isOver else { return end }
        let t = CrystalStudio.smooth(time / duration)
        return simd_double3x3(simd_normalize(simd_slerp(from, to, t)))
    }

    mutating func advance(by seconds: Double) { time += max(seconds, 0) }
}
