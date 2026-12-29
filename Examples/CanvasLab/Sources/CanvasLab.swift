//
//  CanvasLab.swift
//  Role: tries ShellCanvas on a made-up lattice: draw by finger or Pencil, zoom with two fingers, take a mark by its handles.
//        `-canvas.play <CanvasSeries>` plays a made-up hand and Pencil, which the Simulator has not. `-lab.options YES` starts with what a
//        room can switch on: square boxes that move by their inside, and a wide line beside the zoom buttons. `-lab.covers NO`
//        keeps the zoom buttons from the canvas.
//

import ShellCanvas
import ShellControls
import SwiftUI

@main
struct CanvasLab: App {
    var body: some Scene {
        WindowGroup { LabRoom() }
    }
}

private enum LabTool: Hashable {
    case move, draw(CanvasShape)
}

private struct LabRoom: View {
    @State private var model = CanvasModel(image: CGSize(width: Lattice.width, height: Lattice.height))
    /// Where a squeeze of the Pencil asked for the tools.
    @State private var palette: UnitPoint?
    @Environment(\.undoManager) private var undo
    private let hasOptions = UserDefaults.standard.bool(forKey: "lab.options")
    private let saysWhatCovers = UserDefaults.standard.object(forKey: "lab.covers") == nil || UserDefaults.standard.bool(forKey: "lab.covers")

    private let tools: [PictureTool<LabTool>] = [
        PictureTool(id: .move, title: "Move", systemImage: "hand.draw", instruction: "Drag the picture, or a mark."),
        PictureTool(id: .draw(.spot), title: "Spot", systemImage: "scope", instruction: "Tap a spot."),
        PictureTool(id: .draw(.line), title: "Line", systemImage: "line.diagonal", instruction: "Drag from one end to the other."),
        PictureTool(id: .draw(.rectangle), title: "Box", systemImage: "rectangle.dashed", instruction: "Drag from corner to corner."),
        PictureTool(id: .draw(.ellipse), title: "Ellipse", systemImage: "circle.dashed", instruction: "Drag from corner to corner of its frame."),
        PictureTool(id: .draw(.angle), title: "Angle", systemImage: "angle", instruction: "Drag to the vertex, then tap the other end."),
        PictureTool(id: .draw(.outline), title: "Outline", systemImage: "lasso", instruction: "Draw round a region."),
    ]

