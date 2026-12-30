// The EDX room's compute, on SpectroKit: the region's spectrum, the line windows and net-count maps, Auto ID, the pooled
// Cliff-Lorimer quantification with its unlisted-line check, and the two exports. Nothing here is a number of macTEM's own:
// each call is the kit's (mac4DSTEM's SpectroscopyRoomController is the blueprint), and the room only chooses the inputs.
import Foundation
import SpectroCore
import SpectroEDX

// MARK: - What the room holds about an element and a region

/// An element the room fits: quantified (it gets an at%) or fitted only (its lines are modelled, it gets no at%).
public nonisolated enum EDXRole: String, Sendable, Equatable {
    case quantify
    case fitOnly
}

public nonisolated struct EDXPick: Equatable, Sendable {
    public var symbol: String
    public var role: EDXRole
    /// Picked by hand: Auto ID never removes it, and a hand-removed element is not added again.
    package var manual: Bool
    /// The line family the maps sum (nil: the element's default) and the lines the person checked (empty: the family's alpha line), as SpectroKit's `ElementWindows.Pick`.
    public var family: XRayFamily?
    public var lines: [String]
    public init(symbol: String, role: EDXRole, manual: Bool, family: XRayFamily? = nil, lines: [String] = []) {
        self.symbol = symbol; self.role = role; self.manual = manual; self.family = family; self.lines = lines
    }
}

/// The pixels the spectrum is summed over: the whole map or one shape drawn on a map, in pixels of the scan grid. The shapes are the
/// kit's `SpectrumRegionShape` (a pixel is in when its centre is); mac4DSTEM also takes pools from a 4D scan, macTEM has none.
public nonisolated enum EDXRegion: Equatable, Sendable {
    case wholeMap
    case rectangle(PixelRect)
    /// The ellipse inscribed in the rectangle.
    case ellipse(PixelRect)
    /// A closed polygon, vertices in pixel coordinates (the last joins the first).
    case polygon([PixelPoint])
    /// A region the app supplies as a mask (mac4DSTEM: a pool of the 4D scan, a phase, a diffraction group or what was not indexed) on the spectrum image's grid, through
    /// the registration the window states (`PoolCatalogue`). Not drawn; chosen in the inspector's Source row.
    case pool(EDXPoolRegion)

    public var name: String {
        switch self {
        case .wholeMap: "Whole map"
        case .pool(let p): p.name
        default: "Region"
        }
    }

    /// "whole", "rectangle", "ellipse", "polygon": the word the exports use.
    public var shapeName: String {
        switch self {
        case .wholeMap: "whole"
        case .rectangle: "rectangle"
        case .ellipse: "ellipse"
        case .polygon: "polygon"
        case .pool(let p): p.kind
        }
    }

    package var shape: SpectrumRegionShape? {
        switch self {
        case .wholeMap: nil
        case .rectangle(let r): .rectangle(r)
        case .ellipse(let r): .ellipse(r)
        case .polygon(let v): .polygon(v)
        case .pool: nil
        }
    }

    /// nil = every pixel (the kit's convention). A pool is its own mask.
    public func mask(nx: Int, ny: Int) -> PixelMask? {
        if case .pool(let p) = self { return p.mask.count == nx * ny ? p.mask : Array(repeating: false, count: nx * ny) }
        return shape?.mask(nx: nx, ny: ny)
    }

    public func pixelCount(nx: Int, ny: Int) -> Int {
        mask(nx: nx, ny: ny).map { $0.reduce(0) { $0 + ($1 ? 1 : 0) } } ?? nx * ny
    }

    /// What a cache entry about this region is keyed by: the content of the region, not an id.
    public var cacheKey: String {
        switch self {
        case .wholeMap: "whole"
        case .rectangle(let r): "rect:\(r.x0),\(r.y0),\(r.x1),\(r.y1)"
        case .ellipse(let r): "ellipse:\(r.x0),\(r.y0),\(r.x1),\(r.y1)"
        case .polygon(let v): "poly:" + v.map { "\($0.x),\($0.y)" }.joined(separator: ";")
        case .pool(let p): "pool:" + p.key
        }
    }
}

/// A region the app supplies as a mask (mac4DSTEM: a pool of the 4D scan). `key` names its content (the pool's id and the product generation it was built
/// from), so a rebuilt pool is a new cache entry and never a stale spectrum.
public nonisolated struct EDXPoolRegion: Equatable, Sendable {
    /// "phase", "group" or "notIndexed": the replay step's `region_kind`.
    public var kind: String
    public var name: String
    public var mask: PixelMask
    public var key: String
    /// The source product's self-reported string, kept as provenance and not shown ("none" for a phase map's pools); nil for a group.
    public var validation: String?
    public init(kind: String, name: String, mask: PixelMask, key: String, validation: String? = nil) {
        self.kind = kind; self.name = name; self.mask = mask; self.key = key; self.validation = validation
    }
}

