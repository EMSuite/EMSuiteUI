// The EDX room's composition maps and typed k-factors, on SpectroKit 0.8.1's public quantification API. Nothing here is a number
// of macTEM's own: `EDXQuantification.quantifyMaps` makes every pixel; this file chooses its inputs (the picked elements' net-count
// maps, the typed k, the region as the navigation mask) and words its refusals and how a map was made.
//
// Cliff-Lorimer with typed k, or with the computed k the room's pooled fit used (`PooledQuantification.kFactors`, public since
// SpectroKit 0.8.2; the maps then wait for the fit). Absorption, when the Quantification section asks for it and the file gives the
// geometry (`EDXQuantification.takeOffDegrees(metadata:)`) and, for Cliff-Lorimer, a thickness: the kit's per-pixel absorption takes ONE
// take-off angle where the pooled fit averages four segments, so a map with absorption differs slightly from the pooled number. The
// map's words say whether it was applied, or why not.
import Foundation
import SpectroCore
import SpectroEDX

/// What the maps grid draws: the net counts of the line window, or a composition from `EDXQuantification.quantifyMaps`.
public nonisolated enum EDXMapMode: String, Sendable, Equatable, CaseIterable, Identifiable {
    case net
    case weight
    case atomic
    /// Mass thickness, kg/m²: only the zeta and cross-section methods give one.
    case massThickness

    public var id: String { rawValue }

    /// The unit the tile's values are in, as its colorbar names it.
    public var unit: String {
        switch self {
        case .net: "net counts"
        case .weight: "wt%"
        case .atomic: "at%"
        case .massThickness: "kg/m²"
        }
    }

    public var title: String {
        switch self {
        case .net: "Net"
        case .weight: "wt%"
        case .atomic: "at%"
        case .massThickness: "Thickness"
        }
    }
}

/// How the maps are quantified: Cliff-Lorimer with typed k, or the zeta-factor or ionisation cross-section method (both need the dose).
package nonisolated enum EDXMapMethod: String, Sendable, Equatable, CaseIterable, Identifiable {
    case cliffLorimer
    case zeta
    case crossSection

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .cliffLorimer: "Cliff-Lorimer"
        case .zeta: "Zeta factor"
        case .crossSection: "Cross section"
        }
    }
    /// The factor's name in a sentence.
    package var factorName: String {
        switch self {
        case .cliffLorimer: "k-factor"
        case .zeta: "zeta factor"
        case .crossSection: "cross section"
        }
    }
}

/// What the zeta and cross-section methods need beyond the factors: the dose (beam current, live time, probe area), typed, until
/// FormatoKit reads them from the file, with the source of the factors. One live time for every pixel.
package nonisolated struct EDXDoseInputs: Codable, Equatable, Sendable {
    /// kg/m² per count unit, by element (the kit's convention, eXSpy `quantification_zeta_factor`).
    package var zeta: [String: Double] = [:]
    /// Ionisation cross sections, barn, by element.
    package var sectionsBarn: [String: Double] = [:]
    package var beamCurrentNA: Double?
    public var liveTimeSeconds: Double?
    package var probeAreaNm2: Double?
    /// Where the factors come from, in words; required.
    public var source = ""
    package var date = ""
    public init() {}
}

