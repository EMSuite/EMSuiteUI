//
//  OversizeScreen.swift
//  Role: a file larger than the memory: what it needs, what there is, and the ways that fit as whole-row buttons, the best one first and blue.
//

import SwiftUI

public struct OversizeScreen: View {
    private let oversize: Oversize
    private let drawing: StateDrawing
    private let answersKeys: Bool
    @Environment(\.locale) private var locale
    private let choose: (Oversize.Way) -> Void
    private let close: () -> Void

    /// - Parameters:
    ///   - oversize: the file and the ways that fit.
    ///   - drawing: what the file holds.
    ///   - answersKeys: Return takes the first way, Esc closes. On only where the state fills the window: its keys work anywhere in the window,
    ///     and beside a picture they are the tools' keys.
    ///   - choose: opens the file the way picked.
    ///   - close: leaves it.
    public init(_ oversize: Oversize, drawing: StateDrawing = .scan, answersKeys: Bool = false,
                choose: @escaping (Oversize.Way) -> Void, close: @escaping () -> Void) {
        self.oversize = oversize
        self.drawing = drawing
        self.answersKeys = answersKeys
        self.choose = choose
        self.close = close
    }

    public var body: some View {
        StateColumn { width in
            StateDrawingView(drawing).frame(width: min(width, 220))
        } words: {
            VStack(spacing: 20) {
                StateHeading(title: oversize.title, text: oversize.reason(locale: locale))
                if !oversize.ways.isEmpty {
                    VStack(spacing: 8) {
                        ForEach(oversize.ways) { way in
                            OversizeRow(way: way, isNextStep: way.id == oversize.ways.first?.id, answersKeys: answersKeys) { choose(way) }
                        }
                    }
                }
                StateButton(title: WayOut.close.title, perform: close)
                    .keyboardShortcut(answersKeys ? .cancelAction : nil)
                    .accessibilityIdentifier("state.oversize.close")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("state.oversize")
    }
}

private struct OversizeRow: View {
    let way: Oversize.Way
    let isNextStep: Bool
    let answersKeys: Bool
    let perform: () -> Void
    @Environment(\.locale) private var locale
    @Environment(\.appearsActive) private var appearsActive
    /// The room around the words grows with them; at the sides not so far that a long word breaks in a narrow window.
    @ScaledMetric private var sidePadding = StateMetrics.rowSidePadding
    @ScaledMetric private var edgePadding = StateMetrics.rowPadding

    init(way: Oversize.Way, isNextStep: Bool, answersKeys: Bool, perform: @escaping () -> Void) {
        self.way = way
        self.isNextStep = isNextStep
        self.answersKeys = answersKeys
        self.perform = perform
    }

    /// As the system's own button on the Mac: no blue in a window that is not in front.
    private var isBlue: Bool { isNextStep && appearsActive }

    var body: some View {
        Button(action: perform) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    words.lineLimit(1)
                    Spacer(minLength: 0)
                    size
                }
                VStack(alignment: .leading, spacing: 4) {
                    words
                    size
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, min(sidePadding, 28))
            .padding(.vertical, edgePadding)
        }
        .buttonStyle(OversizeRowStyle(isBlue: isBlue))
        .keyboardShortcut(answersKeys && isNextStep ? .defaultAction : nil)
        .accessibilityIdentifier("state.oversize.\(way.id)")
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(way.title).fontWeight(.semibold)
            if let note = way.note {
                Text(note)
                    .font(.callout)
                    // The secondary ink is too faint on the row's grey: 3 to 1, where small words need 4.5.
                    .foregroundStyle(isBlue ? Color.white : Color.primary.opacity(0.7))
            }
        }
        .multilineTextAlignment(.leading)
    }

    @ViewBuilder private var size: some View {
        if let text = way.size(locale: locale) {
            Text(text).fontWeight(.medium).monospacedDigit()
        }
    }
}

/// A row that is one button. The system's bordered styles are made for one line of words.
private struct OversizeRowStyle: ButtonStyle {
    let isBlue: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isBlue ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .frame(maxWidth: .infinity, minHeight: StateMetrics.target)
            .background(isBlue ? AnyShapeStyle(StateLook.blue) : AnyShapeStyle(.quaternary), in: shape)
            .contentShape(shape)
            .opacity(configuration.isPressed ? 0.7 : 1)
            #if !os(macOS)
            .contentShape(.hoverEffect, shape)
            .hoverEffect(.highlight)
            #endif
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: StateMetrics.rowRadius, style: .continuous) }
}
