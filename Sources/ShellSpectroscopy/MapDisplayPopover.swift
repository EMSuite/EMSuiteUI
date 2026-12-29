//
//  MapDisplayPopover.swift
//  Role: the popover a map tile's name opens, on iPad its scale bar (the Spectroscopy room's display popover, one control for both apps): an element map's colour, the HAADF's colormap or the colour mix's
//        members, then the map's histogram with its contrast-window handles and a gamma slider. Values and bindings come in; it knows no model. `MapHistogram` bins a map's values (pure).
//

import ShellControls
import ShellInspector
import ShellMetal
import SwiftUI

/// The bins of a map's histogram, pure.
public nonisolated enum MapHistogram {
    /// `count` bins over `range` (nil: the finite values' own range), NaN and infinite values skipped; a value outside `range` lands in the end bin. Empty when there is no span.
    public static func bins(values: [Float], count: Int = 64, range: ClosedRange<Float>? = nil) -> [Int] {
        let finite = values.filter(\.isFinite)
        guard count > 0, let lo = range?.lowerBound ?? finite.min(), let hi = range?.upperBound ?? finite.max(), hi > lo else { return [] }
        var out = [Int](repeating: 0, count: count)
        let k = Float(count) / (hi - lo)
        for v in finite { out[min(max(Int((v - lo) * k), 0), count - 1)] += 1 }
        return out
    }

    public static func bins(values: [Double], count: Int = 64, range: ClosedRange<Double>? = nil) -> [Int] {
        bins(values: values.map(Float.init), count: count, range: range.map { Float($0.lowerBound)...Float($0.upperBound) })
    }

    /// The extremes and the mean of the finite values; nil when there are none.
    public static func statistics(of values: [Float]) -> HistogramStatistics? {
        let finite = values.filter(\.isFinite)
        guard let lo = finite.min(), let hi = finite.max() else { return nil }
        return HistogramStatistics(minimum: lo, maximum: hi, mean: finite.reduce(0, +) / Float(finite.count))
    }
}

/// The histogram section of the popover: the bins over the map's range, the footer's statistics, the section's title and the value a bin of 1.0 stands for.
public struct MapDisplayHistogram: Sendable, Equatable {
    public var counts: [Int]
    public var statistics: HistogramStatistics
    public var title: String
    public var scale: Float

    public init(counts: [Int], statistics: HistogramStatistics, title: String, scale: Float = 1) {
        self.counts = counts; self.statistics = statistics; self.title = title; self.scale = scale
    }
}

public struct MapDisplayPopover: View {
    public enum Kind {
        case element(color: Binding<RegionColor>)
        case reference(colormap: Binding<ColormapKind>)
        case mix(items: [MapColorItem], isIn: (String) -> Bool, toggle: (String) -> Void)
    }

    private let kind: Kind
    private let histogram: MapDisplayHistogram?
    private let low: Binding<Double>
    private let high: Binding<Double>
    private let gamma: Binding<Double>
    private let reset: (() -> Void)?
    private let resetHelp: String
    private let offersReset: Bool?
    // Only what a picked colour resolves against: `@Environment(\.self)` re-evaluated the popover on every environment change (#129).
    @Environment(\.colorScheme) private var colorScheme

    /// `low`, `high`, `gamma`: the map's `MapAdjustment` fields (the window as fractions of the histogram's range). `reset`: what Reset Range does (nil: the full range),
    /// `resetHelp` its tooltip, `offersReset` whether it would change something (nil: while the window is narrower than the range), as in `HistogramChart`.
    public init(kind: Kind, histogram: MapDisplayHistogram?,
                low: Binding<Double>, high: Binding<Double>, gamma: Binding<Double>, reset: (() -> Void)? = nil,
                resetHelp: String = MapDisplayPopover.fullRangeHelp, offersReset: Bool? = nil) {
        self.kind = kind; self.histogram = histogram; self.low = low; self.high = high; self.gamma = gamma; self.reset = reset
        self.resetHelp = resetHelp; self.offersReset = offersReset
    }

