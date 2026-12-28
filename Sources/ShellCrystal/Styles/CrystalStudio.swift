//
//  CrystalStudio.swift
//  Role: the light of the crystal view, as numbers. A photographer's set-up around the crystal, fixed to the camera while the crystal
//        turns: a large soft box at the upper left, a strip behind on the right that draws a bright rim, a weak fill, and a room that is lighter
//        above than below. RealityKit takes it as a picture of the surroundings (latitude and longitude), so balls get soft gradients and
//        round reflections and no side of the crystal is black.
//        And the shade table: the colour factor of a surface point by how open it is (CrystalShading) and how far back it lies.
//        Directions are the view's: x right, y up, z towards the reader.
//

import simd

nonisolated enum CrystalStudio {
    /// A soft-edged round lamp: full inside `inner`, nothing beyond `outer` (radians from `direction`).
    struct Lamp {
        var direction: SIMD3<Double>
        var inner: Double
        var outer: Double
        var light: SIMD3<Double>
    }

    static let key = Lamp(direction: simd_normalize([-0.55, 0.66, 0.51]), inner: 0.36, outer: 0.62, light: SIMD3(1.00, 0.985, 0.96) * 4.9)
    static let rim = Lamp(direction: simd_normalize([0.78, 0.30, -0.55]), inner: 0.22, outer: 0.50, light: SIMD3(0.90, 0.95, 1.00) * 4.6)
    static let fill = Lamp(direction: simd_normalize([0.62, -0.20, 0.76]), inner: 0.40, outer: 1.10, light: SIMD3(1, 1, 1) * 0.50)
    static let above = 0.34, below = 0.12

    /// The light arriving from `direction` (unit length), linear RGB. A white matt surface in even light of 1 looks 1.
    static func light(from direction: SIMD3<Double>) -> SIMD3<Double> {
        var sum = SIMD3<Double>(repeating: below + (above - below) * smooth((direction.y + 1) / 2))
        for lamp in [key, rim, fill] {
            let angle = acos(min(1, max(-1, simd_dot(direction, lamp.direction))))
            sum += lamp.light * smooth((lamp.outer - angle) / (lamp.outer - lamp.inner))
        }
        return sum
    }

    /// The brightest value of `light`: the picture is stored divided by this and the light's strength multiplied by it.
    static let peak = 5.3

    /// The direction seen at a pixel's middle in a picture of the surroundings, `width` twice `height`: the middle column looks along -z
    /// (away from the reader), the top row up, as Core Graphics and RealityKit lay an equirectangular picture out.
    static func direction(column: Int, row: Int, width: Int, height: Int) -> SIMD3<Double> {
        let longitude = ((Double(column) + 0.5) / Double(width) - 0.5) * 2 * .pi
        let latitude = (0.5 - (Double(row) + 0.5) / Double(height)) * .pi
        return SIMD3(sin(longitude) * cos(latitude), sin(latitude), -cos(longitude) * cos(latitude))
    }

    /// The surroundings as sRGB bytes (red, green, blue, 255), row by row from the top, divided by `peak`.
    static func surroundings(width: Int, height: Int) -> [UInt8] {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(width * height * 4)
        for row in 0..<height { for column in 0..<width {
            let c = light(from: direction(column: column, row: row, width: width, height: height)) / peak
            for x in [c.x, c.y, c.z] { bytes.append(byte(x)) }
            bytes.append(255)
        }}
        return bytes
    }

    // MARK: - Shade table

    /// Columns: openness from 0 to 1. Rows: depth from the front (0) to the back (1).
    static let shadeSize = 64
    /// What a closed-in point keeps of its colour, and what the farthest point keeps. Colour still names the element there.
    static let closedShade = 0.20, backShade = 0.42

    /// The factor on a surface's colour, in linear light.
    static func shade(openness: Double, depth: Double) -> Double {
        let open = min(max(openness, 0), 1), back = min(max(depth, 0), 1)
        return (closedShade + (1 - closedShade) * pow(open, 1.5)) * (1 - (1 - backShade) * smooth(back))
    }

    /// The table as sRGB bytes, `shadeSize` square, the front row first.
    static func shadeTable() -> [UInt8] {
        let n = shadeSize
        var bytes: [UInt8] = []
        bytes.reserveCapacity(n * n * 4)
        for row in 0..<n { for column in 0..<n {
            let b = byte(shade(openness: Double(column) / Double(n - 1), depth: Double(row) / Double(n - 1)))
            bytes += [b, b, b, 255]
        }}
        return bytes
    }

    /// Where `value` (0 to 1) sits along the table: at texel middles, so the repeating sampler never mixes one end with the other.
    static func coordinate(_ value: Float) -> Float {
        let n = Float(shadeSize)
        return (0.5 + min(max(value, 0), 1) * (n - 1)) / n
    }

    /// 0 below 0, 1 above 1, smooth between.
    static func smooth(_ x: Double) -> Double { let t = min(max(x, 0), 1); return t * t * (3 - 2 * t) }

    /// An sRGB colour as linear light.
    static func linear(_ c: SIMD3<Double>) -> SIMD3<Double> {
        func one(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return SIMD3(one(c.x), one(c.y), one(c.z))
    }

    /// Linear light to an sRGB byte.
    static func byte(_ linear: Double) -> UInt8 {
        let x = min(max(linear, 0), 1)
        let s = x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055
        return UInt8((s * 255).rounded())
    }
}
