//
//  ZoomKeepsScale.swift
//  Role: a zoomed picture keeps its scale and its place while the pane around it changes size (a divider, a panel, the bottom area).
//

import SwiftUI

extension ZoomPan {
    /// The zoom of a picture whose box went from `old` to `new` because its pane changed size. `zoom` counts from the fit, so an unchanged
    /// zoom in a smaller box draws a smaller picture; here every pixel keeps its size on screen, and the picture's place too, in a pane
    /// that hangs its picture from the top (`LayoutPolicy.pictureAlignment`).
    ///
    /// A picture at its fit stays at its fit, and so does one the pane has outgrown. A box of another shape is another picture and changes
    /// nothing, as does a gesture in flight.
    public func keepingScale(from old: CGSize, to new: CGSize) -> ZoomPan {
        guard zoom > 1, liveZoom == 1, liveOffset == .zero, old != new, Self.isSameShape(old, new) else { return self }
        var kept = ZoomPan()
        let target = Self.clampZoom(zoom * old.height / new.height)
        guard target > 1 else { return kept }
        kept.zoom = target
        // The box hangs from its top edge, so its centre moves by half of what the height changes; the offset takes that back.
        kept.offset = Self.clampedOffset(
            CGSize(width: offset.width, height: offset.height + (old.height - new.height) / 2), zoom: target, in: new)
        return kept
    }

    /// The same width to height within a point's rounding.
    private static func isSameShape(_ a: CGSize, _ b: CGSize) -> Bool {
        guard a.width > 0, a.height > 0, b.width > 0, b.height > 0 else { return false }
        return abs(a.width * b.height - b.width * a.height) <= max(a.width + a.height, b.width + b.height)
    }
}

extension View {
    /// Keeps a zoomed picture's scale while its pane changes size (`ZoomPan.keepingScale`). For a pane with a zoom of its own, beside
    /// `zoomPan` with the same `box`; not for tiles that share one zoom, which count it from each tile's fit.
    public func zoomKeepsScale(_ model: PaneZoomModel, box: CGSize) -> some View {
        onChange(of: box) { old, new in model.update { $0 = $0.keepingScale(from: old, to: new) } }
    }
}
