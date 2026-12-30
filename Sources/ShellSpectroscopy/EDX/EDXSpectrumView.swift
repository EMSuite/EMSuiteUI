//
//  EDXSpectrumView.swift
//  Role: the EDX room's spectrum: the region's counts against energy, the picked elements' alpha lines named over it, and, once
//        the fit has run, the fitted continuum and the model on the fit's own energy axis. One `Canvas`, in the look every plot has
//        (`PlotLook`). Zoom is a pinch about the pointer or the scroll wheel, pan is a drag in the plot, a drag along an axis zooms that
//        axis, a double click returns to the automatic window (`EDXRoomState.window`, `yZoom`). Under a finger a tap reads an energy (`SpectrumCursor`).
//        Presentation only: the numbers are `EDXSession.plot`'s; the window rules are `EDXSpectrumWindow` (pure).
//

import ShellControls
import SwiftUI
import ShellEDXModel

/// The energy window's arithmetic, pure: it always stays inside the spectrum's range and never gets narrower than two channels.
public nonisolated enum EDXSpectrumWindow {
    /// The narrowest window a zoom reaches: two channels, and never under 0.01 keV. Closer in at zero every energy would be smaller than 0.001
    /// and lose the power of ten it is written with: "−4 … 4" for −0.0004 to 0.0004 keV.
    public static func leastSpan(energyStep: Double) -> Double { max(2 * energyStep, 0.01) }

    /// Where the numbers under the energy axis stand, their middles, for `ticks` and numbers `widths` wide: each under its tick, the last one no
    /// further than `end`, where the canvas ends. Nil for a number that would come nearer than `gap` to the one before it; its tick
    /// stays, and the next number has the room.
    static func numberPlaces(ticks: [CGFloat], widths: [CGFloat], end: CGFloat, gap: CGFloat = 4) -> [CGFloat?] {
        var taken = -CGFloat.infinity
        return zip(ticks, widths).map { x, width in
            let middle = min(x, end - width / 2)
            guard middle - width / 2 >= taken + gap else { return nil }
            taken = middle + width / 2
            return middle
        }
    }

    public static func clamp(_ w: ClosedRange<Double>, domain: ClosedRange<Double>, minimumSpan: Double) -> ClosedRange<Double> {
        let full = domain.upperBound - domain.lowerBound
        let span = min(max(w.upperBound - w.lowerBound, minimumSpan), full)
        let lo = min(max(w.lowerBound, domain.lowerBound), domain.upperBound - span)
        return lo...(lo + span)
    }

    /// Zoom by `factor` (> 1 shows less) about the fraction `anchor` (0...1) of the window.
    public static func zoomed(_ w: ClosedRange<Double>, factor: Double, anchor: Double, domain: ClosedRange<Double>, minimumSpan: Double) -> ClosedRange<Double> {
        guard factor.isFinite, factor > 0 else { return w }
        let span = (w.upperBound - w.lowerBound) / factor
        let pivot = w.lowerBound + anchor * (w.upperBound - w.lowerBound)
        let lo = pivot - anchor * span
        return clamp(lo...(lo + span), domain: domain, minimumSpan: minimumSpan)
    }

    /// Pan by a fraction of the window (positive moves the window to higher energy).
    public static func panned(_ w: ClosedRange<Double>, byFraction f: Double, domain: ClosedRange<Double>, minimumSpan: Double) -> ClosedRange<Double> {
        let d = f * (w.upperBound - w.lowerBound)
        return clamp((w.lowerBound + d)...(w.upperBound + d), domain: domain, minimumSpan: minimumSpan)
    }

    /// One keyboard or VoiceOver step on the window (EMSuiteUI#126: the spectrum's zoom and pan were pointer-only): zoom in or out by
    /// 1.5 about the middle, pan by a tenth of the window. The same rules as the pointer's, so the window stays inside the spectrum.
    public nonisolated enum Step: Sendable, CaseIterable {
        case zoomIn, zoomOut, panToLower, panToHigher

        public var name: String {
            switch self {
            case .zoomIn: "Zoom In"
            case .zoomOut: "Zoom Out"
            case .panToLower: "Show Lower Energies"
            case .panToHigher: "Show Higher Energies"
            }
        }
    }

    public static func stepped(_ w: ClosedRange<Double>, _ step: Step, domain: ClosedRange<Double>, minimumSpan: Double) -> ClosedRange<Double> {
        switch step {
        case .zoomIn: zoomed(w, factor: 1.5, anchor: 0.5, domain: domain, minimumSpan: minimumSpan)
        case .zoomOut: zoomed(w, factor: 1 / 1.5, anchor: 0.5, domain: domain, minimumSpan: minimumSpan)
        case .panToLower: panned(w, byFraction: -0.1, domain: domain, minimumSpan: minimumSpan)
        case .panToHigher: panned(w, byFraction: 0.1, domain: domain, minimumSpan: minimumSpan)
        }
    }

    /// The whole axis of a spectrum.
    static func domain(of plot: EDXPlot) -> ClosedRange<Double> {
        let end = plot.energyStart + plot.energyStep * Double(plot.data.count)
        return plot.energyStart...max(end, plot.energyStart + plot.energyStep)
    }

    static func minimumSpan(of plot: EDXPlot) -> Double { leastSpan(energyStep: plot.energyStep) }

    /// The window drawn: the chosen one inside the spectrum, or the automatic one.
    static func shown(_ window: ClosedRange<Double>?, plot: EDXPlot, markers: [EDXMarker]) -> ClosedRange<Double> {
        clamp(window ?? EDXRoomFormat.autoWindow(plot: plot, markers: markers), domain: domain(of: plot), minimumSpan: minimumSpan(of: plot))
    }

    /// Channels below this energy are the detector's strobe peak and do not set the count axis' scale.
    public static let strobeCeilingKeV = 0.1

    /// Tick positions inside `w`: a step of 1, 2 or 5 times a power of ten giving about six ticks.
    public static func ticks(in w: ClosedRange<Double>) -> [Double] {
        let span = w.upperBound - w.lowerBound
        guard span > 0 else { return [] }
        let raw = span / 6
        let mag = pow(10, floor(log10(raw)))
        let step = [1.0, 2, 5, 10].map { $0 * mag }.first { $0 >= raw } ?? 10 * mag
        var out: [Double] = []
        var t = (w.lowerBound / step).rounded(.up) * step
        while t <= w.upperBound + 1e-9 { out.append(t); t += step }
        return out
    }
}

