//
//  CrystalView.swift
//  Role: the crystal view (plan 5.1 and 5.4; EMSuiteUI #193). The phase in 3D on a dark stage, seen down the beam with a
//        parallel projection, so the atom columns line up the way the pattern is indexed. The camera never moves; the crystal turns.
//        Plain atoms, a cell and an orientation go in; orientation changes come out (`CrystalOrientationChange`): transient while a
//        drag runs, final when it ends or for a key press or a VoiceOver action, which is when the app writes its document with undo.
//        Drawn with RealityKit in a RealityView (SceneKit is deprecated in the 26 SDKs); the spike MU0 (#192) measured it.
//        Two fingers, or a trackpad's rotation, turn it in the plane (`CrystalHandTurn`). On iPad a tap names an atom, as the
//        pointer over it does, and a button in the corner (`CrystalMenu`) holds what the Mac has in the context menu and on the keys.
//        Keys: the arrows tilt by 1°, ⌥ arrows rotate in the plane. VoiceOver: one element, the app's label (phase, zone axis, tilt)
//        and this view's value (what is drawn, and the lens), with a named action for every turn and Return to Zone Axis.
//        With a `CrystalAppearance` the crystal is drawn by `CrystalStyledPane` (styles, lens, studio light: `Styles/`, #202); without
//        one it is drawn here, as the thumbnails are.
//        `CrystalInteraction.still` draws the same picture with no gestures and no focus: the thumbnail of the Add Phase sheet.
//

#if os(macOS)
import AppKit
#else
import UIKit
#endif
import RealityKit
import simd
import SwiftUI

/// Whether the view can be turned.
public enum CrystalInteraction: Sendable {
    /// Drag, ⌥ drag, two fingers, arrow keys and VoiceOver actions turn the crystal.
    case interactive
    /// A picture only: no gestures, not focusable (a thumbnail).
    case still
}

/// The crystal view.
public struct CrystalView: View {
    /// The atoms on the stage: in the style polyhedra the cell with the corners outside it.
    let scene: CrystalScene
    let coordination: CrystalCoordination
    /// Nil draws small balls and sticks in parallel projection, as the thumbnails are.
    let appearance: CrystalAppearance?
    let orientation: simd_double3x3
    let showsUnitCell: Bool
    let interaction: CrystalInteraction
    let label: String
    let onChange: (CrystalOrientationChange) -> Void
    let onReturnToZoneAxis: (() -> Void)?

    /// - Parameters:
    ///   - scene: what to draw.
    ///   - orientation: the document's orientation (py4DSTEM's convention: columns are the view x, y, z axes in the crystal frame).
    ///   - showsUnitCell: draws the cell's twelve edges.
    ///   - interaction: `.still` for a thumbnail.
    ///   - accessibilityLabel: the app's words for phase, zone axis and tilt, e.g. "Silicon, zone axis [110], tilted 2.1°".
    ///   - onReturnToZoneAxis: offered as an action and in the context menu (iPad: the corner's menu) when the app can snap back.
    ///   - onOrientationChange: every turn, transient while a drag runs and final at its end.
    public init(_ scene: CrystalScene, orientation: simd_double3x3, showsUnitCell: Bool = true,
                interaction: CrystalInteraction = .interactive, accessibilityLabel: String,
                onReturnToZoneAxis: (() -> Void)? = nil,
                onOrientationChange: @escaping (CrystalOrientationChange) -> Void = { _ in }) {
        self.init(CrystalCoordination(scene), drawnAs: nil, orientation: orientation, showsUnitCell: showsUnitCell, interaction: interaction,
                  accessibilityLabel: accessibilityLabel, onReturnToZoneAxis: onReturnToZoneAxis, onOrientationChange: onOrientationChange)
    }

    /// The crystal in one of the styles.
    /// - Parameters:
    ///   - coordination: the atoms and their polyhedra (`CrystalCoordination.unitCell`, or `CrystalCoordination(scene)` without any).
    ///   - appearance: the style and the lens, chosen by the reader and kept by the app.
    public init(_ coordination: CrystalCoordination, appearance: CrystalAppearance, orientation: simd_double3x3, showsUnitCell: Bool = true,
                interaction: CrystalInteraction = .interactive, accessibilityLabel: String,
                onReturnToZoneAxis: (() -> Void)? = nil,
                onOrientationChange: @escaping (CrystalOrientationChange) -> Void = { _ in }) {
        self.init(coordination, drawnAs: appearance, orientation: orientation, showsUnitCell: showsUnitCell, interaction: interaction,
                  accessibilityLabel: accessibilityLabel, onReturnToZoneAxis: onReturnToZoneAxis, onOrientationChange: onOrientationChange)
    }

