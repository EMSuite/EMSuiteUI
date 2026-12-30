//
//  CrystalChipPlace.swift
//  Role: where the chip that names a ball stands: beside the pointer or above the finger, never over either while there is room,
//        clear of the menu button in the corner while there is room, and always whole inside the pane. Plain arithmetic, tested without a screen.
//

import CoreGraphics

nonisolated enum CrystalChipPlace {
    /// The chip's distance from the pane's edge, from the pointer, and from the middle of a finger.
    static let margin: CGFloat = 6, fromPointer: CGFloat = 14, fromFinger: CGFloat = 30

    /// The upper left corner the menu button takes on iPad (`CrystalMenu`: 44 points, its margin of 6 and 4 of air); the Mac has none.
    #if os(macOS)
    static let menuCorner = CGSize.zero
    #else
    static let menuCorner = CGSize(width: 54, height: 54)
    #endif

    /// The width at which a chip's words wrap.
    static func widest(in pane: CGSize) -> CGFloat { max(min(pane.width - 2 * margin, 240), 0) }

    /// The chip's upper left corner. `corner`: the pane's upper left corner that is taken, where the chip would lie under a button.
    static func origin(of chip: CGSize, beside point: CGPoint, underFinger: Bool, in pane: CGSize, clearOf corner: CGSize = menuCorner) -> CGPoint {
        var x: CGFloat, y: CGFloat
        if underFinger {
            x = point.x - chip.width / 2
            y = point.y - fromFinger - chip.height
            if y < margin { y = point.y + fromFinger }                                       // no room above: below the finger
        } else {
            x = point.x + fromPointer
            if x + chip.width > pane.width - margin { x = point.x - fromPointer - chip.width }   // no room on the right: on the left
            y = point.y - chip.height - margin
            if y < margin { y = point.y + fromPointer }
        }
        // `max` last: a chip larger than the pane shows its beginning.
        x = max(min(x, pane.width - margin - chip.width), margin)
        y = max(min(y, pane.height - margin - chip.height), margin)
        if x < corner.width, y < corner.height {
            let below = max(corner.height, point.y + (underFinger ? fromFinger : fromPointer))
            if corner.width + chip.width <= pane.width - margin {
                x = corner.width
            } else if below + chip.height <= pane.height - margin {
                y = below
            }
        }
        return CGPoint(x: x, y: y)
    }
}
