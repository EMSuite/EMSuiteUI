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
    /// Small in the main picture's top right corner, or beside it where both fit. In a tall window it has a part of its own: below an `.image`,
    /// above a `.field`. An equal one where the main picture is too flat to have a corner to spare.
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
    public private(set) var place: PadPicturePlace
    public let kind: PadPictureKind
    /// Not zoomed: the zoom buttons never act on it, and a tap on it is the app's (a row of map tiles).
    public let isStill: Bool

    public init(id: String, name: String, size: CGSize, place: PadPicturePlace = .equal, kind: PadPictureKind = .image, isStill: Bool = false) {
        self.id = id
        self.name = name
        self.size = size
        self.place = place
        self.kind = kind
        self.isStill = isStill
    }

    /// The same picture in another's place.
    func at(_ place: PadPicturePlace) -> PadPicture {
        var picture = self
        picture.place = place
        return picture
    }

    /// The picture as large as `box` lets it be; nothing for an image without a size.
    func fitted(in box: CGSize) -> CGSize { kind == .image ? PadPictureLayout.fitted(size, in: box) : box }
}

/// The place of one picture on screen, in the window's coordinates.
public nonisolated struct PadPictureSlot: Identifiable, Equatable, Sendable {
    public let id: String
    public let kind: PadPictureKind
    /// What the zoomed picture may fill, and is clipped to: the whole window for one picture, its part of the free area for several.
    public let cell: CGRect
    /// The part of the cell no glass covers: what is drawn on the picture's corners (a scale bar, a name) stays in it.
    public let clear: CGRect
    /// The picture at 1x, whole and undistorted.
    public let fit: CGRect

    /// The same place with less room around the picture.
    func clipped(to area: CGRect) -> PadPictureSlot {
        PadPictureSlot(id: id, kind: kind, cell: cell.part(in: area), clear: clear.part(in: area), fit: fit)
    }

    /// The same place with the whole picture where it is in `other`.
    func fitted(as other: PadPictureSlot) -> PadPictureSlot { PadPictureSlot(id: id, kind: kind, cell: cell, clear: clear, fit: other.fit) }

    /// The same place under glass that has risen to `bottom`: the picture stays, and what is drawn on its corners moves up with the glass.
    func under(glassAt bottom: CGFloat) -> PadPictureSlot {
        PadPictureSlot(id: id, kind: kind, cell: cell, clear: clear.cut(at: bottom), fit: fit)
    }

    /// The part of `buttons` that stands on the clear part of the cell, in the cell's coordinates; none for buttons beside it.
    func covered(by buttons: CGRect) -> [CGRect] {
        let shared = buttons.part(in: clear)
        return shared.width > 0 && shared.height > 0 ? [shared.offsetBy(dx: -cell.minX, dy: -cell.minY)] : []
    }

    /// The smallest rectangle with the fitted picture at its centre that covers the cell, for a view that zooms about its own centre
    /// (`ImageViewport(pane:)`): the picture stands off the cell's centre because the glass is not the same on every side.
    public var centredPane: CGRect {
        let half = CGSize(width: max(fit.midX - cell.minX, cell.maxX - fit.midX), height: max(fit.midY - cell.minY, cell.maxY - fit.midY))
        return CGRect(x: fit.midX - half.width, y: fit.midY - half.height, width: 2 * half.width, height: 2 * half.height)
    }

    /// The part of the picture that can be seen at `zoom` and `offset` (screen points, applied after the zoom, as `ZoomPan` has them). A field
    /// and a spectrum fill their place at every zoom.
    public func visible(zoom: CGFloat = 1, offset: CGSize = .zero) -> CGRect {
        guard kind == .image else { return fit.cut(at: clear.maxY) }
        let size = CGSize(width: fit.width * zoom, height: fit.height * zoom)
        let drawn = CGRect(x: fit.midX + offset.width - size.width / 2, y: fit.midY + offset.height - size.height / 2,
                           width: size.width, height: size.height)
        return drawn.part(in: clear)
    }
}

