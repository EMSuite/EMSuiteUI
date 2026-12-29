//
//  SphereRaster.swift
//  Role: the pixels of an orientation figure: 8-bit RGBA over the bounding box of its region, rows from the top. A pixel past the edge
//        carries the colour of the nearest place inside, so the view can cut the picture along the outline, smooth at any size.
//

import Foundation

public nonisolated struct SphereRaster: Sendable, Equatable {
    public let width: Int
    public let height: Int
    /// Opaque RGBA, row-major from the top-left.
    public let rgba: [UInt8]

    /// The region painted by `colours`, which is given one row of directions at a time; `side` pixels along its longer edge.
    init(_ region: SphereRegion, side: Int, colours: ([SIMD3<Double>]) -> [SIMD3<Double>]) {
        let side = min(max(side, 8), 2048)
        let step = max(region.width, region.height) / Double(side)
        let width = max(1, Int((region.width / step).rounded())), height = max(1, Int((region.height / step).rounded()))
        var out = [UInt8](repeating: 255, count: width * height * 4)
        let stepX = region.width / Double(width), stepY = region.height / Double(height)
        for row in 0..<height {
            let y = region.y.upperBound - (Double(row) + 0.5) * stepY
            let directions = (0..<width).map { column in
                region.nearestDirection(to: SIMD2(region.x.lowerBound + (Double(column) + 0.5) * stepX, y))
            }
            for (column, rgb) in colours(directions).enumerated() {
                let offset = (row * width + column) * 4
                out[offset] = Self.byte(rgb.x)
                out[offset + 1] = Self.byte(rgb.y)
                out[offset + 2] = Self.byte(rgb.z)
            }
        }
        self.width = width
        self.height = height
        rgba = out
    }

    /// A channel in 0...1 to the nearest byte; NaN is 0.
    static func byte(_ value: Double) -> UInt8 {
        value.isNaN ? 0 : UInt8((min(max(value, 0), 1) * 255).rounded())
    }
}
