//
//  PictureLook.swift
//  Role: the one look of everything drawn over a picture, in both apps: the dark plate under its words, the dark edge under its
//        marks, the sizes of its type. A scale bar, a colour key, a legend, a label and the zoom badge then read as one family, over a
//        bright map and a dark pattern alike, whatever the window's appearance. The app draws its own marks through these; the rules
//        for when something may stand on a picture at all are the suite's control placement page.
//

import SwiftUI

/// The numbers of the look, named once.
public nonisolated enum PictureLook {
    /// The plate's black. White words on it keep a contrast of 7 to 1 or better over any picture, a white one included.
    public static let plateOpacity = 0.7
    /// White at this opacity for the plate's second words (a unit, a title): 6 to 1 or better over a white picture.
    public static let secondaryOpacity = 0.85
    public static let plateRadius: CGFloat = 6
    public static let horizontalPadding: CGFloat = 8
    public static let verticalPadding: CGFloat = 5

    /// A label's plate, for a number beside its mark: the same black, closer to the word.
    public static let labelRadius: CGFloat = 4
    public static let labelPadding: CGFloat = 4

    /// The dark edge under a mark: black at this opacity, showing `edge` points on each side of the mark.
    public static let edgeOpacity = 0.6
    public static let edge: CGFloat = 1
    /// The line round a picture on a dark ground.
    static let hairline: CGFloat = 0.5
    static let hairlineOpacity = 0.14

    /// A mark's own width, and the width of the one that is selected.
    public static let markWidth: CGFloat = 1.5
    public static let selectedMarkWidth: CGFloat = 2.5

    /// The words of a key, a legend, a label or a badge: 11 pt on the Mac, 13 pt on iPad (which follows the text size setting).
    public static var labelFont: Font {
        #if os(macOS)
        return .subheadline.weight(.medium).monospacedDigit()
        #else
        return .footnote.weight(.medium).monospacedDigit()
        #endif
    }

    /// The scale bar's length, the one number a picture cannot do without: a step larger and heavier than the other words.
    public static var scaleFont: Font {
        #if os(macOS)
        return .callout.weight(.semibold).monospacedDigit()
        #else
        return .subheadline.weight(.semibold).monospacedDigit()
        #endif
    }

    /// The width a mark is stroked with in a layer drawn at `zoom`, so it is `width` points on screen at any zoom.
    public static func onScreen(_ width: CGFloat, zoom: CGFloat) -> CGFloat {
        zoom > 0 && zoom.isFinite ? width / zoom : width
    }
}

// MARK: - The ground

/// The quiet ground a room's pictures stand on, edge to edge between the panes: gray enough that a white map ends where it ends, and not so
/// black in a dark window that dark data run into it. `panes.background(PictureStage(), ignoresSafeAreaEdges: [])`: without the empty set
/// SwiftUI draws a background on under a toolbar the panes touch.
public nonisolated struct PictureStage: ShapeStyle {
    public init() {}

    public func resolve(in environment: EnvironmentValues) -> Color { Self.color(in: environment.colorScheme) }

    /// The same for a `Canvas`.
    public static func color(in scheme: ColorScheme) -> Color {
        let ground = rgb(in: scheme)
        return Color(.sRGB, red: ground.red / 255, green: ground.green / 255, blue: ground.blue / 255)
    }

    static func rgb(in scheme: ColorScheme) -> (red: Double, green: Double, blue: Double) {
        scheme == .dark ? (18, 18, 20) : (228, 228, 232)
    }
}

/// A hairline just inside a picture's border, in a dark window only: black data are as dark as the ground there, and the line says where the
/// picture ends. A light ground needs none.
private struct PictureEdge: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if scheme == .dark {
            Rectangle()
                .strokeBorder(.white.opacity(PictureLook.hairlineOpacity), lineWidth: PictureLook.hairline)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

extension View {
    /// For a picture on a `PictureStage`, on the picture's own frame: a hairline round it in a dark window.
    public func pictureEdge() -> some View {
        overlay { PictureEdge() }
    }
}

// MARK: - The plate

private struct PicturePlate: ViewModifier {
    let radius: CGFloat
    let horizontal: CGFloat
    let vertical: CGFloat

    func body(content: Content) -> some View {
        content
            .font(PictureLook.labelFont)
            .foregroundStyle(.white)
            .padding(.horizontal, horizontal)
            .padding(.vertical, vertical)
            .background(Color.black.opacity(PictureLook.plateOpacity), in: RoundedRectangle(cornerRadius: radius))
            // The plate is dark in both appearances, so what stands on it (a progress ring, a system colour) takes its dark form.
            .environment(\.colorScheme, .dark)
    }
}

extension View {
    /// Puts this view on the plate of the pictures: white 11 pt words on translucent black, the same for a scale bar, a colour key, a
    /// legend and a badge. A font or a colour set inside the view wins over the plate's.
    public func picturePlate() -> some View {
        modifier(PicturePlate(radius: PictureLook.plateRadius, horizontal: PictureLook.horizontalPadding, vertical: PictureLook.verticalPadding))
    }

