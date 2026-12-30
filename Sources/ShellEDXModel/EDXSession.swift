//
//  EDXSession.swift
//  Role: the one owner of the EDX room's state: the opened spectrum image, the picked elements, the region, the
//        quantification method, and what the last compute put on screen (the region's spectrum, the net-count maps, the
//        pooled fit). The room's views read it; they hold none of it.
//
//  Nothing here makes a number. `TEMCore/EDX/EDXCompute` is SpectroKit called with the room's choices; this owner decides
//  WHEN to ask: every pass runs in a detached task and lands only if no newer request was made meanwhile (`generation`).
//  Shared by both apps since MacEMUI's ShellEDXModel (one copy for macTEM and mac4DSTEM); what an app adds comes in through
//  `EDXRoomHost` (names, file opening), the pools (a 4D scan's regions) and the hooks below. The blueprint was mac4DSTEM's SpectroscopyRoomController, cut to one window, whole map and one rectangle, no pins, no
//  4D pools. Once the Quantify verb has run, the fit is live: every pick, region or setting re-fits (no Apply).
//

import Foundation
import Observation
import SpectroCore
import SpectroEDX
import os

/// One element's net-count map, as the tile shows it.
public nonisolated struct EDXMapTile: Identifiable, Equatable {
    public let symbol: String
    public let width: Int
    public let height: Int
    public let values: [Double]
    /// What the tile's picture was made from; two tiles with the same version are the same picture.
    public let version: Int
    /// "Al Kα" and, when the line is not a measurement, why.
    public let line: String
    public let note: String?
    /// What the values are: net counts, or a composition from the quantification maps.
    public var mode: EDXMapMode = .net
    /// How a composition tile was made, one statement each (`EDXQuantMaps.words`): the k source, what was not applied. Empty for net counts.
    package private(set) var words: [String] = []
    /// The pixels whose own numbers hold no composition (`EDXQuantMaps.gaps`).
    package private(set) var gaps: [String] = []
    /// Both as one line, about the numbers. nil for net counts.
    public var footer: String? { gaps.isEmpty && words.isEmpty ? nil : (gaps + words).joined(separator: " \u{00B7} ") }
    /// The largest finite value, found once when the tile is made (the colorbar's upper end), not per render.
    package let maxValue: Double
    /// What a composition tile draws in place of `values`, which stay the numbers; nil for net counts.
    package var drawing: EDXTileDrawing?
    public var id: String { symbol }

    public init(symbol: String, width: Int, height: Int, values: [Double], version: Int, line: String, note: String?,
                 mode: EDXMapMode = .net, footer: String? = nil) {
        self.symbol = symbol; self.width = width; self.height = height; self.values = values; self.version = version
        self.line = line; self.note = note; self.mode = mode; self.words = footer.map { [$0] } ?? []
        self.maxValue = values.reduce(0.0) { max($0, $1.isFinite ? $1 : 0) }
    }

    package init(symbol: String, width: Int, height: Int, values: [Double], version: Int, line: String, mode: EDXMapMode, words: [String],
                 gaps: [String], drawing: EDXTileDrawing?) {
        self.init(symbol: symbol, width: width, height: height, values: values, version: version, line: line, note: nil, mode: mode)
        self.words = words; self.gaps = gaps; self.drawing = drawing
    }

    public static func == (a: EDXMapTile, b: EDXMapTile) -> Bool {
        a.symbol == b.symbol && a.version == b.version && a.note == b.note && a.mode == b.mode && a.words == b.words && a.gaps == b.gaps
    }
}

/// The composition maps' pass: nothing asked, waiting for something only the person can give, running, landed, or the kit's refusal.
public nonisolated enum EDXMapsState: Equatable {
    case idle
    case blocked(String)
    case running
    case done
    case failed(String)
}

/// One line window's counts in the region's spectrum, before any fit (the rows of the table until Quantify has run).
public nonisolated struct EDXWindowRow: Identifiable, Equatable {
    public let symbol: String
    public let line: String
    public let net: Double
    public let sigma: Double
    public let note: String?
    public let failure: String?
    public var id: String { symbol + "|" + line }
}

/// A marker on the spectrum: where a picked element's alpha line sits.
public nonisolated struct EDXMarker: Identifiable, Equatable {
    public let symbol: String
    public let label: String
    public let energy: Double
    package let quantified: Bool
    public var id: String { symbol + "|" + label }
    public init(symbol: String, label: String, energy: Double, quantified: Bool) {
        self.symbol = symbol; self.label = label; self.energy = energy; self.quantified = quantified
    }
}

/// What the spectrum plot draws. With a fit: the fitted channels' model and continuum on the fit's own (refined) axis.
public nonisolated struct EDXPlot: Equatable {
    package var energyStart: Double
    package var energyStep: Double
    public var data: [Double]
    public var background: [Double] = []
    public var model: [Double] = []
    package var fitChannels: Range<Int> = 0..<0

    /// The fitted channels of a curve the kit returns over the whole axis (zero outside the fit range), with the energy of the first.
    package func fitted(_ values: [Double]) -> (start: Double, values: [Double]) {
        let lo = max(fitChannels.lowerBound, 0), hi = min(fitChannels.upperBound, values.count)
        guard lo < hi else { return (energyStart, []) }
        return (energyStart + energyStep * Double(lo), Array(values[lo..<hi]))
    }

    public init(energyStart: Double, energyStep: Double, data: [Double], background: [Double] = [], model: [Double] = [],
                 fitChannels: Range<Int> = 0..<0) {
        self.energyStart = energyStart; self.energyStep = energyStep; self.data = data
        self.background = background; self.model = model; self.fitChannels = fitChannels
    }
}

public nonisolated enum EDXAutoIDState: Equatable {
    case idle
    case running
    case done(EDXCompute.AutoIDOutcome)
    case failed(String)

    /// What the last finished run found; nil while idle, running or failed.
    public var outcome: EDXCompute.AutoIDOutcome? { if case .done(let o) = self { o } else { nil } }
}

/// A weak reference a progress callback can hold from another thread.
private final class WeakSession: @unchecked Sendable {
    weak var session: EDXSession?
    init(_ session: EDXSession) { self.session = session }
}

@Observable
public final class EDXSession {

    // MARK: The spectrum image

    public private(set) var source: (any SpectrumImageSource)?
    /// The scan image's finite range (the HAADF colorbar's ends), found when the source is bound.
    package private(set) var scanRange: ClosedRange<Double>?
    /// The path of the last image, also after `close()`: whether the next one is another file.
    @ObservationIgnored private var lastPath: String?
    public private(set) var isOpening = false
    public private(set) var openProgress = 0.0

    // MARK: The choices

    public private(set) var picks: [EDXPick] = []
    /// Elements the person took out by hand: Auto ID does not add them again.
    public private(set) var dismissed: Set<String> = []
    public private(set) var region: EDXRegion = .wholeMap
    /// Regions kept under a name; the spectrum and the fit follow the one selected.
    public private(set) var pins: [EDXPin] = []
    /// Lines drawn on the maps; the selected one's profile is the Profile tab's.
    public private(set) var lines: [EDXLine] = []
    public private(set) var selectedLineID: EDXLine.ID?
    /// The Quantification section's choices. Its `elements` are filled from `picks` when a fit runs.
    public private(set) var method = QuantificationMethod()
    /// The background the person works with, which every start begins on. One that came with the work kept for a file is not in it until the person
    /// picks it: work from before the smooth curve names the polynomial though nobody chose it (EMSuiteUI#395).
    @ObservationIgnored private var roomBackground = QuantificationMethod().backgroundChoice
    /// Where the background in use is from: the room's own, this file's kept work, or picked since the file was opened.
    private enum BackgroundOrigin { case room, file, picked }
    private var backgroundOrigin = BackgroundOrigin.room         // observed: `work` reads it

    // MARK: What the last compute put on screen

    public private(set) var plot = EDXPlot(energyStart: 0, energyStep: 0.01, data: [])
    /// The region's summed spectrum as the file stores it (the plot holds the same numbers as Doubles).
    public private(set) var spectrumCounts: [UInt64] = []
    /// The region `spectrumCounts` were summed over; nil before a file's first sum.
    private var summedRegion: EDXRegion?
    /// Whether the plot is the selected region's: not while another shape is dragged, nor after a Stop before the region was summed.
    package var isPlotOfRegion: Bool { !isPreviewing && summedRegion == region }
    /// Whether the last sum is the selected region's; true while its shape is dragged, unlike `isPlotOfRegion`.
    package var isRegionSummed: Bool { summedRegion == region }
    /// Whether there is a spectrum to export: only the selected region's, because the file carries that region's name.
    package var hasSpectrumOfRegion: Bool { !spectrumCounts.isEmpty && isPlotOfRegion }
    /// The plot's region by name, for words beside its counts: the selected region's name changes before its spectrum is summed.
    package var plotName: String { isPlotOfRegion ? regionName : "another region" }
    /// The kept region that the results and the counts are of. Not always the selected one: a new selection's sum takes a moment, and a Stop ends it.
    package var resultsPin: EDXPin? { pins.first { $0.region == summedRegion } }
    /// The name of the region that the results and the counts are of, as `regionName` for the selected one.
    package var resultsName: String {
        guard !isSingleSpectrum, let summedRegion else { return regionName }
        return summedRegion == region ? regionName : resultsPin?.name ?? summedRegion.name
    }
    /// A Stop left the selected region without its sum: selecting it again starts it.
    private var needsSum: Bool { hasImage && !isRefreshing && summedRegion != region }
    public private(set) var totalCounts: UInt64 = 0
    public private(set) var regionPixels = 0
    public private(set) var tiles: [EDXMapTile] = []
    public private(set) var windowRows: [EDXWindowRow] = []
    /// The visible pins' summed spectra (one layer each on the plot) and every pin's row of the Table tab, for the picks and region set of the last pass.
    public private(set) var pinSpectra: [EDXPin.ID: [Double]] = [:]
    public private(set) var pinRows: [EDXPins.Row] = []
    package private(set) var markers: [EDXMarker] = []
    /// The energies each mapped element's counts are summed over, as the maps and the net counts take them.
    package private(set) var lineBands: [EDXLineBand] = []
    /// The Quantify verb has run: the pooled fit is live from here on.
    package private(set) var quantifyActive = false
    public private(set) var fit: PooledQuantification?
    /// Set by the app for a spectrum whose composition the room must not give, with the reason: an SEM spectrum of a bulk sample, which
    /// exSpy quantifies not at all (its Cliff-Lorimer, zeta and cross-section methods are `EDSTEMSpectrum`'s; `EDSSEMSpectrum` gives line
    /// intensities only). The pooled fit then lands with its intensities (net ± σ) and no at%, wt% or k-free ratio, and the reason stands
    /// where the at% would ("at% not computed: …"), in the results CSV too; the wt%, at% and mass-thickness maps are refused with it
    /// (`mapsRefusal`). nil (the default, and after every open) quantifies as before.
    public private(set) var intensitiesOnly: String?
    public private(set) var fitFailure: String?
    public private(set) var isFitting = false
    /// The unlisted-line check is still running for the fit shown.
    public private(set) var isChecking = false
    public private(set) var autoID: EDXAutoIDState = .idle
    /// A refresh (the region's sum, the windows, the maps, the fit) is in flight.
    public private(set) var isRefreshing = false

    /// What the maps grid draws; wt% and at% come from `EDXQuantMaps` when the typed k allows.
    package private(set) var mapMode: EDXMapMode = .net
    public private(set) var mapsState: EDXMapsState = .idle
    /// How the maps are quantified; the pooled fit (results table) is always Cliff-Lorimer.
    package private(set) var mapMethod: EDXMapMethod = .cliffLorimer
    /// The zeta / cross-section factors, dose and source the person typed.
    package private(set) var dose = EDXDoseInputs()
    /// The composition tiles of the last landed pass, by mode.
    package private(set) var quantTiles: [EDXMapMode: [EDXMapTile]] = [:]
    /// The kit's maps behind `quantTiles` (a test compares them with the kit's per-pixel call).
    public private(set) var quantMaps: EDXQuantificationMaps? { didSet { if quantMaps != oldValue { onQuantMapsChange?() } } }

