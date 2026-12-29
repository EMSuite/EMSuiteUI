//
//  EDXResultRows.swift
//  Role: the results of the EDS room where it is worked by touch (iPad), and on a Mac in a pane too narrow for the table: one grid row per element with each 1σ under its value, and
//        behind a button what the Mac's table says on hover. SwiftUI's `Table` does not scroll sideways on iPad and keeps only its first
//        column in a narrow window. The rows are the session's and the fit's, as in the Mac's tables (`EDXResultsPanel`).
//

import ShellControls
import ShellEDXModel
import ShellInspector
import ShellLayout
import SwiftUI

/// "12.35 ± 0.56" in its two parts, for a cell that sets them on two lines. Pure, so a test holds it.
nonisolated struct ValueAndSigma: Equatable {
    var value: String
    var sigma: String?

    /// `text` as `EDXRoomFormat.plusMinus` writes it; a value without a σ ("–", "3.20") keeps its one line.
    init(_ text: String) {
        let parts = text.components(separatedBy: " \u{00B1} ")
        value = parts[0]
        sigma = parts.count == 2 ? "\u{00B1} " + parts[1] : nil
    }
}

/// One row, whichever table it comes from.
nonisolated struct EDXResultRow: Identifiable, Equatable {
    var id: String
    var element: String
    var line: String
    var isReference = false
    /// The columns after the element, in order.
    var values: [String]
    /// What the row says about its own numbers; nil when there is nothing.
    var note: String?
    /// The wt% as a number, for the accessibility value a UI test reads.
    var wtValue: Double?

    static let referenceNote = "The reference element: its computed k is 1 by definition, the others are relative to it."

    static func rows(of fit: [EDXRoomFormat.FitRow]) -> [EDXResultRow] {
        fit.map { r in
            EDXResultRow(id: r.id, element: r.element, line: r.line, isReference: r.isReference, values: [r.net, r.atPercent, r.wtPercent],
                         note: r.isReference ? [referenceNote, r.note].compactMap { $0 }.joined(separator: "\n\n") : r.note,
                         wtValue: r.wtValue)
        }
    }

    static func rows(of windows: [EDXWindowRow]) -> [EDXResultRow] {
        windows.map { r in
            EDXResultRow(id: r.id, element: r.symbol, line: r.line, values: [r.failure == nil ? EDXRoomFormat.plusMinus(r.net, r.sigma) : "–"],
                         note: r.failure ?? r.note)
        }
    }
}

struct EDXResultGrid: View {
    let titles: [String]
    let rows: [EDXResultRow]
    let identifier: String
    var footer: String?
    /// False where the panel around it scrolls.
    var scrolls = true
    @ScaledMetric(relativeTo: .body) private var touchRow: CGFloat = 52
    @Environment(\.roomyControls) private var isRoomy
    private var rowHeight: CGFloat { isRoomy ? touchRow : 36 }

    var body: some View {
        if scrolls { ScrollView { content }.scrollBounceBehavior(.basedOnSize) } else { content }
    }

    private var content: some View {
        VStack(spacing: 0) {
            // Sideways only in a pane dragged very narrow.
            ViewThatFits(in: .horizontal) {
                grid
                ScrollView(.horizontal) { grid }
            }
            if let footer {
                Text(footer).font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, LayoutPolicy.infobarHorizontalPadding).padding(.vertical, 8)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }

    private var grid: some View {
        Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 0) {
            GridRow {
                // The one column that takes what is left: with every column flexible the grid gave them equal widths and ran over the pane.
                Text("Element").frame(maxWidth: .infinity, alignment: .leading).gridColumnAlignment(.leading)
                ForEach(titles, id: \.self) { Text($0) }
            }
            .font(.subheadline).foregroundStyle(.secondary)
            .padding(.vertical, isRoomy ? 8 : 5)
            ForEach(rows) { row in
                Divider().gridCellUnsizedAxes(.horizontal)
                GridRow {
                    element(row).gridColumnAlignment(.leading)
                    ForEach(Array(row.values.enumerated()), id: \.offset) { i, text in cell(text, row: row, title: titles[i]) }
                }
                .frame(minHeight: rowHeight)
            }
        }
        .padding(.horizontal, LayoutPolicy.infobarHorizontalPadding)
    }

