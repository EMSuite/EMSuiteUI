//
//  PadPictures.swift
//  Role: where the pictures stand in the free area: one picture edge to edge under the glass, or two linked ones side by side or one above
//        the other, whichever shows more picture. Plain arithmetic, no SwiftUI.
//

import CoreGraphics
import Foundation

/// One picture of a step: its name on screen and its size in data pixels.
public nonisolated struct PadPicture: Identifiable, Equatable, Sendable {
    public let id: String
    /// What the picture shows ("Virtual image"), for the zoom buttons and VoiceOver.
    public let name: String
    /// Width and height as the picture is drawn: pixels, corrected for scan steps that are not square.
    public let size: CGSize

    public init(id: String, name: String, size: CGSize) {
        self.id = id
        self.name = name
        self.size = size
    }
}

/// The place of one picture on screen, in the window's coordinates.
public nonisolated struct PadPictureSlot: Identifiable, Equatable, Sendable {
    public let id: String
    /// What the zoomed picture may fill, and is clipped to: the whole window for one picture, its half for two.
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

    /// The slots of `pictures` in their order; the first is the step's main picture. Only the first two are placed: a step has no more.
    ///
    /// - Parameters:
    ///   - keyed: The picture the colour key belongs to, where the layout has a key; nil for the first. No picture starts higher than under its
    ///     key, so the key is never on the data, however far that is zoomed.
    public static func slots(_ pictures: [PadPicture], keyed: PadPicture.ID? = nil, in layout: PadFrameLayout) -> [PadPictureSlot] {
        guard let main = pictures.first else { return [] }
        guard pictures.count > 1 else {
            let top = layout.key == nil ? 0 : layout.free.minY
            let cell = CGRect(x: 0, y: top, width: layout.window.width, height: max(0, layout.window.height - top))
            return [PadPictureSlot(id: main.id, cell: cell, clear: layout.free, fit: centred(fitted(main.size, in: layout.free.size), in: layout.free))]
        }
        return pair(main, pictures[1], in: layout.free, keyOverSecond: keyed == pictures[1].id ? layout.key : nil)
    }

    /// Where the colour key stands: on the ground right above the part of its picture that can be seen, ending where that ends.
    public static func key(above visible: CGRect, in layout: PadFrameLayout) -> CGRect {
        CGRect(x: layout.free.minX, y: visible.minY - PadMetrics.keyHeight, width: max(0, visible.maxX - layout.free.minX), height: PadMetrics.keyHeight)
    }

    /// The bottom right corner of the zoom buttons: with one picture the free area's, with several the main picture's, unless that is too
    /// small for them. `slots` starts with the main picture. It does not follow the zoom: the buttons stay under the finger that presses them.
    public static func zoomCorner(_ slots: [PadPictureSlot], in layout: PadFrameLayout) -> CGPoint {
        var area = layout.free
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
        let secondCap = CGSize(width: second.size.width * secondPointsPerPixel, height: second.size.height * secondPointsPerPixel)

        let splits: [Split] = [false, true].flatMap { isStacked in
            let free = area(isStacked), gap = gap(isStacked)
            return stride(from: 30, through: 74, by: 2).map { percent in
                let share = CGFloat(percent) / 100
                let along = max(0, (isStacked ? free.height : free.width) - gap)
                func cell(_ length: CGFloat) -> CGSize {
                    isStacked ? CGSize(width: free.width, height: length) : CGSize(width: length, height: free.height)
                }
                let room = cell(along * (1 - share))
                return Split(isStacked: isStacked, main: fitted(main.size, in: cell(along * share)),
                             second: fitted(second.size, in: CGSize(width: min(room.width, secondCap.width), height: min(room.height, secondCap.height))))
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