    /// The infobar's events (an open, an error); set by the window, which owns the status line.
    @ObservationIgnored public var onEvent: ((String) -> Void)?
    /// Errors the person must see (a file that is not a spectrum image).
    @ObservationIgnored public var onFailure: ((any Error) -> Void)?
    /// Told before the room lets its image go, for another file or because it closes, while `work` can still be read.
    @ObservationIgnored public var onWillReplace: (() -> Void)?
    /// Told when the room has begun on another image, whichever button opened it: an app that keeps the work looks for it now (`restore`).
    @ObservationIgnored public var onBind: ((any SpectrumImageSource) -> Void)?
    /// Told when `quantMaps` land or clear (mac4DSTEM's precipitate joins read them).
    @ObservationIgnored public var onQuantMapsChange: (() -> Void)?
    /// Regions another view of the window supplies as masks (mac4DSTEM: the 4D scan's pools), offered by the Source row
    /// (`applyPools`); empty when the app supplies none.
    public private(set) var pools: [EDXPoolRegion] = []

    @ObservationIgnored private var cache = EDXComputeCache()
    /// The room's compute cache (a test's question: what is still kept).
    package var computeCache: EDXComputeCache { cache }
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    /// The live spectrum of a drag (`previewRegion`): the running sum, the shape waiting for it, and whether the plot shows a preview.
    @ObservationIgnored private var previewTask: Task<Void, Never>?
    @ObservationIgnored private var pendingPreview: EDXRegion?
    @ObservationIgnored private var previewDone = true
    private var isPreviewing = false
    @ObservationIgnored private var checkTask: Task<Void, Never>?
    /// The unlisted-line check in flight after a fit (the at% is held until it lands); a window that records the Quantify step
    /// waits on it.
    public var pendingCheck: Task<Void, Never>? { checkTask }
    @ObservationIgnored private var autoIDTask: Task<Void, Never>?
    @ObservationIgnored private var openTask: Task<Void, Never>?
    /// Counts the opens, so a progress update knows whether its read is still the current one.
    @ObservationIgnored private var openRun = 0
    @ObservationIgnored private var mapsTask: Task<Void, Never>?
    /// The chain after an open: the first spectrum, then Auto ID. Stop ends it with the rest.
    @ObservationIgnored private var bindTask: Task<Void, Never>?
    @ObservationIgnored private var mapsRun = 0
    /// The windows of the last landed refresh: the net maps the composition pass reads.
    @ObservationIgnored private var lastWindows: EDXCompute.Windows?
    @ObservationIgnored private var tileVersion = 0
    /// The tiles' display-filtered values and windows, made once per tile version and filter, not on every contrast tick (MacEMUI#158).
    @ObservationIgnored package let filteredMaps = EDXFilteredMaps()
    /// The newest Auto ID run; an older one that lands later is dropped.
    @ObservationIgnored private var autoIDRun = 0
    /// How many pins and lines were ever made in this image: numbers, default names and palette colours follow them, so a deleted one is not reused.
    @ObservationIgnored private var colorsIssued = 0   // regions and lines share it: the palette colour follows the count
    @ObservationIgnored private var linesIssued = 0
    /// The settings the image was bound with (they outlive a file, `bind`), to tell what was changed on it; nil when it was bound with
    /// its work: that is kept whatever it holds.
    @ObservationIgnored private var boundSettings: Settings?
    private struct Settings: Equatable {
        var method: QuantificationMethod, mapMode: EDXMapMode, mapMethod: EDXMapMethod, dose: EDXDoseInputs
    }
    /// What the last fit with its check, and the last composition maps, took on this image decides whether its work asks for them again: up
    /// to this long they run by themselves when the file opens again, above it they wait for the person (Electron-Microscopy-Studio#1350).
    @ObservationIgnored package var quickLimit: Duration = .seconds(10)
    private var isFitQuick = false
    private var isMapsPassQuick = false
    @ObservationIgnored private var mapsStart = ContinuousClock.now
    /// Auto ID was asked for, by the open or the person, and has not answered.
    private var isAutoIDDue = false
    /// The work a restore could not read, for a newer version: `work` gives it back as it came until something is done here.
    private var unreadWork: EDXWork?
    /// The method a restore could not read, with whether Quantify had run with it: kept until the person changes the room's or quantifies.
    private var unreadMethod: (json: String, isQuantified: Bool)?
    /// What a restore left out of the work it was given, in words for the person; nil where everything came back. The opened line ends with it.
    public private(set) var workLeftOut: String?
    private var settings: Settings { Settings(method: method, mapMode: mapMode, mapMethod: mapMethod, dose: dose) }
    @ObservationIgnored private var pinDataTask: Task<Void, Never>?
    /// The kept regions' fits by region, for one method and one set of elements: choosing another region runs none of them again.
    @ObservationIgnored private var pinFits: (method: QuantificationMethod, symbols: [String], intensitiesOnly: String?, byRegion: [String: EDXPins.Fitted])?
    @ObservationIgnored private var pinDataRun = 0

    /// The app the room sits in: its names in the export files and its file opener.
    @ObservationIgnored package let host: EDXRoomHost

    public init(host: EDXRoomHost) { self.host = host }

    // MARK: Derived

    /// The tiles the grid draws: the net maps, or the composition of the chosen mode once it has landed.
    public var shownTiles: [EDXMapTile] { mapMode == .net ? tiles : (quantTiles[mapMode] ?? tiles) }
    /// Something Stop can end: an open, a refresh, a fit and its check, Auto ID, a composition pass.
    public var isBusy: Bool { isOpening || isRefreshing || isFitting || isChecking || autoID == .running || mapsState == .running }
    public var hasImage: Bool { source != nil }
    /// Kept regions are still being fitted behind the results; the room can be used meanwhile, so it is not busy.
    package var isFittingRegions: Bool { fit != nil && pinRows.contains { $0.fitted == nil } }
    /// The file's real-space pixel size and its unit ("nm"), when it states one: a line profile is then in that unit; else in scan pixels.
    public var scanPixel: (size: Double, unit: String)? {
        guard let m = source?.metadata, let size = m.scanPixelSize, size > 0, let unit = m.scanPixelUnit, !unit.isEmpty else { return nil }
        return (size, unit)
    }
    public var fileName: String { source?.metadata.fileName ?? "" }
    package var fileBeamEnergy: Double? { source?.metadata.beamEnergyKeV }
    /// Why the absorption correction cannot be applied to this file whatever is typed, or nil: no stage tilt, no detector geometry. The kit
    /// decides, by what the file states and not by who wrote it, so the switch is off and disabled exactly where the fit would refuse, and a
    /// GMS file with its tilt and detector has it.
    package var absorptionUnavailableReason: String? { Self.absorptionUnavailableReason(metadata: source?.metadata) }
    package nonisolated static func absorptionUnavailableReason(metadata: SpectrumImageMetadata?) -> String? {
        guard let metadata else { return nil }
        do { _ = try EDXQuantification.takeOffDegrees(metadata: metadata); return nil }
        catch { return "Not available for this file. \((error as? LocalizedError)?.errorDescription ?? "\(error)")" }
    }
    /// The beam energy a run uses: the typed one, else the file's.
    public var beamEnergy: Double? { method.beamEnergyKeV ?? fileBeamEnergy }
    /// A one-pixel file (an .msa, a single Velox spectrum): there are no maps, no region to draw, and the words say "Spectrum", not "Whole map".
    public var isSingleSpectrum: Bool { (source?.nx ?? 0) * (source?.ny ?? 0) == 1 }
    /// The selected region's name as the person reads it: the kept region's own ("Region 2", or what it was renamed to), "Region" for a
    /// shape not kept, "Whole map", or "Spectrum" for a one-pixel file. The results header, the export names and the CSVs' region lines.
    public var regionName: String { isSingleSpectrum ? "Spectrum" : keptName }
    /// The kept region's name, else the region's ("Region", "Whole map").
    private var keptName: String { selectedPin?.name ?? region.name }
    public var canQuantify: Bool { hasImage && picks.contains { $0.role == .quantify } }
    public var quantifyBlocker: String? {
        hasImage && !canQuantify ? "Pick at least one element to quantify." : nil
    }
    /// The default stem of an export file: the image, the region.
    public var exportStem: String { SpectroscopyExport.fileStem(imageName: fileName, regionName: keptName) }

    // MARK: Opening

    /// Reads a spectrum image off the main actor and starts the room over on it. A newer open replaces one in flight. The
    /// returned task ends when the room has its first spectrum and Auto ID has run (a test awaits it). `work`: as in `bind`, looked up
    /// once the file is read.
    @discardableResult
    public func open(url: URL, restoring work: @autoclosure @escaping @MainActor () -> EDXWork? = nil) -> Task<Void, Never> {
        openTask?.cancel()
        openRun += 1
        isOpening = true
        openProgress = 0
        onEvent?("Opening \(url.lastPathComponent)…")
        let box = WeakSession(self), host = host, run = openRun
        let task = Task { [weak self] in
            do {
                let loaded = try await Self.read(url, host: host) { fraction in
                    // A late update of a replaced or finished read is dropped: it would overwrite the newer read's progress.
                    Task { @MainActor in
                        guard let session = box.session, session.isOpening, session.openRun == run else { return }
                        session.openProgress = fraction
                    }
                }
                guard let self, !Task.isCancelled else { return }
                self.isOpening = false
                await self.bind(loaded, restoring: work()).value
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.isOpening = false
                if !(error is CancellationError) && !(error is SpectroCancelled) { self.onFailure?(error) }
            }
        }
        openTask = task
        return task
    }

    /// The read, holding the sandbox scope while it lasts (as `AppState.read` does for an image).
    @concurrent
    nonisolated private static func read(_ url: URL, host: EDXRoomHost, progress: @escaping @Sendable (Double) -> Void) async throws -> LoadedSpectrumImage {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try host.open(url, progress)
    }

    /// Starts the room over on `source`: no elements, the whole map, the method kept (it is the person's choice, not a
    /// property of the file) but for the specimen's thickness and density, which another file starts without, and a background that came with
    /// the work kept for the file before. Auto ID runs on open and its picks are applied (mac4DSTEM ADR 057 item 4); nothing is
    /// quantified until the Quantify verb. With `work` (this file's, from `EDXSession.work`) the room starts on that instead: its elements,
    /// regions and settings, those that do not fit the image left out (`workLeftOut`); Auto ID runs only where it had not answered, and
    /// Quantify and the composition maps run again where they had run and were quick (`quickLimit`). `work` is looked up after
    /// `onWillReplace`, so a file opened over itself starts on what the app has just kept: write the look-up in the call.
    @discardableResult
    public func bind(_ source: any SpectrumImageSource, restoring work: @autoclosure () -> EDXWork? = nil) -> Task<Void, Never> {
        if self.source != nil { onWillReplace?() }
        let chain = start(on: source, restoring: work())
        onBind?(source)
        // A `restore` called in `onBind` itself has started the room over: the caller waits for that start, not for the one it replaced. A
        // `restore` called later has a task of its own to wait for.
        return bindTask ?? chain
    }

    /// Starts the room over on the image it has, with `work` (`bind(_:restoring:)`): `EDXSession.work` answers with it from this call on, and
    /// the returned task ends when the spectrum and, where it had run, the fit are there. For an app that learns of the work only once the
    /// file is open: `open(url:restoring:)` spares the first Auto ID. What the app said of the file (`setIntensitiesOnly`) stands.
    /// `image` is the one the work belongs to (what `onBind` gave): with another image open by now nothing happens and the answer is nil, so
    /// a look-up that took a moment cannot put one file's work on the next.
    @discardableResult
    public func restore(_ work: EDXWork, on image: any SpectrumImageSource) -> Task<Void, Never>? {
        guard let source, source === image else { return nil }
        return start(on: source, restoring: work, intensitiesOnly: intensitiesOnly)
    }

