//
//  PadNumberPad.swift
//  Role: the small number pad beside a number field: its keys, where they stand in it, where the pad stands in the window, and what a key does to
//        the text. iPadOS shows its own pad only at the first tap into a field, without a minus, and its whole keyboard after that, which hides
//        half the picture. Plain arithmetic, tested without a screen.
//

import CoreGraphics
import Foundation

nonisolated enum PadNumberKey: Hashable, Sendable {
    case digit(Int), separator, minus, delete, done
}

/// Which keys a field needs besides the digits.
nonisolated struct PadNumberKeys: Equatable, Sendable {
    var hasSeparator = true
    var hasMinus = false

    static let keySize = CGSize(width: 56, height: PadMetrics.target)
    static let spacing: CGFloat = 6
    static let padding: CGFloat = 8
    static let columns = 4, rows = 4
    /// The same for every field, so no key moves between two fields.
    static let size = CGSize(width: CGFloat(columns) * keySize.width + CGFloat(columns - 1) * spacing + 2 * padding,
                             height: CGFloat(rows) * keySize.height + CGFloat(rows - 1) * spacing + 2 * padding)

    struct Place: Equatable, Identifiable, Sendable {
        let key: PadNumberKey
        let rect: CGRect
        var id: PadNumberKey { key }
    }

    /// Every key in the pad. The digits stand as on the system's pad, 1 at the top.
    var places: [Place] {
        func place(_ key: PadNumberKey, _ column: Int, _ row: Int, wide: Int = 1, high: Int = 1) -> Place {
            let step = CGSize(width: Self.keySize.width + Self.spacing, height: Self.keySize.height + Self.spacing)
            return Place(key: key, rect: CGRect(x: Self.padding + CGFloat(column) * step.width, y: Self.padding + CGFloat(row) * step.height,
                                                width: CGFloat(wide) * step.width - Self.spacing, height: CGFloat(high) * step.height - Self.spacing))
        }
        var places = (1...9).map { place(.digit($0), ($0 - 1) % 3, ($0 - 1) / 3) }
        if hasSeparator { places.append(place(.separator, 0, 3)) }
        places.append(place(.digit(0), hasSeparator ? 1 : 0, 3, wide: hasSeparator ? 2 : 3))
        places.append(place(.delete, 3, 0, high: hasMinus ? 1 : 2))
        if hasMinus { places.append(place(.minus, 3, 1)) }
        places.append(place(.done, 3, 2, high: 2))
        return places
    }
}

