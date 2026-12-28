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
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    if let scan {
                        chip("haadf", name: "HAADF", color: .secondary, value: pixel.flatMap { Self.value(scan, at: $0, width: width) }, isOn: shown.contains("haadf"))
                    }
                    ForEach(tiles, id: \.symbol) { tile in
                        chip(tile.symbol, name: tile.symbol,
                             color: state.appearance.coloring(for: tile.symbol, default: EDXRegionBridge.defaultColoring(tile.symbol)).endColor.color,
                             value: pixel.flatMap { Self.value(tile.values, at: $0, width: tile.width) }, isOn: shown.contains(tile.symbol))
                    }
                }
                .padding(.horizontal, LayoutPolicy.infobarHorizontalPadding)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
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
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("edx.elementChips")
    }

    /// On and off differ in the dot, full or a ring, not by colour alone.
    private func chip(_ id: String, name: String, color: Color, value: String?, isOn: Bool) -> some View {
        Button { EDXMapsComposition.toggle(id, in: &state.appearance.mix, scan: scan, tiles: tiles) } label: {
            HStack(spacing: 6) {
                Circle().strokeBorder(color, lineWidth: 2).background { if isOn { Circle().fill(color) } }.frame(width: 11, height: 11)
                Text(name).fontWeight(.semibold).foregroundStyle(isOn ? .primary : .secondary)
                if let value { Text(value).monospacedDigit().foregroundStyle(.secondary) }
            }
            .font(.callout)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(minHeight: PictureControlMetrics.target)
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

    /// The raw value at a pixel, as the tile's own readout gives it, without the unit the settings name.
    nonisolated static func value<T: BinaryFloatingPoint>(_ values: [T], at pixel: EDXHoverPixel, width: Int) -> String? {
        guard width > 0, pixel.x >= 0, pixel.x < width, pixel.y >= 0 else { return nil }
        let i = pixel.y * width + pixel.x
        return i < values.count && values[i].isFinite ? Num.sig(Double(values[i]), 4) : nil
    }
}
