import SwiftUI

/// What the histogram's footer says about the data: the extremes and the mean of the finite values, in the pixels' own units.
public nonisolated struct HistogramStatistics: Sendable, Equatable {
    public var minimum: Float
    public var maximum: Float
    public var mean: Float

    public init(minimum: Float, maximum: Float, mean: Float) {
        self.minimum = minimum
        self.maximum = maximum
        self.mean = mean
    }
}

/// A pure drawing of an intensity histogram, in the look every plot has (`PlotLook`): the counts, grey outside the contrast window,
/// with a draggable handle at each of its edges, the data's min · mean · max (always those words, always the data's own numbers), the
/// window's two edges beneath them (click one to type it), and a footer with the Log y-axis switch and, while the window is narrowed,
/// Reset Range (EMSuiteUI#253). It counts nothing and knows no app: the bins and the statistics come from the caller (computed once
/// per image, off the main actor), the window is two bindings, and the number text is a closure.
///
/// The window is held as FRACTIONS of the data range in [0, 1] (`rangeLo`, `rangeHi`), as a contrast window is applied to the
/// image; a caller that keeps raw values passes a Binding that maps them. The log toggle only scales the BAR HEIGHTS, so the two
/// interact freely: handle positions are intensity-axis fractions either way.
public struct HistogramChart: View {
    let counts: [Int]
    let statistics: HistogramStatistics?
    let rangeLo: Binding<Float>
    let rangeHi: Binding<Float>
    let scale: Float
    let valueText: (Float) -> String
    let reset: (() -> Void)?
    let resetHelp: String

    private static let barHeight: CGFloat = 100

    // Owner decision (R26): linear counts by default — log counts on
    // startup would be unusual; log stays one toggle away.
    @State private var useLog = false
    /// Which window edge is being typed (true = low), nil when none.
    @State private var editingLow: Bool?
    /// Which handle the current drag is moving (nil between drags).
    @State private var draggingHiHandle: Bool?
    /// The least room between the edges for the current drag: taken once, where it began. Taken afresh from every step, an edge held on
    /// the other one would close the window a hundredfold each time.
    @State private var dragGap: Float = 0.01

    /// - `counts`: the bins, low to high; empty draws no bars.
    /// - `statistics`: nil when there is no finite value (no readouts).
    /// - `rangeLo`, `rangeHi`: the contrast window as fractions of the range.
    /// - `scale`: the value a pixel of 1.0 stands for (counts at the tile's maximum, say): the readouts show `value * scale` and
    ///   the window edges are typed in the same units. 1 keeps the pixels' own units.
    /// - `valueText`: the readouts' text for a RAW value (apply `scale` yourself); nil takes `defaultValueText`.
    /// - `reset`: what "Reset Range" does; nil sets the window to the full range.
    /// - `resetHelp`: what the button's tooltip says it does, where that is something else (back to the automatic window, say).
    public init(counts: [Int], statistics: HistogramStatistics?, rangeLo: Binding<Float>, rangeHi: Binding<Float>,
                scale: Float = 1, valueText: ((Float) -> String)? = nil, reset: (() -> Void)? = nil,
                resetHelp: String = "Show the full range of values again") {
        self.counts = counts
        self.statistics = statistics
        self.rangeLo = rangeLo
        self.rangeHi = rangeHi
        self.scale = scale
        self.valueText = valueText ?? { HistogramChart.defaultValueText($0, scale: scale) }
        self.reset = reset
        self.resetHelp = resetHelp
    }

    /// The footer's default text: `value * scale` in the reader's locale, no grouping; whole numbers from 1000 up (a 16-bit count
    /// prints exactly), else 4 significant digits ("0.1235"). Display only.
    public nonisolated static func defaultValueText(_ value: Float, scale: Float = 1, locale: Locale = .autoupdatingCurrent) -> String {
        let shown = Double(value) * Double(HistogramWindowRules.safeScale(scale))
        guard shown.isFinite else { return "—" }
        if abs(shown) >= 1000 {
            return shown.formatted(.number.locale(locale).grouping(.never).precision(.fractionLength(0)))
        }
        return shown.formatted(.number.locale(locale).grouping(.never).precision(.significantDigits(1...4)))
    }

