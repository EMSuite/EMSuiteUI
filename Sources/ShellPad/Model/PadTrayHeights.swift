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
        fileprivate(set) var isOpen: Bool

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

    /// The line's own height in this step and window: it grows with its words and does not shrink again before its verb comes or goes, so the
    /// tools over it stand still.
    private(set) var line = PadMetrics.lineHeight
    /// Whether the line had a verb when it was measured; nil before that.
    private(set) var lineHasVerb: Bool?
    private var lineMoment: Moment?
    private var bodies: [PadTrayTab: Body] = [:]

    /// The tray's two tabs with the gap under them, where the system draws them.
    static let tabs: CGFloat = 56
    /// The same drawn by the frame at the accessibility sizes, where the system's tabs keep their small words: `row` is one row of body text.
    static func largeTabs(row: CGFloat) -> CGFloat { max(PadMetrics.target, min(largestTabRow, row) + 12) + tabGap }
    static let tabGap: CGFloat = 12
    /// The row of the largest text the tabs have, 40 pt, as the headline's.
    private static let largestTabRow: CGFloat = 48
    static let bottomPadding: CGFloat = 16

    /// A plot under the sentence's words, which have to share `height`: it keeps the least it can be read at, and then the two scroll. Without
    /// words it has all there is.
    static func plot(in height: CGFloat, under words: CGFloat) -> CGFloat { words > 0 ? max(PadMetrics.leastPlotHeight, height - words) : max(0, height) }
    /// Two rows: a table that is empty when the tray opens can be read when it fills.
    static let leastBody: CGFloat = 88

    // MARK: The line

    mutating func measure(line height: CGFloat, hasVerb: Bool, at moment: Moment) {
        // Opening the tray is no new start.
        var moment = moment
        moment.isOpen = false
        line = max(moment == lineMoment && hasVerb == lineHasVerb ? line : PadMetrics.lineHeight, height)
        lineMoment = moment
        lineHasVerb = hasVerb
    }

    /// Between the line's edge and its words.
    static func linePadding(isLarge: Bool, hasVerbRow: Bool) -> CGFloat { isLarge ? 12 : hasVerbRow ? 10 : 6 }
    /// Above and below the words themselves, so three lines stay clear of the tray's handle.
    static let wordPadding: CGFloat = 2
    /// Above and below the verb's own words.
    static let verbPadding: CGFloat = 6
    /// Between the words and a verb under them.
    static let verbGap: CGFloat = 8

    /// The line the picture makes room for, the same for every sentence. Up to the system's own text size it is the design's number for the
    /// window's width; above that it is made for the text size: two rows of words, or the headline alone at the accessibility sizes.
    ///
    /// - Parameters:
    ///   - words: Those rows in the text size of the moment.
    ///   - verb: The verb's height, where it has a row of its own under the words; nil without one.
    static func restingLine(width: CGFloat, text: PadTextClass, words: CGFloat, verb: CGFloat?) -> CGFloat {
        let fixed = width >= PadMetrics.toolColumnLeastWidth ? PadMetrics.lineHeight
            : width >= PadMetrics.verbBesideSentenceLeastWidth ? PadMetrics.narrowLineHeight
            : verb == nil ? PadMetrics.slimLineHeight : PadMetrics.slimLineHeightWithVerb
        guard text != .standard else { return fixed }
        let needed = max(PadMetrics.target, words + 2 * wordPadding) + 2 * linePadding(isLarge: text == .accessibility, hasVerbRow: verb != nil)
            + (verb.map { verbGap + $0 } ?? 0)
        return text == .large ? max(fixed, needed) : max(PadMetrics.lineHeight, needed)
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

    /// The height the tray would like under its line, its `tabs` included; nil for all it may have.
    func body(tab: PadTrayTab, results kind: PadResults, tabs: CGFloat) -> CGFloat? {
        guard tab == .settings || kind == .fitting else { return nil }
        return bodies[tab].map { tabs + max(Self.leastBody, $0.height) + Self.bottomPadding }
    }
}
