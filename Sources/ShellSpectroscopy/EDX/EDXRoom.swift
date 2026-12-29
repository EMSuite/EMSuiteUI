//
//  EDXRoom.swift
//  Role: the EDX room (mac4DSTEM's Spectroscopy room, ADR 056 "maps first", cut to macTEM): a spectrum image from a Velox
//        .emd or a GMS .dm4 shown as maps, one spectrum and one results table, mounted by `WorkspaceView`'s room switch.
//        The room has its own document, the spectrum image, which is not an open image: it is opened from here
//        (`EDXRoomState.requestImport`) and held by `EDXSession`, so the Image, FFT and Results rooms keep their files.
//
//        LAYOUT: a 26-pt header (the file · the region's counts · Quantify) over the maps; below them the spectrum with the
//        results table beside it. The elements, Auto ID, the region, the quantification choices and the exports are the
//        inspector's (`EDXRoomInspector.swift`). The numbers are SpectroKit's; this file draws them.
//
//        EXPORT: the save panel is SwiftUI's `fileExporter` over a small text document (the results table, the method, the
//        spectrum are all text; no accessory is needed, which is what the Image room's AppKit panel exists for).
//

import ShellControls
import ShellLayout
import SwiftUI
import UniformTypeIdentifiers
import ShellEDXModel
import SpectroCore

public struct EDXRoom: View {
    let session: EDXSession
    let state: EDXRoomState
    let actions: EDXRoomActions
    let openExtensions: [String]
    @State private var showImporter = false
    @Environment(\.roomyControls) private var isRoomy

    /// `openExtensions`: the file extensions the Open panel offers and the empty room names ("emd", "dm4", "msa"), the ones the
    /// app's opener reads.
    public init(session: EDXSession, state: EDXRoomState, actions: EDXRoomActions, openExtensions: [String]) {
        self.session = session; self.state = state; self.actions = actions; self.openExtensions = openExtensions
    }

    /// The Open panel's types: one per extension; any file when none is known.
    package static func importTypes(for extensions: [String]) -> [UTType] {
        let types = extensions.compactMap { UTType(filenameExtension: $0) }
        return types.isEmpty ? [.data] : types
    }

    public var body: some View {
        Group {
            if session.isOpening {
                VStack(spacing: 12) {
                    ProgressView(value: session.openProgress)
                        .progressViewStyle(.linear)
                        .frame(maxWidth: EDXLayout.openingBarWidth)
                        .accessibilityLabel("Opening spectrum image")
                    Text("Opening spectrum image").font(.headline)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("edx.opening")
            } else if session.hasImage {
                VStack(spacing: 0) {
                    // No strip above the maps: the file, counts and region are the toolbar's display; the map mode is the inspector's, and so are the tools unless the app puts them beside the maps.
                    if session.isSingleSpectrum {
                        // One pixel has no maps: the spectrum and its results are the whole room.
                        EDXLowerPane(session: session, state: state)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        VerticalPaneSplit(storageKey: "edx.lowerSplit", defaultFraction: 0.6, resizeLabel: "Resize the maps and the spectrum",
                                          topName: "Maps", minimumTop: EDXLayout.lowerPaneMinimumHeight, minimumBottom: isRoomy ? EDXLayout.touchLowerPaneMinimumHeight : EDXLayout.lowerPaneMinimumHeight) {
                            let maps = EDXMapsBlock(session: session, state: state, overlay: actions.mapOverlay)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            if state.toolsBesideMaps {
                                maps.regionTools(Binding(get: { state.tool }, set: { state.tool = $0 }), room: "edx", answersShortcuts: false,
                                                 zoom: Binding(get: { state.mapView }, set: { state.mapView = $0 }))
                            } else {
                                maps
                            }
                        } bottom: {
                            EDXLowerPane(session: session, state: state)
                        }
                    }
                }
            } else {
                ContentUnavailableView {
                    Label(EDXRoomFormat.emptyTitle, systemImage: "waveform.path.ecg")
                } description: {
                    Text(EDXRoomFormat.openPrompt(extensions: openExtensions))
                } actions: {
                    Button("Open Spectrum Image…") { state.requestImport() }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("edx.openImage")
                }
            }
        }
        .onChange(of: state.importRequest) { showImporter = true }
        // The image, not its name: two folders hold files of one name. At the start too: an app opens images while the room is not on screen.
        .onChange(of: session.source.map { ObjectIdentifier($0) }, initial: true) {
            state.follow(session.source)
            // Maps that were there before this ran: their elements do not change again.
            if isRoomy { state.startMix(with: EDXMapsComposition.strongest(session.tiles, among: session.shownTiles.map(\.symbol))) }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: Self.importTypes(for: openExtensions), allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls): if let url = urls.first { actions.openPicked(url, in: session) }
            case .failure(let error): actions.present(error)
            }
        }
        .fileExporter(isPresented: Binding(get: { state.exporting != nil }, set: { if !$0 { state.exportFinished() } }),
                      document: EDXExportFile(data: state.exportData),
                      contentType: state.exporting?.contentType ?? .commaSeparatedText,
                      defaultFilename: session.exportStem + (state.exporting?.suffix ?? "")) { result in
            switch result {
            case .success(let url): actions.report("Exported \(url.lastPathComponent)")
            case .failure(let error): actions.present(error)
            }
            state.exportFinished()
        }
        // Esc goes back to the arrow tool wherever the focus is in the window (the tools may be in the inspector, outside this view, and a
        // tile being drawn on holds no focus, so `onExitCommand` here would rarely hear the key). A key equivalent, enabled only while a
        // drawing tool is chosen, so Esc is left alone otherwise; a text field or a sheet that takes Esc itself still comes first.
        .background {
            Button("Arrow Tool") { state.escape() }
                .keyboardShortcut(.cancelAction)
                .disabled(state.tool == .pointer)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("edx.room")
    }
}

