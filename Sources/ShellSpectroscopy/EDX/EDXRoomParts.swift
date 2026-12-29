//
//  EDXRoomParts.swift
//  Role: the EDS room's parts one by one, for a window that brings its own frame (the iPad's `PadFrame`): the colour mix, its elements, the
//        spectrum, the results and the sentence of the bottom line; the settings are `EDXRoomSettings`, the tools `RegionTool.allCases` on
//        `EDXRoomState.tool`. `EDXRoom` lays out the same parts in panes. Whoever takes the parts puts `edxRoomLife` on the view that
//        stays on screen: it opens and exports files, starts the room over with another image and answers Esc.
//

import ShellControls
import ShellEDXModel
import SpectroCore
import SpectroEDX
import SwiftUI
import UniformTypeIdentifiers

/// The colour mix with its regions, without the elements above it and without tools beside it.
public struct EDXMixPicture: View {
    let session: EDXSession
    let state: EDXRoomState
    let actions: EDXRoomActions

    public init(session: EDXSession, state: EDXRoomState, actions: EDXRoomActions) {
        self.session = session; self.state = state; self.actions = actions
    }

    public var body: some View { EDXMapsBlock(session: session, state: state, overlay: actions.mapOverlay, showsElements: false) }
}

/// The elements in the mix as chips: a tap puts one in or takes it out, and each says the value at the pixel that was tapped. Nothing for
/// a single spectrum, which has no maps.
public struct EDXMixElements: View {
    let session: EDXSession
    let state: EDXRoomState

    public init(session: EDXSession, state: EDXRoomState) { self.session = session; self.state = state }

    public var body: some View {
        if !session.isSingleSpectrum {
            EDXElementChips(scan: session.source?.scanImage, width: session.source?.nx ?? 0, tiles: session.shownTiles, state: state)
        }
    }
}

/// The spectrum: the region's, the kept regions' over it, the tapped pixel's, and a profile along a drawn line as a faint inset.
public struct EDXSpectrumPicture: View {
    let session: EDXSession
    let state: EDXRoomState
    let showsHeader: Bool
    @Environment(\.roomyControls) private var isRoomy

    /// `showsHeader`: the line with the reading and the zoom buttons where the room is worked by touch; false where the window has both,
    /// from `EDXRoomState.reading(in:)` and `zoomSpectrum(_:in:)`.
    public init(session: EDXSession, state: EDXRoomState, showsHeader: Bool = true) {
        self.session = session; self.state = state; self.showsHeader = showsHeader
    }

    public var body: some View {
        // The pointer's pixel is read only inside `EDXHoverSpectrum`, so a mouse move redraws the spectrum and nothing here: the line profiles
        // are made when the line or the maps change, never per hover (EMSuiteUI#125).
        let profile = session.isSingleSpectrum ? [] : EDXRegionBridge.series(session)
        EDXHoverSpectrum(session: session, state: state, showsHeader: showsHeader)
            .overlay(alignment: .topTrailing) {
                if !profile.isEmpty {
                    // The profile along the selected line, over the spectrum: its own colours on a faint plate, so the spectrum stays visible.
                    ProfileChart(series: profile, unit: session.scanPixel?.unit ?? "px", valueTitle: session.mapMode.title)
                        .frame(width: 240).frame(maxHeight: 132)   // science: an inset chart
                        .padding(6)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 6))
                        // Under the names of the lines, which it would hide, and under the spectrum's own header, where it has one. A low
                        // pane takes from its height, so the energies under the plot stay in sight.
                        .padding(.top, EDXSpectrumView.rowsHeight + (isRoomy && showsHeader ? EDXSpectrumHeader.height : 0))
                        .padding(.bottom, EDXSpectrumView.bottom).padding(.trailing, 8)
                        .allowsHitTesting(!isRoomy)
                }
            }
    }
}

/// The results: the composition, the regions and what the fit says about itself.
public struct EDXResults: View {
    let session: EDXSession

    public init(session: EDXSession) { self.session = session }

    public var body: some View { EDXResultsPanel(session: session) }
}

