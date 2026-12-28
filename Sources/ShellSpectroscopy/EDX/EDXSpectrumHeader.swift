//
//  EDXSpectrumHeader.swift
//  Role: the line over the spectrum where the room is worked by touch (iPad): what the energy cursor and the tapped pixel read, and the
//        zoom of both axes as buttons. On a Mac the pointer, the axes and the keys do this, and there is no such line.
//

import ShellControls
import ShellEDXModel
import ShellLayout
import SwiftUI

struct EDXSpectrumHeader: View {
    static let height: CGFloat = 48

    let plot: EDXPlot
    let markers: [EDXMarker]
    @Bindable var state: EDXRoomState

    var body: some View {
        HStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { energyChip; pixelChip; title }
                // No room for both: the energy stays, the pixel is in the menu and still marked on the maps.
                HStack(spacing: 12) { if hasEnergy { energyChip } else { pixelChip }; title }
                if let energy {
                    chip("\(energy.energy)\n\(energy.counts)", clear: "Clears the energy reading") { state.energyCursor = nil }
                } else {
                    HStack(spacing: 12) { pixelChip; title }
                }
            }
            Spacer(minLength: 8)
            button("Zoom Out", "minus.magnifyingglass") { step(.zoomOut) }
            button("Show Whole Spectrum", "arrow.left.and.line.vertical.and.arrow.right") { state.window = nil; state.yZoom = 1 }
            button("Zoom In", "plus.magnifyingglass") { step(.zoomIn) }
            Menu {
                Button("Taller Peaks", systemImage: "arrow.up.and.line.horizontal.and.arrow.down") { state.yZoom = min(state.yZoom * 2, 1000) }
                Button("Lower Peaks", systemImage: "arrow.down.and.line.horizontal.and.arrow.up") { state.yZoom = max(state.yZoom / 2, 1) }
                    .disabled(state.yZoom <= 1)
                Divider()
                Button("Show Lower Energies", systemImage: "arrow.left") { step(.panToLower) }
                Button("Show Higher Energies", systemImage: "arrow.right") { step(.panToHigher) }
                if state.probePixel != nil {
                    Divider()
                    Button("Clear the Pixel", systemImage: "xmark") { state.probePixel = nil }
                }
            } label: {
                Image(systemName: "ellipsis.circle").frame(width: PictureControlMetrics.target, height: PictureControlMetrics.target).contentShape(Rectangle())
            }
            .accessibilityLabel("More for the spectrum")
            .accessibilityIdentifier("edx.spectrum.more")
        }
        .padding(.leading, LayoutPolicy.infobarHorizontalPadding)
        .frame(minHeight: Self.height)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("edx.spectrum.header")
    }

    private var energy: (energy: String, counts: String)? { state.energyCursor.flatMap { SpectrumCursor.reading(at: $0, in: plot) } }
    private var hasEnergy: Bool { energy != nil }

    @ViewBuilder private var energyChip: some View {
        if let energy {
            chip("\(energy.energy) · \(energy.counts)", clear: "Clears the energy reading") { state.energyCursor = nil }
                .accessibilityIdentifier("edx.spectrum.reading")
        }
    }

    @ViewBuilder private var pixelChip: some View {
        if let pixel = state.probePixel {
            chip("Pixel \(pixel.x), \(pixel.y)", clear: "Clears the pixel") { state.probePixel = nil }
                .accessibilityIdentifier("edx.spectrum.pixel")
        }
    }

    @ViewBuilder private var title: some View {
        if energy == nil, state.probePixel == nil { Text("Spectrum").font(.headline).lineLimit(1) }
    }

    /// One reading, which goes away by a tap on it.
    private func chip(_ text: String, clear: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(text).font(.callout.weight(.medium)).monospacedDigit().lineLimit(2)
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).imageScale(.small)
            }
            .frame(minHeight: PictureControlMetrics.target)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(text.replacingOccurrences(of: "\n", with: ", "))
        .accessibilityHint(clear)
    }

    private func button(_ name: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: PictureControlMetrics.target, height: PictureControlMetrics.target).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.tint)
        .accessibilityLabel(name)
    }

    private func step(_ step: EDXSpectrumWindow.Step) {
        state.window = EDXSpectrumWindow.stepped(EDXSpectrumWindow.shown(state.window, plot: plot, markers: markers), step,
                                                 domain: EDXSpectrumWindow.domain(of: plot), minimumSpan: EDXSpectrumWindow.minimumSpan(of: plot))
    }
}
