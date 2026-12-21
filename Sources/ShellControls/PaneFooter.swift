import SwiftUI

// MARK: - Pane footer

/// The bottom overlay row of an image pane: the scale bar at the leading edge,
/// the colour legend at the trailing edge.
///
/// On a tall, narrow pane there is not enough width for both: the legend is
/// 146pt wide before its label, and the bar is quantized to ~70pt of *drawn*
/// length plus its own caption, so a collision is a property of the width of
/// the **drawn image box** — `LayoutPolicy.fitted(in:aspect:)`, which this
/// overlay sits inside — and NOT of the pane. For a square pattern in a pane
/// taller than it is wide the two coincide; for a rotated tall-narrow scan
/// the box stays narrow at any divider position, so that pane is stacked
/// always and correctly.
///
/// Side by side while both ideal widths fit, stacked otherwise (`PaneFooterLayout`), which keeps the wide case pixel-identical to what
/// shipped and makes the narrow case legible instead of overlapping. One layout over the same two views, not a `ViewThatFits` of two
/// arrangements: there each arrangement held its own copy of the views, so a width flip (a zoom changes the bar's length) swapped copies
/// and the legend chip's open popover closed (MacEMUI#158).
///
/// In a pane with zoom buttons (`pictureZoomControl`) the view the buttons would cover moves above them; a picture box that ends
/// above or beside the buttons moves nothing.
public struct PaneFooter<Leading: View, Trailing: View>: View {
    private let leading: Leading
    private let trailing: Trailing
    private static var padding: CGFloat { 8 }
    @Environment(\.pictureZoomControlFrame) private var zoomControl
    /// The footer's own frame in the zoom buttons' pane, kept only where there are buttons.
    @State private var frame: CGRect?

    public init(@ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.leading = leading()
        self.trailing = trailing()
    }

    public var body: some View {
        PaneFooterLayout(obstacle: obstacle) {
            HStack(alignment: .bottom, spacing: 8) { leading }
            HStack(spacing: 0) { trailing }
        }
        .padding(Self.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .onGeometryChange(for: CGRect?.self) { [hasButtons = zoomControl != nil] proxy in
            hasButtons ? proxy.frame(in: .named(PictureZoomSpace.name)) : nil
        } action: { frame = $0 }
    }

    /// The buttons' frame from the footer's bottom-left corner, y negative upward.
    private var obstacle: CGRect? {
        guard let zoomControl, let frame else { return nil }
        return zoomControl.offsetBy(dx: -(frame.minX + Self.padding), dy: -(frame.maxY - Self.padding))
    }
}

/// The footer's two views, leading then trailing. Side by side (bottoms aligned, the leading at the left, the trailing at the right, at
/// least `spacing` apart) when their ideal widths fit the width offered; else stacked, the trailing above at the right, `stackSpacing`
/// above the leading at the left: the legend is the taller, fixed-width block, so stacking it on top keeps the bar against the pane's
/// bottom-left corner where it sits in the wide case.
struct PaneFooterLayout: Layout {
    static let spacing: CGFloat = 8
    static let stackSpacing: CGFloat = 6

    /// What the views keep clear of, from the footer's bottom-left corner, y negative upward; nil for nothing.
    var obstacle: CGRect?

    /// Where each view goes in a footer `width` wide (nil: the views' own width) for views of ideal sizes `leading` and `trailing`:
    /// the footer's size and each view's origin (top-left). Pure, so a test holds it.
    struct Placement: Equatable {
        var size: CGSize
        var leading: CGPoint
        var trailing: CGPoint
        var stacked: Bool
    }

    static func placement(width: CGFloat?, leading l: CGSize, trailing t: CGSize) -> Placement {
        let sideWidth = l.width + spacing + t.width
        let available = width.flatMap { $0.isFinite ? $0 : nil }
        if available.map({ sideWidth <= $0 }) ?? true {
            let w = available ?? sideWidth, h = max(l.height, t.height)
            return Placement(size: CGSize(width: w, height: h), leading: CGPoint(x: 0, y: h - l.height),
                             trailing: CGPoint(x: w - t.width, y: h - t.height), stacked: false)
        }
        let w = available ?? max(l.width, t.width), h = t.height + stackSpacing + l.height
        return Placement(size: CGSize(width: w, height: h), leading: CGPoint(x: 0, y: t.height + stackSpacing),
                         trailing: CGPoint(x: w - t.width, y: 0), stacked: true)
    }

    /// `p` with each view that would meet `obstacle` (from the footer's bottom-left corner) moved to just above it, and the trailing
    /// view above the leading one if that brings them together. The footer keeps its size: a view moved up draws above its top.
    static func clearing(_ p: Placement, leading l: CGSize, trailing t: CGSize, obstacle: CGRect?) -> Placement {
        guard let obstacle else { return p }
        var p = p
        let blocked = obstacle.offsetBy(dx: 0, dy: p.size.height)
        func cleared(_ origin: CGPoint, _ size: CGSize) -> CGPoint {
            guard size.width > 0, size.height > 0,
                  CGRect(origin: origin, size: size).insetBy(dx: -spacing, dy: -spacing).intersects(blocked) else { return origin }
            return CGPoint(x: origin.x, y: min(origin.y, blocked.minY - spacing - size.height))
        }
        p.leading = cleared(p.leading, l)
        p.trailing = cleared(p.trailing, t)
        if l.width > 0, t.width > 0, CGRect(origin: p.leading, size: l).intersects(CGRect(origin: p.trailing, size: t)) {
            p.trailing.y = p.leading.y - stackSpacing - t.height
        }
        return p
    }

    private func ideal(_ subviews: Subviews, _ index: Int) -> CGSize {
        subviews.indices.contains(index) ? subviews[index].sizeThatFits(.unspecified) : .zero
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        Self.placement(width: proposal.width, leading: ideal(subviews, 0), trailing: ideal(subviews, 1)).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let l = ideal(subviews, 0), t = ideal(subviews, 1)
        let p = Self.clearing(Self.placement(width: bounds.width, leading: l, trailing: t), leading: l, trailing: t, obstacle: obstacle)
        let origin = CGPoint(x: bounds.minX, y: bounds.maxY - p.size.height)
        if subviews.indices.contains(0) {
            subviews[0].place(at: CGPoint(x: origin.x + p.leading.x, y: origin.y + p.leading.y), proposal: ProposedViewSize(l))
        }
        if subviews.indices.contains(1) {
            subviews[1].place(at: CGPoint(x: origin.x + p.trailing.x, y: origin.y + p.trailing.y), proposal: ProposedViewSize(t))
        }
    }
}