/// What a drag on the spectrum does, decided by where it starts (pure): under the plot the energy axis, left of it the counts axis, inside it a pan.
public nonisolated enum EDXSpectrumDrag {
    public enum Zone: Equatable { case energyAxis, countsAxis, plot }

    public static func zone(start: CGPoint, size: CGSize) -> Zone { zone(start: start, size: size, axisHeight: EDXSpectrumView.bottom) }

    /// `axisHeight`: how much of the bottom is the energy axis. A finger needs its full target there, whatever height is drawn.
    static func zone(start: CGPoint, size: CGSize, axisHeight: CGFloat) -> Zone {
        if start.y > size.height - axisHeight { return .energyAxis }
        if start.x < EDXSpectrumView.left { return .countsAxis }
        return .plot
    }

    /// The counts axis' zoom after a vertical drag of `dy` points from `start` (up, negative dy, zooms in), within 1...1000.
    public static func yZoom(start: Double, dy: Double) -> Double { min(max(start * exp(-dy / 150), 1), 1000) }
}

/// The spectrum's curves once the fit has run, each told by its shape and named in the legend under the plot, never by colour alone
/// (EMSuiteUI Q8): the measured spectrum is a filled line, the continuum a dashed line, the fit a solid line.
public nonisolated enum EDXSpectrumSeries: CaseIterable, Sendable {
    case spectrum, continuum, fit

    public var title: String {
        switch self {
        case .spectrum: "spectrum"
        case .continuum: "continuum"
        case .fit: "fit"
        }
    }

    /// The curve's ink in the look every plot has: what was measured on its soft fill, the model as a plain line, the continuum dashed.
    var ink: PlotInk {
        switch self {
        case .spectrum: .measured
        case .continuum: .background
        case .fit: .model
        }
    }

    /// The line's dash; empty is solid.
    public var dash: [CGFloat] { ink.dash }
    /// Whether the area under the line is filled.
    public var isFilled: Bool { ink.isFilled }
    /// The lines' width: Increase Contrast thickens them.
    public static func lineWidth(increasedContrast: Bool) -> CGFloat { PlotLook.lineWidth(increasedContrast: increasedContrast) }
}

/// What the curves are drawn with. Alone they have the inks of every plot. Regions have colours of their own, and the first two are those
/// inks' orange and blue, so beside them a colour stands for a region: the spectrum has its own region's, or gray where it is of none that
/// is shown, and the fit has the colour of words.
nonisolated struct EDXSpectrumInks {
    /// The region whose spectrum the plot is, where it is shown.
    let own: SpectrumLayer?
    /// Regions' spectra stand on the plot.
    let hasRegions: Bool
    /// The fit is drawn.
    let hasFit: Bool
    let increasedContrast: Bool

    init(layers: [SpectrumLayer], plotLayer: SpectrumLayer.ID?, hasFit: Bool, increasedContrast: Bool) {
        own = layers.first { $0.id == plotLayer }
        hasRegions = layers.contains { !$0.isTemporary }
        self.hasFit = hasFit
        self.increasedContrast = increasedContrast
    }

    func color(of series: EDXSpectrumSeries, in scheme: ColorScheme) -> Color {
        if series == .spectrum, let own { return SpectrumLayerPlot.ink(of: own.color, in: scheme).line.color }
        let ink: PlotInk = switch series {
        case .spectrum where hasRegions: .background
        case .fit where hasRegions: .selected
        default: series.ink
        }
        return ink.color(in: scheme)
    }

    /// Beside regions the fit is a thin line, and the spectrum under it wide enough to show on both sides of it.
    func style(of series: EDXSpectrumSeries) -> StrokeStyle {
        var style = series.ink.stroke(increasedContrast: increasedContrast)
        guard hasRegions, hasFit else { return style }
        switch series {
        case .spectrum: style.lineWidth += 1
        case .continuum: break
        case .fit: style = PlotInk.selected.stroke(increasedContrast: increasedContrast)
        }
        return style
    }

    /// Draws a curve, or its sample in the key.
    func stroke(_ path: Path, as series: EDXSpectrumSeries, in context: GraphicsContext) {
        if series == .spectrum, let own {
            SpectrumLayerPlot.stroke(path, color: own.color, style: style(of: series), in: context)
        } else {
            context.stroke(path, with: .color(color(of: series, in: context.environment.colorScheme)), style: style(of: series))
        }
    }
}

