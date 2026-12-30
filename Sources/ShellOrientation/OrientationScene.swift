//
//  OrientationScene.swift
//  Role: the orientation figures as the app exports them (ShellExport's `FigureScene`, drawn as PDF, SVG and PNG): pole figures side by
//        side with one colour bar, a colour key, the misorientation chart. Lines and names stay vector; the density is a picture.
//

import CoreGraphics
import Foundation
import ShellExport

public nonisolated enum OrientationScene {
    private static let grey = FigureColor(gray: 0.35)
    private static let gridGrey = FigureColor(gray: 0, alpha: 0.18)
    /// Pixels along a figure's longer edge: over 600 dpi in a 45 mm column.
    private static let pixels = 1100

    // MARK: Pole figures

    /// `figures` in rows, two at 90 mm and three from 140 mm, with one colour scale (`lut`, 256 RGBA entries) under them.
    public static func figures(_ figures: [OrientationFigure], title: String, lut: [UInt8], contours: Bool = true, style: FigureStyle = FigureStyle())
        -> FigureScene {
        let t = style.typeSize, width = style.widthPoints, gap = 2 * t
        let columns = max(1, min(style.width == .mm90 ? 2 : 3, figures.count))
        let column = (width - Double(columns - 1) * gap) / Double(columns)
        let top = OrientationFigure.sharedPeak(figures)
        var layers: [FigureLayer] = [.text(FigureText(title, at: FigurePoint(x: 0, y: t), bold: true))]
        var y = 2 * t
        for start in stride(from: 0, to: figures.count, by: columns) {
            var below = y
            for (n, figure) in figures[start..<min(start + columns, figures.count)].enumerated() {
                let made = panel(figure, lut: lut, top: top, contours: contours, x: Double(n) * (column + gap), y: y, width: column, typeSize: t)
                layers += made.layers
                below = max(below, made.below)
            }
            y = below + 1.5 * t
        }
        if top > 0 {
            let barWidth = min(width - 5 * t, 45 * FigureScene.pointsPerMillimetre), entries = lut.count / 4
            let strip = FigureRaster(width: entries, height: 1, format: .rgb8, pixels: (0..<entries).flatMap { lut[4 * $0..<4 * $0 + 3] })
            layers.append(.raster(strip, frame: FigureRect(x: 0, y: y, width: barWidth, height: t)))
            layers.append(.path(.rectangle(FigureRect(x: 0, y: y, width: barWidth, height: t), stroke: .black, fill: nil)))
            // The number of 1, "no texture", where the scale has room for it.
            var marks = [(0.0, "0")]
            if barWidth / top > 2.2 * t, barWidth * (1 - 1 / top) > 3 * t { marks.append((1, "1")) }
            marks.append((top, number(top)))
            for (value, text) in marks {
                layers.append(.text(FigureText(text, at: FigurePoint(x: value / top * barWidth, y: y + 2.2 * t),
                                               anchor: value == 0 ? .start : value == top ? .end : .middle)))
            }
            layers.append(.text(FigureText("× random", at: FigurePoint(x: barWidth + 0.6 * t, y: y + 0.85 * t), color: grey)))
            y += 2.6 * t
        }
        if let line = OrientationFigure.caption(figures, contours: contours) {
            for part in wrapped(line, width: width, size: t) {
                y += 1.2 * t
                layers.append(.text(FigureText(part, at: FigurePoint(x: 0, y: y), color: grey)))
            }
        }
        y += 0.4 * t
        return FigureScene(style: style, heightMM: y / FigureScene.pointsPerMillimetre, layers: layers)
    }

    /// `text` broken at spaces into lines about `width` wide, half the type size a character.
    private static func wrapped(_ text: String, width: Double, size: Double) -> [String] {
        text.split(separator: " ").reduce(into: [String]()) { lines, word in
            if let last = lines.last, Double(last.count + word.count + 1) * 0.5 * size <= width { lines[lines.count - 1] = last + " " + word } else { lines.append(String(word)) }
        }
    }

    private static func panel(_ figure: OrientationFigure, lut: [UInt8], top: Double, contours: Bool, x: Double, y: Double, width: Double,
                              typeSize t: Double) -> (layers: [FigureLayer], below: Double) {
        let place = Placed(figure.region, x: x, y: y + 1.6 * t, side: width, typeSize: t)
        var below = place.below
        var layers: [FigureLayer] = [.text(FigureText(figure.heading, at: FigurePoint(x: x, y: y + t), bold: true))]
        if let raster = figure.raster(lut: lut, top: top, side: pixels) { layers.append(place.picture(raster)) }
        for line in figure.region.grid(tilt: 30, azimuth: 45) where figure.density == nil {
            layers += place.inside(line, colour: gridGrey, width: 0.35)
        }
        if contours, let density = figure.density {
            let levels = DensityField.levels(peak: top)
            for (level, lines) in zip(levels, density.contours(levels, in: figure.region)) {
                let colour = FigureColor(gray: DensityField.inkIsDark(at: level, top: top, lut: lut) ? 0 : 1, alpha: level == 1 ? 0.9 : 0.6)
                for line in lines { layers += place.inside(line, colour: colour, width: level == 1 ? 0.6 : 0.35) }
            }
        }
        if figure.density == nil {
            layers.append(.markers(FigureMarkers(shape: .circle, centers: figure.points.map(place.point), size: figure.points.count > 1500 ? 0.8 : 1.4,
                                                 stroke: nil, fill: FigureColor(red: 0, green: 0.35, blue: 0.75, alpha: 0.6))))
            layers.append(.text(FigureText(figure.pointCaption, at: FigurePoint(x: x, y: below + 1.3 * t), color: grey)))
            below += 1.6 * t
        }
        return (layers + place.frame(), below)
    }

    // MARK: The key

    /// The colour key with its corners named, `side` millimetres wide and high at most.
    public static func key(_ key: OrientationKey, title: String, side: Double = 45, style: FigureStyle = FigureStyle()) -> FigureScene {
        let t = style.typeSize, room = min(side * FigureScene.pointsPerMillimetre, style.widthPoints)
        let place = Placed(key.region, x: 0, y: 1.8 * t, side: room, typeSize: t)
        let layers: [FigureLayer] = [.text(FigureText(title, at: FigurePoint(x: 0, y: t), bold: true)), place.picture(key.raster(side: pixels))]
        return FigureScene(style: style, heightMM: (place.below + 0.4 * t) / FigureScene.pointsPerMillimetre, layers: layers + place.frame())
    }

    /// The same colours and names as part of another figure, a map's: their top left at `corner`, `side` points wide and high at most. `below`
    /// is where they end.
    public static func parts(of key: OrientationKey, at corner: FigurePoint, side: Double, style: FigureStyle) -> (layers: [FigureLayer], below: Double) {
        let place = Placed(key.region, x: corner.x, y: corner.y, side: side, typeSize: style.typeSize)
        return ([place.picture(key.raster(side: pixels))] + place.frame(), place.below)
    }

    // MARK: Misorientations

    /// The misorientation chart: percent of the boundaries in each bin against the angle, the random curve as a line.
    public static func misorientations(_ histogram: MisorientationHistogram, title: String, style: FigureStyle = FigureStyle()) -> FigureScene {
        let t = style.typeSize, width = style.widthPoints
        let highest = max(histogram.bins.map(\.percent).max() ?? 0, histogram.random?.max() ?? 0)
        let yTicks = FigurePlot.ticks(low: 0, high: max(highest, 1)), top = max(highest * 1.05, 1)
        let low = histogram.bins.first?.range.lowerBound ?? 0, high = histogram.bins.last?.range.upperBound ?? 1
        let plot = FigureRect(x: 3 * t, y: 3.4 * t, width: width - 3.5 * t, height: 0.5 * width)
        func px(_ angle: Double) -> Double { plot.x + (angle - low) / (high - low) * plot.width }
        func py(_ percent: Double) -> Double { plot.y + plot.height * (1 - percent / top) }

        var layers: [FigureLayer] = [
            .text(FigureText(title, at: FigurePoint(x: 0, y: t), bold: true)),
            .text(FigureText("Boundaries (%)", at: FigurePoint(x: 0, y: 2.6 * t))),
        ]
        for tick in yTicks where tick <= top {
            layers.append(.path(FigurePath(points: [FigurePoint(x: plot.x, y: py(tick)), FigurePoint(x: plot.x + plot.width, y: py(tick))],
                                           stroke: FigureColor(gray: 0.85), lineWidth: 0.35)))
            layers.append(.text(FigureText(number(tick), at: FigurePoint(x: plot.x - 0.5 * t, y: py(tick) + 0.35 * t), anchor: .end)))
        }
        for bin in histogram.bins where bin.count > 0 {
            let left = px(bin.range.lowerBound), right = px(bin.range.upperBound)
            let colour = bin.isHighAngle ? FigureColor(red: 0, green: 0.4, blue: 0.8) : FigureColor(red: 0.55, green: 0.74, blue: 0.93)
            layers.append(.path(.rectangle(FigureRect(x: left + 0.2, y: py(bin.percent), width: max(right - left - 0.4, 0.2),
                                                      height: plot.y + plot.height - py(bin.percent)), fill: colour)))
        }
        if let random = histogram.random {
            let points = zip(histogram.bins, random).map { FigurePoint(x: px(($0.range.lowerBound + $0.range.upperBound) / 2), y: py($1)) }
            layers.append(.path(FigurePath(points: points, stroke: FigureColor(gray: 0.2), lineWidth: 0.9)))
        }
        layers.append(.path(FigurePath(points: [FigurePoint(x: plot.x, y: plot.y + plot.height), FigurePoint(x: plot.x + plot.width, y: plot.y + plot.height)])))
        for tick in FigurePlot.ticks(low: low, high: high) where tick >= low && tick <= high {
            layers.append(.text(FigureText(number(tick), at: FigurePoint(x: px(tick), y: plot.y + plot.height + 1.2 * t), anchor: .middle)))
        }
        layers.append(.text(FigureText("Misorientation angle (°)", at: FigurePoint(x: plot.x + plot.width / 2, y: plot.y + plot.height + 2.6 * t), anchor: .middle)))
        var y = plot.y + plot.height + 3.2 * t
        let caption = [histogram.highAngleText, histogram.random == nil ? nil : "line: randomly turned grains"].compactMap(\.self).joined(separator: "; ")
        if !caption.isEmpty {
            layers.append(.text(FigureText(caption, at: FigurePoint(x: 0, y: y + t), color: grey)))
            y += 1.4 * t
        }
        return FigureScene(style: style, heightMM: y / FigureScene.pointsPerMillimetre, layers: layers)
    }

    /// "4.2", "0.5", "20": a number of a figure, with a point in every locale, as journals want it.
    private static func number(_ value: Double) -> String {
        let text = String(format: abs(value) < 100 ? "%.1f" : "%.0f", value)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }

    // MARK: A region on the page

    /// A region on the page with its names, from `(x, y)` down, as large as a square of `side` allows.
    private struct Placed {
        let region: SphereRegion
        let fit: FigureFit
        let x: Double
        let y: Double
        /// Where it ends.
        let below: Double
        let typeSize: Double

        init(_ region: SphereRegion, x: Double, y: Double, side: Double, typeSize: Double) {
            // Half the outline's stroke lies outside it.
            let margin = 0.5
            // Helvetica's digits are 0.556 of the size wide; a bar sits over its digit and takes no width.
            let sizes = region.corners.map { CGSize(width: Double($0.text.count) * 0.556 * typeSize, height: typeSize) }
            let fit = FigureFit(region, sizes: sizes, in: CGSize(width: side - 2 * margin, height: side - 2 * margin), gap: 0.4 * typeSize)
            let used = fit.used
            self.region = region
            self.fit = fit
            self.x = x + margin
            self.y = y - Double(used.minY) + margin
            self.typeSize = typeSize
            below = y + Double(used.height) + 2 * margin
        }

        func point(_ place: SIMD2<Double>) -> FigurePoint {
            let p = fit.point(place)
            return FigurePoint(x: x + Double(p.x), y: y + Double(p.y))
        }

        /// The picture, white outside the outline: the page has no clipping, and the outline's stroke covers the steps.
        func picture(_ raster: SphereRaster) -> FigureLayer {
            var rgb = [UInt8](repeating: 255, count: raster.width * raster.height * 3)
            for row in 0..<raster.height {
                for column in 0..<raster.width {
                    let place = SIMD2(region.x.lowerBound + (Double(column) + 0.5) / Double(raster.width) * region.width,
                                      region.y.upperBound - (Double(row) + 0.5) / Double(raster.height) * region.height)
                    guard region.direction(at: place) != nil else { continue }
                    let from = 4 * (row * raster.width + column), to = 3 * (row * raster.width + column)
                    for channel in 0..<3 { rgb[to + channel] = raster.rgba[from + channel] }
                }
            }
            let frame = FigureRect(x: x + Double(fit.picture.minX), y: y + Double(fit.picture.minY), width: Double(fit.picture.width),
                                   height: Double(fit.picture.height))
            return .raster(FigureRaster(width: raster.width, height: raster.height, format: .rgb8, pixels: rgb), frame: frame)
        }

        /// The parts of a line that lie in the region.
        func inside(_ line: [SIMD2<Double>], colour: FigureColor, width: Double) -> [FigureLayer] {
            region.clipped(line).map { .path(FigurePath(points: $0.map(point), stroke: colour, lineWidth: width)) }
        }

        /// The outline and the names, last so they lie on top.
        func frame() -> [FigureLayer] {
            var layers: [FigureLayer] = [.path(FigurePath(points: region.outline.map(point), closed: true, stroke: .black, lineWidth: 0.7))]
            for (corner, frame) in zip(region.corners, fit.labels) {
                if corner.placement == .inside {
                    layers.append(.markers(FigureMarkers(shape: .plus, centers: [point(corner.place)], size: 0.7 * typeSize, stroke: .black)))
                }
                layers.append(.text(FigureText(corner.text, at: FigurePoint(x: x + Double(frame.midX), y: y + Double(frame.minY) + 0.85 * typeSize),
                                               anchor: .middle)))
            }
            return layers
        }
    }
}
