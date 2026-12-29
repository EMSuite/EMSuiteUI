//
//  StateParts.swift
//  Role: what the loading, empty, error and "too large" screens share: one centred column that gives up its drawing, then scrolls, where the
//        pane is short or the type is large; the buttons; the bar. No card and no border: a state is the pane's own ground with words on it.
//

import ShellControls
import SwiftUI

nonisolated enum StateMetrics {
    #if os(macOS)
    static let columnWidth: CGFloat = 420
    static let textWidth: CGFloat = 360
    static let barWidth: CGFloat = 300
    static let panelWidth: CGFloat = 520
    static let panelRadius: CGFloat = 16
    static let panelPadding: CGFloat = 16
    static let rowRadius: CGFloat = 12
    static let rowPadding: CGFloat = 10
    static let rowSidePadding: CGFloat = 16
    #else
    static let columnWidth: CGFloat = 520
    static let textWidth: CGFloat = 440
    static let barWidth: CGFloat = 380
    static let panelWidth: CGFloat = 620
    static let panelRadius: CGFloat = 28
    static let panelPadding: CGFloat = 22
    static let rowRadius: CGFloat = 20
    static let rowPadding: CGFloat = 14
    static let rowSidePadding: CGFloat = 18
    #endif
    static let margin: CGFloat = 24
    /// The least side of a touch target (HIG, Layout).
    static let target: CGFloat = 44

    /// The drawing grows with its pane, within bounds: a mark, not a picture.
    static func drawingWidth(inPane width: CGFloat) -> CGFloat { min(max(width * 0.28, 150), 300) }
}

enum StateLook {
    /// Under white words, as the iPad frame's blue verb: a step deeper than the system's blue, on which small white words miss the 4.5 to 1
    /// contrast; the same in light and dark.
    static let blue = Color(red: 0, green: 0.431, blue: 0.922)

    /// The ground of a panel that lets nothing through.
    static func opaquePanel(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.114, green: 0.114, blue: 0.125) : Color(red: 0.976, green: 0.976, blue: 0.984)
    }
}

extension EnvironmentValues {
    /// The look of Reduce Transparency, for a picture drawn without a screen: a material and the words on it come out in wrong colours there.
    @Entry var stateIsOpaque = false
}

/// The centred column. `art` stands over the words while there is height for both.
struct StateColumn<Art: View, Words: View>: View {
    private let art: (_ width: CGFloat) -> Art
    private let words: Words
    /// Large type gets a wider column, up to the pane's own width.
    @ScaledMetric private var columnWidth = StateMetrics.columnWidth

    init(@ViewBuilder art: @escaping (_ width: CGFloat) -> Art, @ViewBuilder words: () -> Words) {
        self.art = art
        self.words = words()
    }

    var body: some View {
        // The words keep their full height: offered the pane's, a column would press its rows down to their least height first.
        let words = self.words.fixedSize(horizontal: false, vertical: true)
        GeometryReader { pane in
            let width = max(min(pane.size.width - 2 * StateMetrics.margin, columnWidth), 0)
            ViewThatFits(in: .vertical) {
                VStack(spacing: StateMetrics.margin) {
                    art(min(StateMetrics.drawingWidth(inPane: pane.size.width), width))
                    words
                }
                .frame(width: width)
                .padding(.vertical, StateMetrics.margin)

                words
                    .frame(width: width)
                    .padding(.vertical, StateMetrics.margin)

                ScrollView {
                    words
                        .frame(width: width)
                        .padding(.vertical, StateMetrics.margin)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(width: pane.size.width, height: pane.size.height)
        }
    }
}

/// The title and the sentence under it, read by VoiceOver as one.
struct StateHeading: View {
    let title: String
    let text: String?
    @ScaledMetric private var textWidth = StateMetrics.textWidth

    init(title: String, text: String?) {
        self.title = title
        self.text = text
    }

    var body: some View {
        VStack(spacing: 6) {
            FileNameText(title)
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            if let text, !text.isEmpty {
                FileNameText(text)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: textWidth)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// One button of a state: blue for the next step, plain for everything else.
struct StateButton: View {
    let title: String
    var isNextStep = false
    /// The longest title this button will have, where its title changes: the button keeps that width.
    var widest: String?
    let perform: () -> Void

    @Environment(\.roomyControls) private var isRoomy

    var body: some View {
        Group {
            if isNextStep {
                Button(action: perform) { label }
                    .buttonStyle(.borderedProminent)
                    #if !os(macOS)
                    .tint(StateLook.blue)
                    #endif
            } else {
                // In the window's ink: the system writes a plain button on iPad in blue, and blue is the next step's.
                Button(action: perform) { label.foregroundStyle(Color.primary) }.buttonStyle(.bordered)
            }
        }
        .buttonBorderShape(.capsule)
        .controlSize(isRoomy ? .extraLarge : .large)
        #if !os(macOS)
        .frame(minHeight: StateMetrics.target)
        #endif
    }

    private var label: some View {
        Text(widest ?? title)
            .opacity(widest == nil ? 1 : 0)
            .accessibilityHidden(widest != nil)
            .overlay { if widest != nil { Text(title) } }
    }
}

/// Buttons side by side, or under one another where they do not fit.
struct StateButtons<Buttons: View>: View {
    var alignment: HorizontalAlignment = .center
    @ViewBuilder let buttons: Buttons

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { buttons }
            VStack(alignment: alignment, spacing: 10) { buttons }
        }
    }
}

/// The bar of a wait. Drawn here because the system's determinate bar on the Mac animates towards each value and falls behind work that
/// reports often (4DSTEM-Studio#445); this one stands where the work stands.
struct StateBar: View {
    let fraction: Double

    var body: some View {
        Capsule()
            .fill(.quaternary)
            .frame(height: 4)
            .overlay {
                GeometryReader { track in
                    Capsule()
                        .fill(.tint)
                        .frame(width: track.size.width * min(max(fraction, 0), 1))
                }
            }
            .clipShape(Capsule())
            .transaction { $0.animation = nil }
    }
}
