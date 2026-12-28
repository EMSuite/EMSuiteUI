//
//  EDXElementChips.swift
//  Role: the elements over the maps where the room is worked by touch (iPad): a chip per map switches its colour in the picture on and off,
//        and while a pixel is read it says the element's value there. The button at the end shows the maps side by side.
//

import ShellControls
import ShellEDXModel
import ShellLayout
import SwiftUI

struct EDXElementChips: View {
    let scan: [Float]?
    let width: Int
    let tiles: [EDXMapTile]
    @Bindable var state: EDXRoomState

    var body: some View {
        let shown = Set(EDXMapsComposition.selection(state.appearance.mix, scan: scan, tiles: tiles))
        let pixel = state.readPixel
        HStack(spacing: 4) {
            // Where the row is short the value goes under the name before an element goes out of sight.
            ViewThatFits(in: .horizontal) {
                chips(shown: shown, pixel: pixel, isStacked: false)
                chips(shown: shown, pixel: pixel, isStacked: true)
                ScrollView(.horizontal) { chips(shown: shown, pixel: pixel, isStacked: true) }
                    .scrollIndicators(.hidden)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { state.showsEachMap.toggle() } label: {
                Image(systemName: state.showsEachMap ? "square" : "square.grid.2x2")
                    .dynamicTypeSize(...SpectrumType.symbols)
                    .frame(width: PictureControlMetrics.target, height: PictureControlMetrics.target)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
            .accessibilityLabel(state.showsEachMap ? "Show One Picture" : "Show Each Map")
            .accessibilityIdentifier("edx.eachMap")
        }
        // Larger, two chips would fill the row; every value stands on the maps and in the results too.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("edx.elementChips")
    }

    private func chips(shown: Set<String>, pixel: EDXHoverPixel?, isStacked: Bool) -> some View {
        HStack(spacing: isStacked ? 6 : 8) {
            if let scan {
                EDXElementChip(id: "haadf", name: "HAADF", color: .secondary, value: pixel.flatMap { Self.value(scan, at: $0, width: width) },
                               isOn: shown.contains("haadf"), isStacked: isStacked) { toggle("haadf") }
            }
            ForEach(tiles, id: \.symbol) { tile in
                EDXElementChip(id: tile.symbol, name: tile.symbol,
                               color: state.appearance.coloring(for: tile.symbol, default: EDXRegionBridge.defaultColoring(tile.symbol)).endColor.color,
                               value: pixel.flatMap { Self.value(tile.values, at: $0, width: tile.width) },
                               isOn: shown.contains(tile.symbol), isStacked: isStacked) { toggle(tile.symbol) }
            }
        }
        .padding(.horizontal, LayoutPolicy.infobarHorizontalPadding)
    }

    private func toggle(_ id: String) {
        EDXMapsComposition.toggle(id, in: &state.appearance.mix, scan: scan, tiles: tiles)
    }

    /// The raw value at a pixel, as the tile's own readout gives it, without the unit the settings name.
    nonisolated static func value<T: BinaryFloatingPoint>(_ values: [T], at pixel: EDXHoverPixel, width: Int) -> String? {
        guard width > 0, pixel.x >= 0, pixel.x < width, pixel.y >= 0 else { return nil }
        let i = pixel.y * width + pixel.x
        return i < values.count && values[i].isFinite ? Num.sig(Double(values[i]), 4) : nil
    }
}

/// One element. On and off differ in the dot, full or a ring, not by colour alone.
private struct EDXElementChip: View {
    let id: String
    let name: String
    let color: Color
    let value: String?
    let isOn: Bool
    /// The value under the name, in a short row.
    let isStacked: Bool
    let toggle: () -> Void
    /// High enough for the name over its value, with a value or without: reading a pixel must not move the picture.
    @ScaledMetric(relativeTo: .callout) private var height: CGFloat = PictureControlMetrics.target

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 6) {
                Circle().strokeBorder(color, lineWidth: 2).background { if isOn { Circle().fill(color) } }.frame(width: 11, height: 11)
                if isStacked {
                    VStack(alignment: .leading, spacing: 0) {
                        nameText
                        valueText.font(.caption)
                    }
                } else {
                    nameText
                    valueText
                }
            }
            .font(.callout)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, isStacked ? 10 : 12)
            .frame(minHeight: max(height, PictureControlMetrics.target))
            .background(.fill.secondary, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityValue(value ?? "")
        .accessibilityHint("Shows or hides its colour in the picture")
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("edx.chip.\(id)")
    }

    private var nameText: some View {
        Text(name).fontWeight(.semibold).foregroundStyle(isOn ? .primary : .secondary)
    }

    @ViewBuilder private var valueText: some View {
        if let value { Text(value).monospacedDigit().foregroundStyle(.secondary) }
    }
}
