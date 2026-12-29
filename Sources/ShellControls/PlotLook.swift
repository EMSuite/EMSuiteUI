//
//  PlotLook.swift
//  Role: the one look of every plot, in both apps, as `PictureLook` is the one of what stands on a picture: the inks of what was
//        measured, what was fitted to it and what lies under it, the widths of the lines, the size of the numbers. A spectrum, a line
//        profile, a rocking curve and a histogram then read as one family, in light and in dark. The axes are `PlotAxis`; a Swift Charts
//        chart takes them with `plotAxes(x:y:key:)`, a plot drawn on a `Canvas` takes its inks and numbers from here.
//

import SwiftUI

/// The numbers of the look, named once.
public nonisolated enum PlotLook {
    /// A curve's width.
    public static func lineWidth(increasedContrast: Bool = false) -> CGFloat { increasedContrast ? 2 : 1.5 }
    /// The line under each number of the vertical axis. There are no vertical ones and no box: the curve is the darkest thing on the plot.
    public static let gridWidth: CGFloat = 0.5
    /// The line at zero, which the curve stands on.
    public static let baseWidth: CGFloat = 1
    /// The short tick over each number of the horizontal axis: without vertical lines a number needs an exact place.
    public static let tickLength: CGFloat = 4

    /// The fill under a measured curve, at the top of the plot and at its base line.
    public static let fillTop = 0.18
    public static let fillBottom = 0.02

    /// The numbers along the axes and the names in a key: 11 pt on the Mac, 13 pt on iPad, where they follow the text size setting up to
    /// `largestText`.
    public static var numberFont: Font {
        #if os(macOS)
        return .subheadline.monospacedDigit()
        #else
        return .footnote.monospacedDigit()
        #endif
    }

    /// The gray of the numbers, of the axes' names and of a key. The colour itself, not the style `.secondary`: that one is a paler shade of
    /// the ink around it, and inside a chart this is the marks' blue.
    @MainActor public static var words: Color { .secondary }

    /// The axes' names: the size of their numbers, a little heavier.
    public static var nameFont: Font { numberFont.weight(.medium) }

    /// The largest text size a plot's words follow. Past it they would take the room of the curve; VoiceOver speaks the values.
    public static let largestText = DynamicTypeSize.xLarge

    /// The width of one digit of the numbers, a little generous.
    static var digitWidth: CGFloat {
        #if os(macOS)
        return 7
        #else
        return 9
        #endif
    }

    /// The height a line of these words takes, for a plot laid out by hand on a `Canvas`.
    public static var rowHeight: CGFloat {
        #if os(macOS)
        return 14
        #else
        return 18
        #endif
    }

    /// The soft fill under a curve of `color`, for a plot whose curves have colours of their own (an element's, a region's).
    public static func fill(_ color: Color) -> LinearGradient {
        LinearGradient(gradient: fillGradient(color), startPoint: .top, endPoint: .bottom)
    }

    /// The same fill's colours, for a `Canvas`.
    public static func fillGradient(_ color: Color) -> Gradient {
        Gradient(colors: [color.opacity(fillTop), color.opacity(fillBottom)])
    }
}

// MARK: - Inks

/// What a curve or a mark on a plot stands for. The meaning is in more than the colour: a measurement stands on a soft fill, a model is a
/// plain line, a background is dashed, and what the reader picked is thinner and has the colour of words.
///
/// As a style it finds the light and the dark form by itself: `LineMark(…).plotInk(.measured)`, `.foregroundStyle(PlotInk.model)`. A
/// `Canvas` asks for `color(in:)`.
public nonisolated enum PlotInk: ShapeStyle, CaseIterable {
    /// What the instrument recorded: counts, an intensity along a line.
    case measured
    /// What was calculated: a fit, a simulation, a transfer function.
    case model
    /// What lies under or around the signal: a continuum, a dark level, an envelope.
    case background
    /// What the reader picked or points at, and a marker with a name of its own.
    case selected

    public func resolve(in environment: EnvironmentValues) -> Color { color(in: environment.colorScheme) }

    public func color(in scheme: ColorScheme) -> Color {
        let ink = rgb(in: scheme)
        return Color(.sRGB, red: ink.red / 255, green: ink.green / 255, blue: ink.blue / 255)
    }

    /// The ink in sRGB, 0 to 255. Each keeps 3 to 1 against a white and against a dark ground, the least a thin line needs to be seen, and
    /// the blue and the orange stay apart for the common colour-vision deficiencies.
    func rgb(in scheme: ColorScheme) -> (red: Double, green: Double, blue: Double) {
        let isDark = scheme == .dark
        switch self {
        case .measured: return isDark ? (100, 181, 255) : (0, 104, 220)
        case .model: return isDark ? (255, 159, 10) : (194, 87, 12)
        case .background: return isDark ? (161, 161, 166) : (110, 110, 115)
        case .selected: return isDark ? (245, 245, 247) : (29, 29, 31)
        }
    }

    /// The line's dash; empty is solid.
    public var dash: [CGFloat] { self == .background ? [4, 3] : [] }

    /// Whether the area under the line has the soft fill.
    public var isFilled: Bool { self == .measured }

    /// The line this ink is drawn with.
    public func stroke(increasedContrast: Bool = false) -> StrokeStyle {
        let curve = PlotLook.lineWidth(increasedContrast: increasedContrast)
        return StrokeStyle(lineWidth: self == .selected ? curve - 0.5 : curve, lineJoin: .round, dash: dash)
    }
}

/// The soft fill under a measured curve: its ink, fading towards the base line.
public nonisolated struct PlotFill: ShapeStyle {
    private let ink: PlotInk

    public init(_ ink: PlotInk = .measured) {
        self.ink = ink
    }

    public func resolve(in environment: EnvironmentValues) -> LinearGradient { PlotLook.fill(ink.color(in: environment.colorScheme)) }
}

/// The quiet lines a curve is read against.
public nonisolated enum PlotRule: ShapeStyle, CaseIterable {
    /// Under a number of the vertical axis.
    case grid
    /// At zero, or at the foot of an axis that does not reach it.
    case base

    public var width: CGFloat { self == .grid ? PlotLook.gridWidth : PlotLook.baseWidth }

    public func resolve(in environment: EnvironmentValues) -> Color { color(increasedContrast: environment.colorSchemeContrast == .increased) }

    public func color(increasedContrast: Bool) -> Color { .primary.opacity(opacity(increasedContrast: increasedContrast)) }

    func opacity(increasedContrast: Bool) -> Double {
        switch self {
        case .grid: increasedContrast ? 0.3 : 0.12
        case .base: increasedContrast ? 0.6 : 0.35
        }
    }
}
