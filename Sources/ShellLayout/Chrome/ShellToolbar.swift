import Foundation
import ShellInspector
import SwiftUI

/// The window toolbar, Xcode's arrangement: the activity display in the
/// centre, never a button (the 2026-09-04 "C…" trap); at the trailing edge the room's verb, a fixed gap, the utility
/// icons, then the document menu; the inspector's own toggle comes after, from `WorkspaceInspectorFrame`. Always
/// there, so the analysis runs with both side panels hidden and the data at full size.
///
/// Declare it on the detail column (`ShellWindow` does).
///
/// **The steps slot** (EMSuiteUI#298) is opt-in: an app that names its file's steps passes `steps:` (a `ToolbarSteps`) and
/// they sit at the leading edge, after the sidebar toggle where there is one. An app that passes none gets no item there,
/// and its toolbar is what it was.
public struct ShellToolbar<Steps: View, Display: View, Verb: View, Utility: ToolbarContent, DocumentMenu: View>: ToolbarContent {
    private let steps: Steps
    private let display: Display
    private let verb: Verb
    private let utility: Utility
    private let documentMenu: DocumentMenu

    /// - Parameters:
    ///   - display: The centre (`ToolbarRunDisplay`).
    ///   - verb: The room's one verb (`PrimaryActionButton`); Stop takes its place while a run is in flight.
    ///   - utility: The utility icons, each its own toolbar item so each overflows on its own when the window
    ///     narrows; the app gives each `.primaryAction` placement and `.visibilityPriority(.low)` (mac4DSTEM: Save to
    ///     Session, Reveal in Finder; macTEM: none today).
    ///   - documentMenu: The one menu: mac4DSTEM's Dataset, macTEM's open files and Open.
    ///   - steps: The steps of the file in front (`ToolbarSteps`), at the leading edge.
    public init(
        @ViewBuilder steps: () -> Steps,
        @ViewBuilder display: () -> Display,
        @ViewBuilder verb: () -> Verb,
        @ToolbarContentBuilder utility: () -> Utility,
        @ViewBuilder documentMenu: () -> DocumentMenu
    ) {
        self.steps = steps()
        self.display = display()
        self.verb = verb()
        self.utility = utility()
        self.documentMenu = documentMenu()
    }

    public var body: some ToolbarContent {
        // Only an app that passed steps gets the item: an empty item would still take a place beside the sidebar toggle.
        if Steps.self != EmptyView.self {
            ToolbarItem(placement: .navigation) {
                steps
            }
        }
        ToolbarItem(placement: .principal) {
            display
        }
        // The flexible spacer alone did NOT hold these items at the trailing
        // edge once the title was removed (two captures, 2026-09-22, with
        // `.automatic` and `.primaryAction` placement); declaring the toolbar
        // on the detail column did (see `ShellWindow`). The spacer stays as
        // the new toolbar model's own separator between the centre display
        // and this group.
        ToolbarSpacer(.flexible, placement: .primaryAction)
        // The room's verb heads the trailing group, beside the actions on
        // its result and under the inspector where its parameters are set
        // (parameters of the current workspace live on the
        // right). `visibilityPriority` says what overflows first when the
        // window narrows: the verb and the document menu stay, the utility
        // icons go into the overflow menu.
        ToolbarItem(placement: .primaryAction) {
            verb
        }
        .highVisibilityPriority()
        // The text-labelled verb sat flush against the icon buttons beside it; a fixed gap sets it apart as the
        // room's one verb (HIG, Toolbars: group items by function).
        ToolbarSpacer(.fixed, placement: .primaryAction)
        utility
        ToolbarItem(placement: .primaryAction) {
            documentMenu
        }
        .highVisibilityPriority()
        // No inspector toggle here: it is the inspector's own (`WorkspaceInspectorFrame`).
    }
}