    @Environment(\.roomyControls) private var isRoomy
    @Environment(\.colorSchemeContrast) private var contrast

    /// The numbers under the bars: the size of every plot's numbers, or a step under body in a roomy inspector (EMSuiteUI#295).
    private var readoutFont: Font { isRoomy ? .callout.monospacedDigit() : PlotLook.numberFont }

    private var isWindowed: Bool { rangeLo.wrappedValue > 0 || rangeHi.wrappedValue < 1 }
    private var leastGap: Float { HistogramWindowRules.leastGap(low: rangeLo.wrappedValue, high: rangeHi.wrappedValue) }

    public var body: some View {
        // Read here, so that a drag of an edge redraws the bars.
        let window = (low: CGFloat(rangeLo.wrappedValue), high: CGFloat(rangeHi.wrappedValue))
        VStack(alignment: .leading, spacing: 8) {
            Canvas { context, size in
                draw(context: context, size: size, window: window)
            }
            .frame(height: Self.barHeight)
            .overlay { rangeOverlay }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Intensity histogram")
            .accessibilityValue(histogramAccessibilityValue)
            .accessibilityRepresentation {
                VStack {
                    Slider(value: rangeLo, in: HistogramWindowRules.sliderRange(isLow: true, other: rangeHi.wrappedValue, gap: leastGap))
                        .accessibilityLabel("Lower contrast limit")
                        .accessibilityValue(spokenEdge(rangeLo.wrappedValue))
                    Slider(value: rangeHi, in: HistogramWindowRules.sliderRange(isLow: false, other: rangeLo.wrappedValue, gap: leastGap))
                        .accessibilityLabel("Upper contrast limit")
                        .accessibilityValue(spokenEdge(rangeHi.wrappedValue))
                }
            }

            if let statistics {
                // The data's extremes and mean, captioned the same in every room whatever the window (EMSuiteUI#253: the
                // captions used to turn into "low" / "high" while the window was narrowed, which read as two vocabularies).
                HStack {
                    readout(HistogramWindowRules.statisticsCaptions[0], statistics.minimum)
                    Spacer()
                    readout(HistogramWindowRules.statisticsCaptions[1], statistics.mean)
                    Spacer()
                    readout(HistogramWindowRules.statisticsCaptions[2], statistics.maximum)
                }
                .font(readoutFont)
                .foregroundStyle(.secondary)

                if statistics.maximum > statistics.minimum {
                    // The window's two edges, under the extremes they start at; a click types one. They are the reader's own, so they
                    // stand out from the data's three.
                    HStack(alignment: .firstTextBaseline) {
                        edgeReadout(isLow: true, statistics: statistics)
                        Spacer()
                        Text(HistogramWindowRules.windowCaption).foregroundStyle(.secondary)
                        Spacer()
                        edgeReadout(isLow: false, statistics: statistics)
                    }
                    .font(readoutFont)
                }
            }

            // The footer, under the plot it changes (control-placement §5: "A log switch for the histogram sits in its
            // footer"). One line: the small Log y-axis switch leading, Reset Range trailing while the window is narrowed. As a
            // row of its own it read as a second "Log" beside the picture's (EMSuiteUI#253).
            HStack(spacing: 8) {
                Toggle(isOn: $useLog) {
                    Text(HistogramWindowRules.logSwitchTitle)
                }
                .toggleStyle(.switch)
                .controlSize(isRoomy ? .regular : .mini)
                .font(isRoomy ? .callout : PlotLook.numberFont)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("histogram.log")
                Spacer(minLength: 0)
                if isWindowed {
                    Button("Reset Range") {
                        if let reset { reset() } else { rangeLo.wrappedValue = 0; rangeHi.wrappedValue = 1 }
                    }
                    .font(isRoomy ? .callout : PlotLook.numberFont)
                    .linkButtonStyle()
                    .help(resetHelp)
                }
            }
        }
        .padding(.vertical, 2)
    }

