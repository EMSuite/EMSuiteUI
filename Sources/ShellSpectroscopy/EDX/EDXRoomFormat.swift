//
//  EDXRoomFormat.swift
//  Role: the EDX room's strings and small pure rules, held apart from the views so a test can pin them: counts with a
//        thin-space grouping, the at% cell, the region sentence, the spectrum's automatic window and the colour of an
//        element's map. No SwiftUI.
//

import Foundation
import SpectroCore
import SpectroEDX
import ShellEDXModel

/// The EDX room's own sizes, named once (the chrome's numbers are `LayoutPolicy`'s, a frozen shell file; these belong to the
/// room's content and are the room's explained constants: UI contract rule 4).
public nonisolated enum EDXLayout {
    /// A periodic-table cell is 18 pt tall (the 320-pt inspector holds 18 of them at about 17 pt wide); the gap before the folded rows is 4.
    /// The sheets that type factors: the number fields (k, σ, a factor), the sheet widths.
    package static let kFieldWidth: CGFloat = 90
    package static let sigmaFieldWidth: CGFloat = 70
    package static let factorFieldWidth: CGFloat = 110
    package static let typedKSheetWidth: CGFloat = 380
    package static let factorsSheetWidth: CGFloat = 400
    /// The scale bar's thickness in a figure.
    package static let figureBarThickness: CGFloat = 3
    /// A map's colour bar under its picture in a figure.
    package static let figureColourBarThickness: CGFloat = 8
    /// The particle table sheet's smallest size.
    public static let tableSheetMinimum = CGSize(width: 560, height: 360)
    /// The opening bar.
    public static let openingBarWidth: CGFloat = 260
    /// The lower pane (spectrum and results) is never less than 230 pt, so the maps keep the rest.
    public static let lowerPaneMinimumHeight: CGFloat = 230
    /// The same with the spectrum's line of buttons and, in a narrow window, the switch between the spectrum and the results over it.
    static let touchLowerPaneMinimumHeight: CGFloat = 320
    /// The spectrum needs 280 pt to read; the results table 300, ideally 420, at most 520.
    public static let spectrumMinimumWidth: CGFloat = 280
    public static let resultsWidth: (min: CGFloat, ideal: CGFloat, max: CGFloat) = (300, 420, 520)
}

