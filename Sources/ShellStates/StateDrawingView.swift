//
//  StateDrawingView.swift
//  Role: draws a `StateDrawing` in the window's own ink, at any size, light and dark. Decoration: VoiceOver passes over it.
//

import SwiftUI

public struct StateDrawingView: View {
    private let drawing: StateDrawing
    private let filled: Double?

    /// - Parameter filled: how much of a file has arrived, 0...1: that share stands in full, from the top, and the rest is a hint. Nil draws all.
    public init(_ drawing: StateDrawing, filled: Double? = nil) {
        self.drawing = drawing
        self.filled = filled
    }

    /// The share of the ink the strongest mark takes: quieter than the words under it.
    private static let ink = 0.5

    public var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / StateDrawing.width, y: size.height / StateDrawing.height)
            let marks = drawing.marks
            for (index, mark) in marks.enumerated() {
                let share = StateDrawing.share(of: index, in: marks.count, filled: filled)
                let shading = GraphicsContext.Shading.color(.primary.opacity(mark.strength * Self.ink * share))
                switch mark {
                case .dot(let centre, let radius, _):
                    let box = CGRect(x: centre.x - radius, y: centre.y - radius, width: 2 * radius, height: 2 * radius)
                    context.fill(Path(ellipseIn: box), with: shading)
                case .area(let points, _):
                    context.fill(Self.path(points, closed: true), with: shading)
                case .line(let points, let width, _):
                    context.stroke(Self.path(points, closed: false), with: shading,
                                   style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .aspectRatio(StateDrawing.width / StateDrawing.height, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private static func path(_ points: [StateDrawing.Point], closed: Bool) -> Path {
        var path = Path()
        path.addLines(points.map { CGPoint(x: $0.x, y: $0.y) })
        if closed { path.closeSubpath() }
        return path
    }
}
