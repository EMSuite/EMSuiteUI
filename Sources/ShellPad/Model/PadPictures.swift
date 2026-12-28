//
//  PadPictures.swift
//  Role: where the pictures stand in the free area: one picture edge to edge under the glass, or a main picture with linked ones: an equal
//        beside or below it, a small one in its corner, a strip under it, a spectrum. Plain arithmetic, no SwiftUI.
//

import CoreGraphics
import Foundation

/// Where a step's further picture stands. The first picture of a step is its main one and has no place of its own.
public nonisolated enum PadPicturePlace: Equatable, Sendable {
    /// Beside or below the main picture, whichever shows more of both.
    case equal
    /// Small in the main picture's top right corner, beside it where both fit, below it in a tall window.
    case inset
    /// Under everything else, as wide as the area: a scan's overview.
    case strip
}

/// What a picture is, as far as its place depends on it.
public nonisolated enum PadPictureKind: Equatable, Sendable {
    /// Data pixels in their proportions.
    case image
    /// Drawn for whatever room it has: a simulated pattern, a crystal.
    case field
    /// A curve over an axis. It takes the room it has, one above the other with a picture, and has the zoom buttons at its top, because its
    /// axis and its small peaks are below.
    case spectrum
}

/// One picture of a step: its name on screen and its size in data pixels.
public nonisolated struct PadPicture: Identifiable, Equatable, Sendable {
    public let id: String
    /// What the picture shows ("Virtual image"), for the zoom buttons and VoiceOver.
    public let name: String
    /// Width and height as the picture is drawn: pixels, corrected for scan steps that are not square. Only an `.image` needs it.
    public let size: CGSize
    public let place: PadPicturePlace
    public let kind: PadPictureKind

    public init(id: String, name: String, size: CGSize, place: PadPicturePlace = .equal, kind: PadPictureKind = .image) {
        self.id = id
        self.name = name
        self.size = size
        self.place = place
        self.kind = kind
    }

    /// The same picture in another's place.
    func at(_ place: PadPicturePlace) -> PadPicture { PadPicture(id: id, name: name, size: size, place: place, kind: kind) }

    /// The picture as large as `box` lets it be; nothing for an image without a size.
    func fitted(in box: CGSize) -> CGSize { kind == .image ? PadPictureLayout.fitted(size, in: box) : box }
}

/// The place of one picture on screen, in the window's coordinates.
public nonisolated struct PadPictureSlot: Identifiable, Equatable, Sendable {
    public let id: String
    /// What the zoomed picture may fill, and is clipped to: the whole window for one picture, its part of the free area for several.
    public let cell: CGRect
    /// The part of the cell no glass covers: what is drawn on the picture's corners (a scale bar, a name) stays in it.
    public let clear: CGRect
    /// The picture at 1x, whole and undistorted.
    public let fit: CGRect

    /// The smallest rectangle with the fitted picture at its centre that covers the cell, for a view that zooms about its own centre
    /// (`ImageViewport(pane:)`): the picture stands off the cell's centre because the glass is not the same on every side.
    public var centredPane: CGRect {
        let half = CGSize(width: max(fit.midX - cell.minX, cell.maxX - fit.midX), height: max(fit.midY - cell.minY, cell.maxY - fit.midY))
        return CGRect(x: fit.midX - half.width, y: fit.midY - half.height, width: 2 * half.width, height: 2 * half.height)
    }

    /// The part of the picture that can be seen at `zoom` and `offset` (screen points, applied after the zoom, as `ZoomPan` has them).
    public func visible(zoom: CGFloat = 1, offset: CGSize = .zero) -> CGRect {
        let size = CGSize(width: fit.width * zoom, height: fit.height * zoom)
        let drawn = CGRect(x: fit.midX + offset.width - size.width / 2, y: fit.midY + offset.height - size.height / 2,
                           width: size.width, height: size.height)
        let seen = drawn.intersection(clear)
        return seen.isNull ? CGRect(origin: clear.origin, size: .zero) : seen
    }
}

