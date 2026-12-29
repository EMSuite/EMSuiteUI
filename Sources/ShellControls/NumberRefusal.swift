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
        return "“\(shown)” is not a \(isWhole ? "whole number" : "number")."
    }

    var detail: String { kept.map { "The value is still \($0)." } ?? "No value is set." }
}

/// The note at a field. Its own text style and alignment: a field's row is trailing and small, and hands both on.
struct NumberRefusalNote: View {
    let refusal: NumberRefusal

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: refusal.headline).font(.callout.weight(.semibold))
            Text(verbatim: refusal.detail).font(.callout)
        }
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
