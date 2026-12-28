//
//  PadTrayHeights.swift
//  Role: how high the bottom line and the open tray are. The picture is as large as they let it be, so it moves only where a person opens or
//        closes the tray, turns the window or takes another step: never because words or a table under it change.
//

import CoreGraphics
import Foundation

nonisolated struct PadTrayHeights: Equatable {
    /// When a height was measured. An open tray keeps its height until one of these changes.
    struct Moment: Hashable, Sendable {
        /// Hash values: all that counts is that another step or text size has another one.
        private let step, textSize: Int
        private let document: String?
        private let width: CGFloat
        var isOpen: Bool

        init(step: some Hashable, document: String?, width: CGFloat, textSize: some Hashable, isOpen: Bool) {
            self.step = step.hashValue
            self.textSize = textSize.hashValue
            self.document = document
            self.width = width
            self.isOpen = isOpen
        }
    }

    private struct Body: Equatable {
        var height: CGFloat
        var moment: Moment
    }

    /// The line's own height in this step and window: it grows with its words and does not shrink again, so the tools over it stand still.
    private(set) var line = PadMetrics.lineHeight
    private var measuredLine = PadMetrics.lineHeight
    private var startsAgain = false
    private var bodies: [PadTrayTab: Body] = [:]

    static let tabs: CGFloat = 56
    static let bottomPadding: CGFloat = 16
    /// Two rows: a table that is empty when the tray opens can be read when it fills.
    static let leastBody: CGFloat = 88

    // MARK: The line

    mutating func measure(line height: CGFloat) {
        measuredLine = height
        line = max(startsAgain ? PadMetrics.lineHeight : line, height)
        startsAgain = false
    }

    /// Another step, window or text size: the line starts again, at the height it has or, where it is measured only after this, will have.
    mutating func restartLine() {
        line = max(PadMetrics.lineHeight, measuredLine)
        startsAgain = true
    }

    /// Between the line's edge and its words.
    static func linePadding(isLarge: Bool, hasVerbRow: Bool) -> CGFloat { isLarge ? 12 : hasVerbRow ? 10 : 6 }
    /// Above and below the words themselves, so three lines stay clear of the tray's handle.
    static let wordPadding: CGFloat = 2
    /// Between the words and a verb under them.
    static let verbGap: CGFloat = 8

    /// The line the picture makes room for: two rows of words, and the verb's row where it stands under them.
    ///
    /// - Parameters:
    ///   - words: Two rows in the text size of the moment.
    ///   - isLarge: One of the accessibility sizes.
    static func restingLine(words: CGFloat, isLarge: Bool, hasVerbRow: Bool) -> CGFloat {
        let verb = hasVerbRow ? verbGap + PadMetrics.target : 0
        return max(PadMetrics.lineHeight, words + 2 * wordPadding + 2 * linePadding(isLarge: isLarge, hasVerbRow: hasVerbRow) + verb)
    }

    // MARK: The tray

    /// What the tray shows has a height now. While the tray is open only the first one of a moment counts: a table that grows scrolls.
    mutating func measure(_ height: CGFloat, of tab: PadTrayTab, at moment: Moment) {
        if moment.isOpen, bodies[tab]?.moment == moment { return }
        bodies[tab] = Body(height: height, moment: moment)
    }

    /// The tray closed: the next opening measures again.
    mutating func trayClosed() {
        for tab in bodies.keys { bodies[tab]?.moment.isOpen = false }
    }

    /// The height the tray would like under its line; nil for all it may have.
    func body(tab: PadTrayTab, results kind: PadResults, hasTabs: Bool) -> CGFloat? {
        guard tab == .settings || kind == .fitting else { return nil }
        return bodies[tab].map { (hasTabs ? Self.tabs : 0) + max(Self.leastBody, $0.height) + Self.bottomPadding }
    }
}
