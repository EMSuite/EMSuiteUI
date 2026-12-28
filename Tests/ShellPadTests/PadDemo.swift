//
//  PadDemo.swift
//  Role: windows for the frame's pictures: one picture with a table, two linked pictures with a colour key and a plot, a start view and a run
//        in progress. The pictures are drawn shapes, no data.
//

import ShellControls
import ShellInspector
import ShellPad
import SwiftUI

struct PadDemo: View {
    enum Scene: String, CaseIterable { case measure, strain, start, running }
    enum Tool: Hashable { case distance, angle, profile, pan }

    let scene: Scene
    @State private var frame: PadFrameState
    @State private var step: String
    @State private var tool = Tool.distance
    @State private var firstZoom = PaneZoomModel()
    @State private var secondZoom = PaneZoomModel()

    init(_ scene: Scene, frame: PadFrameState = PadFrameState()) {
        self.scene = scene
        _frame = State(initialValue: frame)
        _step = State(initialValue: scene == .strain ? "Crystal Maps" : "Measure")
    }

    var body: some View {
        PadFrame(state: frame, document: document, steps: steps.map { PadStep(id: $0, title: $0) }, step: $step, stage: stage,
                 sentence: sentence, verb: verb, undo: PadUndo(canUndo: scene == .measure, canRedo: false, undo: {}, redo: {})) { context in
            PadPictureView(context) { zoom in
                PadDemoPicture(isPattern: context.id == "pattern").frame(fit: context.fit.size).zoomPanPlacement(zoom)
            }
            .padPictureCorner(context) { ScaleBar(unitsPerPoint: 0.4, unitLabel: "nm") }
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
            if scene == .strain { PadDemoPlot() } else { PadDemoTable() }
        } settings: {
            InspectorSection("Image") {
                InspectorValueRow("Colour range", "±2 %")
                InspectorValueRow("Contrast", "Automatic")
            }
        } library: {
            Text("Recent files").foregroundStyle(.secondary).padding()
        } export: {
            Button("Picture…") {}
        }
    }

    private var steps: [String] {
        scene == .strain ? ["Prepare", "Imaging", "Bragg Disks", "Crystal Maps", "Reconstruct"] : ["Measure", "Particles", "FFT"]
    }

    private var document: PadDocument? {
        switch scene {
        case .start: nil
        case .strain: PadDocument(name: "Si/SiGe layers", detail: "200 × 50 points, 128 × 128 patterns")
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
        case .strain:
            PadStage(panes: [PadPane(id: "map", name: "Strain map", size: CGSize(width: 200, height: 50), zoom: firstZoom),
                             PadPane(id: "pattern", name: "Pattern", size: CGSize(width: 128, height: 128), zoom: secondZoom)],
                     tools: Array(tools.suffix(2)), tool: $tool, hasColourKey: true, results: .filling)
        }
    }

    private var sentence: PadSentence {
        switch scene {
        case .start: PadSentence(.empty, "Open an image", detail: "From Files or the library.")
        case .measure: PadSentence(.result, "Distance 25.3 nm", detail: "Mean 14.0 nm over 4 distances")
        case .running: PadSentence(.working(0.4), "Finding particles", detail: "812 so far")
        case .strain: PadSentence(.check, "Strain −0.86 %", detail: "At 60, 24, against the silicon on the right")
        }
    }

    private var verb: PadVerb? {
        switch scene {
        case .start: PadVerb("Open…") {}
        case .running: PadVerb("Stop") {}
        case .measure, .strain: nil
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
                HStack {
                    Text("Distance \(row)")
                    Spacer()
                    Text("\(row * 6).3 nm").monospacedDigit()
                }
                .frame(minHeight: 44)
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