nonisolated enum PadNumberPadPlace {
    private static let inset: CGFloat = 8
    private static let gap: CGFloat = 8

    /// Where the pad stands: at the foot of the glass that holds the field, so it covers settings and not the picture, and stands still from field
    /// to field. Where the field itself is there, beside it, else under or over it.
    ///
    /// - Parameters:
    ///   - glass: The settings panel, or the open tray under its line; nil for a field elsewhere.
    ///   - line: The bottom line with its verb, which uses what was typed. The pad leaves it free wherever there is another place.
    ///   - area: What the pad may stand on at all.
    static func rect(field: CGRect, glass: CGRect?, line: CGRect, area: CGRect) -> CGRect {
        let size = PadNumberKeys.size, clear = field.insetBy(dx: -gap, dy: -gap)
        func pad(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(origin: CGPoint(x: x, y: y), size: size) }
        // Edges may touch, whatever the last digits of the sums are (`CGRect.contains` compares sums).
        func holds(_ ground: CGRect, _ place: CGRect) -> Bool {
            place.minX > ground.minX - 0.01 && place.minY > ground.minY - 0.01 && place.maxX < ground.maxX + 0.01 && place.maxY < ground.maxY + 0.01
        }
        func isFree(_ place: CGRect, on ground: CGRect) -> Bool {
            holds(ground, place) && holds(area, place) && !place.insetBy(dx: 0.01, dy: 0.01).intersects(clear)
        }

        if let glass {
            let y = glass.maxY - inset - size.height, middle = held(field.midX - size.width / 2, glass.minX + inset, glass.maxX - inset - size.width)
            let places = [pad(glass.midX - size.width / 2, y), pad(glass.maxX - inset - size.width, y), pad(glass.minX + inset, y),
                          pad(middle, clear.maxY), pad(middle, clear.minY - size.height)]
            if let place = places.first(where: { isFree($0, on: glass) }) { return place }
        }
        // Then anywhere under it, over it or beside it, or over the line.
        let x = held(field.midX - size.width / 2, area.minX, area.maxX - size.width), y = held(clear.minY, area.minY, area.maxY - size.height)
        let places = [pad(x, clear.maxY), pad(x, clear.minY - size.height), pad(clear.maxX, y), pad(clear.minX - size.width, y),
                      pad(x, line.minY - gap - size.height)].filter { isFree($0, on: area) }
        // In the lowest windows it covers a strip of the field, on the side with more room.
        let last = area.maxY - field.maxY >= field.minY - area.minY ? max(area.minY, area.maxY - size.height) : area.minY
        return places.first { !$0.insetBy(dx: 0.01, dy: 0.01).intersects(line) } ?? places.first ?? pad(x, last)
    }

    /// The least height of the tray under its line in which the pad has a place off the field: beside it, over it or under it. Zero for a field
    /// that was scrolled out of sight: a tray that grew for it would not reach it, and would ask again and again.
    ///
    /// The first answer trusts the field to keep its distance from the top of `body` when the tray grows. A list scrolled near its end slides down
    /// instead, so the pad may find no place again.
    /// - Parameter isAskedAgain: Then the height is one that has a place wherever the field is, and the tray comes to rest.
    static func leastBody(field: CGRect, in body: CGRect, isAskedAgain: Bool = false) -> CGFloat {
        guard field.midY >= body.minY, field.midY <= body.maxY else { return 0 }
        let size = PadNumberKeys.size, top = field.minY - body.minY, bottom = field.maxY - body.minY
        let isBeside = field.minX - gap - size.width - inset >= body.minX || field.maxX + gap + size.width + inset <= body.maxX
        if isBeside { return max(size.height + 2 * inset, bottom + inset) }
        let least = top >= inset + size.height + gap ? bottom + inset : bottom + gap + size.height + inset
        return isAskedAgain && least > body.height ? 2 * (inset + size.height + gap) + field.height : least
    }

    private static func held(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat { max(low, min(value, high)) }
}

/// One step of what a key does, in the words of a text field. Offsets count UTF-16 units, as UIKit's do.
nonisolated enum PadNumberEdit: Equatable, Sendable {
    case select(Range<Int>), insert(String), delete

    /// - Parameters:
    ///   - selection: The selected part, or the cursor as an empty one.
    ///   - separator: The region's decimal separator.
    static func edits(for key: PadNumberKey, text: String, selection: Range<Int>, separator: String) -> [PadNumberEdit] {
        let units = Array(text.utf16), start = min(max(0, selection.lowerBound), units.count), end = min(max(start, selection.upperBound), units.count)
        let before = String(decoding: units[..<start], as: UTF16.self), after = String(decoding: units[end...], as: UTF16.self)
        switch key {
        case .digit(let digit): return [.insert(String(digit))]
        case .delete: return [.delete]
        case .separator:
            // A second one makes no number.
            guard !(before + after).contains(where: { $0 == "." || $0 == "," }) else { return [] }
            return [.insert(before.isEmpty || isSign(before) ? "0" + separator : separator)]
        case .minus:
            // It changes the sign wherever the cursor is, and what was selected stays selected: the next digit replaces the number.
            if let first = text.first, isSign(String(first)) { return [.select(0..<1), .delete, .select(max(0, start - 1)..<max(0, end - 1))] }
            return [.select(0..<0), .insert("-"), .select(start + 1..<end + 1)]
        case .done: return []
        }
    }

    private static func isSign(_ text: String) -> Bool { text == "-" || text == "\u{2212}" }
}
