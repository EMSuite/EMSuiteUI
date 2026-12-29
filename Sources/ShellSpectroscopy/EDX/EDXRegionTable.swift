//
//  EDXRegionTable.swift
//  Role: the Table tab (design 2026-10-22 §2.2): one row per region (and the whole map when no region is kept), with its pixels, its counts and, per picked
//        element, the net counts of its line window in that region's spectrum and, when the factors are complete, wt% and at%. The rows are the session's
//        (`EDXPins.rows`, SpectroKit's windows and quantification); this file lays them out.
//

import ShellControls
import ShellLayout
import SwiftUI
import ShellEDXModel

/// What the regions add to the results above them. Beside a fit every number is of the region's own fit: the net counts of the line windows
/// stood there, and one region had two numbers for one thing.
nonisolated struct EDXRegionRows: Equatable {
    /// One region of the table, with the numbers it shows.
    struct Row: Equatable, Identifiable {
        var pin: EDXPin
        var pixels: Int
        var counts: UInt64
        var elements: [String]
        /// nil where there is none to show, for any element: no composition, or the fit is still running (`isFitting`).
        var atomicPercent: [Double?]?
        var net: [Double?]
        var isFitting = false
        var id: UUID { pin.id }
    }

    /// The regions in the table; empty where the results are already those of the only region.
    var listed: [Row]
    /// The only region, when the results are its own: its pixels and counts stand under them.
    var only: Row?
    var hasComposition: Bool
    /// The composition compares regions; the net counts stand there where there is none, and before a fit.
    var showsNet: Bool

    /// `resultsOf`: the kept region the results are of; nil for the whole map or a region not kept, and where there are no results.
    init(_ rows: [EDXPins.Row], resultsOf id: EDXPin.ID?, hasFit: Bool) {
        let shown = rows.map { r in
            hasFit ? Row(pin: r.pin, pixels: r.pixels, counts: r.counts, elements: r.elements, atomicPercent: r.fitted?.atomicPercent,
                         net: r.fitted?.net ?? r.elements.map { _ in nil }, isFitting: r.fitted == nil)
                   : Row(pin: r.pin, pixels: r.pixels, counts: r.counts, elements: r.elements, atomicPercent: r.atomicPercent, net: r.net)
        }
        only = shown.count == 1 && shown.first?.id == id ? shown.first : nil
        listed = only == nil ? shown : []
        hasComposition = shown.contains { $0.isFitting || $0.atomicPercent?.contains { $0 != nil } == true }
        showsNet = !hasFit || !hasComposition
    }

    /// A number still to come is no dash: that one means there is none.
    static func percent(_ v: Double?, isFitting: Bool, locale: Locale = .autoupdatingCurrent) -> String {
        isFitting ? "…" : EDXRoomFormat.regionPercent(v, locale: locale)
    }

    /// The same for VoiceOver, which reads neither the dots nor the dash.
    static func spokenPercent(_ v: Double?, isFitting: Bool) -> String {
        if isFitting { return "still fitting" }
        guard let v else { return "none" }
        return v > 0 ? String(format: "%.1f", v) : EDXRoomFormat.notDetected
    }
}

/// The regions in the accessibility text sizes: each with its numbers under its name.
struct EDXRegionStack: View {
    let regions: EDXRegionRows

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(regions.listed) { row in
                VStack(alignment: .leading, spacing: 4) {
                    Label {
                        Text(row.pin.isVisible ? row.pin.name : "\(row.pin.name), hidden").font(.body.weight(.semibold))
                    } icon: {
                        Circle().fill(EDXRegionBridge.color(row.pin.color, number: row.pin.number).color).frame(width: LayoutPolicy.regionSwatchSize, height: LayoutPolicy.regionSwatchSize)
                    }
                    ForEach(Self.numbers(of: row, showsNet: regions.showsNet), id: \.name) { number in
                        NamedNumber(name: number.name, number: number.value).accessibilityElement(children: .combine)
                    }
                }
                Divider()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, LayoutPolicy.infobarHorizontalPadding).padding(.vertical, 8)
    }

    nonisolated struct Number: Equatable {
        var name: String
        var value: String
    }

    /// The table's columns, in its order.
    nonisolated static func numbers(of row: EDXRegionRows.Row, showsNet: Bool, locale: Locale = .autoupdatingCurrent) -> [Number] {
        var out = [Number(name: "Pixels", value: "\(row.pixels)"), Number(name: "Counts", value: EDXRoomFormat.counts(Double(row.counts)))]
        let percents = row.atomicPercent ?? (row.isFitting ? row.elements.map { _ in nil } : [])
        for (symbol, percent) in zip(row.elements, percents) {
            out.append(Number(name: "\(symbol) at%", value: EDXRegionRows.percent(percent, isFitting: row.isFitting, locale: locale)))
        }
        if showsNet { for (symbol, net) in zip(row.elements, row.net) { out.append(Number(name: "\(symbol) net", value: net.map { EDXRoomFormat.counts($0) } ?? "–")) } }
        return out
    }
}

