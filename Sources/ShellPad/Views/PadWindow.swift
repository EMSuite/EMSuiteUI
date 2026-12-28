//
//  PadWindow.swift
//  Role: puts every part of the frame where `PadFrameLayout` says, for the window as it is now, and keeps what the layout needs to know
//        (the keyboard, the bottom line's height, the tray's content).
//

import ShellControls
import SwiftUI

struct PadWindow<StepID: Hashable, ToolID: Hashable, Picture: View, ColourKey: View, Notice: View, Results: View, Settings: View,
                 Export: View>: View {
    let state: PadFrameState
    let content: PadFrameContent<StepID, ToolID>
    let windowControls: CGFloat
    let picture: (PadPictureContext) -> Picture
    let colourKey: ColourKey
    let notice: Notice
    let results: Results
    let settings: Settings
    let export: Export

    @State private var heights = PadTrayHeights()
    /// The bottom safe area with the keyboard in it.
    @State private var bottomInset: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        ZStack {
            Color.clear
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { bottomInset = $0 }
                .accessibilityHidden(true)
            GeometryReader { proxy in
                let safe = proxy.safeAreaInsets
                let window = CGSize(width: proxy.size.width + safe.leading + safe.trailing, height: proxy.size.height + safe.top + safe.bottom)
                let situation = PadSituation(window: window, hasResults: content.stage.results != .none)
                parts(layout: layout(window: window, safe: safe, situation: situation), situation: situation, safeTop: safe.top)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .ignoresSafeArea()
                    .modifier(PadTopBar(content: content, state: state, situation: situation, windowControls: windowControls, export: export))
                    .onChange(of: window) { old, new in state.windowChanged(from: old, to: new) }
            }
            // The picture does not shrink for a keyboard; the settings rise above it (`PadFrameLayout`).
            .ignoresSafeArea(.keyboard)
        }
    }

    private func layout(window: CGSize, safe: EdgeInsets, situation: PadSituation) -> PadFrameLayout {
        let tab = state.tab(in: situation)
        var input = PadFrameLayout.Input(window: window)
        input.safeArea = PadInsets(top: safe.top, left: safe.leading, bottom: safe.bottom, right: safe.trailing)
        input.keyboard = bottomInset > safe.bottom + 1 ? bottomInset : 0
        input.toolCount = content.stage.tool == nil ? 0 : content.stage.tools.count
        input.isTrayOpen = state.showsTray(in: situation)
        input.trayShowsSettings = tab == .settings
        input.isSettingsPanelOpen = situation.placement == .panel && state.showsSettings(in: situation)
        input.lineHeight = heights.line
        input.trayNaturalHeight = heights.natural(tab: tab, results: content.stage.results, hasTabs: situation.hasTabs)
        input.hasKey = content.stage.hasColourKey && !content.stage.panes.isEmpty
        return PadFrameLayout(input)
    }

    private func parts(layout: PadFrameLayout, situation: PadSituation, safeTop: CGFloat) -> some View {
        let stage = content.stage, pictures = stage.panes.map(\.picture)
        let slots = PadPictureLayout.slots(state.ordered(pictures), in: layout)
        let active = state.activePicture(of: pictures).flatMap { picture in stage.panes.first { $0.id == picture.id } }
        // What a press changes. Only the glass moves: a picture that is drawn again at every step of an animation would stutter.
        let arrangement = Arrangement(isTrayOpen: state.showsTray(in: situation), tab: state.tab(in: situation), settings: layout.settings)
        return ZStack(alignment: .topLeading) {
            PadPictures(slots: slots, panes: stage.panes, activeID: active?.id, state: state, identifierPrefix: content.identifiers.picturePrefix,
                        picture: picture)
                .animation(nil, value: arrangement)
            PadGround(topFade: safeTop + 28)
            if let key = layout.key, let main = slots.first {
                // On the ground above the picture it belongs to, ending where that ends.
                colourKey.placed(in: CGRect(x: key.minX, y: max(key.minY, main.fit.minY - key.height), width: main.fit.maxX - key.minX, height: key.height),
                                 alignment: .trailing)
                    .animation(nil, value: arrangement)
            }
            notice.placed(in: layout.free, alignment: .bottom)
            if let strip = layout.strip, let tool = stage.tool {
                PadToolStrip(tools: stage.tools, tool: tool, axis: layout.toolAxis, size: strip.size, identifierPrefix: content.identifiers.toolPrefix)
                    .offset(x: strip.minX, y: strip.minY)
            }
            if let active, let slot = slots.first(where: { $0.id == active.id }) {
                HStack(spacing: 8) {
                    if slots.count == 2 {
                        PadSwapButton(identifier: content.identifiers.swap) { state.swap(pictures) }
                    }
                    PadZoomControl(zoom: active.zoom, box: slot.fit.size, pictureName: slots.count == 2 ? active.picture.name : nil,
                                   identifiers: content.identifiers)
                }
                .fixedSize()
                .placed(in: CGRect(origin: .zero, size: CGSize(width: layout.zoomCorner.x, height: layout.zoomCorner.y)), alignment: .bottomTrailing)
            }
            if let panel = layout.settings {
                PadSettingsPanel(settings: settings, identifier: content.identifiers.settingsPanel)
                    .placed(in: panel)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            PadTray(layout: layout, state: state, situation: situation, resultsKind: stage.results, sentence: content.sentence, verb: content.verb,
                    identifiers: content.identifiers, heights: $heights, results: results, settings: settings)
        }
        .animation(reducesMotion ? nil : .snappy(duration: 0.3), value: arrangement)
    }

    private struct Arrangement: Equatable {
        let isTrayOpen: Bool
        let tab: PadTrayTab
        let settings: CGRect?
    }
}