    /// What Reset Range does where it opens the window to everything there is.
    public nonisolated static let fullRangeHelp = "Show the full range of values"

    /// The environment a picked colour resolves in: the appearance it was picked under, nothing else read.
    static func resolving(_ scheme: ColorScheme) -> EnvironmentValues {
        var values = EnvironmentValues()
        values.colorScheme = scheme
        return values
    }

    public var body: some View {
        #if os(macOS)
        form
        #else
        list
        #endif
    }

    #if !os(macOS)
    /// iPad: plain rows. A `Form` is a scrolling list there and has no height of its own, so a popover around one comes out a strip.
    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                switch kind {
                case .element(let color):
                    ColorPicker("Colour", selection: picked(color), supportsOpacity: false)
                        .frame(minHeight: PictureControlMetrics.target)
                        .accessibilityIdentifier("maps.color")
                case .reference(let colormap):
                    LabeledContent("Colormap") { colormapPicker(colormap) }
                        .frame(minHeight: PictureControlMetrics.target)
                case .mix(let items, let isIn, let toggle):
                    Text("Maps in the colour mix").font(.headline).accessibilityAddTraits(.isHeader)
                    mixToggles(items, isIn: isIn, toggle: toggle).frame(minHeight: PictureControlMetrics.target)
                }
                if let histogram {
                    Divider().padding(.vertical, 4)
                    Text(histogram.title).font(.headline).accessibilityAddTraits(.isHeader)
                    chart(histogram)
                    AdjustmentSlider("Gamma", value: gamma, in: 0.2...3, defaultValue: 1)
                }
            }
            .padding(4)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
    #endif

    private func picked(_ color: Binding<RegionColor>) -> Binding<Color> {
        Binding(get: { color.wrappedValue.color }, set: { color.wrappedValue = RegionColor($0, resolvedIn: Self.resolving(colorScheme)) })
    }

    private func colormapPicker(_ colormap: Binding<ColormapKind>) -> some View {
        Picker("Colormap", selection: colormap) {
            ForEach(ColormapKind.nonCyclic) { kind in
                Label { Text(kind.displayName) } icon: { Colormaps.swatch(kind).clipShape(RoundedRectangle(cornerRadius: 2)) }.tag(kind)
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("maps.colormap")
    }

    private func mixToggles(_ items: [MapColorItem], isIn: @escaping (String) -> Bool, toggle: @escaping (String) -> Void) -> some View {
        ForEach(items) { item in
            Toggle(item.title, isOn: Binding(get: { isIn(item.id) }, set: { _ in toggle(item.id) }))
                .listToggleStyle()
                .accessibilityIdentifier("maps.mix.\(item.id)")
        }
    }

    private func chart(_ histogram: MapDisplayHistogram) -> some View {
        HistogramChart(counts: histogram.counts, statistics: histogram.statistics,
                       rangeLo: Binding(get: { Float(low.wrappedValue) }, set: { low.wrappedValue = Double($0) }),
                       rangeHi: Binding(get: { Float(high.wrappedValue) }, set: { high.wrappedValue = Double($0) }),
                       scale: histogram.scale, reset: reset, resetHelp: resetHelp, offersReset: offersReset)
    }

    private var form: some View {
        Form {
            Section {
                switch kind {
                case .element(let color): ColorPicker("Colour", selection: picked(color), supportsOpacity: false).accessibilityIdentifier("maps.color")
                case .reference(let colormap): colormapPicker(colormap)
                case .mix(let items, let isIn, let toggle): mixToggles(items, isIn: isIn, toggle: toggle)
                }
            } header: {
                if case .mix = kind { Text("Maps in the colour mix") }
            }
            if let histogram {
                Section(histogram.title) {
                    chart(histogram)
                        .help("Drag the handles to set this map's contrast window.")
                    AdjustmentSlider("Gamma", value: gamma, in: 0.2...3, defaultValue: 1)
                }
            }
        }
    }
}
