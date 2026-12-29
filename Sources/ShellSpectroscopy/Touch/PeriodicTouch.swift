//
//  PeriodicTouch.swift
//  Role: the element control under fingers. In an inspector 18 columns are cells of 15 pt, so there it is the chosen elements as chips
//        and one button; the table opens as a sheet with cells of 44 pt. The chosen element's role and lines stand in a bar below the
//        table: on the Mac they are a right click away.
//

import ShellControls
import SwiftUI

/// The chosen and proposed elements as chips, and the button that opens the table.
struct PeriodicTouchPicker: View {
    let actions: PeriodicTableActions
    @State private var isOpen = false

    var body: some View {
        // One pass over the table's questions.
        let shown = (1...PeriodicTableGrid.symbols.count).map { (z: $0, state: actions.state($0)) }.filter { PeriodicTouchPicker.isShown($0.state) }
        VStack(alignment: .leading, spacing: 4) {
            if shown.isEmpty {
                Text("No elements chosen").foregroundStyle(.secondary).frame(minHeight: PictureControlMetrics.target)
            } else {
                ChipFlow(spacing: 8) {
                    ForEach(shown, id: \.z) { item in
                        Menu { PeriodicElementMenu(z: item.z, state: item.state, actions: actions) } label: { chip(item.z, item.state) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(PeriodicTableGrid.symbol(item.z))
                            .accessibilityValue(PeriodicTable.describe(item.state))
                            .accessibilityIdentifier("periodicTable.chip.\(PeriodicTableGrid.symbol(item.z))")
                    }
                }
            }
            Button { isOpen = true } label: {
                Label("Choose Elements…", systemImage: "square.grid.3x3").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("periodicTable.open")
        }
        .controlSize(.large)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(isPresented: $isOpen) { PeriodicTouchSheet(actions: actions) }
    }

    nonisolated static func isShown(_ state: PeriodicCellState) -> Bool {
        switch state {
        case .quantify, .fitOnly, .suggested: true
        case .off, .unavailable: false
        }
    }

    private func chip(_ z: Int, _ state: PeriodicCellState) -> some View {
        Text(PeriodicTableGrid.symbol(z))
            .font(.body.weight(.semibold))
            .padding(.horizontal, 14)
            .frame(minWidth: 52, minHeight: PictureControlMetrics.target)
            .modifier(PeriodicCellLook(state: state, corner: 10))
    }
}

/// How a state looks, the same on a chip, on a cell of the sheet and on the Mac's table.
struct PeriodicCellLook: ViewModifier {
    let state: PeriodicCellState
    let corner: CGFloat
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let high = contrast == .increased
        content
            .foregroundStyle(PeriodicTable.ink(state, increasedContrast: high))
            .background(RoundedRectangle(cornerRadius: corner).fill(PeriodicTable.fill(state, increasedContrast: high)))
            .overlay(RoundedRectangle(cornerRadius: corner)
                .strokeBorder(PeriodicTable.border(state),
                              style: StrokeStyle(lineWidth: PeriodicTable.borderWidth(increasedContrast: high), dash: PeriodicTable.dash(state))))
            .contentShape(Rectangle())
    }
}

struct PeriodicTouchSheet: View {
    let actions: PeriodicTableActions
    @State private var last: Int?
    @State private var width: CGFloat = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    private var isLarge: Bool { typeSize.isAccessibilitySize }

    private static let margin: CGFloat = 16

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if width > 0 {
                        ForEach(PeriodicTouchTable.blocks(width: width, isLarge: isLarge)) { block in table(block) }
                    }
                }
                // The least width too: without it the frame is never narrower than the cells in it, and the table stays wide in a narrowed sheet.
                .frame(minWidth: 0, maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .padding(Self.margin)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { PeriodicElementBar(z: last, actions: actions) }
            .navigationTitle("Elements")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("periodicTable.done")
                }
            }
        }
        #if os(macOS)
        .frame(width: 880, height: 620)
        #else
        .presentationSizing(.page)
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("periodicTable.sheet")
    }

    private func table(_ block: PeriodicTouchTable.Block) -> some View {
        let side = isLarge ? PeriodicTouchTable.largeCellWidth(available: width, columns: block.columns)
            : PeriodicTouchTable.cellWidth(available: width, columns: block.columns)
        return VStack(alignment: .leading, spacing: 6) {
            if let title = block.title { Text(title).font(.subheadline).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader) }
            VStack(alignment: .leading, spacing: PeriodicTouchTable.gap) {
                ForEach(Array(block.rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: PeriodicTouchTable.gap) {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, z in
                            if let z { cell(z, side) } else { Color.clear.frame(width: side, height: height(side)) }
                        }
                    }
                }
            }
        }
    }

    private func height(_ side: CGFloat) -> CGFloat { max(side, PeriodicTouchTable.cell) }

    private func cell(_ z: Int, _ side: CGFloat) -> some View {
        let state = actions.state(z), symbol = PeriodicTableGrid.symbol(z)
        return Button {
            last = z
            if case .unavailable = state { return }   // the bar says why
            actions.click(z)
        } label: {
            Text(symbol)
                // In the accessibility sizes half the cell: two letters fill it, and larger each symbol would shrink by its own width.
                .font(isLarge ? .system(size: side / 2, weight: .semibold) : .body.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.5)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .frame(width: side, height: height(side))
                .modifier(PeriodicCellLook(state: state, corner: 6))
        }
        .buttonStyle(.plain)
        .contextMenu { PeriodicElementMenu(z: z, state: state, actions: actions) }
        .accessibilityLabel(symbol)
        .accessibilityValue(PeriodicTable.describe(state))
        .accessibilityIdentifier("periodicTable.\(symbol)")
    }
}

