import SwiftUI
import ShellControls

/// Two panes side by side with a divider the user drags (mac4DSTEM: the diffraction and real-space panes; the process
/// area's Output and Lineage; macTEM's rooms adopt it as they are touched).
///
/// **Why this is not `HSplitView`** (a launch crash, 2026-09-04). `HSplitView` nested
/// in the `NavigationSplitView` detail is half of a launch crash: with both it
/// and the real panes present the app aborted in AppKit's update-constraints
/// guard ~6 s after launching on the demo fixture, and removing either element
/// removed the crash. Measured, one tree: HSplitView + real panes crashes (and
/// still crashes with every `.frame(minWidth:)` removed, which refuted the
/// first diagnosis); HSplitView + `Color.clear` children survives; `HStack` +
/// real panes survives.
///
/// **What is NOT established is why.** The first written explanation — that
/// `HSplitView` hosts each child in its own `NSHostingView` and loops on a
/// content-derived minimum — was refuted by mac4DSTEM's own shipping code: the
/// old window puts two real scientific panes with
/// explicit minimums inside an `HSplitView` and does not crash. The mechanism
/// that fits every observation, including that one, is the one measured
/// in-process on 2026-09-03: a minimum
/// travelling between a SwiftUI-owned split and its hosted content. The window stacks
/// three such splits — `NavigationSplitView`, `.inspector`, `HSplitView` — and
/// every surviving probe drops it to two. Two probes would separate the two
/// readings and neither has been run; they are named in mac4DSTEM's `open-items.md`.
///
/// The fix is safe under either reading, which is why it landed on an
/// unfinished explanation: a `GeometryReader` reports the proposal and never
/// consults its children, and `.frame(width:)` terminates each pane's
/// minimum, so this view propagates no minimum upward at all. It is also
/// portable — `HSplitView` is macOS-only.
public struct PaneSplit<Leading: View, Trailing: View>: View {
    private let leading: Leading
    private let trailing: Trailing
    private let resizeLabel: String
    private let leadingName: String
    private let minimumPane: CGFloat
    /// Where a double click on the divider puts it back; nil (the default) keeps the divider drag-only, as it always was.
    private let resetFraction: Double?

    /// `storageKey` names the scene-storage slot the divider's position lives
    /// in, so the science split and the process area's split each remember
    /// their own fraction.
    ///
    /// - Parameters:
    ///   - resizeLabel: The divider's VoiceOver label ("Resize the diffraction and real-space panes").
    ///   - leadingName: The leading pane's name in the divider's VoiceOver value ("Diffraction pane" reads "Diffraction
    ///     pane 50 percent").
    ///   - minimumPane: Neither pane is driven below this while there is room for two of them.
    ///   - defaultFraction: The leading pane's share before the user moves the divider (a window that stored nothing).
    ///   - resetsOnDoubleClick: A double click on the divider (and VoiceOver's "Reset" action) puts it back at
    ///     `defaultFraction`. Off by default, so existing splits behave as before (`WorkspaceCentre` turns it on).
    public init(
        storageKey: String = ShellStorageKeys.paneSplitFraction,
        resizeLabel: String = "Resize the panes",
        leadingName: String = "Left pane",
        minimumPane: CGFloat = LayoutPolicy.imagePaneMinimum,
        defaultFraction: Double = 0.5,
        resetsOnDoubleClick: Bool = false,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.leading = leading()
        self.trailing = trailing()
        self.resizeLabel = resizeLabel
        self.leadingName = leadingName
        self.minimumPane = minimumPane
        self.resetFraction = resetsOnDoubleClick ? defaultFraction : nil
        self._storedFraction = SceneStorage(wrappedValue: defaultFraction, storageKey)
    }

    /// The divider's position as a fraction of the usable width. Where a
    /// divider sits is window state, not app state, so it lives in the
    /// scene's own storage: it survives this branch being rebuilt (a load, a
    /// trip to Results) and the window being reopened, and each window keeps
    /// its own. As `@State` it reset to centre on every rebuild — the
    /// `PaneSplit` residual (c) and the first item of mac4DSTEM's UI polish list.
    @SceneStorage private var storedFraction: Double
    @State private var fractionAtDragStart: CGFloat?
    @GestureState private var isDragging = false

    private var fraction: CGFloat {
        get { CGFloat(storedFraction) }
        nonmutating set { storedFraction = Double(newValue) }
    }

    private var dividerWidth: CGFloat { LayoutPolicy.sciencePaneDividerWidth }

    public var body: some View {
        GeometryReader { geometry in
            let usable = max(geometry.size.width - dividerWidth, 1)
            let smallest = Self.smallestFraction(minimumPane: minimumPane, usable: usable)
            let clamped = min(max(fraction, smallest), 1 - smallest)
            let leadingWidth = (usable * clamped).rounded()

            HStack(spacing: 0) {
                leading
                    .frame(width: leadingWidth)
                divider(usable: usable, smallest: smallest)
                trailing
                    .frame(width: usable - leadingWidth)
            }
        }
    }

    /// Science: neither pane is driven below the floor while
    /// there is room for two of them. The clamp lives here, on a
    /// number this view already has, rather than as a minimum the
    /// panes announce upward — announcing one is what the crash was
    /// about. Below 2 x the floor the fraction saturates at 0.5 and
    /// both panes go under it: with 300 pt of container there is no
    /// arrangement that honours a 180 pt floor twice, so the split
    /// divides what it has evenly rather than pretending otherwise.
    nonisolated static func smallestFraction(minimumPane: CGFloat, usable: CGFloat) -> CGFloat {
        min(0.5, minimumPane / usable)
    }