/// The energies one element's map is summed over, in the map's colour.
nonisolated struct EDXSpectrumBand: Equatable {
    let range: ClosedRange<Double>
    let color: RegionColor
}

struct EDXSpectrumView: View {
    let plot: EDXPlot
    let markers: [EDXMarker]
    let hasFit: Bool
    /// The shown regions' spectra, and the pointer's pixel, which lies over everything.
    var layers: [SpectrumLayer] = []
    /// The layer that is the plot's own spectrum: the region the counts and the fit are of.
    var plotLayer: SpectrumLayer.ID? = nil
    /// The energies the shown maps are summed over, in the elements' colours (iPad).
    var bands: [EDXSpectrumBand] = []
    @Bindable var state: EDXRoomState
    /// Whose spectrum it is, where VoiceOver must say it with the counts (a pixel is marked beside it).
    var spectrumName: String? = nil

    @State private var pinchStart: ClosedRange<Double>?
    @State private var panStart: ClosedRange<Double>?
    @State private var yStart: Double?
    @State private var claim = DragClaim()
    /// The drag under way moves the energy cursor (iPad).
    @State private var movesCursor = false
    @GestureState private var isDragging = false
    @GestureState private var isPinching = false
    @FocusState private var focused: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.roomyControls) private var isRoomy

    private var domain: ClosedRange<Double> { EDXSpectrumWindow.domain(of: plot) }
    private var minimumSpan: Double { EDXSpectrumWindow.minimumSpan(of: plot) }
    private var window: ClosedRange<Double> { EDXSpectrumWindow.shown(state.window, plot: plot, markers: markers) }

    var body: some View {
        // Both are read here, in the body, so a change redraws the canvas while the pointer moves; `draw` takes them as values.
        let w = window
        let yZoom = state.yZoom
        GeometryReader { geo in
            let plotWidth = max(geo.size.width - Self.left - Self.right, 1)
            // The canvas is a view of its own with the window and the counts zoom as stored values: a change of either is a change of the view.
            EDXSpectrumCanvas(window: w, yZoom: yZoom, increasedContrast: contrast == .increased, cursor: isRoomy ? state.energyCursor : nil, spectrum: self)
                .contentShape(Rectangle())
                .modifier(SpectrumGestures(pinch: pinch(w, plotWidth: plotWidth), drag: drag(w, size: geo.size, plotWidth: plotWidth)))
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p):
                        guard p.x >= Self.left, p.x <= geo.size.width - Self.right, plot.energyStep > 0 else { state.readout = nil; return }
                        let e = w.lowerBound + Double((p.x - Self.left) / plotWidth) * (w.upperBound - w.lowerBound)
                        let i = Int(((e - plot.energyStart) / plot.energyStep).rounded(.down))
                        state.readout = plot.data.indices.contains(i) ? "\(Num.sig(e, 4)) keV · \(EDXRoomFormat.counts(plot.data[i])) counts" : nil
                    case .ended: state.readout = nil
                    }
                }
                .onScrollWheel { event in
                    let anchor = min(max((event.location.x - Self.left) / plotWidth, 0), 1)
                    state.window = EDXSpectrumWindow.zoomed(w, factor: ScrollZoom.factor(delta: event.delta, isPrecise: event.isPrecise), anchor: anchor, domain: domain, minimumSpan: minimumSpan)
                }
                .onChange(of: isDragging) { _, dragging in
                    // A drag the system cancels has no `onEnded`: the next one would go on from where this one began.
                    if !dragging { panStart = nil; yStart = nil; movesCursor = false; claim = DragClaim() }
                }
                .onChange(of: isPinching) { _, pinching in if !pinching { pinchStart = nil } }
                .gesture(TapGesture(count: 2).onEnded { showAll() }, isEnabled: !isRoomy)
                .gesture(taps(w, plotWidth: plotWidth), isEnabled: isRoomy)
                // The keyboard's route to what the pointer does (EMSuiteUI#126): + and − zoom about the middle, ← and → pan, 0 returns to
                // the automatic window, as the double click does. A click focuses the spectrum.
                .focusable()
                .focused($focused)
                .onKeyPress(characters: CharacterSet(charactersIn: "+=-0")) { press in
                    switch press.characters {
                    case "+", "=": step(.zoomIn, from: w)
                    case "-": step(.zoomOut, from: w)
                    default: showAll()
                    }
                    return .handled
                }
                .onKeyPress(.leftArrow) { step(.panToLower, from: w); return .handled }
                .onKeyPress(.rightArrow) { step(.panToHigher, from: w); return .handled }
                .accessibilityElement()
                .accessibilityLabel(spoken(w))
                .modifier(EnergyByVoiceOver(plot: plot, window: w, state: state, spectrumName: spectrumName))
                .accessibilityIdentifier("edx.spectrum")
                .accessibilityAction(named: EDXSpectrumWindow.Step.zoomIn.name) { step(.zoomIn, from: w) }
                .accessibilityAction(named: EDXSpectrumWindow.Step.zoomOut.name) { step(.zoomOut, from: w) }
                .accessibilityAction(named: EDXSpectrumWindow.Step.panToLower.name) { step(.panToLower, from: w) }
                .accessibilityAction(named: EDXSpectrumWindow.Step.panToHigher.name) { step(.panToHigher, from: w) }
                .accessibilityAction(named: "Show Whole Spectrum") { showAll() }
        }
    }

    /// The spectrum in words, in steps: as one sum of strings Xcode 26 gave up on its type.
    private func spoken(_ w: ClosedRange<Double>) -> String {
        let range = "Spectrum, \(String(format: "%.2f", w.lowerBound)) to \(String(format: "%.2f", w.upperBound)) keV"
        let fit = hasFit && !plot.model.isEmpty ? ", with the fitted continuum and fit" : ""
        let lines = markers.isEmpty ? "" : ", lines: " + EDXRoomFormat.lines(markers)
        return range + fit + lines
    }

    private func showAll() { state.window = nil; state.yZoom = 1 }

    /// Under a finger one tap reads an energy and two show the whole spectrum.
    private func taps(_ w: ClosedRange<Double>, plotWidth: CGFloat) -> some Gesture {
        TapGesture(count: 2).onEnded { showAll() }.exclusively(before: SpatialTapGesture().onEnded { tap in
            focused = true
            // A finger is as wide as a peak: the tap means the peak it fell on or beside, and its own energy where there is none.
            state.energyCursor = SpectrumCursor.energy(at: tap.location.x, left: Self.left, width: plotWidth, window: w).map { energy in
                let reach = Double(SpectrumCursor.tapReach / plotWidth) * (w.upperBound - w.lowerBound)
                return EDXPeakNames.peak(near: energy, reach: reach, in: plot) ?? energy
            }
        })
    }

    private func pinch(_ w: ClosedRange<Double>, plotWidth: CGFloat) -> some Gesture {
        MagnifyGesture()
            .updating($isPinching) { _, pinching, _ in pinching = true }
            .onChanged { v in
                let start = pinchStart ?? w
                if pinchStart == nil { pinchStart = start }
                let anchor = min(max((v.startLocation.x - Self.left) / plotWidth, 0), 1)
                state.window = EDXSpectrumWindow.zoomed(start, factor: v.magnification, anchor: anchor, domain: domain, minimumSpan: minimumSpan)
            }
            .onEnded { _ in pinchStart = nil }
    }

    private func drag(_ w: ClosedRange<Double>, size: CGSize, plotWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .updating($isDragging) { _, dragging, _ in dragging = true }
            .onChanged { v in
                // Both gestures write the window: while two fingers zoom it, the drag under the first of them does nothing, to its end.
                guard claim.takes(v.startLocation, whileTwoFingers: pinchStart != nil) else { return }
                if isRoomy, panStart == nil, yStart == nil, !movesCursor {
                    movesCursor = SpectrumCursor.isHeld(cursor: state.energyCursor, start: v.startLocation, bottom: size.height - Self.bottom, left: Self.left, width: plotWidth, window: w)
                }
                if movesCursor {
                    state.energyCursor = SpectrumCursor.draggedEnergy(at: v.location.x, left: Self.left, width: plotWidth, window: w)
                    return
                }
                switch EDXSpectrumDrag.zone(start: v.startLocation, size: size, axisHeight: axisHeight) {
                case .energyAxis:
                    // Along the energy axis: right zooms in about where the drag began.
                    let start = panStart ?? w
                    if panStart == nil { panStart = start }
                    let anchor = min(max((v.startLocation.x - Self.left) / plotWidth, 0), 1)
                    state.window = EDXSpectrumWindow.zoomed(start, factor: exp(Double(v.translation.width) / 150), anchor: anchor, domain: domain, minimumSpan: minimumSpan)
                case .countsAxis:
                    // Along the counts axis: up zooms in.
                    let start = yStart ?? state.yZoom
                    if yStart == nil { yStart = start }
                    state.yZoom = EDXSpectrumDrag.yZoom(start: start, dy: Double(v.translation.height))
                case .plot:
                    let start = panStart ?? w
                    if panStart == nil { panStart = start }
                    state.window = EDXSpectrumWindow.panned(start, byFraction: -v.translation.width / plotWidth, domain: domain, minimumSpan: minimumSpan)
                }
            }
            .onEnded { _ in panStart = nil; yStart = nil; movesCursor = false }
    }

    /// The part of the bottom that zooms the energy axis: what is drawn, and for a finger never less than its target.
    private var axisHeight: CGFloat { isRoomy ? max(Self.bottom, PictureControlMetrics.target) : Self.bottom }

    private func step(_ step: EDXSpectrumWindow.Step, from w: ClosedRange<Double>) {
        state.window = EDXSpectrumWindow.stepped(w, step, domain: domain, minimumSpan: minimumSpan)
    }

    nonisolated static let left: CGFloat = 52, right: CGFloat = 8   // read by the nonisolated gesture rule (macTEM's module is nonisolated by default)
    /// Under the plot: the ticks, the row of energies, the row with the axis's name.
    nonisolated static let bottom: CGFloat = PlotLook.tickLength + 2 * PlotLook.rowHeight + 4
    /// Between the marked lines' names and the plot: their leaders cross it.
    nonisolated static let leaderBand: CGFloat = 14
    /// The most that stands over the plot: the regions' names, the lines' and the leaders.
    nonisolated static let rowsHeight: CGFloat = 2 * PlotLook.rowHeight + 4 + leaderBand

    /// Over the plot: the regions' names where there are any (the room lays them over the view), then the marked lines' and the band of
    /// their leaders. It follows from what is marked and pinned, never from the window, so a zoom leaves the plot's height alone.
    private var rowsOverPlot: (names: CGFloat, plot: CGFloat) {
        let row = PlotLook.rowHeight
        guard !markers.isEmpty else { return (0, row + 4) }
        let names = layers.contains { !$0.isTemporary } ? row + 4 : 2
        return (names, names + row + Self.leaderBand)
    }

    fileprivate func draw(_ context: inout GraphicsContext, size: CGSize, window w: ClosedRange<Double>, yZoom: Double, increasedContrast: Bool = false,
                          cursor: Double? = nil) {
        let rows = rowsOverPlot
        var scale = EDXSpectrumScale(window: w, area: CGRect(x: Self.left, y: rows.plot, width: max(size.width - Self.left - Self.right, 1),
                                                             height: max(size.height - rows.plot - Self.bottom, 1)))
        scale.top = scale.tallest(of: plot, and: layers) * 1.08 / yZoom

        let inks = EDXSpectrumInks(layers: layers, plotLayer: plotLayer, hasFit: hasFit && !plot.model.isEmpty, increasedContrast: increasedContrast)
        drawAxes(&context, size: size, scale: scale, inks: inks)
        drawMarkedLines(&context, size: size, scale: scale, row: rows.names, increasedContrast: increasedContrast)
        // Zoomed in to a few channels, the first and the last point lie outside the window; the lines stop at its edges.
        var inside = context
        inside.clip(to: Path(scale.area.insetBy(dx: 0, dy: -1)))
        func drawLayers(_ some: [SpectrumLayer]) {
            SpectrumLayerPlot.draw(some, in: &inside, rect: scale.area, xRange: w, top: scale.top, scale: .linear)
        }
        // The plot's own spectrum lies over the other regions', and its fit over that.
        let measured = scale.line(plot.data, start: plot.energyStart, step: plot.energyStep)
        drawFill(&inside, under: measured, scale: scale, inks: inks)
        drawLayers(layers.filter { !$0.isTemporary && $0.id != inks.own?.id })
        inks.stroke(measured, as: .spectrum, in: inside)
        drawFit(inside, scale: scale, inks: inks)
        drawLayers(layers.filter(\.isTemporary))
        if let cursor { drawCursor(&context, at: cursor, scale: scale) }
    }

    /// The energy being read: a solid rule with a knob at its foot, where a finger takes hold of it. Its numbers are in the header.
    private func drawCursor(_ context: inout GraphicsContext, at energy: Double, scale: EDXSpectrumScale) {
        let area = scale.area, knob = SpectrumCursor.knob
        guard let x = SpectrumCursor.position(of: energy, left: area.minX, width: area.width, window: scale.window) else { return }
        var rule = Path()
        rule.move(to: CGPoint(x: x, y: area.minY))
        rule.addLine(to: CGPoint(x: x, y: area.maxY))
        context.stroke(rule, with: .color(.primary), lineWidth: 1.5)
        context.fill(Path(ellipseIn: CGRect(x: x - knob, y: area.maxY - knob, width: 2 * knob, height: 2 * knob)), with: .color(.primary))
    }

    /// Room to measure a word in.
    private static let wordSpace = CGSize(width: 400, height: 40)

    /// The counts on the left with a quiet line at each, the energies under their ticks, and the axes' names: "Counts" over its numbers,
    /// "Energy (keV)" centred under its own.
    private func drawAxes(_ context: inout GraphicsContext, size: CGSize, scale: EDXSpectrumScale, inks: EDXSpectrumInks) {
        let area = scale.area, increasedContrast = inks.increasedContrast
        func number(_ words: String) -> Text { Text(words).font(PlotLook.numberFont).foregroundStyle(.secondary) }
        func name(_ words: String) -> Text { Text(words).font(PlotLook.nameFont).foregroundStyle(.secondary) }

        // Round counts (1, 2 or 5 times a power of ten), as on the energy axis; they were quarters of the tallest channel
        // ("3 582", "1 194"), and seven-digit labels ran out of the margin on the left.
        let counts = EDXSpectrumWindow.ticks(in: 0...(scale.top / 1.08))
        let countStep = counts.count > 1 ? counts[1] - counts[0] : scale.top
        for v in counts {
            let rule: PlotRule = v == 0 ? .base : .grid
            var p = Path(); p.move(to: CGPoint(x: area.minX, y: scale.y(v))); p.addLine(to: CGPoint(x: area.maxX, y: scale.y(v)))
            context.stroke(p, with: .color(rule.color(increasedContrast: increasedContrast)), lineWidth: rule.width)
            context.draw(number(EDXRoomFormat.axisCounts(v, step: countStep)), at: CGPoint(x: area.minX - 6, y: scale.y(v)), anchor: .trailing)
        }
        context.draw(name("Counts"), at: CGPoint(x: 4, y: area.minY - PlotLook.rowHeight / 2 - 2), anchor: .leading)

        let energies = EDXSpectrumWindow.ticks(in: scale.window)
        let energyStep = energies.count > 1 ? energies[1] - energies[0] : scale.window.upperBound - scale.window.lowerBound
        let numbersY = area.maxY + PlotLook.tickLength + PlotLook.rowHeight / 2 + 1
        let numbers = PlotAxis.words(energies, step: energyStep).labels.map { context.resolve(number($0)) }
        // The last number stays on the canvas: "12.25" is wider than twice the margin.
        let places = EDXSpectrumWindow.numberPlaces(ticks: energies.map(scale.x), widths: numbers.map { $0.measure(in: Self.wordSpace).width }, end: size.width)
        for (energy, (label, place)) in zip(energies, zip(numbers, places)) {
            let x = scale.x(energy)
            var p = Path(); p.move(to: CGPoint(x: x, y: area.maxY)); p.addLine(to: CGPoint(x: x, y: area.maxY + PlotLook.tickLength))
            context.stroke(p, with: .color(PlotRule.base.color(increasedContrast: increasedContrast)), lineWidth: PlotLook.gridWidth)
            if let place { context.draw(label, at: CGPoint(x: place, y: numbersY)) }
        }

        // With a fit its curves are named at the start of the row and the axis's name makes room for them: it moves aside, then it shortens to
        // its unit. A key that would meet even that is left out (VoiceOver's label names the curves either way).
        let namesY = numbersY + PlotLook.rowHeight
        var (axisName, middle) = (context.resolve(name("Energy (keV)")), area.midX)
        if inks.hasFit {
            for words in ["Energy (keV)", "keV"] {
                let text = context.resolve(name(words)), half = text.measure(in: Self.wordSpace).width / 2
                let end = Self.drawKey(&context, at: CGPoint(x: area.minX, y: namesY), limit: area.maxX - 2 * half - 24, inks: inks)
                guard let end else { continue }
                (axisName, middle) = (text, max(middle, end + 24 + half))
                break
            }
        }
        context.draw(axisName, at: CGPoint(x: middle, y: namesY))
    }

    /// The soft fill under the measured spectrum, and over it a map's energies in the map's colour.
    private func drawFill(_ context: inout GraphicsContext, under line: Path, scale: EDXSpectrumScale, inks: EDXSpectrumInks) {
        guard !line.isEmpty else { return }
        let ink = inks.color(of: .spectrum, in: context.environment.colorScheme), area = scale.area
        var fill = line
        fill.addLine(to: CGPoint(x: area.maxX, y: area.maxY)); fill.addLine(to: CGPoint(x: area.minX, y: area.maxY)); fill.closeSubpath()
        context.fill(fill, with: .linearGradient(PlotLook.fillGradient(ink),
                                                 startPoint: CGPoint(x: area.minX, y: area.minY), endPoint: CGPoint(x: area.minX, y: area.maxY)))
        for band in bands {
            var part = context
            let from = scale.x(band.range.lowerBound), to = scale.x(band.range.upperBound)
            part.clip(to: Path(CGRect(x: from, y: area.minY, width: to - from, height: area.height).intersection(area)))
            part.fill(fill, with: .color(band.color.color.opacity(0.75)))
        }
    }

    /// With a fit, the continuum and the model, which cover the fitted channels only.
    private func drawFit(_ context: GraphicsContext, scale: EDXSpectrumScale, inks: EDXSpectrumInks) {
        guard inks.hasFit else { return }
        for (values, series) in [(plot.background, EDXSpectrumSeries.continuum), (plot.model, .fit)] where !values.isEmpty {
            let part = plot.fitted(values)
            inks.stroke(scale.line(part.values, start: part.start, step: plot.energyStep), as: series, in: context)
        }
    }

    /// The picked elements' alpha lines: the names in one row over the plot and from each a thin leader down to its peak. An element that
    /// only takes part in the fit is written lighter and its leader is dashed.
    private func drawMarkedLines(_ context: inout GraphicsContext, size: CGSize, scale: EDXSpectrumScale, row: CGFloat, increasedContrast: Bool) {
        let area = scale.area
        let shown = markers.filter { scale.window.contains($0.energy) }.sorted { $0.energy < $1.energy }
        func text(_ words: String, _ quantified: Bool) -> Text {
            Text(words).font(quantified ? PlotLook.nameFont : PlotLook.numberFont).foregroundStyle(quantified ? .primary : .secondary)
        }
        let lines = shown.map { EDXLineNames.Line(x: scale.x($0.energy), label: $0.label, symbol: $0.symbol, quantified: $0.quantified) }
        let names = EDXLineNames.names(of: lines, within: area.minX...max(size.width - 2, area.minX)) { words, quantified in
            context.resolve(text(words, quantified)).measure(in: Self.wordSpace).width
        }
        for (marker, (line, name)) in zip(shown, zip(lines, names)) {
            var leader = Path()
            if let name {
                context.draw(text(name.text, line.quantified), at: CGPoint(x: name.middle, y: row + PlotLook.rowHeight / 2))
                leader.move(to: CGPoint(x: name.middle, y: row + PlotLook.rowHeight + 1))
                leader.addLine(to: CGPoint(x: line.x, y: area.minY))
            } else {
                leader.move(to: CGPoint(x: line.x, y: area.minY))
            }
            // It stops a little over the curve, so it never runs through the peak it names.
            let end = scale.y(tallest(around: marker.energy, scale: scale)) - 4
            if end > area.minY { leader.addLine(to: CGPoint(x: line.x, y: end)) }
            context.stroke(leader, with: .color(.primary.opacity(increasedContrast ? 0.8 : 0.5)),
                           style: StrokeStyle(lineWidth: 0.75, lineJoin: .round, dash: line.quantified ? [] : [2, 2]))
        }
    }

    /// The tallest channel within a point or so of `energy`: how high the curve stands there.
    private func tallest(around energy: Double, scale: EDXSpectrumScale) -> Double {
        guard plot.energyStep > 0, !plot.data.isEmpty else { return 0 }
        let perPoint = (scale.window.upperBound - scale.window.lowerBound) / Double(scale.area.width) / plot.energyStep
        let reach = max(Int((1.5 * perPoint).rounded(.up)), 1), centre = Int((energy - plot.energyStart) / plot.energyStep)
        let near = (max(centre - reach, 0)..<max(centre + reach + 1, 1)).clamped(to: plot.data.indices)
        return plot.data[near].max() ?? 0
    }
}

