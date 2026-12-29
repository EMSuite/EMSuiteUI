//
//  CanvasSeries.swift
//  Role: made-up touches a hand and a Pencil could make, each with the marks it must leave. The Simulator plays fingers only, so the
//        Pencil is checked with these: the tests run every one, and a debug build plays one on screen (`playsCanvasSeries(on:)`).
//

import CoreGraphics
import Foundation
import SwiftUI

public nonisolated enum CanvasSeries: String, CaseIterable, Sendable {
    /// A plain stroke whose pressure and tilt run from least to most.
    case stroke
    /// The same way with one finger, which shows the loupe.
    case finger
    /// The hand lies on the glass before the Pencil lands, and stays.
    case handBefore
    case handDuring
    /// The hand lands as the Pencil lifts.
    case handAfter
    /// The system cancels a finger while the Pencil draws, and the Pencil goes on.
    case cancelledFinger
    /// Two fingers zoom while the Pencil rests, then it goes on.
    case zoomUnderPencil
    /// The first arm of an angle in one stroke, then a tap for its other end.
    case angle
    /// Two fingers zoom while the Pencil goes on drawing: every step of one falls between two of the other.
    case zoomWhileDrawing
    /// A double tap puts the tool down, a second takes it up again, and the Pencil draws.
    case doubleTap
    /// A squeeze asks for the tools beside the Pencil; the squeezes of the hand while it draws ask for nothing.
    case squeeze
    /// The first point was estimated and is corrected 20 points away.
    case correction
    /// The Pencil comes near and leaves without touching.
    case hover
    /// The stroke ends beside the picture.
    case liftOutside
    /// The system cancels the Pencil itself.
    case cancelledPencil

    /// The tool the series is drawn with.
    public var tool: CanvasShape { self == .angle ? .angle : .line }

    /// How many marks it leaves.
    public var marks: Int { self == .hover || self == .cancelledPencil ? 0 : 1 }

    /// The events with the pause before each, in seconds, for a pane of this size.
    public func events(in pane: CGSize) -> [(pause: TimeInterval, event: CanvasEvent)] {
        let path = Self.path(in: pane)
        let last = path[path.count - 1]
        let strokes = path.dropFirst().map { CanvasEvent.moved($0) }
        let half = strokes.count / 2
        let hand = Self.finger(1, 0.62, 0.72, pane)
        let slid = Self.finger(1, 0.66, 0.75, pane)
        let events: [CanvasEvent]
        switch self {
        case .stroke:
            events = [.began(path[0])] + strokes + [.ended(last)]
        case .finger:
            let steps = path.map { CanvasContact(id: 1, source: .finger, location: $0.location, time: $0.time) }
            events = [.began(steps[0])] + steps.dropFirst().map { .moved($0) } + [.ended(steps[steps.count - 1])]
        case .handBefore:
            events = [.began(hand), .moved(slid), .began(path[0])] + strokes + [.moved(hand), .ended(last), .moved(slid), .ended(slid)]
        case .handDuring:
            events = [.began(path[0])] + strokes.prefix(half) + [.began(hand), .moved(slid)] + strokes.suffix(from: strokes.startIndex + half)
                + [.ended(slid), .ended(last)]
        case .handAfter:
            // A hand that lands after the stroke is a finger like any other: a tap that comes to nothing.
            events = [.began(path[0])] + strokes + [.ended(last), .began(hand), .ended(hand)]
        case .cancelledFinger:
            events = [.began(path[0]), .began(hand)] + strokes.prefix(half) + [.cancelled(slid)] + strokes.suffix(from: strokes.startIndex + half) + [.ended(last)]
        case .zoomUnderPencil:
            let (a, b) = (Self.finger(1, 0.55, 0.6, pane), Self.finger(2, 0.65, 0.6, pane))
            let spread = (1...10).flatMap { step -> [CanvasEvent] in
                let t = CGFloat(step) / 10
                return [.moved(Self.finger(1, 0.55 - 0.06 * t, 0.6, pane)), .moved(Self.finger(2, 0.65 + 0.06 * t, 0.6, pane))]
            }
            events = [.began(path[0])] + strokes.prefix(half) + [.began(a), .began(b)] + spread
                + [.ended(Self.finger(1, 0.49, 0.6, pane)), .ended(Self.finger(2, 0.71, 0.6, pane))]
                + strokes.suffix(from: strokes.startIndex + half) + [.ended(last)]
        case .angle:
            let tap = CanvasContact(id: 100, source: .pencil, location: Self.tap(in: pane), pressure: 0.3)
            events = [.began(path[0])] + strokes + [.ended(last), .began(tap), .ended(tap)]
        case .zoomWhileDrawing:
            // The fingers land after the first sixth of the way and lift before the last.
            let steps = Array(strokes)
            let moves = (4..<20).flatMap { step -> [CanvasEvent] in
                let t = CGFloat(step - 3) / 16
                return [.moved(Self.finger(1, 0.55 - 0.06 * t, 0.6, pane)), steps[step], .moved(Self.finger(2, 0.65 + 0.06 * t, 0.6, pane))]
            }
            events = [.began(path[0])] + steps[..<4] + [.began(Self.finger(1, 0.55, 0.6, pane)), .began(Self.finger(2, 0.65, 0.6, pane))] + moves
                + [.ended(Self.finger(1, 0.49, 0.6, pane)), .ended(Self.finger(2, 0.71, 0.6, pane))] + steps[20...] + [.ended(last)]
        case .doubleTap:
            let press = CanvasEvent.pressed(CanvasPencilPress(.doubleTap, wish: .eraser))
            events = [press, press, .began(path[0])] + strokes + [.ended(last)]
        case .squeeze:
            let press = CanvasEvent.pressed(CanvasPencilPress(.squeeze, wish: .palette, location: path[0].location))
            let toolPress = CanvasEvent.pressed(CanvasPencilPress(.squeeze, wish: .eraser))
            events = [press, .began(path[0])] + strokes.prefix(half) + [press, toolPress] + strokes.suffix(from: strokes.startIndex + half) + [.ended(last)]
        case .correction:
            var first = path[0]
            first.location.x -= 20
            first.estimate = 7
            var measured = path[0]
            measured.estimate = 7
            events = [.began(first)] + strokes.prefix(half) + [.corrected(measured)] + strokes.suffix(from: strokes.startIndex + half) + [.ended(last)]
        case .hover:
            events = path.map { .hovered(CanvasHover(source: .pencil, location: $0.location, height: 1 - $0.pressure)) } + [.hovered(nil)]
        case .liftOutside:
            var outside = last
            outside.location = CGPoint(x: pane.width * 1.2, y: pane.height * 0.45)
            events = [.began(path[0])] + strokes + [.moved(outside), .ended(outside)]
        case .cancelledPencil:
            events = [.began(path[0])] + strokes + [.cancelled(last)]
        }
        return events.map { (1.0 / 30, $0) }
    }

    /// Where the Pencil lands and lifts, in the pane's points.
    static func ends(in pane: CGSize) -> (start: CGPoint, end: CGPoint) {
        (CGPoint(x: pane.width * 0.3, y: pane.height * 0.35), CGPoint(x: pane.width * 0.6, y: pane.height * 0.45))
    }

    /// Where the angle's other end is set.
    static func tap(in pane: CGSize) -> CGPoint { CGPoint(x: pane.width * 0.45, y: pane.height * 0.62) }

    /// The Pencil's way: pressure from nothing to full, from lying almost flat to upright.
    private static func path(in pane: CGSize) -> [CanvasContact] {
        let (start, end) = ends(in: pane)
        return (0...24).map { step in
            let t = CGFloat(step) / 24
            return CanvasContact(id: 99, source: .pencil, location: CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t),
                                 time: Double(step) / 30, pressure: t, altitude: 0.1 + (.pi / 2 - 0.1) * t)
        }
    }

    private static func finger(_ id: Int, _ x: CGFloat, _ y: CGFloat, _ pane: CGSize) -> CanvasContact {
        CanvasContact(id: id, source: .finger, location: CGPoint(x: pane.width * x, y: pane.height * y))
    }
}

#if DEBUG
extension View {
    /// Plays the series named by the launch argument `-canvas.play <name>` once the canvas is on screen.
    /// `-canvas.playUntil <share>` stops there, 0 to 1, so that a picture shows the middle of a gesture.
    public func playsCanvasSeries(on model: CanvasModel) -> some View {
        task {
            guard let name = UserDefaults.standard.string(forKey: "canvas.play"), let series = CanvasSeries(rawValue: name) else { return }
            try? await Task.sleep(for: .seconds(1))
            model.tool = series.tool
            let events = series.events(in: model.pane)
            let share = UserDefaults.standard.object(forKey: "canvas.playUntil") == nil ? 1 : UserDefaults.standard.double(forKey: "canvas.playUntil")
            for step in events.prefix(Int((Double(events.count) * share).rounded())) {
                try? await Task.sleep(for: .seconds(step.pause))
                if Task.isCancelled { return }
                model.handle(step.event)
            }
        }
    }
}
#endif
