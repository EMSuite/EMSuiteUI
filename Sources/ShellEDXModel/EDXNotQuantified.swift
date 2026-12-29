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

    /// The picked elements without a row in `fit`, in the order they were picked.
    public static func elements(of fit: PooledQuantification) -> [EDXNotQuantified] {
        let method = fit.method
        let listed = Set(fit.rows.map(\.element))
        return method.elements.filter { $0.role != .off && !listed.contains($0.symbol) }.map { e in
            EDXNotQuantified(symbol: e.symbol, reason: reason(e.symbol, method: method, axis: fit.usedAxis,
                                                              isFitted: fit.fit.groupIDs.contains { $0.hasPrefix(e.symbol + "_") }))
        }
    }

    private static func reason(_ symbol: String, method: QuantificationMethod, axis: EnergyAxis, isFitted: Bool) -> String {
        guard isFitted else { return "no line in the fitted range" }
        // A computed k covers K lines only: Auto ID picks such an element as Fit only, and choosing Quantify for it by hand gives no at% either.
        if method.kFactorSource == .computed,
           EDXCompute.quantifiableKAlpha(of: symbol, axis: axis, beamEnergy: method.beamEnergyKeV, fitToKeV: method.fitToKeV) == nil {
            return "fit only: no computed k for L/M lines"
                + EDXCompute.kAlphaShortfall(of: symbol, axis: axis, beamEnergy: method.beamEnergyKeV, fitToKeV: method.fitToKeV)
        }
        return "set to fit only"
    }

    /// One line for all of them, or nil: "Not quantified: Pb (fit only: no computed k for L/M lines; ...), Ga (set to fit only)".
    public static func line(of fit: PooledQuantification) -> String? {
        let all = elements(of: fit)
        return all.isEmpty ? nil : "Not quantified: " + all.map { "\($0.symbol) (\($0.reason))" }.joined(separator: ", ")
    }
}