/// What the room says in one line: its result and what that lacks, or the next thing to do. The three pieces are those of the iPad window's
/// bottom line.
public nonisolated struct EDXRoomSentence: Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        /// Nothing yet: the title is what to do next.
        case empty
        case result
        /// A result to look at before it is used, or none because something failed.
        case check
        case working
    }

    public var status: Status
    public var title: String
    public var detail: String?

    /// What the sentence is made of, as plain values.
    struct Facts {
        var isOpening = false
        var hasImage = true
        var tool = RegionTool.pointer
        var hint = ""
        var region = ""
        /// "208 pixels · 45213 counts"; nil while the region is being summed.
        var size: String?
        /// The sum is on its way; false after Stop ended it.
        var isSumming = false
        var hasElements = true
        var isAutoIDRunning = false
        var autoIDFailure: String?
        var isFitting = false
        var failure: String?
        /// The fit's elements with their at%; nil without a fit.
        var composition: [(symbol: String, atomicPercent: Double?)]?
        /// Why the fit has no at%.
        var refusal: String?
        /// Line intensities are all this spectrum gives, as it should be: no fault.
        var isIntensitiesOnly = false
        var caveat: String?
    }

    init(_ status: Status, _ title: String, detail: String? = nil) { self.status = status; self.title = title; self.detail = detail }

    /// While a shape is drawn its tool speaks; a fit that failed is the headline itself.
    init(_ facts: Facts, locale: Locale = .autoupdatingCurrent) {
        if facts.isOpening { self.init(.working, "Opening the file")
        } else if !facts.hasImage { self.init(.empty, "Open a spectrum image")
        } else if facts.tool != .pointer { self.init(.empty, facts.hint)
        } else if facts.isFitting { self.init(.working, "\(facts.region): fitting")
        } else if let failure = facts.failure { self.init(.check, Self.sentence(failure))
        } else if let composition = facts.composition {
            if let refusal = facts.refusal {
                self.init(facts.isIntensitiesOnly ? .result : .check, "\(facts.region): \(facts.isIntensitiesOnly ? "line intensities only" : "at% not computed")",
                          detail: Self.sentence(refusal) + Self.stop(refusal))
            } else {
                self.init(facts.caveat == nil ? .result : .check, "\(facts.region): \(Self.composition(composition, locale: locale))",
                          detail: facts.caveat.map { Self.sentence($0) + Self.stop($0) })
            }
        } else if facts.isAutoIDRunning { self.init(.working, "Auto ID is looking for elements")
        } else if !facts.hasElements {
            // A file that was just opened: Auto ID follows its first sum by itself.
            if facts.isSumming { self.init(.working, "\(facts.region): summing its spectrum")
            } else if let failure = facts.autoIDFailure { self.init(.check, Self.sentence(failure), detail: "Pick elements in the periodic table.")
            } else { self.init(.empty, EDXRoomFormat.noElementsDetail) }
        } else if let size = facts.size { self.init(.result, "\(facts.region): \(size)")
        } else if facts.isSumming { self.init(.working, "\(facts.region): summing its spectrum")
        } else { self.init(.check, "\(facts.region): stopped before its spectrum was summed") }
    }

    /// "Al 62.3, Mg 22.7, Si 14.9 at% and 2 more": the three strongest, and that there are others.
    static func composition(_ rows: [(symbol: String, atomicPercent: Double?)], locale: Locale) -> String {
        let found = rows.compactMap { r in r.atomicPercent.flatMap { $0 > 0 ? (symbol: r.symbol, percent: $0) : nil } }.sorted { $0.percent > $1.percent }
        guard !found.isEmpty else { return "no element found" }
        let named = found.prefix(3).map { "\($0.symbol) \(EDXRoomFormat.regionPercent($0.percent, locale: locale))" }.joined(separator: ", ") + " at%"
        return found.count > 3 ? "\(named) and \(found.count - 3) more" : named
    }

    private static func sentence(_ words: String) -> String { words.prefix(1).uppercased() + words.dropFirst() }
    private static func stop(_ words: String) -> String { words.last.map { ".!?…".contains($0) } == false ? "." : "" }
}