// MARK: - Cache

/// Spectra by region and maps by line window, written by detached tasks and read by the next one. Keys are the content (the
/// region's pixels, the window's channels), so nothing in here can be stale; a new file starts a new cache, and closing the room lets it go.
/// Bounded (EMSuiteUI#125: every region edit and window edit added an entry for the room's life): the maps keep at most `mapByteBudget` bytes
/// and the spectra at most `spectrumLimit` entries, the least recently used going first. A read counts as a use.
public nonisolated final class EDXComputeCache: @unchecked Sendable {
    private let lock = NSLock()
    private var spectra: [String: [UInt64]] = [:]
    private var maps: [String: [Double]] = [:]
    /// Keys, least recently used first.
    private var spectrumOrder: [String] = []
    private var mapOrder: [String] = []
    private var mapBytes = 0
    /// The maps' bytes kept: 512 MB, 64 maps of a 1024 × 1024 scan (8 bytes a pixel), far more than the picked elements' windows need at once.
    package let mapByteBudget: Int
    /// The region spectra kept: a few channels' worth each (32 KB at 4096 channels).
    package let spectrumLimit: Int
    private var refinements: [String: AxisRefinementResult] = [:]
    private var proposals: [String: ProposalResult] = [:]
    /// What a refinement or a proposal took when it was computed, by its key: a fit that finds it here is only quick because of it.
    private var refinementTimes: [String: Duration] = [:]
    private var proposalTimes: [String: Duration] = [:]

    public init() { mapByteBudget = 512 << 20; spectrumLimit = 512 }

    package init(mapByteBudget: Int, spectrumLimit: Int) { self.mapByteBudget = mapByteBudget; self.spectrumLimit = spectrumLimit }

    public func spectrum(_ key: String) -> [UInt64]? {
        lock.withLock {
            guard let s = spectra[key] else { return nil }
            Self.touch(key, in: &spectrumOrder)
            return s
        }
    }
    package func setSpectrum(_ s: [UInt64], _ key: String) {
        lock.withLock {
            spectra[key] = s
            Self.touch(key, in: &spectrumOrder)
            while spectrumOrder.count > spectrumLimit { spectra[spectrumOrder.removeFirst()] = nil }
        }
    }
    public func map(_ key: String) -> [Double]? {
        lock.withLock {
            guard let m = maps[key] else { return nil }
            Self.touch(key, in: &mapOrder)
            return m
        }
    }
    package func setMap(_ m: [Double], _ key: String) {
        lock.withLock {
            if let old = maps[key] { mapBytes -= old.count * MemoryLayout<Double>.stride }
            maps[key] = m
            mapBytes += m.count * MemoryLayout<Double>.stride
            Self.touch(key, in: &mapOrder)
            // The newest map is kept even alone past the budget: the room is drawing it.
            while mapBytes > mapByteBudget, mapOrder.count > 1 {
                let oldest = mapOrder.removeFirst()
                mapBytes -= (maps.removeValue(forKey: oldest)?.count ?? 0) * MemoryLayout<Double>.stride
            }
        }
    }
    /// What the kept refinements and proposals took together (a test's question).
    package var savedTime: Duration { lock.withLock { refinementTimes.values.reduce(.zero, +) + proposalTimes.values.reduce(.zero, +) } }
    /// The maps' keys, least recently used first (a test's question).
    package var mapKeys: [String] { lock.withLock { mapOrder } }
    package var spectrumKeys: [String] { lock.withLock { spectrumOrder } }

    private static func touch(_ key: String, in order: inout [String]) {
        if let i = order.firstIndex(of: key) { order.remove(at: i) }
        order.append(key)
    }
    package func refinement(_ key: String) -> AxisRefinementResult? { lock.withLock { refinements[key] } }
    package func refinementTime(_ key: String) -> Duration { lock.withLock { refinementTimes[key] ?? .zero } }
    package func setRefinement(_ r: AxisRefinementResult, _ key: String, took: Duration) {
        lock.withLock { refinements[key] = r; refinementTimes[key] = took }
    }
    public func proposal(_ key: String) -> ProposalResult? { lock.withLock { proposals[key] } }
    package func proposalTime(_ key: String) -> Duration { lock.withLock { proposalTimes[key] ?? .zero } }
    package func setProposal(_ p: ProposalResult, _ key: String, took: Duration) { lock.withLock { proposals[key] = p; proposalTimes[key] = took } }

    /// One window's map key: the channel ranges decide the map, nothing else does.
    public static func key(_ w: ResolvedWindow) -> String {
        ([w.signal] + (w.background.map { [$0.left, $0.right] } ?? [])).map { "\($0.lowerBound)-\($0.upperBound)" }.joined(separator: "|")
            + (w.background.map { "|s\($0.scale)" } ?? "")
    }
}