struct EDXRegionTable: View {
    let regions: EDXRegionRows
    /// False where the panel around it scrolls.
    var scrolls = true
    @Environment(\.roomyControls) private var isRoomy

    var body: some View {
        if regions.listed.isEmpty {
            ContentUnavailableView("No regions", systemImage: "square.dashed",
                                   description: Text("Draw a rectangle, ellipse or polygon on a map to list its spectrum here."))
                .accessibilityIdentifier("edx.regionTable.empty")
        } else {
            // A pane too narrow for the columns brings them nearer to each other, then puts the net counts under the composition, then each
            // region's numbers under its name. Never sideways: a number cut at the edge ("267" of 26704) reads as another number.
            Group {
                if scrolls { ScrollView(.vertical) { fitted } } else { fitted }
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("edx.regionTable")
        }
    }

    private var fitted: some View {
        ViewThatFits(in: .horizontal) {
            grid(spacing: 14)
            grid(spacing: 8)
            // An iPad held upright: smaller numbers show the last element, which a finger would otherwise have to find.
            if isRoomy { grid(spacing: 8, font: .footnote, headerFont: .caption2) }
            if regions.hasComposition, regions.showsNet {
                VStack(alignment: .leading, spacing: 0) {
                    grid(spacing: 8, showsNet: false)
                    grid(spacing: 8, showsSize: false, hasComposition: false)
                }
            }
            EDXRegionStack(regions: regions)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The columns of `regions`, or fewer: `showsSize` pixels and counts, `hasComposition` at%, `showsNet` the net counts.
    private func grid(spacing: CGFloat, font: Font = .callout, headerFont: Font = .caption, showsSize: Bool = true, hasComposition: Bool? = nil,
                      showsNet: Bool? = nil) -> some View {
        let elements = regions.listed.first?.elements ?? []
        let hasComposition = hasComposition ?? regions.hasComposition, showsNet = showsNet ?? regions.showsNet
        return Grid(alignment: .trailing, horizontalSpacing: spacing, verticalSpacing: isRoomy ? 6 : 4) {
            GridRow {
                Text("Region").gridColumnAlignment(.leading)
                if showsSize { Text("Pixels"); Text("Counts") }
                if hasComposition { ForEach(elements, id: \.self) { Text("\($0) at%") } }
                if showsNet { ForEach(elements, id: \.self) { Text("\($0) net") } }
            }
            .font(headerFont.weight(.semibold)).foregroundStyle(.secondary)
            Divider().gridCellUnsizedAxes(.horizontal)
            ForEach(regions.listed) { row in
                GridRow {
                    HStack(spacing: 6) {
                        Circle().fill(EDXRegionBridge.color(row.pin.color, number: row.pin.number).color).frame(width: LayoutPolicy.regionSwatchSize, height: LayoutPolicy.regionSwatchSize)
                        Text(row.pin.name).lineLimit(1)
                        // A hidden region says so with a glyph, not only by fading (EMSuiteUI Q8).
                        if !row.pin.isVisible {
                            Image(systemName: "eye.slash").foregroundStyle(.secondary).help("Hidden on the maps")
                                .accessibilityLabel("hidden")
                        }
                    }
                    .gridColumnAlignment(.leading)
                    .opacity(row.pin.isVisible ? 1 : 0.5)
                    if showsSize {
                        Text("\(row.pixels)").monospacedDigit()
                            .accessibilityLabel("\(row.pin.name) pixels").accessibilityValue("\(row.pixels)")
                            .accessibilityIdentifier("edx.regionTable.\(row.pin.name).pixels")
                        Text(EDXRoomFormat.counts(Double(row.counts))).monospacedDigit()
                            .accessibilityLabel("\(row.pin.name) counts").accessibilityValue("\(row.counts)")
                            .accessibilityIdentifier("edx.regionTable.\(row.pin.name).counts")
                    }
                    if hasComposition {
                        ForEach(Array(elements.enumerated()), id: \.offset) { i, symbol in
                            let at = row.atomicPercent?[i]
                            Text(EDXRegionRows.percent(at, isFitting: row.isFitting)).monospacedDigit()
                                .accessibilityLabel("\(row.pin.name) \(symbol) at%")
                                .accessibilityValue(EDXRegionRows.spokenPercent(at, isFitting: row.isFitting))
                                .accessibilityIdentifier("edx.regionTable.\(row.pin.name).\(symbol).at")
                        }
                    }
                    if showsNet {
                        ForEach(Array(elements.enumerated()), id: \.offset) { i, symbol in
                            let net = row.net[i]
                            Text(net.map { EDXRoomFormat.counts($0) } ?? "–").monospacedDigit()
                                .accessibilityLabel("\(row.pin.name) \(symbol) net counts")
                                .accessibilityValue(net.map { String(format: "%.0f", $0) } ?? "")
                                .accessibilityIdentifier("edx.regionTable.\(row.pin.name).\(symbol).net")
                        }
                    }
                }
                .font(font)
            }
        }
        .padding(.horizontal, LayoutPolicy.infobarHorizontalPadding).padding(.vertical, isRoomy ? 8 : 5)
    }
}