public nonisolated enum EDXRoomFormat {
    /// The empty room's line, naming the formats the Open panel offers: "Open a spectrum image (.emd, .dm4 or .msa).".
    package static func openPrompt(extensions: [String]) -> String {
        let names = extensions.map { ".\($0)" }
        guard let last = names.last else { return "Open a spectrum image." }
        let list = names.count == 1 ? last : names.dropLast().joined(separator: ", ") + " or " + last
        return "Open a spectrum image (\(list))."
    }
    package static let atPercentRefusedStatus = "Fitted · at% not computed"
    package static let emptyTitle = "No spectrum image open"
    package static let noElementsDetail = "Pick elements in the periodic table, or let Auto ID propose them."

    /// The header's status text, secondary and never a control (design §2.3): "Quantified · live ✓" once the fit follows every change
    /// and gave a composition, "Fitted · at% not computed" when the fit ran but the composition was refused (no success check for
    /// a column of dashes; the results header and the notes say why, Electron-Microscopy-Studio#1027), "Identified" once an element
    /// is picked to quantify, nothing before.
    public static func statusText(quantified: Bool, hasPicks: Bool, atPercentRefused: Bool = false) -> String? {
        if quantified { return atPercentRefused ? atPercentRefusedStatus : "Quantified · live ✓" }
        return hasPicks ? "Identified" : nil
    }

    /// 1234567: a whole count with no grouping separator, whatever the locale, as both apps write whole numbers (#89).
    public static func counts(_ v: Double) -> String {
        guard v.isFinite, v.magnitude < 1e18 else { return "–" }   // past Int is no count a detector holds
        return (v < 0 ? "−" : "") + String(Int(v.rounded().magnitude))
    }

    /// A count on the spectrum's axis, short enough for its margin: "250", "12500", and from a tick step of a thousand on
    /// "150 k", from a million on "2.5 M" (the step decides, so one axis never mixes the forms).
    package static func axisCounts(_ v: Double, step: Double, locale: Locale = .autoupdatingCurrent) -> String {
        guard v.isFinite, v != 0 else { return v == 0 ? "0" : "–" }
        func scaled(_ divisor: Double, _ unit: String) -> String {
            let x = v / divisor
            let places = x == x.rounded() ? 0 : (x * 10 == (x * 10).rounded() ? 1 : 2)
            return Num.fixed(x, places, locale: locale) + "\u{2009}" + unit
        }
        if step >= 1_000_000 * 0.999 || (step >= 100_000 && v >= 1_000_000) { return scaled(1_000_000, "M") }
        if step >= 10_000 * 0.999 { return scaled(1_000, "k") }
        return counts(v)
    }

    /// "12.35 ± 0.56": a value and its 1σ, the σ to two significant digits and the value to the same decimal place.
    package static func plusMinus(_ value: Double, _ sigma: Double, locale: Locale = .autoupdatingCurrent) -> String {
        guard value.isFinite else { return "–" }
        guard sigma.isFinite, sigma > 0 else { return Num.fixed(value, 2, locale: locale) }
        var power = floor(log10(sigma))
        // 0.0996 is 0.10 in two digits, not 0.100: rounding can carry it to the next power of ten.
        if (sigma / pow(10, power - 1)).rounded() >= 100 { power += 1 }
        let places = max(0, min(4, 1 - Int(power)))
        return "\(Num.fixed(value, places, locale: locale)) \u{00B1} \(Num.fixed(sigma, places, locale: locale))"
    }

    /// "208 pixels · 45213 counts": what a region was summed from.
    static func regionSize(pixels: Int, counts total: UInt64) -> String {
        "\(counts(Double(pixels))) \(pixels == 1 ? "pixel" : "pixels") · \(counts(Double(total))) counts"
    }

    /// "Whole map" or "Region · x 10–40, y 5–30 (900 px)".
    public static func region(_ r: EDXRegion, pixels: Int) -> String {
        switch r {
        case .wholeMap: "Whole map · \(counts(Double(pixels))) px"
        case .rectangle(let p): "Region · x \(p.x0)–\(p.x1 - 1), y \(p.y0)–\(p.y1 - 1) · \(counts(Double(pixels))) px"
        case .ellipse(let p): "Ellipse · x \(p.x0)–\(p.x1 - 1), y \(p.y0)–\(p.y1 - 1) · \(counts(Double(pixels))) px"
        case .polygon(let v): "Polygon · \(v.count) vertices · \(counts(Double(pixels))) px"
        case .pool(let p): "\(p.name) · \(p.kind == "group" ? "group" : p.kind == "notIndexed" ? "not indexed" : "phase") pool · \(counts(Double(pixels))) px"
        }
    }

    /// The infobar-sized line under the room's title: the counts in the region.
    package static func spectrumSubtitle(counts total: UInt64, region r: EDXRegion, pixels: Int) -> String {
        "\(counts(Double(total))) counts · " + region(r, pixels: pixels)
    }

    /// The toolbar's display after the file and the room: the grid, what the spectrum sums and what the fit is doing, e.g. "215 × 926 px · 16 090 312 counts · Region 1 · 5 092 px · Quantified".
    @MainActor public static func capsuleDetail(_ session: EDXSession) -> String {
        guard let meta = session.source?.metadata else { return "spectrum image" }
        var parts = [session.isSingleSpectrum ? "single spectrum" : "\(meta.scanWidth) × \(meta.scanHeight) px"]
        parts.append(counts(Double(session.totalCounts)) + " counts")
        if !session.isSingleSpectrum {
            let name = session.resultsName   // the region of these counts and pixels
            parts.append("\(name) · \(session.regionPixels) px")
        }
        let refused = session.fit.map { !$0.hasAbundance } ?? false
        if let status = statusText(quantified: session.quantifyActive && (session.fit != nil || session.isFitting), hasPicks: session.canQuantify, atPercentRefused: refused) {
            parts.append(status)
        }
        return parts.joined(separator: " · ")
    }

    /// "Al Kα, Si Kα" for a hover; the picked elements' lines the spectrum marks.
    public static func lines(_ markers: [EDXMarker]) -> String { markers.map(\.label).joined(separator: ", ") }

    // MARK: Spectrum window

    /// The window a spectrum opens in: from 0 to a little past the highest marked line, or, with none, to where 99.5 % of the
    /// counts lie; never narrower than 2 keV nor wider than the axis (mac4DSTEM's `SpectrumAutoZoom`, simplified).
    package static func autoWindow(plot: EDXPlot, markers: [EDXMarker]) -> ClosedRange<Double> {
        guard plot.energyStep > 0, !plot.data.isEmpty else { return 0...20 }
        let end = plot.energyStart + plot.energyStep * Double(plot.data.count)
        var hi = markers.map(\.energy).max().map { $0 * 1.25 + 0.5 } ?? 0
        if hi == 0 {
            let total = plot.data.reduce(0, +)
            var run = 0.0
            for (i, c) in plot.data.enumerated() {
                run += c
                if run >= 0.995 * total { hi = plot.energyStart + plot.energyStep * Double(i + 1); break }
            }
        }
        hi = min(max(hi, 2), 20, end)
        return max(plot.energyStart, 0)...max(hi, plot.energyStart + 2 * plot.energyStep)
    }

    // MARK: Map colours

    /// A map's hue by atomic number: the golden-angle walk keeps neighbouring elements apart.
    public static func hue(symbol: String) -> Double {
        let z = Double(EDXElements.z(of: symbol) ?? 0)
        return (z * 0.381966).truncatingRemainder(dividingBy: 1)
    }

    /// The colour of a map's hue as the maps draw it at full brightness (saturation 0.85), as sRGB numbers.
    public static func rgb(hue: Double) -> (Double, Double, Double) {
        let h = (hue - floor(hue)) * 6, f = h - Double(Int(h)), v = 1.0, sat = 0.85
        let p = v * (1 - sat), q = v * (1 - sat * f), t = v * (1 - sat * (1 - f))
        switch Int(h) % 6 {
        case 0: return (v, t, p)
        case 1: return (q, v, p)
        case 2: return (p, v, t)
        case 3: return (p, q, v)
        case 4: return (t, p, v)
        default: return (v, p, q)
        }
    }

    // MARK: Fit rows

    package struct FitRow: Identifiable, Equatable {
        public let element: String
        public let line: String
        public let net: String
        /// The reference element of the computed k (its k is 1 by definition).
        package var isReference = false
        package let atPercent: String
        package let wtPercent: String
        /// The wt% as a number, for the accessibility value a UI test reads.
        package let wtValue: Double?
        public let note: String?
        public var id: String { element + "|" + line }
    }

    /// The table of a fit: the quantified elements, fitted area and composition, a failure or a flag in the note.
    package static func fitRows(_ q: PooledQuantification) -> [FitRow] {
        q.rows.map { r in
            var note: [String] = []
            if let f = r.failure { note.append(f) }
            if let n = r.lineNote, r.failure == nil { note.append(n) }
            if r.atBound && r.failure == nil { note.append("held at 0 by the non-negativity bound: not detected, read σ as an upper-limit scale") }
            // Held at 0 the at% would be a measured-looking "0 ± σ": the words stand there instead, and the net keeps the 0 and its σ.
            let isAbsent = r.atBound && r.failure == nil && r.atomicPercent != nil
            return FitRow(element: r.element, line: ElementWindows.label(ofLineID: r.groupID), net: plusMinus(r.net, r.sigma), isReference: r.isReference,
                          atPercent: isAbsent ? notDetected : r.atomicPercent.map { plusMinus($0, r.atomicSigma ?? 0) } ?? "–",
                          wtPercent: isAbsent ? "–" : r.weightPercent.map { plusMinus($0, r.weightSigma ?? 0) } ?? "–",
                          wtValue: isAbsent ? nil : r.weightPercent,
                          note: note.isEmpty ? nil : note.joined(separator: "; "))
        }
    }

    package static let notDetected = "not detected"

    /// A region's at%, with a decimal like the results' (19,0 beside 68,4); an element that was not found says so.
    static func regionPercent(_ v: Double?, locale: Locale = .autoupdatingCurrent) -> String {
        guard let v else { return "–" }
        guard v > 0 else { return notDetected }
        let precision: FloatingPointFormatStyle<Double>.Configuration.Precision = v < 1 ? .significantDigits(2) : .fractionLength(1)
        return v.formatted(.number.locale(locale).grouping(.never).precision(precision))
    }

    /// Below this line energy a foil of usual thickness keeps back a visible share of the X-rays (O Kα is at 0.525 keV).
    private static let softLineKeV = 1.0

    /// What a composition without an absorption correction does not say by itself, or nil when it was corrected or there is none. The
    /// elements on soft lines read low with computed k-factors; typed ones may hold the absorption of the standard they come from.
    static func absorptionCaveat(_ fit: PooledQuantification) -> String? {
        guard fit.hasAbundance else { return nil }
        if case .applied = fit.absorption { return nil }
        let found = fit.rows.filter { $0.failure == nil && !$0.atBound }.compactMap { r in XRayLines.line(r.groupID).map { (element: r.element, keV: $0.energy) } }
        return absorptionCaveat(lines: found, isComputedK: fit.method.kFactorSource == .computed)
    }

    /// The caveat in the few words that the line under the results has room for: "O reads low", or that nothing was corrected.
    static func shortAbsorptionCaveat(_ caveat: String) -> String {
        caveat.split(separator: ":").count > 1 ? String(caveat.prefix { $0 != ":" }) : "Absorption not corrected"
    }

    /// The density beside the fit's quality: "3,58 g/cm³ typed", or that it is only the elements' mean.
    static func densityUsed(_ fit: PooledQuantification, locale: Locale = .autoupdatingCurrent) -> String? {
        guard fit.hasAbundance, let used = fit.absorptionDensity else { return nil }
        return "\(Num.sig(used.gPerCm3, used.source == .typed ? 4 : 3, locale: locale)) g/cm³ \(used.source == .typed ? "typed" : "from the elements")"
    }

    /// The kit's warning that the elements' mean density is wrong for this composition (O as a gas), or nil. It asks for the density, so the
    /// line under the results shows it like the missing correction.
    static func densityCaveat(_ fit: PooledQuantification) -> String? {
        guard fit.hasAbundance, fit.absorptionDensity?.isDoubtful == true else { return nil }
        // In the kit's words, so that the notes do not say it twice; were they changed, the doubt is still said.
        return fit.warnings.first { $0.contains("Type the specimen's density") } ?? "The absorption correction took the elements' mean density. Type the specimen's density"
    }

    /// The same in the words of one line: "Density not typed, using 3,36 g/cm³".
    static func shortDensityCaveat(_ fit: PooledQuantification, locale: Locale = .autoupdatingCurrent) -> String? {
        guard densityCaveat(fit) != nil, let used = fit.absorptionDensity?.gPerCm3 else { return nil }
        return "Density not typed, using \(Num.sig(used, 3, locale: locale)) g/cm³"
    }

    /// What to know before the composition is used, for a line that has room for one: a fit that misses its spectrum first, since then every
    /// number is in doubt. The window's sentence and the line under the results name the same one.
    static func caveat(of fit: PooledQuantification) -> String? {
        misfitCaveat(fit) ?? absorptionCaveat(fit) ?? densityCaveat(fit) ?? unlistedCaveat(fit)
    }

    /// `caveat` as the window's sentence has it: a misfit with what it means for the numbers, its advice stands among the notes of the results.
    static func sentenceCaveat(of fit: PooledQuantification) -> String? {
        let poor = misfitElements(fit)
        guard !poor.isEmpty else { return caveat(of: fit) }
        let names = poor.joined(separator: ", ")
        return "the fit misses the spectrum" + (isMisfitLocal(fit) ? " around \(names) by more than its noise" : " by more than its noise, which concerns \(names)")
            + ": the values can be off by more than their σ"
    }

    /// Lines in the spectrum that no listed element explains, once the check for them has landed ("check running" is no caveat), or that the
    /// check could not run.
    static func unlistedCaveat(_ fit: PooledQuantification) -> String? {
        guard let check = fit.unlistedCheck else { return nil }
        if check.candidates.isEmpty { return check.failure == nil ? nil : check.line }
        // Line intensities alone have no at% to be in doubt; the lines still say that something is missing.
        guard let caveat = fit.abundanceCaveat else { return check.line }
        return (fit.hasAbundance ? "the at% " : "the fit ") + caveat
    }

    /// The good news of the check, for the end of the notes: what it found stands among the notes already, with its numbers.
    static func cleanCheck(_ fit: PooledQuantification) -> String? {
        fit.unlistedCheck.flatMap { $0.candidates.isEmpty && $0.failure == nil ? $0.line : nil }
    }

    /// Everything the fit says about its abundances and its lines, `caveat` first and each thing once.
    static func notes(of fit: PooledQuantification) -> [String] {
        let first = caveat(of: fit)
        var out = first.map { [$0] } ?? []
        // What did not go first is still to be read, in the same order.
        out += [absorptionCaveat(fit), densityCaveat(fit)].compactMap { $0 }.filter { $0 != first }
        if let why = fit.abundanceRefusal, !fit.hasAbundance { out.append("at% not computed: \(why)") }
        if let unlisted = unlistedCaveat(fit) { if unlisted != first { out.append(unlisted) } } else if let caveat = fit.abundanceCaveat { out.append("at% caveat: \(caveat)") }
        return out + fit.warnings.filter { !out.contains($0) }
    }

    /// `caveat` in the few words that the line under the results has room for.
    static func shortCaveat(of fit: PooledQuantification, locale: Locale = .autoupdatingCurrent) -> String? {
        let poor = misfitElements(fit)
        guard poor.isEmpty else { return (isMisfitLocal(fit) ? "Poor fit around " : "Poor fit, affects ") + poor.joined(separator: ", ") }
        return absorptionCaveat(fit).map(shortAbsorptionCaveat) ?? shortDensityCaveat(fit, locale: locale)
            ?? unlistedCaveat(fit).map { _ in
                if let check = fit.unlistedCheck, check.candidates.isEmpty { return "Unlisted lines not checked" }
                // An excess beside a listed line is no element: the kit does not call it one either.
                let elements = fit.unlistedCheck?.elementNames ?? []
                return elements.isEmpty ? "Unexplained excess in the spectrum" : "Unlisted lines: " + elements.joined(separator: ", ")
            }
    }

    /// The kit's warning that the fit misses the spectrum by more than its noise, or nil.
    static func misfitCaveat(_ fit: PooledQuantification) -> String? {
        guard !misfitElements(fit).isEmpty else { return nil }
        // In the kit's words, so that the notes do not say it twice; were they changed, the misfit is still said.
        return fit.warnings.first { $0.contains("the fit misses the spectrum") } ?? "the fit misses the spectrum by more than its noise: look for a missing element"
    }

    /// Whether the fit misses only the channels around those elements' lines, beside a good number for the whole fit; the kit says so in its warning
    /// alone. Otherwise the misfit can lie elsewhere in the spectrum.
    private static func isMisfitLocal(_ fit: PooledQuantification) -> Bool {
        misfitCaveat(fit)?.contains("misses the spectrum around") == true
    }

    /// The elements whose error was enlarged so much that the kit warns of it (SpectroKit, `misfitWarnings`: 1.2 times and more); none without
    /// an at%.
    static func misfitElements(_ fit: PooledQuantification) -> [String] {
        guard fit.hasAbundance else { return [] }
        return fit.rows.filter { $0.failure == nil && $0.misfitFactor >= 1.2 }.map(\.element)
    }

    /// The densest element is osmium with 22.6 g/cm³: a larger number is kg/m³, or a slip.
    package static let densityMaximum = 25.0

    /// What a density entry does: zero and less clear it (nil, no note), a number no specimen has is refused and the note says so.
    package static func density(entered v: Double, locale: Locale = .autoupdatingCurrent) -> (gPerCm3: Double?, refusal: String?) {
        guard v.isFinite, v > 0 else { return (nil, nil) }
        if v <= densityMaximum { return (v, nil) }
        return (nil, "No specimen has a density above \(Num.sig(densityMaximum, 2, locale: locale)) g/cm³: none is used.")
    }

    static func absorptionCaveat(lines: [(element: String, keV: Double)], isComputedK: Bool) -> String {
        let soft = lines.filter { $0.keV < softLineKeV }.map(\.element)
        guard isComputedK, !soft.isEmpty, soft.count < lines.count else { return "Absorption in the specimen is not corrected." }
        return "\(soft.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))) \(soft.count == 1 ? "reads" : "read") low: absorption in the specimen is not corrected."
    }

    /// The lowest upper end of the fitted range the Fit to field takes, keV: below it no line of the table is left to fit.
    package static let fitToMinimumKeV = 0.2

    /// What a Fit to entry does: a value above the minimum is the range's upper end; zero is the default (nil, no note); any other value at or
    /// below the minimum, negative included, is refused, the default kept, and the note says so instead of the field resetting silently.
    package static func fitTo(entered v: Double, locale: Locale = .autoupdatingCurrent) -> (keV: Double?, refusal: String?) {
        guard v.isFinite else { return (nil, nil) }
        if v > fitToMinimumKeV { return (v, nil) }
        if v == 0 { return (nil, nil) }
        return (nil, "Fit to must be above \(Num.sig(fitToMinimumKeV, 2, locale: locale)) keV: the default range is used.")
    }

    /// "Fit quality · χ²ᵣ 1.04 · Pearson": the kit's own text.
    package static func fitQuality(_ q: PooledQuantification) -> String { fitQuality(q.qualityText) }

    /// The kit writes the number with a point; the numbers beside it have the reader's decimal separator.
    static func fitQuality(_ kitText: String, locale: Locale = .autoupdatingCurrent) -> String {
        let t = kitText.replacingOccurrences(of: ".", with: locale.decimalSeparator ?? ".")
        guard t.hasSuffix(")"), let open = t.range(of: " (", options: .backwards) else { return t }
        return String(t[..<open.lowerBound]) + " \u{00B7} " + t[open.upperBound..<t.index(before: t.endIndex)]
    }

    /// The method the results table's at% and wt% come from, in the panel header: "Cliff-Lorimer · computed k" or
    /// "Cliff-Lorimer · k from <source>" (the results table is always Cliff-Lorimer).
    package static func methodCaption(_ m: QuantificationMethod) -> String {
        let source = m.kSource.trimmingCharacters(in: .whitespacesAndNewlines)
        switch m.kFactorSource {
        case .computed: return "Cliff-Lorimer \u{00B7} computed k"
        case .typed: return source.isEmpty ? "Cliff-Lorimer \u{00B7} typed k" : "Cliff-Lorimer \u{00B7} k from \(source)"
        }
    }
}
