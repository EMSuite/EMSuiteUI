//
//  SphereFigure.swift
//  Role: the one view under every orientation figure: a region of the sphere with its picture, contours, points and corner names, and
//        a probe to read it with. A tap or click sets the probe, a drag on its ring moves it, the arrow keys step it; a pointer reads
//        without setting it. Names keep the size of the text setting and never lie on the figure (`FigureFit`).
//

import CoreGraphics
import Foundation
import ShellControls
import SwiftUI

/// What a figure shows, worked out off the main actor and drawn from there.
struct SphereDrawing {
    var image: CGImage?
    var lines: [OrientationFigure.ContourLine]
    var points: [SIMD2<Double>]

    init(raster: SphereRaster? = nil, lines: [OrientationFigure.ContourLine] = [], points: [SIMD2<Double>] = []) {
        image = raster.flatMap { SphereDrawing.image($0) }
        self.lines = lines
        self.points = points
    }

    /// The raster as an image (sRGB, opaque).
    nonisolated static func image(_ raster: SphereRaster) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(raster.rgba) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: raster.width, height: raster.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: raster.width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }
}

struct SphereFigure: View {
    let region: SphereRegion
    let drawing: SphereDrawing
    /// The probed place, always inside the region.
    @Binding var probe: SIMD2<Double>?
    /// The place under the pointer, nil without one.
    @Binding var pointer: SIMD2<Double>?
    /// The colour at each corner, for a key; empty where colours do not name directions.
    var cornerColours: [Color] = []

    var body: some View {
        SphereLayout(region: region) {
            SpherePicture(region: region, drawing: drawing)
                .overlay { SphereProbe(region: region, probe: $probe, pointer: $pointer) }
            ForEach(region.corners.indices, id: \.self) { n in
                CornerName(corner: region.corners[n])
            }
            CornerList(corners: region.corners, colours: cornerColours)
        }
        // Names that find no room are laid out outside; the clip is wider than the figure so a ring on its edge stays whole.
        .padding(SphereLayout.clipMargin)
        .clipped()
        .padding(-SphereLayout.clipMargin)
    }
}

private struct CornerName: View {
    let corner: SphereRegion.Corner

    var body: some View {
        switch corner.placement {
        case .outside: Text(corner.text).font(.callout).lineLimit(1).fixedSize()
        case .inside: Text(corner.text).lineLimit(1).fixedSize().pictureLabelPlate()
        }
    }
}

/// The names under the figure, each with its colour, where there is no room for them at the corners.
private struct CornerList: View {
    let corners: [SphereRegion.Corner]
    let colours: [Color]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(corners.indices, id: \.self) { n in
                HStack(spacing: 6) {
                    if n < colours.count { KeySwatch(colour: colours[n]) }
                    Text(corners[n].text).font(.callout).lineLimit(1)
                }
            }
        }
        .fixedSize()
    }
}

struct KeySwatch: View {
    let colour: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(colour)
            .strokeBorder(.primary.opacity(0.35), lineWidth: 0.5)
            .frame(width: 14, height: 14)
    }
}

// MARK: - Layout

/// The picture first, then a name for each corner of the region, last the list of names that stands under the picture instead of them in a
/// room too small for both.
struct SphereLayout: Layout {
    let region: SphereRegion

    /// Room round the picture for the half of the outline's stroke that lies outside it.
    static let margin: CGFloat = 2
    static let clipMargin: CGFloat = 24
    private static let usualWidth: CGFloat = 260
    private static let widest: CGFloat = 4000

    private struct Placement {
        var fit: FigureFit
        /// The list's size where it is shown.
        var list: CGSize?
        var height: CGFloat
    }

    private func placement(in room: CGSize, isHighAsNeeded: Bool, _ subviews: Subviews) -> Placement {
        let sizes = subviews.dropFirst().dropLast().map { $0.sizeThatFits(.unspecified) }
        func fit(_ height: CGFloat) -> FigureFit {
            FigureFit(region, sizes: sizes, in: CGSize(width: max(room.width - 2 * Self.margin, 0), height: max(height - 2 * Self.margin, 0)))
        }
        // Never higher than wide, so the names are in or out for the same width whether the height is asked for or already given.
        let named = fit(min(room.height, room.width))
        guard !named.showsNames, let list = subviews.last?.sizeThatFits(.unspecified) else {
            return Placement(fit: named, list: nil, height: named.used.height + 2 * Self.margin)
        }
        // Less height does not bring the names back: they are given up for want of width or height, and both only shrink.
        let bare = isHighAsNeeded ? named : fit(max(room.height - list.height - Self.listGap, room.height / 2))
        return Placement(fit: bare, list: list, height: bare.used.height + 2 * Self.margin + Self.listGap + list.height)
    }

