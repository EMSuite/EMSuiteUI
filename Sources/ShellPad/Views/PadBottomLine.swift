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
    /// Whether the verb has a row of its own under the sentence.
    let isNarrow: Bool
    /// The height the line keeps, and what it measures of itself.
    let height: CGFloat
    let moment: PadTrayHeights.Moment
    let measured: (PadMeasured) -> Void
    let toggle: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let sentence = content(), verb = verb()
        // The verb goes under the sentence in a narrow window and at the largest text sizes, where both beside each other would leave a word
        // a line.
        let isLarge = typeSize.isAccessibilitySize, isStacked = isLarge || isNarrow
        let layout = isStacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: PadTrayHeights.verbGap)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            say(sentence, hasVerb: verb != nil)
            if let verb {
                PadVerbButton(verb: verb, isWide: isStacked)
                    .accessibilityIdentifier(identifiers.verb)
            }
        }
        .padding(.leading, isStacked ? 16 : 20)
        .padding(.trailing, isStacked && verb != nil ? 16 : 6)
        .padding(.vertical, PadTrayHeights.linePadding(isLarge: isLarge, hasVerbRow: isStacked && verb != nil))
        .frame(maxWidth: .infinity)
        // At its own height, not the tray's: that follows this one.
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: PadMeasured.self) { [moment, hasVerb = verb != nil] in
            PadMeasured(height: $0.size.height, moment: moment, hasVerb: hasVerb)
        } action: { measured($0) }
        .frame(minHeight: height)
        .onChange(of: sentence.status) { old, new in announce(sentence, from: old, to: new) }
    }

    @ViewBuilder private func say(_ sentence: PadSentence, hasVerb: Bool) -> some View {
        let words = HStack(spacing: 12) {
            PadStatusMark(status: sentence.status)
            PadSentenceText(sentence: sentence, showsDetail: sentence.showsDetail(atAccessibilitySize: typeSize.isAccessibilitySize, hasTray: canOpen))
            if canOpen {
                Image(systemName: "chevron.up")
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                    .font(.body.weight(.medium))
                    // A sign, not a word: larger it would reach the tray's edge.
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .foregroundStyle(.padSecondary)
                    .frame(minWidth: hasVerb ? 24 : 40)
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
    let showsDetail: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                title.lineLimit(1)
                detail.lineLimit(1)
            }
            // All the lines they need: a doubt often stands at the end, and the line may grow over the picture.
            VStack(alignment: .leading, spacing: 1) {
                title
                detail
            }
        }
        .monospacedDigit()
        .multilineTextAlignment(.leading)
        .padding(.vertical, PadTrayHeights.wordPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var title: some View { Text(PadWording.bound(sentence.title)).font(.headline).dynamicTypeSize(...PadLook.largestTitle) }

    @ViewBuilder private var detail: some View {
        if showsDetail, let detail = sentence.detail { PadSentenceDetail(detail: detail) }
    }
}

/// The sentence's second words, on the line or on top of the open tray.
struct PadSentenceDetail: View {
    let detail: String

    var body: some View {
        Text(verbatim: PadWording.bound(detail)).font(.subheadline).foregroundStyle(.padSecondary).dynamicTypeSize(...DynamicTypeSize.accessibility2)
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
        // Quiet or off it is the grey button: blue is for what can be done next.
        let isBlue = !verb.isQuiet && verb.disabledReason == nil, shape = Capsule()
        PadReasonButton(disabledReason: verb.disabledReason, action: verb.action) {
            Text(verb.title)
                .font(.body.weight(.semibold))
                .lineLimit(isWide ? nil : 1)
                .multilineTextAlignment(.center)
                .foregroundStyle(isBlue ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .padding(.horizontal, 20)
                .padding(.vertical, PadTrayHeights.verbPadding)
                .frame(maxWidth: isWide ? .infinity : nil, minHeight: PadMetrics.target)
                .background(isBlue ? AnyShapeStyle(PadLook.accentFill) : AnyShapeStyle(.quaternary), in: shape)
                .contentShape(shape)
        }
        .dynamicTypeSize(...PadLook.largestVerb)
        .fixedSize(horizontal: !isWide, vertical: false)
        .padPointer()
    }
}