// MARK: - The compute

public nonisolated enum EDXCompute {
    /// The computed-k and absorption data files (SpectroKit's resource bundle, inside the app); nil when it lacks them.
    public static let tables: QuantificationTables? = QuantificationTables.bundled()

    // MARK: Spectrum and maps

    public static func spectrum(source: any SpectrumImageSource, region: EDXRegion, cache: EDXComputeCache) -> [UInt64] {
        let key = region.cacheKey
        if let s = cache.spectrum(key) { return s }
        let s = source.sum(mask: region.mask(nx: source.nx, ny: source.ny))
        cache.setSpectrum(s, key)
        return s
    }

    public struct Windows: Sendable {
        public let windows: [LineWindow]
        public let counts: [LineNetCount?]
        public let maps: [[Double]?]
    }

    /// The line windows of the picked elements on the file's axis, their net counts in `spectrum` and their net-count maps
    /// (only the windows whose map is not cached are summed). `beamEnergyKeV`: the one the method uses (the typed value); nil, the file's.
    public static func windows(source: any SpectrumImageSource, spectrum: [UInt64], picks: [EDXPick], cache: EDXComputeCache,
                               beamEnergyKeV: Double? = nil) -> Windows {
        let windows = ElementWindows.build(picks: picks.map { ElementWindows.Pick(symbol: $0.symbol, family: $0.family, lines: $0.lines) },
                                           axis: source.energyAxis, beamEnergyKeV: beamEnergyKeV ?? source.metadata.beamEnergyKeV)
        let counts = ElementWindows.netCounts(spectrum: spectrum, windows: windows)
        // The cached maps are read once (a read is a use, so the cache keeps them), the missing ones summed and kept; what is returned is
        // these, never a second read that a bounded cache could have dropped meanwhile.
        var found: [String: [Double]] = [:]
        for w in windows { if let window = w.window { let key = EDXComputeCache.key(window); if let m = cache.map(key) { found[key] = m } } }
        let missing = windows.filter { w in w.window.map { found[EDXComputeCache.key($0)] == nil } ?? false }
        if !missing.isEmpty {
            let fresh = ElementWindows.maps(image: source, windows: missing)
            for (w, m) in zip(missing, fresh) {
                if let w = w.window, let m { let key = EDXComputeCache.key(w); found[key] = m; cache.setMap(m, key) }
            }
        }
        let maps = windows.map { w in w.window.flatMap { found[EDXComputeCache.key($0)] } }
        return Windows(windows: windows, counts: counts, maps: maps)
    }

    /// An element's map: the sum of its windows' nets (one window unless the element has two lines on the axis).
    package static func elementMap(_ symbol: String, in w: Windows) -> [Double]? {
        let parts = w.windows.indices.filter { w.windows[$0].element == symbol }.compactMap { w.maps[$0] }
        guard var sum = parts.first else { return nil }
        for p in parts.dropFirst() { for i in sum.indices { sum[i] += p[i] } }
        return sum
    }

    // MARK: Auto ID

    public struct Suggestion: Equatable, Sendable {
        public var symbol: String
        public var role: EDXRole
        public var reason: String
        /// What `reason` would be if no k were needed; nil unless the missing computed k made this one fit only.
        var reasonWithoutK: String?

        /// The suggestion where the room gives line intensities only (an SEM spectrum). Fit only keeps an element out of the at%, for the lack of a k or as
        /// Ga of the ion beam; with no at% there is nothing to keep it out of, and its net counts are wanted.
        var withoutK: Suggestion { Suggestion(symbol: symbol, role: .quantify, reason: reasonWithoutK ?? reason) }
    }

    public struct AutoIDOutcome: Equatable, Sendable {
        public var region: String
        public var suggestions: [Suggestion]
        /// Sum-peak questions: an energy that is a pile-up peak or an element, never offered as an element.
        package var suspects: [String]
        /// Proposals that sit beside a listed line or a split edge: an unexplained excess, not an element.
        package var excesses: [String]
        /// Proposals by one L or M line whose K or L line the fitted range cannot hold: shown, never added (the confirm-elements step made explicit).
        public var uncorroborated: [String] = []
        /// Near misses the user may add with one click (EMSuiteUI#143): above the critical level but not proposed (the kit's `possible`: Mg beside
        /// Al on AlMgSi, 3.2 × L_D, below the fit-gain bar). Shown as "Also possible", never added by Auto ID itself, as Velox, AZtec and AutoEMX's
        /// "possible" tier leave the call to the analyst.
        public var possible: [Suggestion] = []
        /// The proposer's own notes and what it did not test.
        public var notes: [String]
        /// The phase regions whose own spectra were searched as well as `region`'s (mac4DSTEM: the 4D scan's phase pools), in order.
        public var alsoSearched: [String] = []

        /// This outcome for a room that gives line intensities only: no suggestion is fit only (`Suggestion.withoutK`).
        var withoutK: AutoIDOutcome {
            var out = self
            out.suggestions = suggestions.map(\.withoutK)
            out.possible = possible.map(\.withoutK)
            return out
        }

        /// This outcome with what a phase region's own spectrum showed. An element a small phase holds can fail the proposer's bar
        /// in the whole map's sum and pass it in that phase's spectrum (Mg in beta'' precipitates in Al, mac4DSTEM#108: 3.2 times the detection
        /// limit in the whole map, where adding it improves the fit by 81 against the 100 a new line needs; 6.1 times in the precipitates), so each
        /// phase region is searched too, as a person does who draws a region on a precipitate. Its picks are added, with the region
        /// named in the reason; an element found already keeps its first reason.
        public func adding(_ pool: AutoIDOutcome) -> AutoIDOutcome {
            var out = self
            out.alsoSearched.append(pool.region)
            for s in pool.suggestions where !out.suggestions.contains(where: { $0.symbol == s.symbol }) {
                out.suggestions.append(Suggestion(symbol: s.symbol, role: s.role, reason: "in \(pool.region): \(s.reason)", reasonWithoutK: s.reasonWithoutK.map { "in \(pool.region): \($0)" }))
            }
            out.possible.removeAll { p in out.suggestions.contains { $0.symbol == p.symbol } }
            for p in pool.possible where !out.suggestions.contains(where: { $0.symbol == p.symbol }) && !out.possible.contains(where: { $0.symbol == p.symbol }) {
                out.possible.append(Suggestion(symbol: p.symbol, role: p.role, reason: "in \(pool.region): \(p.reason)", reasonWithoutK: p.reasonWithoutK.map { "in \(pool.region): \($0)" }))
            }
            return out
        }
    }

    /// The pools Auto ID searches beside the whole map: the phases. Groups and what was not indexed are not phases of the sample.
    package static func autoIDPools(_ pools: [EDXPoolRegion], region: EDXRegion) -> [EDXPoolRegion] {
        guard case .wholeMap = region else { return [] }
        return pools.filter { $0.kind == "phase" }
    }

    package static let autoIDNeedsBeamNote = "Auto ID needs the beam energy and the file does not state it: type it under Quantification."

    /// Which proposed K lines anchor an axis refinement: at least two at or above 3 L_D, spanning 3 keV or more (one line cannot tell an
    /// offset from a gain, and a refinement on Cu alone drifted by 46 eV on the owner's file 1339, 2026-10-22). nil: no refinement.
    package static func refinementAnchors(_ result: ProposalResult) -> [String]? {
        let k = result.proposed.filter { XRayLines.line($0.group)?.family == .K && $0.significance >= 3 }
        guard k.count >= 2, let lo = k.map(\.energyKeV).min(), let hi = k.map(\.energyKeV).max(), hi - lo >= 3 else { return nil }
        return k.map(\.element)
    }

    /// The method Auto ID refines the axis with: the listed elements and the anchors, on the proposer's own continuum (`FitSettings.standard`
    /// is the empirical one), not Quantify's default, so a change of that default does not move Auto ID (as SpectroKit's `proposeOnRefinedAxis`).
    package static func refinementMethod(listed: [String], anchors: [String], beam: Double) -> QuantificationMethod {
        var method = QuantificationMethod()
        method.background = .empiricalWithAlEdge
        method.estimator = .leastSquares
        method.elements = (listed + anchors.filter { !listed.contains($0) }).map { QuantificationMethod.ElementState(symbol: $0, role: .quantify, isManual: false) }
        method.beamEnergyKeV = beam
        return method
    }

    /// Auto ID: the element proposer on the region's spectrum with the listed elements as the current set, then the shipped
    /// rule set. DEVIATION (as mac4DSTEM's controller): the proposer's empirical continuum, not the Quantification choices: Auto ID screens, it
    /// does not quantify. The AXIS is refined first when `metadata` is given: the first proposal's K lines (`refinementAnchors`) are
    /// fitted once with the pooled quantifier, which refines the offset, gain and detector width as Quantify does, and the proposal
    /// is made again on that axis (measured 2026-10-22 on the owner's three files: the file's 130 eV width against the refined 133 to
    /// 135 eV was most of the misfit beside the strong K lines, which inflated every neighbour's limit and hid Si). `computedK`: a
    /// computed k covers K lines only, so a pick on an L or M group is applied as Fit only.
    public static func autoID(spectrum: [UInt64], axis fileAxis: EnergyAxis, beam: Double, listed: [String], computedK: Bool,
                               regionName: String, metadata: SpectrumImageMetadata? = nil, fitToKeV: Double? = nil) throws -> AutoIDOutcome {
        let counts = spectrum.map { Double($0) }
        var axis = fileAxis
        var settings = FitSettings.standard(elements: listed, axis: axis, resolutionMnKaEV: ElementWindows.defaultResolutionMnKaEV, beamEnergy: beam)
        var result = try ElementProposer().propose(counts: counts, axis: axis, settings: settings)
        var refinementNote: String?
        // Two rounds at most: the second proposal often adds a K line the first could not see at the file's width (Si beside Al on the owner's files), and
        // the refinement on the larger anchor set is the one Quantify would make; a third round changes nothing measurable (2026-10-22).
        var anchorsUsed: [String] = []
        for _ in 0..<2 {
            guard let metadata, let anchors = refinementAnchors(result), anchors != anchorsUsed else { break }
            let method = refinementMethod(listed: listed, anchors: anchors, beam: beam)
            let input = PooledQuantificationInput(counts: spectrum, axis: fileAxis, method: method, metadata: metadata, regionName: regionName, pixelCount: 1)
            guard let fit = try? PooledQuantifier.run(input, tables: tables), let r = fit.refinement, fit.usedAxis == r.refinedAxis else { break }
            anchorsUsed = anchors
            axis = r.refinedAxis
            settings = FitSettings.standard(elements: listed, axis: axis, resolutionMnKaEV: r.resolutionMnKaEV, beamEnergy: beam)
            result = try ElementProposer().propose(counts: counts, axis: axis, settings: settings)
            refinementNote = String(format: "Energy axis refined on %@ before the proposal: offset %+.1f eV, gain %+.3f %%, FWHM(Mn K\u{03B1}) %.0f eV (file %.0f eV).",
                                    anchors.joined(separator: ", "), r.offsetShiftEV, r.gainShift * 100, r.resolutionMnKaEV, ElementWindows.defaultResolutionMnKaEV)
        }
        return outcome(of: result, settings: settings, axis: axis, computedK: computedK, regionName: regionName, refinementNote: refinementNote,
                       fitToKeV: fitToKeV)
    }

    /// The energy of `element`'s Kα when a computed k can quantify on it: inside the axis and below the beam energy (eXSpy's
    /// `_get_xray_lines_in_spectral_range`), at or below half the beam energy, eXSpy's rule for the line it picks per element
    /// (`_get_lines_from_elements` with `only_one`: the first line under beam / 2), so the line is excited at an overvoltage of 2 or more,
    /// and inside the range Quantify fits (`fitToKeV`, the method's; nil: the kit's default upper limit, 20 keV). nil otherwise: Y Kα
    /// (14.96 keV) at a 15 keV beam has an overvoltage of 1.003 and stays fit only; at 200 kV it is quantified (EMSuiteUI#142); Pt Kα
    /// (66.8 keV) on an 80 keV axis at 200 kV lies past the 20 keV fit, so Quantify has no Kα to take and refused at% (Electron-Microscopy-Studio#1188).
    public static func quantifiableKAlpha(of element: String, axis: EnergyAxis, beamEnergy: Double?, fitToKeV: Double? = nil) -> Double? {
        let id = element + "_Ka"
        guard let line = XRayLines.line(id), !XRayLines.linesInRange([id], axis: axis, beamEnergy: beamEnergy).isEmpty else { return nil }
        if let beamEnergy, line.energy > beamEnergy / 2 { return nil }
        if line.energy >= fitToKeV ?? FitPolicy.default.defaultUpperLimitKeV { return nil }
        return line.energy
    }

    /// Why an element's Kα cannot carry a computed k, for the fit-only reason: "; Kα 14.96 keV is above half the 15 kV beam" and the like.
    /// `locale`: the reader's, for words on screen; nil keeps the point a file and an agent read.
    static func kAlphaShortfall(of element: String, axis: EnergyAxis, beamEnergy: Double?, fitToKeV: Double? = nil, locale: Locale? = nil) -> String {
        guard let line = XRayLines.line(element + "_Ka") else { return "" }
        if line.energy >= axis.offset + axis.scale * Double(axis.size - 1) { return String(format: "; K\u{03B1} %.2f keV is past the spectrum", locale: locale, line.energy) }
        if let beamEnergy, line.energy > beamEnergy / 2 {
            return String(format: "; K\u{03B1} %.2f keV is above half the %.0f kV beam, too weakly excited", locale: locale, line.energy, beamEnergy)
        }
        let upper = fitToKeV ?? FitPolicy.default.defaultUpperLimitKeV
        if line.energy >= upper { return String(format: "; K\u{03B1} %.2f keV is past the %.3g keV fit", locale: locale, line.energy, upper) }
        return ""
    }

    /// The room's reading of a proposal: the shipped rules, the picks (an excess beside a listed line is not an element; a find the kit could not
    /// confirm is uncorroborated, offered under "Also possible" and never added), the sum-peak suspects and the notes. `settings` and `axis` are the ones the proposal ran with.
    public static func outcome(of result: ProposalResult, settings: FitSettings, axis: EnergyAxis, computedK: Bool, regionName: String,
                                refinementNote: String? = nil, fitToKeV: Double? = nil) -> AutoIDOutcome {
        let ruled = ProposalRules.shipped.apply(result, resolutionMnKaEV: settings.resolutionMnKaEV)

        let groups = EDSLineModel.build(elements: settings.elements, axis: axis, beamEnergy: settings.beamEnergy,
                                        resolutionMnKaEV: settings.resolutionMnKaEV, escapePeaks: settings.escapePeaks).groups
        var edges: [Double] = []
        if case .continuum(let form) = settings.background { edges = form.edges }
        let besideLine: (Double, String) -> String? = { e, element in
            return UnlistedLineChecker.neighbour(energyKeV: e, listedGroups: groups, resolutionMnKaEV: settings.resolutionMnKaEV,
                                                 edges: edges, element: element)?.line
        }
        func stats(_ c: ElementCandidate) -> String {
            var t = String(format: "net %@ counts, %.1f \u{00D7} L_D", UnlistedLineChecker.grouped(c.net), c.significance)
            if let x = result.reducedChiSquared { t += ", " + PooledQuantifier.qualityText(label: "\u{03C7}\u{00B2}\u{1D63} (Pearson)", value: x) }
            return t
        }
        func strongestFirst(_ cs: [ElementCandidate]) -> [ElementCandidate] {
            cs.enumerated().sorted { $0.element.significance != $1.element.significance
                ? $0.element.significance > $1.element.significance : $0.offset < $1.offset }.map(\.element)
        }

        var suggestions: [Suggestion] = []
        var excesses: [String] = []
        var uncorroborated: [String] = []
        for c in strongestFirst(ruled.picks) {
            if let line = besideLine(c.energyKeV, c.element) {
                excesses.append("unexplained excess beside \(line) (proposer's label \(UnlistedLineChecker.displayName(c.group))): \(stats(c))")
                continue
            }
            guard EDXElements.unavailableReason(symbol: c.element) == nil else { continue }
            // A computed k has no L or M lines; a FIB question's remedy is "keep Ga fitted but excluded from Quantify". An element found by its
            // L or M group whose Kα the spectrum holds well excited is quantified on that Kα, as Quantify does (`PooledQuantifier` rows take Kα
            // first): only one without such a Kα is fit only (EMSuiteUI#142).
            let foundByK = XRayLines.line(c.group).map { $0.family == .K } ?? true
            let kAlpha = foundByK ? nil : quantifiableKAlpha(of: c.element, axis: axis, beamEnergy: settings.beamEnergy, fitToKeV: fitToKeV)
            let noK = computedK && !foundByK && kAlpha == nil
            let fib = c.conflicts.contains { $0.kind == .fibContamination }
            let lack = noK ? "fit only (no computed k for L/M lines\(kAlphaShortfall(of: c.element, axis: axis, beamEnergy: settings.beamEnergy, fitToKeV: fitToKeV))): " : ""
            var reason = (computedK ? kAlpha.map { String(format: "quantified on K\u{03B1} (%.2f keV), found by %@: ", $0, UnlistedLineChecker.displayName(c.group)) } ?? "" : "")
                + stats(c)
            let questions = c.conflicts.map(\.question)
            if !questions.isEmpty { reason += ". " + questions.joined(separator: " ") }
            if let rule = ruled.ruleReason(for: c.element) { reason += (reason.hasSuffix(".") ? " " : ". ") + rule }
            suggestions.append(Suggestion(symbol: c.element, role: (noK || fib) ? .fitOnly : .quantify, reason: lack + reason, reasonWithoutK: noK ? reason : nil))
        }
        // The kit's own confirmation rule: a find by an L or M line whose K or L line the fitted range cannot hold is possible only (shown, never added).
        for c in strongestFirst(result.candidates.filter { $0.unconfirmable }) {
            uncorroborated.append("\(c.element) by \(UnlistedLineChecker.displayName(c.group)): \(c.possibleReason ?? "") \(stats(c))")
        }
        // The near misses: the kit's possible tier and the finds it could not confirm, strongest first, less what is picked, beside a listed line or
        // not offered by the room (#143). An unconfirmable find is offered too (one click, never added by Auto ID): a heavy element found by its L
        // family has no K line in a 20 keV range, and leaving it out offered only its weaker neighbour under the same peaks (Pt for Au Lα, #255).
        // One peak is offered once: a near miss beside an alpha line of a stronger near miss's groups (`UnlistedLineChecker.neighbour`, the rule
        // that makes an excess beside a listed line: within 2 FWHM(E)) is dropped. 1 FWHM is not enough: Pt Lα 9.442 sits 271 eV below Au Lα
        // 9.713, and FWHM(9.44 keV) is 161 eV at 130 eV Mn Kα, so 2 FWHM (321 eV) covers it.
        let taken = Set(suggestions.map(\.symbol)).union(settings.elements)
        let nearMisses = strongestFirst(result.possible.filter { !$0.unconfirmable } + result.candidates.filter(\.unconfirmable))
        var possible: [Suggestion] = []
        var offeredGroups: [FitLineGroup] = []
        for c in nearMisses where !taken.contains(c.element) && !possible.contains(where: { $0.symbol == c.element }) {
            guard besideLine(c.energyKeV, c.element) == nil, EDXElements.unavailableReason(symbol: c.element) == nil else { continue }
            guard UnlistedLineChecker.neighbour(energyKeV: c.energyKeV, listedGroups: offeredGroups, resolutionMnKaEV: settings.resolutionMnKaEV,
                                                edges: [], element: c.element) == nil else { continue }
            // As a proposal's: with a computed k, an element found by an L or M line whose Kα the spectrum cannot hold well excited is added
            // fit only, so its lines leave the continuum and the lines beside them while at% stays the listed elements' (Au Lα, YAlO₃).
            let foundByK = XRayLines.line(c.group).map { $0.family == .K } ?? true
            let noK = computedK && !foundByK && quantifiableKAlpha(of: c.element, axis: axis, beamEnergy: settings.beamEnergy, fitToKeV: fitToKeV) == nil
            let doubt = c.unconfirmable ? "unconfirmed, " : ""
            let found = "by \(UnlistedLineChecker.displayName(c.group)): " + (c.possibleReason.map { $0 + " " } ?? "") + stats(c)
            possible.append(Suggestion(symbol: c.element, role: noK ? .fitOnly : .quantify,
                                       reason: doubt + (noK ? "fit only (no computed k for L/M lines), " : "") + found, reasonWithoutK: noK ? doubt + found : nil))
            offeredGroups += EDSLineModel.build(elements: [c.element], axis: axis, beamEnergy: settings.beamEnergy,
                                                resolutionMnKaEV: settings.resolutionMnKaEV, escapePeaks: false).groups
        }
        let suspects = strongestFirst(ruled.heldQuestions).map { c -> String in
            let sums = c.conflicts.filter { $0.kind == .sumPeak }
            var lead = sums.map { conflict -> String in
                var t = conflict.id
                if t.hasPrefix("sum-") { t.removeFirst(4) }
                let tail = "-" + conflict.element
                if t.hasSuffix(tail) { t.removeLast(tail.count) }
                return t
            }.joined(separator: " / ")
            if lead.isEmpty { lead = "pile-up" }
            return "\(lead)? (or \(ElementWindows.label(ofLineID: c.group))) at \(String(format: "%.3f", c.energyKeV)) keV: \(stats(c))"
        }
        var notes = (refinementNote.map { [$0] } ?? []) + result.notes
        for (element, reason) in result.refused where !LineConflicts.refusedElements.contains(element) { notes.append("\(element) not tested: \(reason)") }
        if !ruled.withheld.isEmpty {
            notes.append("Withheld by the rules: " + ruled.withheld.map { w in
                "\(UnlistedLineChecker.displayName(w.candidate.group)) (\(w.rule.rawValue), \(w.why))"
            }.joined(separator: ", ") + ".")
        }
        if !ruled.familyWithheld.isEmpty {
            notes.append("Withheld by the family rule: " + ruled.familyWithheld.map { "\($0.element) (\($0.familyNote ?? ""))" }.joined(separator: " ") )
        }
        if !ruled.rules.isNone { notes.append("Rules " + ProposalRules.source + ".") }
        return AutoIDOutcome(region: regionName, suggestions: suggestions, suspects: suspects, excesses: excesses, uncorroborated: uncorroborated,
                             possible: possible, notes: notes)
    }

    // MARK: Quantify

    public struct Quantified: Sendable {
        public let fit: PooledQuantification
        public let input: PooledQuantificationInput
        /// How long the fit takes with nothing cached, as on a file just opened: its own time, and that of the run the refinement came from.
        package let coldTime: Duration
    }

    /// The pooled fit of the region's spectrum with the method: Cliff-Lorimer with the typed or computed k, the absorption
    /// correction, the axis refinement (cached per region, elements and background: it does not depend on the estimator, k
    /// or absorption). Throws the kit's refusal in its own words.
    public static func quantify(spectrum: [UInt64], region: EDXRegion, source: any SpectrumImageSource, method: QuantificationMethod,
                                 cache: EDXComputeCache) throws -> Quantified {
        let on = method.elements.filter { $0.role != .off }.map(\.symbol).sorted().joined(separator: ",")
        let key = "\(region.cacheKey)|\(on)|\(method.background.rawValue)|\(method.polynomialOrder ?? 6)|"
            + "\(method.beamEnergyKeV ?? source.metadata.beamEnergyKeV ?? 0)|\(method.fitToKeV.map { "\($0)" } ?? "default")"
        let input = PooledQuantificationInput(counts: spectrum, axis: source.energyAxis, method: method, metadata: source.metadata,
                                              regionName: region.name, pixelCount: region.pixelCount(nx: source.nx, ny: source.ny),
                                              refinement: cache.refinement(key))
        let start = ContinuousClock.now
        let fit = try PooledQuantifier.run(input, tables: tables)
        let took = ContinuousClock.now - start
        if let r = fit.refinement, input.refinement == nil { cache.setRefinement(r, key, took: took) }
        return Quantified(fit: fit, input: input, coldTime: input.refinement == nil ? took : took + cache.refinementTime(key))
    }

    /// The unlisted-line check and the fit-range sensitivity for a finished fit (the proposer, 5 to 20 s at 4096 channels,
    /// cached per region and settings; then one refit), with the time the fit and its check take with nothing cached. Throws
    /// `ProposerError.cancelled` when the caller's task was cancelled.
    package static func checked(_ q: Quantified, region: EDXRegion, cache: EDXComputeCache) throws -> (fit: PooledQuantification, coldTime: Duration) {
        let key = "\(region.cacheKey)|\(q.fit.usedAxis)|\(UnlistedLineChecker.proposerSettings(q.fit))"
        let start = ContinuousClock.now
        let proposal: ProposalResult
        var saved = Duration.zero
        if let p = cache.proposal(key) { proposal = p; saved = cache.proposalTime(key) } else {
            proposal = try UnlistedLineChecker.propose(counts: q.input.counts.map { Double($0) }, quantification: q.fit)
            cache.setProposal(proposal, key, took: .now - start)
        }
        let check = UnlistedLineChecker.check(proposal: proposal, input: q.input, quantification: q.fit)
        var shown = UnlistedLineChecker.withholding(q.fit, check)
        if let s = FitRangeSensitivityCheck.run(input: q.input, quantification: q.fit) {
            shown = FitRangeSensitivityCheck.attaching(shown, s)
        }
        return (shown, q.coldTime + saved + (.now - start))
    }

    // MARK: Export

    /// The first `#` line of the results CSV names the app (`EDXRoomHost.resultsTitle`).
    public static func resultsCSV(_ q: PooledQuantification, regionName: String, host: EDXRoomHost) -> String {
        SpectroscopyExport.csv(q, regionName: regionName, title: host.resultsTitle)
    }

    /// The region's spectrum as text: energy of each channel (keV, the file's axis) and its counts.
    public static func spectrumCSV(counts: [UInt64], axis: EnergyAxis, fileName: String, regionName: String, host: EDXRoomHost) -> String {
        var out = ["# \(host.resultsTitle.replacingOccurrences(of: "quantification", with: "spectrum")), file: \(fileName), region: \(regionName)",
                   "# energy axis of the file: E(i) = offset + i \u{00B7} dispersion, offset \(String(format: "%.6g", axis.offset)) keV, dispersion \(String(format: "%.6g", axis.scale)) keV",
                   "energy_keV,counts"]
        for (i, c) in counts.enumerated() { out.append(String(format: "%.6f,%llu", axis.energy(ofChannel: i), c)) }
        return out.joined(separator: "\n") + "\n"
    }
}
