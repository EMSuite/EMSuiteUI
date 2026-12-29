//
//  PictureCanvas.swift
//  Role: a picture to measure and draw on by finger, Pencil or pointer: the picture, the marks over it with the handles of the selected
//        one, and a loupe beside a finger, which hides what it points at.
//
//  The app draws the picture for a `CanvasGeometry`, once in the pane and once in the loupe, and says what the marks are called, what
//  stands beside each of them ("6.93 nm") and which buttons the selected one has.
//

import ShellControls
import SwiftUI

public struct PictureCanvas<Picture: View, Actions: View>: View {
    private let model: CanvasModel
    private let fitArea: CGRect?
    private let clearArea: CGRect?
    private let covered: [CGRect]
    private let color: Color
    private let label: (CanvasMark) -> String
    private let value: (CanvasMark) -> String?
    private let picture: (CanvasGeometry) -> Picture
    private let actions: (CanvasMark) -> Actions
    @AppStorage(ScrollWheelMode.key) private var wheel = ScrollWheelMode.default
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var size = CGSize.zero

    /// - Parameters:
    ///   - fit: Where the whole picture stands at 1x and what the zoom is about, in this view's points; nil: the middle of the view.
    ///   - clear: The part of this view nothing lies over: the texts, the buttons and the loupe stay in it; nil: all of it.
    ///   - covered: What lies over that part after all, such as the app's zoom buttons, in this view's points: the texts and the buttons keep off it.
    ///   - label: A mark's name for VoiceOver ("Line, 12.4 nm").
    ///   - value: The short text beside a mark, upright and of one size at every zoom; nil for none. It is asked while the mark is being
    ///     drawn too, when an angle can still have two points.
    ///   - picture: Draws the picture as a geometry says; `canvasPlacement(_:)` does it for a plain image.
    ///   - actions: The buttons beside the selected mark (Copy, Delete), shown while no touch works on it.
    public init(_ model: CanvasModel, fit: CGRect? = nil, clear: CGRect? = nil, covered: [CGRect] = [], color: Color = .yellow, label: @escaping (CanvasMark) -> String, value: @escaping (CanvasMark) -> String? = { _ in nil },
                @ViewBuilder picture: @escaping (CanvasGeometry) -> Picture, @ViewBuilder actions: @escaping (CanvasMark) -> Actions) {
        self.model = model
        self.color = color
        self.fitArea = fit
        self.clearArea = clear
        self.covered = covered
        self.label = label
        self.value = value
        self.picture = picture
        self.actions = actions
    }

