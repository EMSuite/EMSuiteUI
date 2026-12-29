//
//  PadFrameLayout.swift
//  Role: where every part of the iPad frame stands, from the window's size alone: the tool strip, the bottom line and its tray, the
//        settings, the zoom buttons, and the area they leave free for the picture. Plain arithmetic, no SwiftUI, so every window size is
//        tested without a screen. The rules are the iPad design's (`frame.md` of 28 December 2026).
//

import CoreGraphics
import Foundation

/// The frame's numbers, in points, named once.
public nonisolated enum PadMetrics {
    /// The least side of a touch target.
    public static let target: CGFloat = 44

    /// Settings are a panel from this width on, in a window that is wider than tall.
    public static let settingsPanelLeastWidth: CGFloat = 1000
    /// Under this height the panel makes room while the tray is open.
    public static let panelBesideTrayLeastHeight: CGFloat = 950
    /// Under this width the tools are a row above the bottom line, and Redo leaves the top row.
    public static let toolColumnLeastWidth: CGFloat = 700
    /// Under this width the verb has a row of its own under the sentence, and the steps' menu shows only the step's name.
    static let verbBesideSentenceLeastWidth: CGFloat = 440

    public static let margin: CGFloat = 16
    public static let narrowMargin: CGFloat = 12
    /// Between two floating parts, and between a floating part and the picture's free area.
    public static let gap: CGFloat = 12
    /// Between the top row and the free area.
    static let topGap: CGFloat = 8

    public static let settingsWidth: CGFloat = 320
    /// The same with larger text, so no value is cut.
    static let wideSettingsWidth: CGFloat = 392
    public static let toolSize = CGSize(width: 64, height: 58)
    static let toolRowHeight: CGFloat = 52
    static let toolSpacing: CGFloat = 2
    static let stripPadding: CGFloat = 5
    /// Between the tools and the zoom buttons in one row.
    static let rowGap: CGFloat = 8

    public static let lineHeight: CGFloat = 60
    /// The same under 700 pt, where the second words stand under the first.
    static let narrowLineHeight: CGFloat = 76
    /// The same under 440 pt, for three rows of words, and with the verb's row under them.
    static let slimLineHeight: CGFloat = 92
    static let slimLineHeightWithVerb: CGFloat = 140
    /// The open tray's least height under its line: a plot or two table rows. The picture and the tool row give way for it in a low window; it
    /// is lower only where the line at the largest text sizes leaves no more.
    static let leastTrayBody: CGFloat = 120
    /// The same with the tray's two tabs over it.
    static let leastTrayBodyWithTabs: CGFloat = 160
    /// The colour key's strip above a map.
    public static let keyHeight: CGFloat = 44
    /// What a key may be wide: a bar with a number at each end.
    static let keyWidth: CGFloat = 280
    /// The zoom buttons' and the scale bar's distance from the corners of the free area.
    static let cornerInset: CGFloat = 10
    /// Minus, Fit and plus, and what Swap adds to them.
    static let zoomWidth: CGFloat = 148
    static let swapWidth: CGFloat = 52
    /// The least height of a picture that has the zoom buttons in its corner.
    static let zoomPictureLeastHeight: CGFloat = 130
    /// The least height of the free area where small pictures leave the zoom buttons a row of their own.
    static let zoomRowLeastArea: CGFloat = 180
    /// Pictures leave the zoom buttons a row wherever the main one keeps this much of its width and height, and the others that much;
    /// where nothing else is free, also for more.
    static let zoomRowLeastShare: CGFloat = 0.9
    static let zoomRowLeastSecondShare: CGFloat = 0.75
    /// What a scale bar on its plate takes of a picture's bottom left corner, the margin included. The zoom buttons keep off it.
    static let scaleBar = CGSize(width: 126, height: 54)
    /// What the open tray must leave of a small window for the picture.
    static let leastPictureHeight: CGFloat = 120
    /// A plot in the tray under the sentence's words at the accessibility sizes; lower, its axis and its curve would be on each other.
    static let leastPlotHeight: CGFloat = 140
}

