//
//  PictureMarks.swift
//  Role: what the marks on a pattern and on a map mean, the same in both apps: a ring where a spot was found, a dashed one where nothing
//        explains it, a dot where a phase or a fit puts one, a diamond where a second phase does, a cross where a reading is taken. Shape and
//        colour say the same thing, so a mark is told apart without colour, and each has the dark edge of `PictureLook`. Which kind a mark is
//        and where it stands are the app's.
//

import SwiftUI

/// The colours of the marks, one meaning each. A picture is dark ground in both appearances, so each has one value.
public nonisolated enum MarkInk: CaseIterable, Sendable {
    /// A spot, found or predicted.
    case spot
    /// A spot that was found and that nothing explains.
    case unexplained
    /// A spot of a second phase, or of a precipitate's variant in its matrix.
    case secondPhase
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

    /// The ink in sRGB, 0 to 255. Blue, orange and pink stay far apart for the common colour-vision deficiencies. Orange and yellow, and the
    /// two blues, do not: there the shape tells them apart (a dashed ring, a cross; a ring, an outline).
    var rgb: (red: Double, green: Double, blue: Double) {
        switch self {
        case .spot: (90, 216, 255)
        case .unexplained: (255, 162, 31)
        case .secondPhase: (255, 80, 130)
        case .measure: (255, 214, 10)
        case .region: (98, 180, 255)
        case .guide: (255, 255, 255)
        }
    }
}

/// The marks a spot of a pattern can have. One spot wears one mark: where it was found and explained the ring says both, and the dot shows only
/// where found and predicted lie visibly apart (`showsPrediction`), which is the thing to look at.
public nonisolated enum SpotMark: CaseIterable, Sendable {
    /// Found in the pattern, and explained by the phase where there is one: a solid ring.
    case found
    /// Found, and not explained: a dashed ring.
    case unexplained
    /// Where a phase, a template or a lattice fit puts a spot: a dot.
    case predicted
    /// Where a second phase, or a precipitate's variant beside its matrix, puts one: a diamond.
    case secondPhase

    /// The ring's radius on screen where the probe's own size is not known.
    public static let ringRadius: CGFloat = 8.5
    /// The dot's radius on screen; its dark edge is one point more.
    public static let dotRadius: CGFloat = 1.8
    /// The radius of a hollow dot, wide enough to see into.
    public static let hollowRadius: CGFloat = 2.4
    /// How far apart on screen a found and a predicted place are before both are drawn.
    static let visibleOffset: CGFloat = 2.5

    public var ink: MarkInk {
        switch self {
        case .found, .predicted: .spot
        case .unexplained: .unexplained
        case .secondPhase: .secondPhase
        }
    }

    /// Where a spot should be, not where one was found.
    var isPrediction: Bool { self == .predicted || self == .secondPhase }

    public var dash: [CGFloat] { self == .unexplained ? [4.2, 2.5] : [] }

    /// Whether the dot of a prediction is drawn inside the ring of the spot it explains.
    public static func showsPrediction(_ predicted: CGPoint, foundAt found: CGPoint, zoom: CGFloat = 1) -> Bool {
        hypot(predicted.x - found.x, predicted.y - found.y) * max(zoom, 0) >= visibleOffset
    }

    /// A dot's radius on screen for a spot of `strength`, its intensity over the strongest one's, 0 to 1. The area grows about as the
    /// intensity does, and the weakest dot stays in sight. For a label that has to clear it.
    public static func dotRadius(strength: Double) -> CGFloat { 1.2 + 2.2 * CGFloat(max(0, min(strength, 1)).squareRoot()) }

    /// The mark's line on screen: a hollow prediction's thinner than a ring's, so its middle stays open, the selected mark's heavier, and each half
    /// as wide again under Increase Contrast.
    func lineWidth(hollow: Bool = false, selected: Bool = false, increasedContrast: Bool = false) -> CGFloat {
        let width = selected ? PictureLook.selectedMarkWidth : hollow && isPrediction ? 1.2 : PictureLook.markWidth
        return increasedContrast ? 1.5 * width : width
    }

    /// The mark's outline at every one of `points`, in the points of a layer drawn at `zoom`. `radius` is a ring's, in the same points; a
    /// prediction has its own size on screen, each its own where `strengths` has one for it.
    func path(at points: [CGPoint], strengths: [Double] = [], hollow: Bool = false, radius: CGFloat? = nil, zoom: CGFloat = 1) -> Path {
        Path { path in
            for (i, p) in points.enumerated() {
                guard isPrediction else {
                    path.addEllipse(in: Self.box(p, radius ?? PictureLook.onScreen(Self.ringRadius, zoom: zoom)))
                    continue
                }
                let dot = hollow ? Self.hollowRadius : strengths.indices.contains(i) ? Self.dotRadius(strength: strengths[i]) : Self.dotRadius
                if self == .predicted {
                    path.addEllipse(in: Self.box(p, PictureLook.onScreen(dot, zoom: zoom)))
                } else {
                    // A diamond of the dot's area, and a point more: under that its corners are not seen.
                    let reach = PictureLook.onScreen(1.25 * dot + 1, zoom: zoom)
                    path.addLines([CGPoint(x: p.x, y: p.y - reach), CGPoint(x: p.x + reach, y: p.y), CGPoint(x: p.x, y: p.y + reach), CGPoint(x: p.x - reach, y: p.y)])
                    path.closeSubpath()
                }
            }
        }
    }

    private static func box(_ p: CGPoint, _ r: CGFloat) -> CGRect { CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r) }
}

