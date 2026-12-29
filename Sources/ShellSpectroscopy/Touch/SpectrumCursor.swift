//
//  SpectrumCursor.swift
//  Role: the energy a finger reads on the spectrum: where a tap puts it, when a drag takes hold of it, and its words. No SwiftUI, so
//        tests hold it.
//

import CoreGraphics
import Foundation
import ShellEDXModel

nonisolated enum SpectrumCursor {
    /// How near a drag must begin to move the cursor and not the spectrum, in points.
    static let reach: CGFloat = 24
    /// How far from a peak's top a tap still means the peak, in points.
    static let tapReach: CGFloat = 16
    /// The knob's radius.
    static let knob: CGFloat = 7

    /// The energy under `x` of a plot that begins at `left` and is `width` wide; nil beside the plot.
    static func energy(at x: CGFloat, left: CGFloat, width: CGFloat, window: ClosedRange<Double>) -> Double? {
        guard width > 0, x >= left, x <= left + width else { return nil }
        return window.lowerBound + Double((x - left) / width) * (window.upperBound - window.lowerBound)
    }

    /// As above, a finger that has left the plot staying at its edge.
    static func draggedEnergy(at x: CGFloat, left: CGFloat, width: CGFloat, window: ClosedRange<Double>) -> Double {
        energy(at: min(max(x, left), left + width), left: left, width: width, window: window) ?? window.lowerBound
    }

    static func position(of energy: Double, left: CGFloat, width: CGFloat, window: ClosedRange<Double>) -> CGFloat? {
        let span = window.upperBound - window.lowerBound
        guard span > 0, window.contains(energy) else { return nil }
        return left + CGFloat((energy - window.lowerBound) / span) * width
    }

    /// Whether a drag beginning at `start` moves the cursor: near its line, down to its knob on the plot's bottom edge and no lower, where
    /// the axis' own drag begins.
    static func isHeld(cursor: Double?, start: CGPoint, bottom: CGFloat, left: CGFloat, width: CGFloat, window: ClosedRange<Double>) -> Bool {
        guard start.y <= bottom + knob, let cursor, let x = position(of: cursor, left: left, width: width, window: window) else { return false }
        return abs(x - start.x) <= reach
    }

    /// A fiftieth of the window up or down; from the middle of it when there is no cursor in sight.
    static func stepped(_ cursor: Double?, up: Bool, window: ClosedRange<Double>) -> Double {
        guard let cursor, window.contains(cursor) else { return (window.lowerBound + window.upperBound) / 2 }
        let step = (window.upperBound - window.lowerBound) / 50
        return min(max(cursor + (up ? step : -step), window.lowerBound), window.upperBound)
    }

    /// "1.487 keV" and "3582 counts" of the channel nearest to the energy; nil outside the spectrum.
    /// `name`: whose spectrum it is, said beside a marked pixel, or the counts would be read as the pixel's.
    static func reading(at energy: Double, in plot: EDXPlot, of name: String? = nil) -> (energy: String, counts: String)? {
        channel(at: energy, in: plot).map { ("\(Num.sig(energy, 4)) keV", "\(EDXRoomFormat.counts(plot.data[$0])) counts" + (name.map { ", " + $0 } ?? "")) }
    }

    /// The channel nearest to the energy; nil outside the spectrum.
    static func channel(at energy: Double, in plot: EDXPlot) -> Int? {
        guard plot.energyStep > 0 else { return nil }
        let channel = ((energy - plot.energyStart) / plot.energyStep).rounded()
        return channel >= 0 && channel < Double(plot.data.count) ? Int(channel) : nil
    }
}