    private func divider(usable: CGFloat, smallest: CGFloat) -> some View {
        Divider()
            .modifier(DividerGrabZone())
            .modifier(ResizePointer(axis: .column))
            // `.global` for the same reason as the infobar's gesture: the
            // divider moves with the drag, and a local translation lags it.
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .updating($isDragging) { _, dragging, _ in dragging = true }
                    .onChanged { value in
                        let start = fractionAtDragStart ?? fraction
                        fractionAtDragStart = start
                        fraction = min(
                            max(start + value.translation.width / usable, smallest),
                            1 - smallest
                        )
                    }
                    .onEnded { _ in fractionAtDragStart = nil }
            )
            // A cancelled drag (a second finger) has no `onEnded`: without this the next one starts from its beginning.
            .onChange(of: isDragging) { _, dragging in if !dragging { fractionAtDragStart = nil } }
            .modifier(DividerReset(fraction: resetFraction) { reset in fraction = CGFloat(reset) })
            .accessibilityLabel(resizeLabel)
            // A route without the mouse: Tab to the divider, then Left/Right; and for
            // VoiceOver an adjustable value, Up/Down on the rotor's adjust. Both move it `DividerNudge.step`.
            .accessibilityValue("\(leadingName) \(Int((min(max(fraction, smallest), 1 - smallest) * 100).rounded())) percent")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: nudge(DividerNudge.step, usable: usable, smallest: smallest)
                case .decrement: nudge(-DividerNudge.step, usable: usable, smallest: smallest)
                @unknown default: break
                }
            }
            // `.activate`: a keyboard-navigation stop only (Full Keyboard Access), never a click target, so dragging the
            // divider leaves focus on the panes and their arrow keys keep working (mac4DSTEM: stepping the scan position).
            .focusable(interactions: .activate)
            .onArrowKey { direction in
                switch direction {
                case .right: nudge(DividerNudge.step, usable: usable, smallest: smallest)
                case .left: nudge(-DividerNudge.step, usable: usable, smallest: smallest)
                default: break
                }
            }
    }

    private func nudge(_ points: CGFloat, usable: CGFloat, smallest: CGFloat) {
        fraction = DividerNudge.paneFraction(from: fraction, by: points, usable: usable, smallest: smallest)
    }
}

/// Where a divider can be taken hold of.
private struct DividerGrabZone: ViewModifier {
    func body(content: Content) -> some View {
        #if os(macOS)
        // The drawn line is 1 pt; the grab zone is the system's 9.
        content.contentShape(
            Rectangle().inset(by: -LayoutPolicy.dividerGrabWidth / 2)
        )
        #else
        // No pointer shows on a touch screen that the line moves, so a handle does. Above the trailing pane, which would take the touches
        // on its half of the zone.
        content
            .overlay {
                Capsule().fill(.secondary)
                    .frame(width: LayoutPolicy.dividerHandleSize.width, height: LayoutPolicy.dividerHandleSize.height)
            }
            .contentShape(DividerTouchZone())
            .zIndex(1)
        #endif
    }
}

#if !os(macOS)
/// A narrow band along the line, wide around the handle at its middle.
struct DividerTouchZone: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        let line = LayoutPolicy.touchDividerGrabWidth, handle = LayoutPolicy.dividerHandleZone
        var path = Path(CGRect(x: rect.midX - line / 2, y: rect.minY, width: line, height: rect.height))
        path.addRect(CGRect(x: rect.midX - handle.width / 2, y: rect.midY - handle.height / 2, width: handle.width, height: handle.height))
        return path
    }
}
#endif

/// A double click on a divider puts it back at its default, and VoiceOver gets the same as a named action ("Reset").
/// With no default the divider is left exactly as it was: no gesture, no action.
struct DividerReset: ViewModifier {
    let fraction: Double?
    let apply: (Double) -> Void

    func body(content: Content) -> some View {
        if let fraction {
            content
                .simultaneousGesture(TapGesture(count: 2).onEnded { apply(fraction) })
                .accessibilityAction(named: "Reset") { apply(fraction) }
        } else {
            content
        }
    }
}

/// The resize cursor over a divider. `.column` is the pane split's
/// left–right pair; `.row` is the infobar's up–down pair — the bar is
/// draggable over its whole width and needs a cursor that says so

struct ResizePointer: ViewModifier {
    enum Axis { case column, row }
    let axis: Axis

    func body(content: Content) -> some View {
        #if os(macOS)
        switch axis {
        case .column: content.pointerStyle(.columnResize)
        case .row: content.pointerStyle(.rowResize)
        }
        #else
        content   // iPadOS draws no resize pointer; the divider's handle says it moves
        #endif
    }
}

/// A process pane's header row: its name at the left, its one action at the right. Both apps' Output panes (and
/// mac4DSTEM's Lineage pane) put this at their top.
public struct ProcessPaneHeader<Action: View>: View {
    private let title: String
    private let action: Action

    public init(title: String, @ViewBuilder action: () -> Action) {
        self.title = title
        self.action = action()
    }

    public var body: some View {
        HStack(spacing: LayoutPolicy.inspectorRowSpacing) {
            Text(title)
                .font(.callout.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            action
        }
        .controlSize(LayoutPolicy.stripControlSize)
        .padding(.horizontal, LayoutPolicy.infobarHorizontalPadding)
        .frame(height: LayoutPolicy.bottomTabBarHeight)
        .overlay(alignment: .bottom) { Divider() }
    }
}
