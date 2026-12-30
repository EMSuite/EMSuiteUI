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

    /// One number of a region: a column of the table, a line where the columns do not fit.
    struct Number: Equatable, Identifiable {
        /// The end of its accessibility identifier: "pixels", "Mg.at".
        var id: String
        var name: String
        var value: String
        /// VoiceOver reads neither the dots nor the dash of `value`.
        var spoken: String
    }

    /// Every region has the same numbers in the same order.
    func numbers(of row: Row, locale: Locale = .autoupdatingCurrent) -> [Number] {
        var out = [Number(id: "pixels", name: "Pixels", value: "\(row.pixels)", spoken: "\(row.pixels)"),
                   Number(id: "counts", name: "Counts", value: EDXRoomFormat.counts(Double(row.counts)), spoken: "\(row.counts)")]
        if hasComposition {
            for (i, symbol) in row.elements.enumerated() {
                let percent = row.atomicPercent?[i]
                out.append(Number(id: "\(symbol).at", name: "\(symbol) at%", value: Self.percent(percent, isFitting: row.isFitting, locale: locale),
                                  spoken: Self.spokenPercent(percent, isFitting: row.isFitting)))
            }
        }
        if showsNet {
            for (symbol, net) in zip(row.elements, row.net) {
                let none = row.isFitting ? "…" : "–", spokenNone = row.isFitting ? "still fitting" : "none"
                out.append(Number(id: "\(symbol).net", name: "\(symbol) net", value: net.map { EDXRoomFormat.counts($0) } ?? none,
                                  spoken: net.map { String(format: "%.0f", $0) } ?? spokenNone))
            }
        }
        return out
    }

    /// A number still to come is no dash: that one means there is none.
    static func percent(_ v: Double?, isFitting: Bool, locale: Locale = .autoupdatingCurrent) -> String {
        isFitting ? "…" : EDXRoomFormat.regionPercent(v, locale: locale)
    }

    /// The same for VoiceOver, which reads neither the dots nor the dash.
    static func spokenPercent(_ v: Double?, isFitting: Bool) -> String {
        if isFitting { return "still fitting" }
        guard let v else { return "none" }
        return v > 0 ? String(format: v < 1 ? "%.2g" : "%.1f", v) : EDXRoomFormat.notDetected
    }
}

/// The regions one under the other, each with its numbers under its name: the accessibility text sizes, and a place too narrow for a table.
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
                    ForEach(regions.numbers(of: row)) { number in
                        NamedNumber(name: number.name, number: number.value)
                            .accessibilityElement(children: .ignore)
                            .modifier(RegionNumberSpoken(number: number, region: row.pin.name))
                    }
                }
                Divider()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, LayoutPolicy.infobarHorizontalPadding).padding(.vertical, 8)
    }
}

/// What VoiceOver and a UI test read of a number, the same in every layout.
private struct RegionNumberSpoken: ViewModifier {
    let number: EDXRegionRows.Number
    let region: String

    func body(content: Content) -> some View {
        content
            .accessibilityLabel("\(region) \(number.name)")
            .accessibilityValue(number.spoken)
            .accessibilityIdentifier("edx.regionTable.\(region).\(number.id)")
    }
}

struct EDXRegionTable: View {
    let regions: EDXRegionRows
    /// As high as its rows up to this, then it scrolls; nil where the panel around it scrolls.
    var maxHeight: CGFloat?
    @Environment(\.roomyControls) private var isRoomy
    /// The height the layout that fits the width needs; two rows until it is measured.
    @State private var contentHeight: CGFloat = 78

