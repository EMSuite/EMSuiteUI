//
//  SmallOrientationKey.swift
//  Role: the colour key where a room has only a strip or a narrow column for it: as large as its height allows, small names round the
//        colours and a dot at the picked point's direction. It takes no touch; `OrientationKeyView` is the one to read colours with.
//

import CoreGraphics
import ShellMetal
import SwiftUI

public struct SmallOrientationKey: View {
    private let key: OrientationKey
    private let height: CGFloat
    private let maxWidth: CGFloat
    private let selected: SIMD3<Double>?

    /// The picture and the key it is of, so new corners never stand round old colours.
    @State private var drawn: (id: String, image: CGImage)?

    /// - Parameters:
    ///   - height: The height with the names; the key is as wide as it then is. The names follow the reader's text size, so a room gives more
    ///     height with larger text (`@ScaledMetric`); where they find no place they are left out, and VoiceOver still reads them.
    ///   - maxWidth: The width it may take at most, with the names; a wide key gets lower.
    ///   - selected: The crystal direction of the point selected on the map, in the map's crystal frame.
    public init(_ key: OrientationKey, height: CGFloat, maxWidth: CGFloat = .infinity, selected: SIMD3<Double>? = nil) {
        self.key = key
        self.height = height
        self.maxWidth = maxWidth
        self.selected = selected
        _drawn = State(initialValue: KeyPictures.kept(key).map { (key.id, $0) })
    }

    init(_ key: OrientationKey, height: CGFloat, selected: SIMD3<Double>?, image: CGImage?) {
        self.init(key, height: height, selected: selected)
        _drawn = State(initialValue: image.map { (key.id, $0) })
    }

    public var body: some View {
        // The name in the middle of a full circle would hide the colours; its cross stays.
        var named = key.region
        named.corners.removeAll { $0.placement == .inside }
        return SmallKeyLayout(region: named, room: CGSize(width: min(maxWidth, 4000), height: height)) {
            SpherePicture(region: key.region, drawing: drawing)
                .overlay { SphereMarks(region: key.region, circle: [], marks: selected.flatMap(key.place(of:)).map { [$0] } ?? [], markRadius: 3.5) }
            ForEach(named.corners.indices, id: \.self) { n in
                Text(named.corners[n].text).font(.caption2.monospacedDigit()).lineLimit(1).fixedSize()
            }
        }
        // Names that find no room are laid out outside.
        .padding(SphereLayout.clipMargin)
        .clipped()
        .padding(-SphereLayout.clipMargin)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Colour key, crystal symmetry \(key.spokenLaueSymbol)")
        .accessibilityValue(key.spoken(selected: selected))
        .task(id: key.id) {
            guard drawn?.id != key.id, let image = await KeyPictures.image(key), !Task.isCancelled else { return }
            drawn = (key.id, image)
        }
    }

    private var drawing: SphereDrawing {
        var drawing = SphereDrawing()
        if let drawn, drawn.id == key.id { drawing.image = drawn.image }
        return drawing
    }
}

/// The picture and the names round it, as large as they fit into `room`, and no room round them.
struct SmallKeyLayout: Layout {
    let region: SphereRegion
    let room: CGSize

    static let gap: CGFloat = 2

    /// The fit, made again when the key, the room or a name changes: a room asks for the size many times.
    func makeCache(subviews: Subviews) -> FigureFit {
        let margin = 2 * FigurePlacement.margin
        return FigureFit(region, sizes: subviews.dropFirst().map { $0.sizeThatFits(.unspecified) },
                         in: CGSize(width: max(room.width - margin, 0), height: max(room.height - margin, 0)), gap: Self.gap)
    }

    /// Never more than the room, not by a rounding either: a strip that holds exactly that height would not take the key.
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout FigureFit) -> CGSize {
        let used = cache.used, margin = 2 * FigurePlacement.margin
        return CGSize(width: min(used.width + margin, room.width), height: min(used.height + margin, room.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout FigureFit) {
        guard let picture = subviews.first else { return }
        let margin = FigurePlacement.margin, fit = cache
        let start = CGPoint(x: bounds.minX - fit.used.minX, y: bounds.minY - fit.used.minY)
        picture.place(at: CGPoint(x: start.x + fit.picture.minX, y: start.y + fit.picture.minY),
                      proposal: ProposedViewSize(width: fit.picture.width + 2 * margin, height: fit.picture.height + 2 * margin))
        for (n, name) in subviews.dropFirst().enumerated() {
            let place = fit.showsNames ? CGPoint(x: start.x + margin + fit.labels[n].minX, y: start.y + margin + fit.labels[n].minY)
                : CGPoint(x: bounds.maxX + 10_000, y: bounds.minY)
            name.place(at: place, proposal: .unspecified)
        }
    }
}

/// The keys' pictures, made once: a key depends on the crystal class alone, and a room draws the same one again with every change of its window.
@MainActor enum KeyPictures {
    private static var images: [String: CGImage] = [:]

    static func kept(_ key: OrientationKey) -> CGImage? { images[key.id] }

    static func image(_ key: OrientationKey) async -> CGImage? {
        if let image = images[key.id] { return image }
        let image = SphereDrawing.image(await raster(key))
        images[key.id] = image
        return image
    }

    @concurrent private nonisolated static func raster(_ key: OrientationKey) async -> SphereRaster { key.raster(side: 640) }
}