/// Distances from the four edges. SwiftUI's `EdgeInsets` without SwiftUI.
public nonisolated struct PadInsets: Equatable, Sendable {
    public var top, left, bottom, right: CGFloat

    public init(top: CGFloat = 0, left: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0) {
        self.top = top; self.left = left; self.bottom = bottom; self.right = right
    }
}

/// The text size as far as the arrangement depends on it.
public nonisolated enum PadTextClass: Equatable, Sendable {
    /// Up to the system's own size.
    case standard
    /// The sizes above it.
    case large
    /// The five accessibility sizes.
    case accessibility
}

/// Where the step's settings are.
public nonisolated enum PadSettingsPlacement: Equatable, Sendable {
    /// A panel on the right of the picture.
    case panel
    /// The second tab of the tray.
    case tray

    /// The window decides, not the device: a 13 inch iPad held upright is 1032 pt wide, and a column would take a third of its picture. At the
    /// accessibility sizes a row needs more than a column's width, in any window.
    public init(window: CGSize, text: PadTextClass = .standard) {
        self = text != .accessibility && window.width >= PadMetrics.settingsPanelLeastWidth && window.width > window.height ? .panel : .tray
    }
}

/// Which way the tools run.
public nonisolated enum PadToolAxis: Equatable, Sendable {
    case column, row

    public init(window: CGSize) { self = window.width >= PadMetrics.toolColumnLeastWidth ? .column : .row }
}

