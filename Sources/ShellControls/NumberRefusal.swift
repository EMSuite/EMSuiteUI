//
//  NumberRefusal.swift
//  Role: what a number field says when a typed text is no number and the old value stays: which text, and which value holds now.
//

import SwiftUI

/// A typed text that was not taken. The strings are kept as they were shown: the value may change while the note is open.
nonisolated struct NumberRefusal: Equatable, Identifiable, Sendable {
    let typed: String
    /// The value that stays, as the field shows it; nil where none is set.
    let kept: String?
    /// The field takes whole numbers only, so "1.5" is a number and still refused.
    var isWhole = false

    var id: String { typed }

    var headline: String {
        let shown = typed.count > 24 ? typed.prefix(24) + "…" : typed[...]
        // A whole number can also be too large for the field.
        return isWhole ? "“\(shown)” can’t be used as a whole number." : "“\(shown)” is not a number."
    }

    var detail: String { kept.map { "The value is still \($0)." } ?? "No value is set." }
}

/// The note about a refused text, from the commit that refused it to its end. The field is done (`onFinish`) when no note is open any more.
nonisolated struct NumberNote: Equatable, Sendable {
    enum Outcome: Equatable { case set, keep, refused(NumberRefusal) }

    private(set) var refusal: NumberRefusal?

    /// After a commit. One that changes nothing leaves the note: Return is followed by the loss of the focus.
    /// - Returns: Whether the field is done.
    mutating func committed(_ outcome: Outcome, isLeaving: Bool = false) -> Bool {
        switch outcome {
        case .refused(let refused): refusal = refused
        case .set: refusal = nil
        case .keep: break
        }
        if isLeaving { refusal = nil }
        return refusal == nil
    }

    /// The person types on, or gives up: what the note says is about to be wrong. The next commit ends the field.
    mutating func typed() { refusal = nil }

    /// The person closes the note.
    /// - Returns: Whether the field is done now; false where the note had ended before.
    mutating func closed() -> Bool {
        defer { refusal = nil }
        return refusal != nil
    }
}

/// The note at a field. Its own text style and alignment: a field's row is trailing and small, and hands both on.
struct NumberRefusalNote: View {
    let refusal: NumberRefusal

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: refusal.headline).font(.callout.weight(.semibold))
            Text(verbatim: refusal.detail).font(.callout)
        }
        // Two sentences in a narrow note: larger, they would not fit beside the keyboard of a low window.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .foregroundStyle(.primary)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(idealWidth: 260, maxWidth: 260, alignment: .leading)
        .padding()
        .presentationCompactAdaptation(.popover)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("number.refused")
    }
}