    private var tool: Binding<LabTool> {
        Binding { model.tool.map(LabTool.draw) ?? .move } set: { model.tool = if case .draw(let shape) = $0 { shape } else { nil } }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                canvas
                    .pictureZoomControl(model.zoom)
                    .pictureTools(tools, selection: tool)
                readout
            }
            .padding()
            .navigationTitle("Canvas Lab")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Undo", systemImage: "arrow.uturn.backward") { undo?.undo() }.disabled(undo?.canUndo != true)
                    Button("Delete", systemImage: "trash") { model.removeSelection() }.disabled(!model.canRemove)
                }
            }
        }
        .onAppear {
            model.boxesAreSquare = hasOptions
            model.boxesMoveByInside = hasOptions
            model.onChange = { register($0) }
            model.onPalette = { place in
                let pane = model.pane
                palette = place.map { UnitPoint(x: $0.x / max(pane.width, 1), y: $0.y / max(pane.height, 1)) } ?? .center
            }
        }
        .onChange(of: model.pane, initial: true) { if hasOptions { startWithAWideLine() } }
        #if DEBUG
        .playsCanvasSeries(on: model)
        #endif
    }

    private var canvas: some View {
        PictureCanvas(model, covered: hasOptions && saysWhatCovers ? [zoomButtons] : [], label: Self.name, value: Self.value) { geometry in
            Image(decorative: Lattice.picture, scale: 1).resizable().interpolation(.none).canvasPlacement(geometry)
        } actions: { mark in
            HStack(spacing: 0) {
                Button { UIPasteboard.general.string = Self.name(mark) } label: { Self.target("Copy Value", "doc.on.doc") }
                Button(role: .destructive) { model.removeSelection() } label: { Self.target("Delete Mark", "trash") }
            }
            .labelStyle(.iconOnly)
            .padding(.horizontal, 4)
            .background(.regularMaterial, in: .capsule)
        }
        .background(.black)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .popover(isPresented: Binding { palette != nil } set: { if !$0 { palette = nil } }, attachmentAnchor: .point(palette ?? .center)) {
            HStack {
                ForEach(tools) { item in
                    Button(item.title, systemImage: item.systemImage) { tool.wrappedValue = item.id; palette = nil }
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
            .padding(8)
        }
        .overlay { Color.clear.accessibilityElement().accessibilityIdentifier("lab.pane").allowsHitTesting(false) }
    }

    /// 44 points to hit, and for a test to see.
    private static func target(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
    }

    /// Where `pictureZoomControl` stands, with a little to spare.
    private var zoomButtons: CGRect {
        let size = CGSize(width: 160, height: 60)
        return CGRect(origin: CGPoint(x: model.pane.width - size.width, y: model.pane.height - size.height), size: size)
    }

    /// At twice the fit, a line whose Copy and Delete would stand under the zoom buttons.
    private func startWithAWideLine() {
        let pane = model.pane
        guard pane.width > 0, model.marks.count < 2 else { return }
        model.zoom.fit()
        model.zoom.update { $0.step(by: 2, in: model.geometry.box, anchor: .zero) }
        let ends = [CGPoint(x: pane.width - 260, y: pane.height - 170), CGPoint(x: pane.width - 60, y: pane.height - 130)]
        let wide = CanvasMark(shape: .line, points: ends.compactMap(model.geometry.pixel(at:)), width: 30)
        model.marks = [wide]
        model.selection = wide.id
    }

    private var readout: some View {
        HStack {
            Text(model.focus.map { "x \(Self.number($0.x)), y \(Self.number($0.y)) px" } ?? "Nothing under the finger")
            Spacer()
            Text(model.marks.first { $0.id == model.selection }.map(Self.name) ?? "\(model.marks.count) marks")
        }
        .monospacedDigit()
        .font(.callout)
        .overlay {
            // What the gesture tests read: the placement and the last mark, in full.
            Color.clear.accessibilityElement().accessibilityIdentifier("lab.state").accessibilityLabel(state).allowsHitTesting(false)
        }
    }

    private var state: String {
        let geometry = model.geometry
        let marks = model.marks.last.map { $0.points.map { "\(Double($0.x)) \(Double($0.y))" }.joined(separator: " ") } ?? ""
        return "\(Double(geometry.pointsPerPixel))|\(Double(geometry.offset.width))|\(Double(geometry.offset.height))|\(model.marks.count)|\(marks)"
    }

    private static func number(_ value: CGFloat) -> String { Double(value).formatted(.number.precision(.fractionLength(1))) }

    private static func name(_ mark: CanvasMark) -> String {
        switch mark.shape {
        case .spot: "Spot at \(number(mark.points[0].x)), \(number(mark.points[0].y)) px"
        case .line: "Line, \(number(hypot(mark.points[1].x - mark.points[0].x, mark.points[1].y - mark.points[0].y))) px"
        case .rectangle: "Box, \(number(mark.bounds.width)) by \(number(mark.bounds.height)) px"
        case .ellipse: "Ellipse, \(number(mark.bounds.width)) by \(number(mark.bounds.height)) px"
        case .outline: "Outline, \(mark.points.count) points"
        case .angle: "Angle, \(degrees(mark) ?? "one arm")"
        }
    }

    /// The text beside a mark, at 0.05 nm a pixel.
    private static func value(_ mark: CanvasMark) -> String? {
        switch mark.shape {
        case .line: "\(nm(hypot(mark.points[1].x - mark.points[0].x, mark.points[1].y - mark.points[0].y))) nm"
        case .rectangle, .ellipse: "\(nm(mark.bounds.width)) × \(nm(mark.bounds.height)) nm"
        case .angle: degrees(mark)
        case .spot, .outline: nil
        }
    }

    private static func nm(_ pixels: CGFloat) -> String { (Double(pixels) * 0.05).formatted(.number.precision(.fractionLength(2))) }

    private static func degrees(_ mark: CanvasMark) -> String? {
        guard mark.points.count == 3 else { return nil }
        let (a, v, b) = (mark.points[0], mark.points[1], mark.points[2])
        let turn = atan2(b.y - v.y, b.x - v.x) - atan2(a.y - v.y, a.x - v.x)
        return "\(number(abs(remainder(turn, 2 * .pi)) * 180 / .pi))°"
    }

    private func register(_ change: CanvasChange) {
        let after = model.marks
        var before = after
        switch change {
        case .added(let mark): before.removeAll { $0.id == mark.id }
        case .changed(let old, _): before = after.map { $0.id == old.id ? old : $0 }
        case .removed(let mark): before.append(mark)
        }
        restore(before, from: after)
    }

    private func restore(_ marks: [CanvasMark], from other: [CanvasMark]) {
        undo?.registerUndo(withTarget: model) { model in
            MainActor.assumeIsolated { model.marks = marks; restore(other, from: marks) }
        }
    }
}

/// Atom columns with a stacking fault in the middle, 1024 by 768.
private nonisolated enum Lattice {
    static let width = 1024, height = 768

    static let picture: CGImage = {
        var pixels = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let shift: Double = y > height / 2 ? 12 : 0
                let row = (Double(y) / 28).rounded()
                let across = Double(x) + shift + (Int(row) % 2 == 0 ? 0 : 18)
                let u = across - 36 * (across / 36).rounded(), v = Double(y) - 28 * row
                pixels[y * width + x] = UInt8(min(255, 26 + 215 * exp(-(u * u + v * v) / 38)))
            }
        }
        let data = Data(pixels) as CFData
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                       bitmapInfo: CGBitmapInfo(rawValue: 0), provider: CGDataProvider(data: data)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }()
}
