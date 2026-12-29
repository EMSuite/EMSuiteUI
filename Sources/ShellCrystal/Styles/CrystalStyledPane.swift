//
//  CrystalStyledPane.swift
//  Role: the crystal in the chosen style on screen: the RealityKit scene, the chip that names the ball under the pointer or the finger,
//        and the element symbols under Differentiate Without Color. It takes an orientation and draws it; gestures, keys, legend and the
//        VoiceOver element are `CrystalView`'s. Meshes are made off the main actor, and the crystal on screen stays until the next one
//        is ready, so a change of style never shows an empty pane.
//

import CoreGraphics
import RealityKit
import simd
import SwiftUI

/// What decides the meshes. The lens and the orientation do not.
nonisolated struct CrystalDrawingRequest: Equatable, Sendable {
    var coordination: CrystalCoordination
    var style: CrystalStyle
    var showsUnitCell: Bool
    var increasedContrast: Bool
}

struct CrystalStyledPane: View {
    let coordination: CrystalCoordination
    let appearance: CrystalAppearance
    let orientation: simd_double3x3
    let showsUnitCell: Bool
    /// The crystal follows a hand: it is set at once, never spun.
    let dragging: Bool
    /// The pointer on the pane, and where a finger tapped, in its points; nil for none.
    let pointer: CGPoint?
    let touched: CGPoint?
    /// What the pane shows, whenever that changes: it is no VoiceOver element of its own.
    let onReport: (CrystalPaneReport) -> Void

    @State private var stage = CrystalStageModel()
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    init(coordination: CrystalCoordination, appearance: CrystalAppearance, orientation: simd_double3x3, showsUnitCell: Bool, dragging: Bool,
         pointer: CGPoint? = nil, touched: CGPoint? = nil, onReport: @escaping (CrystalPaneReport) -> Void = { _ in }) {
        self.coordination = coordination; self.appearance = appearance; self.orientation = orientation
        self.showsUnitCell = showsUnitCell; self.dragging = dragging; self.pointer = pointer; self.touched = touched
        self.onReport = onReport
    }

    var body: some View {
        GeometryReader { proxy in
            let viewpoint = stage.layout.map {
                CrystalViewpoint($0.seen(inPerspective: appearance.perspective), orientation: orientation, size: proxy.size)
            }
            RealityView { [stage] content in
                #if !os(macOS)
                content.camera = .virtual   // iPadOS shows the device's camera behind the scene otherwise, and asks for it
                #endif
                content.add(stage.anchor)
                stage.frames = content.subscribe(to: SceneEvents.Update.self) { [weak stage] event in stage?.step(event.deltaTime) }
            } update: { _ in
                stage.show(orientation, dragging: dragging, reduceMotion: reduceMotion)
                stage.look(size: proxy.size, perspective: appearance.perspective)
            }
            .overlay {
                if let viewpoint, differentiateWithoutColor, !stage.isSpinning { CrystalBallSymbols(viewpoint: viewpoint) }
            }
            .overlay(alignment: .topLeading) {
                if let viewpoint, !stage.isSpinning { chip(viewpoint) }
            }
            .overlay {
                if stage.report == .failed { Text(CrystalPaneReport.failure).font(.callout).foregroundStyle(.white.opacity(0.85)) }
            }
        }
        .task(id: request) { await stage.draw(request) }
        .onChange(of: stage.report, initial: true) { onReport(stage.report) }
    }

    private var request: CrystalDrawingRequest {
        CrystalDrawingRequest(coordination: coordination, style: appearance.style, showsUnitCell: showsUnitCell,
                              increasedContrast: contrast == .increased)
    }

    @ViewBuilder private func chip(_ viewpoint: CrystalViewpoint) -> some View {
        if let pointer, let index = viewpoint.ball(at: pointer) {
            CrystalChipLayout(point: pointer, underFinger: false) { CrystalBallChip(ball: viewpoint.layout.balls[index]) }
        } else if let touched, let index = viewpoint.ball(touchedAt: touched) {
            CrystalChipLayout(point: touched, underFinger: true) { CrystalBallChip(ball: viewpoint.layout.balls[index]) }
        }
    }
}

/// Puts a chip beside a point of the pane and keeps all of it inside, however many elements it names.
struct CrystalChipLayout: Layout {
    let point: CGPoint
    let underFinger: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widest = ProposedViewSize(width: CrystalChipPlace.widest(in: bounds.size), height: nil)
        for chip in subviews {
            let place = CrystalChipPlace.origin(of: chip.sizeThatFits(widest), beside: point, underFinger: underFinger, in: bounds.size)
            chip.place(at: CGPoint(x: bounds.minX + place.x, y: bounds.minY + place.y), proposal: widest)
        }
    }
}

/// Holds the entities between updates: a new request makes new meshes, a turn moves one pivot, a new lens swaps the camera.
@Observable
final class CrystalStageModel {
    /// The layout on screen, for the pointer and the symbols; nil until the first drawing is there.
    private(set) var layout: CrystalLayout?
    private(set) var report = CrystalPaneReport.drawing
    /// The balls are on their way: what names them waits until they are where `orientation` puts them.
    private(set) var isSpinning = false

