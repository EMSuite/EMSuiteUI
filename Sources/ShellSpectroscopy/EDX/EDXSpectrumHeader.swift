//
//  EDXSpectrumHeader.swift
//  Role: the line over the spectrum where the room is worked by touch (iPad): what the energy cursor and the tapped pixel read, and the
//        zoom of both axes as buttons. The peak under the cursor is named, with the lines too near to tell apart, and an element named there
//        can be added. On a Mac the pointer, the axes and the keys do this, and there is no such line.
//

import ShellControls
import ShellEDXModel
import ShellLayout
import SwiftUI

/// How far type grows with the text size setting where the room for it does not: the symbols of buttons side by side, and the words
/// inside the plot. The reading in the header, VoiceOver and the results take every size.
nonisolated enum SpectrumType {
    static let symbols = DynamicTypeSize.xxxLarge
    static let plot = DynamicTypeSize.xxLarge
}

struct EDXSpectrumHeader: View {
    static let height: CGFloat = 48

    let session: EDXSession
    let plot: EDXPlot
    let markers: [EDXMarker]
    @Bindable var state: EDXRoomState

    var body: some View {
        let names = self.names
        HStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { energyChip(names); pixelChip; title }
                // No room for both: the energy stays, the pixel is in the menu and still marked on the maps.
                HStack(spacing: 12) { if hasEnergy { energyChip(names) } else { pixelChip }; title }
                if let energy {
                    chip(names.first?.text ?? energy.energy, below: names.isEmpty ? energy.counts : energy.energy, clear: "Clears the energy reading") { state.energyCursor = nil }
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
                let missing = names.filter { !$0.isPicked }
                if !missing.isEmpty {
                    Divider()
                    ForEach(missing) { name in
                        Button("Add \(name.symbol) (\(name.line) \(Num.sig(name.energy, 4)) keV)", systemImage: "plus") { session.toggle(name.symbol) }
                    }
                }
                if state.probePixel != nil {
                    Divider()
                    Button("Clear the Pixel", systemImage: "xmark") { state.probePixel = nil }
                }
            } label: {
                Image(systemName: "ellipsis.circle").dynamicTypeSize(...SpectrumType.symbols).frame(width: PictureControlMetrics.target, height: PictureControlMetrics.target).contentShape(Rectangle())
            }
            .accessibilityLabel("More for the spectrum")
            .accessibilityIdentifier("edx.spectrum.more")
        }
        .padding(.leading, LayoutPolicy.infobarHorizontalPadding)
        .frame(minHeight: Self.height)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("edx.spectrum.header")
    }

    /// The counts are those of the plot; beside a pixel's name they say whose they are, or they would be read as the pixel's.
    private var energy: (energy: String, counts: String)? {
        guard let reading = state.energyCursor.flatMap({ SpectrumCursor.reading(at: $0, in: plot) }) else { return nil }
        return state.probePixel == nil ? reading : (reading.energy, "\(reading.counts), \(session.regionName)")
    }
    private var hasEnergy: Bool { energy != nil }

    /// What the energy may be; read again when the elements, the energy or the image change.
    private var names: [EDXPeakNames.Name] {
        state.energyCursor.map { EDXPeakNames.names(at: $0, picked: session.picks.map(\.symbol), beam: session.beamEnergy) } ?? []
    }

    /// "Si Kα, near W Mα": the first name and the lines too near to tell apart.
    static func words(_ names: [EDXPeakNames.Name]) -> String? {
        guard let first = names.first else { return nil }
        return names.count == 1 ? first.text : first.text + ", near " + names.dropFirst().map(\.text).joined(separator: ", ")
    }

    @ViewBuilder private func energyChip(_ names: [EDXPeakNames.Name]) -> some View {
        if let energy {
            chip("\(energy.energy) · \(energy.counts)", below: Self.words(names), clear: "Clears the energy reading") { state.energyCursor = nil }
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
    private func chip(_ text: String, below: String? = nil, clear: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(text).font(.callout.weight(.medium)).monospacedDigit().lineLimit(1)
                    if let below { Text(below).font(.caption).monospacedDigit().foregroundStyle(.secondary).lineLimit(1) }
                }
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).imageScale(.small).dynamicTypeSize(...SpectrumType.symbols)
            }
            .frame(minHeight: PictureControlMetrics.target)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel([text, below].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint(clear)
    }

    private func button(_ name: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).dynamicTypeSize(...SpectrumType.symbols).frame(width: PictureControlMetrics.target, height: PictureControlMetrics.target).contentShape(Rectangle())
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
