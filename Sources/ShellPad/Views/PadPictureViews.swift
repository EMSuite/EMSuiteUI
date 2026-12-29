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
/// It is `ImageViewport` with the picture's fitted size as its box, so it suits a picture people only look at. Its touches are taken inside
/// `fit`: a picture that is zoomed past it is moved from there. For a picture with tools use a canvas of the app's own over the whole view,
/// which takes one and two fingers itself: an overlay that takes touches keeps the pinch from this view. A double tap fits the picture, as
/// in every `ImageViewport`; zooming in by a double tap is the canvas's.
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
        ImageViewport(context.zoom, box: context.fit.size, pane: context.pane.size, isCommandTarget: context.isActive, onHover: onHover, content: content)
            .placed(in: context.pane)
            .frame(width: context.size.width, height: context.size.height, alignment: .topLeading)
    }
}

extension View {
    /// Puts a scale bar, a name or a note into a corner of the picture on this view. It stays on the part that can be seen, clear of the
    /// glass, and takes no touches. Where that part is too small for it, it is not shown: give a small picture a short bar.
    public func padPictureCorner(_ context: PadPictureContext, _ alignment: Alignment = .bottomLeading,
                                 @ViewBuilder content: @escaping () -> some View) -> some View {
        overlay(alignment: .topLeading) { PadPictureCorner(context: context, alignment: alignment, content: content) }
    }
}

extension View {
    /// Tells the frame which handles of a mark can be taken on this picture, so the zoom buttons never keep a finger from one. In a low window, or
    /// when the picture is zoomed, the buttons can stand on the picture: while a handle is under or near them, or somebody draws, they
    /// fade and let touches through.
    ///
    /// - Parameters:
    ///   - handles: The handles of the selected mark, in the coordinates of the picture's view; none without a selection.
    ///   - isDrawing: Whether a finger or the Pencil draws or drags now.
    public func padHandles(_ handles: [CGPoint], isDrawing: Bool = false, in context: PadPictureContext) -> some View {
        modifier(PadHandlesNotice(marks: PadHeldMarks(handles: handles, isDrawing: isDrawing), picture: context.id, board: context.marks))
    }
}

private struct PadHandlesNotice: ViewModifier {
    let marks: PadHeldMarks
    let picture: PadPicture.ID
    let board: PadMarkBoard
    @State private var owner = PadMarkBoard.Owner()

    func body(content: Content) -> some View {
        content
            .onChange(of: marks, initial: true) { board.set(marks, on: picture, by: owner) }
            // Also when it comes back with the marks it had.
            .onAppear { board.set(marks, on: picture, by: owner) }
            .onDisappear { board.remove(from: picture, by: owner) }
    }
}

/// A view of its own, so a pinch re-evaluates the corner and not the picture's owner.
private struct PadPictureCorner<Content: View>: View {
    let context: PadPictureContext
    let alignment: Alignment
    let content: () -> Content

    var body: some View {
        // Whole on its own picture or not at all: a bar that sticks out onto the next one would measure that.
        ViewThatFits {
            content()
                .fixedSize()
                // At the largest sizes a scale bar would hide a small picture.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .padding(edges, PadMetrics.cornerInset)
            Color.clear.accessibilityHidden(true)
        }
        .placed(in: context.visible, alignment: alignment)
        .allowsHitTesting(false)
    }

    /// The sides of the corner it stands in.
    private var edges: Edge.Set {
        var edges: Edge.Set = []
        if alignment.horizontal == .leading { edges.insert(.leading) }
        if alignment.horizontal == .trailing { edges.insert(.trailing) }
        if alignment.vertical == .top { edges.insert(.top) }
        if alignment.vertical == .bottom { edges.insert(.bottom) }
        return edges
    }
}

extension View {
    /// This view at `rect` of a container that starts at its top left corner.
    func placed(in rect: CGRect, alignment: Alignment = .center) -> some View {
        frame(width: max(0, rect.width), height: max(0, rect.height), alignment: alignment)
            .offset(x: rect.minX, y: rect.minY)
    }
}
