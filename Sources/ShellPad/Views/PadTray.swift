//
//  PadTray.swift
//  Role: the bottom line and, under it when it is open, the step's results or its settings. It follows a finger that drags it up or down.
//

import ShellControls
import SwiftUI

struct PadTray<Results: View, Settings: View>: View {
    let layout: PadFrameLayout
    let state: PadFrameState
    let situation: PadSituation
    let resultsKind: PadResults
    let sentence: () -> PadSentence
    let verb: () -> PadVerb?
    let identifiers: PadIdentifiers
    @Binding var heights: PadTrayHeights
    let moment: PadTrayHeights.Moment
    let results: Results
    let settings: Settings
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    /// The finger's way since it began to drag the line; nil without one.
    @GestureState(resetTransaction: Transaction(animation: .pad)) private var drag: CGFloat?

    var body: some View {
        let isOpen = state.showsTray(in: situation), isBodyShown = isOpen || drag != nil
        let shape = RoundedRectangle(cornerRadius: PadLook.trayRadius, style: .continuous)
        let height = drag.map { PadTrayDrag.height(isOpen: isOpen, translation: $0, closed: layout.closedTrayHeight, open: layout.openTrayHeight) }
            ?? layout.tray.height
        VStack(spacing: 0) {
            PadBottomLine(content: sentence, verb: verb, identifiers: identifiers, isOpen: isOpen, canOpen: situation.canOpenTray,
                          isNarrow: situation.window.width < PadMetrics.verbBesideSentenceLeastWidth, height: drag == nil ? layout.lineHeight : layout.lineHeight(inTray: height),
                          moment: moment, measured: { heights.measure(line: $0.height, hasVerb: $0.hasVerb, at: $0.moment) }) {
                withAnimation(motion) { state.toggleTray(in: situation) }
            }
            .highPriorityGesture(pull(isOpen: isOpen), isEnabled: situation.canOpenTray)
            if isBodyShown {
                content
                    .frame(height: max(0, layout.openTrayHeight - layout.openLineHeight), alignment: .top)
                    .transition(.opacity)
            }
        }
        .frame(width: layout.tray.width, height: height, alignment: .top)
        .overlay(alignment: .top) {
            Capsule().fill(.tertiary).frame(width: 36, height: 5).padding(.top, 5)
                .opacity(isBodyShown ? 1 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .clipShape(shape)
        .padSurface(shape, isDense: isBodyShown)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifiers.tray)
        .accessibilityAction(.escape) { withAnimation(motion) { state.setTray(open: false, in: situation) } }
        .offset(x: layout.tray.minX, y: layout.tray.maxY - height)
        // Also the way back of a line that was let go, whose animation is fixed above.
        .transaction { if reducesMotion { $0.animation = nil } }
    }

    private func pull(isOpen: Bool) -> some Gesture {
        // Global, because the line moves under the finger.
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($drag) { value, drag, _ in drag = value.translation.height }
            .onEnded { value in
                let open = PadTrayDrag.endsOpen(isOpen: isOpen, translation: value.translation.height, velocity: value.velocity.height)
                if open != isOpen { withAnimation(motion) { state.setTray(open: open, in: situation) } }
            }
    }

    // MARK: Under the line

    private var content: some View {
        VStack(spacing: 0) {
            if situation.hasTabs {
                SegmentedPicker(label: "Tray", items: [(PadTrayTab.results, .title("Results")), (.settings, .title("Settings"))], selection: tab)
                    .environment(\.roomyControls, true)
                    .accessibilityIdentifier(identifiers.trayTabs)
                    .padding(.horizontal, 16)
                    .frame(height: PadTrayHeights.tabs, alignment: .top)
            }
            switch state.tab(in: situation) {
            case .settings:
                PadSettingsContent(settings: settings, detail: situation.hasTabs ? nil : hiddenDetail, moment: moment) { measured in
                    settle(measured, of: .settings)
                }
            case .results where resultsKind == .filling:
                VStack(alignment: .leading, spacing: 8) {
                    if let hiddenDetail { PadSentenceDetail(detail: hiddenDetail) }
                    results.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, PadTrayHeights.bottomPadding)
            case .results:
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 8) {
                        if let hiddenDetail { PadSentenceDetail(detail: hiddenDetail) }
                        results
                    }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .onGeometryChange(for: PadMeasured.self) { [moment] proxy in PadMeasured(height: proxy.size.height, moment: moment) }
                            action: { settle($0, of: .results) }
                        .padding(.bottom, PadTrayHeights.bottomPadding)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    /// The sentence's second words where the line has no room for them.
    private var hiddenDetail: String? {
        guard situation.text == .accessibility else { return nil }
        let sentence = sentence()
        return sentence.showsDetail(atAccessibilitySize: true) ? nil : sentence.detail
    }

    private var tab: Binding<PadTrayTab> { Binding(get: { state.tab(in: situation) }, set: { tab in withAnimation(motion) { state.show(tab) } }) }

    private var motion: Animation? { reducesMotion ? nil : .pad }

    /// A height that is known only now that its content is there: the opening tray goes on to it instead of jumping.
    private func settle(_ measured: PadMeasured, of tab: PadTrayTab) {
        withAnimation(motion) { heights.measure(measured.height, of: tab, at: measured.moment) }
    }
}

/// A height with its moment, so it is reported again when only the moment has changed.
nonisolated struct PadMeasured: Equatable, Sendable {
    let height: CGFloat
    let moment: PadTrayHeights.Moment
    /// Whether the bottom line had a verb then.
    var hasVerb = false
}
