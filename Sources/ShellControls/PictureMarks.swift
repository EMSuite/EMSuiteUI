//
//  PictureMarks.swift
//  Role: what the marks on a pattern and on a map mean, the same in both apps: a ring where a spot was found, a dashed one where nothing
//        explains it, a dot where a phase or a fit puts one, a cross where a reading is taken. Shape and colour say the same thing, so a
//        mark is told apart without colour, and each has the dark edge of `PictureLook`. Which kind a mark is and where it stands are the app's.
//

import SwiftUI

/// The colours of the marks, one meaning each. A picture is dark ground in both appearances, so each has one value.
public nonisolated enum MarkInk: CaseIterable, Sendable {
    /// A spot, found or predicted.
    case spot
    /// A spot that was found and that nothing explains.
    case unexplained
    /// What the reader measures or points at: a point, a line, a distance.
    case measure
    /// An area the reader drew.
    case region
    /// A help to the eye, no measurement: a circle of one radius. Stroke it plainly, one point wide and without a dark edge, so it stays
    /// behind the marks.
    case guide

    public var color: Color {
        let ink = rgb
        return Color(.sRGB, red: ink.red / 255, green: ink.green / 255, blue: ink.blue / 255, opacity: self == .guide ? 0.3 : 1)
    }

    /// The ink in sRGB, 0 to 255. Blue and orange stay far apart for the common colour-vision deficiencies. Orange and yellow, and the two
    /// blues, do not: there the shape tells them apart (a dashed ring, a cross; a ring, an outline).
    var rgb: (red: Double, green: Double, blue: Double) {
        switch self {
        case .spot: (90, 216, 255)
        case .unexplained: (255, 162, 31)
        case .measure: (255, 214, 10)
        case .region: (98, 180, 255)
        case .guide: (255, 255, 255)
        }
    }
}

/// The three marks a spot of a pattern can have. One spot wears one mark: where it was found and explained the ring says both, and the
/// dot shows only where found and predicted lie visibly apart (`showsPrediction`), which is the thing to look at.
public nonisolated enum SpotMark: CaseIterable, Sendable {
    /// Found in the pattern, and explained by the phase where there is one: a solid ring.
    case found
    /// Found, and not explained: a dashed ring.
    case unexplained
    /// Where a phase, a template or a lattice fit puts a spot: a dot.
    case predicted

    /// The ring's radius on screen where the probe's own size is not known.
    public static let ringRadius: CGFloat = 8.5
    /// The dot's radius on screen; its dark edge is one point more.
    public static let dotRadius: CGFloat = 1.8
    /// How far apart on screen a found and a predicted place are before both are drawn.
    static let visibleOffset: CGFloat = 2.5

    public var ink: MarkInk { self == .unexplained ? .unexplained : .spot }

    public var dash: [CGFloat] { self == .unexplained ? [4.2, 2.5] : [] }

    /// Whether the dot of a prediction is drawn inside the ring of the spot it explains.
    public static func showsPrediction(_ predicted: CGPoint, foundAt found: CGPoint, zoom: CGFloat = 1) -> Bool {
        hypot(predicted.x - found.x, predicted.y - found.y) * max(zoom, 0) >= visibleOffset
    }

    /// The mark's outline at every one of `points`, in the points of a layer drawn at `zoom`. `radius` is a ring's, in the same points; the
    /// dot has its own size on screen.
    func path(at points: [CGPoint], radius: CGFloat? = nil, zoom: CGFloat = 1) -> Path {
        let r = self == .predicted ? PictureLook.onScreen(Self.dotRadius, zoom: zoom) : radius ?? PictureLook.onScreen(Self.ringRadius, zoom: zoom)
        return Path { path in
            for p in points { path.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)) }
        }
    }
}

extension GraphicsContext {
    /// Draws one kind of mark at every place in `points`, all in one pass, so a pattern of thousands costs two strokes.
    ///
    /// - Parameters:
    ///   - radius: A ring's radius in the layer's own points, the probe's where it is known; nil for `SpotMark.ringRadius` on screen.
    ///   - zoom: The zoom of the layer this context is drawn in, 1 where the canvas is laid out in screen points.
    public nonisolated func drawSpots(_ mark: SpotMark, at points: [CGPoint], radius: CGFloat? = nil, zoom: CGFloat = 1) {
        guard !points.isEmpty else { return }
        let path = mark.path(at: points, radius: radius, zoom: zoom)
        if mark == .predicted {
            // A dot is filled: its edge is a stroke of its own width under it.
            let edge = PictureLook.onScreen(2 * PictureLook.edge, zoom: zoom)
            stroke(path, with: .color(.black.opacity(PictureLook.edgeOpacity)), lineWidth: edge)
            fill(path, with: .color(mark.ink.color))
        } else {
            strokeOnPicture(path, with: mark.ink.color, dash: mark.dash, zoom: zoom)
        }
    }

    /// Draws a cross with a free middle at the place a reading is taken, so the pixel under it stays in sight.
    ///
    /// - Parameters:
    ///   - color: `MarkInk.measure`, or white on a map of many colours, where yellow is one of them.
    ///   - reach: From the middle to the end of an arm, in screen points.
    public nonisolated func drawPoint(at point: CGPoint, color: Color = MarkInk.measure.color, reach: CGFloat = 9, width: CGFloat = PictureLook.markWidth,
                                      zoom: CGFloat = 1) {
        let near = PictureLook.onScreen(3.2, zoom: zoom), far = PictureLook.onScreen(max(reach, 4), zoom: zoom)
        let arms = Path { path in
            for (x, y) in [(1, 0), (-1, 0), (0, 1), (0, -1)] as [(CGFloat, CGFloat)] {
                path.move(to: CGPoint(x: point.x + x * near, y: point.y + y * near))
                path.addLine(to: CGPoint(x: point.x + x * far, y: point.y + y * far))
            }
        }
        strokeOnPicture(arms, with: color, width: width, cap: .round, zoom: zoom)
    }
}

/// A spot's mark as a key shows it, on a plate or in a pane's header: the same shape, colour and edge as on the picture.
public struct SpotMarkSample: View {
    nonisolated static let side: CGFloat = 16
    private let mark: SpotMark

    public init(_ mark: SpotMark) {
        self.mark = mark
    }

    public var body: some View {
        let shown = mark
        Canvas { context, size in
            context.drawSpots(shown, at: [CGPoint(x: size.width / 2, y: size.height / 2)], radius: 5.5)
        }
        .frame(width: Self.side, height: Self.side)
        .pictureMarks()
        .accessibilityHidden(true)
    }
}
