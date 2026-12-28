//
//  Reference.swift
//  Role: reads Fixtures/orix-pyxem.json, what orix 0.15.0 and pyxem 0.21.0 draw (tools/shell_orientation_reference.py).
//

import DiffractoCore
import DiffractoOrientation
import Foundation

nonisolated struct Reference: Decodable {
    struct Key: Decodable {
        let labels: [[Int]]
        let corners: [[Double]]
        let directions: [[Double]]
        let colours: [[Double]]
    }

    struct Texture: Decodable {
        let euler: [[Double]]
        let group: String
        let family: [Int]
        let axis: [Double]
        let lattice: [Double]
        let polePoints: [[Double]]
        let inversePolePoints: [[Double]]
        let poleDirections: [[Double]]
        let poleDensities: [Double]
        let poleMaximum: Double
        let inverseDirections: [[Double]]
        let inverseDensities: [Double]
        /// What orix gives in the same bins for a sample without texture.
        let inverseFlat: [Double]
        let inverseMaximum: Double
        let inverseMaximumOverFlat: Double

        var orientations: Orientations {
            Orientations.fromEuler(euler.map(vector), symmetry: PointGroup.named(group)!, degrees: true)
        }

        var cell: CrystalLattice {
            CrystalLattice(a: lattice[0], b: lattice[1], c: lattice[2], alpha: lattice[3], beta: lattice[4], gamma: lattice[5])
        }
    }

    let keys: [String: Key]
    let textures: [Texture]

    static func load(_ file: String = #filePath) throws -> Reference {
        let url = URL(fileURLWithPath: file).deletingLastPathComponent().appendingPathComponent("Fixtures/orix-pyxem.json")
        return try JSONDecoder().decode(Reference.self, from: Data(contentsOf: url))
    }
}

nonisolated func vector(_ row: [Double]) -> SIMD3<Double> { SIMD3(row[0], row[1], row[2]) }

nonisolated func vector(_ row: [Int]) -> SIMD3<Double> { vector(row.map(Double.init)) }

nonisolated func distance(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { ((a - b) * (a - b)).sum().squareRoot() }

/// The eleven Laue groups.
nonisolated let laueNames = ["-1", "2/m", "mmm", "4/m", "4/mmm", "-3", "-3m", "6/m", "6/mmm", "m-3", "m-3m"]

/// The same directions each run.
nonisolated struct Directions: Sequence, IteratorProtocol {
    private var state: UInt64 = 42

    private mutating func unit() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(state >> 11) / Double(1 << 53)
    }

    /// Even over the sphere.
    mutating func next() -> SIMD3<Double>? {
        let z = 2 * unit() - 1, azimuth = 2 * Double.pi * unit(), ring = (1 - z * z).squareRoot()
        return SIMD3(ring * cos(azimuth), ring * sin(azimuth), z)
    }
}