/// The step's pictures in their places. With two, the one last touched has a thin outline, and the zoom buttons act on it.
private struct PadPictures<Picture: View>: View {
    let slots: [PadPictureSlot]
    let panes: [PadPane]
    let activeID: String?
    let state: PadFrameState
    let identifierPrefix: String
    let picture: (PadPictureContext) -> Picture
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let isPair = slots.count == 2
        ZStack(alignment: .topLeading) {
            PadLook.ground(scheme).accessibilityHidden(true)
            // By identity, not by place: two pictures that change places keep their views.
            ForEach(slots) { slot in
                if let pane = panes.first(where: { $0.id == slot.id }) {
                    let context = PadPictureContext(slot: slot, zoom: pane.zoom, isActive: slot.id == activeID)
                    picture(context)
                        .frame(width: slot.cell.width, height: slot.cell.height)
                        .modifier(PadPictureEdge(context: context, isPair: isPair))
                        .contentShape(Rectangle())
                        .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in state.touch(slot.id) }, isEnabled: isPair)
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel(pane.picture.name)
                        .accessibilityIdentifier(identifierPrefix + slot.id)
                        .offset(x: slot.cell.minX, y: slot.cell.minY)
                }
            }
        }
    }
}

/// Round corners and the active outline of one of two pictures, on the part of it that can be seen. Its own view, so a pinch re-evaluates only
/// the edge.
private struct PadPictureEdge: ViewModifier {
    let context: PadPictureContext
    let isPair: Bool

    func body(content: Content) -> some View {
        let edge = PadPlacedRectangle(rect: isPair ? context.visible : CGRect(origin: .zero, size: context.size), radius: isPair ? PadLook.pictureRadius : 0)
        content
            .clipShape(edge)
            .overlay {
                edge.stroke(PadLook.accentLine, lineWidth: 2)
                    .opacity(isPair && context.isActive ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

/// A rounded rectangle at a place of its own inside the view.
private nonisolated struct PadPlacedRectangle: Shape {
    let rect: CGRect
    let radius: CGFloat

    func path(in _: CGRect) -> Path {
        Path(roundedRect: rect, cornerRadius: min(radius, rect.width / 2, rect.height / 2), style: .continuous)
    }
}
