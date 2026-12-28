//
//  PadTray.swift
//  Role: the bottom line and, under it when it is open, the step's results or its settings. It follows a finger that drags it up or down.
//

import ShellControls
import SwiftUI

/// What the frame has measured of the tray's content, so the open tray is as high as what it shows.
struct PadTrayHeights: Equatable {
    var line = PadMetrics.lineHeight
    var results: CGFloat?
    var settings: CGFloat?

    static let tabs: CGFloat = 56
    static let bottomPadding: CGFloat = 16

    /// The height the tray would like; nil for all it may have.
    func natural(tab: PadTrayTab, results kind: PadResults, hasTabs: Bool) -> CGFloat? {
        let body: CGFloat? = tab == .settings ? settings : kind == .fitting ? results : nil
        return body.map { line + (hasTabs ? Self.tabs : 0) + $0 + Self.bottomPadding }
    }
}

struct PadTray<Results: View, Settings: View>: View {
    let layout: PadFrameLayout
    let state: PadFrameState
    let situation: PadSituation
    let resultsKind: PadResults
    let sentence: () -> PadSentence
    let verb: () -> PadVerb?
    let identifiers: PadIdentifiers
    @Binding var heights: PadTrayHeights
    let results: Results
    let settings: Settings
    /// The finger's way since it began to drag the line; nil without one.
    @GestureState(resetTransaction: Transaction(animation: .snappy(duration: 0.3))) private var drag: CGFloat?

    var body: some View {
        let isOpen = state.showsTray(in: situation), isBodyShown = isOpen || drag != nil
        let shape = RoundedRectangle(cornerRadius: PadLook.trayRadius, style: .continuous)
        let height = drag.map { PadTrayDrag.height(isOpen: isOpen, translation: $0, closed: layout.closedTrayHeight, open: layout.openTrayHeight) }
            ?? layout.tray.height
        VStack(spacing: 0) {
            PadBottomLine(content: sentence, verb: verb, identifiers: identifiers, isOpen: isOpen, canOpen: situation.canOpenTray) {
                state.toggleTray(in: situation)
            }
            // At its own height, not the tray's: that follows this one.
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights.line = $0 }
            .highPriorityGesture(pull(isOpen: isOpen), isEnabled: situation.canOpenTray)
            if isBodyShown {
                content
                    .frame(height: max(0, layout.openTrayHeight - layout.closedTrayHeight), alignment: .top)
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
        .accessibilityAction(.escape) { state.setTray(open: false, in: situation) }
        .offset(x: layout.tray.minX, y: layout.tray.maxY - height)
    }

    private func pull(isOpen: Bool) -> some Gesture {
        // Global, because the line moves under the finger.
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($drag) { value, drag, _ in drag = value.translation.height }
            .onEnded { value in
                let open = PadTrayDrag.endsOpen(isOpen: isOpen, translation: value.translation.height, velocity: value.velocity.height)
                if open != isOpen { state.setTray(open: open, in: situation) }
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
                PadSettingsContent(settings: settings) { heights.settings = $0 }
            case .results where resultsKind == .filling:
                results
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.bottom, PadTrayHeights.bottomPadding)
            case .results:
                ScrollView(.vertical) {
                    results
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights.results = $0 }
                        .padding(.bottom, PadTrayHeights.bottomPadding)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    private var tab: Binding<PadTrayTab> { Binding(get: { state.tab(in: situation) }, set: { state.show($0) }) }
}
