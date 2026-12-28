//
//  PadBottomLine.swift
//  Role: the bottom line: a mark, one sentence, and the step's one verb. A press or a drag on the sentence opens the tray.
//

import SwiftUI

struct PadBottomLine: View {
    let content: () -> PadSentence
    let verb: () -> PadVerb?
    let identifiers: PadIdentifiers
    let isOpen: Bool
    /// Whether there is a tray to open.
    let canOpen: Bool
    let toggle: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let sentence = content(), verb = verb()
        let isLarge = typeSize.isAccessibilitySize
        // The verb goes under the sentence at the largest text sizes, where both beside each other would leave a word a line.
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            say(sentence, hasVerb: verb != nil)
            if let verb {
                PadVerbButton(verb: verb, isWide: isLarge)
                    .accessibilityIdentifier(identifiers.verb)
            }
        }
        .padding(.leading, isLarge ? 16 : 20)
        .padding(.trailing, isLarge ? 16 : 6)
        .padding(.vertical, isLarge ? 12 : 6)
        .frame(maxWidth: .infinity, minHeight: PadMetrics.lineHeight)
        .onChange(of: sentence.status) { old, new in announce(sentence, from: old, to: new) }
    }

    @ViewBuilder private func say(_ sentence: PadSentence, hasVerb: Bool) -> some View {
        let words = HStack(spacing: 12) {
            PadStatusMark(status: sentence.status)
            PadSentenceText(sentence: sentence)
            if canOpen {
                Image(systemName: "chevron.up")
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                    .font(.body.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: hasVerb ? 24 : 40)
            }
        }
        .frame(maxWidth: .infinity, minHeight: PadMetrics.target)
        .contentShape(Rectangle())

        if canOpen {
            Button(action: toggle) { words }
                .buttonStyle(.plain)
                .accessibilityLabel(sentence.spoken)
                .accessibilityValue(isOpen ? "Details shown" : "")
                .accessibilityHint(isOpen ? "Hides the details." : "Shows the details.")
                .accessibilityIdentifier(identifiers.line)
        } else {
            words
                .accessibilityElement()
                .accessibilityLabel(sentence.spoken)
                .accessibilityIdentifier(identifiers.line)
        }
    }

    /// The end of a run is said once. A result that follows the finger is not: its status does not change.
    private func announce(_ sentence: PadSentence, from old: PadSentence.Status, to new: PadSentence.Status) {
        switch (old, new) {
        case (.working, .result), (.working, .check), (.empty, .check), (.result, .check): AccessibilityNotification.Announcement(sentence.spoken).post()
        default: break
        }
    }
}

/// The first words in bold, the rest after them or, where that does not fit, under them.
private struct PadSentenceText: View {
    let sentence: PadSentence
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                title.lineLimit(1)
                detail.lineLimit(1)
            }
            // One line each: a number that grows by a digit must not make the line higher, and the picture smaller, under the finger. The
            // largest text sizes get all the lines they need.
            VStack(alignment: .leading, spacing: 1) {
                title
                detail
            }
            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
        }
        .monospacedDigit()
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var title: some View { Text(sentence.title).font(.headline) }

    @ViewBuilder private var detail: some View {
        if let detail = sentence.detail {
            Text(verbatim: detail).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

/// The mark before the sentence. The words say the same, so VoiceOver skips it; with Differentiate Without Color it is a shape.
private struct PadStatusMark: View {
    let status: PadSentence.Status
    @Environment(\.accessibilityDifferentiateWithoutColor) private var usesShapes

    var body: some View {
        Group {
            switch status {
            case .empty: Circle().strokeBorder(.tertiary, lineWidth: 1.6).frame(width: 9, height: 9)
            case .result: dot(.green, symbol: "checkmark.circle.fill")
            case .check: dot(.orange, symbol: "exclamationmark.triangle.fill")
            case .working(let part): PadProgressRing(part: part)
            }
        }
        .frame(minWidth: 9)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func dot(_ color: Color, symbol: String) -> some View {
        if usesShapes {
            Image(systemName: symbol).imageScale(.small).foregroundStyle(color)
        } else {
            Circle().fill(color).frame(width: 9, height: 9)
        }
    }
}

/// Part of a run as a ring; the system's spinner while the part is not known.
private struct PadProgressRing: View {
    let part: Double?

    var body: some View {
        if let part {
            Circle()
                .trim(from: 0, to: part.isFinite ? min(1, max(0.02, part)) : 0)
                .stroke(PadLook.accentLine, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .background { Circle().stroke(.quaternary, lineWidth: 3) }
                .frame(width: 18, height: 18)
        } else {
            ProgressView().controlSize(.small)
        }
    }
}

private struct PadVerbButton: View {
    let verb: PadVerb
    let isWide: Bool

    var body: some View {
        Button(action: verb.action) {
            Text(verb.title)
                .fontWeight(.semibold)
                .lineLimit(isWide ? nil : 1)
                .padding(.horizontal, 8)
                .frame(maxWidth: isWide ? .infinity : nil, minHeight: 34)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .tint(PadLook.accentFill)
        .disabled(verb.disabledReason != nil)
        .fixedSize(horizontal: !isWide, vertical: false)
        .accessibilityHint(verb.disabledReason ?? "")
        .padPointer()
    }
}