    /// Lets go of everything done on this image: it is as it opened, Auto ID run again. The settings that outlive a file stay (`bind`).
    @discardableResult
    public func startOver() -> Task<Void, Never>? {
        guard let source else { return nil }
        return start(on: source, restoring: nil, intensitiesOnly: intensitiesOnly)
    }

    private func start(on source: any SpectrumImageSource, restoring work: EDXWork?, intensitiesOnly reason: String? = nil) -> Task<Void, Never> {
        cancelWork()
        // Thickness and density are the specimen's: on another file they would correct the new at% for the old specimen, without a word.
        if let lastPath, lastPath != source.metadata.filePath { method.thickness = nil; method.densityGPerCm3 = nil }
        lastPath = source.metadata.filePath
        self.source = source
        scanRange = source.scanImage.flatMap { values in
            let finite = values.filter(\.isFinite)
            guard let lo = finite.min(), let hi = finite.max() else { return nil }
            return Double(lo)...Double(hi)
        }
        cache = EDXComputeCache()
        summedRegion = nil
        picks = []; dismissed = []; region = .wholeMap; pins = []; lines = []; selectedLineID = nil; pinSpectra = [:]; pinRows = []; pinFits = nil; colorsIssued = 0; linesIssued = 0; pinDataTask?.cancel()
        quantifyActive = false; fit = nil; fitFailure = nil; isFitting = false; isChecking = false; intensitiesOnly = reason
        tiles = []; windowRows = []; markers = []; lineBands = []; autoID = .idle; isAutoIDDue = true
        unreadWork = nil; unreadMethod = nil; workLeftOut = nil
        clearQuantMaps(); lastWindows = nil
        method.beamEnergyKeV = nil
        method.elements = []
        method.backgroundChoice = roomBackground; backgroundOrigin = .room
        boundSettings = settings
        isFitQuick = false; isMapsPassQuick = false
        if let work { apply(work, on: source) }
        giveEveryFoundElementItsRow()
        let meta = source.metadata
        let opened = Self.openedLine(fileName: meta.fileName, width: meta.scanWidth, height: meta.scanHeight, channels: meta.channelCount)
        onEvent?(workLeftOut.map { "\(opened). \($0)" } ?? opened)
        let first = refresh(), restored = region
        let chain = Task { [weak self] in
            await first?.value
            guard let self, !Task.isCancelled, self.source === source, self.isAutoIDDue else { return }
            // The whole map, as on any open, also when the restored work has a region selected; a region drawn since then is searched itself.
            let auto = self.region == restored ? self.startAutoID(on: .wholeMap, named: EDXRegion.wholeMap.name) : self.runAutoID()
            await auto?.value
        }
        bindTask = chain
        return chain
    }

    // MARK: The work done on a file

    /// What the person did on this image, for the app to keep with the file and give back to `open(url:restoring:)`; nil with no image,
    /// and while nothing was done (Auto ID's own picks, the whole map, the settings it was opened with). A background picked here is something
    /// done, also when it is the one the file opened with: polynomial and back to smooth is a choice. It holds choices, not results,
    /// and leaves out a pool of a 4D scan. It reads observed state only, so observation tracking follows it. A fit or a composition map that
    /// was slow, failed, was stopped or has not finished once is not asked for again; one that is run again keeps its word until it is done.
    /// Work of a newer version comes back as it was given until something is done here; its fields that this version does not know are not
    /// in the value, so an app leaves its file alone while `work` equals what it gave.
    public var work: EDXWork? {
        guard source != nil else { return nil }
        let whole = EDXWork.Shape(kind: EDXRegion.wholeMap.shapeName, numbers: []), selected = EDXWork.Shape(region) ?? whole
        let isTouched = picks.contains(where: \.manual) || !dismissed.isEmpty || selected != whole || !pins.isEmpty || !lines.isEmpty
            || quantifyActive || settings != boundSettings || backgroundOrigin == .picked
        guard isTouched else { return unreadWork }
        return EDXWork(
            picks: picks.map { EDXWork.Pick($0) }, dismissed: dismissed.sorted(),
            regions: pins.compactMap { pin in
                EDXWork.Shape(pin.region).map {
                    EDXWork.Region(name: pin.name, number: pin.number, color: pin.color, isVisible: pin.isVisible, shape: $0)
                }
            },
            lines: lines.map {
                EDXWork.Line(name: $0.name, number: $0.number, color: $0.color, isVisible: $0.isVisible,
                             ends: [$0.from.x, $0.from.y, $0.to.x, $0.to.y])
            },
            selectedRegion: selected,
            selectedLine: selectedLineID.flatMap { id in lines.firstIndex { $0.id == id } },
            method: unreadMethod?.json ?? method.canonicalJSON, mapMode: (isMapsPassQuick ? mapMode : .net).rawValue,
            mapMethod: mapMethod.rawValue, dose: dose, isQuantified: unreadMethod?.isQuantified ?? (quantifyActive && isFitQuick),
            isAutoIDDue: isAutoIDDue, intensitiesOnly: intensitiesOnly, colorsIssued: colorsIssued, linesIssued: linesIssued)
    }

    /// Puts `work` in place of the empty start `start` has just made, and says in `workLeftOut` what it could not use: all of it, for a
    /// version this build does not know.
    private func apply(_ work: EDXWork, on source: any SpectrumImageSource) {
        guard work.version == EDXWork.currentVersion else {
            unreadWork = work
            workLeftOut = "The work kept with this file is from a newer version of \(host.appName) and is not shown. It is replaced once you change "
                + "something here."
            return
        }
        isAutoIDDue = work.isAutoIDDue
        if let reason = work.intensitiesOnly { intensitiesOnly = reason }
        for pick in work.picks.compactMap(\.pick) where !picks.contains(where: { $0.symbol == pick.symbol }) { picks.append(pick) }
        picks.sort { (EDXElements.z(of: $0.symbol) ?? 0) < (EDXElements.z(of: $1.symbol) ?? 0) }
        dismissed = Set(work.dismissed).subtracting(picks.map(\.symbol))
        let kept = Self.drawn(in: work, on: source)
        var regionsLeftOut = kept.regionsLeftOut
        pins = kept.pins
        lines = kept.lines
        selectedLineID = kept.selectedLine
        if let selected = work.selectedRegion.region(nx: source.nx, ny: source.ny) {
            region = selected
        } else if !work.regions.contains(where: { $0.shape == work.selectedRegion }) {
            regionsLeftOut += 1
        }
        colorsIssued = min(max(work.colorsIssued, 0), 1 << 30)
        linesIssued = min(max(work.linesIssued, 0), 1 << 30)
        mapMode = EDXMapMode(rawValue: work.mapMode) ?? .net
        isMapsPassQuick = mapMode != .net
        mapMethod = EDXMapMethod(rawValue: work.mapMethod) ?? .cliffLorimer
        dose = work.dose
        // A method this build cannot read is not replaced by another one's numbers: the room keeps its own and waits for the verb.
        if let read = QuantificationMethod.decode(work.method) {
            method = read
            backgroundOrigin = .file
            method.elements = []
            quantifyActive = work.isQuantified
            isFitQuick = work.isQuantified
        } else {
            unreadMethod = (work.method, work.isQuantified)
        }
        boundSettings = nil
        let areMapsRead = EDXMapMode(rawValue: work.mapMode) != nil && EDXMapMethod(rawValue: work.mapMethod) != nil
        workLeftOut = Self.leftOut(elements: work.picks.count(where: { $0.pick == nil }), regions: regionsLeftOut, lines: work.lines.count - lines.count,
                                   isMethodRead: unreadMethod == nil, areMapsRead: areMapsRead)
    }

    /// The regions and lines of `work` that fit the scan, each shape once.
    private static func drawn(in work: EDXWork, on source: any SpectrumImageSource)
        -> (pins: [EDXPin], lines: [EDXLine], selectedLine: EDXLine.ID?, regionsLeftOut: Int) {
        var pins: [EDXPin] = [], lines: [EDXLine] = [], selected: EDXLine.ID?, leftOut = 0
        for kept in work.regions {
            guard let shape = kept.shape.region(nx: source.nx, ny: source.ny) else { leftOut += 1; continue }
            guard !pins.contains(where: { $0.region == shape }) else { continue }
            pins.append(EDXPin(name: kept.name, region: shape, number: sound(kept.number), color: kept.color, isVisible: kept.isVisible))
        }
        for (i, kept) in work.lines.enumerated() {
            guard kept.ends.count == 4 else { continue }
            let a = PixelPoint(x: kept.ends[0], y: kept.ends[1]), b = PixelPoint(x: kept.ends[2], y: kept.ends[3])
            let line = EDXLine(name: kept.name, number: sound(kept.number), from: a, to: b, color: kept.color, isVisible: kept.isVisible)
            let isOnGrid = [a, b].allSatisfy { 0 <= $0.x && $0.x <= Double(source.nx) && 0 <= $0.y && $0.y <= Double(source.ny) }
            guard isOnGrid, line.length >= 1 else { continue }
            lines.append(line)
            if i == work.selectedLine { selected = line.id }
        }
        return (pins, lines, selected, leftOut)
    }

    /// Adds the work kept with the file to what the person has done on it already: for a record read after the first click, when `restore`
    /// would throw that click away. The person's own choices stay: an element picked or taken out by hand, a region, a line, a setting that is
    /// no longer as opened (the k-factors with their source count as one, and so do the factors of the maps, and a background picked with its estimator). What is selected stays too. Quantify and the composition maps are not
    /// started, nor are the maps switched from net counts; where the person has them on already they follow what came back. The kept regions and
    /// lines keep their numbers, and those just drawn count on from them. With nothing done yet it is `restore`. The answer is whether the work
    /// is in the room: false with another image open than `image`, the one it belongs to, and for work of a newer version. The same work given
    /// twice changes nothing the second time.
    @discardableResult
    public func complete(from work: EDXWork, on image: any SpectrumImageSource) -> Bool {
        guard let source, source === image else { return false }
        guard self.work != nil else { return restore(work, on: image) != nil && work.version == EDXWork.currentVersion }
        guard work.version == EDXWork.currentVersion else {
            onEvent?("The work kept with this file is from a newer version of \(host.appName) and is not used.")
            return false
        }
        let picksBefore = picks, settingsBefore = settings, reasonBefore = intensitiesOnly, takenOut = dismissed
        for symbol in work.dismissed where !picks.contains(where: { $0.symbol == symbol && $0.manual }) {
            picks.removeAll { $0.symbol == symbol }
            dismissed.insert(symbol)
        }
        for pick in work.picks.compactMap(\.pick) where !takenOut.contains(pick.symbol) {
            if let i = picks.firstIndex(where: { $0.symbol == pick.symbol }) {
                if !picks[i].manual { picks[i] = pick }
            } else {
                picks.append(pick)
                dismissed.remove(pick.symbol)
            }
        }
        picks.sort { (EDXElements.z(of: $0.symbol) ?? 0) < (EDXElements.z(of: $1.symbol) ?? 0) }

        let kept = Self.drawn(in: work, on: source)
        addDrawn(pins: kept.pins.filter { pin in !pins.contains { $0.region == pin.region } },
                 lines: kept.lines.filter { line in !lines.contains { $0.from == line.from && $0.to == line.to } }, of: work)

        var isMethodRead = true
        if let opened = boundSettings {
            if unreadMethod != nil {
                isMethodRead = false
            } else if let read = QuantificationMethod.decode(work.method) {
                let picked = backgroundOrigin == .picked ? method.backgroundChoice : nil
                method = Self.changes(from: opened.method, to: method, over: read)
                if let picked { method.backgroundChoice = picked } else { backgroundOrigin = .file }
                if case .failed(EDXCompute.autoIDNeedsBeamNote) = autoID, beamEnergy != nil { autoID = .idle }
            } else {
                isMethodRead = false
                if !quantifyActive, method == opened.method { unreadMethod = (work.method, work.isQuantified) }
            }
            if mapMethod == opened.mapMethod, let read = EDXMapMethod(rawValue: work.mapMethod) { mapMethod = read }
            if dose == opened.dose { dose = work.dose }
        }
        if intensitiesOnly == nil { intensitiesOnly = work.intensitiesOnly }
        giveEveryFoundElementItsRow()
        if let left = Self.leftOut(elements: work.picks.count(where: { $0.pick == nil }), regions: kept.regionsLeftOut,
                                   lines: work.lines.count - kept.lines.count, isMethodRead: isMethodRead,
                                   areMapsRead: EDXMapMethod(rawValue: work.mapMethod) != nil) {
            onEvent?(left)
        }
        if picks != picksBefore || settings != settingsBefore || intensitiesOnly != reasonBefore { refresh() }
        refreshPinData()
        return true
    }

