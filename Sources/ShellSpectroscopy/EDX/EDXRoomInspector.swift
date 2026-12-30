//
//  EDXRoomInspector.swift
//  Role: the EDX room's inspector content, mounted by `WorkspaceInspector`'s Settings and Info switches.
//        The Maps and Tools controls are MacEMUI's `SegmentedPicker` (AppKit, so they fill the inspector's width).
//        Settings, in the order a spectrum image is worked: Maps (the quantity the maps show, and what they need), Tools (the
//        region tool), Elements (the periodic table, Auto ID), Quantification (continuum, k-factors, absorption and thickness,
//        beam energy), Fitting (estimator, energy axis, fit range) and Export. Info: the file, its grid, energy axis and detector.
//        Presentation only: the state is `EDXSession` (TEMSession), the rest is SpectroKit's through it.
//
//        k-factors are computed (Bote-Salvat cross sections, Krause yield, EPQ detector efficiency) or typed
//        (`EDXTypedKSheet`: k, σ and the source per quantified element). The wt% / at% maps take typed k, or the fit's computed k, and the absorption correction when the file gives the geometry and a thickness is typed (EDXQuantMaps).
//

import ShellControls
import ShellInspector
import ShellMetal
import ShellLayout
import SwiftUI
import SpectroCore
import SpectroEDX
import ShellEDXModel

// MARK: - Settings

public struct EDXRoomSettings: View {
    let session: EDXSession
    let state: EDXRoomState
    let actions: EDXRoomActions
    let parts: Set<Part>

    /// The sections, for a window that shows those of its step only.
    public enum Part: CaseIterable, Sendable { case maps, tools, elements, quantification }

    public init(session: EDXSession, state: EDXRoomState, actions: EDXRoomActions, parts: Set<Part> = Set(Part.allCases)) {
        self.session = session; self.state = state; self.actions = actions; self.parts = parts
    }

    public var body: some View {
        if session.hasImage {
            if parts.contains(.maps) { EDXMapsSection(session: session, state: state) }
            if parts.contains(.tools) { EDXToolsSection(session: session, state: state) }
            if parts.contains(.elements) { EDXElementsSection(session: session) }
            if parts.contains(.quantification) { EDXQuantificationSection(session: session) }
            if state.showsExportSection { EDXExportSection(session: session, state: state, actions: actions) }
        } else {
            ContentUnavailableView(EDXRoomFormat.emptyTitle, systemImage: "waveform.path.ecg",
                                   description: Text("Open a spectrum image. Its controls appear here."))
        }
    }
}

/// Maps: the quantity the maps show, one full-width control, the display filter of the composition maps, and the one line saying what the maps need or are doing.
private struct EDXMapsSection: View {
    let session: EDXSession
    @Bindable var state: EDXRoomState

    var body: some View {
        if !session.isSingleSpectrum {
            InspectorSection("Maps") {
                SegmentedPicker(label: "Maps", items: EDXMapMode.allCases.map { ($0, .title($0.title, help: Self.help($0))) },
                                selection: Binding(get: { session.mapMode }, set: { session.setMapMode($0) }))
                    .accessibilityIdentifier("edx.mapMode")
                InspectorRow("Filter", help: "For the wt%, at% and Thickness maps, on by default: the picture of a pixel is made from the counts around it, with Off from its own. Too few counts stay dark. The readout, the exports and the results use the raw values; a filtered tile says so. Net maps are never filtered.") {
                    Picker("Filter", selection: $state.mapFilter) {
                        ForEach(EDXMapFilter.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu).labelsHidden().fixedSize()
                    .disabled(session.mapMode == .net)
                    .accessibilityIdentifier("edx.mapFilter")
                }
                if session.mapMode == .massThickness, session.mapMethod == .cliffLorimer, session.method.densityGPerCm3 != nil {
                    InspectorNote("The typed thickness times the typed density: the same in every pixel.")
                }
                status
            }
        }
    }

    private static func help(_ mode: EDXMapMode) -> String {
        switch mode {
        case .net: "Net counts of each line window"
        case .weight, .atomic: "The composition (\(mode.title)) from the typed or computed k-factors"
        case .massThickness: "The mass thickness (kg/m²)"
        }
    }

    @ViewBuilder private var status: some View {
        switch session.mapsState {
        case .idle, .done: EmptyView()
        case .blocked(let why): InspectorNote(why).accessibilityIdentifier("edx.mapsStatus")
        case .running:
            HStack(spacing: 6) { ProgressView().controlSize(.small).accessibilityHidden(true); Text("Computing \(session.mapMode.title) maps…") }
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("edx.mapsStatus")
        case .failed(let why): InspectorWarning(why, systemImage: "xmark.octagon.fill").accessibilityIdentifier("edx.mapsStatus")
        }
    }
}

/// Elements: the periodic table and Auto ID; what Auto ID found is one line under the results (the fit footer's popover), not here.
private struct EDXElementsSection: View {
    let session: EDXSession
    @Environment(\.inspectorDensity) private var density

