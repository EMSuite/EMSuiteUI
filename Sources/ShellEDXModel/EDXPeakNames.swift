//
//  EDXPeakNames.swift
//  Role: which X-ray line a peak a person points at may be, from SpectroKit's line table: the element picked already before any other, and
//        the lines too near to be told apart. A name, never a pick: Auto ID and the fit decide with the whole spectrum.
//

import Foundation
import SpectroEDX

package nonisolated enum EDXPeakNames {
    package struct Name: Equatable, Sendable, Identifiable {
        package let symbol: String
        /// The line without its element, "Kα".
        package let line: String
        /// keV.
        package let energy: Double
        package let isPicked: Bool
        package var id: String { text }
        package var text: String { symbol + " " + line }
    }

    /// The lines at `energy`, the likeliest first. The first lies within half the detector's line width (FWHM at that energy); the others
    /// within one width, where two peaks run into one. A picked element comes with every line the fit uses, any other element that
    /// Auto ID considers with its alpha lines only, and those above half the beam energy are left out.
    package static func names(at energy: Double, picked: [String], beam: Double?, resolutionMnKaEV: Double = ElementWindows.defaultResolutionMnKaEV,
                              limit: Int = 3) -> [Name] {
        guard energy > 0 else { return [] }
        let width = width(at: energy, resolutionMnKaEV: resolutionMnKaEV)
        let near = XRayLines.all.filter { line in
            guard abs(line.energy - energy) <= width, EDXElements.unavailableReason(symbol: line.element) == nil else { return false }
            if let beam, line.energy > beam { return false }
            if picked.contains(line.element) { return line.weight >= EDXElements.minimumLineWeight }
            if let beam, line.energy > beam / 2 { return false }
            return line.weight >= 1 && !ElementProposer.defaultExcluded.contains(line.element)
        }
        let names = near.map { Name(symbol: $0.element, line: ElementWindows.shortLabel(ofLineID: $0.id), energy: $0.energy, isPicked: picked.contains($0.element)) }
            .sorted { ($0.isPicked ? 0 : 1, abs($0.energy - energy)) < ($1.isPicked ? 0 : 1, abs($1.energy - energy)) }
        guard let first = names.firstIndex(where: { abs($0.energy - energy) <= width / 2 }) else { return [] }
        // An element once: its nearest line.
        var seen: Set<String> = [names[first].symbol], out = [names[first]]
        for name in names where out.count < limit && seen.insert(name.symbol).inserted { out.append(name) }
        return out
    }

    /// The top of the peak a finger means: of the peaks whose tops lie within `reach` keV of `energy`, the nearest. A peak is the highest
    /// channel within half the detector's line width to both sides, and stands above the channels one width away by more than the counting
    /// noise. nil where there is none; the energy is then the finger's own.
    package static func peak(near energy: Double, reach: Double, in plot: EDXPlot, resolutionMnKaEV: Double = ElementWindows.defaultResolutionMnKaEV) -> Double? {
        guard plot.energyStep > 0, reach > 0, !plot.data.isEmpty else { return nil }
        let half = max(Int((width(at: energy, resolutionMnKaEV: resolutionMnKaEV) / plot.energyStep / 2).rounded()), 1)
        let first = max(((energy - reach - plot.energyStart) / plot.energyStep).rounded(.up), Double(2 * half))
        let last = min(((energy + reach - plot.energyStart) / plot.energyStep).rounded(.down), Double(plot.data.count - 1 - 2 * half))
        guard first <= last else { return nil }
        let tops = (Int(first) ... Int(last)).filter { i in
            let height = plot.data[i], side = max(plot.data[i - 2 * half], plot.data[i + 2 * half])
            // Three standard deviations of the difference of two counts.
            guard height - side > 3 * (height + side).squareRoot() else { return false }
            return plot.data[(i - half) ..< i].allSatisfy { $0 < height } && plot.data[(i + 1) ... (i + half)].allSatisfy { $0 <= height }
        }
        return tops.map { plot.energyStart + Double($0) * plot.energyStep }.min { abs($0 - energy) < abs($1 - energy) }
    }

    /// The detector's line width at `energy`, keV. Below some tenths of a keV its law ends; there lines are told apart to a few channels.
    private static func width(at energy: Double, resolutionMnKaEV: Double) -> Double {
        max(XRayLines.fwhm(resolutionMnKaEV: resolutionMnKaEV, atEnergy: energy) ?? 0, 0.04)
    }
}