package nonisolated enum EDXQuantMaps {

    /// Why the room cannot draw a composition map yet, in words the status strip shows.
    public enum Refusal: Error, Equatable, LocalizedError {
        /// Computed k comes from the fit, which has not run (or did not give a k).
        case needsFit
        case tooFewElements(Int)
        case missingK([String])
        case noSource
        case missingFactor(EDXMapMethod, [String])
        case missingDose(String)
        case noMassThickness

        public var errorDescription: String? {
            switch self {
            case .needsFit:
                "The computed k comes from the fit: press Quantify, or choose Typed k-factors under Quantification."
            case .tooFewElements(let n):
                n == 0 ? "Pick at least two elements to quantify." : "Pick a second element to quantify: a composition needs two."
            case .missingK(let elements):
                "Type a k-factor for " + elements.joined(separator: ", ") + " under Quantification."
            case .noSource:
                "Name where the typed k-factors come from under Quantification."
            case .missingFactor(let method, let elements):
                "Type a \(method.factorName) for " + elements.joined(separator: ", ") + " under Quantification."
            case .missingDose(let what):
                "Type the \(what) under Quantification."
            case .noMassThickness:
                "Cliff-Lorimer gives a mass thickness only with the absorption correction (it needs the thickness and the detector geometry). Or choose the zeta factor or cross-section method under Quantification."
            }
        }
    }

    /// The quantified elements that have a map, with their maps in the same order: the inputs of `quantifyMaps`. An element whose
    /// line is off the axis has no window and so no map; it is left out, and the composition is of the elements that have one.
    package static func inputs(quantified: [String], windows: EDXCompute.Windows) -> (symbols: [String], maps: [[Double]]) {
        var symbols: [String] = [], maps: [[Double]] = []
        for s in quantified {
            guard let m = EDXCompute.elementMap(s, in: windows) else { continue }
            symbols.append(s); maps.append(m)
        }
        return (symbols, maps)
    }

    /// The kit's setup for `symbols`, with the words that say where its factors came from and what became of absorption.
    package struct Prepared: Sendable {
        package let setup: EDXQuantificationSetup
        /// "typed k: <source>", "computed k: <source>", "zeta factors: <source>" or "cross sections: <source>".
        package let factorText: String
        /// "absorption applied (take-off 21.6°, one angle)" or "absorption not applied: <why>".
        package let absorptionText: String
    }

    /// The line energies (keV) of the picked elements' windows, by element, for `EDXAbsorptionSetting.lineEnergiesKeV`.
    package static func lineEnergies(_ windows: EDXCompute.Windows) -> [String: Double] {
        var out: [String: Double] = [:]
        for w in windows.windows where w.window != nil && out[w.element] == nil {
            if let e = XRayLines.line(w.id)?.energy { out[w.element] = e }
        }
        return out
    }

    /// The kit's setup for `symbols` from the method: Cliff-Lorimer with the typed k or the fit's computed k, or zeta / cross section with
    /// the dose; with absorption where it is asked for and possible. Throws the refusal that says what to type or run.
    public static func prepare(method: QuantificationMethod, mapMethod: EDXMapMethod = .cliffLorimer, dose: EDXDoseInputs = EDXDoseInputs(),
                                symbols: [String], lineEnergies: [String: Double] = [:], fit: PooledQuantification? = nil,
                                metadata: SpectrumImageMetadata? = nil) throws -> Prepared {
        guard symbols.count >= 2 else { throw Refusal.tooFewElements(symbols.count) }
        func positive(_ v: Double?) -> Double? { v.flatMap { $0 > 0 && $0.isFinite ? $0 : nil } }
        var setup: EDXQuantificationSetup
        let factorText: String
        switch mapMethod {
        case .cliffLorimer:
            var ks: [Double] = []
            var missing: [String] = []
            if method.kFactorSource == .typed {
                for s in symbols {
                    if let k = method.typedK.first(where: { $0.element == s })?.k, k > 0, k.isFinite { ks.append(k) } else { missing.append(s) }
                }
                guard missing.isEmpty else { throw Refusal.missingK(missing) }
                guard !method.kSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !method.kDate.isEmpty else { throw Refusal.noSource }
                factorText = "typed k: " + method.kSource
            } else {
                guard let fitK = fit?.kFactors, let source = fit?.kFactorSourceDescription else { throw Refusal.needsFit }
                for s in symbols {
                    if let k = fitK.first(where: { $0.element == s })?.k, k > 0, k.isFinite { ks.append(k) } else { missing.append(s) }
                }
                guard missing.isEmpty else { throw Refusal.needsFit }
                factorText = "computed k: " + sourceForFigure(source)
            }
            setup = EDXQuantificationSetup(elements: symbols, method: .cliffLorimer(kFactors: ks, thicknessNm: nil))
        case .zeta, .crossSection:
            let table = mapMethod == .zeta ? dose.zeta : dose.sectionsBarn
            let missing = symbols.filter { positive(table[$0]) == nil }
            guard missing.isEmpty else { throw Refusal.missingFactor(mapMethod, missing) }
            guard !dose.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Refusal.noSource }
            guard let current = positive(dose.beamCurrentNA) else { throw Refusal.missingDose("beam current") }
            guard let live = positive(dose.liveTimeSeconds) else { throw Refusal.missingDose("live time") }
            let values = symbols.map { table[$0]! }
            if mapMethod == .zeta {
                setup = EDXQuantificationSetup(elements: symbols, method: .zeta(zetaFactors: values), beamCurrentNA: current, liveTimeSeconds: live)
                factorText = "zeta factors: " + dose.source
            } else {
                guard let area = positive(dose.probeAreaNm2) else { throw Refusal.missingDose("probe area") }
                setup = EDXQuantificationSetup(elements: symbols, method: .crossSection(sectionsBarn: values, probeAreaNm2: area),
                                               beamCurrentNA: current, liveTimeSeconds: live)
                factorText = "cross sections: " + dose.source
            }
        }
        // Absorption: asked for by the Quantification section, possible when the file gives the geometry (and, for Cliff-Lorimer, a thickness).
        var absorptionText = "absorption not applied to maps"
        if method.absorptionCorrection {
            let thickness = method.thickness.flatMap { positive($0.nanometres) }
            let energies = symbols.compactMap { lineEnergies[$0] }
            if case .cliffLorimer = mapMethod, thickness == nil {
                absorptionText = "absorption not applied: no thickness was typed"
            } else if energies.count != symbols.count {
                absorptionText = "absorption not applied: no line energy for every element"
            } else if let metadata {
                do {
                    let angle = try EDXQuantification.takeOffDegrees(metadata: metadata)
                    setup.absorption = EDXAbsorptionSetting(takeOffDegrees: angle, lineEnergiesKeV: energies)
                    absorptionText = "absorption applied (take-off \(String(format: "%.1f", angle))°, one angle)"
                    // Zeta factors and cross sections measure the mass thickness, so only Cliff-Lorimer takes a thickness and a density.
                    if case .cliffLorimer(let ks, _) = setup.method {
                        setup.method = .cliffLorimer(kFactors: ks, thicknessNm: thickness)
                        setup.densityGPerCm3 = positive(method.densityGPerCm3)
                        absorptionText += setup.densityGPerCm3.map { ", density \(String(format: "%.4g", $0)) g/cm\u{00B3} (typed)" }
                            ?? ", density: weight mean of each pixel's elements"
                    }
                } catch {
                    absorptionText = "absorption not applied: " + ((error as? LocalizedError)?.errorDescription ?? "\(error)")
                }
            } else {
                absorptionText = "absorption not applied: no detector geometry"
            }
        }
        return Prepared(setup: setup, factorText: factorText, absorptionText: absorptionText)
    }

    /// `prepare`'s setup alone (typed k, or zeta / cross section with the dose; no absorption).
    package static func setup(method: QuantificationMethod, mapMethod: EDXMapMethod = .cliffLorimer, dose: EDXDoseInputs = EDXDoseInputs(),
                              symbols: [String]) throws -> EDXQuantificationSetup {
        var m = method
        m.absorptionCorrection = false
        return try prepare(method: m, mapMethod: mapMethod, dose: dose, symbols: symbols).setup
    }

    /// The maps over the scan grid. The region is the navigation mask: a pixel outside it is excluded (composition 0), as the
    /// kit's mask does; the whole map masks nothing.
    public static func run(maps: [[Double]], nx: Int, ny: Int, setup: EDXQuantificationSetup, region: EDXRegion) throws -> EDXQuantificationMaps {
        let outside = region.mask(nx: nx, ny: ny).map { $0.map { !$0 } }
        return try EDXQuantification.quantifyMaps(intensityMaps: maps, rows: ny, columns: nx, setup: setup, navigationMask: outside)
    }

    /// The values a tile shows for `mode` (net is not a quantification and has none).
    public static func values(_ result: EDXQuantificationMaps, element index: Int, mode: EDXMapMode) -> [Double]? {
        switch mode {
        case .net: nil
        case .weight: result.weightPercent[index]
        case .atomic: result.atomicPercent[index]
        case .massThickness: nil
        }
    }

    /// The kit's computed-k source sentence without its closing "UNVALIDATED" clause: the room names the method and its sources,
    /// not a validation label. The rest of the sentence (cross sections, yields, detector model, reference, beam) is kept word for word.
    package static func sourceWithoutValidationClause(_ source: String) -> String {
        source.components(separatedBy: "; ")
            .filter { $0.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare("UNVALIDATED") != .orderedSame }
            .joined(separator: "; ")
    }

    /// The kit's computed-k source as a figure's caption names it: the literature, the detector's layers, the reference and the beam. The kit's
    /// own sentence also names its tables' files; it stands whole beside the results and in the exports. Another sentence is kept as it is.
    package static func sourceForFigure(_ source: String) -> String {
        let text = sourceWithoutValidationClause(source), label = "computed: "   // the kit's own first word, said already
        let plain = text.hasPrefix(label) ? String(text.dropFirst(label.count)) : text
        guard text.contains("Bote-Salvat 2008"), text.contains("omega: Krause 1979"), text.contains("FFAST MACs"),
              let layers = text.firstMatch(of: /\(Au ([0-9.]+) nm, Al ([0-9.]+) nm, Si dead layer ([0-9.]+) µm, Si ([0-9.]+) µm\)/),
              let state = text.firstMatch(of: /relative to ([A-Z][a-z]?); beam ([0-9.]+) keV/) else { return plain }
        func layer(_ number: Substring, _ unit: String) -> String? {
            Double(number).flatMap { $0 > 0 ? String(format: "%g ", $0) + unit : nil }
        }
        let detector = [layer(layers.1, "nm Au"), layer(layers.2, "nm Al"), layer(layers.3, "µm Si dead layer"), layer(layers.4, "µm Si")].compactMap { $0 }
        let beam = Double(state.2).map { String(format: "%g", $0) } ?? String(state.2)
        return "cross sections of Bote and Salvat (2008), fluorescence yields of Krause (1979), generic silicon drift detector "
            + "(\(detector.joined(separator: ", "))) with FFAST absorption coefficients, relative to \(state.1), \(beam) keV"
    }

    /// The pixels that have no composition of their own and why. About the numbers: the picture is drawn from pooled counts and says itself which
    /// of its pixels are empty (`EDXTileDrawing.note`).
    public static func gaps(_ result: EDXQuantificationMaps, masked: Int) -> [String] {
        let failed = result.failures.compactMap { $0 }, few = failed.count(where: isUncounted), all = result.failures.count
        var words: [String] = []
        if few > 0 {
            let pixels = few == 1 ? "pixels has no composition of its own" : "pixels have no composition of their own"
            words.append("\(few) of \(all) \(pixels): fewer than two elements counted, or a net count below 0")
        }
        if let other = failed.first(where: { !isUncounted($0) }) {
            words.append("\(failed.count - few) of \(all) pixels failed: \(other.hasSuffix(".") ? String(other.dropLast()) : other)")
        }
        if masked > 0 { words.append("\(masked) of \(all) pixels left out") }
        return words
    }

    /// How the composition maps were made, one statement each: the factor source, the dose, what became of absorption. The unit is the map's
    /// title's. A figure says what is the same for all its maps once (`EDXFigureContent`).
    public static func words(factorText: String, absorptionText: String, dose: EDXDoseInputs? = nil) -> [String] {
        var words = ["no \u{03C3} for a single pixel"]
        words.append(factorText)
        if let dose, let c = dose.beamCurrentNA, let t = dose.liveTimeSeconds { words.append("\(String(format: "%g", c)) nA, \(String(format: "%g", t)) s") }
        words.append(absorptionText)
        return words
    }

    /// Whether the kit refused a pixel for what was counted in it: fewer than two lines above Cliff-Lorimer's floor, or a net count
    /// below 0. The kit gives only the sentence; `EDXMapsTests` reads both from it, so another wording there fails a test.
    static func isUncounted(_ failure: String) -> Bool {
        failure.contains("at least two lines above the intensity floor") || failure.contains("finite and not negative")
    }
}