/// The element tapped last: what it is now, its role and its lines.
private struct PeriodicElementBar: View {
    let z: Int?
    let actions: PeriodicTableActions

    var body: some View {
        Group {
            if let z {
                let state = actions.state(z)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { words(z, state); Spacer(minLength: 0); controls(z, state) }
                    VStack(alignment: .leading, spacing: 8) { words(z, state); HStack(spacing: 16) { controls(z, state) } }
                }
            } else {
                Text("Tap an element to add it or take it out.").foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 8)
        // Solid: the table scrolls behind it.
        .background(.background)
        .overlay(alignment: .top) { Divider() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("periodicTable.bar")
    }

    private func words(_ z: Int, _ state: PeriodicCellState) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(PeriodicTableGrid.symbol(z)).font(.title2.weight(.semibold))
            if case .unavailable(let reason) = state { Text(reason).foregroundStyle(.secondary) } else { Text(PeriodicTable.describe(state)).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func controls(_ z: Int, _ state: PeriodicCellState) -> some View {
        if case .unavailable = state {} else {
            Picker("Role of \(PeriodicTableGrid.symbol(z))", selection: Binding(get: { actions.role(z) }, set: { actions.setRole(z, $0) })) {
                ForEach(ElementRoleChoice.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().controlSize(.large)
            .frame(minWidth: 240, maxWidth: 320)
            .accessibilityIdentifier("periodicTable.role")
            if !actions.families(z).isEmpty {
                Menu("Lines") { PeriodicLinesMenu(z: z, actions: actions) }
                    .buttonStyle(.bordered).controlSize(.large)
                    .accessibilityIdentifier("periodicTable.lines")
            }
        }
    }
}

/// The menu of an element: its role and its lines, or why it cannot be chosen.
struct PeriodicElementMenu: View {
    let z: Int
    let state: PeriodicCellState
    let actions: PeriodicTableActions

    var body: some View {
        if case .unavailable(let reason) = state { Text(reason) } else {
            ForEach(ElementRoleChoice.allCases) { r in
                Toggle(r.title, isOn: Binding(get: { actions.role(z) == r }, set: { _ in actions.setRole(z, r) }))
            }
            if !actions.families(z).isEmpty {
                Divider()
                Menu("Lines") { PeriodicLinesMenu(z: z, actions: actions) }
            }
        }
    }
}

struct PeriodicLinesMenu: View {
    let z: Int
    let actions: PeriodicTableActions

    var body: some View {
        ForEach(actions.families(z)) { f in
            Toggle("\(f.family) lines", isOn: Binding(get: { f.isSelected }, set: { _ in actions.setFamily(z, f.family) }))
            ForEach(f.lines) { line in
                Toggle(line.title, isOn: Binding(get: { line.isChecked }, set: { _ in actions.toggleLine(z, line.id) }))
            }
            Divider()
        }
        Button("Default lines") { actions.resetLines(z) }.disabled(!actions.hasChosenLines(z))
    }
}

/// Subviews in lines, each at its own size, a new line where the next does not fit.
struct ChipFlow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        FlowLines.place(subviews.map { $0.sizeThatFits(.unspecified) }, width: proposal.width ?? .infinity, spacing: spacing).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let origins = FlowLines.place(subviews.map { $0.sizeThatFits(.unspecified) }, width: bounds.width, spacing: spacing).origins
        for (view, origin) in zip(subviews, origins) {
            view.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }
}