    var body: some View {
        let autoID = session.autoID
        InspectorSection("Elements") {
            EDXPeriodicTable(session: session)
            InspectorActionRow {
                Button("Auto ID") { session.runAutoID(explicit: true) }
                    .disabled(autoID == .running)
                    .help("Propose elements from the region's spectrum (the element proposer)")
                    .accessibilityIdentifier("edx.autoID")
                if autoID == .running { ProgressView().controlSize(.small).accessibilityLabel("Proposing elements") }
            }
            if case .failed(let message) = autoID { InspectorWarning(message, systemImage: "xmark.octagon.fill") }
            // Near misses Auto ID did not add (EMSuiteUI#143): one click each adds the element, as the periodic table does. Velox, AZtec and
            // AutoEMX leave this call to the analyst too.
            let possible = session.alsoPossible.prefix(4)
            if !possible.isEmpty, density == .roomy {
                // A row each: why the element is only possible opens by a press on its name.
                InspectorNote("Also possible")
                ForEach(Array(possible), id: \.symbol) { s in
                    InspectorRow(s.symbol, help: s.reason) {
                        Button("Add") { session.addPossible(s.symbol) }
                            .accessibilityLabel("Add \(s.symbol)")
                            .accessibilityIdentifier("edx.addPossible.\(s.symbol)")
                    }
                }
            } else if !possible.isEmpty {
                InspectorActionRow {
                    Text("Also possible").font(.caption).foregroundStyle(.secondary)
                    ForEach(Array(possible), id: \.symbol) { s in
                        Button("Add \(s.symbol)") { session.addPossible(s.symbol) }
                            .controlSize(.small)
                            .help("\(s.symbol) \(s.reason)")
                            .accessibilityIdentifier("edx.addPossible.\(s.symbol)")
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Also possible")
            }
        }
    }
}

/// What the inspector's Tools section holds: the region tool's picker unless the tools stand beside the maps, and the pools' Source
/// where the app has pools. A single spectrum has neither, and no section.
package nonisolated struct EDXToolsSectionContent: Equatable {
    package let picker: Bool
    package let source: Bool
    package var isEmpty: Bool { !picker && !source }

    package init(isSingleSpectrum: Bool, toolsBesideMaps: Bool, hasPools: Bool) {
        picker = !isSingleSpectrum && !toolsBesideMaps
        source = !isSingleSpectrum && hasPools
    }
}

/// Tools: the region tool, one full-width control of icons. The regions live on the colour mix and in the results; the whole map is no region.
private struct EDXToolsSection: View {
    let session: EDXSession
    @Bindable var state: EDXRoomState

    var body: some View {
        let content = EDXToolsSectionContent(isSingleSpectrum: session.isSingleSpectrum, toolsBesideMaps: state.toolsBesideMaps, hasPools: !session.pools.isEmpty)
        if !content.isEmpty {
            InspectorSection("Tools") {
                if content.picker {
                    SegmentedPicker(label: "Region tool", items: RegionTool.allCases.map { ($0, .symbol(name: $0.symbolName, label: $0.title, help: $0.hint)) },
                                    selection: $state.tool)
                        .controlSize(.large)
                        .accessibilityIdentifier("edx.tool")
                }
                // mac4DSTEM: with a 4D cube and a stated registration, the scan's pools (phases, groups, not indexed) are regions too.
                if content.source {
                    InspectorRow("Source", help: "Pool the spectrum over a phase or a diffraction group of the 4D scan (the registration the window states).") {
                        Picker("Source", selection: Binding(get: { Self.selectedKey(session.region) },
                                                            set: { key in
                                                                if let pool = session.pools.first(where: { $0.key == key }) { session.selectPool(pool) }
                                                                else if case .pool = session.region { session.selectWholeMap() }
                                                            })) {
                            Text("Drawn regions").tag("drawn")
                            let phases = session.pools.filter { $0.kind != "group" }, groups = session.pools.filter { $0.kind == "group" }
                            if !phases.isEmpty { Section("Phases") { ForEach(phases, id: \.key) { Text($0.name).tag($0.key) } } }
                            if !groups.isEmpty { Section("Groups") { ForEach(groups, id: \.key) { Text($0.name).tag($0.key) } } }
                        }
                        .labelsHidden()
                        .accessibilityIdentifier("edx.source")
                    }
                }
            }
        }
    }

    static func selectedKey(_ region: EDXRegion) -> String {
        if case .pool(let p) = region { return p.key }
        return "drawn"
    }
}

private struct EDXQuantificationSection: View {
    private static let densityHelp = """
    The specimen's own density, for the absorption correction (MgO 3.58). Without one the densities of the elements are averaged by weight, \
    with O, N, F and Cl as gases: far off in an oxide or a nitride. It holds for the whole region and every pixel of the maps.
    """
    let session: EDXSession
    @State private var showTypedK = false
    @State private var showFactors = false
    /// Why the last Fit to entry was refused (at or below the minimum); cleared by the next entry.
    @State private var fitToRefusal: String?
    @State private var densityRefusal: String?

    var body: some View {
        let method = session.method
        let fit = session.fit
        InspectorSection("Quantification") {
            InspectorRow("Continuum", help: "Smooth: a smooth curve on Kramers' law, the default; it takes up part of a line that no listed element explains. Polynomial: exSpy's sixth-order polynomial; a little Mg beside much Al reads far too high with it. Al K edge: a fitted continuum with a step at the Al K edge, only for specimens with Al; a little Mg beside much Al reads too low with it. Each sets the estimator it was checked with, which you can change under Fitting.") {
                Picker("Continuum", selection: Binding(get: { method.background }, set: { session.changeMethod(background: $0) })) {
                    Text("Smooth").tag(QuantificationMethod.Background.flexible)
                    Text("Polynomial").tag(QuantificationMethod.Background.wholeRangePolynomial6)
                    Text("Al K edge").tag(QuantificationMethod.Background.empiricalWithAlEdge)
                }
                .labelsHidden().fixedSize()
            }
            InspectorRow("k-factors", help: "Computed: k from cross sections and the detector's efficiency. Typed: Cliff-Lorimer k-factors you give, with their source. The wt% and at% maps take either; the computed k comes from the fit (press Quantify).") {
                Picker("k-factors", selection: Binding(get: { method.kFactorSource },
                                                      set: { session.setKFactorSource($0) })) {
                    Text("Computed").tag(QuantificationMethod.KFactorSource.computed)
                    Text("Typed").tag(QuantificationMethod.KFactorSource.typed)
                }
                .labelsHidden().fixedSize()
                .accessibilityIdentifier("edx.kSource")
            }
            if method.kFactorSource == .typed {
                InspectorValueRow("Source", method.kSource.isEmpty ? "Not set" : method.kSource)
                if !method.kDate.isEmpty { InspectorValueRow("Typed on", method.kDate) }
                InspectorActionRow {
                    Button("Edit k-factors…") { showTypedK = true }
                        .accessibilityIdentifier("edx.typedK.edit")
                }
            } else {
                InspectorNote("Bote-Salvat cross sections, Krause yield, EPQ detector efficiency. The maps take this k from the fit once Quantify has run.")
            }
            InspectorRow("Maps method", help: "How the wt% and at% maps are quantified. The results table is always Cliff-Lorimer.") {
                Picker("Maps method", selection: Binding(get: { session.mapMethod },
                                                         set: { new in
                                                             session.setMapMethod(new)
                                                             if new != .cliffLorimer { showFactors = true }
                                                         })) {
                    ForEach(EDXMapMethod.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden().fixedSize()
                .accessibilityIdentifier("edx.mapMethod")
            }
            if session.mapMethod != .cliffLorimer {
                InspectorValueRow("Factors", session.dose.source.isEmpty ? "Not set" : session.dose.source)
                InspectorActionRow {
                    Button("Edit factors…") { showFactors = true }.accessibilityIdentifier("edx.factors.edit")
                }
            }
            InspectorRow("Beam energy") {
                OptionalNumericField(title: "Beam energy", value: session.beamEnergy, format: FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...6)),
                                     unit: "keV", prompt: "Not set") { v in
                    session.changeMethod { $0.beamEnergyKeV = v == session.fileBeamEnergy ? nil : v }
                }
                .accessibilityIdentifier("edx.beam")
            }
            if session.fileBeamEnergy == nil {
                InspectorNote("The file does not state the beam energy: type it.")
            }
            // Off and disabled where the file gives no detector geometry: "on" beside "not applied" said two things at once.
            // The method's own setting is left as it is, so another file opened in the session takes it up again.
            let unavailable = session.absorptionUnavailableReason
            InspectorRow("Absorption", help: unavailable ?? "Four-detector weighted transmission. It needs the thickness; without one the fit says it was not applied.") {
                Toggle("Absorption", isOn: unavailable == nil ? binding(\.absorptionCorrection) : .constant(false))
                    .labelsHidden().toggleStyle(.switch)
                    .disabled(unavailable != nil)
                    .switchOnTheLine()
            }
            if let unavailable {
                // A grey switch says why without a pointer over it.
                InspectorNote(unavailable).accessibilityIdentifier("edx.absorption.unavailable")
            } else if method.absorptionCorrection, method.thickness == nil {
                InspectorNote("Not corrected yet: type the thickness.").accessibilityIdentifier("edx.absorption.needsThickness")
            }
            InspectorRow("Thickness") {
                OptionalNumericField(title: "Thickness", value: method.thickness?.nanometres,
                                     format: FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...6)), unit: "nm", prompt: "Not set",
                                     onClear: { session.changeMethod { $0.thickness = nil } }) { v in
                    session.changeMethod { $0.thickness = v > 0 ? .init(nanometres: v, sigmaNanometres: $0.thickness?.sigmaNanometres ?? 0) : nil }
                }
            }
            InspectorRow("Thickness ±") {
                OptionalNumericField(title: "Thickness uncertainty", value: method.thickness.flatMap { $0.sigmaNanometres > 0 ? $0.sigmaNanometres : nil },
                                     format: FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...6)), unit: "nm", prompt: "Not set",
                                     onClear: { session.changeMethod { if let t = $0.thickness { $0.thickness = .init(nanometres: t.nanometres, sigmaNanometres: 0) } } }) { v in
                    session.changeMethod { if let t = $0.thickness { $0.thickness = .init(nanometres: t.nanometres, sigmaNanometres: max(v, 0)) } }
                }
                .disabled(method.thickness == nil)
            }
            InspectorRow("Density", help: Self.densityHelp) {
                OptionalNumericField(title: "Density", value: method.densityGPerCm3,
                                     format: FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...6)), unit: "g/cm³", prompt: "Not set",
                                     onClear: { densityRefusal = nil; session.changeMethod { $0.densityGPerCm3 = nil } }) { v in
                    let entry = EDXRoomFormat.density(entered: v)
                    densityRefusal = entry.refusal
                    session.changeMethod { $0.densityGPerCm3 = entry.gPerCm3 }
                }
                .accessibilityIdentifier("edx.density")
            }
            if let densityRefusal {
                InspectorNote(densityRefusal).accessibilityIdentifier("edx.density.refused")
                    .onChange(of: session.source.map { ObjectIdentifier($0) }) { self.densityRefusal = nil }
                    .onChange(of: method.densityGPerCm3) { _, used in if used != nil { self.densityRefusal = nil } }
            }
            if let fit {
                InspectorValueRow("Fit quality", EDXRoomFormat.fitQuality(fit))
                // Where the switch is disabled, and without a thickness, the note under it says why; the fit's own
                // sentence would say it a second time.
                if case .refused(let why) = fit.absorption, unavailable == nil, method.thickness != nil {
                    InspectorNote("Absorption not applied: \(why)")
                }
            }
        }
        // Fitting: the fit's own knobs as plain rows of their own section (mac4DSTEM's Fitting), not a disclosure inside Quantification.
        InspectorSection("Fitting") {
            InspectorRow("Estimator", help: "Poisson ML: maximum likelihood for counts, every channel weighs by its own noise; it belongs to the smooth continuum. Least squares: exSpy's default; it belongs to the two others.") {
                Picker("Estimator", selection: binding(\.estimator)) {
                    Text("Least squares").tag(QuantificationMethod.Estimator.leastSquares)
                    Text("Poisson ML").tag(QuantificationMethod.Estimator.poissonMaximumLikelihood)
                }
                .labelsHidden().fixedSize()
                .accessibilityIdentifier("edx.estimator")
            }
            InspectorRow("σ_k", help: "The relative uncertainty of a computed k-factor, carried into the composition's uncertainties") {
                OptionalNumericField(title: "σ_k", value: method.sigmaK * 100, format: FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...4)), unit: "%") { v in
                    session.changeMethod { $0.sigmaK = min(max(v, 0), 100) / 100 }
                }
                .accessibilityIdentifier("edx.sigmaK")
            }
            if method.background == .wholeRangePolynomial6 {
                InspectorRow("Poly order") {
                    Stepper("\(method.polynomialOrder ?? 6)", value: Binding(get: { method.polynomialOrder ?? 6 }, set: { v in session.changeMethod { $0.polynomialOrder = v } }), in: 0...8)
                }
            }
            InspectorRow("Lock energy axis", help: "Do not refine the energy offset, gain and width on the pooled spectrum") {
                Toggle("Lock energy axis", isOn: Binding(get: { method.lockEnergyAxis == true },
                                                         set: { on in session.changeMethod { $0.lockEnergyAxis = on ? true : nil } }))
                    .labelsHidden().listToggleStyle()
                    .accessibilityIdentifier("edx.lockAxis")
                    .switchOnTheLine()
            }
            InspectorRow("Fit to", help: "Upper end of the fitted range. Empty: the default, the axis end or the beam energy but at most 20 keV. The smooth continuum ends at 95 % of the beam energy at the latest.") {
                OptionalNumericField(title: "Fit to", value: method.fitToKeV,
                                     format: FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...6)), unit: "keV", prompt: "default") { v in
                    let entry = EDXRoomFormat.fitTo(entered: v)
                    fitToRefusal = entry.refusal
                    session.changeMethod { $0.fitToKeV = entry.keV }
                }
                .accessibilityIdentifier("edx.fitTo")
            }
            if let fitToRefusal {
                InspectorNote(fitToRefusal).accessibilityIdentifier("edx.fitTo.refused")
                    .onChange(of: session.source.map { ObjectIdentifier($0) }) { self.fitToRefusal = nil }   // a new file starts with the default range
            }
        }
        // Choosing Typed opens the k-factors sheet. The picker's binding only writes the source; the presentation follows the change here, not
        // from inside the binding's setter during the picker's own update.
        .onChange(of: method.kFactorSource) { old, new in if new == .typed, old != .typed { showTypedK = true } }
        .sheet(isPresented: $showTypedK) { EDXTypedKSheet(session: session) }
        .sheet(isPresented: $showFactors) { EDXFactorsSheet(session: session, method: session.mapMethod) }
    }

    /// A control onto the method: it reads the property and writes through the session, which refits once Quantify has run.
    private func binding<V: Equatable>(_ keyPath: WritableKeyPath<QuantificationMethod, V>) -> Binding<V> {
        Binding(get: { session.method[keyPath: keyPath] }, set: { new in session.changeMethod { $0[keyPath: keyPath] = new } })
    }
}

