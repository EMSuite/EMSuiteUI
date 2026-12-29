import ShellControls
import SwiftUI

/// What a row's setting means, in the row's own words (EMSuiteUI#322). A pointer reads it on hover; a finger has no hover, so in
/// the roomy density the row's label opens it. The app writes the text once, as the row's `help`. A text that comes and goes is an empty
/// string while there is none, not nil: from nil to a text the row is built anew, and a field in it loses the focus, a slider its drag.
nonisolated enum InspectorHelp {
    /// The widest the text is set in its popover.
    static let popoverWidth: CGFloat = 280

    /// The text a row shows: none when the app gave none, or only blanks.
    static func text(_ help: String?) -> String? {
        guard let help, !help.allSatisfy(\.isWhitespace) else { return nil }
        return help
    }

    /// Whether the label opens the text. In `.regular` it never does: the row stays as it was, with the text on hover.
    static func opens(_ help: String?, density: InspectorDensity) -> Bool {
        density == .roomy && text(help) != nil
    }

    static func buttonName(_ label: String) -> String { "About \(label)" }
}

/// A row's label. With a help text and in `.roomy` it carries an `info.circle` and a press on it opens the text; otherwise it is the
/// text it always was. The row holds `isOpen` and the popover (`inspectorHelpPopover`), so a label drawn in two arrangements
/// (`InspectorValueRow`) does not close it when the row changes between them.
struct InspectorRowLabel<Words: View>: View {
    private let name: String
    private let help: String?
    private let isOpen: Binding<Bool>
    private let label: Words
    @Environment(\.inspectorDensity) private var density
    @Environment(\.inspectorLegibility) private var legibility

    init(name: String, help: String?, isOpen: Binding<Bool>, @ViewBuilder label: () -> Words) {
        self.name = name
        self.help = help
        self.isOpen = isOpen
        self.label = label()
    }

    var body: some View {
        if InspectorHelp.opens(help, density: density) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                label
                Image(systemName: "info.circle")
                    .foregroundStyle(legibility.second)
                    .accessibilityHidden(true)
            }
            // The label itself is 44 pt high, so its target stays in the row, above a control taller than that too.
            .frame(minHeight: density.minRowHeight)
            // Over the label, not around it: the label stays the text that names the control for VoiceOver, the button beside it is
            // "About …".
            .overlay {
                Button { isOpen.wrappedValue = true } label: {
                    Color.clear
                        .frame(minWidth: 44, maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(InspectorHelp.buttonName(name))
                .environment(\.isEnabled, true)   // a dimmed setting can still be read about, as it can on hover
            }
        } else {
            label
        }
    }
}

/// The popover's content: the text, selectable, and a reset where the row has a default.
struct InspectorHelpText: View {
    private let text: String
    private let reset: (() -> Void)?

    init(text: String, reset: (() -> Void)? = nil) {
        self.text = text
        self.reset = reset
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(text)
                .selectableText(text)
                .fixedSize(horizontal: false, vertical: true)
            if let reset {
                Button("Reset to Default", action: reset).controlSize(.large)
            }
        }
        .font(.body)
        .frame(width: InspectorHelp.popoverWidth, alignment: .leading)
        .padding()
    }
}

extension View {
    /// Hover text where there is one; else the view as it is (an empty `.help("")` would hide the row's own).
    @ViewBuilder
    func hoverText(_ text: String?) -> some View {
        if let text { self.help(text) } else { self }
    }

    /// The row's text on hover, in either density, and its first phrase, where it is short, as the VoiceOver hint: outermost, because
    /// `.help` sets a hint of its own, the whole text. One view whatever the text says, so a text that changes leaves the row alone; with
    /// nil the view is as it is (an empty `.help` would hide the one an app puts around the row).
    @ViewBuilder
    func inspectorHelp(_ help: String?) -> some View {
        if let help {
            let text = InspectorHelp.text(help) ?? ""
            // Without a short first phrase the whole text stays the hint: an empty one would leave VoiceOver with nothing.
            let brief = RoomAccessibilityText.briefHint(from: text)
            self.help(text).accessibilityHint(brief, isEnabled: !brief.isEmpty)
        } else {
            self
        }
    }

    /// The popover a row's label opens. `reset` is offered under the text (the adjustment slider's double click, which a finger
    /// cannot find). It closes when the text goes, and stays closed when the text returns.
    @ViewBuilder
    func inspectorHelpPopover(_ help: String?, isOpen: Binding<Bool>, reset: (() -> Void)? = nil) -> some View {
        if let help {
            let text = InspectorHelp.text(help)
            popover(isPresented: Binding { isOpen.wrappedValue && text != nil } set: { isOpen.wrappedValue = $0 }, arrowEdge: .bottom) {
                InspectorHelpText(text: text ?? "", reset: reset.map { action in { action(); isOpen.wrappedValue = false } })
            }
            .onChange(of: text == nil) { _, isGone in
                if isGone { isOpen.wrappedValue = false }
            }
        } else {
            self
        }
    }
}