    private init(_ coordination: CrystalCoordination, drawnAs appearance: CrystalAppearance?, orientation: simd_double3x3, showsUnitCell: Bool,
                 interaction: CrystalInteraction, accessibilityLabel: String, onReturnToZoneAxis: (() -> Void)?,
                 onOrientationChange: @escaping (CrystalOrientationChange) -> Void) {
        self.coordination = coordination; self.appearance = appearance
        self.scene = coordination.scene(for: appearance?.style ?? .ballAndStick)
        self.orientation = orientation; self.showsUnitCell = showsUnitCell; self.interaction = interaction
        self.label = accessibilityLabel; self.onReturnToZoneAxis = onReturnToZoneAxis; self.onChange = onOrientationChange
    }

    /// The turn by hand while it runs (view state, never the document's).
    @State private var hand = CrystalHandTurn()
    /// The pointer over the pane, for the hover chip; nil when it is outside.
    @State private var hover: CGPoint?
    /// Where a finger tapped, for the same chip; nil once the crystal turns.
    @State private var touched: CGPoint?
    /// The document's orientation as last given, for a menu that stays open over several steps: its buttons keep the view they were
    /// made in, whose `orientation` is the one before the first step, while state is read as it is now.
    @State private var latest: simd_double3x3?
    /// What the styled pane shows, for this view's one VoiceOver element and the legend.
    @State private var report = CrystalPaneReport.drawing
    /// The opacity of the crossfade under Reduce Motion.
    @State private var fade = 1.0
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    private var shown: simd_double3x3 { hand.live ?? orientation }

    public var body: some View {
        GeometryReader { proxy in
            picture(size: proxy.size)
                .onContinuousHover(coordinateSpace: .local) { phase in
                    switch phase {
                    case .active(let point): hover = point
                    case .ended: hover = nil
                    }
                }
                .onChange(of: proxy.size) { touched = nil }
        }
        .background(Color(red: CrystalPalette.stage.x, green: CrystalPalette.stage.y, blue: CrystalPalette.stage.z))
        .overlay(alignment: .bottomLeading) {
            if scene.cell != nil { CrystalTriad(cell: scene.cell!, orientation: shown).padding(10) }
        }
        .overlay(alignment: .topTrailing) {
            if !scene.atoms.isEmpty { CrystalLegend(scene: scene, showsVacancy: showsVacancy).padding(10) }
        }
        .onChange(of: orientation) { old, new in
            guard CrystalMotion.transition(from: old, to: new, dragging: hand.live != nil, reduceMotion: reduceMotion) == .crossfade else { return }
            withAnimation(.linear(duration: CrystalMotion.duration / 2)) { fade = 0.2 } completion: {
                withAnimation(.linear(duration: CrystalMotion.duration / 2)) { fade = 1 }
            }
        }
        .onChange(of: shown) { touched = nil }
        .onChange(of: scene) { touched = nil }
        .onChange(of: appearance) { touched = nil }
        .onChange(of: orientation, initial: true) { latest = orientation }
        .modifier(CrystalInteractionModifier(enabled: interaction == .interactive, turn: turn, drag: drag, dragEnded: { turned(hand.endDrag()) },
                                             twist: twist, twistEnded: { turned(hand.endTwist()) }, tap: { touched = $0 },
                                             copyImage: copyImage, returnToZoneAxis: onReturnToZoneAxis))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(spokenValue)
        .accessibilityIdentifier("crystal-view")
        #if !os(macOS)
        .overlay(alignment: .topLeading) {
            if interaction == .interactive {
                CrystalMenu(turn: turn, copyImage: copyImage, returnToZoneAxis: onReturnToZoneAxis).padding(6)
            }
        }
        #endif
    }

