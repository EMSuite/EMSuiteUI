//
//  CanvasGeometry.swift
//  Role: where a picture's pixels are on screen, and back. Image coordinates are in pixels, x to the right and y down, with (0, 0) at the
//        top left corner of the first pixel, so its centre is (0.5, 0.5). An app that counts from pixel centres, so that (0, 0) is the middle
//        of the first pixel, subtracts 0.5 from both on the way out and adds it on the way in. Lengths and angles are the same. Screen
//        points count from the pane's top left corner.
//

import ShellControls
import SwiftUI

public nonisolated struct CanvasGeometry: Equatable, Sendable {
    /// The picture in pixels.
    public var image: CGSize
    /// The view the picture is drawn in.
    public var pane: CGSize
    /// The part of the pane nothing lies over: a mark's text and buttons and the loupe stay in it.
    public var clear: CGRect
    /// What lies over the clear part after all, such as an app's zoom buttons: a mark's text and buttons keep off it.
    public var covered: [CGRect]
    /// The picture's size at the fit.
    public var box: CGSize
    /// The middle of the picture at the fit, in the pane; the zoom is about it.
    public var center: CGPoint
    public var zoom: CGFloat
    /// The picture's move after the zoom, in points.
    public var offset: CGSize

    /// - Parameters:
    ///   - fit: Where the whole picture stands at 1x, in the pane's points; nil: the whole pane. A picture of another shape stands in its middle.
    ///   - clear: The part of the pane nothing lies over; nil: the whole pane.
    ///   - covered: What lies over the clear part after all, in the pane's points.
    public init(image: CGSize, pane: CGSize, fit: CGRect? = nil, clear: CGRect? = nil, covered: [CGRect] = [], zoom: ZoomPan = ZoomPan()) {
        let whole = CGRect(origin: .zero, size: pane)
        let fit = fit ?? whole
        self.image = image
        self.pane = pane
        self.clear = clear ?? whole
        self.covered = covered
        self.box = Self.fitted(image, in: fit.size)
        self.center = CGPoint(x: fit.midX, y: fit.midY)
        self.zoom = zoom.drawZoom
        self.offset = zoom.effectiveOffset
    }

    /// The largest size of the image's shape inside `pane`; zero for an image or a pane without a size.
    public static func fitted(_ image: CGSize, in pane: CGSize) -> CGSize {
        guard image.width > 0, image.height > 0, pane.width > 0, pane.height > 0 else { return .zero }
        let scale = min(pane.width / image.width, pane.height / image.height)
        return CGSize(width: image.width * scale, height: image.height * scale)
    }

    /// Points on screen per image pixel; 0 when there is nothing to draw.
    public var pointsPerPixel: CGFloat { image.width > 0 ? box.width / image.width * zoom : 0 }

    public func point(ofPixel pixel: CGPoint) -> CGPoint {
        CGPoint(x: center.x + (pixel.x - image.width / 2) * pointsPerPixel + offset.width,
                y: center.y + (pixel.y - image.height / 2) * pointsPerPixel + offset.height)
    }

    /// The image point under a screen point; it can lie outside the picture. Nil when nothing is drawn.
    public func pixel(at point: CGPoint) -> CGPoint? {
        guard pointsPerPixel > 0 else { return nil }
        return CGPoint(x: (point.x - center.x - offset.width) / pointsPerPixel + image.width / 2,
                       y: (point.y - center.y - offset.height) / pointsPerPixel + image.height / 2)
    }

    /// A screen point from the middle the zoom is about: what `ZoomPan` takes as an anchor.
    public func anchor(for point: CGPoint) -> CGPoint { CGPoint(x: point.x - center.x, y: point.y - center.y) }

    /// A screen point from the top left corner of the picture at the fit: what `PaneZoomModel.pointer` and the wheel take.
    func inBox(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x - center.x + box.width / 2, y: point.y - center.y + box.height / 2) }

    /// The nearest point inside the picture.
    public func clamped(_ pixel: CGPoint) -> CGPoint {
        CGPoint(x: min(max(pixel.x, 0), image.width), y: min(max(pixel.y, 0), image.height))
    }

    /// The same picture in a small pane with `pixel` at its centre, `magnification` times larger than here: the loupe.
    public func loupe(at pixel: CGPoint, size: CGFloat, magnification: CGFloat) -> CanvasGeometry {
        var loupe = self
        loupe.pane = CGSize(width: size, height: size)
        loupe.clear = CGRect(origin: .zero, size: loupe.pane)
        loupe.covered = []
        loupe.center = CGPoint(x: size / 2, y: size / 2)
        loupe.zoom = zoom * magnification
        loupe.offset = CGSize(width: (image.width / 2 - pixel.x) * loupe.pointsPerPixel, height: (image.height / 2 - pixel.y) * loupe.pointsPerPixel)
        return loupe
    }
}
