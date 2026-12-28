//
//  EDXResultsPanel.swift
//  Role: the EDX room's results, beside the spectrum: before Quantify the window net counts of the picked elements, after it
//        the pooled fit's rows (net, at%, wt%), with the method in the header and everything the fit says about itself under
//        the table: the warnings, the unlisted-line check, the fit quality and the fit's own footer lines. Presentation only:
//        every number and sentence is the kit's (`PooledQuantification`), formatted by `EDXRoomFormat`.
//

import ShellControls
import ShellInspector
import ShellLayout
import SwiftUI
import SpectroEDX
import ShellEDXModel

/// The minimum widths of the results tables' number columns: the longest "value ± σ" `EDXRoomFormat.plusMinus` writes inside the bound
/// `EDXResultsColumnsTests` states, measured in the cell font, plus the cell's own inset. A narrower column cut the σ off.
nonisolated enum EDXResultsColumns {
    /// The cell's inset around its text, both sides together (an allowance, not a measured AppKit constant).
    static let cellAllowance: CGFloat = 12
    /// at% and wt%: "100.000 ± 0.010", 104 pt.
    static let percentMinimum: CGFloat = 116
    /// Net counts: "10000000 ± 31307", 121 pt.
    static let netMinimum: CGFloat = 134

    /// The minimum of a column that shows `texts`: what they need, up to `longest`. Every column at its longest kept 366 pt for the numbers
    /// of a fit that needs 250, and wt% ran out of the pane with its σ.
    static func minimum(for texts: [String], longest: CGFloat) -> CGFloat {
        let widest = texts.map(estimate).max() ?? 0
        return min(max(widest + cellAllowance, 60), longest)
    }

    static let elementMinimum: CGFloat = 56
    /// What AppKit's table puts between and beside its columns, for each (an allowance, not a measured constant).
    static let columnGap: CGFloat = 17

    /// The width the fit's table needs to show every column whole.
    static func tableWidth(of rows: [EDXRoomFormat.FitRow]) -> CGFloat {
        elementMinimum + minimum(for: rows.map(\.net), longest: netMinimum) + minimum(for: rows.map(\.atPercent), longest: percentMinimum)
            + minimum(for: rows.map(\.wtPercent), longest: percentMinimum) + 4 * columnGap
    }

    /// No less than the width of a number in the cell font: a digit or a sign 8.2 pt, a separator or a space 4.2 pt.
    static func estimate(_ text: String) -> CGFloat {
        text.reduce(0) { $0 + ($1 == "." || $1 == "," || $1 == " " ? 4.2 : 8.2) }
    }
}

