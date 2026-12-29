//
//  PaneDivider.swift
//  Role: the line between the panes of `VerticalPaneSplit` and `HorizontalPaneSplit`, dragged, moved by the arrow keys and adjusted by
//        VoiceOver. On iPad it shows a handle, as `PaneSplit`'s does: no pointer says there that the line moves.
//

import ShellControls
import ShellLayout
import SwiftUI

/// Where the divider stands: the first pane's share of the points both panes have together. Pure, so a test holds it.
nonisolated enum PaneShare {
    typealias Limits = (smallest: CGFloat, largest: CGFloat)

    static func clamped(_ share: CGFloat, to limits: Limits) -> CGFloat { min(max(share, limits.smallest), limits.largest) }

    /// The share after the divider went `points` from where it is drawn: a stored share outside the limits (the window shrank since)
    /// counts as the limit it is drawn at, so the divider follows the finger from the first point.
    static func moved(_ share: CGFloat, by points: CGFloat, usable: CGFloat, limits: Limits) -> CGFloat {
        guard usable > 0 else { return share }
        return clamped(clamped(share, to: limits) + points / usable, to: limits)
    }

    static func percent(_ share: CGFloat, limits: Limits) -> Int { Int((clamped(share, to: limits) * 100).rounded()) }
}

struct PaneDivider: View {
    nonisolated enum Panes { case sideBySide, stacked }

    let panes: Panes
    /// The divider's VoiceOver label, and the first pane's name in its value.
    let resizeLabel: String
    let firstPane: String
    let usable: CGFloat
    let limits: PaneShare.Limits
    @Binding var share: CGFloat

    @State private var shareAtStart: CGFloat?
    @GestureState private var isDragging = false

    var body: some View {
        Divider()
            .modifier(PaneDividerTarget(panes: panes))
            // `.global`: the divider moves with the drag, and a local translation lags it.
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .updating($isDragging) { _, dragging, _ in dragging = true }
                    .onChanged { value in
                        let start = shareAtStart ?? share
                        shareAtStart = start
                        let points = panes == .stacked ? value.translation.height : value.translation.width
                        share = PaneShare.moved(start, by: points, usable: usable, limits: limits)
                    }
                    .onEnded { _ in shareAtStart = nil }
            )
            // A drag the system takes away (iPad) has no `onEnded`; the next one would start where this one did.
            .onChange(of: isDragging) { _, dragging in if !dragging { shareAtStart = nil } }
            .accessibilityLabel(resizeLabel)
            .accessibilityValue("\(firstPane) \(PaneShare.percent(share, limits: limits)) percent")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: nudge(DividerNudge.step)
                case .decrement: nudge(-DividerNudge.step)
                @unknown default: break
                }
            }
            .focusable(interactions: .activate)
            .onArrowKey { key in
                switch (panes, key) {
                case (.sideBySide, .right), (.stacked, .down): nudge(DividerNudge.step)
                case (.sideBySide, .left), (.stacked, .up): nudge(-DividerNudge.step)
                default: break
                }
            }
    }

    private func nudge(_ points: CGFloat) { share = PaneShare.moved(share, by: points, usable: usable, limits: limits) }
}

/// Where the divider can be taken hold of, and what shows that it can.
private struct PaneDividerTarget: ViewModifier {
    let panes: PaneDivider.Panes

    func body(content: Content) -> some View {
        #if os(macOS)
        // The drawn line is 1 pt; the grab zone is the system's 9.
        content
            .contentShape(Rectangle().inset(by: -LayoutPolicy.dividerGrabWidth / 2))
            .pointerStyle(panes == .stacked ? .rowResize : .columnResize)
        #else
        let handle = PaneDividerZone.handleSize(panes)
        // Above the second pane, which would take the touches on its half of the zone.
        content
            .overlay { Capsule().fill(.secondary).frame(width: handle.width, height: handle.height) }
            .contentShape(PaneDividerZone(panes: panes))
            .hoverEffect(.highlight)
            .zIndex(1)
        #endif
    }
}

/// The divider's zone under a finger, with the measures of `PaneSplit`'s: a band along the line narrow enough to leave the panes'
/// own drags alone, and around the handle in its middle a zone of 44 by 100 pt.
nonisolated struct PaneDividerZone: Shape {
    static let band: CGFloat = 20
    static let handleZone = CGSize(width: 44, height: 100)

    let panes: PaneDivider.Panes

    static func handleSize(_ panes: PaneDivider.Panes) -> CGSize {
        panes == .stacked ? CGSize(width: 40, height: 5) : CGSize(width: 5, height: 40)
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for zone in Self.rects(panes, in: rect) { path.addRect(zone) }
        return path
    }

    static func rects(_ panes: PaneDivider.Panes, in rect: CGRect) -> [CGRect] {
        switch panes {
        case .sideBySide:
            [CGRect(x: rect.midX - band / 2, y: rect.minY, width: band, height: rect.height),
             CGRect(x: rect.midX - handleZone.width / 2, y: rect.midY - handleZone.height / 2, width: handleZone.width, height: handleZone.height)]
        case .stacked:
            [CGRect(x: rect.minX, y: rect.midY - band / 2, width: rect.width, height: band),
             CGRect(x: rect.midX - handleZone.height / 2, y: rect.midY - handleZone.width / 2, width: handleZone.height, height: handleZone.width)]
        }
    }
}
