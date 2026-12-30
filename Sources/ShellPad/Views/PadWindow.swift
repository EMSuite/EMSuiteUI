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
    @State private var zoomPlaces = PadZoomPlaces()
    @State private var marks = PadMarkBoard()
    /// What the number pad needs of the tray while a field there is edited; zero without it.
    @State private var numberPadBody: CGFloat = 0
    @State private var scrolling = PadScrolling()
    /// The bottom safe area with the keyboard in it.
    @State private var bottomInset: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// One row of the headline, one of the second words, and the verb's words, in the text size of the moment.
    @ScaledMetric(relativeTo: .headline) private var titleRow: CGFloat = 22
    @ScaledMetric(relativeTo: .subheadline) private var detailRow: CGFloat = 20
    @ScaledMetric(relativeTo: .body) private var verbRow: CGFloat = 22
    @State private var start: PadStepStart<StepID>?

    var body: some View {
        ZStack {
            Color.clear
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { inset in
                    // A keyboard came or went; the home indicator's few points are no movement.
                    withAnimation(abs(inset - bottomInset) > 60 ? motion : nil) { bottomInset = inset }
                }
                .accessibilityHidden(true)
            GeometryReader { proxy in
                let safe = proxy.safeAreaInsets
                let window = CGSize(width: proxy.size.width + safe.leading + safe.trailing, height: proxy.size.height + safe.top + safe.bottom)
                let situation = PadSituation(window: window, hasResults: content.stage.results != .none, hasSettings: hasSettings,
                                             text: PadTextClass(typeSize))
                let isOpen = state.showsTray(in: situation)
                parts(layout: layout(window: window, safe: safe, situation: situation), situation: situation, safeTop: safe.top,
                      moment: PadTrayHeights.Moment(step: content.step.wrappedValue, document: content.document?.name, width: window.width,
                                                    textSize: typeSize, isOpen: isOpen))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .ignoresSafeArea()
                    .modifier(PadTopBar(content: content, state: state, situation: situation, windowControls: windowControls, export: export))
                    .onChange(of: situation) { state.situationChanged(from: $0, to: $1) }
                    .onChange(of: content.step.wrappedValue) { state.stepChanged() }
                    .onChange(of: PadStepStart(content), initial: true) { start = PadStepStart(content, hasVerb: content.verb() != nil) }
                    .onChange(of: isOpen) { if !isOpen { heights.trayClosed() } }
            }
            // The picture does not shrink for a keyboard; the settings and a line with a verb rise above it (`PadFrameLayout`).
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
        input.text = situation.text
        input.trayShowsSettings = tab == .settings
        input.isSettingsPanelOpen = situation.placement == .panel && state.showsSettings(in: situation)
        // Kept free for the step as it opened, and drawn as high as it is now needed.
        input.restingLineHeight = restingLine(width: window.width, text: situation.text, hasVerb: startsWithVerb)
        input.hasVerb = heights.lineHasVerb ?? startsWithVerb
        input.lineHeight = max(heights.line, restingLine(width: window.width, text: situation.text, hasVerb: input.hasVerb))
        // The words of a tab are as large as the verb's.
        input.tabsHeight = !situation.hasTabs ? 0 : situation.text == .accessibility ? PadTrayHeights.largeTabs(row: verbRow) : PadTrayHeights.tabs
        input.trayBodyHeight = heights.body(tab: tab, results: content.stage.results, tabs: input.tabsHeight)
        input.numberPadBody = numberPadBody
        input.hasKey = content.stage.hasColourKey && !content.stage.panes.isEmpty
        input.zoomButtons = zoomButtons
        return PadFrameLayout(input)
    }

    private func restingLine(width: CGFloat, text: PadTextClass, hasVerb: Bool) -> CGFloat {
        let isLarge = text == .accessibility, isStacked = isLarge || width < PadMetrics.verbBesideSentenceLeastWidth
        // The headline is held at 40 pt, whose row is 48 pt, the verb at 33 pt with 40 pt.
        return PadTrayHeights.restingLine(width: width, text: text, words: isLarge ? min(48, titleRow) : titleRow + 1 + detailRow,
                                          verb: isStacked && hasVerb ? max(PadMetrics.target, min(40, verbRow) + 2 * PadTrayHeights.verbPadding) : nil)
    }

    private var hasSettings: Bool { content.stage.hasSettings ?? (content.document != nil || !content.stage.panes.isEmpty) }

    private var isSwappable: Bool { PadFrameState.swappable(content.stage.panes.map(\.picture)) != nil }

    /// What the zoom control and Swap take together; nothing without a picture that zooms or two that change places.
    private var zoomButtons: CGSize {
        let zooms = content.stage.panes.contains { !$0.picture.isStill }
        let width = (zooms ? PadMetrics.zoomWidth : 0) + (isSwappable ? PadMetrics.swapWidth : 0)
        return width > 0 ? CGSize(width: width, height: PadMetrics.target) : .zero
    }

    /// Whether the step had a verb when it opened: the picture has made room for it since. One that comes later stands over the picture.
    private var startsWithVerb: Bool {
        if let start, start == PadStepStart(content) { return start.hasVerb }
        return content.verb() != nil
    }

    private func parts(layout: PadFrameLayout, situation: PadSituation, safeTop: CGFloat, moment: PadTrayHeights.Moment) -> some View {
        let stage = content.stage, pictures = stage.panes.map(\.picture)
        let ordered = state.ordered(pictures)
        let arrangement = zoomPlaces.arrange(ordered, keyed: pictures.first?.id, buttons: zoomButtons, step: content.step.wrappedValue,
                                             document: content.document?.name, in: layout)
        let slots = arrangement.slots
        let active = state.activePicture(of: pictures).flatMap { picture in stage.panes.first { $0.id == picture.id } }
        return ZStack(alignment: .topLeading) {
            // A press animates what it changes, inside `withAnimation` where it is taken, so nothing moves when a window opens, turns or is
            // resized. Only the glass moves: a picture that is drawn again at every step of an animation would stutter.
            PadPictures(slots: slots, glassBottom: layout.glassBottom,
                        zoomButtons: layout.hasRoomForZoomButtons ? arrangement.zoomButtons : .zero, panes: stage.panes, activeID: active?.id, state: state, marks: marks,
                        identifierPrefix: content.identifiers.picturePrefix, picture: picture)
                .animation(nil, value: slots)
            PadGround(topFade: safeTop + PadMetrics.topGap)
            // The key goes with the step's main picture, also where that has changed places with the second.
            if layout.key != nil, let main = stage.panes.first, let slot = slots.first(where: { $0.id == main.id }) {
                PadColourKeyPlace(slot: slot, slots: slots, zoom: main.zoom, layout: layout, key: colourKey)
                    .animation(nil, value: slots)
            }
            // Without a picture that zooms there are no buttons, but for Swap between two still ones.
            notice.placed(in: arrangement.notice(in: layout, hasButtons: active != nil || isSwappable), alignment: .bottom)
            if let strip = layout.strip, let tool = stage.tool {
                PadToolStrip(tools: stage.tools, tool: tool, answersShortcuts: stage.answersShortcuts, axis: layout.toolAxis, size: strip.size,
                             identifierPrefix: content.identifiers.toolPrefix)
                    .offset(x: strip.minX, y: strip.minY)
            } else if let tool = stage.tool, stage.answersShortcuts {
                PadToolKeys(tools: stage.tools, tool: tool)
            }
            if layout.hasRoomForZoomButtons {
                PadZoomRow(active: active, pictures: pictures, slots: slots, place: arrangement.zoomButtons, isSwappable: isSwappable,
                           identifiers: content.identifiers, panes: layout.zoomButtons == nil ? stage.panes : [], marks: marks,
                           activate: state.touch) { state.swap(pictures) }
            }
            if let panel = layout.settings {
                PadSettingsPanel(settings: settings, identifier: content.identifiers.settingsPanel)
                    .placed(in: panel)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            PadTray(layout: layout, state: state, situation: situation, resultsKind: stage.results, sentence: content.sentence, verb: content.verb,
                    identifiers: content.identifiers, heights: $heights, moment: moment, results: results, settings: settings)
                // A verb that comes or goes while a keyboard is up; with the keyboard itself it moves anyway.
                .animation(motion, value: layout.isRaised)
            #if os(iOS)
            PadNumberPadLayer(layout: layout, safeTop: safeTop, identifiers: content.identifiers, trayBody: $numberPadBody.animation(motion), scrolling: scrolling)
            #endif
        }
        #if os(iOS)
        .environment(\.numberPadIsThere, true)
        #endif
        .environment(\.padScrolling, scrolling)
    }

    private var motion: Animation? { reducesMotion ? nil : .pad }
}

/// A step of a file as it opened. Equal to another one of the same step and file, whatever its verb.
private struct PadStepStart<StepID: Hashable>: Equatable {
    let step: StepID
    let document: String?
    let hasVerb: Bool

    init(_ content: PadFrameContent<StepID, some Hashable>, hasVerb: Bool = false) {
        step = content.step.wrappedValue
        document = content.document?.name
        self.hasVerb = hasVerb
    }

    static func == (one: Self, other: Self) -> Bool { one.step == other.step && one.document == other.document }
}

/// The step's pictures in their places. With several, the one last touched has a thin outline, and the zoom buttons act on it.
private struct PadPictures<Picture: View>: View {
    let slots: [PadPictureSlot]
    let glassBottom: CGFloat
    let zoomButtons: CGRect
    let panes: [PadPane]
    let activeID: String?
    let state: PadFrameState
    let marks: PadMarkBoard
    let identifierPrefix: String
    let picture: (PadPictureContext) -> Picture
    @Environment(\.colorScheme) private var scheme
    @State private var sizes = PadFittedSizes()

    var body: some View {
        let isLinked = slots.count > 1
        ZStack(alignment: .topLeading) {
            PictureStage.color(in: scheme).accessibilityHidden(true)
            // By identity, not by place: pictures that change places keep their views.
            ForEach(slots) { slot in
                if let pane = panes.first(where: { $0.id == slot.id }) {
                    let context = PadPictureContext(slot: slot, glassBottom: glassBottom, zoomButtons: zoomButtons, zoom: pane.zoom, isActive: slot.id == activeID,
                                                    marks: marks)
                    picture(context)
                        .frame(width: slot.cell.width, height: slot.cell.height)
                        .modifier(PadPictureEdge(context: context, isLinked: isLinked))
                        .contentShape(Rectangle())
                        .modifier(PadTouchNotice { if isLinked, !pane.picture.isStill { state.touch(slot.id) } })
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel(pane.picture.name)
                        .accessibilityIdentifier(identifierPrefix + slot.id)
                        .offset(x: slot.cell.minX, y: slot.cell.minY)
                        .onChange(of: PadFitted(zoom: ObjectIdentifier(pane.zoom), size: slot.fit.size), initial: true) { _, fitted in
                            sizes.picture(pane.zoom, isFittedAt: fitted.size)
                        }
                }
            }
        }
    }
}

/// What `PadFittedSizes` is told: also when another step has another zoom at the same size.
private struct PadFitted: Equatable {
    let zoom: ObjectIdentifier
    let size: CGSize
}

/// The size each picture was last fitted at, kept while another step is open: a zoomed picture keeps its middle when that changes.
private final class PadFittedSizes {
    private var sizes: [ObjectIdentifier: CGSize] = [:]

    func picture(_ zoom: PaneZoomModel, isFittedAt size: CGSize) {
        let old = sizes.updateValue(size, forKey: ObjectIdentifier(zoom))
        guard let old, old != size, size.width > 0, size.height > 0 else { return }
        zoom.update { $0.offset = ZoomPan.clampedOffset(PadPictureLayout.pan($0.offset, from: old, to: size), zoom: $0.zoom, in: size) }
    }
}

/// Swap and the zoom buttons at the picture they act on.
private struct PadZoomRow: View {
    let active: PadPane?
    let pictures: [PadPicture]
    let slots: [PadPictureSlot]
    let place: CGRect
    let isSwappable: Bool
    let identifiers: PadIdentifiers
    /// The pictures the buttons can stand on: none where they have a place in the tool row.
    let panes: [PadPane]
    let marks: PadMarkBoard
    let activate: (PadPicture.ID) -> Void
    let swap: () -> Void
    /// Counts the presses on the buttons. For a moment after one they stay: a zoom that brings a handle under the finger must not hand
    /// the next quick press to the picture.
    @State private var presses = 0
    @State private var isInUse = false

    var body: some View {
        HStack(spacing: 8) {
            if isSwappable {
                PadSwapButton(identifier: identifiers.swap) {
                    pressed()
                    swap()
                }
            }
            if let active, let slot = slots.first(where: { $0.id == active.id }) {
                PadZoomControl(zoom: active.zoom, box: slot.fit.size, pictureName: slots.count > 1 ? active.picture.name : nil,
                               others: pictures.filter { $0.id != active.id && !$0.isStill }, activate: activate, identifiers: identifiers, pressed: pressed)
            }
        }
        .fixedSize()
        .modifier(PadGivesWay(place: place, slots: isInUse ? [] : slots, panes: panes, marks: marks))
        .task(id: presses) {
            guard isInUse, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            isInUse = false
        }
        .placed(in: CGRect(x: 0, y: place.minY, width: place.maxX, height: place.height), alignment: .trailing)
    }

    private func pressed() {
        isInUse = true
        presses += 1
    }
}

/// The zoom buttons where a mark is being drawn or can be taken: hardly there, and touches go through them. Its own view, so a drag re-evaluates
/// nothing else. VoiceOver and the keyboard still reach the buttons.
private struct PadGivesWay: ViewModifier {
    let place: CGRect
    let slots: [PadPictureSlot]
    let panes: [PadPane]
    let marks: PadMarkBoard

    func body(content: Content) -> some View {
        let givesWay = slots.contains { slot in
            let held = marks.marks(on: slot.id)
            // A pinch is followed only while there is something to give way to.
            guard held != PadHeldMarks(), let zoom = panes.first(where: { $0.id == slot.id })?.zoom.state else { return false }
            return held.isHidden(by: place.offsetBy(dx: -slot.cell.minX, dy: -slot.cell.minY),
                                 shown: slot.visible(zoom: zoom.drawZoom, offset: zoom.effectiveOffset).offsetBy(dx: -slot.cell.minX, dy: -slot.cell.minY))
        }
        content
            .opacity(givesWay ? 0.2 : 1)
            .allowsHitTesting(!givesWay)
            .animation(.easeOut(duration: 0.15), value: givesWay)
    }
}

/// The colour key in its place. Its own view, so a pinch moves the key and re-evaluates nothing else.
private struct PadColourKeyPlace<Key: View>: View {
    let slot: PadPictureSlot
    let slots: [PadPictureSlot]
    let zoom: PaneZoomModel
    let layout: PadFrameLayout
    let key: Key

    var body: some View {
        // Its place is one line high at every text size.
        let place = PadPictureLayout.key(above: slot, among: slots, zoom: zoom.state.drawZoom, offset: zoom.state.effectiveOffset, in: layout)
        key.dynamicTypeSize(...DynamicTypeSize.xxxLarge).placed(in: place, alignment: .trailing)
    }
}

/// Round corners and the active outline of one of several pictures, on the part of it that can be seen. Its own view, so a pinch re-evaluates only
/// the edge.
private struct PadPictureEdge: ViewModifier {
    let context: PadPictureContext
    let isLinked: Bool

    func body(content: Content) -> some View {
        let edge = PadPlacedRectangle(rect: isLinked ? context.outline : CGRect(origin: .zero, size: context.size), radius: isLinked ? PadLook.pictureRadius : 0)
        content
            .clipShape(edge)
            .overlay {
                edge.stroke(PadLook.accentLine, lineWidth: 2)
                    .opacity(isLinked && context.isActive ? 1 : 0)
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

private nonisolated extension PadTextClass {
    init(_ size: DynamicTypeSize) { self = size.isAccessibilitySize ? .accessibility : size > .large ? .large : .standard }
}
