//
//  MapColoring.swift
//  Role: how a spectroscopy room's maps are coloured (design 2026-10-22 §2.4): each map in one colour (black to the colour: the element's) or on one of the shared
//        colormaps, a per-document appearance the person changes in the Maps section, and the colour mix: selected maps added into one composite tile, each in its
//        own colour. Pixels are made here from a map's values (pure, tested); what the values are is the room's.
//

import Accelerate
import ShellMetal
import SwiftUI

/// One map's colouring: black to a colour (the element's), or a shared colormap.
public nonisolated enum MapColoring: Equatable, Hashable, Sendable, Codable {
    case color(RegionColor)
    case colormap(ColormapKind)

    private enum CodingKeys: String, CodingKey { case color, colormap }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let color = try c.decodeIfPresent(RegionColor.self, forKey: .color) { self = .color(color) }
        else { self = .colormap(try c.decode(ColormapKind.self, forKey: .colormap)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .color(let color): try c.encode(color, forKey: .color)
        case .colormap(let kind): try c.encode(kind, forKey: .colormap)
        }
    }

    /// The colour a colorbar and the mix use for the full-scale end.
    public var endColor: RegionColor {
        switch self {
        case .color(let c):
            return c
        case .colormap(let kind):
            let (r, g, b) = Colormaps.sampleRGB(Colormaps.lutRGBA(kind), 1)
            return RegionColor(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
        }
    }
}

/// A map's contrast and gamma, as fractions of its own scale: values below `low` are the bottom colour, above `high` the top, and `gamma` bends what is between (above 1
/// brightens the middle). The default leaves the map as it is.
public nonisolated struct MapAdjustment: Equatable, Hashable, Sendable, Codable {
    public var low = 0.0
    public var high = 1.0
    public var gamma = 1.0

    public init(low: Double = 0, high: Double = 1, gamma: Double = 1) { self.low = low; self.high = high; self.gamma = gamma }

    public var isDefault: Bool { self == MapAdjustment() }

    /// The fraction `f` (0...1 of the map's scale) after the window and the gamma.
    public func apply(_ f: Double) -> Double {
        let span = max(high - low, 1e-6)
        let windowed = min(max((f - low) / span, 0), 1)
        return gamma > 0 && gamma != 1 ? pow(windowed, 1 / gamma) : windowed
    }
}

/// The maps added into the colour mix. By default every map is in; a click on a map makes the choice the person's (`isCustom`), which can take every map out: the mix is then empty and the room shows the
/// reference image in its place.
public nonisolated struct ColorMix: Equatable, Sendable, Codable {
    /// The ids of the maps in the mix when `isCustom`; ignored otherwise (every map is in).
    public var members: [String] = []
    public var isCustom = false

    public init() {}

    private enum CodingKeys: String, CodingKey { case members, isCustom }

    /// Tolerant: a mix saved before `isCustom` existed read its members as the choice when it had any; the `isOn` an older mix
    /// saved is ignored (the mix is always shown).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        members = try c.decodeIfPresent([String].self, forKey: .members) ?? []
        isCustom = try c.decodeIfPresent(Bool.self, forKey: .isCustom) ?? !members.isEmpty
    }

    /// Whether `id` is in the mix of the maps `all`.
    public func contains(_ id: String, among all: [String]) -> Bool { isCustom ? members.contains(id) : all.contains(id) }

    /// The maps of `all` that are in the mix, in `all`'s order.
    public func selection(among all: [String]) -> [String] { all.filter { contains($0, among: all) } }

    /// A click on a map: in the mix or out. The first click names the others (they were all in) before it takes one out; once every map is in again the choice goes back to the default.
    public mutating func toggle(_ id: String, among all: [String]) {
        var chosen = selection(among: all)
        if let i = chosen.firstIndex(of: id) { chosen.remove(at: i) } else { chosen.append(id) }
        let ordered = all.filter { chosen.contains($0) }
        if ordered.count == all.count { members = []; isCustom = false } else { members = ordered; isCustom = true }
    }
}

/// A document's map appearance: the colouring the person chose per map (by the map's id; a map with none keeps its default) and the colour mix. Codable for the
/// session; remembered per document by the room.
public nonisolated struct MapAppearance: Equatable, Sendable, Codable {
    public var colorings: [String: MapColoring] = [:]
    public var adjustments: [String: MapAdjustment] = [:]
    public var mix = ColorMix()

    public init() {}

    private enum CodingKeys: String, CodingKey { case colorings, adjustments, mix }

    /// A saved colouring, or none where it names a colour map this version does not have: that map goes back to the room's colour.
    private struct SavedColoring: Decodable {
        let known: MapColoring?

        init(from decoder: Decoder) throws { known = try? MapColoring(from: decoder) }
    }

    /// Tolerant: an appearance saved before adjustments existed has no `adjustments` key, and one saved by a later version can name a colour
    /// map that is new there, which must not cost the rest of the file.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        colorings = try c.decodeIfPresent([String: SavedColoring].self, forKey: .colorings)?.compactMapValues(\.known) ?? [:]
        adjustments = try c.decodeIfPresent([String: MapAdjustment].self, forKey: .adjustments) ?? [:]
        mix = try c.decodeIfPresent(ColorMix.self, forKey: .mix) ?? ColorMix()
    }

    public func adjustment(for id: String) -> MapAdjustment { adjustments[id] ?? MapAdjustment() }

    /// Sets a map's contrast and gamma; the default is not kept.
    public mutating func setAdjustment(_ adjustment: MapAdjustment, for id: String) { adjustments[id] = adjustment.isDefault ? nil : adjustment }

    public func coloring(for id: String, default fallback: MapColoring) -> MapColoring { colorings[id] ?? fallback }

    /// Sets a map's colouring, or with nil returns it to its default.
    public mutating func set(_ coloring: MapColoring?, for id: String) { colorings[id] = coloring }

    public mutating func reset() { colorings = [:]; adjustments = [:]; mix = ColorMix() }
}

