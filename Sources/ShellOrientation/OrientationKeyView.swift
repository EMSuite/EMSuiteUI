//
//  OrientationKeyView.swift
//  Role: the colour key of an orientation map. It stands on the ground beside or above the map, never on it. A tap reads a colour's
//        crystal direction; the app passes the direction of the selected point, and the ring shows where it lies.
//

import Foundation
import ShellMetal
import SwiftUI

public struct OrientationKeyView: View {
    private let key: OrientationKey
    private let title: String?
    private let selected: SIMD3<Double>?

    @State private var drawing: SphereDrawing
    /// The key the drawing is of: after a change of phase the old colours are not shown in the new outline.
    @State private var drawn: String
    @State private var touched: SIMD2<Double>?
    @State private var pointer: SIMD2<Double>?

    /// - Parameters:
    ///   - title: What the colours stand for, "Along Z"; nil where the map beside it says so.
    ///   - selected: The crystal direction of the point selected on the map, in the map's crystal frame.
    public init(_ key: OrientationKey, title: String? = nil, selected: SIMD3<Double>? = nil) {
        self.init(key, title: title, selected: selected, drawing: SphereDrawing())
    }

    init(_ key: OrientationKey, title: String?, selected: SIMD3<Double>?, drawing: SphereDrawing) {
        self.key = key
        self.title = title
        self.selected = selected
        _drawing = State(initialValue: drawing)
        _drawn = State(initialValue: key.id)
    }

    public var body: some View {
        // A place touched on another key can lie outside this one's sector.
        let ring = touched.flatMap { key.direction(at: $0) == nil ? nil : $0 } ?? selected.flatMap(key.place(of:)), place = pointer ?? ring
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).font(.headline) }
            SphereFigure(region: key.region, drawing: drawn == key.id ? drawing : SphereDrawing(), probe: Binding { ring } set: { touched = $0 }, pointer: $pointer, cornerColours: cornerColours)
            KeyReading(key: key, direction: place.flatMap(key.direction(at:)))
        }
        // A new point on the map takes the ring back from the finger.
        .onChange(of: selected) { touched = nil }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((title.map { $0 + ", " } ?? "") + "colour key, crystal symmetry \(key.spokenLaueSymbol)")
        .accessibilityValue(spokenReading(ring) ?? key.spokenColours)
        .modifier(SphereSteps(region: key.region, probe: Binding { ring } set: { touched = $0 }, canClear: touched != nil))
        .task(id: key.id) {
            let raster = await OrientationKeyView.raster(key)
            guard !Task.isCancelled else { return }
            drawing = SphereDrawing(raster: raster)
            drawn = key.id
        }
    }

    private var cornerColours: [Color] {
        key.region.corners.map { corner in key.direction(at: corner.place).map { Color(key.colour(of: $0)) } ?? .clear }
    }

    private func spokenReading(_ place: SIMD2<Double>?) -> String? {
        place.flatMap(key.direction(at:)).map { direction in
            [key.indices(near: direction).map { MillerText.spoken($0) }, OrientationKey.word(for: key.colour(of: direction))].compactMap(\.self).joined(separator: " ")
        }
    }

    @concurrent private nonisolated static func raster(_ key: OrientationKey) async -> SphereRaster { key.raster(side: 640) }
}

/// "■ [213]" for a read place, the crystal symmetry otherwise.
private struct KeyReading: View {
    let key: OrientationKey
    let direction: SIMD3<Double>?

    var body: some View {
        HStack(spacing: 6) {
            if let direction {
                KeySwatch(colour: Color(key.colour(of: direction)))
                Text(key.indices(near: direction).map { MillerText.text($0) } ?? key.laueText)
            } else {
                Text("Symmetry \(key.laueText)").foregroundStyle(.secondary)
            }
        }
        .font(.callout.monospacedDigit())
        .lineLimit(2)
        .minimumScaleFactor(0.7)
    }
}

private extension Color {
    /// A colour of the key, sRGB.
    init(_ rgb: SIMD3<Double>) { self.init(.sRGB, red: rgb.x, green: rgb.y, blue: rgb.z) }
}