extension EDXSpectrumView {
    /// The fit's key: a short sample of each curve, drawn as the curve is, and its name, left to right from `origin` (the row's vertical
    /// middle). Returns where it ends; nil, and nothing drawn, when it would pass `limit`.
    fileprivate static func drawKey(_ context: inout GraphicsContext, at origin: CGPoint, limit: CGFloat, inks: EDXSpectrumInks) -> CGFloat? {
        let sample: CGFloat = 16, gap: CGFloat = 4, spacing: CGFloat = 12
        let scheme = context.environment.colorScheme
        let entries = EDXSpectrumSeries.allCases.map { series in
            let text = context.resolve(Text(series.title).font(PlotLook.numberFont).foregroundStyle(.secondary))
            return (series: series, text: text, width: text.measure(in: wordSpace).width)
        }
        let end = entries.reduce(origin.x - spacing) { $0 + spacing + sample + gap + $1.width }
        guard end <= limit else { return nil }
        var x = origin.x
        for (series, text, width) in entries {
            var p = Path(); p.move(to: CGPoint(x: x, y: origin.y)); p.addLine(to: CGPoint(x: x + sample, y: origin.y))
            if series.isFilled {
                context.fill(Path(CGRect(x: x, y: origin.y, width: sample, height: 4)), with: .color(inks.color(of: series, in: scheme).opacity(PlotLook.fillTop)))
            }
            inks.stroke(p, as: series, in: context)
            context.draw(text, at: CGPoint(x: x + sample + gap, y: origin.y), anchor: .leading)
            x += sample + gap + width + spacing
        }
        return end
    }
}

