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
/// with a draggable handle at each of its edges and the edge's number under it (click one to type it), the data's min · mean · max
/// (always those words, always the data's own numbers), and a footer with the Log y-axis switch and, while the window is narrowed,
/// Reset Range (EMSuiteUI#253). It counts nothing and knows no app: the bins and the statistics come from the caller (computed once
/// per image, off the main actor), the window is two bindings, and the number text is a closure.
///
/// With a `HistogramDetail` it shows the part of the range around a narrow window, as one hot pixel makes it, which stretches the range: an
/// arrow at min or max says that the range goes on there, and the footer's All values switch draws all of it.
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
    let offersReset: Bool?
    let detail: HistogramDetail?

    private static let barHeight: CGFloat = 100
    /// Across the grip of a handle, which stands on the base line between the bars and the handle's number: nothing of the bars is under
    /// the finger that holds it.
    private var gripSize: CGFloat { isRoomy ? 22 : 10 }
    /// The bars where the caller's bins do not say how many.
    private static let barCount = 96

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
    /// The part of the range shown last (`HistogramPart`), which holds while a handle is dragged; nil until the first window is fitted.
    @State private var lastPart: ClosedRange<Float>?
    /// The whole range is drawn although a part of it would be.
    @State private var showsAll = false

    /// - `counts`: the bins, low to high; empty draws no bars.
    /// - `statistics`: nil when there is no finite value (no readouts).
    /// - `rangeLo`, `rangeHi`: the contrast window as fractions of the range.
    /// - `scale`: the value a pixel of 1.0 stands for (counts at the tile's maximum, say): the readouts show `value * scale` and
    ///   the window edges are typed in the same units. 1 keeps the pixels' own units.
    /// - `valueText`: the readouts' text for a RAW value (apply `scale` yourself); nil takes `defaultValueText`.
    /// - `reset`: what "Reset Range" does; nil sets the window to the full range.
    /// - `resetHelp`: what the button's tooltip says it does, where that is something else (back to the automatic window, say).
    /// - `offersReset`: whether the button is there, for a `reset` that leads somewhere else than to the full range: true while it would
    ///   change something. nil: while the window is narrower than the range.
    /// - `detail`: the image's values, to draw a part of the range from; nil always draws `counts` over the whole range.
    public init(counts: [Int], statistics: HistogramStatistics?, rangeLo: Binding<Float>, rangeHi: Binding<Float>,
                scale: Float = 1, valueText: ((Float) -> String)? = nil, reset: (() -> Void)? = nil,
                resetHelp: String = "Show the full range of values again", offersReset: Bool? = nil, detail: HistogramDetail? = nil) {
        self.counts = counts
        self.statistics = statistics
        self.rangeLo = rangeLo
        self.rangeHi = rangeHi
        self.scale = scale
        self.valueText = valueText ?? { HistogramChart.defaultValueText($0, scale: scale) }
        self.reset = reset
        self.resetHelp = resetHelp
        self.offersReset = offersReset
        // An image of one value has no range to show a part of.
        self.detail = statistics.map { $0.maximum > $0.minimum } == true ? detail : nil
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

    /// The part of the range that fits the window now. It stands still under a handle that is dragged.
    private var fittedPart: ClosedRange<Float> {
        guard detail != nil else { return HistogramPart.whole }
        if draggingHiHandle != nil, let lastPart { return lastPart }
        return HistogramPart.around(low: rangeLo.wrappedValue, high: rangeHi.wrappedValue, last: lastPart)
    }

    /// The bars over `part`: the caller's bins, or what the detail counts there.
    private func bars(over part: ClosedRange<Float>) -> [Double] {
        guard let detail, detail.isComplete || part != HistogramPart.whole else { return counts.map(Double.init) }
        return detail.counts(in: part, bins: counts.isEmpty ? Self.barCount : counts.count)
    }

    public var body: some View {
        // Read here, so that a drag of an edge redraws the bars.
        let fitted = fittedPart, part = showsAll ? HistogramPart.whole : fitted
        let window = (low: CGFloat(min(max(HistogramPart.place(of: rangeLo.wrappedValue, in: part), 0), 1)),
                      high: CGFloat(min(max(HistogramPart.place(of: rangeHi.wrappedValue, in: part), 0), 1)))
        let bars = bars(over: part)
        VStack(alignment: .leading, spacing: 8) {
            // The lower half of a grip hangs over the bars' edge, and the numbers begin under it: in a roomy inspector a number is a finger's
            // target of 44 points, which would take the press meant for the grip.
            VStack(spacing: isRoomy ? gripSize / 2 : gripSize / 2 + 2) {
                Canvas { context, size in
                    draw(bars, context: context, size: size, window: window)
                }
                .frame(height: Self.barHeight)
                .overlay { rangeOverlay(part, window: window) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Intensity histogram")
                .accessibilityValue(spokenHistogram(part))
                .accessibilityRepresentation { spokenHandles(part) }

                if let statistics, statistics.maximum > statistics.minimum {
                    // The window's two numbers, each under its own handle; a click types one. They are the reader's own, so they stand
                    // out from the data's three.
                    HistogramNumbersLayout(low: window.low, high: window.high) {
                        edgeReadout(isLow: true, statistics: statistics)
                        edgeReadout(isLow: false, statistics: statistics)
                    }
                    .font(readoutFont)
                }
            }
            if let statistics { extremes(statistics, part: part) }
            footer(hasPart: fitted != HistogramPart.whole)
        }
        .padding(.vertical, 2)
        .onChange(of: fitted, initial: true) { lastPart = fitted }
    }

    /// The data's extremes and mean, captioned the same in every room whatever the window (EMSuiteUI#253: the captions used to turn into
    /// "low" / "high" while the window was narrowed, which read as two vocabularies), on one line where they fit. An arrow at one of them
    /// says that the range goes on there past the chart's end.
    private func extremes(_ statistics: HistogramStatistics, part: ClosedRange<Float>) -> some View {
        let words = HistogramWindowRules.statisticsCaptions
        let values = [statistics.minimum, statistics.mean, statistics.maximum].map(valueText)
        let before = part.lowerBound > 0 ? "\u{2190} " : "", after = part.upperBound < 1 ? " \u{2192}" : ""
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                Text(verbatim: "\(before)\(words[0]) \(values[0])").accessibilityLabel(Text(verbatim: "\(words[0]) \(values[0])"))
                Spacer(minLength: 0)
                Text(verbatim: "\(words[1]) \(values[1])")
                Spacer(minLength: 0)
                Text(verbatim: "\(words[2]) \(values[2])\(after)").accessibilityLabel(Text(verbatim: "\(words[2]) \(values[2])"))
            }
            HStack {
                column(words[0], values[0], drawn: before + words[0])
                Spacer()
                column(words[1], values[1])
                Spacer()
                column(words[2], values[2], drawn: words[2] + after)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .font(readoutFont)
        .foregroundStyle(.secondary)
    }

    /// `drawn` is the caption with its arrow, which is not read out.
    private func column(_ caption: String, _ value: String, drawn: String? = nil) -> some View {
        VStack(spacing: 1) {
            Text(verbatim: drawn ?? caption).accessibilityLabel(Text(verbatim: caption))
            Text(verbatim: value)
        }
    }

    /// The footer, under the plot it changes (control-placement §5: "A log switch for the histogram sits in its footer"): the small Log
    /// y-axis switch leading, Reset Range trailing while there is something to reset, one line where they fit. As a row of its own the switch
    /// read as a second "Log" beside the picture's (EMSuiteUI#253). Under it, where only a part of the range is drawn, the switch that
    /// draws all of it.
    @ViewBuilder private func footer(hasPart: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                logSwitch
                Spacer(minLength: 0)
                resetButton
            }
            VStack(alignment: .leading, spacing: 8) {
                logSwitch
                resetButton
            }
        }
        if hasPart {
            footerSwitch(HistogramWindowRules.allValuesTitle, isOn: $showsAll)
                .help(HistogramWindowRules.allValuesHelp)
                .accessibilityIdentifier("histogram.all")
        }
    }

    private var logSwitch: some View {
        footerSwitch(HistogramWindowRules.logSwitchTitle, isOn: $useLog).accessibilityIdentifier("histogram.log")
    }

    /// The words at the left and the switch right after them, in one line with the switch over it or under it.
    private func footerSwitch(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            ZStack(alignment: .leading) {
                Text(HistogramWindowRules.logSwitchTitle).hidden()
                Text(title)
            }
        }
        .toggleStyle(.switch)
        .controlSize(isRoomy ? .regular : .mini)
        .font(isRoomy ? .callout : PlotLook.numberFont)
        .foregroundStyle(.secondary)
        .fixedSize()
        .accessibilityLabel(Text(verbatim: title))
    }

    @ViewBuilder private var resetButton: some View {
        if offersReset ?? isWindowed {
            Button("Reset Range") {
                if let reset { reset() } else { rangeLo.wrappedValue = 0; rangeHi.wrappedValue = 1 }
            }
            .font(isRoomy ? .callout : PlotLook.numberFont)
            .linkButtonStyle()
            .help(resetHelp)
        }
    }

    /// The handles as VoiceOver moves them: over the part of the range that is drawn, so that a step is a step on the chart.
    private func spokenHandles(_ part: ClosedRange<Float>) -> some View {
        VStack {
            Slider(value: rangeLo, in: HistogramWindowRules.sliderRange(isLow: true, other: rangeHi.wrappedValue, gap: leastGap, part: part))
                .accessibilityLabel("Lower contrast limit")
                .accessibilityValue(spokenEdge(rangeLo.wrappedValue))
            Slider(value: rangeHi, in: HistogramWindowRules.sliderRange(isLow: false, other: rangeLo.wrappedValue, gap: leastGap, part: part))
                .accessibilityLabel("Upper contrast limit")
                .accessibilityValue(spokenEdge(rangeHi.wrappedValue))
        }
    }

    /// An edge as it stands under the bars. In percent of the range both edges of a narrow window were "0 percent".
    private func spokenEdge(_ fraction: Float) -> String {
        guard let statistics else { return "\(Int(fraction * 100)) percent" }
        return valueText(HistogramWindowRules.edge(fraction: fraction, dataMin: statistics.minimum, dataMax: statistics.maximum))
    }

    private func spokenHistogram(_ part: ClosedRange<Float>) -> String {
        guard let statistics else { return "No finite pixel statistics" }
        let numbers = "minimum \(valueText(statistics.minimum)), mean \(valueText(statistics.mean)), maximum \(valueText(statistics.maximum))"
        return part == HistogramPart.whole ? numbers : "\(numbers), drawn from \(spokenEdge(part.lowerBound)) to \(spokenEdge(part.upperBound))"
    }

    /// The two handles. Instead of tiny per-handle hit areas (which clip at the row edges, making the hi handle at x = w
    /// ungrabbable), the WHOLE histogram takes the drag and moves whichever handle is nearest to the touch point.
    private func rangeOverlay(_ part: ClosedRange<Float>, window: (low: CGFloat, high: CGFloat)) -> some View {
        GeometryReader { geo in
            let w = max(geo.size.width, 1)
            let h = geo.size.height

            ZStack(alignment: .topLeading) {
                handleBar(x: min(max(window.low * w, 1), w - 1), height: h)
                handleBar(x: min(max(window.high * w, 1), w - 1), height: h)
            }
            // As far as the grips reach over the chart's edges.
            .contentShape(Rectangle().inset(by: -gripSize / 2))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let f = HistogramPart.fraction(at: Float(value.location.x / w), in: part)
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

    /// A line in the colour of words with a round grip on the base line, set off from the bars by a hair of the ground: in the bars' own
    /// colour it disappeared into them. Two points wide: one and a half were drawn as two under one handle and as one under the other,
    /// because a frame's edges move to whole pixels one by one.
    private func handleBar(x: CGFloat, height: CGFloat) -> some View {
        Rectangle()
            .fill(PlotInk.selected)
            .frame(width: 2, height: height)
            .background { Rectangle().fill(.background).frame(width: 4, height: height) }
            .overlay(alignment: .bottom) {
                Circle()
                    .fill(.white)
                    .overlay(Circle().strokeBorder(PlotInk.selected, lineWidth: 1.5))
                    .frame(width: gripSize, height: gripSize)
                    .offset(y: gripSize / 2)
            }
            .position(x: x, y: height / 2)
            .allowsHitTesting(false)
    }

    /// The edge readout's spoken name: "Low limit" or "High limit", its value read after it.
    nonisolated static func edgeAccessibilityLabel(isLow: Bool) -> String { isLow ? "Low limit" : "High limit" }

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
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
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
    private func draw(_ bars: [Double], context: GraphicsContext, size: CGSize, window: (low: CGFloat, high: CGFloat)) {
        let scheme = context.environment.colorScheme, increased = contrast == .increased
        let line = outline(of: bars, in: size), base = size.height - PlotLook.baseWidth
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
    private func outline(of bars: [Double], in size: CGSize) -> Path {
        let tallest = bars.max() ?? 0
        guard tallest > 0 else { return Path() }
        func share(_ count: Double) -> CGFloat {
            CGFloat(useLog ? log1p(count) / log1p(tallest) : count / tallest)
        }
        // The tallest bar leaves the line its own width under the canvas's edge.
        let top: CGFloat = 1, base = size.height - PlotLook.baseWidth, width = size.width / CGFloat(bars.count)
        return Path { path in
            for (i, count) in bars.enumerated() {
                let y = base - share(count) * (base - top), left = CGPoint(x: CGFloat(i) * width, y: y)
                if i == 0 { path.move(to: left) } else { path.addLine(to: left) }
                path.addLine(to: CGPoint(x: left.x + width, y: y))
            }
        }
    }
}

/// The window's two numbers on one line, each under its handle.
struct HistogramNumbersLayout: Layout {
    /// Where the handles stand, as shares of the width.
    let low: CGFloat, high: CGFloat

    /// Each number has half the line at most, and is drawn smaller where it needs more.
    private func sizes(_ subviews: Subviews, width: CGFloat?) -> [CGSize] {
        let half = width.map { max($0 - 8, 0) / 2 }
        return subviews.map { $0.sizeThatFits(ProposedViewSize(width: half, height: nil)) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil }, sizes = sizes(subviews, width: width)
        return CGSize(width: width ?? sizes.reduce(8) { $0 + $1.width }, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = sizes(subviews, width: bounds.width)
        guard sizes.count == 2 else { return }
        let starts = HistogramWindowRules.numberStarts(low: low * bounds.width, high: high * bounds.width, lowWidth: sizes[0].width,
                                                       highWidth: sizes[1].width, in: bounds.width)
        for (index, start) in [starts.low, starts.high].enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + start, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(sizes[index]))
        }
    }
}

/// The window edge a typed value maps to — pure, so the rules are testable without a view. (The readouts' text is the caller's
/// formatter, or `HistogramChart.defaultValueText`.)
public nonisolated enum HistogramWindowRules {
    /// The captions over the data's three numbers, fixed whatever the window (EMSuiteUI#253).
    public static let statisticsCaptions = ["min", "mean", "max"]
    /// The footer switch's words: it scales the bars' heights, not the picture.
    public static let logSwitchTitle = "Log y-axis"
    /// The switch that draws every value where the chart shows a part of the range. Not "Full Range": that is a contrast window's name.
    public static let allValuesTitle = "All values"
    static let allValuesHelp = "The chart shows the part of the range around the contrast window. Switch this on to draw every value. "
        + "The picture does not change."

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

    /// What VoiceOver's slider for an edge runs over: from the end of the `part` drawn to the other edge, less `gap`. Never empty, whatever
    /// the window.
    static func sliderRange(isLow: Bool, other: Float, gap: Float, part: ClosedRange<Float> = HistogramPart.whole) -> ClosedRange<Float> {
        let start = part.lowerBound, end = part.upperBound
        return isLow ? start...max(min(other, end) - gap, start + 1e-6) : min(max(other, start) + gap, end - 1e-6)...end
    }

    /// Where the window's two numbers begin on a line `width` long: each centred under its handle (`low`, `high`, in points from the line's
    /// start), inside the line, and `gap` clear of the other. Two that would meet make way by equal parts, as far as the line's ends let them.
    static func numberStarts(low: CGFloat, high: CGFloat, lowWidth: CGFloat, highWidth: CGFloat, in width: CGFloat, gap: CGFloat = 8)
        -> (low: CGFloat, high: CGFloat) {
        let last = max(width - highWidth, 0)
        let first = min(max(low - lowWidth / 2, 0), max(width - lowWidth, 0)), second = min(max(high - highWidth / 2, 0), last)
        let missing = first + lowWidth + gap - second
        guard missing > 0 else { return (first, second) }
        let moved = min(max(first - missing / 2, 0) + lowWidth + gap, last)
        return (max(moved - gap - lowWidth, 0), moved)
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
