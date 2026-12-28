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

/// What the regions add to the results above them. The table's net counts are of each line's window and the results' of the fit: side by side
/// they were two numbers for one thing.
nonisolated struct EDXRegionRows: Equatable {
    /// The regions in the table; empty where the results are already those of the only region.
    var listed: [EDXPins.Row]
    /// The only region, when the results are its own: its pixels and counts stand under them.
    var only: EDXPins.Row?
    var showsNet: Bool

    /// `resultsOf`: the kept region the results are of; nil for the whole map or a region not kept, and where there are no results.
    init(_ rows: [EDXPins.Row], resultsOf id: EDXPin.ID?, hasFit: Bool) {
        only = rows.count == 1 && rows.first?.pin.id == id ? rows.first : nil
        listed = only == nil ? rows : []
        showsNet = !hasFit || !rows.contains { $0.atomicPercent != nil }
    }
}

/// The regions in the accessibility text sizes: each with its numbers under its name.
struct EDXRegionStack: View {
    let rows: [EDXPins.Row]
    var showsNet = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(rows, id: \.pin.id) { row in
                VStack(alignment: .leading, spacing: 4) {
                    Label {
                        Text(row.pin.isVisible ? row.pin.name : "\(row.pin.name), hidden").font(.body.weight(.semibold))
                    } icon: {
                        Circle().fill(EDXRegionBridge.color(row.pin.color, number: row.pin.number).color).frame(width: LayoutPolicy.regionSwatchSize, height: LayoutPolicy.regionSwatchSize)
                    }
                    ForEach(Self.numbers(of: row, showsNet: showsNet), id: \.name) { number in
                        NamedNumber(name: number.name, number: number.value).accessibilityElement(children: .combine)
                    }
                }
                Divider()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, LayoutPolicy.infobarHorizontalPadding).padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("edx.regionTable")
    }

    nonisolated struct Number: Equatable {
        var name: String
        var value: String
    }

    /// The table's columns, in its order.
    nonisolated static func numbers(of row: EDXPins.Row, showsNet: Bool = true, locale: Locale = .autoupdatingCurrent) -> [Number] {
        var out = [Number(name: "Pixels", value: "\(row.pixels)"), Number(name: "Counts", value: EDXRoomFormat.counts(Double(row.counts)))]
        for (symbol, percent) in zip(row.elements, row.atomicPercent ?? []) { out.append(Number(name: "\(symbol) at%", value: EDXRoomFormat.regionPercent(percent, locale: locale))) }
        if showsNet { for (symbol, net) in zip(row.elements, row.net) { out.append(Number(name: "\(symbol) net", value: net.map { EDXRoomFormat.counts($0) } ?? "–")) } }
        return out
    }
}

struct EDXRegionTable: View {
    let rows: [EDXPins.Row]
    var showsNet = true
    /// Sideways only where the panel around it scrolls up and down.
    var axes: Axis.Set = [.horizontal, .vertical]
    @Environment(\.roomyControls) private var isRoomy

    var body: some View {
        if rows.isEmpty {
            ContentUnavailableView("No regions", systemImage: "square.dashed",
                                   description: Text("Draw a rectangle, ellipse or polygon on a map to list its spectrum here."))
                .accessibilityIdentifier("edx.regionTable.empty")
        } else {
            // A pane too narrow for the columns brings them nearer to each other before it scrolls sideways.
            Group {
                if axes.contains(.vertical) { ScrollView(.vertical) { fitted } } else { fitted }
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
            ScrollView(.horizontal) { grid(spacing: 8) }.scrollIndicatorsFlash(onAppear: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func grid(spacing: CGFloat, font: Font = .callout, headerFont: Font = .caption) -> some View {
        let elements = rows.first?.elements ?? []
        let hasComposition = rows.contains { $0.atomicPercent != nil }
        return Grid(alignment: .trailing, horizontalSpacing: spacing, verticalSpacing: isRoomy ? 6 : 4) {
            GridRow {
                Text("Region").gridColumnAlignment(.leading)
                Text("Pixels"); Text("Counts")
                // The composition first: in a narrow pane the net counts are the ones to scroll to.
                if hasComposition { ForEach(elements, id: \.self) { Text("\($0) at%") } }
                if showsNet { ForEach(elements, id: \.self) { Text("\($0) net") } }
            }
            .font(headerFont.weight(.semibold)).foregroundStyle(.secondary)
            Divider().gridCellUnsizedAxes(.horizontal)
            ForEach(rows, id: \.pin.id) { row in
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
                    Text("\(row.pixels)").monospacedDigit()
                        .accessibilityLabel("\(row.pin.name) pixels").accessibilityValue("\(row.pixels)")
                        .accessibilityIdentifier("edx.regionTable.\(row.pin.name).pixels")
                    Text(EDXRoomFormat.counts(Double(row.counts))).monospacedDigit()
                        .accessibilityLabel("\(row.pin.name) counts").accessibilityValue("\(row.counts)")
                        .accessibilityIdentifier("edx.regionTable.\(row.pin.name).counts")
                    if hasComposition {
                        ForEach(Array(elements.enumerated()), id: \.offset) { i, symbol in
                            let at = row.atomicPercent?[i]
                            Text(EDXRoomFormat.regionPercent(at)).monospacedDigit()
                                .accessibilityLabel("\(row.pin.name) \(symbol) at%")
                                .accessibilityValue(at.map { $0 > 0 ? String(format: "%.1f", $0) : EDXRoomFormat.notDetected } ?? "")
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
