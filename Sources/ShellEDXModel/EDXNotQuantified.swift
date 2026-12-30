//
//  EDXNotQuantified.swift
//  Role: the elements a person or Auto ID picked that a fit has no row for, each with the reason. The kit's table lists the quantified elements only, so
//        one that is fitted without a result used to vanish from it without a word (Electron-Microscopy-Studio#1466). The results panel, the CSV and the
//        agent door all say it from here.
//

import Foundation
import SpectroCore
import SpectroEDX

public nonisolated struct EDXNotQuantified: Equatable, Sendable {
    public var symbol: String
    public var reason: String

    /// The picked elements without a row in `fit`, in the order they were picked. `fileBeamEnergy` is the file's beam (keV): the method holds only a typed one.
    /// `needsK` is false where the room gives line intensities only (an SEM spectrum): the lack of a k is no reason there.
    /// `locale`: the reader's, for words on screen; nil keeps the point a file and an agent read.
    package static func elements(of fit: PooledQuantification, fileBeamEnergy: Double?, needsK: Bool = true, locale: Locale? = nil) -> [EDXNotQuantified] {
        let method = fit.method, axis = fit.usedAxis, channels = fit.fit.channels
        let listed = Set(fit.rows.map(\.element))
        let from = axis.energy(ofChannel: channels.lowerBound), to = axis.energy(ofChannel: max(channels.upperBound - 1, channels.lowerBound))
        return method.elements.filter { $0.role != .off && !listed.contains($0.symbol) }.map { e in
            // The kit lists a group for every line the axis and the beam allow. One the fitted range leaves out has the area 0 without being held at the bound.
            let isFitted = fit.fit.groupIDs.indices.contains { i in
                fit.fit.groupIDs[i].hasPrefix(e.symbol + "_") && (fit.fit.values[i] != 0 || fit.fit.atBound[i])
            }
            guard isFitted else { return EDXNotQuantified(symbol: e.symbol, reason: String(format: "no line in the fitted range, %.1f to %.1f keV", locale: locale, from, to)) }
            guard needsK else { return EDXNotQuantified(symbol: e.symbol, reason: "set to fit only") }
            return EDXNotQuantified(symbol: e.symbol, reason: roleReason(e.symbol, method: method, axis: axis, beamEnergy: method.beamEnergyKeV ?? fileBeamEnergy, locale: locale))
        }
    }

    /// Why a fitted element is fit only. A computed k covers K lines only, so Auto ID gives this role to an element without a usable one; else a person did.
    private static func roleReason(_ symbol: String, method: QuantificationMethod, axis: EnergyAxis, beamEnergy: Double?, locale: Locale?) -> String {
        guard method.kFactorSource == .computed,
              EDXCompute.quantifiableKAlpha(of: symbol, axis: axis, beamEnergy: beamEnergy, fitToKeV: method.fitToKeV) == nil else { return "set to fit only" }
        return "fit only: no computed k for L/M lines"
            + EDXCompute.kAlphaShortfall(of: symbol, axis: axis, beamEnergy: beamEnergy, fitToKeV: method.fitToKeV, locale: locale)
    }

    /// One line for all of them, or nil: "Not quantified: Pb (fit only: no computed k for L/M lines; ...), Ga (set to fit only)".
    package static func line(_ all: [EDXNotQuantified]) -> String? {
        all.isEmpty ? nil : "Not quantified: " + all.map { "\($0.symbol) (\($0.reason))" }.joined(separator: ", ")
    }

    /// The names alone, for a place with room for one line, or nil: "Not quantified: Pt, Au, Pb (see the notes)". Every element is named, none is cut off.
    package static func shortLine(_ all: [EDXNotQuantified]) -> String? {
        all.isEmpty ? nil : "Not quantified: " + all.map(\.symbol).joined(separator: ", ") + " (see the notes)"
    }
}