    /// An edge as it stands under the bars. In percent of the range both edges of a narrow window were "0 percent".
    private func spokenEdge(_ fraction: Float) -> String {
        guard let statistics else { return "\(Int(fraction * 100)) percent" }
        return valueText(HistogramWindowRules.edge(fraction: fraction, dataMin: statistics.minimum, dataMax: statistics.maximum))
    }

    private var histogramAccessibilityValue: String {
        guard let statistics else { return "No finite pixel statistics" }
        return "minimum \(valueText(statistics.minimum)), mean \(valueText(statistics.mean)), maximum \(valueText(statistics.maximum))"
    }

    /// The two handles. Instead of tiny per-handle hit areas (which clip at the row edges, making the hi handle at x = w
    /// ungrabbable), the WHOLE histogram takes the drag and moves whichever handle is nearest to the touch point.
    private var rangeOverlay: some View {
        GeometryReader { geo in
            let w = max(geo.size.width, 1)
            let h = geo.size.height
            let loX = CGFloat(rangeLo.wrappedValue) * w
            let hiX = CGFloat(rangeHi.wrappedValue) * w

            ZStack(alignment: .topLeading) {
                handleBar(x: min(max(loX, 1), w - 1), height: h)
                handleBar(x: min(max(hiX, 1), w - 1), height: h)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let f = Float(min(max(value.location.x / w, 0), 1))
                        if draggingHiHandle == nil {
                            draggingHiHandle =
                                abs(f - rangeHi.wrappedValue) < abs(f - rangeLo.wrappedValue)
                            dragGap = leastGap
                        }
                        if draggingHiHandle == true {
                            rangeHi.wrappedValue = HistogramWindowRules.moved(to: f, other: rangeLo.wrappedValue, isLow: false, gap: dragGap)
                        } else {
                            rangeLo.wrappedValue = HistogramWindowRules.moved(to: f, other: rangeHi.wrappedValue, isLow: true, gap: dragGap)
                        }
                    }
                    .onEnded { _ in draggingHiHandle = nil }
            )
        }
    }

    /// A line in the colour of words with a round grip at its top, set off from the bars by a hair of the ground: in the bars' own colour
    /// it disappeared into them.
    private func handleBar(x: CGFloat, height: CGFloat) -> some View {
        Rectangle()
            .fill(PlotInk.selected)
            .frame(width: 1.5, height: height)
            .background { Rectangle().fill(.background).frame(width: 4, height: height) }
            .overlay(alignment: .top) {
                Circle()
                    .fill(.white)
                    .overlay(Circle().strokeBorder(PlotInk.selected, lineWidth: 1.5))
                    .frame(width: 10, height: 10)
                    .offset(y: -4)
            }
            .position(x: x, y: height / 2)
            .allowsHitTesting(false)
    }

    /// The edge readout's spoken name: "Low limit" or "High limit", its value read after it.
    nonisolated static func edgeAccessibilityLabel(isLow: Bool) -> String { isLow ? "Low limit" : "High limit" }

    private func readout(_ label: String, _ value: Float) -> some View {
        VStack(spacing: 1) {
            Text(label)
            Text(valueText(value))
        }
    }

    /// One edge of the contrast window, in the readouts' units (the data's min or max while the window is full); a click
    /// turns it into a numeric field in the same units (Return or blur commits, Escape cancels). Shown only with a real span.
    @ViewBuilder
    private func edgeReadout(isLow: Bool, statistics: HistogramStatistics) -> some View {
        let own = isLow ? rangeLo : rangeHi
        let other = isLow ? rangeHi : rangeLo
        let edge = HistogramWindowRules.edge(fraction: own.wrappedValue,
                                             dataMin: statistics.minimum, dataMax: statistics.maximum)
        Group {
            if editingLow == isLow {
                edgeField(edge: edge, own: own, other: other, isLow: isLow, statistics: statistics)
            } else {
                Button {
                    editingLow = isLow
                } label: {
                    Text(valueText(edge))
                        .frame(minWidth: isRoomy ? RoomyMetrics.target : nil, minHeight: isRoomy ? RoomyMetrics.target : nil)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Click to type the window's \(isLow ? "low" : "high") value")
                // VoiceOver read the bare number ("0", "20109"): the limit's name, its value (Electron-Microscopy-Studio#1023).
                .accessibilityLabel(Self.edgeAccessibilityLabel(isLow: isLow))
                .accessibilityValue(valueText(edge))
                .accessibilityIdentifier(isLow ? "histogram.min" : "histogram.max")
            }
        }
    }

    private func edgeField(edge: Float, own: Binding<Float>, other: Binding<Float>, isLow: Bool,
                           statistics: HistogramStatistics) -> some View {
        let format: FloatingPointFormatStyle<Float> = scale > 1
            ? .number.precision(.fractionLength(0))
            : .number.precision(.significantDigits(1...6))
        return NumberEntryField(title: isLow ? "Window low" : "Window high",
                                value: edge * HistogramWindowRules.safeScale(scale), format: format,
                                focusOnAppear: true, onFinish: { editingLow = nil }) { typed in
            if let typed {
                own.wrappedValue = HistogramWindowRules.commit(
                    typed: typed, scale: scale, other: other.wrappedValue, isLow: isLow,
                    dataMin: statistics.minimum, dataMax: statistics.maximum, gap: leastGap)
            }
        }
        .labelsHidden()   // the title stays for accessibility; drawn beside the field it wrapped ("Win-dow high")
        .textFieldStyle(.roundedBorder)
        .controlSize(.small)
        .multilineTextAlignment(.trailing)
        .frame(width: NumericFieldMetrics.width)
        .accessibilityIdentifier(isLow ? "histogram.min.field" : "histogram.max.field")
    }

    /// The counts as every plot draws what was measured, a line on a soft fill: in its ink inside the window. Outside it, where the picture is
    /// all black or all white, they are pale and gray on a ground one shade off, which shows the window also where there is nothing to count.
    private func draw(context: GraphicsContext, size: CGSize, window: (low: CGFloat, high: CGFloat)) {
        let scheme = context.environment.colorScheme, increased = contrast == .increased
        let line = outline(in: size), base = size.height - PlotLook.baseWidth
        var area = line
        if !line.isEmpty { area.addLine(to: CGPoint(x: size.width, y: base)); area.addLine(to: CGPoint(x: 0, y: base)); area.closeSubpath() }
        let inside = Path(CGRect(x: window.low * size.width, y: 0, width: max(window.high - window.low, 0) * size.width, height: size.height))
        var kept = context, cut = context
        kept.clip(to: inside)
        cut.clip(to: inside, options: .inverse)
        cut.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: base)), with: .color(.primary.opacity(increased ? 0.09 : 0.05)))
        for (part, ink, fill, stroke) in [(kept, PlotInk.measured, 0.4, 1.0), (cut, .background, 0.2, 0.7)] {
            let color = ink.color(in: scheme)
            part.fill(area, with: .color(color.opacity(increased ? fill * 1.5 : fill)))
            part.stroke(line, with: .color(color.opacity(increased ? 1 : stroke)), style: StrokeStyle(lineWidth: increased ? 1.5 : 1, lineJoin: .round))
        }
        context.stroke(
            Path { $0.move(to: CGPoint(x: 0, y: base + PlotLook.baseWidth / 2)); $0.addLine(to: CGPoint(x: size.width, y: base + PlotLook.baseWidth / 2)) },
            with: .color(PlotRule.base.color(increasedContrast: increased)),
            lineWidth: PlotLook.baseWidth
        )
    }

    /// The tops of all the bars in one line, a step at each bin's edge: 256 bars are a point wide each, and a gap after every one made a comb
    /// of them. Empty for degenerate (all-equal) data, which leaves the base line.
    private func outline(in size: CGSize) -> Path {
        let tallest = counts.max() ?? 0
        guard tallest > 0 else { return Path() }
        func share(_ count: Int) -> CGFloat {
            CGFloat(useLog ? log1p(Double(count)) / log1p(Double(tallest)) : Double(count) / Double(tallest))
        }
        // The tallest bar leaves the line its own width under the canvas's edge.
        let top: CGFloat = 1, base = size.height - PlotLook.baseWidth, width = size.width / CGFloat(counts.count)
        return Path { path in
            for (i, count) in counts.enumerated() {
                let y = base - share(count) * (base - top), left = CGPoint(x: CGFloat(i) * width, y: y)
                if i == 0 { path.move(to: left) } else { path.addLine(to: left) }
                path.addLine(to: CGPoint(x: left.x + width, y: y))
            }
        }
    }
}