    /// The kept method with what the person has changed since the file opened. The k-factors with their source are one choice;
    /// the k that a run fills in for a computed set is none, and "Typed" with no factor typed yet never replaces typed factors. A background
    /// picked here is taken by the caller, with its estimator.
    private static func changes(from opened: QuantificationMethod, to now: QuantificationMethod, over kept: QuantificationMethod) -> QuantificationMethod {
        var m = kept
        m.elements = []
        func take<T: Equatable>(_ field: WritableKeyPath<QuantificationMethod, T>) {
            if now[keyPath: field] != opened[keyPath: field] { m[keyPath: field] = now[keyPath: field] }
        }
        take(\.estimator); take(\.polynomialOrder); take(\.lockEnergyAxis); take(\.fitToKeV)
        take(\.absorptionCorrection); take(\.thickness); take(\.densityGPerCm3); take(\.beamEnergyKeV); take(\.sigmaK)
        let isKKept = switch now.kFactorSource {
        case .computed: opened.kFactorSource == .computed && kept.kFactorSource == .typed && !kept.typedK.isEmpty
        case .typed where now.typedK.isEmpty: kept.kFactorSource == .typed || (opened.kFactorSource == .typed && opened.typedK.isEmpty)
        case .typed: opened.kFactorSource == .typed && now.typedK == opened.typedK && now.kSource == opened.kSource && now.kDate == opened.kDate
            && now.kReference == opened.kReference
        }
        if !isKKept {
            m.kFactorSource = now.kFactorSource; m.typedK = now.typedK
            m.kSource = now.kSource; m.kDate = now.kDate; m.kReference = now.kReference
        }
        return m
    }

    /// Puts kept regions and lines before those just drawn, whose numbers, and names where the room gave them, move on past the kept ones.
    private func addDrawn(pins keptPins: [EDXPin], lines keptLines: [EDXLine], of work: EDXWork) {
        guard !keptPins.isEmpty || !keptLines.isEmpty else { return }
        let colors = min(max(work.colorsIssued, 0), 1 << 30), issued = min(max(work.linesIssued, 0), 1 << 30)
        let isNumbered = pins.map { $0.name.wholeMatch(of: /Region \d+/) != nil }
        var taken = Set(keptPins.map(\.name) + zip(pins, isNumbered).filter { !$0.1 }.map(\.0.name)), n = keptPins.count + 1
        for i in pins.indices {
            pins[i].number += colors
            guard isNumbered[i] else { continue }
            while !taken.insert("Region \(n)").inserted { n += 1 }
            pins[i].name = "Region \(n)"
        }
        for i in lines.indices {
            lines[i].number += colors
            if let n = lines[i].name.wholeMatch(of: /Line (\d{1,9})/).flatMap({ Int($0.1) }) { lines[i].name = "Line \(n + issued)" }
        }
        pins = keptPins + pins
        lines = keptLines + lines
        colorsIssued += colors
        linesIssued += issued
    }

    /// A stored number a damaged file cannot make a trap of: regions and lines count from 1, and the next one is this plus 1.
    private static func sound(_ number: Int) -> Int { min(max(number, 1), 1 << 30) }

    /// What a restore could not use, in one or two sentences; nil for nothing.
    package nonisolated static func leftOut(elements: Int, regions: Int, lines: Int, isMethodRead: Bool, areMapsRead: Bool) -> String? {
        func counted(_ n: Int, _ one: String) -> String? { n == 0 ? nil : n == 1 ? "1 \(one)" : "\(n) \(one)s" }
        let shapes = [counted(elements, "element"), counted(regions, "region"), counted(lines, "line")].compactMap(\.self)
        let settings = [isMethodRead ? nil : "quantification settings", areMapsRead ? nil : "map settings"].compactMap(\.self)
        var said: [String] = []
        if !shapes.isEmpty {
            said.append("Left out of the work kept with this file, because it does not fit: \(shapes.joined(separator: ", ")).")
        }
        if !settings.isEmpty {
            said.append("The kept \(settings.joined(separator: " and ")) cannot be read by this version and are not used.")
        }
        return said.isEmpty ? nil : said.joined(separator: " ")
    }

    /// The status line of an open, naming the file as the other rooms' lines do ("Opened <name> — …", Electron-Microscopy-Studio#1026):
    /// "Opened map.emd — 215 × 926 px, 4096 channels", and for a one-pixel file "Opened EDS_SEM_TM002.hspy — 1024 channels" (its grid
    /// says nothing).
    package nonisolated static func openedLine(fileName: String, width: Int, height: Int, channels: Int) -> String {
        let opened = fileName.isEmpty ? "Opened" : "Opened \(fileName)"
        let grid = width * height == 1 ? "" : "\(width) × \(height) px, "
        return "\(opened) — \(grid)\(channels) channels"
    }

    public func close() {
        if source != nil { onWillReplace?() }
        cancelWork()
        source = nil
        scanRange = nil
        picks = []; dismissed = []; region = .wholeMap; pins = []; lines = []; selectedLineID = nil; pinSpectra = [:]; pinRows = []; pinFits = nil; colorsIssued = 0; linesIssued = 0; pinDataTask?.cancel()
        quantifyActive = false; fit = nil; fitFailure = nil; isFitting = false; isChecking = false; intensitiesOnly = nil
        tiles = []; windowRows = []; markers = []; lineBands = []; autoID = .idle; isAutoIDDue = false
        unreadWork = nil; unreadMethod = nil; workLeftOut = nil
        clearQuantMaps(); lastWindows = nil
        plot = EDXPlot(energyStart: 0, energyStep: 0.01, data: [])
        totalCounts = 0; regionPixels = 0; spectrumCounts = []; summedRegion = nil
        openTask?.cancel(); openTask = nil; isOpening = false
        // The closed file's maps and spectra go with it (EMSuiteUI#125: the cache, nx · ny · 8 B a map, stayed for the window's life).
        cache = EDXComputeCache()
    }

    private func cancelWork() {
        generation += 1; autoIDRun += 1; mapsRun += 1
        refreshTask?.cancel(); checkTask?.cancel(); autoIDTask?.cancel(); mapsTask?.cancel(); bindTask?.cancel()
        refreshTask = nil; checkTask = nil; autoIDTask = nil; mapsTask = nil; bindTask = nil
        isRefreshing = false
        // The pins' sums and a drag's preview too (EMSuiteUI#125): a run in flight lands only under its own number, so a previous file's pins
        // never land on the new one or on a closed room, and the preview loop stops at its next shape.
        pinDataTask?.cancel(); pinDataTask = nil; pinDataRun += 1
        previewTask?.cancel(); previewTask = nil; pendingPreview = nil; previewDone = true
    }

    /// Stop: ends whatever is running and leaves the room usable. The kit stops a fit or the proposer at its next check; a composition
    /// pass (`concurrentPerform`) runs to its end but its result is dropped. What was being computed is not shown half done: a fit
    /// that was running or checking is cleared with the reason, and the next change or the Quantify verb runs it again.
    public func stop() {
        guard isBusy else { return }
        let wasOpening = isOpening
        openTask?.cancel(); openTask = nil; isOpening = false
        let fitWasRunning = isFitting || isChecking
        cancelWork()
        isFitting = false; isChecking = false
        if autoID == .running { autoID = .idle }
        isAutoIDDue = false
        if mapsState == .running { mapsState = .idle }
        if mapMode != .net, mapsState != .done { isMapsPassQuick = false }   // also a pass that waited for the fit
        if fitWasRunning { fit = nil; fitFailure = "Stopped."; isFitQuick = false }
        // The kept regions' sums and fits ended with the rest: what is still shown gets them, or a region would say "…" for good.
        if hasImage, !pins.isEmpty { refreshPinData() }
        onEvent?(wasOpening ? "Stopped opening." : "Stopped.")
    }

    // MARK: Elements

    /// The periodic table's click: an unlisted element is picked (Quantify), a listed one is taken out by hand.
    public func toggle(_ symbol: String) {
        guard hasImage else { return }
        if picks.contains(where: { $0.symbol == symbol }) { remove(symbol) } else { add(symbol, role: .quantify, manual: true) }
    }

    /// Auto ID's near misses not picked yet, strongest first (EMSuiteUI#143): offered as one-click Adds, never added by Auto ID itself.
    public var alsoPossible: [EDXCompute.Suggestion] {
        (autoID.outcome?.possible ?? []).filter { s in !picks.contains { $0.symbol == s.symbol } }
    }

    /// Adds one of `alsoPossible` as a pick by hand, in the role Auto ID gives it: Quantify, or Fit only for an element found by an L or M line
    /// with no Kα for the computed k (Au Lα: its lines are fitted and at% stays the others').
    public func addPossible(_ symbol: String) {
        guard hasImage, let suggestion = alsoPossible.first(where: { $0.symbol == symbol }) else { return }
        add(symbol, role: suggestion.role, manual: true)
    }

    public func setRole(_ role: EDXRole, of symbol: String) {
        guard let i = picks.firstIndex(where: { $0.symbol == symbol }), picks[i].role != role else { return }
        picks[i].role = role
        picks[i].manual = true
        refresh()
    }

    /// The line family the maps and the fit's windows use for a picked element (the right-click menu's "K lines"); the lines checked before are cleared, they belonged to another family.
    package func setFamily(_ family: XRayFamily, of symbol: String) {
        guard let i = picks.firstIndex(where: { $0.symbol == symbol }), picks[i].family != family else { return }
        picks[i].family = family
        picks[i].lines = []
        picks[i].manual = true
        refresh()
    }

    /// Checks or unchecks one line of a picked element (what the maps sum and the spectrum marks).
    package func toggleLine(_ id: String, of symbol: String) {
        guard let i = picks.firstIndex(where: { $0.symbol == symbol }) else { return }
        if let at = picks[i].lines.firstIndex(of: id) { picks[i].lines.remove(at: at) } else { picks[i].lines.append(id) }
        picks[i].manual = true
        refresh()
    }

    /// Back to the element's default lines.
    package func resetLines(of symbol: String) {
        guard let i = picks.firstIndex(where: { $0.symbol == symbol }), picks[i].family != nil || !picks[i].lines.isEmpty else { return }
        picks[i].family = nil
        picks[i].lines = []
        refresh()
    }

    private func add(_ symbol: String, role: EDXRole, manual: Bool) {
        guard EDXElements.unavailableReason(symbol: symbol) == nil, !picks.contains(where: { $0.symbol == symbol }) else { return }
        picks.append(EDXPick(symbol: symbol, role: role, manual: manual))
        picks.sort { (EDXElements.z(of: $0.symbol) ?? 0) < (EDXElements.z(of: $1.symbol) ?? 0) }
        if manual { dismissed.remove(symbol) }
        refresh()
    }

    private func remove(_ symbol: String) {
        picks.removeAll { $0.symbol == symbol }
        dismissed.insert(symbol)
        refresh()
    }

    // MARK: Region

    public func selectWholeMap() {
        guard region != .wholeMap || needsSum else { return }
        region = .wholeMap
        regionChanged()
    }