/// The lower block: the spectrum (always, the regions' spectra overlaid; a profile along a drawn line as a faint inset over it) and the results beside it with a divider to drag. The per-region table
/// is a result, so it is part of the results area, not a pane of its own.
private struct EDXLowerPane: View {
    let session: EDXSession
    let state: EDXRoomState
    /// What a pane too narrow for both shows (iPad).
    @State private var shown = LowerPane.spectrum
    @Environment(\.roomyControls) private var isRoomy

    var body: some View {
        // The pointer's pixel is read only inside `EDXHoverSpectrum`, so a mouse move redraws the spectrum and nothing here: the line profiles
        // are made when the line or the maps change, never per hover (EMSuiteUI#125).
        let profile = session.isSingleSpectrum ? [] : EDXRegionBridge.series(session)
        if isRoomy {
            GeometryReader { geo in
                if LowerPane.showsBoth(width: geo.size.width, spectrum: EDXLayout.spectrumMinimumWidth, results: EDXLayout.resultsWidth.min) {
                    both(profile)
                } else {
                    one(profile)
                }
            }
        } else {
            both(profile)
        }
    }

    private func both(_ profile: [ProfileSeries]) -> some View {
        HorizontalPaneSplit(storageKey: "edx.resultsSplit", defaultFraction: 0.6, resizeLabel: "Resize the spectrum and the results", leadingName: "Spectrum",
                            minimumLeading: EDXLayout.spectrumMinimumWidth, minimumTrailing: EDXLayout.resultsWidth.min) {
            spectrum(profile)
        } trailing: {
            EDXResultsPanel(session: session)
        }
    }

    private func one(_ profile: [ProfileSeries]) -> some View {
        VStack(spacing: 0) {
            Picker("Below the maps", selection: $shown) {
                ForEach(LowerPane.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden()
            .controlSize(.large)
            .padding(.horizontal, LayoutPolicy.infobarHorizontalPadding).padding(.vertical, 4)
            .accessibilityIdentifier("edx.lowerPane")
            switch shown {
            case .spectrum: spectrum(profile)
            case .results: EDXResultsPanel(session: session)
            }
        }
    }

    private func spectrum(_ profile: [ProfileSeries]) -> some View {
        EDXHoverSpectrum(session: session, state: state)
            .overlay(alignment: .topTrailing) {
                if !profile.isEmpty {
                    // The profile along the selected line, over the spectrum: its own colours on a faint plate, so the spectrum stays visible.
                    ProfileChart(series: profile, unit: session.scanPixel?.unit ?? "px", valueTitle: session.mapMode.title)
                        .frame(width: 240).frame(maxHeight: 132)   // science: an inset chart
                        .padding(6)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 6))
                        // Under the names of the lines, which it would hide, and under the spectrum's own header, where it has one. A low
                        // pane takes from its height, so the energies under the plot stay in sight.
                        .padding(.top, EDXSpectrumView.rowsHeight + (isRoomy ? EDXSpectrumHeader.height : 0))
                        .padding(.bottom, EDXSpectrumView.bottom).padding(.trailing, 8)
                        .allowsHitTesting(!isRoomy)
                }
            }
    }
}

