//
//  PictureTouch.swift
//  Role: what a map worked by touch draws over its picture beside the regions: the cross on the pixel being read and the round buttons
//        in the corner.
//

import ShellControls
import SwiftUI

extension PictureLook {
    /// Words and symbols on a picture grow this far with the text size setting: beyond it they would cover the picture they name.
    static let largestType = DynamicTypeSize.xxxLarge
}

/// Four strokes that point at a pixel and leave it free: the pixel's own mark is a few points wide and lies under the finger.
struct ProbeCross: View {
    let pixel: (x: Int, y: Int)
    let scanWidth: Int
    let scanHeight: Int
    let zoom: CGFloat

    var body: some View {
        Canvas { context, size in
            guard scanWidth > 0, scanHeight > 0 else { return }
            let sx = size.width / CGFloat(scanWidth), sy = size.height / CGFloat(scanHeight)
            let centre = CGPoint(x: (CGFloat(pixel.x) + 0.5) * sx, y: (CGFloat(pixel.y) + 0.5) * sy)
            let gapX = sx / 2 + PictureLook.onScreen(5, zoom: zoom), gapY = sy / 2 + PictureLook.onScreen(5, zoom: zoom)
            let arm = PictureLook.onScreen(12, zoom: zoom)
            var path = Path()
            for sign in [CGFloat(-1), 1] {
                path.move(to: CGPoint(x: centre.x + sign * gapX, y: centre.y)); path.addLine(to: CGPoint(x: centre.x + sign * (gapX + arm), y: centre.y))
                path.move(to: CGPoint(x: centre.x, y: centre.y + sign * gapY)); path.addLine(to: CGPoint(x: centre.x, y: centre.y + sign * (gapY + arm)))
            }
            context.strokeOnPicture(path, with: .white, zoom: zoom)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A button on a picture: the symbol on a round dark plate, 44 pt to the finger.
struct PictureButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    init(_ symbol: String, label: String, action: @escaping () -> Void) {
        self.symbol = symbol; self.label = label; self.action = action
    }

    var body: some View {
        Button(action: action) {
            PictureButtonFace(symbol: symbol)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// What a button or a menu on a picture looks like.
struct PictureButtonFace: View {
    let symbol: String
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Image(systemName: symbol)
            .font(.body.weight(.semibold))
            .dynamicTypeSize(...PictureLook.largestType)
            .foregroundStyle(.white.opacity(isEnabled ? 1 : 0.4))
            .frame(width: 30, height: 30)
            .background(.black.opacity(PictureLook.plateOpacity), in: Circle())
            .frame(width: PictureControlMetrics.target, height: PictureControlMetrics.target)
            .contentShape(Rectangle())
    }
}