/// The spectrum's scales (pure): an energy across the plot, a count up it, both in the view's points.
nonisolated struct EDXSpectrumScale {
    let window: ClosedRange<Double>
    let area: CGRect
    /// The count at the plot's top edge.
    var top = 1.0

    func x(_ energy: Double) -> CGFloat {
        area.minX + CGFloat((energy - window.lowerBound) / (window.upperBound - window.lowerBound)) * area.width
    }

    /// A count over the top goes on over the plot's edge, where the canvas clips it, as a region's does.
    func y(_ count: Double) -> CGFloat { SpectrumLayerPlot.y(count, in: area, top: top) }

    /// The tallest count in the window, of the plot and of the layers over it; at least 1. The detector's strobe (zero-energy) peak is
    /// electronics, not X-rays, and is often the tallest thing in the file: it does not set the scale, or every real line is a few pixels
    /// high. It is still drawn, cut off at the top.
    func tallest(of plot: EDXPlot, and layers: [SpectrumLayer]) -> Double {
        let ceiling = EDXSpectrumWindow.strobeCeilingKeV
        guard window.upperBound > ceiling else { return 1 }
        var tallest = SpectrumLayerPlot.peak(of: layers, in: max(window.lowerBound, ceiling)...window.upperBound, scale: .linear) ?? 1
        for i in channels(from: plot.energyStart, step: plot.energyStep, count: plot.data.count)
        where plot.energyStart + Double(i) * plot.energyStep >= ceiling { tallest = max(tallest, plot.data[i]) }
        return max(tallest, 1)
    }

    /// The channels inside the window, of `count` channels `step` apart from `start`.
    func channels(from start: Double, step: Double, count: Int) -> Range<Int> {
        guard step > 0, count > 0 else { return 0..<0 }
        let lo = max(Int(((window.lowerBound - start) / step).rounded(.down)), 0)
        let hi = min(Int(((window.upperBound - start) / step).rounded(.up)) + 1, count)
        return lo < hi ? lo..<hi : 0..<0
    }

    /// One curve's line, one point per pixel column (the column's maximum), so a 4096-channel spectrum draws the same line at any width.
    func line(_ values: [Double], start: Double, step: Double) -> Path {
        var path = Path()
        var column = Int.min
        var tallest = 0.0
        func flush() {
            guard column != Int.min else { return }
            let point = CGPoint(x: area.minX + CGFloat(column) + 0.5, y: y(tallest))
            if path.isEmpty { path.move(to: point) } else { path.addLine(to: point) }
        }
        for i in channels(from: start, step: step, count: values.count) {
            let next = Int(x(start + step * Double(i)) - area.minX)
            if next == column { tallest = max(tallest, values[i]) } else { flush(); column = next; tallest = values[i] }
        }
        flush()
        return path
    }
}