/// The arrangement of a step's pictures.
public nonisolated enum PadPictureLayout {
    static let gap: CGFloat = 12
    /// How much more the main picture counts than its equal: where width or height is shared, its side comes out a fifth longer.
    static let mainWeight: CGFloat = 1.1
    /// The second picture is never drawn coarser than this many points for one data pixel.
    static let secondPointsPerPixel: CGFloat = 6

    /// The slots of a step's pictures: the main one first, then the second, then the strip. A step has one of each at most; more are not placed.
    ///
    /// - Parameters:
    ///   - keyed: The picture the colour key belongs to, where the layout has a key; nil for the first. No picture starts higher than under its
    ///     key, so the key is never on the data, however far that is zoomed.
    public static func slots(_ pictures: [PadPicture], keyed: PadPicture.ID? = nil, in layout: PadFrameLayout) -> [PadPictureSlot] {
        slots(pictures, keyed: keyed, form: nil, in: layout)
    }

    /// How a small picture goes with its main one.
    private enum InsetForm: CaseIterable { case corner, beside, stacked }

    /// - Parameter form: The way a small picture has to go with the main one; nil for the one that shows most of both.
    private static func slots(_ pictures: [PadPicture], keyed: PadPicture.ID?, form: InsetForm?, in layout: PadFrameLayout) -> [PadPictureSlot] {
        guard let main = pictures.first else { return [] }
        let further = pictures.dropFirst(), second = further.first { $0.place != .strip }, strip = further.first { $0.place == .strip }
        let free = layout.free, key = layout.key.map { Key(row: $0, isOverSecond: second != nil && keyed == second?.id) }
        if let strip { return slots(main, second, strip: strip, in: free, key: key, form: form) }
        guard let second else {
            let top = layout.key == nil ? 0 : layout.free.minY
            let cell = CGRect(x: 0, y: top, width: layout.window.width, height: max(0, layout.window.height - top))
            return [PadPictureSlot(id: main.id, kind: main.kind, cell: cell, clear: layout.free, fit: centred(main.fitted(in: free.size), in: free))]
        }
        return two(main, second, in: free, key: key, form: form)
    }

    /// The row above the free area that is kept for the colour key, and whose key it is.
    private struct Key {
        var row: CGRect
        var isOverSecond: Bool
        var overSecond: CGRect? { isOverSecond ? row : nil }
    }

    private static func two(_ main: PadPicture, _ second: PadPicture, in free: CGRect, key: Key?, form: InsetForm?,
                            hasStrip: Bool = false) -> [PadPictureSlot] {
        if main.kind == .spectrum || second.kind == .spectrum { return withSpectrum(main, second, in: free, hasKey: key != nil) }
        if second.place == .inset { return withInset(main, second, in: free, key: key, form: form, mayStack: !hasStrip) }
        return pair(main, second, in: free, key: key)
    }

    /// The strip under the others, as wide as the area and at most a good quarter of its height. A scan that is not wide is no strip, and a low area
    /// has no height to give: there it stands in the corner or beside the main picture.
    private static func slots(_ main: PadPicture, _ second: PadPicture?, strip: PadPicture, in free: CGRect, key: Key?,
                              form: InsetForm?) -> [PadPictureSlot] {
        let isLow = free.height < 0.62 * free.width
        if isLow, let second {
            let width = 0.4 * (free.width - gap)
            let column = CGRect(x: free.maxX - width, y: free.minY, width: width, height: free.height)
            let rest = CGRect(x: free.minX, y: free.minY, width: max(0, free.width - width - gap), height: free.height)
            let place = centred(strip.fitted(in: column.size), in: column)
            // The key's row is no wider than what is left for its picture.
            let key = key.map { Key(row: CGRect(x: rest.minX, y: $0.row.minY, width: rest.width, height: $0.row.height), isOverSecond: $0.isOverSecond) }
            return two(main, second, in: rest, key: key, form: form, hasStrip: true) + [slot(strip, place, place)]
        }
        if second == nil, isLow || strip.size.width < 1.25 * strip.size.height {
            return isLow ? pair(main, strip, in: free, key: key) : withInset(main, strip, in: free, key: key, form: form)
        }
        let size = strip.fitted(in: CGSize(width: free.width, height: 0.275 * free.height))
        let place = CGRect(x: free.midX - size.width / 2, y: free.maxY - size.height, width: size.width, height: size.height)
        let rest = CGRect(x: free.minX, y: free.minY, width: free.width, height: max(0, free.height - size.height - (size.height > 0 ? gap : 0)))
        let others = second.map { two(main, $0, in: rest, key: key, form: form, hasStrip: true) } ?? [slot(main, rest, centred(main.fitted(in: rest.size), in: rest))]
        // Right under the others, so what is left of a tall area is above and below all of them.
        let bottom = others.map(\.fit.maxY).max() ?? rest.maxY, top = size.height > 0 ? bottom + gap : place.minY
        let upper = CGRect(x: free.minX, y: free.minY, width: free.width, height: bottom - free.minY)
        let lower = CGRect(x: free.minX, y: top, width: free.width, height: max(0, free.maxY - top))
        return others.map { $0.clipped(to: key.map { upper.union($0.row) } ?? upper) } + [slot(strip, lower, place.offsetBy(dx: 0, dy: top - place.minY))]
    }

    /// The main picture over the whole area and a small one in its top right corner. Beside it where that costs the main one next to nothing;
    /// one above the other in a tall area, unless a strip has that height; as two equals where the small one would cover a flat picture or
    /// its zoom buttons.
    private static func withInset(_ main: PadPicture, _ inset: PadPicture, in free: CGRect, key: Key?, form: InsetForm?,
                                  mayStack: Bool = true) -> [PadPictureSlot] {
        if mayStack, form.map({ $0 == .stacked }) ?? (free.height > 1.2 * free.width) { return stacked(main, inset, in: free, key: key) }
        let side = min(max(0.3 * min(free.width, free.height), 96), 300, free.width, free.height)
        let small = inset.fitted(in: CGSize(width: side, height: side)), whole = main.fitted(in: free.size)
        let edge = PadMetrics.cornerInset, needed = small.height + PadMetrics.target + 2 * edge
        // As two equals where the small one would be too low for a finger, or has no corner to lie in.
        guard min(small.width, small.height) >= min(PadMetrics.target, side) else { return pair(main, inset, in: free, key: key) }
        let besideWidth = max(0, free.width - small.width - gap)
        if main.kind == .image, form.map({ $0 == .beside }) ?? (besideWidth >= 0.92 * whole.width), needed <= free.height {
            let beside = CGRect(x: free.minX, y: free.minY, width: besideWidth, height: free.height)
            let place = CGRect(x: free.maxX - small.width, y: free.minY, width: small.width, height: small.height)
            return [slot(main, beside, centred(main.fitted(in: beside.size), in: beside)), slot(inset, place, place)]
        }
        // In the corner of what is drawn, clear of its edge; a key above the small one stands on the ground, so that one starts at the top.
        let fit = centred(whole, in: free), top = key?.isOverSecond == true ? free.minY : fit.minY + edge
        guard needed + edge <= whole.height, small.width + 2 * edge <= 0.5 * whole.width else {
            return pair(main, inset, in: free, key: key)
        }
        let place = CGRect(x: fit.maxX - edge - small.width, y: top, width: small.width, height: small.height)
        return [slot(main, free, fit), slot(inset, place, place)]
    }

    /// A main picture and a small one in a tall area. What is recorded comes first: a phase over its pattern. What is drawn comes last: a
    /// simulated pattern under the crystal the finger turns.
    private static func stacked(_ main: PadPicture, _ inset: PadPicture, in free: CGRect, key: Key?) -> [PadPictureSlot] {
        let isMainOnTop = main.kind == .image
        // The key of the lower picture stands between the two, and the upper one gets the row above.
        let isKeyBetween = key.map { $0.isOverSecond == isMainOnTop } ?? false
        let area = isKeyBetween ? key.map { free.union($0.row) } ?? free : free, gap = isKeyBetween ? key?.row.height ?? Self.gap : Self.gap
        let first: CGSize, second: CGSize
        if isMainOnTop {
            first = main.fitted(in: CGSize(width: area.width, height: 0.68 * area.height))
            second = inset.fitted(in: CGSize(width: area.width, height: max(0, min(area.height - first.height - gap, 0.4 * area.height))))
        } else {
            second = inset.fitted(in: CGSize(width: area.width, height: max(0, 0.4 * (area.height - gap))))
            first = main.fitted(in: CGSize(width: area.width, height: max(0, area.height - gap - second.height)))
        }
        let slots = stack(isMainOnTop ? (main, first) : (inset, second), isMainOnTop ? (inset, second) : (main, first), gap: gap, in: area)
        return isMainOnTop ? slots : slots.reversed()
    }

    /// Two pictures one above the other, meeting in the middle of the area. Each cell reaches out to the area's edges, so a zoomed picture has
    /// room.
    private static func stack(_ upper: (picture: PadPicture, size: CGSize), _ lower: (picture: PadPicture, size: CGSize), gap: CGFloat,
                              in area: CGRect) -> [PadPictureSlot] {
        let spare = max(0, area.height - upper.size.height - lower.size.height - gap) / 2
        let top = CGRect(x: area.minX, y: area.minY, width: area.width, height: spare + upper.size.height)
        let bottom = CGRect(x: area.minX, y: top.maxY + gap, width: area.width, height: max(0, area.maxY - top.maxY - gap))
        return [slot(upper.picture, top, CGRect(origin: CGPoint(x: area.midX - upper.size.width / 2, y: top.maxY - upper.size.height), size: upper.size)),
                slot(lower.picture, bottom, CGRect(origin: CGPoint(x: area.midX - lower.size.width / 2, y: bottom.minY), size: lower.size))]
    }

    /// A spectrum with a picture, in the order given: one above the other, the spectrum with a third of the height at least; side by side in a
    /// low and wide area.
    private static func withSpectrum(_ first: PadPicture, _ second: PadPicture, in free: CGRect, hasKey: Bool) -> [PadPictureSlot] {
        guard let picture = [first, second].first(where: { $0.kind != .spectrum }) else { return pair(first, second, in: free, key: nil) }
        let isBeside = free.height < max(free.width > 560 ? 430 : 0, 0.5 * free.width)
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
        // Beside the spectrum under its key at the area's top: halfway down, a wide key would lie on the curve.
        let fit = centred(size, in: one), drawn = isBeside && hasKey ? fit.offsetBy(dx: 0, dy: one.minY - fit.minY) : fit
        return [first, second].map { $0.id == picture.id ? slot($0, one, drawn) : slot($0, other, other) }
    }

    /// Where the colour key stands: on the ground right above the part of its picture that can be seen, ending where that ends, or further
    /// right where a narrow picture leaves less than a key needs, up to a neighbour. A picture zoomed smaller than its place leaves the key
    /// where it was.
    public static func key(above slot: PadPictureSlot, among slots: [PadPictureSlot] = [], zoom: CGFloat = 1, offset: CGSize = .zero,
                           in layout: PadFrameLayout) -> CGRect {
        let seen = slot.visible(zoom: max(zoom, 1), offset: zoom < 1 ? .zero : offset)
        let top = seen.minY - PadMetrics.keyHeight
        let neighbour = slots.filter { $0.id != slot.id && $0.cell.minX >= slot.fit.maxX && $0.cell.minY < seen.minY - 1 && $0.cell.maxY > top }
            .map { $0.cell.minX - gap }.min()
        let end = max(seen.maxX, min(neighbour ?? .infinity, layout.free.maxX, layout.free.minX + PadMetrics.keyWidth))
        return CGRect(x: layout.free.minX, y: top, width: max(0, end - layout.free.minX), height: PadMetrics.keyHeight)
    }

    /// A place for the zoom buttons that is kept while other pictures come into the same area.
    struct ZoomPlace: Equatable, Sendable {
        let rect: CGRect
        /// Whether the pictures end above it.
        let isRow: Bool
    }

    /// The places of a step's pictures and of the zoom buttons over them.
    public struct Arrangement: Equatable, Sendable {
        /// As `slots(_:keyed:in:)` gives them.
        public let slots: [PadPictureSlot]
        /// Where the zoom buttons stand. It does not follow the zoom: the buttons stay under the finger that presses them.
        public let zoomButtons: CGRect
        /// The place that was picked for them among the pictures, before the bottom line grew; nil where the layout or a spectrum gives it.
        var place: ZoomPlace?

        /// Where a note on a wait or a fault stands: over the zoom buttons, or under them where they are at the top. Where none are, it has the
        /// whole area.
        func notice(in layout: PadFrameLayout, hasButtons: Bool = true) -> CGRect {
            let area = layout.free.cut(at: layout.glassBottom)
            guard hasButtons, layout.hasRoomForZoomButtons else { return area }
            let above = area.cut(at: zoomButtons.minY - PadMetrics.gap)
            let top = min(area.maxY, max(area.minY, zoomButtons.maxY + PadMetrics.gap))
            let below = CGRect(x: area.minX, y: top, width: area.width, height: area.maxY - top)
            return above.height >= below.height ? above : below
        }
    }

    /// The pictures with room for the zoom buttons, which are `buttons` large. Where the layout has them in the tool row they are there, and on
    /// a main spectrum at its top. Else they stand off the pictures, because the end of a line that is drawn into a corner has to be taken by a
    /// finger: in the free area's bottom right corner where that is ground, or in a row under pictures that hardly get smaller for it. Over a
    /// spectrum there is no row, only the ground beside the map. In low
    /// windows, where that row would cost too much, they are in the main picture's corner, or where they cover no scale bar and no small picture.
    public static func arrange(_ pictures: [PadPicture], keyed: PadPicture.ID? = nil, buttons: CGSize, in layout: PadFrameLayout) -> Arrangement {
        arrange(pictures, keyed: keyed, buttons: buttons, held: nil, in: layout)
    }

    /// - Parameter held: The place the buttons have had with other pictures in the same area. They stay there, off the scale bars.
    static func arrange(_ pictures: [PadPicture], keyed: PadPicture.ID?, buttons: CGSize, held: ZoomPlace?, in layout: PadFrameLayout) -> Arrangement {
        let slots = slots(pictures, keyed: keyed, in: layout), free = layout.free, edge = PadMetrics.cornerInset
        if let row = layout.zoomButtons { return Arrangement(slots: slots, zoomButtons: row) }
        func place(in area: CGRect, atTop: Bool = false) -> CGRect {
            CGRect(x: max(free.minX, area.maxX - edge - buttons.width),
                   y: atTop ? min(area.minY + edge, free.maxY - buttons.height) : max(free.minY, area.maxY - edge - buttons.height),
                   width: buttons.width, height: buttons.height)
        }
        func arranged(_ slots: [PadPictureSlot], _ buttons: CGRect, isRow: Bool = false) -> Arrangement {
            Arrangement(slots: slots, zoomButtons: risen(buttons, over: slots, keyed: keyed, in: layout), place: ZoomPlace(rect: buttons, isRow: isRow))
        }
        let corner = place(in: free)
        guard buttons.width > 0, let main = slots.first else { return Arrangement(slots: slots, zoomButtons: corner) }
        if main.kind == .spectrum {
            let top = place(in: slots.count > 1 ? main.fit : free, atTop: true)
            return Arrangement(slots: slots, zoomButtons: risen(top, over: slots, keyed: keyed, in: layout))
        }

        let numbers = numbers(on: slots, keyed: keyed, isZoomed: true, in: layout)
        /// Off the numbers, and `distance` off the pictures, but for what rounding makes of it.
        func isClear(_ place: CGRect, of pictures: [PadPictureSlot], by distance: CGFloat = 0) -> Bool {
            let distance = max(0, distance - 0.01)
            return !numbers.contains { $0.intersects(place) } && !pictures.contains { $0.fit.intersects(place.insetBy(dx: -distance, dy: -distance)) }
        }
        func inRow(_ form: InsetForm? = nil) -> Arrangement {
            let row = CGRect(x: corner.minX, y: free.maxY - buttons.height, width: buttons.width, height: buttons.height)
            let above = Self.slots(pictures, keyed: keyed, form: form, in: layout.withFree(to: row.minY - gap))
            // A single picture that is zoomed goes on under the row, down to the glass.
            return arranged(slots.count == 1 ? zip(slots, above).map { $0.fitted(as: $1) } : above, row, isRow: true)
        }
        func isCheap(_ row: Arrangement) -> Bool {
            zip(row.slots, slots).allSatisfy { new, old in
                let share = old.id == main.id ? PadMetrics.zoomRowLeastShare : PadMetrics.zoomRowLeastSecondShare
                return new.fit.width >= share * old.fit.width && new.fit.height >= share * old.fit.height
            }
        }
        /// Whether pictures keep enough of their size over a row, and the bar of a tall one does not come under it when that is zoomed.
        func suits(_ row: Arrangement) -> Bool {
            // Its resting place: a line that grows over the pictures decides nothing.
            isCheap(row) && !Self.numbers(on: row.slots, keyed: keyed, isZoomed: true, in: layout).contains { $0.intersects(row.place?.rect ?? .zero) }
        }
        /// The row, where there is one that suits. A little lower, an area can have another way for a small picture that costs the main one more: then
        /// the ways are tried one by one.
        func suitingRow() -> Arrangement? {
            let row = inRow()
            if suits(row) { return row }
            guard pictures.dropFirst().contains(where: { $0.place != .equal }) else { return nil }
            return InsetForm.allCases.lazy.map { inRow($0) }.first(where: suits)
        }
        /// The bottom right corner of `area`, or its very edge where that keeps them off a picture that ends just beside them.
        func ends(of area: CGRect) -> [CGRect] {
            let corner = place(in: area)
            return [corner, corner.offsetBy(dx: min(edge, max(0, area.maxX - corner.maxX)), dy: 0)]
        }
        /// The ground beside the main picture: with a gap, or just off the pictures.
        func beside() -> CGRect? {
            let corners = ends(of: main.clear)
            return corners.first { isClear($0, of: slots, by: gap) } ?? corners.last.flatMap { isClear($0, of: slots) ? $0 : nil }
        }
        let spectrum = slots.first { $0.kind == .spectrum }
        // The border between a map and its spectrum moves with the map's proportions: a kept place on the curve is none.
        if let held, !(spectrum?.fit.intersects(held.rect) ?? false) {
            // Their own place where that is the same: also a row, which is none for pictures that it would cost more than it may.
            let fresh = arrange(pictures, keyed: keyed, buttons: buttons, held: nil, in: layout)
            if fresh.place == held { return fresh }
            // Off a scale bar and off a small second picture, and no further.
            let small = slots.dropFirst().filter { $0.kind != .spectrum && !isRoomy($0, for: buttons) }.map { Hindrance(rect: $0.fit, reach: 10_000) }
            return arranged(slots, calm(near: held.rect, over: slots, keyed: keyed, others: small, barReach: 100_000, in: free, of: layout))
        }
        if spectrum != nil {
            // No row between a map and its spectrum: the ground beside the map, where that is wide enough.
            if let place = beside() { return arranged(slots, place) }
        } else {
            let corners = ends(of: free)
            if let place = corners.first(where: { isClear($0, of: slots, by: gap) }) { return arranged(slots, place) }
            if let row = suitingRow() { return row }
            if let place = corners.last, isClear(place, of: slots) { return arranged(slots, place) }
            // Beside a narrow picture that stands over a wide one.
            if slots.count > 1, let place = beside() { return arranged(slots, place) }
        }
        guard slots.count > 1 else {
            // Not half on the picture's edge: a picture that ends under them has them in its own corner.
            let isOnEdge = corner.intersects(main.fit) && !main.fit.insetBy(dx: -0.5, dy: -0.5).contains(corner) && isRoomy(main, for: buttons)
            return arranged(slots, nearest(to: isOnEdge ? place(in: main.fit) : corner, clearOf: numbers, in: free))
        }
        let onMain = place(in: main.fit)
        if isRoomy(main, for: buttons), isClear(onMain, of: Array(slots.dropFirst())) { return arranged(slots, onMain) }
        // Never on a spectrum's axis, also where the picture above it is too small.
        if let spectrum { return arranged(slots, place(in: spectrum.fit, atTop: true)) }
        if isClear(corner, of: slots.filter { !isRoomy($0, for: buttons) }) { return arranged(slots, corner) }
        // For want of another place, whatever it costs.
        if free.height >= PadMetrics.zoomRowLeastArea { return inRow() }
        // The open tray of a low window leaves no height for a row.
        return arranged(slots, nearest(to: corner, clearOf: numbers, others: slots.dropFirst().map { Hindrance(rect: $0.fit, reach: 10_000) }, in: free))
    }

    /// The buttons over a bottom line that has grown: moved up with it and no further, unless they come to lie on a number (the scale bars have
    /// moved up as well) or on a picture too small to carry them, and a free place is near.
    private static func risen(_ buttons: CGRect, over slots: [PadPictureSlot], keyed: PadPicture.ID?, in layout: PadFrameLayout) -> CGRect {
        let free = layout.free.cut(at: layout.glassBottom), raised = buttons.raised(to: layout.glassBottom, notAbove: free.minY)
        guard free.height < layout.free.height, slots.first?.kind != .spectrum else { return raised }
        let shown = slots.map { $0.under(glassAt: layout.glassBottom) }
        let small = slots.filter { $0.kind != .spectrum && !isRoomy($0, for: buttons.size) }.map { Hindrance(rect: $0.fit, reach: 3 * buttons.height) }
        return calm(near: raised, over: shown, keyed: keyed, others: small, barReach: 1500, in: free, of: layout)
    }

    /// The place near `wanted` off the numbers and the `others`. Where a zoomed picture may bring its bar is empty at Fit: the buttons step aside
    /// for that by a bar's height at the most, and do not go to another part of the window.
    private static func calm(near wanted: CGRect, over slots: [PadPictureSlot], keyed: PadPicture.ID?, others: [Hindrance], barReach: CGFloat,
                             in free: CGRect, of layout: PadFrameLayout) -> CGRect {
        let numbers = numbers(on: slots, keyed: keyed, isZoomed: false, in: layout), place = nearest(to: wanted, clearOf: numbers, others: others, in: free)
        let bars = Self.numbers(on: slots, keyed: keyed, isZoomed: true, in: layout).map { Hindrance(rect: $0, reach: barReach) }
        let aside = nearest(to: wanted, clearOf: numbers, others: others + bars, in: free)
        return hypot(aside.minX - place.minX, aside.minY - place.minY) <= PadMetrics.scaleBar.height ? aside : place
    }

    /// Whether a picture is large enough to carry the zoom buttons.
    private static func isRoomy(_ slot: PadPictureSlot, for buttons: CGSize) -> Bool {
        slot.fit.width >= buttons.width + 2 * PadMetrics.cornerInset && slot.fit.height >= PadMetrics.zoomPictureLeastHeight
    }

    /// What the buttons should not cover: numbers, which are the scale bars and the key's. A bar goes with the picture's visible corner: from the
    /// fitted picture's to the cell's, if the picture is to be zoomed.
    private static func numbers(on slots: [PadPictureSlot], keyed: PadPicture.ID?, isZoomed: Bool, in layout: PadFrameLayout) -> [CGRect] {
        let bars = slots.filter { $0.kind != .spectrum }.map { slot in
            let fit = slot.visible(), last = slot.kind == .image && isZoomed ? slot.clear : fit, top = fit.maxY - PadMetrics.scaleBar.height
            return CGRect(x: last.minX, y: top, width: fit.minX - last.minX + PadMetrics.scaleBar.width, height: last.maxY - top)
        }
        let keys = slots.filter { layout.key != nil && $0.id == keyed ?? slots.first?.id }.map { slot in
            let row = key(above: slot, among: slots, in: layout)
            return CGRect(x: row.maxX - PadMetrics.keyWidth, y: row.minY, width: PadMetrics.keyWidth, height: row.height)
        }
        return bars + keys
    }

    /// What the buttons should not lie on, and how far they go at most so as not to cover it wholly.
    private struct Hindrance {
        let rect: CGRect
        let reach: CGFloat
    }

    /// The place near `wanted` that covers hardly any of `numbers`, and little of the `others`: there, at an edge of the area
    /// or right beside one of them.
    private static func nearest(to wanted: CGRect, clearOf numbers: [CGRect], others: [Hindrance] = [], in free: CGRect) -> CGRect {
        let parts = numbers.map { Hindrance(rect: $0, reach: 100_000) } + others
        func cost(_ place: CGRect) -> CGFloat {
            parts.reduce(hypot(place.minX - wanted.minX, place.minY - wanted.minY)) { sum, part in
                let shared = part.rect.part(in: place)
                return sum + part.reach * shared.width * shared.height / max(1, place.width * place.height)
            }
        }
        let edge = PadMetrics.cornerInset, size = wanted.size
        let xs = [free.minX + edge] + parts.flatMap { [$0.rect.maxX, $0.rect.minX - size.width] } + [wanted.minX]
        let ys = [free.minY + edge] + parts.flatMap { [$0.rect.minY - size.height, $0.rect.maxY] } + [wanted.minY]
        let places = ys.flatMap { y in xs.map { x in CGRect(origin: CGPoint(x: x, y: y), size: size) } }
            .filter { $0.minX >= free.minX && $0.maxX <= free.maxX && $0.minY >= free.minY && $0.maxY <= free.maxY }
        return places.min { cost($0) < cost($1) } ?? wanted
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
    ///   - key: The key's row above `free`. When it belongs to the second picture and that stands under the first, the key is between the two,
    ///     and the first picture gets the row.
    private static func pair(_ main: PadPicture, _ second: PadPicture, in free: CGRect, key: Key?) -> [PadPictureSlot] {
        func area(_ isStacked: Bool) -> CGRect { isStacked ? key?.overSecond.map(free.union) ?? free : free }
        func gap(_ isStacked: Bool) -> CGFloat { isStacked ? key?.overSecond?.height ?? Self.gap : Self.gap }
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
        // Of the roots, so what one picture loses counts more the smaller it is: a sum of the sides is the same for every split of a width.
        func score(_ split: Split) -> CGFloat { mainWeight * side(split.main).squareRoot() + side(split.second).squareRoot() }
        let best = splits.filter { shortSide($0.second) >= least - 0.001 }.max { score($0) < score($1) }
        guard let best else { return [] }

        // The pictures meet in the middle of the area, and each cell reaches out to the area's edge, so a zoomed picture has room.
        let free = area(best.isStacked), gap = gap(best.isStacked)
        if best.isStacked { return stack((main, best.main), (second, best.second), gap: gap, in: free) }
        let spare = max(0, free.width - best.main.width - best.second.width - gap) / 2
        let first = CGRect(x: free.minX, y: free.minY, width: spare + best.main.width, height: free.height)
        let last = CGRect(x: first.maxX + gap, y: free.minY, width: max(0, free.maxX - first.maxX - gap), height: free.height)
        // A picture that may be narrower than its key stands at the area's top: halfway down, the key would lie on the other picture.
        let isMainKeyed = key.map { !$0.isOverSecond } ?? false
        let mainTop = isMainKeyed && first.maxX - free.minX < PadMetrics.keyWidth ? free.minY : free.midY - best.main.height / 2
        let secondTop = key?.isOverSecond == true ? free.minY : free.midY - best.second.height / 2
        return [slot(main, first, CGRect(x: first.maxX - best.main.width, y: mainTop, width: best.main.width, height: best.main.height)),
                slot(second, last, CGRect(x: last.minX, y: secondTop, width: best.second.width, height: best.second.height))]
    }

    private static func slot(_ picture: PadPicture, _ cell: CGRect, _ fit: CGRect) -> PadPictureSlot {
        PadPictureSlot(id: picture.id, kind: picture.kind, cell: cell, clear: cell, fit: fit)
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
