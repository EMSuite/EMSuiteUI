//
//  PadDemo.swift
//  Role: windows for the frame's pictures: one picture with a table, two linked pictures with a colour key and a plot, a main picture with a
//        small one and a strip, a spectrum under its map, a start view and a run in progress. The pictures are drawn shapes, no data.
//

import ShellControls
import ShellInspector
import ShellPad
import SwiftUI

struct PadDemo: View {
    enum Scene: String, CaseIterable { case measure, strain, plot, disks, elements, start, running }
    enum Tool: Hashable { case distance, angle, profile, pan }

    let scene: Scene
    @State private var frame: PadFrameState
    @State private var step: String
    @State private var tool = Tool.distance
    @State private var firstZoom = PaneZoomModel()
    @State private var secondZoom = PaneZoomModel()
    @State private var thirdZoom = PaneZoomModel()

    init(_ scene: Scene, frame: PadFrameState = PadFrameState()) {
        self.scene = scene
        _frame = State(initialValue: frame)
        _step = State(initialValue: Self.steps(of: scene).current)
    }

    var body: some View {
        PadFrame(state: frame, document: document, steps: Self.steps(of: scene).all.map { PadStep(id: $0, title: $0) }, step: $step, stage: stage,
                 sentence: sentence, verb: verb, undo: PadUndo(canUndo: scene == .measure, canRedo: false, undo: {}, redo: {})) { context in
            PadPictureView(context) { zoom in
                Group {
                    if context.id == "spectrum" { PadDemoPlot() } else { PadDemoPicture(isPattern: context.id == "pattern") }
                }
                .frame(fit: context.fit.size).zoomPanPlacement(zoom)
            }
            .padPictureCorner(context) { ScaleBar(unitsPerPoint: 0.4, unitLabel: "nm") }
            // The end of a line in the picture's corner, which the zoom buttons never cover.
            .padHandles(scene == .measure ? [CGPoint(x: context.fit.maxX - 4, y: context.fit.maxY - 4)] : [], in: context)
        } colourKey: {
            HStack(spacing: 10) {
                Text("−2 %")
                Capsule().fill(LinearGradient(colors: [.blue, .white, .red], startPoint: .leading, endPoint: .trailing)).frame(width: 180, height: 12)
                Text("+2 %")
            }
            .font(.subheadline.weight(.medium))
        } notice: {
            if scene == .start {
                VStack(spacing: 8) {
                    Text("No image open").font(.title2.bold())
                    Text("Open a file from the library.").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } results: {
            if scene == .strain || scene == .plot { PadDemoPlot() } else { PadDemoTable() }
        } settings: {
            InspectorSection("Image") {
                InspectorValueRow("Colour range", "±2 %")
                InspectorValueRow("Contrast", "Automatic")
            }
        } export: {
            Button("Picture…") {}
        }
    }

    private static func steps(of scene: Scene) -> (all: [String], current: String) {
        switch scene {
        case .strain, .plot: (["Prepare", "Imaging", "Bragg Disks", "Crystal Maps", "Reconstruct"], "Crystal Maps")
        case .disks: (["Prepare", "Imaging", "Bragg Disks", "Crystal Maps", "Reconstruct"], "Bragg Disks")
        case .elements: (["Maps", "Quantify"], "Maps")
        case .measure, .start, .running: (["Measure", "Particles", "FFT"], "Measure")
        }
    }

    private var document: PadDocument? {
        switch scene {
        case .start: nil
        case .strain, .plot, .disks: PadDocument(name: "Drawn layers", detail: "200 × 50 points, 128 × 128 patterns")
        case .elements: PadDocument(name: "Drawn particles", detail: "256 × 256 points, 2048 channels")
        case .measure, .running: PadDocument(name: "Nanofibre, overview", detail: "2048 × 2048, 0.21 nm per pixel")
        }
    }

    private var stage: PadStage<Tool> {
        let tools = [PictureTool(id: Tool.distance, title: "Distance", systemImage: "ruler", instruction: "Drag to measure a distance."),
                     PictureTool(id: .angle, title: "Angle", systemImage: "angle", instruction: "Drag two arms to measure an angle."),
                     PictureTool(id: .profile, title: "Profile", systemImage: "chart.xyaxis.line", instruction: "Drag along the line to read."),
                     PictureTool(id: .pan, title: "Pan", systemImage: "arrow.up.and.down.and.arrow.left.and.right", instruction: "Drag to move the picture.")]
        let image = PadPane(id: "image", name: "Image", size: CGSize(width: 2048, height: 2048), zoom: firstZoom)
        return switch scene {
        case .start: PadStage(panes: [], tools: [], tool: $tool)
        case .measure: PadStage(panes: [image], tools: tools, tool: $tool, results: .fitting)
        case .running: PadStage(panes: [image], tools: tools, tool: $tool)
        case .strain, .plot:
            PadStage(panes: [PadPane(id: "map", name: "Strain map", size: CGSize(width: 200, height: 50), zoom: firstZoom),
                             PadPane(id: "pattern", name: "Pattern", size: CGSize(width: 128, height: 128), zoom: secondZoom)],
                     tools: Array(tools.suffix(2)), tool: $tool, hasColourKey: true, results: .filling)
        case .disks:
            PadStage(panes: [PadPane(id: "map", name: "Bragg vector map", size: CGSize(width: 512, height: 512), zoom: firstZoom),
                             PadPane(id: "pattern", name: "Pattern", size: CGSize(width: 128, height: 128), place: .inset, zoom: secondZoom),
                             PadPane(id: "scan", name: "Scan", size: CGSize(width: 200, height: 50), place: .strip, zoom: thirdZoom)],
                     tools: Array(tools.suffix(2)), tool: $tool)
        case .elements:
            PadStage(panes: [PadPane(id: "map", name: "Element map", size: CGSize(width: 256, height: 256), zoom: firstZoom),
                             PadPane(id: "spectrum", name: "Spectrum", kind: .spectrum, zoom: secondZoom)],
                     tools: Array(tools.suffix(2)), tool: $tool, results: .fitting)
        }
    }

    private var sentence: PadSentence {
        switch scene {
        case .start: PadSentence(.empty, "Open an image", detail: "From Files or the library.")
        case .measure: PadSentence(.result, "Distance 25.3 nm", detail: "Mean 14.0 nm over 4 distances")
        case .running: PadSentence(.working(0.4), "Finding particles", detail: "812 so far")
        case .strain: PadSentence(.check, "Strain −0.86 %", detail: "At 60, 24, against the silicon on the right")
        case .plot: PadSentence(.result, "Strain −0.86 %", detail: "Along the line, against the silicon on the right, mean of 5 rows")
        case .disks: PadSentence(.result, "71 disks a pattern", detail: "Origin fitted, 0.06 pixels")
        case .elements: PadSentence(.result, "Fe 62 %, O 38 %", detail: "Atomic, whole map")
        }
    }

    private var verb: PadVerb? {
        switch scene {
        case .start: PadVerb("Open…") {}
        case .running: PadVerb("Stop", isQuiet: true) {}
        case .measure, .strain, .plot, .disks, .elements: nil
        }
    }
}

private extension View {
    func frame(fit size: CGSize) -> some View { frame(width: size.width, height: size.height) }
}

private struct PadDemoPicture: View {
    let isPattern: Bool

    var body: some View {
        ZStack {
            LinearGradient(colors: isPattern ? [.black, .black] : [.gray, .white], startPoint: .topLeading, endPoint: .bottomTrailing)
            GeometryReader { area in
                ForEach(0 ..< 25, id: \.self) { index in
                    Circle()
                        .fill(isPattern ? Color.white : Color.black.opacity(0.6))
                        .frame(width: area.size.height / 14, height: area.size.height / 14)
                        .position(x: area.size.width * (0.1 + 0.2 * Double(index % 5)), y: area.size.height * (0.1 + 0.2 * Double(index / 5)))
                }
            }
        }
    }
}

private struct PadDemoTable: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(1 ..< 5, id: \.self) { row in
                // A value is never cut: where the two do not fit side by side, it stands under its name.
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text("Distance \(row)").fixedSize()
                        Spacer()
                        Text("\(row * 6).3 nm").fixedSize()
                    }
                    VStack(alignment: .leading) {
                        Text("Distance \(row)")
                        Text("\(row * 6).3 nm")
                    }
                }
                .monospacedDigit()
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                Divider()
            }
        }
    }
}

private struct PadDemoPlot: View {
    var body: some View {
        GeometryReader { area in
            Path { path in
                path.move(to: CGPoint(x: 0, y: area.size.height / 2))
                for step in 1 ... 60 {
                    path.addLine(to: CGPoint(x: area.size.width * Double(step) / 60, y: area.size.height * (0.5 - 0.35 * sin(Double(step) / 4))))
                }
            }
            .stroke(.blue, lineWidth: 2)
        }
    }
}