/// The arrangement of a step's pictures.
public nonisolated enum PadPictureLayout {
    static let gap: CGFloat = 12
    /// How much more a point of the main picture counts than one of the second.
    static let mainWeight: CGFloat = 1.6
    /// The second picture is never drawn coarser than this many points for one data pixel.
    static let secondPointsPerPixel: CGFloat = 6

    /// The slots of a step's pictures: the main one first, then the second, then the strip. A step has one of each at most; more are not placed.
    ///
    /// - Parameters:
    ///   - keyed: The picture the colour key belongs to, where the layout has a key; nil for the first. No picture starts higher than under its
    ///     key, so the key is never on the data, however far that is zoomed.
    public static func slots(_ pictures: [PadPicture], keyed: PadPicture.ID? = nil, in layout: PadFrameLayout) -> [PadPictureSlot] {
        guard let main = pictures.first else { return [] }
        let further = pictures.dropFirst(), second = further.first { $0.place != .strip }, strip = further.first { $0.place == .strip }
        let free = layout.free, key = second != nil && keyed == second?.id ? layout.key : nil
        if let strip { return slots(main, second, strip: strip, in: free, keyOverSecond: key) }
        guard let second else {
            let top = layout.key == nil ? 0 : layout.free.minY
            let cell = CGRect(x: 0, y: top, width: layout.window.width, height: max(0, layout.window.height - top))
            return [PadPictureSlot(id: main.id, cell: cell, clear: layout.free, fit: centred(main.fitted(in: free.size), in: free))]
        }
        return two(main, second, in: free, keyOverSecond: key)
    }

    private static func two(_ main: PadPicture, _ second: PadPicture, in free: CGRect, keyOverSecond key: CGRect?) -> [PadPictureSlot] {
        if main.kind == .spectrum || second.kind == .spectrum { return withSpectrum(main, second, in: free) }
        return second.place == .inset ? withInset(main, second, in: free, keyOverSecond: key) : pair(main, second, in: free, keyOverSecond: key)
    }

    /// The strip under the others, as wide as the area and at most a good quarter of its height. A square scan is no strip, and a low area
    /// has no height to give: there it stands in the corner or beside the main picture.
    private static func slots(_ main: PadPicture, _ second: PadPicture?, strip: PadPicture, in free: CGRect, keyOverSecond key: CGRect?) -> [PadPictureSlot] {
        let isLow = free.height < 0.62 * free.width
        if isLow, let second {
            let width = 0.4 * (free.width - gap)
            let column = CGRect(x: free.maxX - width, y: free.minY, width: width, height: free.height)
            let rest = CGRect(x: free.minX, y: free.minY, width: max(0, free.width - width - gap), height: free.height)
            let place = centred(strip.fitted(in: column.size), in: column)
            return two(main, second, in: rest, keyOverSecond: key) + [slot(strip, place, place)]
        }
        if second == nil, isLow || abs(strip.size.width - strip.size.height) < 0.2 * strip.size.width {
            return isLow ? pair(main, strip, in: free) : withInset(main, strip, in: free, keyOverSecond: nil)
        }
        let size = strip.fitted(in: CGSize(width: free.width, height: 0.275 * free.height))
        let place = CGRect(x: free.midX - size.width / 2, y: free.maxY - size.height, width: size.width, height: size.height)
        let rest = CGRect(x: free.minX, y: free.minY, width: free.width, height: max(0, free.height - size.height - (size.height > 0 ? gap : 0)))
        let others = second.map { two(main, $0, in: rest, keyOverSecond: key) } ?? [slot(main, rest, centred(main.fitted(in: rest.size), in: rest))]
        return others + [slot(strip, place, place)]
    }

    /// The main picture over the whole area and a small one in its top right corner: beside it where that costs the main one next to nothing,
    /// below it in a tall area.
    static func withInset(_ main: PadPicture, _ inset: PadPicture, in free: CGRect, keyOverSecond key: CGRect?) -> [PadPictureSlot] {
        if main.kind == .image, free.height > 1.2 * free.width {
            let area = key.map(free.union) ?? free, gap = key?.height ?? Self.gap
            let first = main.fitted(in: CGSize(width: area.width, height: 0.68 * area.height))
            let second = inset.fitted(in: CGSize(width: area.width, height: max(0, min(area.height - first.height - gap, 0.4 * area.height))))
            let top = area.minY + max(0, area.height - first.height - gap - second.height) / 2
            // The cells reach the area's sides, so a zoomed picture has room.
            let upper = CGRect(x: area.minX, y: area.minY, width: area.width, height: top - area.minY + first.height)
            let lower = CGRect(x: area.minX, y: upper.maxY + gap, width: area.width, height: max(0, area.maxY - upper.maxY - gap))
            return [slot(main, upper, CGRect(x: area.midX - first.width / 2, y: top, width: first.width, height: first.height)),
                    slot(inset, lower, CGRect(x: area.midX - second.width / 2, y: lower.minY, width: second.width, height: second.height))]
        }
        let side = min(max(0.3 * min(free.width, free.height), 96), 300, free.width, free.height)
        let small = inset.fitted(in: CGSize(width: side, height: side)), whole = main.fitted(in: free.size)
        let besideWidth = max(0, free.width - small.width - gap)
        if main.kind == .image, besideWidth >= 0.92 * whole.width {
            let beside = CGRect(x: free.minX, y: free.minY, width: besideWidth, height: free.height)
            let place = CGRect(x: free.maxX - small.width, y: free.minY, width: small.width, height: small.height)
            return [slot(main, beside, centred(main.fitted(in: beside.size), in: beside)), slot(inset, place, place)]
        }
        // In the corner of what is drawn, clear of its edge; a key above the small one stands on the ground, so that one starts at the top.
        let edge = PadMetrics.cornerInset, fit = centred(whole, in: free)
        let place = CGRect(x: max(free.minX, fit.maxX - edge - small.width), y: key == nil ? fit.minY + edge : free.minY, width: small.width, height: small.height)
        return [slot(main, free, fit), slot(inset, place, place)]
    }

    /// A spectrum with a picture, in the order given: one above the other, the spectrum with a third of the height at least; side by side in a
    /// low and wide area.
    static func withSpectrum(_ first: PadPicture, _ second: PadPicture, in free: CGRect) -> [PadPictureSlot] {
        guard let picture = [first, second].first(where: { $0.kind != .spectrum }) else { return pair(first, second, in: free) }
        let isBeside = free.width > 560 && free.height < max(430, 0.5 * free.width)
        let box = isBeside ? CGSize(width: 0.52 * free.width, height: free.height) : CGSize(width: free.width, height: 0.66 * free.height - gap)
        let size = picture.fitted(in: CGSize(width: box.width, height: max(0, box.height)))
        let isFirst = first.id == picture.id
        let one: CGRect, other: CGRect
        if isBeside {
            one = CGRect(x: isFirst ? free.minX : free.maxX - size.width, y: free.minY, width: size.width, height: free.height)
            other = CGRect(x: isFirst ? one.maxX + gap : free.minX, y: free.minY, width: max(0, free.width - size.width - gap), height: free.height)
        } else {
            one = CGRect(x: free.minX, y: isFirst ? free.minY : free.maxY - size.height, width: free.width, height: size.height)
            other = CGRect(x: free.minX, y: isFirst ? one.maxY + gap : free.minY, width: free.width, height: max(0, free.height - size.height - gap))
        }
        return [first, second].map { $0.id == picture.id ? slot($0, one, centred(size, in: one)) : slot($0, other, other) }
    }

    /// Where the colour key stands: on the ground right above the part of its picture that can be seen, ending where that ends.
    public static func key(above visible: CGRect, in layout: PadFrameLayout) -> CGRect {
        CGRect(x: layout.free.minX, y: visible.minY - PadMetrics.keyHeight, width: max(0, visible.maxX - layout.free.minX), height: PadMetrics.keyHeight)
    }

    /// The corner of the zoom buttons: with one picture the free area's bottom right one, with several the main picture's, unless that is too
    /// small for them; a spectrum's top right one. `slots` starts with the main picture. It does not follow the zoom: the buttons stay under
    /// the finger that presses them.
    public static func zoomCorner(_ slots: [PadPictureSlot], main kind: PadPictureKind = .image, in layout: PadFrameLayout) -> CGPoint {
        var area = layout.free
        if kind == .spectrum, let main = slots.first?.fit { return CGPoint(x: main.maxX - PadMetrics.cornerInset, y: main.minY + PadMetrics.cornerInset) }
        if slots.count > 1, let main = slots.first?.fit, main.height >= PadMetrics.zoomPictureLeastHeight,
           main.width >= PadMetrics.zoomWidth + 2 * PadMetrics.cornerInset {
            area = main
        }
        return CGPoint(x: area.maxX - PadMetrics.cornerInset, y: area.maxY - PadMetrics.cornerInset)
    }

    /// The pan of a zoomed picture whose fitted size has changed from `old` to `new` (the tray opened, the window turned), so the same part
    /// of the picture stays in the middle: a pan is kept in screen points.
    public static func pan(_ offset: CGSize, from old: CGSize, to new: CGSize) -> CGSize {
        guard old.width > 0, old.height > 0, new.width > 0, new.height > 0 else { return offset }
        return CGSize(width: offset.width * new.width / old.width, height: offset.height * new.height / old.height)
    }

    /// Two pictures: every split of the area is tried, side by side and one above the other, and the one that shows most wins.
    ///
    /// - Parameters:
    ///   - keyOverSecond: The key's strip above `free`, when the key belongs to the second picture. One above the other, the key then stands
    ///     between the two, and the first picture gets the strip.
    static func pair(_ main: PadPicture, _ second: PadPicture, in free: CGRect, keyOverSecond: CGRect? = nil) -> [PadPictureSlot] {
        func area(_ isStacked: Bool) -> CGRect { isStacked ? keyOverSecond.map(free.union) ?? free : free }
        func gap(_ isStacked: Bool) -> CGFloat { isStacked ? keyOverSecond?.height ?? Self.gap : Self.gap }
        struct Split { var isStacked: Bool; var main, second: CGSize }
        let secondCap = second.kind != .image ? free.size : CGSize(width: second.size.width * secondPointsPerPixel, height: second.size.height * secondPointsPerPixel)

        let splits: [Split] = [false, true].flatMap { isStacked in
            let free = area(isStacked), gap = gap(isStacked)
            return stride(from: 30, through: 74, by: 2).map { percent in
                let share = CGFloat(percent) / 100
                let along = max(0, (isStacked ? free.height : free.width) - gap)
                func cell(_ length: CGFloat) -> CGSize {
                    isStacked ? CGSize(width: free.width, height: length) : CGSize(width: length, height: free.height)
                }
                let room = cell(along * (1 - share))
                return Split(isStacked: isStacked, main: main.fitted(in: cell(along * share)),
                             second: second.fitted(in: CGSize(width: min(room.width, secondCap.width), height: min(room.height, secondCap.height))))
            }
        }
        // The second picture stays large enough to touch: a third of the area's short side, or as large as it can be here at all.
        func shortSide(_ size: CGSize) -> CGFloat { min(size.width, size.height) }
        let reachable = splits.map { shortSide($0.second) }.max() ?? 0
        let least = min(250, 0.36 * min(free.width, free.height), reachable)
        func score(_ split: Split) -> CGFloat { mainWeight * side(split.main) + side(split.second) }
        let best = splits.filter { shortSide($0.second) >= least - 0.001 }.max { score($0) < score($1) }
        guard let best else { return [] }

        // The pictures meet in the middle of the area, and each cell reaches out to the area's edge, so a zoomed picture has room.
        let free = area(best.isStacked), gap = gap(best.isStacked)
        if best.isStacked {
            let spare = max(0, free.height - best.main.height - best.second.height - gap) / 2
            let upper = CGRect(x: free.minX, y: free.minY, width: free.width, height: spare + best.main.height)
            let lower = CGRect(x: free.minX, y: upper.maxY + gap, width: free.width, height: max(0, free.maxY - upper.maxY - gap))
            return [slot(main, upper, CGRect(x: free.midX - best.main.width / 2, y: upper.maxY - best.main.height, width: best.main.width, height: best.main.height)),
                    slot(second, lower, CGRect(x: free.midX - best.second.width / 2, y: lower.minY, width: best.second.width, height: best.second.height))]
        }
        let spare = max(0, free.width - best.main.width - best.second.width - gap) / 2
        let first = CGRect(x: free.minX, y: free.minY, width: spare + best.main.width, height: free.height)
        let last = CGRect(x: first.maxX + gap, y: free.minY, width: max(0, free.maxX - first.maxX - gap), height: free.height)
        return [slot(main, first, CGRect(x: first.maxX - best.main.width, y: free.midY - best.main.height / 2, width: best.main.width, height: best.main.height)),
                slot(second, last, CGRect(x: last.minX, y: free.midY - best.second.height / 2, width: best.second.width, height: best.second.height))]
    }

    private static func slot(_ picture: PadPicture, _ cell: CGRect, _ fit: CGRect) -> PadPictureSlot {
        PadPictureSlot(id: picture.id, cell: cell, clear: cell, fit: fit)
    }

    /// The side of the square with the picture's area.
    private static func side(_ size: CGSize) -> CGFloat { (size.width * size.height).squareRoot() }

    /// The largest box of the picture's shape inside `box`; nothing for a picture without a size.
    static func fitted(_ size: CGSize, in box: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0, box.width > 0, box.height > 0 else { return .zero }
        let scale = min(box.width / size.width, box.height / size.height)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    private static func centred(_ size: CGSize, in area: CGRect) -> CGRect {
        CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height)
    }
}