    /// The crystal with the chip that names an atom and, under Differentiate Without Color, the symbols on the balls.
    @ViewBuilder private func picture(size: CGSize) -> some View {
        if let appearance {
            CrystalStyledPane(coordination: coordination, appearance: appearance, orientation: shown, showsUnitCell: showsUnitCell,
                              dragging: hand.live != nil, pointer: interaction == .interactive ? hover : nil,
                              touched: interaction == .interactive ? touched : nil, onReport: { report = $0 })
                .opacity(fade)
        } else {
            let projection = CrystalProjection(scene: scene, orientation: shown, size: size)
            CrystalStage(scene: scene, orientation: shown, showsUnitCell: showsUnitCell,
                         increasedContrast: contrast == .increased, dragging: hand.live != nil, reduceMotion: reduceMotion,
                         aspect: Float(size.width / max(size.height, 1)))
                .opacity(fade)
                .overlay {
                    if differentiateWithoutColor { CrystalSymbols(scene: scene, projection: projection).opacity(fade) }
                }
                .overlay(alignment: .topLeading) {
                    if interaction == .interactive {
                        if let hover, let index = projection.atom(at: hover, in: scene) {
                            CrystalChipLayout(point: hover, underFinger: false) { CrystalHoverChip(atomicNumber: scene.atoms[index].atomicNumber) }
                        } else if let touched, let index = projection.atom(touchedAt: touched, in: scene) {
                            CrystalChipLayout(point: touched, underFinger: true) { CrystalHoverChip(atomicNumber: scene.atoms[index].atomicNumber) }
                        }
                    }
                }
        }
    }

    /// The grey wedges of the styled drawing; the view without an appearance draws none.
    private var showsVacancy: Bool {
        if appearance != nil, case .drawn(let words) = report { words.showsVacancy } else { false }
    }

    /// What is drawn (atoms or shared sites, polyhedra, bonds, cell, space filling) and the lens where it is not the usual one.
    var spokenValue: String {
        guard let appearance else { return CrystalDescription.value(scene, showsUnitCell: showsUnitCell) }
        return report.spoken(before: scene, showsUnitCell: showsUnitCell, perspective: appearance.perspective)
    }

    private func turn(_ direction: CrystalTurnDirection) {
        let next = CrystalTurn.orthonormalized(CrystalTurn.turned(latest ?? orientation, by: CrystalTurn.step(direction)))
        onChange(CrystalOrientationChange(orientation: next, isFinal: true))
    }

    private func drag(from origin: CGPoint, _ translation: CGSize, rotatesInPlane: Bool) {
        guard let next = hand.drag(from: origin, translation: translation, rotatesInPlane: rotatesInPlane, of: orientation) else { return }
        onChange(CrystalOrientationChange(orientation: next, isFinal: false))
    }

    private func twist(_ angle: Angle) {
        onChange(CrystalOrientationChange(orientation: hand.twist(by: angle.radians, of: orientation), isFinal: false))
    }

    /// The hand let go; nil when what ended had not counted.
    private func turned(_ final: simd_double3x3?) {
        if let final { onChange(CrystalOrientationChange(orientation: final, isFinal: true)) }
    }

    /// Copy Image (context menu, iPad: the corner's menu): the picture as drawn now, 2048 pixels square, on the pasteboard.
    private func copyImage() {
        // Not `shown`: the menu may be open since before the last turns, and `latest` knows them.
        let coordination = coordination, appearance = appearance, orientation = hand.live ?? latest ?? self.orientation, cell = showsUnitCell
        Task {
            let drawn = if let appearance {
                await CrystalPicture.image(coordination, appearance: appearance, orientation: orientation, showsUnitCell: cell,
                                           width: 2048, height: 2048)
            } else {
                await CrystalSnapshot.image(coordination.scene, orientation: orientation, showsUnitCell: cell, pixels: 2048)
            }
            guard let image = drawn else { return }
            #if os(macOS)
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.writeObjects([NSImage(cgImage: image, size: NSSize(width: image.width / 2, height: image.height / 2))])
            #else
            UIPasteboard.general.image = UIImage(cgImage: image, scale: 2, orientation: .up)
            #endif
        }
    }
}

/// The RealityKit part: builds the entity tree when the scene changes and turns the pivot when the orientation does.
private struct CrystalStage: View {
    let scene: CrystalScene
    let orientation: simd_double3x3
    let showsUnitCell: Bool
    let increasedContrast: Bool
    let dragging: Bool
    let reduceMotion: Bool
    let aspect: Float