    private func element(_ row: EDXResultRow) -> some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 0) {
                Text(row.element).font(.body.weight(.semibold))
                Text(row.isReference ? "\(row.line) · reference" : row.line).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .fixedSize()
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("edx.composition.\(row.element)")
            if let note = row.note { ReasonButton(note, about: row.element) }
        }
    }

    private func cell(_ text: String, row: EDXResultRow, title: String) -> some View {
        let shown = ValueAndSigma(text)
        return VStack(alignment: .trailing, spacing: 0) {
            Text(shown.value).font(.body)
            if let sigma = shown.sigma { Text(sigma).font(.caption).foregroundStyle(.secondary) }
        }
        .monospacedDigit().lineLimit(1).fixedSize()
        .modifier(ResultAccessibility(text: text, row: row, title: title))
    }
}

/// What VoiceOver and a UI test read of one number, in the grid and in the stacked form.
private struct ResultAccessibility: ViewModifier {
    let text: String
    let row: EDXResultRow
    let title: String

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(row.element) \(title)")
            .accessibilityValue(title == "wt%" ? row.wtValue.map { String(format: "%.4f", $0) } ?? text : text)
            .accessibilityIdentifier("edx.composition.\(row.element).\(title == "wt%" ? "wt" : title == "at%" ? "at" : "net")")
    }
}

/// The results in the accessibility text sizes: an element's numbers under its name, since no pane holds four columns of them. It does not
/// scroll by itself: the panel scrolls it together with the regions.
struct EDXResultStack: View {
    let titles: [String]
    let rows: [EDXResultRow]
    let identifier: String
    var footer: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Text(row.element).font(.body.weight(.semibold)).accessibilityIdentifier("edx.composition.\(row.element)")
                        if let note = row.note { ReasonButton(note, about: row.element).dynamicTypeSize(...SpectrumType.symbols) }
                    }
                    Text(row.isReference ? "\(row.line) · reference" : row.line).font(.caption).foregroundStyle(.secondary)
                    ForEach(Array(row.values.enumerated()), id: \.offset) { i, text in
                        NamedNumber(name: titles[i], number: text).modifier(ResultAccessibility(text: text, row: row, title: titles[i]))
                    }
                }
                Divider()
            }
            if let footer { Text(footer).font(.caption).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, LayoutPolicy.infobarHorizontalPadding).padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }
}

/// A number and what it is: on one line where both fit, else the number below its name.
struct NamedNumber: View {
    let name: String
    let number: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) { label; Spacer(minLength: 0); value }
            VStack(alignment: .leading, spacing: 0) { label; value }
        }
    }

    private var label: some View { Text(name).font(.callout).foregroundStyle(.secondary) }
    private var value: some View { Text(number).font(.callout).monospacedDigit() }
}

/// A sentence a pointer reads on hover, behind a button.
struct ReasonButton: View {
    private let text: String
    private let subject: String
    private let symbol: String
    @State private var isOpen = false

    init(_ text: String, about subject: String, symbol: String = "exclamationmark.circle") {
        self.text = text; self.subject = subject; self.symbol = symbol
    }

    var body: some View {
        Button { isOpen = true } label: {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(minWidth: PictureControlMetrics.target, minHeight: PictureControlMetrics.target)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("About \(subject)")
        .popover(isPresented: $isOpen) {
            ScrollView { Text(text).font(.callout).fixedSize(horizontal: false, vertical: true).padding(16) }
                .scrollBounceBehavior(.basedOnSize)
                .frame(width: 300)
                .frame(maxHeight: 320)
                .presentationCompactAdaptation(.popover)
        }
    }
}