/// A map the controls list: its id, its words and the colouring it has until the person changes it.
public struct MapColorItem: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var defaultColoring: MapColoring

    public init(id: String, title: String, defaultColoring: MapColoring) {
        self.id = id; self.title = title; self.defaultColoring = defaultColoring
    }
}

/// Pixels of a map, pure.
public nonisolated enum MapRaster {
    /// Row-major RGBA, opaque. A value maps to `f = v / upper` clamped to 0...1 (`upper` nil: the largest finite value; a map with no positive pixel is black): black to
    /// the colour at f for `.color`, the colormap at f for `.colormap`. With `width` a NaN pixel (a value the kit could not make) is hatched in grey stripes, not drawn as zero.
    public static func rgba(values: [Double], coloring: MapColoring, upper: Double? = nil, width: Int? = nil, adjustment: MapAdjustment = MapAdjustment()) -> [UInt8] {
        let top = upper ?? values.reduce(0.0) { max($0, $1.isFinite ? $1 : 0) }
        let lut: [UInt8]? = if case .colormap(let kind) = coloring { Colormaps.lutRGBA(kind) } else { nil }
        let base: RegionColor? = if case .color(let c) = coloring { c } else { nil }
        let fractions = fractions(values, top: top, adjustment: adjustment)
        var out = [UInt8](repeating: 255, count: values.count * 4)
        for (i, v) in values.enumerated() {
            if let width, width > 0, v.isNaN {
                let g: UInt8 = ((i % width) + (i / width)) % 6 < 3 ? 120 : 40
                out[4 * i] = g; out[4 * i + 1] = g; out[4 * i + 2] = g
                continue
            }
            let f = fractions[i]
            if let base {
                out[4 * i] = byte(base.red * f); out[4 * i + 1] = byte(base.green * f); out[4 * i + 2] = byte(base.blue * f)
            } else if let lut {
                let (r, g, b) = Colormaps.sampleRGB(lut, f)
                out[4 * i] = r; out[4 * i + 1] = g; out[4 * i + 2] = b
            }
        }
        return out
    }

    /// One map of a colour mix: its values, the colour it adds and the value that is full scale (nil: its largest).
    public struct MixLayer: Sendable {
        public var values: [Double]
        public var color: RegionColor
        public var upper: Double?
        public var adjustment: MapAdjustment
        public init(values: [Double], color: RegionColor, upper: Double? = nil, adjustment: MapAdjustment = MapAdjustment()) {
            self.values = values; self.color = color; self.upper = upper; self.adjustment = adjustment
        }
    }

    /// The layers added into one picture: each map's fraction of its own full scale times its colour, summed per channel and clamped (the Velox colour mix). All layers
    /// are `count` pixels; NaN counts as 0.
    public static func mix(_ layers: [MixLayer], count: Int) -> [UInt8] {
        var sum = [Double](repeating: 0, count: count * 3)
        for layer in layers where layer.values.count == count {
            let top = layer.upper ?? layer.values.reduce(0.0) { max($0, $1.isFinite ? $1 : 0) }
            guard top > 0 else { continue }
            let fractions = fractions(layer.values, top: top, adjustment: layer.adjustment)
            for (i, f) in fractions.enumerated() {
                sum[3 * i] += layer.color.red * f; sum[3 * i + 1] += layer.color.green * f; sum[3 * i + 2] += layer.color.blue * f
            }
        }
        var out = [UInt8](repeating: 255, count: count * 4)
        for i in 0..<count { out[4 * i] = byte(sum[3 * i]); out[4 * i + 1] = byte(sum[3 * i + 1]); out[4 * i + 2] = byte(sum[3 * i + 2]) }
        return out
    }

    /// Each value's display fraction, `adjustment.apply(v / top clamped to 0...1)`, for the whole map in a few Accelerate passes (D16,
    /// MacEMUI#129): the window is vDSP, the gamma one vForce `pow` over the map instead of a `pow` per pixel on every contrast or gamma
    /// drag tick. A value that is not finite, or every value when `top` is not positive, is 0 (not windowed), as the per-pixel form was.
    static func fractions(_ values: [Double], top: Double, adjustment: MapAdjustment) -> [Double] {
        let n = values.count
        guard n > 0, top > 0 else { return [Double](repeating: 0, count: n) }
        var f = vDSP.divide(values, top)
        f = vDSP.clip(f, to: 0...1)
        let span = max(adjustment.high - adjustment.low, 1e-6)
        f = vDSP.divide(vDSP.add(-adjustment.low, f), span)
        f = vDSP.clip(f, to: 0...1)
        if adjustment.gamma > 0, adjustment.gamma != 1 {
            let exponents = [Double](repeating: 1 / adjustment.gamma, count: n)
            f = vForce.pow(bases: f, exponents: exponents)
        }
        for i in 0..<n where !values[i].isFinite { f[i] = 0 }
        return f
    }

    private static func byte(_ unit: Double) -> UInt8 { UInt8((min(max(unit, 0), 1) * 255).rounded()) }
}
