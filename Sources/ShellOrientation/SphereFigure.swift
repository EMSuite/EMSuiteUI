//
//  SphereFigure.swift
//  Role: the one view under every orientation figure: a region of the sphere with its picture, contours, points and corner names, and
//        a probe to read it with. A tap or click sets the probe, a drag on its ring moves it, the arrow keys step it; a pointer reads
//        without setting it. Where the caller links the figure to a map, a circle of so many degrees stands round the probe, widened by
//        its handle, and the poles of a map point are marked. Names keep the size of the text setting and never lie on the figure (`FigureFit`).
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
    /// The radius in degrees of the circle round the probe; nil for a probe that only reads.
    var radius: Binding<Double>?
    /// That circle, as it shows.
    var circle = OrientationFigure.Ring()
    /// Places marked from outside: the poles of a map point.
    var marks: [SIMD2<Double>] = []

    var body: some View {
        SphereLayout(region: region) {
            SpherePicture(region: region, drawing: drawing)
                .overlay { SphereMarks(region: region, circle: circle.own + circle.copies, marks: marks) }
                .overlay { SphereProbe(region: region, probe: $probe, pointer: $pointer, radius: radius, circle: circle) }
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

    static let clipMargin: CGFloat = 24
    private static let usualWidth: CGFloat = 260
    private static let widest: CGFloat = 4000

    private func placement(width: CGFloat, height: CGFloat?, _ subviews: Subviews) -> FigurePlacement {
        FigurePlacement(region, names: subviews.dropFirst().dropLast().map { $0.sizeThatFits(.unspecified) }, list: subviews.last?.sizeThatFits(.unspecified) ?? .zero,
                        width: width, height: height.map { min($0, Self.widest) })
    }

    /// As wide as offered and as high as the figure then is.
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = min(proposal.width ?? Self.usualWidth, Self.widest)
        return CGSize(width: width, height: placement(width: width, height: proposal.height, subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let picture = subviews.first, let list = subviews.last else { return }
        let margin = FigurePlacement.margin
        let placed = placement(width: bounds.width, height: proposal.height, subviews), fit = placed.fit, up = fit.used.minY
        // `fit` starts at the inside of the margin; the picture's own frame includes it.
        picture.place(at: CGPoint(x: bounds.minX + fit.picture.minX, y: bounds.minY + fit.picture.minY - up),
                      proposal: ProposedViewSize(width: fit.picture.width + 2 * margin, height: fit.picture.height + 2 * margin))
        let away = CGPoint(x: bounds.maxX + 10_000, y: bounds.minY)
        for (n, name) in subviews.dropFirst().dropLast().enumerated() {
            let frame = placed.listsNames ? CGRect(origin: away, size: .zero) : fit.labels[n].offsetBy(dx: bounds.minX + margin, dy: bounds.minY + margin - up)
            name.place(at: frame.origin, proposal: .unspecified)
        }
        list.place(at: placed.listsNames ? CGPoint(x: bounds.minX + margin, y: bounds.minY + fit.used.height + 2 * margin + FigurePlacement.listGap) : away,
                   proposal: .unspecified)
    }
}

/// From the stereographic plane to a view whose bounds are the region's box and `FigurePlacement.margin` round it.
struct SphereFrame {
    let region: SphereRegion
    let size: CGSize

    private var width: CGFloat { max(size.width - 2 * FigurePlacement.margin, 1) }
    private var height: CGFloat { max(size.height - 2 * FigurePlacement.margin, 1) }

    var box: CGRect { CGRect(x: FigurePlacement.margin, y: FigurePlacement.margin, width: width, height: height) }

    func point(_ place: SIMD2<Double>) -> CGPoint {
        let across = (place.x - region.x.lowerBound) / region.width, down = (region.y.upperBound - place.y) / region.height
        return CGPoint(x: box.minX + CGFloat(across) * width, y: box.minY + CGFloat(down) * height)
    }

    func place(_ point: CGPoint) -> SIMD2<Double> {
        let across = Double((point.x - box.minX) / width), down = Double((point.y - box.minY) / height)
        return SIMD2(region.x.lowerBound + across * region.width, region.y.upperBound - down * region.height)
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
struct SpherePicture: View {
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

// MARK: - Marks

struct SphereMarks: View {
    let region: SphereRegion
    let circle: [[SIMD2<Double>]]
    let marks: [SIMD2<Double>]
    var markRadius: CGFloat = 5

    var body: some View {
        // A canvas cuts at its bounds, and a mark on the outline reaches past the picture's.
        let past = markRadius + 3
        return Canvas { context, size in
            let frame = SphereFrame(region: region, size: CGSize(width: size.width - 2 * past, height: size.height - 2 * past))
            context.translateBy(x: past, y: past)
            context.drawSpots(.found, at: marks.map(frame.point), radius: markRadius)
            for line in circle { context.strokeOnPicture(frame.path(line), with: .yellow, width: PictureLook.selectedMarkWidth) }
        }
        .padding(-past)
        .pictureMarks()
        .allowsHitTesting(false)
    }
}

// MARK: - Probe

private struct SphereProbe: View {
    let region: SphereRegion
    @Binding var probe: SIMD2<Double>?
    @Binding var pointer: SIMD2<Double>?
    let radius: Binding<Double>?
    let circle: OrientationFigure.Ring

    /// Where the drag on the handle began, and the radius then.
    @State private var held: (start: CGPoint, radius: Double)?

    private static let space = "ShellOrientation.sphere"
    private static let ring: CGFloat = 14
    /// The middle of a circle is a dot, so a small circle round it stays in sight.
    private static let dot: CGFloat = 5
    /// How far a finger may miss the edge and still mean it.
    private static let reach: CGFloat = 22

    var body: some View {
        GeometryReader { geometry in
            let frame = SphereFrame(region: region, size: geometry.size)
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { tap in probe = inside(tap.location, frame) })
                    .onContinuousHover { phase in hover(phase, frame) }
                if let probe {
                    let handle = radius == nil ? nil : handle(of: probe, frame)
                    middle(frame, isShown: handle?.hidesMiddle != true).position(frame.point(probe))
                    if let radius, let handle {
                        leader(handle)
                        grip(radius, handle, frame).position(handle.place)
                    }
                }
            }
            .coordinateSpace(.named(Self.space))
        }
    }

    // MARK: The probe

    private func middle(_ frame: SphereFrame, isShown: Bool) -> some View {
        let size = radius == nil ? Self.ring : Self.dot
        return Circle()
            .strokedOnPicture(.yellow, width: PictureLook.selectedMarkWidth)
            .frame(width: size, height: size)
            .opacity(isShown ? 1 : 0)
            .frame(width: 44, height: 44)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.space)).onChanged { drag in move(drag.location, frame) })
            .simultaneousGesture(tapThrough(frame))
            .pictureMarks()
    }

    /// The ring lies over the ground, so a tap beside the mark but on its target counts too.
    private func tapThrough(_ frame: SphereFrame) -> some Gesture {
        SpatialTapGesture(coordinateSpace: .named(Self.space)).onEnded { tap in probe = inside(tap.location, frame) }
    }

    private func move(_ location: CGPoint, _ frame: SphereFrame) {
        probe = region.nearestPlace(to: frame.place(location))
    }

    private func hover(_ phase: HoverPhase, _ frame: SphereFrame) {
        switch phase {
        case .active(let location):
            let place = frame.place(location)
            pointer = region.direction(at: place) == nil ? nil : place
        case .ended: pointer = nil
        }
    }

    // MARK: Its circle

    private func handle(of probe: SIMD2<Double>, _ frame: SphereFrame) -> RingHandle? {
        circle.handle.map { RingHandle(probe: frame.point(probe), handle: frame.point($0), isOnRing: circle.isHandleOnRing) }
    }

    /// The line to a handle that does not stand on the circle: where that is too small to be told from its middle, or does not show.
    private func leader(_ handle: RingHandle) -> some View {
        Path { path in
            path.move(to: handle.from)
            path.addLine(to: handle.place)
        }
        .strokedOnPicture(.yellow)
        .pictureMarks()
        .allowsHitTesting(false)
    }

    /// The handle that widens the circle.
    private func grip(_ radius: Binding<Double>, _ handle: RingHandle, _ frame: SphereFrame) -> some View {
        let drag = DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.space))
            .onChanged { drag in widen(radius, from: drag.startLocation, to: drag.location, frame) }
            .onEnded { _ in held = nil }
        // One touch does one thing: a short drag is no tap, and a tap on the handle itself does not take the probe there.
        let tap = SpatialTapGesture(coordinateSpace: .named(Self.space)).onEnded { tap in
            if hypot(tap.location.x - handle.place.x, tap.location.y - handle.place.y) > 12 { probe = inside(tap.location, frame) }
        }
        return Circle()
            .fill(.yellow)
            .frame(width: 10, height: 10)
            .overlay { Circle().stroke(Color.black.opacity(PictureLook.edgeOpacity), lineWidth: PictureLook.edge) }
            .frame(width: 44, height: 44)
            .contentShape(Circle())
            .gesture(drag.exclusively(before: tap))
            .pictureMarks()
    }

    private func widen(_ radius: Binding<Double>, from start: CGPoint, to location: CGPoint, _ frame: SphereFrame) {
        guard let probe else { return }
        // A drag the system took away ends without a word, so a new start is a new grip.
        let before: Double = if let held, held.start == start { held.radius } else { radius.wrappedValue }
        held = (start, before)
        let wider: Double = region.angle(from: probe, to: frame.place(location)) - region.angle(from: probe, to: frame.place(start))
        radius.wrappedValue = OrientationFigure.ringRadius((before + wider).rounded())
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
    /// The radius of the circle round the probe, where it has one: + and - step it.
    var radius: Binding<Double>?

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
            .onKeyPress(characters: CharacterSet(charactersIn: "+=-")) { press in
                guard let radius, probe != nil else { return .ignored }
                radius.wrappedValue = OrientationFigure.ringRadius(radius.wrappedValue + (press.characters == "-" ? -1 : 1))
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
            .accessibilityActions {
                if let radius, probe != nil {
                    Button("Widen the circle") { radius.wrappedValue = OrientationFigure.ringRadius(radius.wrappedValue + 5) }
                    Button("Narrow the circle") { radius.wrappedValue = OrientationFigure.ringRadius(radius.wrappedValue - 5) }
                }
            }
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