    @State private var holder = CrystalEntityHolder()

    var body: some View {
        RealityView { content in
            #if !os(macOS)
            content.camera = .virtual   // iPadOS shows the device's camera behind the scene otherwise, and asks for it
            #endif
            content.add(holder.anchor)
            holder.rebuild(scene, showsUnitCell: showsUnitCell, increasedContrast: increasedContrast, aspect: aspect)
            holder.turn(orientation, dragging: true, reduceMotion: reduceMotion)
        } update: { _ in
            let rebuilt = holder.rebuild(scene, showsUnitCell: showsUnitCell, increasedContrast: increasedContrast, aspect: aspect)
            holder.turn(orientation, dragging: dragging || rebuilt, reduceMotion: reduceMotion)
        }
    }
}

/// Holds the entities between updates, so a turn moves one pivot and a new scene rebuilds once.
@MainActor
final class CrystalEntityHolder {
    let anchor = Entity()
    private var built: CrystalEntities?
    private var key: (scene: CrystalScene, cell: Bool, contrast: Bool)?
    private var cameraKey: (radius: Float, aspect: Float)?

    private var shown: simd_double3x3?

    /// Builds the tree for a new scene; returns true when it did (the new tree takes the orientation at once).
    @discardableResult
    func rebuild(_ scene: CrystalScene, showsUnitCell: Bool, increasedContrast: Bool, aspect: Float) -> Bool {
        if let key, key.scene == scene, key.cell == showsUnitCell, key.contrast == increasedContrast {
            placeCamera(aspect: aspect)
            return false
        }
        key = (scene, showsUnitCell, increasedContrast)
        anchor.children.removeAll()
        cameraKey = nil
        built = try? CrystalEntities.build(scene, showsUnitCell: showsUnitCell, increasedContrast: increasedContrast)
        if let built { anchor.addChild(built.root) }
        placeCamera(aspect: aspect)
        return true
    }

    private func placeCamera(aspect: Float) {
        guard let built else { return }
        if let cameraKey, cameraKey.radius == built.radius, abs(cameraKey.aspect - aspect) < 0.001 { return }
        cameraKey = (built.radius, aspect)
        anchor.children.first(where: { $0.name == "camera" })?.removeFromParent()
        anchor.addChild(CrystalEntities.camera(radius: built.radius, aspect: aspect))
    }

    /// Turns the pivot: at once while dragging, for small steps and under Reduce Motion (the view crossfades); otherwise a spin.
    func turn(_ orientation: simd_double3x3, dragging: Bool, reduceMotion: Bool) {
        guard let pivot = built?.pivot, orientation != shown else { return }
        let motion = shown.map { CrystalMotion.transition(from: $0, to: orientation, dragging: dragging, reduceMotion: reduceMotion) } ?? .none
        shown = orientation
        let r = CrystalTurn.viewRotation(orientation)
        let m = simd_float3x3(columns: (SIMD3<Float>(r.columns.0), SIMD3<Float>(r.columns.1), SIMD3<Float>(r.columns.2)))
        let q = simd_normalize(simd_quatf(m))
        pivot.stopAllAnimations()
        if motion == .spin {
            var target = pivot.transform
            target.rotation = q
            pivot.move(to: target, relativeTo: pivot.parent, duration: CrystalMotion.duration, timingFunction: .easeInOut)
        } else {
            pivot.orientation = q
        }
    }
}

/// Drag, turn with two fingers, tap, keys, context menu and VoiceOver actions, only when the view is interactive.
private struct CrystalInteractionModifier: ViewModifier {
    let enabled: Bool
    let turn: (CrystalTurnDirection) -> Void
    let drag: (CGPoint, CGSize, Bool) -> Void
    let dragEnded: () -> Void
    let twist: (Angle) -> Void
    let twistEnded: () -> Void
    let tap: (CGPoint) -> Void
    let copyImage: () -> Void
    let returnToZoneAxis: (() -> Void)?

    @GestureState private var isDragging = false
    @GestureState private var isTwisting = false

    /// Whether ⌥ is held, which makes a drag rotate in the plane. iPad has no such reading outside an event; there two fingers do it.
    private static var optionIsHeld: Bool {
        #if os(macOS)
        NSEvent.modifierFlags.contains(.option)
        #else
        false
        #endif
    }

