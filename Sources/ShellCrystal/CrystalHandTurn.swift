//
//  CrystalHandTurn.swift
//  Role: one turn of the crystal by hand, from the first finger down to the last one up: a drag tilts (with ⌥ it rotates in the
//        plane), two fingers turning, or a trackpad's rotation, rotate in the plane with the fingers. SwiftUI reports the drag and the
//        rotation side by side for the same two fingers, or cancels the drag when the second one lands, so this says what counts. A
//        finger is never still: its drag counts only from `slop` points on, or a tap and the landing of two fingers would tilt. Plain arithmetic on the orientation, no
//        view: tested on the Mac and on iPad.
//

import CoreGraphics
import simd

nonisolated struct CrystalHandTurn {
    #if os(macOS)
    static let platformSlop = 0.0   // a pointer moves only when it is meant to; `DragGesture` has its own least distance
    #else
    static let platformSlop = 10.0
    #endif

    /// How far a drag goes, in points, before it counts; it is measured from there, so the crystal does not jump.
    let slop: Double

    init(slop: Double = platformSlop) { self.slop = slop }

    private enum Part { case drag, twist }

    /// The orientation shown while the hand is down; nil when it is not.
    private(set) var live: simd_double3x3?
    private var part: Part?
    /// Where the part that counts began.
    private var start = matrix_identity_double3x3
    /// Where the drag that is down began, whether it counts yet or not.
    private var dragOrigin: CGPoint?
    /// The drag's translation when it began to count.
    private var slack = CGSize.zero
    /// The drag that a turn with two fingers took over, known by where it began: ignored for the rest of its life, or the crystal
    /// would jump when the first of the two fingers lifts.
    private var spentDrag: CGPoint?

    /// A drag of `translation` points that began at `origin`, on a crystal whose orientation was `orientation`. The orientation to
    /// show, or nil while the drag does not count.
    mutating func drag(from origin: CGPoint, translation: CGSize, rotatesInPlane: Bool, of orientation: simd_double3x3) -> simd_double3x3? {
        if part == .twist { spentDrag = origin }
        guard origin != spentDrag else { return nil }
        if part == nil {
            dragOrigin = origin
            guard Double(hypot(translation.width, translation.height)) >= slop else { return nil }
            part = .drag
            start = orientation
            slack = slop > 0 ? translation : .zero
        }
        let travelled = SIMD2(Double(translation.width - slack.width), Double(translation.height - slack.height))
        let next = CrystalTurn.turned(start, by: CrystalTurn.drag(translation: travelled, rotatesInPlane: rotatesInPlane))
        live = next
        return next
    }

    /// The fingers have turned by `angle` radians, clockwise on screen, since they landed; the crystal turns by the same angle.
    mutating func twist(by angle: Double, of orientation: simd_double3x3) -> simd_double3x3 {
        if part != .twist {
            // A tilt that is still running stays, and the turn goes on from it. A drag that did not count yet never will.
            if let dragOrigin { spentDrag = dragOrigin }
            start = live ?? orientation
            part = .twist
        }
        let next = CrystalTurn.turned(start, by: CrystalTurn.rotation(angle: -angle, axis: [0, 0, 1]))
        live = next
        return next
    }

    /// The drag ended or the system cancelled it. The final orientation, or nil when the drag did not count.
    mutating func endDrag() -> simd_double3x3? {
        spentDrag = nil
        dragOrigin = nil
        return part == .drag ? finish() : nil
    }

    /// The turn with two fingers ended or was cancelled. The final orientation, or nil when none was running.
    mutating func endTwist() -> simd_double3x3? {
        part == .twist ? finish() : nil
    }

    private mutating func finish() -> simd_double3x3? {
        defer { live = nil; part = nil; dragOrigin = nil; slack = .zero }
        return live.map(CrystalTurn.orthonormalized)
    }
}