extension EDXRoomState {
    /// The bottom line for the room as it is.
    public func sentence(for session: EDXSession) -> EDXRoomSentence {
        let fit = session.fit
        var facts = EDXRoomSentence.Facts()
        facts.isOpening = session.isOpening; facts.hasImage = session.hasImage; facts.isSumming = session.isRefreshing
        facts.isAutoIDRunning = session.autoID == .running
        if case .failed(let why) = session.autoID { facts.autoIDFailure = why }
        facts.tool = tool; facts.hint = tool.hint; facts.region = session.regionName
        facts.size = session.isRegionSummed ? EDXRoomFormat.regionSize(pixels: session.regionPixels, counts: session.totalCounts) : nil
        facts.hasElements = session.canQuantify; facts.isFitting = session.isFitting; facts.failure = session.fitFailure
        // The fit of the region before stays until the new one lands.
        facts.composition = !session.isRegionSummed ? nil : fit?.rows.map { ($0.element, $0.failure == nil ? $0.atomicPercent : nil) }
        facts.refusal = fit?.abundanceRefusal; facts.isIntensitiesOnly = session.intensitiesOnly != nil
        facts.caveat = fit.flatMap { EDXRoomFormat.sentenceCaveat(of: $0) }
        return EDXRoomSentence(facts)
    }

    /// What a tap on the spectrum or on a map reads, for a window that shows it itself: "1.74 keV · 3582 counts · Si Kα", "Pixel 12, 30", or
    /// both; nil without a reading. `clearReading()` takes the marks away.
    public func reading(in session: EDXSession) -> String? {
        var parts: [String] = []
        let name = probePixel == nil ? nil : session.plotName
        if let energy = energyCursor, let read = SpectrumCursor.reading(at: energy, in: session.plot, of: name) {
            parts += [read.energy, read.counts]
            if let line = EDXSpectrumHeader.words(EDXPeakNames.names(at: energy, picked: session.picks.map(\.symbol), beam: session.beamEnergy)) { parts.append(line) }
        }
        if let pixel = probePixel { parts.append("Pixel \(pixel.x), \(pixel.y)") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    public func clearReading() { energyCursor = nil; probePixel = nil }

    /// One step of the spectrum's energy axis, for zoom buttons outside it.
    public func zoomSpectrum(_ step: EDXSpectrumWindow.Step, in session: EDXSession) {
        let plot = session.plot
        window = EDXSpectrumWindow.stepped(EDXSpectrumWindow.shown(window, plot: plot, markers: session.markers), step,
                                           domain: EDXSpectrumWindow.domain(of: plot), minimumSpan: EDXSpectrumWindow.minimumSpan(of: plot))
    }

    public func showWholeSpectrum() { window = nil; yZoom = 1 }
}

extension View {
    /// What the room does whatever its layout: its open and save panels, another image starting it over, Esc back to the arrow. `EDXRoom` has
    /// it; a window built from the parts puts it on once, on the view that stays while the parts come and go.
    public func edxRoomLife(session: EDXSession, state: EDXRoomState, actions: EDXRoomActions, openExtensions: [String]) -> some View {
        modifier(EDXRoomLife(session: session, state: state, actions: actions, openExtensions: openExtensions))
    }
}

private struct EDXRoomLife: ViewModifier {
    let session: EDXSession
    let state: EDXRoomState
    let actions: EDXRoomActions
    let openExtensions: [String]
    @State private var showImporter = false
    @Environment(\.roomyControls) private var isRoomy

    func body(content: Content) -> some View {
        content
        .onChange(of: state.importRequest) { showImporter = true }
        // The image, not its name: two folders hold files of one name. At the start too: an app opens images while the room is not on screen.
        .onChange(of: session.source.map { ObjectIdentifier($0) }, initial: true) {
            state.follow(session.source)
            // Maps that were there before this ran: their elements do not change again.
            if isRoomy { state.startMix(with: EDXMapsComposition.strongest(session.tiles, among: session.shownTiles.map(\.symbol))) }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: EDXRoom.importTypes(for: openExtensions), allowsMultipleSelection: false) { result in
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
    }
}