struct EDXResultsPanel: View {
    let session: EDXSession
    @Environment(\.roomyControls) private var isRoomy
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .callout) private var regionRow: CGFloat = 32
    /// In the accessibility text sizes the numbers stand under their names (iPad).
    private var isStacked: Bool { isRoomy && typeSize.isAccessibilitySize }

    var body: some View {
        // One read of each observed property, here.
        let fit = session.fit
        let rows = session.windowRows
        let failure = session.fitFailure
        let isFitting = session.isFitting
        let isChecking = session.isChecking
        let autoID = session.autoID
        let regions = EDXRegionRows(session.pinRows, resultsOf: fit == nil && rows.isEmpty ? nil : session.selectedPin?.id, hasFit: fit != nil)
        VStack(spacing: 0) {
            header(fit: fit, isFitting: isFitting)
                .padding(.horizontal, LayoutPolicy.infobarHorizontalPadding)
                .frame(minHeight: LayoutPolicy.paneHeaderHeight, maxHeight: isRoomy ? nil : LayoutPolicy.paneHeaderHeight)
            Divider()
            // The table keeps the room: whatever the fit says about itself is one line below it, opening a popover.
            Group {
                if isRoomy, fit != nil || !rows.isEmpty {
                    // One scroll for the results and the regions: with two, each cut the other's rows in half.
                    ScrollView { if isStacked { stacked(fit: fit, rows: rows, regions: regions) } else { listed(fit: fit, rows: rows, regions: regions) } }
                        .scrollBounceBehavior(.basedOnSize)
                        // More rows under the edge: the bar shows once, without a touch.
                        .scrollIndicatorsFlash(trigger: session.pinRows.count)
                        .scrollIndicatorsFlash(onAppear: true)
                } else if let fit {
                    MacFitTable(fit: fit)
                } else if rows.isEmpty {
                    ContentUnavailableView("No results yet", systemImage: "list.bullet.rectangle",
                                           description: Text(EDXRoomFormat.noElementsDetail))
                } else {
                    WindowTable(rows: rows)
                }
            }
            .frame(maxHeight: .infinity)
            if !isRoomy || (fit == nil && rows.isEmpty) {
                if let only = regions.only {
                    Divider()
                    regionSize(only)
                } else if !regions.listed.isEmpty {
                    // The regions, one row each: a result of the same standing as the composition (it was a tab of its own). In the pane of a
                    // window 1280 pt wide three elements and a region are in sight together.
                    Divider()
                    EDXRegionTable(rows: regions.listed, showsNet: regions.showsNet)
                        .frame(height: regionsHeight(regions.listed.count))
                    if fit != nil { regionsNote }
                }
            }
            if let failure {
                InspectorWarning(failure, systemImage: "xmark.octagon.fill")
                    .padding(.horizontal, LayoutPolicy.infobarHorizontalPadding).padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if fit != nil || autoID.outcome != nil { FitFooter(fit: fit, autoID: autoID.outcome, isChecking: isChecking) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("edx.results")
    }

    private func regionsHeight(_ count: Int) -> CGFloat {
        let row: CGFloat = isRoomy ? regionRow : 22, titles: CGFloat = isRoomy ? regionRow + 12 : 34   // science: a table's rows
        return min(CGFloat(count) * row + titles, 170)
    }

    private func header(fit: PooledQuantification?, isFitting: Bool) -> some View {
        HStack(spacing: LayoutPolicy.inspectorRowSpacing) {
            // The method, once, here: the at% and wt% columns say only their names. On iPad it gives way to the title where both do not
            // fit: the button beside it says it too.
            let method: PooledQuantification? = fit.flatMap { $0.hasAbundance ? $0 : nil }
            if isRoomy, let method {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: LayoutPolicy.inspectorRowSpacing) {
                        title
                        Spacer(minLength: 0)
                        Text(EDXRoomFormat.methodCaption(method.method)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            .accessibilityIdentifier("edx.method")
                    }
                    title
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                title
                Spacer(minLength: 0)
            }
            if !isRoomy, let fit = method {
                Text(EDXRoomFormat.methodCaption(fit.method))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .help(fit.method.kSource.isEmpty ? "The method at% and wt% come from" : "k-factors: \(EDXQuantMaps.sourceWithoutValidationClause(fit.method.kSource))")
                    .accessibilityIdentifier("edx.method")
            }
            // No composition: the header says so and why, where the at% column's dashes are (Electron-Microscopy-Studio#1027);
            // the reason was only in the notes' popover.
            // A spectrum the app marks intensities-only (an SEM spectrum: exSpy gives its line intensities only) says so in words.
            if fit != nil, let why = session.intensitiesOnly {
                Text("Line intensities only")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    .help(why).accessibilityLabel("Line intensities only: \(why)")
                    .accessibilityIdentifier("edx.intensitiesOnly")
            } else if let fit, !fit.hasAbundance {
                Text("at% not computed")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    .help(fit.abundanceRefusal.map { "at% not computed: \($0)" } ?? "at% not computed")
                    .accessibilityLabel(fit.abundanceRefusal.map { "at% not computed: \($0)" } ?? "at% not computed")
                    .accessibilityIdentifier("edx.atPercentRefused")
            }
            if isRoomy, let reason = Self.reason(fit: fit, intensitiesOnly: session.intensitiesOnly) { ReasonButton(reason, about: "the composition", symbol: "info.circle").dynamicTypeSize(...SpectrumType.symbols) }
            if isFitting { ProgressView().controlSize(.small).accessibilityLabel("Fitting the spectrum") }
        }
    }

    private var title: some View {
        Text("Results · \(session.regionName)").font(.callout.weight(.semibold)).lineLimit(1).dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var hasRegionComposition: Bool { session.pinRows.contains { $0.atomicPercent != nil } }

    /// The regions' numbers are of each line's window and the results' of the fit, so the title says it.
    private func regionsTitle(fit: PooledQuantification?) -> some View {
        Text(fit != nil ? "Regions. " + EDXRoomFormat.regionsSource(hasComposition: hasRegionComposition) : "Regions")
            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, LayoutPolicy.infobarHorizontalPadding).padding(.top, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// As `regionsTitle`, under a table whose first column names it.
    private var regionsNote: some View {
        Text(EDXRoomFormat.regionsSource(hasComposition: hasRegionComposition))
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, LayoutPolicy.infobarHorizontalPadding).padding(.bottom, isRoomy ? 8 : 4)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The only region's pixels and counts, under its own results.
    private func regionSize(_ row: EDXPins.Row) -> some View {
        Text(EDXRoomFormat.regionSize(row))
            .font(isRoomy ? .callout : .caption).monospacedDigit().foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, LayoutPolicy.infobarHorizontalPadding).padding(.vertical, isRoomy ? 8 : 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("edx.region.size")
    }

    private func listed(fit: PooledQuantification?, rows: [EDXWindowRow], regions: EDXRegionRows) -> some View {
        VStack(spacing: 0) {
            if let fit {
                EDXResultGrid(titles: ["Net", "at%", "wt%"], rows: EDXResultRow.rows(of: EDXRoomFormat.fitRows(fit)), identifier: "edx.compositionTable", scrolls: false)
            } else {
                EDXResultGrid(titles: ["Net counts"], rows: EDXResultRow.rows(of: rows), identifier: "edx.results.table", footer: Self.sigmaNote, scrolls: false)
            }
            if let only = regions.only { regionSize(only) }
            if !regions.listed.isEmpty {
                // Its own first column names it; the note stands under the rows, so that a short pane shows a region and not only titles.
                Divider()
                EDXRegionTable(rows: regions.listed, showsNet: regions.showsNet, axes: .horizontal)
                if fit != nil { regionsNote }
            }
        }
    }

    private func stacked(fit: PooledQuantification?, rows: [EDXWindowRow], regions: EDXRegionRows) -> some View {
        VStack(spacing: 0) {
            if let fit {
                EDXResultStack(titles: ["Net", "at%", "wt%"], rows: EDXResultRow.rows(of: EDXRoomFormat.fitRows(fit)), identifier: "edx.compositionTable")
            } else {
                EDXResultStack(titles: ["Net counts"], rows: EDXResultRow.rows(of: rows), identifier: "edx.results.table", footer: Self.sigmaNote)
            }
            if let only = regions.only { regionSize(only) }
            if !regions.listed.isEmpty {
                regionsTitle(fit: fit)
                EDXRegionStack(rows: regions.listed, showsNet: regions.showsNet)
            }
        }
    }

    private static let sigmaNote = "± is 1σ of the counting alone: σ² = G + s²B."

    /// What the header's caption says on hover, for a reader without a pointer: where at% and wt% come from, or why there is none.
    static func reason(fit: PooledQuantification?, intensitiesOnly: String?) -> String? {
        guard let fit else { return nil }
        if let intensitiesOnly { return "Line intensities only: \(intensitiesOnly)" }
        guard fit.hasAbundance else { return fit.abundanceRefusal.map { "at% not computed: \($0)" } }
        let source = fit.method.kSource
        return EDXRoomFormat.methodCaption(fit.method) + (source.isEmpty ? "" : "\nk-factors: \(EDXQuantMaps.sourceWithoutValidationClause(source))")
    }
}

private struct WindowTable: View {
    let rows: [EDXWindowRow]

    var body: some View {
        Table(rows) {
            TableColumn("Element") { r in Text(r.symbol).fontWeight(.semibold) }.width(min: 50, ideal: 60)
            TableColumn("Line") { r in Text(r.line).lineLimit(1) }.width(min: 50, ideal: 60)
            TableColumn("Net counts") { r in
                if let f = r.failure {
                    Label("not a measurement", systemImage: "exclamationmark.triangle.fill").labelStyle(.titleAndIcon).help(f)
                } else {
                    Text(EDXRoomFormat.plusMinus(r.net, r.sigma)).monospacedDigit().help(r.note ?? "σ² = G + s²B, counting only")
                }
            }.width(min: EDXResultsColumns.netMinimum, ideal: EDXResultsColumns.netMinimum + 6)
        }
        .plainTableRows()   // three rows, not a page of stripes
        .accessibilityIdentifier("edx.results.table")
    }
}

/// The fit's table; in a pane too narrow for its columns the rows with each σ under its value, so no column is cut off.
private struct MacFitTable: View {
    let fit: PooledQuantification

    var body: some View {
        let rows = EDXRoomFormat.fitRows(fit)
        GeometryReader { geo in
            if geo.size.width >= EDXResultsColumns.tableWidth(of: rows) {
                FitTable(rows: rows)
            } else {
                EDXResultGrid(titles: ["Net", "at%", "wt%"], rows: EDXResultRow.rows(of: rows), identifier: "edx.compositionTable")
            }
        }
    }
}

private struct FitTable: View {
    let rows: [EDXRoomFormat.FitRow]

    var body: some View {
        let net = EDXResultsColumns.minimum(for: rows.map(\.net), longest: EDXResultsColumns.netMinimum)
        let at = EDXResultsColumns.minimum(for: rows.map(\.atPercent), longest: EDXResultsColumns.percentMinimum)
        let wt = EDXResultsColumns.minimum(for: rows.map(\.wtPercent), longest: EDXResultsColumns.percentMinimum)
        Table(rows) {
            TableColumn("Element") { r in
                HStack(spacing: 4) {
                    Text(r.element).fontWeight(.semibold).accessibilityIdentifier("edx.composition.\(r.element)")
                    // The reference element of the computed k says so in a word; anything else the fit says about a row is a mark with the sentence as its help.
                    if r.isReference { Text("ref.").font(.caption).foregroundStyle(.secondary).help("The reference element: its computed k is 1 by definition, the others are relative to it") }
                    if let n = r.note { Image(systemName: "exclamationmark.circle").foregroundStyle(.secondary).help(n).accessibilityLabel(n) }
                }
            }.width(min: EDXResultsColumns.elementMinimum, ideal: 70)
            TableColumn("Net") { r in Text(r.net).monospacedDigit().lineLimit(1).help(r.line) }.width(min: net, ideal: net + 6)
            TableColumn("at%") { r in Text(r.atPercent).monospacedDigit().lineLimit(1) }.width(min: at, ideal: at + 6)
            TableColumn("wt%") { r in
                Text(r.wtPercent).monospacedDigit().lineLimit(1)
                    .accessibilityIdentifier("edx.composition.\(r.element).wt")
                    .accessibilityValue(r.wtValue.map { String(format: "%.4f", $0) } ?? "")
            }.width(min: wt, ideal: wt + 6)
        }
        .plainTableRows()
        .accessibilityIdentifier("edx.compositionTable")
    }
}

/// One line under the table: how many notes the fit has on its numbers and how well it fits; a click opens everything the fit says about itself (the notes, the unlisted-line check, the
/// fit's own footer lines) in a popover, so the table is never squeezed.
private struct FitFooter: View {
    let fit: PooledQuantification?
    let autoID: EDXCompute.AutoIDOutcome?
    let isChecking: Bool
    @State private var open = false
    @Environment(\.roomyControls) private var isRoomy

    /// What the fit says about its abundances and its lines, each the kit's own sentence (the method is in the panel header), then what the last Auto ID run found and doubted.
    /// `caveat` stands first.
    private static func notes(of fit: PooledQuantification?, autoID: EDXCompute.AutoIDOutcome?, caveat: String?) -> [String] {
        var out: [String] = caveat.map { [$0] } ?? []
        if let fit {
            if let why = fit.abundanceRefusal, !fit.hasAbundance { out.append("at% not computed: \(why)") }
            if let caveat = fit.abundanceCaveat { out.append("at% caveat: \(caveat)") }
            out += fit.warnings.filter { $0 != caveat }
        }
        if let autoID { out += autoID.suspects + autoID.excesses + autoID.uncorroborated }
        return out
    }

    private var summary: String {
        if let fit { return EDXRoomFormat.fitQuality(fit) }
        guard let autoID else { return "" }
        return autoID.suggestions.isEmpty ? "Auto ID found nothing more" : "Auto ID picked " + autoID.suggestions.map(\.symbol).joined(separator: ", ")
    }

    var body: some View {
        // In sight, not only among the notes: it can be as large as the error of the k-factors and always goes one way. A line of its own
        // took the regions' rows in a low pane, and in the largest text the whole table.
        let uncorrected = fit.flatMap { EDXRoomFormat.absorptionCaveat($0) }
        let caveat = uncorrected ?? fit.flatMap { EDXRoomFormat.densityCaveat($0) }
        let density = fit.flatMap { EDXRoomFormat.densityUsed($0) }
        let notes = Self.notes(of: fit, autoID: autoID, caveat: caveat)
        Button { open.toggle() } label: {
            HStack(spacing: 6) {
                let count = notes.isEmpty ? nil : "\(notes.count) \(notes.count == 1 ? "note" : "notes")"
                // The notes before the fit's quality where there is no room for both: the popover has it.
                if let caveat {
                    Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                    let short = uncorrected.map { EDXRoomFormat.shortAbsorptionCaveat($0) } ?? "Density not typed"
                    ViewThatFits(in: .horizontal) {
                        Text([short, density, count, summary].compactMap { $0 }.joined(separator: " · "))
                        Text([short, count, summary].compactMap { $0 }.joined(separator: " · "))
                        Text([short, count].compactMap { $0 }.joined(separator: " · "))
                        Text(short)
                        Text(short).lineLimit(isRoomy ? 2 : 1)
                    }
                } else {
                    ViewThatFits(in: .horizontal) {
                        Text([count, density, summary].compactMap { $0 }.joined(separator: " · "))
                        Text([count, density ?? summary].compactMap { $0 }.joined(separator: " · "))
                        Text(count ?? density ?? summary)
                    }
                }
                if isChecking { ProgressView().controlSize(.mini).accessibilityLabel("Checking the result") }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up").font(.caption2)
            }
            .font(isRoomy ? .callout : .caption).foregroundStyle(.secondary).lineLimit(1)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .padding(.horizontal, LayoutPolicy.infobarHorizontalPadding)
            .frame(minHeight: LayoutPolicy.paneHeaderHeight, maxHeight: isRoomy ? nil : LayoutPolicy.paneHeaderHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { Divider() }
        .popover(isPresented: $open, arrowEdge: .top) {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(notes, id: \.self) { InspectorWarning($0) }
                    if let autoID {
                        Text("Auto ID · " + ([autoID.region] + autoID.alsoSearched).joined(separator: ", ")).font(.caption.weight(.semibold))
                        ForEach(autoID.suggestions, id: \.symbol) { InspectorNote("\($0.symbol): \($0.reason)") }
                    }
                    if let fit {
                        if let check = fit.unlistedCheck {
                            InspectorNote(check.line).help(check.summary)
                            if isRoomy, check.summary != check.line { InspectorNote(check.summary) }
                        }
                        Text("Fit · \(EDXRoomFormat.fitQuality(fit))").font(.caption.weight(.semibold))
                        ForEach(fit.footerLines, id: \.self) { InspectorNote($0) }
                    }
                }
                .padding(12)
            }
            .frame(width: 360, height: 280)   // science: a popover's text
        }
        .help(caveat ?? "What the fit and Auto ID say about their own numbers")
        .accessibilityLabel(caveat.map { "Fit notes. \($0)" } ?? "Fit notes")
        .accessibilityIdentifier("edx.notes")
    }
}