// MARK: - The typed k sheet's draft

/// What the typed-k sheet edits before it commits: one row per quantified element, the source line. The sheet reads and writes
/// this; the session gets `entries` only when the draft is complete.
package nonisolated struct EDXTypedKDraft: Equatable, Sendable {
    public struct Row: Equatable, Identifiable, Sendable {
        public var element: String
        package var k: Double?
        /// Relative 1σ in percent; nil takes the method's default (20 %).
        package var sigmaPercent: Double?
        public var id: String { element }
        public init(element: String, k: Double? = nil, sigmaPercent: Double? = nil) { self.element = element; self.k = k; self.sigmaPercent = sigmaPercent }
    }

    public var rows: [Row]
    public var source: String

    /// Starts from what the method already holds for `elements`.
    public init(elements: [String], current: QuantificationMethod) {
        rows = elements.map { e in
            let t = current.typedK.first { $0.element == e }
            return Row(element: e, k: t?.k, sigmaPercent: t?.relativeSigma.map { $0 * 100 })
        }
        source = current.kFactorSource == .typed ? current.kSource : ""
    }

    /// Why Done is disabled; nil when the draft can be committed.
    package var incompleteReason: String? {
        if rows.isEmpty { return "Pick the elements to quantify first." }
        let missing = rows.filter { !(($0.k ?? 0) > 0) || !($0.k ?? 0).isFinite }.map(\.element)
        if !missing.isEmpty { return "Type a positive k for " + missing.joined(separator: ", ") + "." }
        if let bad = rows.first(where: { ($0.sigmaPercent ?? 0) < 0 || !($0.sigmaPercent ?? 0).isFinite }) { return "σ of \(bad.element) must not be negative." }
        if source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Name where the k-factors come from." }
        return nil
    }

    public var isComplete: Bool { incompleteReason == nil }

    public var entries: [QuantificationMethod.TypedK] {
        rows.compactMap { r in r.k.map { QuantificationMethod.TypedK(element: r.element, k: $0, relativeSigma: r.sigmaPercent.map { $0 / 100 }) } }
    }
}

