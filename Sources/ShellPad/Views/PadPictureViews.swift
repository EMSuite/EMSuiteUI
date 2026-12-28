//
//  PadPictureViews.swift
//  Role: what an app builds a picture's view from: the zoomable container at the right place, and the place of a scale bar or a name on it.
//

import ShellControls
import SwiftUI

/// The app's picture in the frame's place, zoomed and moved by the frame's zoom buttons, the touch and the View menu.
///
/// ```swift
/// PadPictureView(context) { zoom in MetalImageView(…) }
///     .padPictureCorner(context) { ScaleBar(…) }
/// ```
///
/// It is `ImageViewport` with the picture's fitted size as its box. A tool's own gestures go in an `overlay` on this view.
public struct PadPictureView<Content: View>: View {
    private let context: PadPictureContext
    private let onHover: ((HoverPhase) -> Void)?
    private let content: (ZoomPan) -> Content

    /// - Parameters:
    ///   - onHover: The pointer over the picture, in points of the fitted picture. Nothing may be only here: a finger has no hover.
    public init(_ context: PadPictureContext, onHover: ((HoverPhase) -> Void)? = nil, @ViewBuilder content: @escaping (ZoomPan) -> Content) {
        self.context = context
        self.onHover = onHover
        self.content = content
    }

    public var body: some View {
        let pane = context.slot.centredPane.offsetBy(dx: -context.slot.cell.minX, dy: -context.slot.cell.minY)
        ImageViewport(context.zoom, box: context.fit.size, pane: pane.size, isCommandTarget: context.isActive, onHover: onHover, content: content)
            .placed(in: pane)
            .frame(width: context.size.width, height: context.size.height, alignment: .topLeading)
    }
}

extension View {
    /// Puts a scale bar, a name or a note into a corner of the picture on this view. It stays on the part that can be seen, clear of the
    /// glass, and takes no touches.
    public func padPictureCorner(_ context: PadPictureContext, _ alignment: Alignment = .bottomLeading,
                                 @ViewBuilder content: @escaping () -> some View) -> some View {
        overlay(alignment: .topLeading) { PadPictureCorner(context: context, alignment: alignment, content: content) }
    }
}

/// A view of its own, so a pinch re-evaluates the corner and not the picture's owner.
private struct PadPictureCorner<Content: View>: View {
    let context: PadPictureContext
    let alignment: Alignment
    let content: () -> Content

    var body: some View {
        content()
            .fixedSize()
            .padding(PadMetrics.cornerInset)
            .placed(in: context.visible, alignment: alignment)
            .allowsHitTesting(false)
    }
}

extension View {
    /// This view at `rect` of a container that starts at its top left corner.
    func placed(in rect: CGRect, alignment: Alignment = .center) -> some View {
        frame(width: max(0, rect.width), height: max(0, rect.height), alignment: alignment)
            .offset(x: rect.minX, y: rect.minY)
    }
}