    /// The close form for one short word beside its mark, or a map's name.
    public func pictureLabelPlate() -> some View {
        modifier(PicturePlate(radius: PictureLook.labelRadius, horizontal: PictureLook.labelPadding + 1, vertical: 2))
    }
}

// MARK: - Marks

extension View {
    /// For the layer of marks over a picture, a `Canvas` above all: a picture is dark ground in both appearances, so a system colour
    /// (`.cyan`, `.yellow`) takes its dark form in both, and a mark has one colour on every screen. Not for a view that opens a popover:
    /// its content would turn dark too.
    public func pictureMarks() -> some View {
        environment(\.colorScheme, .dark)
    }
}

extension GraphicsContext {
    /// Strokes a mark on a picture: `color` over a dark edge, so it reads on bright and on dark pixels alike.
    ///
    /// - Parameters:
    ///   - width: The mark's width in screen points; the edge adds `PictureLook.edge` on each side.
    ///   - dash: The mark's dash in screen points. The edge under it is solid, so a dashed line is still one line on a busy picture.
    ///   - zoom: The zoom of the layer this context is drawn in, so the mark keeps its width on screen; 1 where the canvas is laid out
    ///     in screen points.
    public nonisolated func strokeOnPicture(_ path: Path, with color: Color, width: CGFloat = PictureLook.markWidth, dash: [CGFloat] = [],
                                            cap: CGLineCap = .butt, join: CGLineJoin = .round, zoom: CGFloat = 1) {
        let line = PictureLook.onScreen(width, zoom: zoom)
        let under = PictureLook.onScreen(width + 2 * PictureLook.edge, zoom: zoom)
        let pattern = dash.map { PictureLook.onScreen($0, zoom: zoom) }
        stroke(path, with: .color(.black.opacity(PictureLook.edgeOpacity)), style: StrokeStyle(lineWidth: under, lineCap: cap, lineJoin: join))
        stroke(path, with: .color(color), style: StrokeStyle(lineWidth: line, lineCap: cap, lineJoin: join, dash: pattern))
    }

    /// Draws labels straight on the picture, without a plate, for many small ones (the hkl of a pattern): everything `draw` puts into the
    /// layer it is handed gets a tight dark outline. One layer for all of them, not one each.
    public nonisolated func labelsOnPicture(_ draw: (inout GraphicsContext) -> Void) {
        // The filters are the context's, not the layer's: they run once over all the labels together, not once for each. Two of them, because
        // one blurred shadow is too faint to carry a thin letter over a white disk.
        var outlined = self
        outlined.addFilter(.shadow(color: .black, radius: 1))
        outlined.addFilter(.shadow(color: .black.opacity(0.8), radius: 1))
        outlined.drawLayer { draw(&$0) }
    }

    /// Fills the plate of one label (`PictureLook.labelRadius`); draw the word on it in white.
    public nonisolated func fillLabelPlate(_ rect: CGRect) {
        fill(Path(roundedRect: rect, cornerRadius: PictureLook.labelRadius), with: .color(.black.opacity(PictureLook.plateOpacity)))
    }
}

extension Shape {
    /// The same mark as a view, where a shape is drawn without a canvas: `color` over a solid dark edge.
    public func strokedOnPicture(_ color: Color, width: CGFloat = PictureLook.markWidth, dash: [CGFloat] = [], zoom: CGFloat = 1) -> some View {
        let pattern = dash.map { PictureLook.onScreen($0, zoom: zoom) }
        return ZStack {
            stroke(Color.black.opacity(PictureLook.edgeOpacity),
                   style: StrokeStyle(lineWidth: PictureLook.onScreen(width + 2 * PictureLook.edge, zoom: zoom), lineJoin: .round))
            stroke(color, style: StrokeStyle(lineWidth: PictureLook.onScreen(width, zoom: zoom), lineJoin: .round, dash: pattern))
        }
    }
}

// MARK: - The zoom badge

/// "×2.5" in a picture's corner while its zoom is not 1×; nothing at the fit (control placement, §6).
public struct PictureZoomBadge: View {
    private let zoom: CGFloat
    private let hint: String?
    private let identifier: String

    /// - Parameters:
    ///   - zoom: The zoom the picture is drawn at.
    ///   - hint: How to see the whole picture again, added to the tooltip ("Double-click, or View › Zoom to Fit.").
    public init(zoom: CGFloat, hint: String? = nil, identifier: String = "picture.zoomBadge") {
        self.zoom = zoom
        self.hint = hint
        self.identifier = identifier
    }

    public var body: some View {
        if let text = ZoomPan.badgeText(zoom: zoom), let spoken = ZoomPan.badgeSpoken(zoom: zoom) {
            Text(text)
                .lineLimit(1)
                .fixedSize()
                .picturePlate()
                .help([spoken + ".", hint].compactMap { $0 }.joined(separator: " "))
                .accessibilityLabel(spoken)
                .accessibilityIdentifier(identifier)
        }
    }
}

// MARK: - The key

/// What the marks or the colours on a picture stand for: an optional title and one row each, on the plate.
public struct PictureKey<Rows: View>: View {
    private let title: String?
    private let rows: Rows

    public init(_ title: String? = nil, @ViewBuilder rows: () -> Rows) {
        self.title = title
        self.rows = rows()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let title {
                Text(title).foregroundStyle(.white.opacity(PictureLook.secondaryOpacity))
            }
            rows
        }
        .picturePlate()
    }
}

/// One row of a `PictureKey`: the mark as it is drawn on the picture, then its words.
public struct PictureKeyRow<Mark: View>: View {
    private let text: String
    private let mark: Mark

    public init(_ text: String, @ViewBuilder mark: () -> Mark) {
        self.text = text
        self.mark = mark()
    }

    public var body: some View {
        HStack(spacing: 6) {
            mark.frame(width: PictureSwatch.side, height: PictureSwatch.side)
            Text(text).lineLimit(1)
        }
    }
}

/// A key's sample of a colour, with a hairline that keeps a black or a very dark one visible on the plate.
public struct PictureSwatch: View {
    nonisolated static let side: CGFloat = 12
    private let color: Color

    public init(_ color: Color) {
        self.color = color
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(color)
            .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(.white.opacity(0.45), lineWidth: 0.5) }
            .frame(width: Self.side, height: Self.side)
    }
}