    private static let listGap: CGFloat = 8

    /// As wide as offered and as high as the figure then is.
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = min(proposal.width ?? Self.usualWidth, Self.widest)
        // A figure is about as high as wide; the list, where it shows, comes on top of that.
        let height = min(proposal.height ?? width, Self.widest)
        return CGSize(width: width, height: placement(in: CGSize(width: width, height: height), isHighAsNeeded: proposal.height == nil, subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let picture = subviews.first, let list = subviews.last else { return }
        // Worked out for the room `sizeThatFits` was asked about, so both agree; the figure then starts at the top.
        let room = CGSize(width: bounds.width, height: min(proposal.height ?? bounds.width, Self.widest))
        let placed = placement(in: room, isHighAsNeeded: proposal.height == nil, subviews), fit = placed.fit, up = fit.used.minY
        // `fit` starts at the inside of the margin; the picture's own frame includes it.
        picture.place(at: CGPoint(x: bounds.minX + fit.picture.minX, y: bounds.minY + fit.picture.minY - up),
                      proposal: ProposedViewSize(width: fit.picture.width + 2 * Self.margin, height: fit.picture.height + 2 * Self.margin))
        let away = CGPoint(x: bounds.maxX + 10_000, y: bounds.minY)
        for (n, name) in subviews.dropFirst().dropLast().enumerated() {
            let frame = fit.showsNames ? fit.labels[n].offsetBy(dx: bounds.minX + Self.margin, dy: bounds.minY + Self.margin - up) : CGRect(origin: away, size: .zero)
            name.place(at: frame.origin, proposal: .unspecified)
        }
        list.place(at: placed.list == nil ? away : CGPoint(x: bounds.minX + Self.margin, y: bounds.minY + fit.used.height + 2 * Self.margin + Self.listGap),
                   proposal: .unspecified)
    }
}

/// From the stereographic plane to a view whose bounds are the region's box and `SphereLayout.margin` round it.
struct SphereFrame {
    let region: SphereRegion
    let size: CGSize

    private var width: CGFloat { max(size.width - 2 * SphereLayout.margin, 1) }
    private var height: CGFloat { max(size.height - 2 * SphereLayout.margin, 1) }

    var box: CGRect { CGRect(x: SphereLayout.margin, y: SphereLayout.margin, width: width, height: height) }

    func point(_ place: SIMD2<Double>) -> CGPoint {
        CGPoint(x: box.minX + (place.x - region.x.lowerBound) / region.width * width, y: box.minY + (region.y.upperBound - place.y) / region.height * height)
    }

    func place(_ point: CGPoint) -> SIMD2<Double> {
        SIMD2(region.x.lowerBound + Double((point.x - box.minX) / width) * region.width,
              region.y.upperBound - Double((point.y - box.minY) / height) * region.height)
    }

    func path(_ line: [SIMD2<Double>], closed: Bool = false) -> Path {
        var path = Path()
        path.addLines(line.map(point))
        if closed { path.closeSubpath() }
        return path
    }
}

// MARK: - Picture

/// The figure without its probe, so a moving probe does not draw it again.
private struct SpherePicture: View {
    let region: SphereRegion
    let drawing: SphereDrawing

    var body: some View {
        Canvas { context, size in
            let frame = SphereFrame(region: region, size: size), outline = frame.path(region.outline, closed: true)
            var inside = context
            inside.clip(to: outline)
            if let image = drawing.image {
                inside.draw(Image(decorative: image, scale: 1).interpolation(.high), in: frame.box)
            } else {
                inside.fill(outline, with: .color(.primary.opacity(0.05)))
                for line in region.grid(tilt: 30, azimuth: 45) { inside.stroke(frame.path(line), with: .color(.primary.opacity(0.14)), lineWidth: 0.75) }
            }
            for line in drawing.lines {
                inside.stroke(frame.path(line.path), with: .color((line.isDark ? Color.black : .white).opacity(line.isRandom ? 0.9 : 0.6)),
                              style: StrokeStyle(lineWidth: line.isRandom ? 1.25 : 0.75, lineJoin: .round))
            }
            if !drawing.points.isEmpty {
                // Smaller and fainter the more there are, so where they crowd is darkest.
                let few = drawing.points.count < 1500, radius: CGFloat = few ? 1.75 : 1
                var dots = Path()
                for place in drawing.points {
                    let centre = frame.point(place)
                    dots.addEllipse(in: CGRect(x: centre.x - radius, y: centre.y - radius, width: 2 * radius, height: 2 * radius))
                }
                context.fill(dots, with: .color(.blue.opacity(few ? 0.75 : 0.5)))
            }
            context.stroke(outline, with: .color(.primary.opacity(0.75)), style: StrokeStyle(lineWidth: 1, lineJoin: .round))
            for corner in region.corners where corner.placement == .inside {
                let centre = frame.point(corner.place)
                var cross = Path()
                cross.move(to: CGPoint(x: centre.x - 4, y: centre.y))
                cross.addLine(to: CGPoint(x: centre.x + 4, y: centre.y))
                cross.move(to: CGPoint(x: centre.x, y: centre.y - 4))
                cross.addLine(to: CGPoint(x: centre.x, y: centre.y + 4))
                context.strokeOnPicture(cross, with: .white, width: 1)
            }
        }
    }
}

// MARK: - Probe

private struct SphereProbe: View {
    let region: SphereRegion
    @Binding var probe: SIMD2<Double>?
    @Binding var pointer: SIMD2<Double>?