    /// A rectangle drawn on a map, in pixels of the spectrum image's grid; one that holds no pixel changes nothing.
    public func selectRectangle(_ rect: PixelRect) {
        if let clipped = clipped(rect) { select(.rectangle(clipped)) }
    }

    /// The ellipse inscribed in a rectangle drawn on a map.
    package func selectEllipse(_ rect: PixelRect) {
        if let clipped = clipped(rect) { select(.ellipse(clipped)) }
    }

    /// A closed polygon of at least three vertices (pixel coordinates); one that holds no pixel centre changes nothing.
    package func selectPolygon(_ vertices: [PixelPoint]) {
        guard let source, vertices.count >= 3 else { return }
        let r = EDXRegion.polygon(vertices)
        guard r.pixelCount(nx: source.nx, ny: source.ny) > 0 else { return }
        select(r)
    }

    /// A region shape still under the pointer: the spectrum follows it while the drag runs; the selected region, the windows, the results, the
    /// fit and Auto ID wait for the release (the drawing layer's commit). nil: the drag ended; if no region was committed with it, the selected
    /// region's spectrum is put back. Coalesced: one sum at a time, and a shape that arrives meanwhile replaces the waiting one (the latest wins),
    /// so a fast drag costs one sum per finished sum, never a queue. A commit (any refresh) supersedes every preview still in flight.
    @discardableResult
    public func previewRegion(_ preview: EDXRegion?) -> Task<Void, Never>? {
        guard let source else { return nil }
        let committed = generation
        guard let preview else {
            pendingPreview = nil
            // The release commits right after this call (same event): look once the event is over, then restore only if nothing was committed.
            let task = Task { @MainActor [weak self] in
                await self?.previewTask?.value
                guard let self, self.generation == committed, self.isPreviewing, let axis = self.source?.energyAxis else { return }
                self.isPreviewing = false
                self.plot = EDXPlot(energyStart: axis.offset, energyStep: axis.scale, data: self.spectrumCounts.map { Double($0) })
            }
            return task
        }
        guard preview.pixelCount(nx: source.nx, ny: source.ny) > 0 else { return previewTask }
        if let running = previewTask, !previewDone {
            pendingPreview = preview
            return running
        }
        previewDone = false
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            var next: EDXRegion? = preview
            while let shape = next, !Task.isCancelled {
                // Not through the compute cache: a drag passes through hundreds of shapes, and the cache keeps every region it is given.
                let spectrum = source.sum(mask: shape.mask(nx: source.nx, ny: source.ny))
                next = await self?.landPreview(spectrum, generation: committed)
            }
        }
        previewTask = task
        return task
    }

    /// Shows a preview's sum unless a commit came since; returns the shape that arrived meanwhile (nil ends the run).
    private func landPreview(_ spectrum: [UInt64], generation committed: Int) -> EDXRegion? {
        guard let source else { previewDone = true; return nil }
        if generation == committed {
            isPreviewing = true
            plot = EDXPlot(energyStart: source.energyAxis.offset, energyStep: source.energyAxis.scale, data: spectrum.map { Double($0) })
        }
        let next = generation == committed ? pendingPreview : nil
        pendingPreview = nil
        if next == nil { previewDone = true }
        return next
    }

    /// A region drawn on a map: it is selected and kept as the next numbered region, so drawing a second shape adds a region to compare with the first.
    public func drawRectangle(_ rect: PixelRect) { selectRectangle(rect); keepSelectedRegion() }
    package func drawEllipse(_ rect: PixelRect) { selectEllipse(rect); keepSelectedRegion() }
    package func drawPolygon(_ vertices: [PixelPoint]) { selectPolygon(vertices); keepSelectedRegion() }

    private func keepSelectedRegion() {
        guard region != .wholeMap else { return }
        let before = pins.count
        pinRegion()
        if pins.count != before { refreshPinData() }
    }

    /// Whether a shape drawn on a map would select pixels of the scan, as `selectRectangle`, `selectEllipse` and `selectPolygon` judge it: the agent
    /// door checks a whole call before it changes anything (EMSuiteUI#230).
    package func holdsPixels(_ shape: EDXRegion) -> Bool {
        guard let source else { return false }
        switch shape {
        case .rectangle(let r), .ellipse(let r): return clipped(r) != nil
        case .polygon(let v): return v.count >= 3 && shape.pixelCount(nx: source.nx, ny: source.ny) > 0
        default: return true
        }
    }

    /// Whether `drawLine` would keep a line between these ends: at least a pixel long once clamped to the scan.
    package func lineIsLongEnough(from a: PixelPoint, to b: PixelPoint) -> Bool {
        guard let source else { return false }
        func clamp(_ p: PixelPoint) -> PixelPoint { PixelPoint(x: min(max(p.x, 0), Double(source.nx)), y: min(max(p.y, 0), Double(source.ny))) }
        let (p, q) = (clamp(a), clamp(b))
        return ((q.x - p.x) * (q.x - p.x) + (q.y - p.y) * (q.y - p.y)).squareRoot() >= 1
    }

    private func clipped(_ rect: PixelRect) -> PixelRect? {
        guard let source, rect.width > 0, rect.height > 0 else { return nil }
        let c = PixelRect(x0: max(rect.x0, 0), y0: max(rect.y0, 0), x1: min(rect.x1, source.nx), y1: min(rect.y1, source.ny))
        return c.width > 0 && c.height > 0 ? c : nil
    }

    private func select(_ new: EDXRegion) {
        guard region != new || needsSum else { return }
        region = new
        regionChanged()
    }

    // MARK: Pins

    /// The pin whose region is the one selected, if any.
    public var selectedPin: EDXPin? { pins.first { $0.region == region } }

    /// Keeps the selected region under a name ("Region 1", "Region 2", …); a region already pinned is not pinned twice.
    @discardableResult
    public func pinRegion(named name: String? = nil) -> EDXPin? {
        guard hasImage, selectedPin == nil else { return selectedPin }
        var n = pins.count + 1
        while pins.contains(where: { $0.name == "Region \(n)" }) { n += 1 }
        let clean = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        colorsIssued += 1
        let pin = EDXPin(name: (clean?.isEmpty == false ? clean : nil) ?? (region == .wholeMap ? "Whole map" : "Region \(n)"), region: region, number: colorsIssued)
        pins.append(pin)
        refreshPinData()
        return pin
    }

    public func selectPin(_ id: EDXPin.ID) {
        guard let pin = pins.first(where: { $0.id == id }) else { return }
        select(pin.region)
    }

    public func renamePin(_ id: EDXPin.ID, to name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let i = pins.firstIndex(where: { $0.id == id }) else { return }
        pins[i].name = clean
        if let row = pinRows.firstIndex(where: { $0.pin.id == id }) { pinRows[row].pin.name = clean }
    }

    public func removePin(_ id: EDXPin.ID) { pins.removeAll { $0.id == id }; refreshPinData() }

    public func setPinVisible(_ id: EDXPin.ID, _ visible: Bool) {
        guard let i = pins.firstIndex(where: { $0.id == id }), pins[i].isVisible != visible else { return }
        pins[i].isVisible = visible
        refreshPinData()
    }

    /// A kept region edited on the map (moved, or resized by a handle): it takes the new shape, clipped to the scan. A shape that holds no pixel, or one that
    /// is another region's, changes nothing. The selected region's spectrum and fit follow it.
    public func setPinRegion(_ id: EDXPin.ID, _ new: EDXRegion) {
        guard let source, let i = pins.firstIndex(where: { $0.id == id }) else { return }
        let clippedNew: EDXRegion
        switch new {
        case .wholeMap: return
        case .rectangle(let r): guard let c = clipped(r) else { return }; clippedNew = .rectangle(c)
        case .ellipse(let r): guard let c = clipped(r) else { return }; clippedNew = .ellipse(c)
        case .polygon(let v): guard v.count >= 3, new.pixelCount(nx: source.nx, ny: source.ny) > 0 else { return }; clippedNew = new
        case .pool: return   // a pool is not edited on the map
        }
        guard clippedNew != pins[i].region, !pins.contains(where: { $0.id != id && $0.region == clippedNew }) else { return }
        let wasSelected = pins[i].region == region
        pins[i].region = clippedNew
        if wasSelected { select(clippedNew) }
        refreshPinData()
    }

    /// A kept line edited on the map: its ends move; one shorter than a pixel changes nothing.
    public func setLineEnds(_ id: EDXLine.ID, from a: PixelPoint, to b: PixelPoint) {
        guard let source, let i = lines.firstIndex(where: { $0.id == id }) else { return }
        func clamp(_ p: PixelPoint) -> PixelPoint { PixelPoint(x: min(max(p.x, 0), Double(source.nx)), y: min(max(p.y, 0), Double(source.ny))) }
        var edited = lines[i]
        edited.from = clamp(a); edited.to = clamp(b)
        if edited.length >= 1 { lines[i] = edited }
    }

    public func setPinColor(_ id: EDXPin.ID, _ color: EDXPinColor) {
        guard let i = pins.firstIndex(where: { $0.id == id }) else { return }
        pins[i].color = color
        if let row = pinRows.firstIndex(where: { $0.pin.id == id }) { pinRows[row].pin.color = color }
    }

    // MARK: Lines

    /// A line drawn on a map, in pixels of the scan grid (as `PixelPoint`: continuous, pixel i covering [i, i+1)); one shorter than a pixel is not kept.
    @discardableResult
    public func drawLine(from a: PixelPoint, to b: PixelPoint) -> EDXLine? {
        guard let source else { return nil }
        func clamp(_ p: PixelPoint) -> PixelPoint { PixelPoint(x: min(max(p.x, 0), Double(source.nx)), y: min(max(p.y, 0), Double(source.ny))) }
        linesIssued += 1; colorsIssued += 1
        let line = EDXLine(name: "Line \(linesIssued)", number: colorsIssued, from: clamp(a), to: clamp(b))
        guard line.length >= 1 else { linesIssued -= 1; colorsIssued -= 1; return nil }
        lines.append(line)
        selectedLineID = line.id
        return line
    }

    public func selectLine(_ id: EDXLine.ID?) {
        guard let id else { selectedLineID = nil; return }
        if lines.contains(where: { $0.id == id }) { selectedLineID = id }
    }

    public func removeLine(_ id: EDXLine.ID) {
        lines.removeAll { $0.id == id }
        if selectedLineID == id { selectedLineID = lines.last?.id }
    }

    public func renameLine(_ id: EDXLine.ID, to name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let i = lines.firstIndex(where: { $0.id == id }) else { return }
        lines[i].name = clean
    }

    public func setLineVisible(_ id: EDXLine.ID, _ visible: Bool) { if let i = lines.firstIndex(where: { $0.id == id }) { lines[i].isVisible = visible } }
    public func setLineColor(_ id: EDXLine.ID, _ color: EDXPinColor) { if let i = lines.firstIndex(where: { $0.id == id }) { lines[i].color = color } }

    /// The selected line's profile on each shown map: (element, positions in scan pixels, samples).
    public func profiles(width: Int = 1) -> [(symbol: String, positions: [Double], samples: [Double])] {
        guard let id = selectedLineID, let line = lines.first(where: { $0.id == id }) else { return [] }
        return shownTiles.map { tile in
            let p = EDXLineProfiles.profile(values: tile.values, width: tile.width, height: tile.height, along: line, linewidth: width)
            return (tile.symbol, p.positions, p.samples)
        }
    }

    // MARK: Pin data

    /// The spectrum of one scan pixel, for the pointer's temporary layer; nil off the grid or with no image. One pixel is cheap: it does not touch the cache.
    public func pixelSpectrum(x: Int, y: Int) -> [Double]? {
        guard let source else { return nil }
        return Self.pixelSpectrum(of: source, x: x, y: y)
    }

    /// The same for `source`, from any thread: the room's hover sums it off the main actor (EMSuiteUI#125).
    public nonisolated static func pixelSpectrum(of source: any SpectrumImageSource, x: Int, y: Int) -> [Double]? {
        guard x >= 0, y >= 0, x < source.nx, y < source.ny else { return nil }
        return EDXCompute.spectrum(source: source, region: .rectangle(PixelRect(x0: x, y0: y, x1: x + 1, y1: y + 1)), cache: EDXComputeCache()).map { Double($0) }
    }

    /// The visible pins' spectra and every pin's table row, summed off the main actor and landed once; a newer request drops an older one. Once
    /// Quantify has run each region is then fitted as the selected one is, one after the other, so a region has the same numbers in the table
    /// and in the results.
    package func refreshPinData() {
        pinDataTask?.cancel()
        pinDataRun += 1
        guard let source, !pins.isEmpty else { pinSpectra = [:]; pinRows = []; return }
        let run = pinDataRun, pins = pins, cache = cache, symbols = quantifiedSymbols, beam = beamEnergy
        let setup = try? EDXQuantMaps.setup(method: method, mapMethod: mapMethod, dose: dose, symbols: symbols)
        let request = quantifyActive && canQuantify && fitFailure == nil ? fitRequest : nil, reason = intensitiesOnly
        if pinFits?.method != request.map(Self.fitted) || pinFits?.intensitiesOnly != reason { pinFits = request.map { (Self.fitted($0), symbols, reason, [:]) } }
        // The results' own region is fitted already.
        if !isRefreshing, !isFitting, let fit, let summedRegion { pinFits?.byRegion[summedRegion.cacheKey] = EDXPins.Fitted(fit, elements: symbols) }
        let known = pinFits?.byRegion ?? [:]
        pinDataTask = Task.detached(priority: .userInitiated) { [weak self] in
            var spectra: [EDXPin.ID: [Double]] = [:]
            for pin in pins where pin.isVisible {
                spectra[pin.id] = EDXCompute.spectrum(source: source, region: pin.region, cache: cache).map { Double($0) }
            }
            var rows = EDXPins.rows(pins: pins, source: source, symbols: symbols, setup: setup, cache: cache, beamEnergyKeV: beam)
            for i in rows.indices { rows[i].fitted = known[rows[i].pin.region.cacheKey] }
            if Task.isCancelled { return }
            await self?.landPinData(spectra: spectra, rows: rows, run: run)
            guard let request else { return }
            for row in rows where row.fitted == nil {
                let region = row.pin.region, spectrum = EDXCompute.spectrum(source: source, region: region, cache: cache)
                let none = EDXPins.Fitted(net: symbols.map { _ in nil }, atomicPercent: symbols.map { _ in nil })
                let fitted: EDXPins.Fitted
                do {
                    let q = try EDXCompute.quantify(spectrum: spectrum, region: region, source: source, method: request, cache: cache)
                    fitted = EDXPins.Fitted(Self.shown(q.fit, intensitiesOnly: reason), elements: symbols)
                } catch is SpectroCancelled { return } catch { fitted = none }   // the results say why once the region is chosen
                if Task.isCancelled { return }
                await self?.landPinFit(fitted, of: row.pin.id, region: region, run: run)
            }
        }
    }

    private func landPinData(spectra: [EDXPin.ID: [Double]], rows: [EDXPins.Row], run: Int) {
        guard run == pinDataRun else { return }
        pinSpectra = spectra
        // A name or a colour changed while the sums ran.
        pinRows = rows.map { row in
            var row = row
            if let pin = pins.first(where: { $0.id == row.pin.id }) { row.pin = pin }
            return row
        }
    }

    private func landPinFit(_ fitted: EDXPins.Fitted, of id: EDXPin.ID, region: EDXRegion, run: Int) {
        guard run == pinDataRun else { return }
        pinFits?.byRegion[region.cacheKey] = fitted
        if let i = pinRows.firstIndex(where: { $0.pin.id == id }) { pinRows[i].fitted = fitted }
    }

    /// The kept regions' fits when all are there and are of the elements and the method on screen, else nil.
    private var pinFitsNow: [String: EDXPins.Fitted]? {
        guard fit != nil, let pinFits, pinFits.symbols == quantifiedSymbols, pinFits.method == Self.fitted(fitRequest),
              pins.allSatisfy({ pinFits.byRegion[$0.region.cacheKey] != nil }) else { return nil }
        return pinFits.byRegion
    }

    /// What of a request decides its numbers: an element taken out by hand is no part of the fit, only of what Auto ID may propose.
    private nonisolated static func fitted(_ request: QuantificationMethod) -> QuantificationMethod {
        var m = request
        m.elements.removeAll { $0.role == .off }
        return m
    }

    /// The method with the elements as a fit takes them.
    private var fitRequest: QuantificationMethod {
        var m = method
        m.elements = picks.map { QuantificationMethod.ElementState(symbol: $0.symbol, role: $0.role == .quantify ? .quantify : .fitOnly, isManual: $0.manual) }
            + dismissed.sorted().map { QuantificationMethod.ElementState(symbol: $0, role: .off, isManual: true) }
        return m
    }

    /// The pins CSV: each pin's pixels, counts, net counts and (with complete factors) composition, summed off the main actor. After Quantify
    /// also the numbers of each region's own fit, as the room shows them; fits still running are waited for.
    public func pinsCSV() async -> String? {
        // A change made meanwhile starts them again: the export is of the room once it has come to rest. The bound is for a hand that never does.
        for _ in 0 ..< 100 {
            await refreshTask?.value
            await pinDataTask?.value
            if !isRefreshing, !isFitting, pinFitsNow != nil || fit == nil { break }
        }
        guard let source, !pins.isEmpty else { return nil }
        let fits = pinFitsNow ?? [:]
        let pins = pins, cache = cache, name = fileName, title = host.regionsTitle, beam = beamEnergy
        let symbols = quantifiedSymbols
        let setup = try? EDXQuantMaps.setup(method: method, mapMethod: mapMethod, dose: dose, symbols: symbols)
        return await Task.detached(priority: .userInitiated) {
            var rows = EDXPins.rows(pins: pins, source: source, symbols: symbols, setup: setup, cache: cache, beamEnergyKeV: beam)
            for i in rows.indices { rows[i].fitted = fits[rows[i].pin.region.cacheKey] }
            return EDXPins.csv(rows: rows, fileName: name, title: title)
        }.value
    }

    private func regionChanged() {
        var restart = false
        if case .running = autoID { restart = true }
        autoIDTask?.cancel(); autoIDRun += 1; autoID = .idle
        let run = autoIDRun
        let pass = refresh()
        if restart { Task { [weak self] in await pass?.value; if self?.autoIDRun == run { self?.runAutoID() } } }
    }

    // MARK: Method

    /// Writes a Quantification control into the method; after the verb has run the fit follows. A new `background` brings the estimator that belongs
    /// to it, unless `edit` sets another; the one that is there already changes nothing here. Picked, it is the person's own and goes on to the next
    /// file, also where the file's work named the same: the background, not the estimator and the order that came with that file.
    public func changeMethod(background: QuantificationMethod.Background? = nil, _ edit: (inout QuantificationMethod) -> Void = { _ in }) {
        let before = method
        var m = method
        let isFromFile = backgroundOrigin == .file
        if let background, background != before.background {
            m.polynomialOrder = roomBackground.polynomialOrder       // not one that came with a file
            m.choose(background)
        }
        edit(&m)
        if background != nil || m.background != before.background { backgroundOrigin = .picked }
        // The estimator or the order alone, changed on what came with the file, are that file's.
        if backgroundOrigin != .file {
            if m.background != before.background {
                roomBackground = m.backgroundChoice
            } else {
                // Only what was changed here goes on: the rest may be the file's.
                if isFromFile, roomBackground.background != m.background {
                    roomBackground.background = m.background
                    roomBackground.estimator = m.background.estimator
                }
                if m.estimator != before.estimator { roomBackground.estimator = m.estimator }
                if m.polynomialOrder != before.polynomialOrder { roomBackground.polynomialOrder = m.polynomialOrder }
            }
        }
        guard m != before else { return }
        let beamBefore = beamEnergy
        method = m
        unreadMethod = nil
        if case .failed(EDXCompute.autoIDNeedsBeamNote) = autoID, beamEnergy != nil { autoID = .idle }
        // The beam energy says which lines are excited: the windows, maps and region rows follow it at once, not only after the verb.
        if quantifyActive || beamEnergy != beamBefore { refresh() } else if mapMode != .net { startMaps() }
    }

    /// Which composition the maps draw. wt% and at% need the typed k; until they have it the status strip says what to type.
    public func setMapMode(_ mode: EDXMapMode) {
        guard mode != mapMode else { return }
        mapMode = mode
        if mode == .net {
            mapsTask?.cancel(); mapsRun += 1
            if mapsState == .running { mapsState = .idle }
        } else if quantTiles[mode] == nil || mapsState != .done {
            startMaps()
        }
    }

    // MARK: Auto ID

    /// Auto ID: the element proposer on the region's spectrum (0.4 to 20 s by channel count), detached, its picks applied.
    /// It needs the beam energy, so a file without one says so.
    @discardableResult
    /// `explicit`: the Auto ID button. An explicit run is a request for the whole proposal, so it forgets the elements the person took out
    /// (a deselect-all then Auto ID must find everything again; drive 6, 2026-10-22); the automatic runs (open, a region change) keep them.
    public func runAutoID(explicit: Bool = false) -> Task<Void, Never>? { startAutoID(explicit: explicit, on: region, named: keptName) }

    private func startAutoID(explicit: Bool = false, on region: EDXRegion, named regionName: String) -> Task<Void, Never>? {
        guard let source else { return nil }
        if case .running = autoID { return nil }
        if explicit { dismissed = [] }
        guard let beam = beamEnergy, beam > 0 else {
            autoID = .failed(EDXCompute.autoIDNeedsBeamNote)
            isAutoIDDue = false
            if explicit { onEvent?(Self.autoIDStatusLine(added: [], region: regionName, failure: EDXCompute.autoIDNeedsBeamNote)) }
            return nil
        }
        autoID = .running
        isAutoIDDue = true
        // Where the room gives line intensities only (an SEM spectrum), no element needs a k: one found by its L or M line has its row too (#407).
        let cache = cache, listed = picks.map(\.symbol), computedK = method.kFactorSource == .computed && intensitiesOnly == nil, fitToKeV = method.fitToKeV
        let phasePools = EDXCompute.autoIDPools(pools, region: region)
        autoIDRun += 1
        let run = autoIDRun
        announcedAutoIDRun = explicit ? run : nil
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            let spectrum = EDXCompute.spectrum(source: source, region: region, cache: cache)
            var outcome: EDXCompute.AutoIDOutcome?
            var failure: String?
            do {
                var found = try EDXCompute.autoID(spectrum: spectrum, axis: source.energyAxis, beam: beam, listed: listed,
                                                  computedK: computedK, regionName: regionName, metadata: source.metadata, fitToKeV: fitToKeV)
                // Each phase of the scan is searched on its own spectrum too: a small phase's element can be lost in the whole map's sum.
                // A phase whose spectrum cannot be fitted adds nothing; the whole map's result stands.
                for pool in phasePools {
                    if Task.isCancelled { return }
                    let known = listed + found.suggestions.map(\.symbol).filter { !listed.contains($0) }
                    let pooled = EDXCompute.spectrum(source: source, region: .pool(pool), cache: cache)
                    do {
                        found = found.adding(try EDXCompute.autoID(spectrum: pooled, axis: source.energyAxis, beam: beam, listed: known,
                                                                   computedK: computedK, regionName: pool.name, metadata: source.metadata,
                                                                   fitToKeV: fitToKeV))
                    } catch ProposerError.cancelled {
                        return
                    } catch {
                        continue
                    }
                }
                outcome = found
            } catch ProposerError.cancelled {
                return
            } catch {
                failure = "Auto ID could not fit this spectrum: \((error as? LocalizedError)?.errorDescription ?? "\(error)")"
            }
            if Task.isCancelled { return }
            let finalOutcome = outcome, finalFailure = failure
            await self?.landAutoID(finalOutcome, failure: finalFailure, run: run)
        }
        autoIDTask = task
        return task
    }

    /// The run the Auto ID button started: only that one writes a status line. The automatic runs (open, a region change)
    /// stay silent, so "Opened" and the region's own line are not written over.
    @ObservationIgnored private var announcedAutoIDRun: Int?

    /// The line the button's run leaves: what it added and where it looked, or why it could not run. The button gave no
    /// sign in the status line that it had finished.
    public nonisolated static func autoIDStatusLine(added: [String], region: String, failure: String?) -> String {
        if let failure { return failure.hasPrefix("Auto ID") ? failure : "Auto ID: " + failure }
        return "Auto ID \u{2713}  " + (added.isEmpty ? "no new element" : "added " + added.joined(separator: ", ")) + " \u{00B7} " + region
    }

    private func landAutoID(_ outcome: EDXCompute.AutoIDOutcome?, failure: String?, run: Int) {
        guard run == autoIDRun, case .running = autoID else { return }
        isAutoIDDue = false
        let announce = run == announcedAutoIDRun
        // The mark of an SEM spectrum can come while Auto ID runs (`setIntensitiesOnly`).
        guard let outcome = intensitiesOnly == nil ? outcome : outcome?.withoutK else {
            autoID = .failed(failure ?? "Auto ID failed.")
            if announce { onEvent?(Self.autoIDStatusLine(added: [], region: keptName, failure: failure ?? "Auto ID failed.")) }
            return
        }
        var decided = outcome
        decided.suggestions = outcome.suggestions.filter { s in !dismissed.contains(s.symbol) && !picks.contains(where: { $0.symbol == s.symbol }) }
        autoID = .done(decided)
        if announce { onEvent?(Self.autoIDStatusLine(added: decided.suggestions.map(\.symbol), region: outcome.region, failure: nil)) }
        var applied = false
        for s in outcome.suggestions where !dismissed.contains(s.symbol) && !picks.contains(where: { $0.symbol == s.symbol }) {
            picks.append(EDXPick(symbol: s.symbol, role: s.role, manual: false))
            applied = true
        }
        if applied {
            picks.sort { (EDXElements.z(of: $0.symbol) ?? 0) < (EDXElements.z(of: $1.symbol) ?? 0) }
            refresh()
        }
    }

    // MARK: Quantify

    /// The Quantify verb: fits the region's pooled spectrum with the method and, from now on, keeps it live. The method takes
    /// the run's own (a computed k's source string filled in), so an export names it.
    @discardableResult
    public func quantify() -> Task<Void, Never>? {
        guard canQuantify else { return nil }
        quantifyActive = true
        unreadMethod = nil
        return refresh()
    }

    // MARK: Compute

    /// Recomputes everything the current choices show. Cheap when nothing it needs is new: the region's spectrum, each
    /// window's map and the axis refinement are cached by their content.
    @discardableResult
    private func refresh() -> Task<Void, Never>? {
        guard let source else { return nil }
        refreshTask?.cancel(); checkTask?.cancel()
        generation += 1
        isRefreshing = true
        let gen = generation
        let region = region, picks = picks, cache = cache, beam = beamEnergy
        var request: QuantificationMethod?
        if quantifyActive && canQuantify {
            request = fitRequest
            isFitting = true
            isChecking = false
        } else if quantifyActive {
            fit = nil; fitFailure = nil; isFitting = false; isChecking = false
        }
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            let interval = EDSSignposts.begin("edx.refresh")
            let spectrum = EDXCompute.spectrum(source: source, region: region, cache: cache)
            if Task.isCancelled { return }
            let windows = EDXCompute.windows(source: source, spectrum: spectrum, picks: picks, cache: cache, beamEnergyKeV: beam)
            if Task.isCancelled { return }
            var quantified: EDXCompute.Quantified?
            var failure: String?
            if let method = request {
                do { quantified = try EDXCompute.quantify(spectrum: spectrum, region: region, source: source, method: method, cache: cache) }
                catch is SpectroCancelled { return }
                catch { failure = (error as? LocalizedError)?.errorDescription ?? "\(error)" }
            }
            EDSSignposts.end(interval)
            if Task.isCancelled { return }
            await self?.land(spectrum: spectrum, windows: windows, quantified: quantified, failure: failure, picks: picks,
                             region: region, generation: gen)
        }
        refreshTask = task
        return task
    }

    private func land(spectrum: [UInt64], windows: EDXCompute.Windows, quantified: EDXCompute.Quantified?, failure: String?,
                      picks usedPicks: [EDXPick], region usedRegion: EDXRegion, generation gen: Int) {
        guard gen == generation, let source else { return }
        isRefreshing = false
        isPreviewing = false
        let axis = source.energyAxis
        spectrumCounts = spectrum
        summedRegion = usedRegion
        totalCounts = spectrum.reduce(UInt64(0), &+)
        regionPixels = usedRegion.pixelCount(nx: source.nx, ny: source.ny)
        plot = EDXPlot(energyStart: axis.offset, energyStep: axis.scale, data: spectrum.map { Double($0) })

        // The rows and tiles of the quantified elements; a fit-only element shapes the windows, not the table.
        var rows: [EDXWindowRow] = []
        var newTiles: [EDXMapTile] = []
        var done = Set<String>()
        for w in windows.windows where done.insert(w.element).inserted {
            let group = windows.windows.indices.filter { windows.windows[$0].element == w.element }
            let i = group.first { windows.counts[$0] != nil } ?? group[0]
            if let c = windows.counts[i] {
                rows.append(EDXWindowRow(symbol: w.element, line: ElementWindows.label(ofLineID: c.id), net: c.net, sigma: c.sigma,
                                         note: ElementWindows.conflictNote(w.conflicts), failure: c.notAMeasurementText))
            } else {
                rows.append(EDXWindowRow(symbol: w.element, line: w.element, net: 0, sigma: 0, note: nil, failure: w.failure))
            }
            if usedPicks.first(where: { $0.symbol == w.element })?.role == .quantify, let map = EDXCompute.elementMap(w.element, in: windows) {
                tileVersion += 1
                newTiles.append(EDXMapTile(symbol: w.element, width: source.nx, height: source.ny, values: map, version: tileVersion,
                                           line: ElementWindows.label(ofLineID: windows.windows[i].id),
                                           note: group.compactMap { windows.counts[$0]?.notAMeasurementText }.first))
            }
        }
        windowRows = rows
        tiles = newTiles
        markers = Self.markers(windows.windows, picks: usedPicks)
        lineBands = EDXLineBand.bands(windows.windows, axis: source.energyAxis)
        lastWindows = windows

        if quantifyActive {
            isFitting = false
            fitFailure = failure
            if let q = quantified {
                fit = Self.shown(UnlistedLineChecker.holding(q.fit), intensitiesOnly: intensitiesOnly)
                method = q.fit.method   // the run's own: a computed k's source string and date filled in
                method.elements = []    // the picks are the elements; the method carries them only while a fit runs
                plot = Self.plot(spectrum: spectrum, fit: fit!)
                startCheck(q, region: usedRegion, generation: gen)
            } else {
                fit = nil
                isFitQuick = false
            }
        }
        // The composition maps read the windows and, for a computed k, the fit: asked once both have landed.
        if mapMode != .net { startMaps() } else { clearQuantMaps() }
        if !pins.isEmpty { refreshPinData() }
    }

    private func startCheck(_ q: EDXCompute.Quantified, region used: EDXRegion, generation gen: Int) {
        isChecking = true
        let cache = cache
        checkTask?.cancel()
        checkTask = Task.detached(priority: .utility) { [weak self] in
            let start = ContinuousClock.now
            let shown: (fit: PooledQuantification, coldTime: Duration)
            do { shown = try EDXCompute.checked(q, region: used, cache: cache) }
            catch ProposerError.cancelled { return }   // superseded by a newer fit: a silent discard
            catch is SpectroCancelled { return }
            catch {
                let why = (error as? LocalizedError)?.errorDescription ?? "\(error)"
                let failed = UnlistedLineChecker.withholding(q.fit, .failed(why))
                await self?.landCheck(failed, coldTime: q.coldTime + (.now - start), generation: gen)
                return
            }
            if Task.isCancelled { return }
            await self?.landCheck(shown.fit, coldTime: shown.coldTime, generation: gen)
        }
    }

    /// A finished check lands only on the fit it was run for: any newer refresh has bumped `generation`.
    private func landCheck(_ shown: PooledQuantification, coldTime: Duration, generation gen: Int) {
        guard gen == generation else { return }
        isChecking = false
        isFitQuick = coldTime <= quickLimit
        fit = Self.shown(shown, intensitiesOnly: intensitiesOnly)
        plot = Self.plot(spectrum: spectrumCounts, fit: shown)
    }

    /// Gives the room's at% only where the spectrum allows it (`intensitiesOnly`), or quantifies as before. Re-lands the fit shown at once.
    public func setIntensitiesOnly(_ reason: String?) {
        guard reason != intensitiesOnly else { return }
        intensitiesOnly = reason
        let picksBefore = picks
        giveEveryFoundElementItsRow()
        if quantifyActive || picks != picksBefore { refresh() } else if mapMode != .net { startMaps() }
    }

    /// Where the room gives line intensities only, there is no at% to keep an element out of: what Auto ID added as fit only gets its row, and what it offers is
    /// offered so (`Suggestion.withoutK`). The mark can come after Auto ID, or with work kept from an earlier opening. A role given by hand stays.
    private func giveEveryFoundElementItsRow() {
        guard intensitiesOnly != nil else { return }
        if case .done(let outcome) = autoID { autoID = .done(outcome.withoutK) }
        for i in picks.indices where picks[i].role == .fitOnly && !picks[i].manual { picks[i].role = .quantify }
    }

    /// The composition maps' refusal for an intensities-only spectrum image: no wt%, at% or mass thickness map, as no at% in the table.
    package nonisolated static func mapsRefusal(_ reason: String) -> String { "Composition maps not computed: " + reason }

    /// The fit as the table shows it: with `reason`, the intensities alone (every composition number dropped, the reason as the refusal).
    package nonisolated static func shown(_ q: PooledQuantification, intensitiesOnly reason: String?) -> PooledQuantification {
        guard let reason else { return q }
        var out = q
        out.abundanceRefusal = reason
        out.abundanceCaveat = nil
        for i in out.rows.indices {
            out.rows[i].atomicPercent = nil; out.rows[i].atomicSigma = nil
            out.rows[i].weightPercent = nil; out.rows[i].weightSigma = nil
            out.rows[i].kFreeRatio = nil; out.rows[i].kFreeSigma = nil
            out.rows[i].atomicTermsText = ""; out.rows[i].weightTermsText = ""
        }
        return out
    }

    private static func plot(spectrum: [UInt64], fit: PooledQuantification) -> EDXPlot {
        EDXPlot(energyStart: fit.usedAxis.offset, energyStep: fit.usedAxis.scale, data: spectrum.map { Double($0) },
                background: fit.plotBackground, model: fit.plotModel, fitChannels: fit.fit.channels)
    }

    /// The alpha line of the default family of every picked element, where it lies on the axis.
    private static func markers(_ windows: [LineWindow], picks: [EDXPick]) -> [EDXMarker] {
        var seen = Set<String>()
        return windows.compactMap { w in
            guard w.window != nil, let line = XRayLines.line(w.id), seen.insert(w.id).inserted else { return nil }
            let role = picks.first { $0.symbol == w.element }?.role
            return EDXMarker(symbol: w.element, label: ElementWindows.label(ofLineID: w.id), energy: line.energy, quantified: role == .quantify)
        }
    }

    /// Returns when the room is at rest: the image's start over, no pass in flight, the last fit checked, Auto ID answered. The start comes
    /// first, as it begins Auto ID only once the first pass has landed. A pass that lands can start the next (Auto ID's picks refresh the maps;
    /// a fit starts its check), so this loops until the generation stops moving; another image bound meanwhile moves it too.
    public func settled() async {
        for _ in 0..<20 {
            let seen = (generation, autoIDRun, mapsRun)
            await bindTask?.value
            await refreshTask?.value
            await checkTask?.value
            await autoIDTask?.value
            await mapsTask?.value
            await pinDataTask?.value
            if (generation, autoIDRun, mapsRun) == seen && !isFitting && !isChecking && autoID != .running && mapsState != .running { return }
        }
    }

    // MARK: Composition maps

    private func clearQuantMaps() {
        mapsTask?.cancel(); mapsTask = nil; mapsRun += 1
        quantTiles = [:]; quantMaps = nil; mapsState = .idle
    }

    /// The composition pass: `EDXQuantification.quantifyMaps` on the quantified elements' net maps with the typed k, over the whole scan
    /// whatever region is selected (the region only defines the results table and the fit). Detached; it lands only if no newer pass was asked meanwhile.
    @discardableResult
    private func startMaps() -> Task<Void, Never>? {
        mapsTask?.cancel(); mapsRun += 1
        guard mapMode != .net, let source, let windows = lastWindows else { return nil }
        mapsStart = .now
        if let why = intensitiesOnly {
            quantTiles = [:]; quantMaps = nil
            mapsState = .blocked(Self.mapsRefusal(why)); isMapsPassQuick = true
            return nil
        }
        let inputs = EDXQuantMaps.inputs(quantified: picks.filter { $0.role == .quantify }.map(\.symbol), windows: windows)
        let prepared: EDXQuantMaps.Prepared
        do {
            prepared = try EDXQuantMaps.prepare(method: method, mapMethod: mapMethod, dose: dose, symbols: inputs.symbols,
                                                lineEnergies: EDXQuantMaps.lineEnergies(windows), fit: fit, metadata: source.metadata)
            // Cliff-Lorimer gives a mass thickness only with the absorption correction (and a typed thickness).
            if mapMode == .massThickness, mapMethod == .cliffLorimer, prepared.setup.absorption == nil { throw EDXQuantMaps.Refusal.noMassThickness }
        } catch {
            quantTiles = [:]; quantMaps = nil
            mapsState = .blocked((error as? LocalizedError)?.errorDescription ?? "\(error)"); isMapsPassQuick = true
            return nil
        }
        mapsState = .running
        let setup = prepared.setup
        let run = mapsRun, dose = dose, nx = source.nx, ny = source.ny, filter = filteredMaps.lastFilter
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            var result: EDXQuantificationMaps?
            var failure: String?
            do { result = try EDXQuantMaps.run(maps: inputs.maps, nx: nx, ny: ny, setup: setup, region: .wholeMap) }
            catch { failure = (error as? LocalizedError)?.errorDescription ?? "\(error)" }
            // The pictures are part of the pass: the tiles stay busy until they are made, and nobody waits for them on the main actor.
            let drawn = EDXDrawnComposition(netCounts: inputs.maps, width: nx, height: ny, setup: setup)
            if result != nil { _ = drawn.maps(filter, cancelled: { Task.isCancelled }) }
            if Task.isCancelled { return }
            let done = result, why = failure
            await self?.landMaps(done, failure: why, prepared: prepared, dose: dose, run: run, drawn: drawn)
        }
        mapsTask = task
        return task
    }

    private func landMaps(_ result: EDXQuantificationMaps?, failure: String?, prepared: EDXQuantMaps.Prepared,
                          dose usedDose: EDXDoseInputs, run: Int, drawn: EDXDrawnComposition) {
        guard run == mapsRun, let source else { return }
        isMapsPassQuick = .now - mapsStart <= quickLimit
        guard let result else {
            quantTiles = [:]; quantMaps = nil
            mapsState = .failed(failure ?? "The composition maps failed.")
            return
        }
        var byMode: [EDXMapMode: [EDXMapTile]] = [:]
        func words(absorption: String) -> [String] {
            EDXQuantMaps.words(factorText: prepared.factorText, absorptionText: absorption,
                               dose: prepared.setup.beamCurrentNA == nil ? nil : usedDose)
        }
        let shared = words(absorption: prepared.absorptionText), gaps = EDXQuantMaps.gaps(result, masked: 0)
        for mode in [EDXMapMode.weight, .atomic] {
            byMode[mode] = result.elements.indices.compactMap { i in
                guard let values = EDXQuantMaps.values(result, element: i, mode: mode) else { return nil }
                tileVersion += 1
                let symbol = result.elements[i]
                let net = tiles.first { $0.symbol == symbol }
                return EDXMapTile(symbol: symbol, width: source.nx, height: source.ny, values: values, version: tileVersion,
                                  line: (net?.line ?? symbol) + " \u{00B7} " + mode.title, mode: mode, words: shared, gaps: gaps,
                                  drawing: EDXTileDrawing(composition: drawn, element: i, mode: mode))
            }
        }
        if let mass = result.massThickness {
            tileVersion += 1
            // One thickness and one density for all: the map is a number the person typed, not a measurement.
            let isTyped = prepared.setup.densityGPerCm3 != nil
            byMode[.massThickness] = [EDXMapTile(symbol: EDXMapMode.massThickness.title, width: source.nx, height: source.ny, values: mass,
                                                 version: tileVersion, line: "mass thickness", mode: .massThickness,
                                                 words: words(absorption: prepared.absorptionText + (isTyped ? ", so the same in every pixel" : "")), gaps: gaps,
                                                 drawing: EDXTileDrawing(composition: drawn, element: 0, mode: .massThickness))]
        }
        quantTiles = byMode
        quantMaps = result
        mapsState = .done
    }

    // MARK: Typed k and the dose methods

    /// Chooses how the maps are quantified. Zeta and cross section need their factors and the dose (the sheet); the pooled fit stays Cliff-Lorimer.
    package func setMapMethod(_ new: EDXMapMethod) {
        guard new != mapMethod else { return }
        mapMethod = new
        if mapMode != .net { startMaps() }
    }

    /// Commits the factors sheet for `draft.method` (zeta or cross section); an incomplete draft writes nothing.
    package func commitFactors(_ draft: EDXFactorsDraft, date: String) {
        guard draft.isComplete, draft.method != .cliffLorimer else { return }
        dose = draft.applying(to: dose, date: date)
        if mapMode != .net { startMaps() }
    }

    /// Chooses computed or typed k-factors; the fit and the maps follow. Typed keeps what was typed.
    package func setKFactorSource(_ source: QuantificationMethod.KFactorSource) {
        changeMethod { m in
            guard m.kFactorSource != source else { return }
            m.kFactorSource = source
            if source == .computed { m.typedK = []; m.kSource = ""; m.kDate = ""; m.kReference = nil }
        }
    }

    /// Commits the typed-k sheet: k with its σ per element, the source line and the date it was typed.
    package func commitTypedK(_ draft: EDXTypedKDraft, date: String) {
        guard draft.isComplete else { return }
        changeMethod { m in
            m.kFactorSource = .typed
            m.typedK = draft.entries
            m.kSource = draft.source.trimmingCharacters(in: .whitespacesAndNewlines)
            m.kDate = date
        }
    }

    /// The quantified elements the typed-k sheet lists.
    package var quantifiedSymbols: [String] { picks.filter { $0.role == .quantify }.map(\.symbol) }

    // MARK: Export

    /// The picked elements the fit's results have no row for, each with the reason (Electron-Microscopy-Studio#1466).
    public var notQuantified: [EDXNotQuantified] { notQuantified(locale: nil) }
    private func notQuantified(locale: Locale?) -> [EDXNotQuantified] {
        fit.map { EDXNotQuantified.elements(of: $0, fileBeamEnergy: fileBeamEnergy, needsK: intensitiesOnly == nil, locale: locale) } ?? []
    }
    /// The same as one line, for the CSV; nil when every picked element has a row.
    public var notQuantifiedLine: String? { EDXNotQuantified.line(notQuantified) }
    /// The line for the results panel, its numbers with the reader's decimal separator like every other number there.
    package func notQuantifiedLine(for locale: Locale) -> String? { EDXNotQuantified.line(notQuantified(locale: locale)) }
    /// Their names alone, where only one line has room (the Mac's results beside listed regions, or with three and more of them).
    package var notQuantifiedShortLine: String? { EDXNotQuantified.shortLine(notQuantified) }

    public var resultsCSV: String? {
        guard let fit else { return nil }
        let csv = EDXCompute.resultsCSV(fit, regionName: isRegionSummed ? keptName : resultsName, host: host)
        // Under the title line: why the file holds no at%, and which picked elements have no row.
        var notes: [String] = []
        if let why = intensitiesOnly { notes.append("line intensities only: " + why.replacingOccurrences(of: "\n", with: " ")) }
        if let notQuantifiedLine { notes.append(notQuantifiedLine) }
        guard !notes.isEmpty, let end = csv.firstIndex(of: "\n") else { return csv }
        return String(csv[...end]) + notes.map { "# " + $0 + "\n" }.joined() + String(csv[csv.index(after: end)...])
    }
    public var methodJSON: String? { fit.map { SpectroscopyExport.methodJSON($0.method) } }
    /// The region's spectrum as an `.msa` file (FormatoKit's writer); nil before there is a spectrum.
    public func spectrumMSA() throws -> Data? {
        guard let source, hasSpectrumOfRegion else { return nil }
        return try EDXExports.msa(counts: spectrumCounts, axis: source.energyAxis, title: "\(fileName) \(keptName)", beamEnergyKeV: beamEnergy, host: host)
    }
    public var spectrumCSV: String? {
        guard let source, hasSpectrumOfRegion else { return nil }
        return EDXCompute.spectrumCSV(counts: spectrumCounts, axis: source.energyAxis, fileName: fileName, regionName: keptName, host: host)
    }
}