extension ToolbarItem {
    /// `visibilityPriority(.high)` where the SDK and the OS have it. It is in Xcode 27's SwiftUI (Swift 6.4) only, for
    /// macOS 26.1 and newer; Xcode 26.6 (Swift 6.3, the macos-26 runner the apps' CI uses) has no such member, and the
    /// package deploys to macOS 26.0, so both call sites go through here. Delete the compiler guard once every CI builds
    /// with Xcode 27, and the availability check once the package deploys to macOS 26.1.
    @ToolbarContentBuilder
    func highVisibilityPriority() -> some ToolbarContent {
        #if compiler(>=6.4)
        if #available(macOS 26.1, *) {
            visibilityPriority(.high)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

/// The utility slot of an app with no utility icons yet (macTEM). Draws nothing and takes no toolbar space.
public struct NoToolbarItems: ToolbarContent {
    public init() {}

    private var never: Bool { false }

    public var body: some ToolbarContent {
        if never {
            ToolbarItem(placement: .primaryAction) { EmptyView() }
        }
    }
}

extension ShellToolbar where Steps == EmptyView {
    /// The toolbar without steps, as it was before the slot (4DSTEM Studio).
    public init(
        @ViewBuilder display: () -> Display,
        @ViewBuilder verb: () -> Verb,
        @ToolbarContentBuilder utility: () -> Utility,
        @ViewBuilder documentMenu: () -> DocumentMenu
    ) {
        self.steps = EmptyView()
        self.display = display()
        self.verb = verb()
        self.utility = utility()
        self.documentMenu = documentMenu()
    }
}

extension ShellToolbar where Steps == EmptyView, Utility == NoToolbarItems {
    public init(@ViewBuilder display: () -> Display, @ViewBuilder verb: () -> Verb, @ViewBuilder documentMenu: () -> DocumentMenu) {
        self.steps = EmptyView()
        self.display = display()
        self.verb = verb()
        self.utility = NoToolbarItems()
        self.documentMenu = documentMenu()
    }
}

extension ShellToolbar where Utility == NoToolbarItems {
    /// Steps and no utility icons (Electron Microscopy Studio).
    public init(@ViewBuilder steps: () -> Steps, @ViewBuilder display: () -> Display, @ViewBuilder verb: () -> Verb,
                @ViewBuilder documentMenu: () -> DocumentMenu) {
        self.steps = steps()
        self.display = display()
        self.verb = verb()
        self.utility = NoToolbarItems()
        self.documentMenu = documentMenu()
    }
}

/// One step of a file: what the switch selects and the words on its segment.
public nonisolated struct ToolbarStep<ID: Hashable & Sendable>: Identifiable, Hashable, Sendable {
    public let id: ID
    public let title: String

    public init(_ id: ID, _ title: String) {
        self.id = id
        self.title = title
    }
}

/// The steps of the file in front, for the toolbar's steps slot (EMSuiteUI#298): a segmented switch with every step's whole
/// title, and one pop-up menu with the same choices where the switch does not fit. In the roomy density
/// (`inspectorDensity`) the control is the largest size and at least 44 pt high.
public struct ToolbarSteps<ID: Hashable & Sendable>: View {
    private let label: String
    private let steps: [ToolbarStep<ID>]
    @Binding private var selection: ID
    @Environment(\.inspectorDensity) private var density
    @Environment(\.controlSize) private var inheritedControlSize

    /// - Parameter label: What VoiceOver calls the control ("Step"); never drawn.
    public init(_ label: String = "Step", steps: [ToolbarStep<ID>], selection: Binding<ID>) {
        self.label = label
        self.steps = steps
        self._selection = selection
    }

    public var body: some View {
        // Each arrangement at its own ideal width: the first that fits is shown, so a title is never cut.
        ViewThatFits(in: .horizontal) {
            picker.pickerStyle(.segmented).fixedSize()
            picker.pickerStyle(.menu).fixedSize()
        }
        .controlSize(density == .roomy ? .extraLarge : inheritedControlSize)
        .frame(minHeight: density.minRowHeight)
        .accessibilityIdentifier("toolbar.steps")
    }

    private var picker: some View {
        Picker(label, selection: $selection) {
            ForEach(steps) { step in
                Text(step.title).tag(step.id)
            }
        }
        .labelsHidden()
        .accessibilityLabel(label)
    }
}

/// What the toolbar's centre shows, as plain values the app builds from its own state.
public enum ToolbarDisplayState {
    /// The document, the room, and one more fact, on one line, middle-truncating. `detail` is ready text ("144
    /// positions", "256 × 256 px"): how a size is worded belongs to the app's document, not the shell. `help` is the
    /// full path, shown on hover.
    case idle(file: String, room: String, detail: String, help: String?)
    /// A run is in flight: its name, and the clock. `metrics` is asked once a second with the current date (the
    /// display ticks itself) and answers the elapsed time and, once the run can estimate one, the ETA; nil before
    /// the run has measured anything. The bar, the counts, the rate and Stop are the infobar's — one progress bar on
    /// screen, never two (mac4DSTEM 010) — so a determinate `progress` only reaches VoiceOver, as the value.
    case busy(operation: String, progress: Double?, metrics: (Date) -> (elapsed: TimeInterval, eta: TimeInterval?)?)
}

/// How the toolbar's display is worded, in one place, tested.
public nonisolated enum ToolbarDisplayFormat {
    /// "Demo.h5 · Prepare · 144 positions" — the file first (it is the
    /// window's subject), the room, then the size.
    public static func idle(file: String, room: String, detail: String) -> String {
        "\(file) · \(room) · \(detail)"
    }

    /// The idle line at each length, longest first: the whole line, then the detail's " · " parts dropped from its end one at a
    /// time, then the file and the room alone. The display shows the first that fits, so a narrow toolbar loses the last facts
    /// whole and never cuts a word mid-way ("863…nts", EMSuite/Electron-Microscopy-Studio#1090); only the last level truncates.
    public static func idleLevels(file: String, room: String, detail: String) -> [String] {
        let parts = detail.components(separatedBy: " · ").filter { !$0.isEmpty }
        var out: [String] = []
        for kept in stride(from: parts.count, through: 0, by: -1) {
            let head = "\(file) · \(room)"
            out.append(kept == 0 ? head : head + " · " + parts.prefix(kept).joined(separator: " · "))
        }
        return out
    }

    /// The running line: the operation, then elapsed (and ETA once known), "Virtual detector · 0:53". An ETA the run
    /// cannot yet estimate is absent, never invented.
    public static func busy(operation: String, elapsed: TimeInterval?, eta: TimeInterval?) -> String {
        guard let elapsed else { return operation }
        return operation + " · " + OperationMetricsFormat.line(elapsed: elapsed, eta: eta)
    }

    /// One tick of the busy line: the drawn text and what VoiceOver and UI tests read, from one `metrics` reading
    /// at one date, so the spoken clock can never lag the drawn one.
    static func busyTick(
        operation: String, progress: Double?,
        metrics: (Date) -> (elapsed: TimeInterval, eta: TimeInterval?)?, at date: Date
    ) -> BusyTick {
        let reading = metrics(date)
        let text = busy(operation: operation, elapsed: reading?.elapsed, eta: reading?.eta)
        return BusyTick(text: text, accessibilityLabel: text,
                        accessibilityValue: OperationMetricsFormat.percent(progress))
    }
}

/// The busy line at one tick (`ToolbarDisplayFormat.busyTick`).
nonisolated struct BusyTick: Equatable {
    let text: String
    let accessibilityLabel: String
    let accessibilityValue: String
}

/// The toolbar's centre — Xcode's activity viewer (the document's
/// name and the current process belong in the toolbar).
/// Idle: the file, the room and one fact (the size), one line, middle-truncating.
/// Busy: the running operation and its elapsed time (and ETA when the app supplies one), ticking once a
/// second. A display, never a button, in a bounded width
/// (`LayoutPolicy.toolbarDisplayWidth`) so a ticking string never reflows the
/// toolbar. The app passes nil when there is no document, or while it is still loading, like every room action.
public struct ToolbarRunDisplay: View {
    private let state: ToolbarDisplayState?

    public init(_ state: ToolbarDisplayState?) {
        self.state = state
    }

    public var body: some View {
        if let state {
            Group {
                switch state {
                case let .idle(file, room, detail, help):
                    let levels = ToolbarDisplayFormat.idleLevels(file: file, room: room, detail: detail)
                    let whole = ToolbarDisplayFormat.idle(file: file, room: room, detail: detail)
                    ViewThatFits(in: .horizontal) {
                        ForEach(levels.indices, id: \.self) { i in
                            Text(levels[i]).lineLimit(1).truncationMode(.middle)
                        }
                    }
                    .font(.subheadline)
                    // The whole line on hover where a part was left out; the path where the app gives one.
                    .help(help ?? whole)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(whole)
                    .accessibilityIdentifier("toolbar.display.idle")
                case let .busy(operation, progress, metrics):
                    busy(operation: operation, progress: progress, metrics: metrics)
                }
            }
            // No constant ideal: at a constant 380 the toolbar dropped the
            // display below ~1000 pt and the actions jumped leading
            // (measured 2026-09-22). The toolbar is not split content, so
            // the constraint-loop rule does not bind here; the busy line's
            // monospaced digits change its width only when a digit is added.
            .frame(minWidth: LayoutPolicy.toolbarDisplayMinimumWidth,
                   maxWidth: LayoutPolicy.toolbarDisplayWidth)
            // Outside the frame, so the system's capsule gets room around
            // the text rather than hugging it (owner decision, on a real
            // cube).
            .padding(.horizontal, LayoutPolicy.toolbarDisplayPadding)
        }
    }

    private func busy(
        operation: String, progress: Double?,
        metrics: @escaping (Date) -> (elapsed: TimeInterval, eta: TimeInterval?)?
    ) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let reading = metrics(context.date)
            // One tick from that same reading gives the spoken label and value (`liveAccessibilityText`: SwiftUI kept the first
            // second's label otherwise).
            let tick = ToolbarDisplayFormat.busyTick(
                operation: operation, progress: progress, metrics: { _ in reading }, at: context.date)
            // The clock sits in a slot of constant width (`LayoutPolicy.operationReadoutWidth`), so a ticking digit never moves the
            // operation's name; the name truncates first.
            HStack(spacing: 0) {
                Text(operation)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let reading {
                    Text(verbatim: " · ").fixedSize()
                    Text(OperationMetricsFormat.line(elapsed: reading.elapsed, eta: reading.eta))
                        .lineLimit(1)
                        .frame(width: Self.metricsWidth, alignment: .leading)
                }
            }
            .font(Self.busyFont)
            .liveAccessibilityText(label: tick.accessibilityLabel, value: tick.accessibilityValue,
                                   identifier: "toolbar.display.busy")
        }
    }

    /// The busy line's font: the toolbar's subheadline with monospaced digits. `operationReadoutWidth` is measured in it.
    static let busyFont = Font.subheadline.monospacedDigit()
    /// The width of the elapsed · ETA slot.
    nonisolated static let metricsWidth = LayoutPolicy.operationReadoutWidth
}