/// The spectrum's drawing, with the window and the counts zoom as stored values (see the call site).
private struct EDXSpectrumCanvas: View {
    let window: ClosedRange<Double>
    let yZoom: Double
    let increasedContrast: Bool
    let cursor: Double?
    let spectrum: EDXSpectrumView

    var body: some View {
        Canvas { context, size in spectrum.draw(&context, size: size, window: window, yZoom: yZoom, increasedContrast: increasedContrast, cursor: cursor) }
            .dynamicTypeSize(...PlotLook.largestText)   // the drawing's rows and margins are fixed
    }
}

/// The spectrum's pinch and drag as each platform lets them share the view.
private struct SpectrumGestures<Pinch: Gesture, Drag: Gesture>: ViewModifier {
    let pinch: Pinch
    let drag: Drag

    func body(content: Content) -> some View {
        #if os(macOS)
        // High priority: as a plain `.gesture`, a vertical drag on the counts axis reached `onChanged` only on release (measured on screen,
        // drive 2026-10-23: the energy axis was live, the counts axis jumped at the end).
        content.gesture(pinch).highPriorityGesture(drag)
        #else
        // Together: the first finger of a pinch begins a drag, which would keep the pinch from ever beginning.
        content.gesture(pinch.simultaneously(with: drag))
        #endif
    }
}

/// VoiceOver's way to the energy a finger reads: the reading as the spectrum's value, moved by a swipe up or down, a fiftieth of the window
/// at a time. Only where the spectrum is worked by touch.
private struct EnergyByVoiceOver: ViewModifier {
    let plot: EDXPlot
    let window: ClosedRange<Double>
    let state: EDXRoomState
    let spectrumName: String?
    @Environment(\.roomyControls) private var isRoomy

    @ViewBuilder func body(content: Content) -> some View {
        if isRoomy {
            let reading = state.energyCursor.flatMap { SpectrumCursor.reading(at: $0, in: plot, of: spectrumName) }
            content
                .accessibilityValue(reading.map { "\($0.energy), \($0.counts)" } ?? "No energy read")
                .accessibilityAdjustableAction { direction in
                    state.energyCursor = SpectrumCursor.stepped(state.energyCursor, up: direction == .increment, window: window)
                }
        } else {
            content
        }
    }
}