/// Every part's rectangle, in the window's coordinates from its top left corner.
public nonisolated struct PadFrameLayout: Equatable, Sendable {
    /// What the arrangement depends on.
    public struct Input: Equatable, Sendable {
        /// The whole window, edge to edge.
        public var window: CGSize
        /// The window's safe area, the top row included, the keyboard not.
        public var safeArea = PadInsets()
        /// What a keyboard on screen covers, from the window's bottom edge.
        public var keyboard: CGFloat = 0
        /// Whether a verb stands on the bottom line: the line rises above a keyboard with it, so what was typed can be used.
        public var hasVerb = false
        public var toolCount = 0
        public var text = PadTextClass.standard
        public var isTrayOpen = false
        /// Whether the tray shows the settings (only where they have no panel).
        public var trayShowsSettings = false
        /// Whether the settings are shown in their panel, where the window has one (`PadFrameState.showsSettings(in:)`).
        public var isSettingsPanelOpen = true
        /// The bottom line as it is drawn, as high as its words need.
        public var lineHeight = PadMetrics.lineHeight
        /// The bottom line the picture makes room for. It depends on the step, the window and the text size and never on the words, so no
        /// sentence moves the picture: a higher line reaches over it.
        public var restingLineHeight = PadMetrics.lineHeight
        /// The natural height of what the open tray shows under its line; nil takes all it may have (a plot).
        public var trayBodyHeight: CGFloat?
        /// What the number pad needs under the line of the tray while a field there is edited; zero without it. A lower tray grows over the picture.
        var numberPadBody: CGFloat = 0
        /// The tray's two tabs with the gap under them; zero without them.
        public var tabsHeight: CGFloat = 0
        /// Whether a colour key stands above the picture.
        public var hasKey = false
        /// The size of the zoom buttons, which share a narrow window's tool row where both fit; zero without any.
        public var zoomButtons = CGSize.zero

        public init(window: CGSize) { self.window = window }
    }

    public let window: CGSize
    public let settingsPlacement: PadSettingsPlacement
    public let toolAxis: PadToolAxis
    /// The tool strip; nil without tools. It is as long as its tools, less where the window has no room for them: it scrolls then.
    public let strip: CGRect?
    /// The zoom buttons at the right end of the tool row; nil where they stand on the pictures (`PadPictureLayout.arrange`).
    public let zoomButtons: CGRect?
    /// The bottom line, with the tray above it when that is open.
    public let tray: CGRect
    /// Whether the line stands higher than usual, above a keyboard, over the picture.
    public let isRaised: Bool
    /// The bottom line's height in the tray as it is now. An open tray keeps the resting height for it.
    let lineHeight: CGFloat
    /// The line's height in the open tray.
    let openLineHeight: CGFloat
    /// The closed tray's height, which is the bottom line's, and the open one's: the two ends of a drag on the line.
    public let closedTrayHeight: CGFloat
    public let openTrayHeight: CGFloat
    /// What the tabs take of the open tray.
    let tabsHeight: CGFloat
    /// The settings panel; nil while it is closed, makes room for the tray, or the settings are in the tray.
    public let settings: CGRect?
    /// The part of the window no glass covers: the fitted picture stands in it.
    public private(set) var free: CGRect
    /// How far down glass may stand over the pictures now: `free`'s bottom, or higher while the line's words need more than its resting height.
    public let glassBottom: CGFloat
    /// The strip above `free` for the colour key; nil without one.
    public let key: CGRect?

    public init(_ input: Input) {
        let window = input.window, safe = input.safeArea
        let placement = PadSettingsPlacement(window: window, text: input.text), axis = PadToolAxis(window: window)
        let margin = axis == .row ? PadMetrics.narrowMargin : PadMetrics.margin
        let left = safe.left + margin, right = window.width - safe.right - margin
        let bottom = window.height - max(margin, safe.bottom)
        let top = safe.top + PadMetrics.topGap
        let hasTools = input.toolCount > 0

        // The settings panel, from the top row to the bottom edge, above a keyboard.
        let isPanelShown = Self.isSettingsPanelShown(window: window, placement: placement, isWanted: input.isSettingsPanelOpen, isTrayOpen: input.isTrayOpen)
        let panelWidth = input.text == .standard ? PadMetrics.settingsWidth : PadMetrics.wideSettingsWidth
        let settings: CGRect? = isPanelShown
            ? CGRect(x: right - panelWidth, y: top, width: panelWidth,
                     height: max(0, min(bottom, window.height - input.keyboard - margin) - top))
            : nil

        // The free area's sides.
        let columnWidth = PadMetrics.toolSize.width + 2 * PadMetrics.stripPadding
        let freeLeft = hasTools && axis == .column ? left + columnWidth + PadMetrics.gap : left
        let freeRight = max(freeLeft, settings.map { $0.minX - margin } ?? right)

        // The line and the tray. In a wide window they stand between the strip and the panel, else they take the full width.
        // It rises above a keyboard where a person needs it while they type: with the settings in the tray, which have the fields, and with a
        // verb on the line, which uses what they typed. Never past the top row, so in the lowest windows a part may stay behind the keyboard.
        let trayLeft = placement == .panel ? freeLeft : left
        let trayRight = placement == .panel ? freeRight : right
        let line = max(PadMetrics.lineHeight, input.lineHeight), restingLine = max(PadMetrics.lineHeight, input.restingLineHeight)
        // A line that has become lower (its verb is gone) leaves the tools and an open tray where they are.
        let keptLine = max(line, restingLine)
        let isTyping = input.keyboard > 0 && (input.hasVerb || placement == .tray && input.isTrayOpen && input.trayShowsSettings)
        let trayBottom = isTyping ? min(bottom, max(top + keptLine, window.height - input.keyboard - margin)) : bottom
        let leastBody = placement == .tray ? PadMetrics.leastTrayBodyWithTabs + max(0, input.tabsHeight - PadTrayHeights.tabs) : PadMetrics.leastTrayBody
        // In a low window the open tray takes the tool row's place, before the picture gives up more than its least height.
        let isRowHidden = axis == .row && input.isTrayOpen
            && bottom - top - 2 * PadMetrics.gap - PadMetrics.toolRowHeight - 2 * PadMetrics.stripPadding - (input.hasKey ? PadMetrics.keyHeight : 0)
                < restingLine + min(leastBody, input.trayBodyHeight ?? .infinity) + PadMetrics.leastPictureHeight
        let rowHeight = hasTools && axis == .row && !isRowHidden ? PadMetrics.toolRowHeight + 2 * PadMetrics.stripPadding + PadMetrics.gap : 0
        let leastPicture = PadMetrics.leastPictureHeight + rowHeight + (input.hasKey ? PadMetrics.keyHeight : 0)
        func openHeight(line: CGFloat, above bottom: CGFloat, leaving picture: CGFloat) -> CGFloat {
            Self.openTrayHeight(line: line, body: input.trayBodyHeight, leastBody: leastBody, window: window, placement: placement, text: input.text,
                                available: bottom - top - PadMetrics.gap - picture, most: bottom - top)
        }
        let open = max(openHeight(line: keptLine, above: trayBottom, leaving: isTyping ? 0 : leastPicture),
                       input.numberPadBody > 0 ? min(keptLine + input.numberPadBody, trayBottom - top) : 0)
        let height = input.isTrayOpen ? open : line
        let tray = CGRect(x: trayLeft, y: trayBottom - height, width: max(0, trayRight - trayLeft), height: height)

        // The picture keeps its size while a keyboard is up and while the line's words change: the area is measured to where the tray stands
        // without a keyboard, under a resting line.
        func trayTop(under line: CGFloat) -> CGFloat {
            bottom - (input.isTrayOpen ? openHeight(line: line, above: bottom, leaving: leastPicture) : line)
        }
        let restingTop = trayTop(under: restingLine)
        let lineTop = trayTop(under: keptLine)
        let freeTop = top + (input.hasKey ? PadMetrics.keyHeight : 0)
        let freeBottom = max(freeTop, restingTop - PadMetrics.gap - rowHeight)
        let free = CGRect(x: freeLeft, y: freeTop, width: freeRight - freeLeft, height: freeBottom - freeTop)

        self.window = window
        self.settingsPlacement = placement
        self.toolAxis = axis
        self.settings = settings
        self.tray = tray
        self.isRaised = trayBottom < bottom
        self.lineHeight = input.isTrayOpen ? keptLine : line
        self.openLineHeight = keptLine
        self.closedTrayHeight = line
        self.openTrayHeight = open
        self.tabsHeight = input.tabsHeight
        self.free = free
        self.glassBottom = min(free.maxY, lineTop - PadMetrics.gap - rowHeight)
        self.key = input.hasKey ? CGRect(x: free.minX, y: top, width: free.width, height: PadMetrics.keyHeight) : nil
        if !hasTools || isRowHidden {
            self.strip = nil
            self.zoomButtons = nil
        } else if axis == .column {
            let count = CGFloat(input.toolCount)
            let natural = count * PadMetrics.toolSize.height + (count - 1) * PadMetrics.toolSpacing + 2 * PadMetrics.stripPadding
            // Its place is the one over the closed line. An open tray or a grown line moves it only where they reach it: never beside a
            // panel, where they stand at its right.
            let room = max(0, bottom - restingLine - PadMetrics.gap - top)
            let reach = placement == .panel ? room : max(0, min(room, lineTop - PadMetrics.gap - top)), height = min(natural, reach)
            self.strip = CGRect(x: left, y: top + min((room - height) / 2, reach - height), width: columnWidth, height: height)
            self.zoomButtons = nil
        } else {
            let height = PadMetrics.toolRowHeight + 2 * PadMetrics.stripPadding, width = max(0, right - left), count = CGFloat(input.toolCount)
            let natural = count * PadMetrics.toolSize.width + (count - 1) * PadMetrics.toolSpacing + 2 * PadMetrics.stripPadding
            let strip = CGRect(x: left, y: lineTop - PadMetrics.gap - height, width: min(natural, width), height: height)
            let buttons = input.zoomButtons, isShared = buttons.width > 0 && natural + PadMetrics.rowGap + buttons.width <= width
            self.strip = strip
            self.zoomButtons = isShared
                ? CGRect(x: right - buttons.width, y: strip.midY - buttons.height / 2, width: buttons.width, height: buttons.height) : nil
        }
    }

    /// The bottom line's height in a tray that a finger has dragged to `height`: a line that keeps more room in the open tray gets it on the way.
    func lineHeight(inTray height: CGFloat) -> CGFloat { min(openLineHeight, max(closedTrayHeight, height)) }

    /// What the open tray has under its line, its tabs and over its lower margin.
    var plotHeight: CGFloat { max(0, openTrayHeight - openLineHeight - tabsHeight - PadTrayHeights.bottomPadding) }

    /// The open tray under its line, tabs included; nil while it is closed.
    var trayBody: CGRect? {
        guard tray.height > lineHeight + 1 else { return nil }
        return CGRect(x: tray.minX, y: tray.minY + lineHeight, width: tray.width, height: tray.height - lineHeight)
    }

    /// Whether the zoom buttons have a place off the other controls. In the very lowest windows an open tray, or a line that has grown, leaves
    /// the pictures less than their height; two fingers still zoom there.
    var hasRoomForZoomButtons: Bool { zoomButtons != nil || glassBottom - free.minY >= PadMetrics.target }

    /// The same window with the pictures' area ending at `bottom`.
    func withFree(to bottom: CGFloat) -> PadFrameLayout {
        var layout = self
        layout.free.size.height = max(0, bottom - free.minY)
        return layout
    }

    /// Whether the settings panel is on screen: it needs a wide window, and in a low one it makes room for the open tray.
    static func isSettingsPanelShown(window: CGSize, placement: PadSettingsPlacement, isWanted: Bool, isTrayOpen: Bool) -> Bool {
        placement == .panel && isWanted && !(isTrayOpen && window.height < PadMetrics.panelBesideTrayLeastHeight)
    }

    /// As high as its content, never above 34 % of the window (300 pt) beside a panel's column, 40 % (420 pt) otherwise, 55 % at the
    /// accessibility sizes. The line alone may pass that there, so the body keeps a least height.
    ///
    /// - Parameters:
    ///   - available: What the window has to give beside the picture's least height.
    ///   - most: What it has at all, for the body's least height.
    private static func openTrayHeight(line: CGFloat, body: CGFloat?, leastBody: CGFloat, window: CGSize, placement: PadSettingsPlacement,
                                       text: PadTextClass, available: CGFloat, most: CGFloat) -> CGFloat {
        let cap = text == .accessibility ? window.height * 0.55 : placement == .panel ? min(300, window.height * 0.34) : min(420, window.height * 0.4)
        let least = line + leastBody
        let wanted = min(body.map { line + $0 } ?? .infinity, max(cap, least))
        return max(line, min(wanted, max(available, min(least, most))))
    }
}

nonisolated extension CGRect {
    /// The same size, moved up so far that it ends at `bottom` at the latest, and never above `top`.
    func raised(to bottom: CGFloat, notAbove top: CGFloat) -> CGRect { offsetBy(dx: 0, dy: max(min(0, bottom - maxY), min(0, top - minY))) }

    /// The part of this rectangle in `area`; where the two do not meet, the point of `area` nearest to it, without a size. An `intersection` is
    /// `null` there, with an infinite origin, which no view survives.
    func part(in area: CGRect) -> CGRect {
        let left = min(max(minX, area.minX), area.maxX), right = min(max(maxX, area.minX), area.maxX)
        let top = min(max(minY, area.minY), area.maxY), bottom = min(max(maxY, area.minY), area.maxY)
        let meets = right > left && bottom > top
        return CGRect(x: left, y: top, width: meets ? right - left : 0, height: meets ? bottom - top : 0)
    }

    /// The part above `bottom`.
    func cut(at bottom: CGFloat) -> CGRect { CGRect(x: minX, y: minY, width: width, height: max(0, min(maxY, bottom) - minY)) }
}
