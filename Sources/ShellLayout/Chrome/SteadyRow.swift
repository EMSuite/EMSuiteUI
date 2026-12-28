//
//  SteadyRow.swift
//  Role: one row of the centre whose words come and go without moving what is under it: an app's next-step sentence, a notice, a hint.
//

import SwiftUI

/// A row between the toolbar and a room's panes for words that come and go. Its height depends on nothing but `isReserved` and the text
/// size: the words are laid over the row and never measured, so no sentence, however long, and no missing one moves the picture under it.
///
/// ```swift
/// VStack(spacing: 0) {
///     SteadyRow(isReserved: room.hasNextStep) { NextStepLine() }
///     panes
/// }
/// ```
///
/// `isReserved` says that the room has such words at all, not that it has some now: decided by the room and its document, never by the
/// sentence. The words get the row's size and truncate inside it; two lines of `callout` fit.
public struct SteadyRow<Content: View>: View {
    private let isReserved: Bool
    private let content: Content
    /// Follows the text size, so two lines still fit; never the text.
    @ScaledMetric(relativeTo: .callout) private var scaledHeight = LayoutPolicy.steadyRowHeight

    public init(isReserved: Bool, @ViewBuilder content: () -> Content) {
        self.isReserved = isReserved
        self.content = content()
    }

    public var body: some View {
        if isReserved {
            Color.clear
                .frame(maxWidth: .infinity)
                // Small text sizes shrink the metric; a finger still needs the whole target.
                .frame(height: max(scaledHeight, LayoutPolicy.steadyRowHeight))
                .overlay { content.frame(maxWidth: .infinity, maxHeight: .infinity) }
                .clipped()
                .overlay(alignment: .bottom) { Divider() }
        }
    }
}