    func body(content: Content) -> some View {
        if enabled {
            content
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 1)
                    .updating($isDragging) { _, state, _ in state = true }
                    .onChanged { drag($0.startLocation, $0.translation, Self.optionIsHeld) }
                    .onEnded { _ in dragEnded() })
                .simultaneousGesture(RotateGesture()
                    .updating($isTwisting) { _, state, _ in state = true }
                    .onChanged { twist($0.rotation) }
                    .onEnded { _ in twistEnded() })
                // A gesture the system cancels has no `onEnded`: keep what it showed. After an `onEnded` these find nothing to end.
                .onChange(of: isDragging) { _, now in if !now { dragEnded() } }
                .onChange(of: isTwisting) { _, now in if !now { twistEnded() } }
                #if !os(macOS)
                .simultaneousGesture(SpatialTapGesture().onEnded { tap($0.location) })
                #endif
                .focusable()
                .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                    let option = press.modifiers.contains(.option)
                    switch press.key {
                    case .leftArrow: turn(option ? .rotateCounterclockwise : .tiltLeft)
                    case .rightArrow: turn(option ? .rotateClockwise : .tiltRight)
                    case .upArrow: if option { return .ignored } else { turn(.tiltUp) }
                    case .downArrow: if option { return .ignored } else { turn(.tiltDown) }
                    default: return .ignored
                    }
                    return .handled
                }
                #if os(macOS)
                .contextMenu {   // on iPad a held finger is the start of a slow drag, and `CrystalMenu` is in sight
                    Button("Copy Image", action: copyImage)
                    if let returnToZoneAxis { Button("Return to Zone Axis", action: returnToZoneAxis) }
                }
                #endif
                .accessibilityAction(named: CrystalTurnDirection.tiltLeft.actionName) { turn(.tiltLeft) }
                .accessibilityAction(named: CrystalTurnDirection.tiltRight.actionName) { turn(.tiltRight) }
                .accessibilityAction(named: CrystalTurnDirection.tiltUp.actionName) { turn(.tiltUp) }
                .accessibilityAction(named: CrystalTurnDirection.tiltDown.actionName) { turn(.tiltDown) }
                .accessibilityAction(named: CrystalTurnDirection.rotateClockwise.actionName) { turn(.rotateClockwise) }
                .accessibilityAction(named: CrystalTurnDirection.rotateCounterclockwise.actionName) { turn(.rotateCounterclockwise) }
                .modifier(ReturnAction(action: returnToZoneAxis))
        } else {
            content.allowsHitTesting(false)
        }
    }
}

private struct ReturnAction: ViewModifier {
    let action: (() -> Void)?
    func body(content: Content) -> some View {
        if let action { content.accessibilityAction(named: "Return to Zone Axis", action) } else { content }
    }
}

#if !os(macOS)
/// The corner's menu on iPad: Return to Zone Axis, Copy Image, and every turn in steps of 1°, for whoever has no keyboard or does not
/// turn by fingers. The menu stays open over the steps.
private struct CrystalMenu: View {
    let turn: (CrystalTurnDirection) -> Void
    let copyImage: () -> Void
    let returnToZoneAxis: (() -> Void)?