/// The spectrum with the pins' layers and, while the pointer is over a map, its pixel's spectrum as a temporary layer. The pixel's sum (a
/// full-grid mask and a pass over the image) runs off the main actor, one per pixel the pointer rests on: a move that comes before it lands
/// replaces it, and a pixel the pointer has left is never drawn (EMSuiteUI#125: it ran on the main actor at every mouse move).
private struct EDXHoverSpectrum: View {
    let session: EDXSession
    let state: EDXRoomState
    @State private var hover: EDXHoverSpectrumValue?
    @Environment(\.roomyControls) private var isRoomy

    /// A pixel an agent marked is drawn only where the maps show the mark and the header takes it away.
    private var readPixel: EDXHoverPixel? { isRoomy ? state.readPixel : state.hoverPixel }

    private var bands: [EDXSpectrumBand] {
        let shown = Set(EDXMapsComposition.selection(state.appearance.mix, scan: session.source?.scanImage, tiles: session.shownTiles))
        return session.lineBands.filter { shown.contains($0.symbol) }.map {
            EDXSpectrumBand(range: $0.range, color: state.appearance.coloring(for: $0.symbol, default: EDXRegionBridge.defaultColoring($0.symbol)).endColor)
        }
    }

    var body: some View {
        let pixel = EDXHoverSpectrumValue.shown(hover, for: readPixel)
        let layers = EDXRegionBridge.layers(session, pixel: pixel, plot: session.plot)
        VStack(spacing: 0) {
            if isRoomy { EDXSpectrumHeader(session: session, plot: session.plot, markers: session.markers, state: state) }
            EDXSpectrumView(plot: session.plot, markers: session.markers, hasFit: session.fit != nil, layers: layers, bands: isRoomy ? bands : [], state: state,
                            spectrumName: state.probePixel == nil ? nil : session.plotName)
                .overlay(alignment: .topLeading) {
                    SpectrumLayerLegend(layers: layers.filter { !$0.isTemporary }).padding(.leading, 56).padding(.top, 2)
                        .allowsHitTesting(false)
                }
                .dynamicTypeSize(...SpectrumType.plot)
        }
            .task(id: readPixel) {
                guard let at = readPixel, let source = session.source else { hover = nil; return }
                let (x, y) = (at.x, at.y)
                let spectrum = await Task.detached(priority: .userInitiated) { EDXSession.pixelSpectrum(of: source, x: x, y: y) }.value
                guard !Task.isCancelled else { return }
                hover = spectrum.map { EDXHoverSpectrumValue(pixel: at, spectrum: $0) }
            }
    }
}

/// One pixel's spectrum and the pixel it is of.
package struct EDXHoverSpectrumValue: Equatable {
    package let pixel: EDXHoverPixel
    package let spectrum: [Double]

    /// The spectrum to draw for the pointer at `pixel`: the one summed for that very pixel, nothing for another or for no pointer.
    package static func shown(_ value: EDXHoverSpectrumValue?, for pixel: EDXHoverPixel?) -> [Double]? {
        guard let value, let pixel, value.pixel == pixel else { return nil }
        return value.spectrum
    }
}

/// A file the save panel writes: the bytes `EDXRoomState.export` made (text, or the maps PNG).
public struct EDXExportFile: FileDocument {
    /// Every type an export passes to the save panel, the MSA one among them: a type missing here made the panel fall back to CSV, with the CSV's
    /// name and format for "Spectrum as MSA…" (#106). macTEM's EELS room writes its MSA through this file too.
    public static var readableContentTypes: [UTType] {
        [.commaSeparatedText, .json, .png, .pdf, .svg, .plainText, EDXExportKind.msa]
    }
    public var data: Data

    public init(data: Data) { self.data = data }

    public init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
