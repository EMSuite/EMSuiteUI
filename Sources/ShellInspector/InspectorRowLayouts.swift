//
//  InspectorRowLayouts.swift
//  Role: how a legible row (`InspectorLegibility.high`) puts its label, its control and its slider: on one line while they fit, else one under
//        the other. One layout for every width and text size: the views stay the same ones, so a number that is being typed, the focus and
//        an open help text outlive the change. `ViewThatFits` or an `if` would make them anew.
//

import SwiftUI

/// A label and its control, on one baseline or the control under the label, at the trailing edge.
nonisolated struct InspectorLabelPair {
    static let gap: CGFloat = 12
    static let lineSpacing: CGFloat = 4

    let label: LayoutSubview
    let control: LayoutSubview
    /// Whether a control that is too wide is compressed first, as in the Mac's rows (a menu shortens its words), and goes under the label only
    /// where even that does not fit.
    let compresses: Bool

    /// Pure, so a test holds it.
    static func fits(label: CGFloat, control: CGFloat, width: CGFloat?) -> Bool {
        guard let width, width.isFinite else { return true }
        return label + gap + control <= width
    }

    var labelWidth: CGFloat { label.sizeThatFits(.unspecified).width }
    var controlWidth: CGFloat { control.sizeThatFits(.unspecified).width }
    var ownWidth: CGFloat { labelWidth + Self.gap + controlWidth }

    func isOneLine(in width: CGFloat) -> Bool {
        if Self.fits(label: labelWidth, control: controlWidth, width: width) { return true }
        let left = width - labelWidth - Self.gap
        return compresses && left > 0 && control.sizeThatFits(ProposedViewSize(width: left, height: nil)).width <= left + 0.5
    }

    func height(in width: CGFloat) -> CGFloat {
        if isOneLine(in: width) { return line(in: width).height }
        let inner = ProposedViewSize(width: width, height: nil)
        return label.sizeThatFits(inner).height + Self.lineSpacing + control.sizeThatFits(inner).height
    }

    func place(at origin: CGPoint, width: CGFloat) {
        let right = origin.x + width
        if isOneLine(in: width) {
            let line = line(in: width)
            label.place(at: CGPoint(x: origin.x, y: origin.y + line.labelTop), proposal: .unspecified)
            control.place(at: CGPoint(x: right, y: origin.y + line.controlTop), anchor: .topTrailing, proposal: line.control)
        } else {
            let inner = ProposedViewSize(width: width, height: nil)
            label.place(at: origin, proposal: inner)
            control.place(at: CGPoint(x: right, y: origin.y + label.sizeThatFits(inner).height + Self.lineSpacing), anchor: .topTrailing, proposal: inner)
        }
    }

    private struct Line {
        var height, labelTop, controlTop: CGFloat
        var control: ProposedViewSize
    }

    private func line(in width: CGFloat) -> Line {
        let left = ProposedViewSize(width: max(0, width - labelWidth - Self.gap), height: nil)
        let first = label.dimensions(in: .unspecified), second = control.dimensions(in: left)
        let baseline = max(first[VerticalAlignment.firstTextBaseline], second[VerticalAlignment.firstTextBaseline])
        let labelTop = baseline - first[VerticalAlignment.firstTextBaseline], controlTop = baseline - second[VerticalAlignment.firstTextBaseline]
        return Line(height: max(labelTop + first.height, controlTop + second.height), labelTop: labelTop, controlTop: controlTop, control: left)
    }
}

nonisolated extension ProposedViewSize {
    /// The proposed width where there is one, else the row's own.
    fileprivate func rowWidth(own: CGFloat) -> CGFloat {
        guard let width, width.isFinite else { return own }
        return max(0, width)
    }
}

/// A row: its label and its control, in this order.
struct InspectorLabelLayout: Layout {
    let compresses: Bool
    /// Above and below the two when they stand one above the other.
    let padding: CGFloat

    private func pair(_ subviews: Subviews) -> InspectorLabelPair { InspectorLabelPair(label: subviews[0], control: subviews[1], compresses: compresses) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let pair = pair(subviews), width = proposal.rowWidth(own: pair.ownWidth)
        return CGSize(width: width, height: pair.height(in: width) + (pair.isOneLine(in: width) ? 0 : 2 * padding))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let pair = pair(subviews)
        pair.place(at: CGPoint(x: bounds.minX, y: bounds.midY - pair.height(in: bounds.width) / 2), width: bounds.width)
    }
}

/// The adjustment row: its label, its slider and its value, in this order. All on one line where that is asked for and leaves the slider its
/// least width, else the slider under the other two.
struct InspectorSliderLayout: Layout {
    static let leastSlider: CGFloat = 80

    let isOneLine: Bool
    /// Above and below the rows when there are two or three.
    let padding: CGFloat

    /// The slider's width between the two, nil where it goes under them. Pure, so a test holds it.
    static func slider(label: CGFloat, value: CGFloat, width: CGFloat) -> CGFloat? {
        let left = width - label - value - 2 * InspectorLabelPair.gap
        return left >= leastSlider ? left : nil
    }

    private func pair(_ subviews: Subviews) -> InspectorLabelPair { InspectorLabelPair(label: subviews[0], control: subviews[2], compresses: false) }

    private func slider(beside pair: InspectorLabelPair, width: CGFloat) -> CGFloat? {
        isOneLine ? Self.slider(label: pair.labelWidth, value: pair.controlWidth, width: width) : nil
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 3 else { return .zero }
        let pair = pair(subviews), width = proposal.rowWidth(own: pair.ownWidth + Self.leastSlider + InspectorLabelPair.gap)
        if let slider = slider(beside: pair, width: width) {
            let heights = [pair.label.sizeThatFits(.unspecified), subviews[1].sizeThatFits(ProposedViewSize(width: slider, height: nil)),
                           pair.control.sizeThatFits(.unspecified)].map(\.height)
            return CGSize(width: width, height: heights.max() ?? 0)
        }
        let under = subviews[1].sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        return CGSize(width: width, height: pair.height(in: width) + InspectorLabelPair.lineSpacing + under + 2 * padding)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let pair = pair(subviews)
        if let slider = slider(beside: pair, width: bounds.width) {
            pair.label.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: .unspecified)
            subviews[1].place(at: CGPoint(x: bounds.minX + pair.labelWidth + InspectorLabelPair.gap, y: bounds.midY), anchor: .leading,
                              proposal: ProposedViewSize(width: slider, height: nil))
            pair.control.place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: .unspecified)
        } else {
            let top = bounds.minY + padding
            pair.place(at: CGPoint(x: bounds.minX, y: top), width: bounds.width)
            subviews[1].place(at: CGPoint(x: bounds.minX, y: top + pair.height(in: bounds.width) + InspectorLabelPair.lineSpacing),
                              proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}