    private static let space = "ShellOrientation.sphere"
    private static let ring: CGFloat = 14
    /// How far a finger may miss the edge and still mean it.
    private static let reach: CGFloat = 22

    var body: some View {
        GeometryReader { geometry in
            let frame = SphereFrame(region: region, size: geometry.size)
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { tap in probe = inside(tap.location, frame) })
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            let place = frame.place(location)
                            pointer = region.direction(at: place) == nil ? nil : place
                        case .ended: pointer = nil
                        }
                    }
                if let probe {
                    Circle()
                        .strokedOnPicture(.yellow, width: PictureLook.selectedMarkWidth)
                        .frame(width: Self.ring, height: Self.ring)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.space)).onChanged { drag in
                            self.probe = region.nearestPlace(to: frame.place(drag.location))
                        })
                        // The ring lies over the ground, so a tap beside the mark but on the ring counts too.
                        .simultaneousGesture(SpatialTapGesture(coordinateSpace: .named(Self.space)).onEnded { tap in
                            self.probe = inside(tap.location, frame)
                        })
                        .position(frame.point(probe))
                        .pictureMarks()
                }
            }
            .coordinateSpace(.named(Self.space))
        }
    }

    /// The touched place, or the edge's where the finger just missed it; nil further out, which takes the probe away.
    private func inside(_ location: CGPoint, _ frame: SphereFrame) -> SIMD2<Double>? {
        let place = frame.place(location)
        if region.direction(at: place) != nil { return place }
        let nearest = region.nearestPlace(to: place), there = frame.point(nearest)
        return hypot(there.x - location.x, there.y - location.y) <= Self.reach ? nearest : nil
    }
}

/// The ways to the probe without a finger on the figure: arrow keys step it, Escape takes it away, and VoiceOver has an action for each
/// step. Applied to the one accessibility element of a figure.
struct SphereSteps: ViewModifier {
    let region: SphereRegion
    @Binding var probe: SIMD2<Double>?
    /// Whether there is a probe of the person's own to take away; Escape goes on to a sheet around the figure otherwise.
    let canClear: Bool

    func body(content: Content) -> some View {
        content
            .focusable()
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                let far = press.modifiers.contains(.shift)
                switch press.key {
                case .leftArrow: step(SIMD2(-1, 0), far: far)
                case .rightArrow: step(SIMD2(1, 0), far: far)
                case .upArrow: step(SIMD2(0, 1), far: far)
                default: step(SIMD2(0, -1), far: far)
                }
                return .handled
            }
            .onKeyPress(.escape) {
                guard canClear else { return .ignored }
                probe = nil
                return .handled
            }
            .accessibilityAction(named: "Move the probe right") { step(SIMD2(1, 0), far: true) }
            .accessibilityAction(named: "Move the probe left") { step(SIMD2(-1, 0), far: true) }
            .accessibilityAction(named: "Move the probe up") { step(SIMD2(0, 1), far: true) }
            .accessibilityAction(named: "Move the probe down") { step(SIMD2(0, -1), far: true) }
            .accessibilityAction(named: "Clear the probe") { probe = nil }
    }

    /// The first step only shows the probe, in the middle.
    private func step(_ way: SIMD2<Double>, far: Bool) {
        guard let probe else {
            probe = SphereRegion.place(of: region.middle)
            return
        }
        self.probe = region.nearestPlace(to: probe + way * max(region.width, region.height) / (far ? 20 : 100))
    }
}