/// The window edge a typed value maps to — pure, so the rules are testable without a view. (The readouts' text is the caller's
/// formatter, or `HistogramChart.defaultValueText`.)
public nonisolated enum HistogramWindowRules {
    /// The captions over the data's three numbers, fixed whatever the window (EMSuiteUI#253).
    public static let statisticsCaptions = ["min", "mean", "max"]
    /// The word between the window's two edges.
    public static let windowCaption = "window"
    /// The footer switch's words: it scales the bars' heights, not the picture.
    public static let logSwitchTitle = "Log y-axis"

    /// A non-positive scale is meaningless; 1 stands in.
    public static func safeScale(_ scale: Float) -> Float { scale > 0 ? scale : 1 }

    /// The pixel value at a window fraction of the data range.
    public static func edge(fraction: Float, dataMin: Float, dataMax: Float) -> Float {
        dataMin + fraction * (dataMax - dataMin)
    }

    /// The least room between the two edges of a window from `low` to `high`, as a fraction of the data's range: a hundredth of the window,
    /// so that a narrow one can be refined by hand, and at most a hundredth of the range. One hot pixel stretches the range until the
    /// automatic window is a three-hundredth of it, and a hundredth of the range was three times that window. Never zero: from 10⁻⁶ on
    /// a `Float` near 1 still tells the edges apart.
    public static func leastGap(low: Float, high: Float) -> Float {
        let window = high - low
        return window.isFinite ? min(max(window / 100, 1e-6), 0.01) : 0.01
    }

    /// Where an edge comes to stand that is moved to `fraction`: inside the range, and `gap` clear of the other edge.
    public static func moved(to fraction: Float, other: Float, isLow: Bool, gap: Float) -> Float {
        guard !fraction.isNaN else { return isLow ? 0 : 1 }
        let inside = min(max(fraction, 0), 1)
        return isLow ? min(inside, max(other - gap, 0)) : max(inside, min(other + gap, 1))
    }

    /// What VoiceOver's slider for an edge runs over: from the range's end to the other edge, less `gap`. Never empty, whatever the window.
    static func sliderRange(isLow: Bool, other: Float, gap: Float) -> ClosedRange<Float> {
        isLow ? 0...max(min(other, 1) - gap, 1e-6) : min(max(other, 0) + gap, 1 - 1e-6)...1
    }

    /// The window fraction a typed value (in `scale` units) stands for, clamped to 0...1. On its own side of the other edge it is taken as
    /// typed, however wide the window is that it is typed into; one that is past the other edge stops `gap` short of it (`leastGap` of the
    /// window shown). `dataMin`/`dataMax` default to 0...1 (pixels already normalised to the scale).
    public static func commit(typed: Float, scale: Float, other: Float, isLow: Bool,
                              dataMin: Float = 0, dataMax: Float = 1, gap: Float = 0.01) -> Float {
        let span = dataMax - dataMin
        guard span > 0 else { return isLow ? 0 : 1 }
        let fraction = (typed / safeScale(scale) - dataMin) / span
        let isOnItsSide = isLow ? fraction < other : fraction > other
        return moved(to: fraction, other: other, isLow: isLow, gap: isOnItsSide ? min(gap, 1e-6) : gap)
    }
}
