//
//  CanvasEvent.swift
//  Role: what a finger, the Pencil or a pointer reports, as plain values. The canvas knows nothing else about its input, so tests and the
//        debug playback (`CanvasSeries`) drive it exactly as the system's touches do.
//

import CoreGraphics
import Foundation

public nonisolated struct CanvasContact: Equatable, Sendable {
    public enum Source: Sendable { case finger, pencil, pointer }

    public var id: Int
    public var source: Source
    /// In the pane's points.
    public var location: CGPoint
    public var time: TimeInterval
    /// 0 to 1. A mark measures the picture, so neither pressure nor tilt changes it; they are here for a tool that draws with them.
    public var pressure: CGFloat
    /// The Pencil's angle to the glass in radians: 0 lies flat, half of pi stands upright.
    public var altitude: CGFloat
    /// Set when the system estimated something here and will send the measured values later under this number.
    public var estimate: Int?

    public init(id: Int, source: Source, location: CGPoint, time: TimeInterval = 0, pressure: CGFloat = 0, altitude: CGFloat = .pi / 2,
                estimate: Int? = nil) {
        self.id = id
        self.source = source
        self.location = location
        self.time = time
        self.pressure = pressure
        self.altitude = altitude
        self.estimate = estimate
    }
}

/// A pointer or the Pencil over the glass, touching nothing.
public nonisolated struct CanvasHover: Equatable, Sendable {
    public var source: CanvasContact.Source
    /// In the pane's points.
    public var location: CGPoint
    /// 0 at the glass, 1 where the iPad just notices the Pencil.
    public var height: CGFloat

    public init(source: CanvasContact.Source, location: CGPoint, height: CGFloat = 0) {
        self.source = source
        self.location = location
        self.height = height
    }
}

/// A double tap on the Pencil or a squeeze of it, with what the person chose for it in Settings > Apple Pencil.
public nonisolated struct CanvasPencilPress: Equatable, Sendable {
    public enum Kind: Sendable { case doubleTap, squeeze }
    public enum Wish: Sendable {
        /// Nothing, or a shortcut the system runs itself.
        case nothing
        case previousTool
        case eraser
        /// A palette of tools or colours.
        case palette
    }

    public var kind: Kind
    public var wish: Wish
    /// The Pencil's place over the pane in points, where the iPad feels it.
    public var location: CGPoint?

    public init(_ kind: Kind, wish: Wish, location: CGPoint? = nil) {
        self.kind = kind
        self.wish = wish
        self.location = location
    }
}

public nonisolated enum CanvasEvent: Equatable, Sendable {
    case began(CanvasContact)
    case moved(CanvasContact)
    case ended(CanvasContact)
    /// The system took the touch away.
    case cancelled(CanvasContact)
    /// Measured values for an earlier estimate, found by `CanvasContact.estimate`.
    case corrected(CanvasContact)
    /// Nil when the pointer or the Pencil has left.
    case hovered(CanvasHover?)
    case pressed(CanvasPencilPress)
}