// MARK: - Pools: regions the app supplies as masks (mac4DSTEM: the 4D scan's phases and groups)

extension EDXSession {
    /// The window's pool catalogue changed (a phase map or diffraction groups published or cleared): the Source row lists the new
    /// pools; a selected pool that changed or vanished falls back to the whole map, so no fit stands on a stale mask (H8).
    public func applyPools(_ new: [EDXPoolRegion]) {
        let searchedBefore = EDXCompute.autoIDPools(pools, region: region)
        pools = new
        // New phases: Auto ID looks at each phase's own spectrum (unless a person never let it run: a file without a beam energy).
        let searchedNow = EDXCompute.autoIDPools(new, region: region)
        if hasImage, !searchedNow.isEmpty, searchedNow != searchedBefore, beamEnergy != nil {
            autoIDTask?.cancel(); autoIDRun += 1; autoID = .idle
            runAutoID()
        }
        if case .pool(let p) = region, !new.contains(p) {
            select(.wholeMap)
            onEvent?("\(p.name) changed or is gone: the whole map is selected.")
        }
        pins.removeAll { pin in if case .pool(let p) = pin.region { return !new.contains(p) } else { return false } }
    }

    /// The Source row: a pool becomes the selected region (its spectrum, and the fit when Quantify has run, follow).
    public func selectPool(_ pool: EDXPoolRegion) {
        guard hasImage, pools.contains(pool) else { return }
        select(.pool(pool))
    }
}

/// The session's performance intervals, under the app's own subsystem.
nonisolated enum EDSSignposts {
    private static let log = OSLog(subsystem: Bundle.main.bundleIdentifier ?? "MacEMUI", category: "performance")
    struct Interval: Sendable { fileprivate let id: OSSignpostID; fileprivate let name: StaticString }
    static func begin(_ name: StaticString) -> Interval {
        let id = OSSignpostID(log: log)
        os_signpost(.begin, log: log, name: name, signpostID: id)
        return Interval(id: id, name: name)
    }
    static func end(_ interval: Interval) { os_signpost(.end, log: log, name: interval.name, signpostID: interval.id) }
}
