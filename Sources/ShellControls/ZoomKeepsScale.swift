//
//  ZoomKeepsScale.swift
//  Role: a zoomed picture keeps its scale, and its place under the pane's top centre, while the pane around it changes size (a divider, a
//        panel, the bottom area).
//

import SwiftUI

nonisolated extension ZoomPan {
    /// The zoom of a picture whose box went from `old` to `new` because its pane changed size. `zoom` counts from the fit, so an unchanged
    /// zoom in a smaller box draws a smaller picture; here every pixel keeps its size on screen, and its place from the pane's top centre, in a
    /// pane that hangs its picture from the top (`LayoutPolicy.pictureAlignment`).
    ///
    /// Two limits come first. Where the largest zoom does not reach that size in the smaller box, the picture shrinks towards the pane's top
    /// centre; and a pan never leaves the pane, so a picture panned to an edge moves with that edge when its pane grows. A picture at its fit
    /// stays at its fit, one the pane has outgrown goes to it, and one smaller than its fit is left alone. A box of another shape is another picture and changes nothing, as does a
    /// gesture in flight.
    public func keepingScale(from old: CGSize, to new: CGSize) -> ZoomPan {
        guard zoom > 1, liveZoom == 1, liveOffset == .zero, old != new, Self.isSameShape(old, new) else { return self }
        var kept = ZoomPan()
        let target = Self.clampZoom(zoom * old.height / new.height)
        guard target > 1 else { return kept }
        kept.zoom = target
        // 1 unless the zoom was clamped. The offset counts from the box's centre, half a box under the pane's top edge.
        let shrink = target * new.height / (zoom * old.height)
        kept.offset = Self.clampedOffset(
            CGSize(width: shrink * offset.width, height: shrink * (offset.height + old.height / 2) - new.height / 2), zoom: target, in: new)
        return kept
    }

    /// The same width to height within a point's rounding; false for a box without a size.
    fileprivate static func isSameShape(_ a: CGSize, _ b: CGSize) -> Bool {
        guard a.width > 0, a.height > 0, b.width > 0, b.height > 0 else { return false }
        return abs(a.width * b.height - b.width * a.height) <= max(a.width + a.height, b.width + b.height)
    }
}

/// Follows one pane through its sizes. It counts every size from the view the person left, not from the size before: a drag that takes the
/// pane through a height where the zoom's or the pan's limit steps in, or shuts it, gives the same view back when it returns. At the fit the
/// count starts afresh: a reset looks no different there, and an old zoom must not land on the next picture.
nonisolated struct ZoomScaleKeeper: Equatable {
    private var left: (view: ZoomPan, box: CGSize)?
    /// What the last size showed; another view means the person has zoomed or panned since.
    private var shown = ZoomPan()

    static func == (a: Self, b: Self) -> Bool { a.left?.view == b.left?.view && a.left?.box == b.left?.box && a.shown == b.shown }

    /// The view to show in `new`, when `current` is shown in `old`.
    mutating func follow(_ current: ZoomPan, from old: CGSize, to new: CGSize) -> ZoomPan {
        if left == nil || current != shown || current.zoom <= 1 {
            left = old.width > 0 && old.height > 0 ? (current, old) : nil
            shown = current
        }
        // Shut to nothing: the view waits for the pane to come back.
        guard new.width > 0, new.height > 0 else { return current }
        guard let left, ZoomPan.isSameShape(left.box, new) else {
            self.left = nil
            return current
        }
        shown = left.view.keepingScale(from: left.box, to: new)
        return shown
    }
}

private struct ZoomKeepsScale: ViewModifier {
    let model: PaneZoomModel
    let box: CGSize
    @State private var keeper = ZoomScaleKeeper()

    func body(content: Content) -> some View {
        content.onChange(of: box) { old, new in model.update { $0 = keeper.follow($0, from: old, to: new) } }
    }
}

extension View {
    /// Keeps a zoomed picture's scale while its pane changes size (`ZoomPan.keepingScale`). For a pane with a zoom of its own, beside
    /// `zoomPan` with the same `box`, that hangs its picture from the top; so not for `ImageViewport(pane:)`, which centres it, nor for tiles
    /// that share one zoom, which count it from each tile's fit.
    public func zoomKeepsScale(_ model: PaneZoomModel, box: CGSize) -> some View {
        modifier(ZoomKeepsScale(model: model, box: box))
    }
}