// MARK: - The zeta and cross-section sheet's draft

/// What the factors sheet edits for the zeta and cross-section methods: a factor per quantified element, the dose, the source line.
package nonisolated struct EDXFactorsDraft: Equatable, Sendable {
    public struct Row: Equatable, Identifiable, Sendable {
        public var element: String
        public var value: Double?
        public var id: String { element }
        public init(element: String, value: Double? = nil) { self.element = element; self.value = value }
    }

    public var method: EDXMapMethod
    public var rows: [Row]
    package var beamCurrentNA: Double?
    public var liveTimeSeconds: Double?
    package var probeAreaNm2: Double?
    public var source: String

    /// Starts from what `current` holds for `elements`. `method` is `.zeta` or `.crossSection`.
    public init(method: EDXMapMethod, elements: [String], current: EDXDoseInputs) {
        self.method = method
        let table = method == .zeta ? current.zeta : current.sectionsBarn
        rows = elements.map { Row(element: $0, value: table[$0]) }
        beamCurrentNA = current.beamCurrentNA; liveTimeSeconds = current.liveTimeSeconds; probeAreaNm2 = current.probeAreaNm2
        source = current.source
    }

    /// Why Done is disabled; nil when the draft can be committed.
    package var incompleteReason: String? {
        if rows.isEmpty { return "Pick the elements to quantify first." }
        let missing = rows.filter { !(($0.value ?? 0) > 0) || !($0.value ?? 0).isFinite }.map(\.element)
        if !missing.isEmpty { return "Type a positive \(method.factorName) for " + missing.joined(separator: ", ") + "." }
        if !((beamCurrentNA ?? 0) > 0) { return "Type the beam current." }
        if !((liveTimeSeconds ?? 0) > 0) { return "Type the live time." }
        if method == .crossSection, !((probeAreaNm2 ?? 0) > 0) { return "Type the probe area." }
        if source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Name where the factors come from." }
        return nil
    }

    public var isComplete: Bool { incompleteReason == nil }

    /// `dose` with this draft's factors for its method, the dose and the source written in.
    package func applying(to dose: EDXDoseInputs, date: String) -> EDXDoseInputs {
        var out = dose
        var table = method == .zeta ? out.zeta : out.sectionsBarn
        for r in rows { if let v = r.value { table[r.element] = v } }
        if method == .zeta { out.zeta = table } else { out.sectionsBarn = table }
        out.beamCurrentNA = beamCurrentNA; out.liveTimeSeconds = liveTimeSeconds
        if method == .crossSection { out.probeAreaNm2 = probeAreaNm2 }
        out.source = source.trimmingCharacters(in: .whitespacesAndNewlines)
        out.date = date
        return out
    }
}