private struct EDXExportSection: View {
    let session: EDXSession
    let state: EDXRoomState
    let actions: EDXRoomActions

    var body: some View {
        let hasFit = session.fit != nil && !session.isFitting && !session.isChecking
        let hasPixelSize = session.scanPixel != nil
        InspectorSection("Export") {
            // Buttons and rows as mac4DSTEM's Export section, not a pop-up menu: what each writes is on its button.
            InspectorActionRow {
                exportButton(.results, "Results CSV…", "tablecells", enabled: hasFit, help: "The results table: element, line, net counts, at% and wt%, with the fit's provenance")
                exportButton(.method, "Method JSON…", "curlybraces", enabled: hasFit, help: "The quantification method in its own sorted-keys encoding, with its SHA-256")
            }
            InspectorActionRow {
                exportButton(.spectrum, "Spectrum CSV…", "waveform", enabled: session.hasSpectrumOfRegion, help: "The shown spectrum as energy and counts")
                exportButton(.spectrumMSA, "Spectrum MSA…", "waveform.path", enabled: session.hasSpectrumOfRegion, help: "The shown spectrum as an EMSA/MAS file")
            }
            InspectorActionRow {
                exportButton(.pins, "Regions CSV…", "square.dashed", enabled: !session.pins.isEmpty, help: "Each kept region's pixels, counts, net counts and composition")
                exportButton(.mapsPNG, "Maps…", "photo", enabled: !session.shownTiles.isEmpty, help: "The maps as one PNG")
            }
            // The figures for a paper (Electron-Microscopy-Studio#902): live text, the spectrum one path, the maps at their own pixels.
            InspectorActionRow {
                exportButton(.spectrumPDF, "Spectrum PDF…", "doc.richtext", enabled: session.hasSpectrumOfRegion,
                             help: "The spectrum as shown (its energy window, the strobe left out) as a 90 mm vector figure with its lines marked")
                exportButton(.spectrumSVG, "Spectrum SVG…", "doc.richtext", enabled: session.hasSpectrumOfRegion,
                             help: "The same spectrum figure as SVG, for Illustrator or Inkscape")
            }
            InspectorActionRow {
                exportButton(.mapsPDF, "Maps PDF…", "doc.richtext", enabled: !session.shownTiles.isEmpty,
                             help: "The maps as a 190 mm vector figure: each map at its own pixels, the regions as lines, a vector scale bar")
                exportButton(.mapsSVG, "Maps SVG…", "doc.richtext", enabled: !session.shownTiles.isEmpty,
                             help: "The same maps figure as SVG, for Illustrator or Inkscape")
            }
            if let exportCompositionByClass = actions.exportCompositionByClass, session.pools.contains(where: { $0.kind == "phase" }) {
                // The app's phase pools (mac4DSTEM's 4D scan), each fitted with this method, in one CSV.
                InspectorActionRow {
                    Button("Composition by Class…", systemImage: "square.grid.3x3") { Task { await exportCompositionByClass() } }
                        .help("Every phase pool of the 4D scan fitted with this method, one row per class, as CSV")
                        .accessibilityIdentifier("edx.export.compositionByClass")
                }
            }
            InspectorRow("Scale bar", help: hasPixelSize ? "Draw the scale bar on the exported maps" : "The file has no pixel size") {
                Toggle("Scale bar", isOn: Binding(get: { state.exportScaleBar && hasPixelSize }, set: { state.exportScaleBar = $0 })).labelsHidden().toggleStyle(.switch)
                    .disabled(!hasPixelSize)
                    .accessibilityIdentifier("edx.export.scaleBar")
                    .switchOnTheLine()
            }
            InspectorRow("Regions", help: "Draw the selected region on the exported maps") {
                Toggle("Regions", isOn: Bindable(state).exportRegions).labelsHidden().toggleStyle(.switch)
                    .accessibilityIdentifier("edx.export.regions")
                    .switchOnTheLine()
            }
            if !hasFit { InspectorNote("Results and method need Quantify first.") }
        }
    }