extension GraphicsContext {
    /// Draws one kind of mark at every place in `points`, all in one pass, so a pattern of thousands costs two strokes. Its lines follow
    /// Increase Contrast by themselves.
    ///
    /// - Parameters:
    ///   - strengths: For a prediction, how bright each spot should be: its intensity over the strongest one's, 0 to 1, in the order of `points`.
    ///     The marks are then drawn larger and smaller. Without them all are `SpotMark.dotRadius`.
    ///   - hollow: For a prediction, only its outline: a spot that only double diffraction gives. All of these have one size.
    ///   - selected: Heavier lines, for the mark of the row in hand. A filled dot has none.
    ///   - radius: A ring's radius in the layer's own points, the probe's where it is known; nil for `SpotMark.ringRadius` on screen.
    ///   - zoom: The zoom of the layer this context is drawn in, 1 where the canvas is laid out in screen points.
    public nonisolated func drawSpots(_ mark: SpotMark, at points: [CGPoint], strengths: [Double] = [], hollow: Bool = false, selected: Bool = false,
                                      radius: CGFloat? = nil, zoom: CGFloat = 1) {
        guard !points.isEmpty else { return }
        let path = mark.path(at: points, strengths: strengths, hollow: hollow, radius: radius, zoom: zoom)
        if mark.isPrediction, !hollow {
            // A dot is filled: its edge is a stroke of its own width under it.
            let edge = PictureLook.onScreen(2 * PictureLook.edge, zoom: zoom)
            stroke(path, with: .color(.black.opacity(PictureLook.edgeOpacity)), lineWidth: edge)
            fill(path, with: .color(mark.ink.color))
        } else {
            let width = mark.lineWidth(hollow: hollow, selected: selected, increasedContrast: environment.colorSchemeContrast == .increased)
            strokeOnPicture(path, with: mark.ink.color, width: width, dash: mark.dash, zoom: zoom)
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
    private let hollow: Bool

    /// - Parameter hollow: The outline of a prediction, as `drawSpots` draws one that only double diffraction gives.
    public init(_ mark: SpotMark, hollow: Bool = false) {
        self.mark = mark
        self.hollow = hollow
    }

    public var body: some View {
        let (shown, outlined) = (mark, hollow)
        Canvas { context, size in
            context.drawSpots(shown, at: [CGPoint(x: size.width / 2, y: size.height / 2)], hollow: outlined, radius: 5.5)
        }
        .frame(width: Self.side, height: Self.side)
        .pictureMarks()
        .accessibilityHidden(true)
    }
}
