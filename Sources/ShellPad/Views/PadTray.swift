//
//  PadTray.swift
//  Role: the bottom line and, under it when it is open, the step's results or its settings. It follows a finger that drags it up or down.
//

import ShellControls
import ShellInspector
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
        // Over the picture and the zoom buttons, words need the denser ground.
        .padSurface(shape, isDense: isBodyShown || layout.isRaised)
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
                Group {
                    if situation.text == .accessibility {
                        PadLargeTabs(tab: tab)
                    } else {
                        SegmentedPicker(label: "Tray", items: PadTrayTab.allCases.map { ($0, .title($0.title)) }, selection: tab)
                            .environment(\.roomyControls, true)
                    }
                }
                .accessibilityIdentifier(identifiers.trayTabs)
                .padding(.horizontal, 16)
                .frame(height: layout.tabsHeight, alignment: .top)
            }
            switch state.tab(in: situation) {
            case .settings:
                PadSettingsContent(settings: settings, detail: situation.hasTabs ? nil : hiddenDetail, moment: moment) { measured in
                    settle(measured, of: .settings)
                }
            case .results where resultsKind == .filling:
                // The words over a plot can take all the room at the largest text: the plot keeps its least height, and the two scroll. One
                // tree for every text size, so the plot keeps what a person did in it.
                ScrollView(.vertical) {
                    PadFillingLayout(height: layout.plotHeight) {
                        VStack(spacing: 0) { if let hiddenDetail { PadSentenceDetail(detail: hiddenDetail).padding(.bottom, 8) } }
                        // One view, however many the app gives.
                        VStack(alignment: .leading, spacing: 8) { results }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, PadTrayHeights.bottomPadding)
                }
                .scrollBounceBehavior(.basedOnSize)
                // Without the words it fits, and a drag belongs to the plot.
                .scrollDisabled(hiddenDetail == nil)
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
        // Results are data on glass too.
        .environment(\.inspectorLegibility, .high)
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

/// The tray's tabs at the accessibility sizes, where the system's segmented control keeps its small words. Side by side in every window: the words
/// shrink a little in the narrowest, which still leaves them larger than the smallest of these sizes, and a second row would take the
/// height of the results.
private struct PadLargeTabs: View {
    @Binding var tab: PadTrayTab

    var body: some View {
        HStack(spacing: 8) {
            ForEach(PadTrayTab.allCases) { item in
                let shape = RoundedRectangle(cornerRadius: 14, style: .continuous), isShown = item == tab
                Button { tab = item } label: {
                    Text(verbatim: item.title)
                        .font(.body.weight(isShown ? .semibold : .regular))
                        .dynamicTypeSize(...PadLook.largestTitle)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.primary.opacity(isShown ? 0.16 : 0.05), in: shape)
                        .contentShape(shape)
                }
                .buttonStyle(.plain)
                .padPointer()
                .accessibilityAddTraits(isShown ? .isSelected : [])
            }
        }
        .padding(.bottom, PadTrayHeights.tabGap)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tray")
    }
}

/// Words, which may be none, over a plot, as two views: the plot takes what they leave of `height`, under words never less than it can be read at.
struct PadFillingLayout: Layout {
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.map { $0.isFinite ? max(0, $0) : 0 } ?? 0
        guard subviews.count == 2 else { return CGSize(width: width, height: height) }
        let words = subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        return CGSize(width: width, height: words + PadTrayHeights.plot(in: height, under: words))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let inner = ProposedViewSize(width: bounds.width, height: nil), words = subviews[0].sizeThatFits(inner).height
        subviews[0].place(at: bounds.origin, proposal: inner)
        subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.minY + words),
                          proposal: ProposedViewSize(width: bounds.width, height: PadTrayHeights.plot(in: height, under: words)))
    }
}

/// A height with its moment, so it is reported again when only the moment has changed.
nonisolated struct PadMeasured: Equatable, Sendable {
    let height: CGFloat
    let moment: PadTrayHeights.Moment
    /// Whether the bottom line had a verb then.
    var hasVerb = false
}