    public var body: some View {
        let geometry = model.geometry
        ZStack(alignment: .topLeading) {
            picture(geometry)
                .accessibilityHidden(true)
            CanvasMarks(marks: model.touch.shown, selection: model.touch.live?.id ?? model.selection, geometry: geometry, color: color, value: value)
                .accessibilityHidden(true)
            // The pointer has the system's own; the Pencil's place is shown before it touches.
            if let hover = model.hover, hover.source == .pencil, model.tool != nil, !model.touch.isActive {
                Circle().strokedOnPicture(color).frame(width: 10, height: 10)
                    .opacity(1 - 0.6 * hover.height)
                    .position(hover.location)
                    .accessibilityHidden(true)
            }
        }
        // As large as the room it is given, also when the picture inside still has the larger pane of a moment ago: without the minimum that
        // picture held the canvas open, and a window that shrank never reached it.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
        .contentShape(Rectangle())
        // A touch belongs to the model it began on, and a new model has to learn the Pencil's setting: a view of its own for each.
        .overlay { CanvasInput(model: model, fit: fit).id(ObjectIdentifier(model)) }
        .onScrollWheel(perform: scroll)
        .overlay(alignment: .topLeading) { loupe(geometry) }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0; model.setPane($0, fit: fitArea, clear: clearArea, covered: covered) }
        .onChange(of: [fitArea, clearArea]) { model.setPane(size, fit: fitArea, clear: clearArea, covered: covered) }
        .onChange(of: covered) { model.setPane(size, fit: fitArea, clear: clearArea, covered: covered) }
        // Another picture has another model; the view's size does not change with it.
        .onChange(of: ObjectIdentifier(model)) { model.setPane(size, fit: fitArea, clear: clearArea, covered: covered) }
        .onChange(of: model.zoom.state) { model.pictureMoved() }
        .focusable()
        .focusEffectDisabled()
        .onArrowKey { key in
            switch key {
            case .left: model.nudge(by: CGSize(width: -1, height: 0))
            case .right: model.nudge(by: CGSize(width: 1, height: 0))
            case .up: model.nudge(by: CGSize(width: 0, height: -1))
            case .down: model.nudge(by: CGSize(width: 0, height: 1))
            }
        }
        .onKeyPress(keys: [.delete, .deleteForward]) { _ in
            guard model.canRemove else { return .ignored }
            model.removeSelection()
            return .handled
        }
        .onKeyPress(.escape) {
            guard model.touch.unfinished != nil else { return .ignored }
            model.removeSelection()
            return .handled
        }
        .zoomCommandTarget(model.zoom, isTarget: true)
        .accessibilityElement(children: .contain)
        .zoomPanAccessibilityActions(model.zoom, box: geometry.box)
        .accessibilityChildren { spokenMarks }
        // Outside the canvas's own accessibility children, which stand in for what it draws.
        .overlay { markActions(geometry) }
    }

    @ViewBuilder
    private func markActions(_ geometry: CanvasGeometry) -> some View {
        if !model.touch.isActive, let mark = model.marks.first(where: { $0.id == model.selection }), CanvasPlace.frame(of: mark, in: geometry) != nil {
            BesideMark(mark: mark, geometry: geometry) {
                // Larger symbols would touch in their 44 pt places and hide the mark.
                HStack(spacing: 0) { actions(mark) }.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                if let word = value(mark) { Text(word).font(PictureLook.labelFont).hidden() }
            }
        }
    }

    @ViewBuilder
    private func loupe(_ geometry: CanvasGeometry) -> some View {
        if let contact = model.touch.contact, contact.source == .finger, let focus = model.touch.focus(in: geometry) {
            let size = CanvasLoupe.size
            let view = geometry.loupe(at: focus, size: size, magnification: CanvasLoupe.magnification)
            ZStack {
                Color.black
                picture(view)
                CanvasMarks(marks: model.touch.shown, selection: nil, geometry: view, color: color)
                CanvasLoupe.Cross().strokedOnPicture(.white, width: 1).frame(width: 20, height: 20)
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay { Circle().strokeBorder(.white, lineWidth: 2) }
            .shadow(radius: 6)
            .position(CanvasLoupe.center(for: contact.location, in: geometry.clear))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private var spokenMarks: some View {
        ForEach(model.marks) { mark in
            Button(label(mark)) { model.selection = mark.id }
                .accessibilityAddTraits(mark.id == model.selection ? .isSelected : [])
                .accessibilityAction(named: "Delete") { model.selection = mark.id; model.removeSelection() }
                .accessibilityAction(named: "Move left") { move(mark, -1, 0) }
                .accessibilityAction(named: "Move right") { move(mark, 1, 0) }
                .accessibilityAction(named: "Move up") { move(mark, 0, -1) }
                .accessibilityAction(named: "Move down") { move(mark, 0, 1) }
        }
    }

    private func move(_ mark: CanvasMark, _ x: CGFloat, _ y: CGFloat) {
        model.selection = mark.id
        model.nudge(by: CGSize(width: x, height: y))
    }

    private func fit() {
        if reduceMotion { model.zoom.fit() } else { withAnimation(.snappy) { model.zoom.fit() } }
    }

    private func scroll(_ event: ScrollWheelEvent) {
        let geometry = model.geometry
        model.zoom.update {
            switch wheel.action(optionHeld: event.modifiers.contains(.option)) {
            case .pan: $0.scrollPan(deltaX: event.deltaX, deltaY: event.delta, isPrecise: event.isPrecise, in: geometry.box)
            case .zoom: $0.wheel(delta: event.delta, isPrecise: event.isPrecise, at: geometry.inBox(event.location), in: geometry.box)
            }
        }
    }
}

extension PictureCanvas where Actions == EmptyView {
    /// A canvas whose marks have no buttons beside them.
    public init(_ model: CanvasModel, fit: CGRect? = nil, clear: CGRect? = nil, covered: [CGRect] = [], color: Color = .yellow, label: @escaping (CanvasMark) -> String, value: @escaping (CanvasMark) -> String? = { _ in nil },
                @ViewBuilder picture: @escaping (CanvasGeometry) -> Picture) {
        self.init(model, fit: fit, clear: clear, covered: covered, color: color, label: label, value: value, picture: picture, actions: { _ in EmptyView() })
    }
}

extension View {
    /// Places a picture that fills its frame as `geometry` says, in a view of the geometry's pane.
    public func canvasPlacement(_ geometry: CanvasGeometry) -> some View {
        frame(width: geometry.box.width, height: geometry.box.height)
            .scaleEffect(geometry.zoom)
            .offset(geometry.offset)
            .position(geometry.center)
            .frame(width: geometry.pane.width, height: geometry.pane.height)
            .clipped()
    }
}

// MARK: - The marks

struct CanvasMarks: View {
    let marks: [CanvasMark]
    let selection: CanvasMark.ID?
    let geometry: CanvasGeometry
    let color: Color
    var value: (CanvasMark) -> String? = { _ in nil }

    var body: some View {
        let values = marks.compactMap { mark in value(mark).map { (mark, $0) } }
        Canvas { context, _ in
            for mark in marks {
                let selected = mark.id == selection
                // Its edges alone, thin and faint: what the profile averages stays to be seen.
                if let strip = Self.strip(of: mark, in: geometry) { context.strokeOnPicture(strip, with: color.opacity(0.7), width: 0.75) }
                context.strokeOnPicture(Self.path(of: mark, in: geometry), with: color,
                                        width: selected ? PictureLook.selectedMarkWidth : PictureLook.markWidth)
                guard selected, mark.shape != .spot else { continue }
                for handle in mark.handles {
                    let at = geometry.point(ofPixel: handle)
                    let circle = Path(ellipseIn: CGRect(x: at.x - 6, y: at.y - 6, width: 12, height: 12))
                    context.fill(circle, with: .color(.white))
                    context.stroke(circle, with: .color(.black.opacity(PictureLook.edgeOpacity)), lineWidth: 1)
                    context.fill(Path(ellipseIn: CGRect(x: at.x - 3, y: at.y - 3, width: 6, height: 6)), with: .color(color))
                }
            }
            for (mark, text) in values {
                let word = context.resolve(Text(text).font(PictureLook.labelFont).foregroundStyle(color))
                guard let plate = CanvasPlace.value(CanvasValue.plate(for: word.measure(in: geometry.pane)), beside: mark, in: geometry) else { continue }
                context.fillLabelPlate(plate)
                context.draw(word, at: CGPoint(x: plate.midX, y: plate.midY))
            }
        }
        .pictureMarks()
        .allowsHitTesting(false)
    }

    /// The outline of the strip a line's profile averages over: it grows with the zoom, its edges do not.
    nonisolated static func strip(of mark: CanvasMark, in geometry: CanvasGeometry) -> Path? {
        mark.strip.map { corners in Path { $0.addLines(corners.map(geometry.point(ofPixel:))); $0.closeSubpath() } }
    }

    nonisolated static func path(of mark: CanvasMark, in geometry: CanvasGeometry) -> Path {
        let points = mark.points.map(geometry.point(ofPixel:))
        guard let first = points.first else { return Path() }
        switch mark.shape {
        case .spot:
            return Path { path in
                path.addEllipse(in: CGRect(x: first.x - 9, y: first.y - 9, width: 18, height: 18))
                for (dx, dy) in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)] {
                    path.move(to: CGPoint(x: first.x + dx * 4, y: first.y + dy * 4))
                    path.addLine(to: CGPoint(x: first.x + dx * 13, y: first.y + dy * 13))
                }
            }
        case .line: return Path { $0.addLines(points) }
        case .outline: return Path { $0.addLines(points); if points.count > 2 { $0.closeSubpath() } }
        case .angle:
            return Path { path in
                path.addLines(points)
                guard points.count == 3 else { return }
                let (a, vertex, b) = (points[0], points[1], points[2])
                let (from, to) = (atan2(a.y - vertex.y, a.x - vertex.x), atan2(b.y - vertex.y, b.x - vertex.x))
                let radius = min(34, hypot(a.x - vertex.x, a.y - vertex.y) / 2, hypot(b.x - vertex.x, b.y - vertex.y) / 2)
                // The short way round, whichever arm was drawn first.
                let sweep = remainder(to - from, 2 * .pi)
                path.move(to: CGPoint(x: vertex.x + cos(from) * radius, y: vertex.y + sin(from) * radius))
                path.addRelativeArc(center: vertex, radius: radius, startAngle: .radians(from), delta: .radians(sweep))
            }
        case .rectangle, .ellipse:
            guard points.count == 2 else { return Path() }
            let frame = CGRect(x: min(first.x, points[1].x), y: min(first.y, points[1].y),
                               width: abs(points[1].x - first.x), height: abs(points[1].y - first.y))
            return mark.shape == .rectangle ? Path(frame) : Path(ellipseIn: frame)
        }
    }
}

// MARK: - The loupe

nonisolated enum CanvasLoupe {
    static let size: CGFloat = 120
    static let magnification: CGFloat = 2.5
    /// From the finger to the loupe's centre: clear of the fingertip.
    static let distance: CGFloat = 110

    /// Above the finger; below the clear part's top edge it goes to the side with more room.
    static func center(for finger: CGPoint, in clear: CGRect) -> CGPoint {
        let half = size / 2
        func inside(_ x: CGFloat) -> CGFloat { min(max(x, clear.minX + half), max(clear.maxX - half, clear.minX + half)) }
        if finger.y - distance >= clear.minY + half { return CGPoint(x: inside(finger.x), y: finger.y - distance) }
        return CGPoint(x: inside(finger.x > clear.midX ? finger.x - distance : finger.x + distance), y: clear.minY + half)
    }

    nonisolated struct Cross: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.midX, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
                path.move(to: CGPoint(x: rect.minX, y: rect.midY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            }
        }
    }
}