    private func exportButton(_ kind: EDXExportKind, _ title: String, _ symbol: String, enabled: Bool, help: String) -> some View {
        Button(title, systemImage: symbol) { Task { await state.export(kind, from: session, directory: actions.exportDirectory()) { actions.report($0) } } }
            // Not while a run is in flight: the export would be of numbers about to change (EMSuiteUI#125).
            .disabled(!enabled || session.isBusy)
            .help(session.isBusy && enabled ? "Wait until the room has finished" : help)
            .accessibilityIdentifier("edx.export.\(kind.rawValue)")
    }
}

// MARK: - Info

public struct EDXRoomInfo: View {
    let session: EDXSession

    public init(session: EDXSession) { self.session = session }

    public var body: some View {
        if let source = session.source {
            let m = source.metadata
            InspectorSection("Spectrum Image") {
                InspectorValueRow("File", m.fileName)
                InspectorValueRow("Format", m.origin == .veloxEMD ? "Velox EMD" : m.origin == .gmsDM4 ? "GMS DM4" : "–")
                InspectorValueRow("Scan", "\(m.scanWidth) × \(m.scanHeight) px")
                if let size = m.scanPixelSize, let unit = m.scanPixelUnit {
                    InspectorValueRow("Pixel size", "\(Num.sig(size, 4)) \(unit)")
                }
                InspectorValueRow("Channels", "\(m.channelCount)")
                InspectorValueRow("Energy axis", "\(Num.sig(m.energyOffsetEV, 4)) eV + i × \(Num.sig(m.energyDispersionEV, 4)) eV")
                if let frames = m.frames { InspectorValueRow("Frames", "\(frames)") }
                if let kv = m.beamEnergyKeV { InspectorValueRow("Beam", "\(Num.sig(kv, 6)) keV · \(m.beamEnergySource.phrase)") }
                if let a = m.alphaTiltDegrees { InspectorValueRow("Alpha tilt", "\(Num.sig(a, 6))°") }
                if let b = m.betaTiltDegrees { InspectorValueRow("Beta tilt", "\(Num.sig(b, 6))°") }
                if let i = m.instrument { InspectorValueRow("Instrument", i) }
            }
            if !m.detectors.isEmpty {
                InspectorSection("Detectors") {
                    ForEach(m.detectors, id: \.name) { d in
                        InspectorValueRow(d.name, [d.azimuthDegrees.map { "az \(Num.fixed($0, 1))°" },
                                                  d.elevationDegrees.map { "el \(Num.fixed($0, 1))°" },
                                                  d.solidAngle.map { "\(Num.sig($0, 3)) sr" }].compactMap { $0 }.joined(separator: " · "))
                    }
                    InspectorNote("As the file records them; live and real times are not interpreted.")
                }
            }
        } else {
            ContentUnavailableView(EDXRoomFormat.emptyTitle, systemImage: "waveform.path.ecg",
                                   description: Text("The file, its grid and its detector appear here."))
        }
    }
}
