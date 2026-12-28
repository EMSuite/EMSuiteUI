//
//  EDXResultRows.swift
//  Role: the results of the EDS room where it is worked by touch (iPad): one grid row per element with each 1σ under its value, and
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
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 52

    var body: some View {
        ScrollView {
            // Sideways only where the largest text needs it.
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
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }

    private var grid: some View {
        Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 0) {
            GridRow {
                Text("Element").gridColumnAlignment(.leading)
                ForEach(titles, id: \.self) { Text($0).frame(maxWidth: .infinity, alignment: .trailing) }
            }
            .font(.subheadline).foregroundStyle(.secondary)
            .padding(.vertical, 8)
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.element) \(title)")
        .accessibilityValue(title == "wt%" ? row.wtValue.map { String(format: "%.4f", $0) } ?? text : text)
        .accessibilityIdentifier("edx.composition.\(row.element).\(title == "wt%" ? "wt" : title == "at%" ? "at" : "net")")
    }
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