    @ObservationIgnored let anchor = Entity()
    @ObservationIgnored var frames: EventSubscription?
    @ObservationIgnored private var entities: CrystalDrawnEntities?
    @ObservationIgnored private var camera: (entity: Entity, key: CameraKey)?
    @ObservationIgnored private var pane: (size: CGSize, perspective: Bool)?
    /// The orientation asked for, the one drawn, and the spin between them while it runs.
    @ObservationIgnored private var target: simd_double3x3?
    @ObservationIgnored private var spin: CrystalSpin?

    private struct CameraKey: Equatable {
        var radius: Double
        var size: CGSize
        var perspective: Bool
    }

    func draw(_ request: CrystalDrawingRequest) async {
        do {
            let (layout, drawing) = await CrystalDrawing.make(request.coordination, appearance: CrystalAppearance(style: request.style),
                                                              showsUnitCell: request.showsUnitCell, increasedContrast: request.increasedContrast)
            let studio = try await CrystalStudioResources.shared()
            guard !Task.isCancelled else { return }
            let next = try CrystalDrawnEntities(drawing, studio: studio)
            if let target { next.turn(to: spin?.orientation ?? target) }
            entities?.root.removeFromParent()
            entities = next
            anchor.addChild(next.root)
            report = .drawn(drawing.words)
            self.layout = layout
            placeCamera()   // in the same frame, or the new crystal would be seen once at the old one's scale
        } catch {
            guard !Task.isCancelled else { return }
            entities?.root.removeFromParent()      // the crystal before this one is not what was asked for
            entities = nil
            layout = nil
            report = .failed
        }
    }

    /// Turns to `orientation`: at once while dragging, for small steps and under Reduce Motion (the view crossfades); otherwise a spin.
    func show(_ orientation: simd_double3x3, dragging: Bool, reduceMotion: Bool) {
        guard orientation != target else { return }
        let shown = spin?.orientation ?? target
        target = orientation
        if let shown, CrystalMotion.transition(from: shown, to: orientation, dragging: dragging, reduceMotion: reduceMotion) == .spin {
            spin = CrystalSpin(from: shown, to: orientation, duration: CrystalMotion.duration)
        } else {
            spin = nil
            entities?.turn(to: orientation)
        }
    }

    /// One frame of a running spin. `isSpinning` changes here and not in `show`, which runs inside a view update.
    func step(_ seconds: Double) {
        if spin != nil, let target {
            spin?.advance(by: seconds)
            entities?.turn(to: spin?.orientation ?? target)
            if spin?.isOver == true { spin = nil }
        }
        if isSpinning != (spin != nil) { isSpinning = spin != nil }
    }

    /// The pane's size in points and the lens.
    func look(size: CGSize, perspective: Bool) {
        pane = (size, perspective)
        placeCamera()
    }

    private func placeCamera() {
        guard let pane, let layout else { return }
        let key = CameraKey(radius: layout.radius, size: pane.size, perspective: pane.perspective)
        guard key != camera?.key else { return }
        camera?.entity.removeFromParent()
        // The camera stands still whatever the crystal's orientation.
        let entity = CrystalDrawnEntities.camera(CrystalViewpoint(layout.seen(inPerspective: pane.perspective),
                                                                  orientation: matrix_identity_double3x3, size: pane.size))
        anchor.addChild(entity)
        camera = (entity, key)
    }
}

/// The chip beside the pointer: the element, or for a shared site its elements by occupancy, each beside its colour.
struct CrystalBallChip: View {
    let ball: CrystalBall

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                ForEach(Array(ball.shares.enumerated()), id: \.offset) { _, share in
                    let c = share.atomicNumber.map(CrystalPalette.color(z:)) ?? CrystalDrawing.vacancy
                    Circle().fill(Color(red: c.x, green: c.y, blue: c.z)).frame(width: 10, height: 10)
                }
            }
            Text(ball.words).font(.callout)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)   // as `CrystalHoverChip`: the longest name still fits a narrow pane
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Element symbols on the visible balls, under Differentiate Without Color. Letters that lie across the wedges of a shared ball or
/// reach past the edge of a small one get a dark ground of their own. The nearest come first, and a label that would lie over one of them is left out.
struct CrystalBallSymbols: View {
    let viewpoint: CrystalViewpoint

    var body: some View {
        Canvas { context, _ in
            var kept: [CGRect] = []
            for label in viewpoint.labelledBalls() {
                let shares = viewpoint.layout.balls[label.index].shares
                let symbols = shares.compactMap(\.atomicNumber).map(CrystalElements.symbol(z:)).joined(separator: "/")
                let letters = Text(symbols).font(.caption.weight(.semibold))
                let size = context.resolve(letters).measure(in: CGSize(width: 200, height: 50))
                let needsGround = shares.count > 1 || size.width / 2 > viewpoint.seenRadius(label.index)
                let isBlack = !needsGround && viewpoint.takesBlackLetters(label.index)
                let ground = CGRect(x: label.point.x - size.width / 2, y: label.point.y - size.height / 2, width: size.width, height: size.height)
                    .insetBy(dx: needsGround ? -4 : 0, dy: needsGround ? -1 : 0)
                guard !kept.contains(where: ground.intersects) else { continue }
                kept.append(ground)
                if needsGround { context.fill(Path(roundedRect: ground, cornerRadius: 4), with: .color(.black.opacity(0.75))) }
                context.draw(letters.foregroundStyle(isBlack ? Color.black : Color.white), at: label.point)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
