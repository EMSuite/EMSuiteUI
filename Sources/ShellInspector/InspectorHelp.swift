import ShellControls
import SwiftUI

/// What a row's setting means, in the row's own words (EMSuiteUI#322). A pointer reads it on hover; a finger has no hover, so in
/// the roomy density the row's label opens it. The app writes the text once, as the row's `help`.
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

/// A row's label. With a help text and in `.roomy` it carries an `info.circle` and opens the text in a popover; otherwise it is the
/// text it always was. `reset` is offered under the text (the adjustment slider's double click, which a finger cannot find).
struct InspectorRowLabel<Words: View>: View {
    private let name: String
    private let help: String?
    private let reset: (() -> Void)?
    private let label: Words
    @Environment(\.inspectorDensity) private var density
    @State private var isOpen = false

    init(name: String, help: String?, reset: (() -> Void)? = nil, @ViewBuilder label: () -> Words) {
        self.name = name
        self.help = help
        self.reset = reset
        self.label = label()
    }

    var body: some View {
        if InspectorHelp.opens(help, density: density), let text = InspectorHelp.text(help) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                label
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            // Over the label, not around it: the label stays the text that names the control for VoiceOver, the button beside it is
            // "About …", and the target is 44 pt high without making the row taller.
            .overlay {
                Button { isOpen = true } label: {
                    Color.clear
                        .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(InspectorHelp.buttonName(name))
                .environment(\.isEnabled, true)   // a dimmed setting can still be read about, as it can on hover
            }
            .popover(isPresented: $isOpen, arrowEdge: .bottom) {
                InspectorHelpText(text: text, reset: reset.map { action in { action(); isOpen = false } })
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
    /// The row's text on hover, in either density; a row without one is left as it is.
    @ViewBuilder
    func inspectorHelp(_ help: String?) -> some View {
        if let text = InspectorHelp.text(help) { self.help(text) } else { self }
    }

    /// The row's text as its control's VoiceOver hint, cut to a phrase as every hint here is.
    @ViewBuilder
    func inspectorHint(_ help: String?) -> some View {
        if let text = InspectorHelp.text(help) { accessibilityHint(RoomAccessibilityText.briefHint(from: text)) } else { self }
    }
}
