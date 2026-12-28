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

/// The elements in the mix as chips: a tap puts one in or takes it out, and each says the value at the pixel that was tapped.
public struct EDXMixElements: View {
    let session: EDXSession
    let state: EDXRoomState

    public init(session: EDXSession, state: EDXRoomState) { self.session = session; self.state = state }

    public var body: some View {
        EDXElementChips(scan: session.source?.scanImage, width: session.source?.nx ?? 0, tiles: session.shownTiles, state: state)
    }
}

/// The spectrum: the region's, the kept regions' over it, the tapped pixel's, and a profile along a drawn line as a faint inset.
public struct EDXSpectrumPicture: View {
    let session: EDXSession
    let state: EDXRoomState
    let showsHeader: Bool
    @Environment(\.roomyControls) private var isRoomy

    /// `showsHeader`: the line with the reading and the zoom buttons where the room is worked by touch; false where the window has both.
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
                        .frame(width: 240, height: 120)   // science: an inset chart
                        .padding(6)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 6))
                        .padding(8)
                        // Under the spectrum's own header, where it has one.
                        .padding(.top, isRoomy && showsHeader ? EDXSpectrumHeader.height : 0)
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

/// What the room says in one sentence: the next thing to do, or what to know about the result on screen.
public nonisolated struct EDXRoomSentence: Equatable, Sendable {
    public var text: String
    /// Something the numbers on screen suffer from, not a hint.
    public var isWarning: Bool

    init(_ text: String, isWarning: Bool = false) { self.text = text; self.isWarning = isWarning }

    /// While a shape is drawn its tool speaks; then a fit that failed, elements that are missing, and what the composition lacks.
    static func made(tool: RegionTool, hint: String, hasElements: Bool, failure: String?, caveat: String?) -> EDXRoomSentence {
        if tool != .pointer { return EDXRoomSentence(hint) }
        if let failure { return EDXRoomSentence(failure, isWarning: true) }
        if !hasElements { return EDXRoomSentence(EDXRoomFormat.noElementsDetail) }
        if let caveat { return EDXRoomSentence(caveat.prefix(1).uppercased() + caveat.dropFirst(), isWarning: true) }
        return EDXRoomSentence(hint)
    }
}

extension EDXRoomState {
    /// The bottom line's sentence for the room as it is.
    public func sentence(for session: EDXSession) -> EDXRoomSentence {
        .made(tool: tool, hint: tool.hint, hasElements: session.canQuantify, failure: session.fitFailure,
              caveat: session.fit.flatMap { EDXRoomFormat.absorptionCaveat($0) ?? EDXRoomFormat.densityCaveat($0) })
    }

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