    var body: some View {
        if regions.listed.isEmpty {
            ContentUnavailableView("No regions", systemImage: "square.dashed",
                                   description: Text("Draw a rectangle, ellipse or polygon on a map to list its spectrum here."))
                .accessibilityIdentifier("edx.regionTable.empty")
        } else {
            Group {
                if let maxHeight {
                    ScrollView(.vertical) {
                        fitted.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicatorsFlash(trigger: contentHeight > maxHeight)
                    .frame(height: min(contentHeight, maxHeight))
                } else { fitted }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("edx.regionTable")
        }
    }

    /// A pane too narrow for the columns brings them nearer to each other, then lists the numbers downwards with a column for each region, then
    /// each region under the other. Never sideways: a number cut at the edge ("267" of 26704) reads as another number.
    private var fitted: some View {
        ViewThatFits(in: .horizontal) {
            grid(spacing: 14)
            grid(spacing: 8)
            // An iPad held upright: smaller numbers show the last element, which a finger would otherwise have to find.
            if isRoomy { grid(spacing: 8, font: .footnote, headerFont: .caption2) }
            downwards
            EDXRegionStack(regions: regions)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var names: [EDXRegionRows.Number] { regions.listed.first.map { regions.numbers(of: $0) } ?? [] }

    /// A row for each region.
    private func grid(spacing: CGFloat, font: Font = .callout, headerFont: Font = .caption) -> some View {
        Grid(alignment: .trailing, horizontalSpacing: spacing, verticalSpacing: isRoomy ? 6 : 4) {
            GridRow {
                Text("Region").lineLimit(1).fixedSize().gridColumnAlignment(.leading)
                ForEach(names) { Text($0.name).lineLimit(1).fixedSize() }
            }
            .font(headerFont.weight(.semibold)).foregroundStyle(.secondary)
            Divider().gridCellUnsizedAxes(.horizontal)
            ForEach(regions.listed) { row in
                GridRow {
                    name(of: row).gridColumnAlignment(.leading)
                    ForEach(regions.numbers(of: row)) { cell($0, of: row) }
                }
                .font(font)
            }
        }
        .padding(.horizontal, LayoutPolicy.infobarHorizontalPadding).padding(.vertical, isRoomy ? 8 : 5)
    }

    /// A column for each region.
    private var downwards: some View {
        let columns = regions.listed.map { (row: $0, numbers: regions.numbers(of: $0)) }
        return Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: isRoomy ? 6 : 4) {
            GridRow {
                Text("Region").lineLimit(1).fixedSize().font(.caption.weight(.semibold)).foregroundStyle(.secondary).gridColumnAlignment(.leading)
                ForEach(regions.listed) { name(of: $0) }
            }
            Divider().gridCellUnsizedAxes(.horizontal)
            ForEach(Array(names.enumerated()), id: \.element.id) { i, number in
                GridRow {
                    Text(number.name).lineLimit(1).fixedSize().font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(columns, id: \.row.id) { cell($0.numbers[i], of: $0.row) }
                }
            }
        }
        .font(.callout)
        .padding(.horizontal, LayoutPolicy.infobarHorizontalPadding).padding(.vertical, isRoomy ? 8 : 5)
    }

    private func name(of row: EDXRegionRows.Row) -> some View {
        HStack(spacing: 6) {
            Circle().fill(EDXRegionBridge.color(row.pin.color, number: row.pin.number).color).frame(width: LayoutPolicy.regionSwatchSize, height: LayoutPolicy.regionSwatchSize)
            // Always whole: the grid gave the name less than its width on iPad, and "Regio…" stood twice. Where it has no room the next layout is taken.
            Text(row.pin.name).lineLimit(1).fixedSize()
            // A hidden region says so with a glyph, not only by fading (EMSuiteUI Q8).
            if !row.pin.isVisible {
                Image(systemName: "eye.slash").foregroundStyle(.secondary).help("Hidden on the maps")
                    .accessibilityLabel("hidden")
            }
        }
        .opacity(row.pin.isVisible ? 1 : 0.5)
    }

    private func cell(_ number: EDXRegionRows.Number, of row: EDXRegionRows.Row) -> some View {
        Text(number.value).monospacedDigit().lineLimit(1).fixedSize().modifier(RegionNumberSpoken(number: number, region: row.pin.name))
    }
}