    var body: some View {
        Menu {
            if let returnToZoneAxis { Button("Return to Zone Axis", systemImage: "scope", action: returnToZoneAxis) }
            Button("Copy Image", systemImage: "doc.on.doc", action: copyImage)
            Section("Turn by 1°") {
                ForEach(CrystalTurnDirection.allCases, id: \.self) { direction in
                    Button(direction.actionName, systemImage: Self.symbol(direction)) { turn(direction) }
                        .menuActionDismissBehavior(.disabled)
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)   // inside its circle at any text size
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(.regularMaterial, in: .circle)
                .environment(\.colorScheme, .dark)
                .contentShape(.circle)
        }
        .menuOrder(.fixed)
        .accessibilityLabel("Crystal View Actions")
        .accessibilityIdentifier("crystal-view.menu")
    }

    private static func symbol(_ direction: CrystalTurnDirection) -> String {
        switch direction {
        case .tiltLeft: "arrow.left"
        case .tiltRight: "arrow.right"
        case .tiltUp: "arrow.up"
        case .tiltDown: "arrow.down"
        case .rotateClockwise: "arrow.clockwise"
        case .rotateCounterclockwise: "arrow.counterclockwise"
        }
    }
}
#endif

/// The legend: one row per element, its colour and its symbol, so an element is never told by colour alone.
struct CrystalLegend: View {
    let scene: CrystalScene
    /// A last row for the grey of a site that is partly empty.
    var showsVacancy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(CrystalDescription.legend(scene), id: \.atomicNumber) { row in
                HStack(spacing: 6) {
                    let c = CrystalPalette.color(z: row.atomicNumber)
                    Circle().fill(Color(red: c.x, green: c.y, blue: c.z)).frame(width: 10, height: 10)
                    Text(row.symbol).font(.callout)
                }
                .help(row.name)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.name)
            }
            if showsVacancy {
                HStack(spacing: 6) {
                    let c = CrystalDrawing.vacancy
                    Circle().fill(Color(red: c.x, green: c.y, blue: c.z)).frame(width: 10, height: 10)
                    Text("vacant").font(.callout)
                }
                .help("The part of a site that is empty")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        .environment(\.colorScheme, .dark)
        .accessibilityHidden(true)
    }
}

/// The hover chip: the element under the pointer, by symbol and name.
struct CrystalHoverChip: View {
    let atomicNumber: Int

    var body: some View {
        HStack(spacing: 6) {
            let c = CrystalPalette.color(z: atomicNumber)
            Circle().fill(Color(red: c.x, green: c.y, blue: c.z)).frame(width: 10, height: 10)
            Text("\(CrystalElements.symbol(z: atomicNumber)) · \(CrystalElements.name(z: atomicNumber))").font(.callout)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)   // the longest name still fits a narrow window
        .fixedSize()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Element symbols on the atoms, drawn under Differentiate Without Color: dark letters on the light balls, on the visible atoms only.
struct CrystalSymbols: View {
    let scene: CrystalScene
    let projection: CrystalProjection

    var body: some View {
        Canvas { context, _ in
            for label in projection.labelledAtoms(in: scene) {
                let symbol = CrystalElements.symbol(z: scene.atoms[label.index].atomicNumber)
                context.draw(Text(symbol).font(.caption.weight(.semibold)).foregroundStyle(.black), at: label.point)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The a, b, c triad in the corner: each cell vector's direction on screen, drawn in 2D so its letters stay crisp.
struct CrystalTriad: View {
    let cell: simd_double3x3
    let orientation: simd_double3x3

    var body: some View {
        let arms = CrystalTriad.arms(cell: cell, orientation: orientation)
        Canvas { context, size in
            let o = CGPoint(x: size.width / 2, y: size.height / 2)
            let length = min(size.width, size.height) / 2 - 10
            for arm in arms.sorted(by: { $0.depth < $1.depth }) {
                let tip = CGPoint(x: o.x + arm.direction.x * length, y: o.y - arm.direction.y * length)
                var path = Path(); path.move(to: o); path.addLine(to: tip)
                let colour = Color(red: CrystalPalette.cellEdge.x, green: CrystalPalette.cellEdge.y, blue: CrystalPalette.cellEdge.z)
                context.stroke(path, with: .color(colour.opacity(arm.depth < 0 ? 0.55 : 1)), lineWidth: 1.5)
                let labelPoint = CGPoint(x: o.x + arm.direction.x * (length + 7), y: o.y - arm.direction.y * (length + 7))
                context.draw(Text(arm.name).font(.callout.italic()).foregroundStyle(colour), at: labelPoint)
            }
        }
        .frame(width: 64, height: 64)
        .accessibilityHidden(true)
    }

    struct Arm { let name: String; let direction: CGPoint; let depth: Double }

    /// The screen direction (x right, y up, at most length 1) and depth of a, b and c.
    static func arms(cell: simd_double3x3, orientation: simd_double3x3) -> [Arm] {
        let r = CrystalTurn.viewRotation(orientation)
        let columns = [("a", cell.columns.0), ("b", cell.columns.1), ("c", cell.columns.2)]
        return columns.map { name, v in
            let s = r * simd_normalize(v)
            return Arm(name: name, direction: CGPoint(x: s.x, y: s.y), depth: s.z)
        }
    }
}
