//
//  EDXLineBand.swift
//  Role: the energies an element's counts are summed over, for the spectrum to show what a map is made of.
//

import SpectroCore
import SpectroEDX

package nonisolated struct EDXLineBand: Equatable, Sendable {
    package let symbol: String
    /// keV, from the lower edge of the window's first channel to the upper edge of its last; a channel's energy is its middle.
    package let range: ClosedRange<Double>

    /// The signal windows of `windows`; an element without one has no band.
    package static func bands(_ windows: [LineWindow], axis: EnergyAxis) -> [EDXLineBand] {
        windows.compactMap { line in
            guard let signal = line.window?.signal, !signal.isEmpty else { return nil }
            func edge(_ channel: Int) -> Double { axis.offset + (Double(channel) - 0.5) * axis.scale }
            return EDXLineBand(symbol: line.element, range: edge(signal.lowerBound) ... edge(signal.upperBound))
        }
    }
}
