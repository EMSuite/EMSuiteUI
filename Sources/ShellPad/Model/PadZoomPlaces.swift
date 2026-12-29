//
//  PadZoomPlaces.swift
//  Role: keeps the zoom buttons calm over the pictures: they stay where they are when another figure comes into the same place, and let the
//        handles of a mark win where they stand on a picture. No SwiftUI.
//

import CoreGraphics
import Foundation
import Observation

/// Where a step's zoom buttons stand, for each shape its window has had (tray open and closed). The place is decided by the first pictures shown
/// there: a switch that puts another figure of other proportions into the same place moves no button.
final nonisolated class PadZoomPlaces {
    private struct Moment: Hashable {
        let step: AnyHashable
        let document: String?
    }

    /// What has to be the same for a place to stay: the area's sides and lower edge, the buttons, and the pictures but for their proportions
    /// and for which of them is the large one: Swap stays under the finger that pressed it.
    private struct Shape: Hashable {
        let area: [CGFloat]
        let places, kinds: [String]
    }

    private var moment: Moment?
    private var places: [Shape: PadPictureLayout.ZoomPlace] = [:]

    /// `PadPictureLayout.arrange`, with the buttons where they have been since the step opened.
    func arrange(_ pictures: [PadPicture], keyed: PadPicture.ID?, buttons: CGSize, step: AnyHashable, document: String?,
                 in layout: PadFrameLayout) -> PadPictureLayout.Arrangement {
        let now = Moment(step: step, document: document)
        if now != moment { (moment, places) = (now, [:]) }
        let shape = Shape(area: [layout.free.minX, layout.free.maxX, layout.free.maxY, buttons.width, buttons.height],
                          places: pictures.map { "\($0.place)" }, kinds: pictures.map { "\($0.kind) \($0.isStill)" }.sorted())
        let arrangement = PadPictureLayout.arrange(pictures, keyed: keyed, buttons: buttons, held: places[shape], in: layout)
        // A picture that is still being read has no proportions to decide by.
        if places[shape] == nil, let place = arrangement.place, pictures.allSatisfy({ $0.kind != .image || $0.size.width > 0 && $0.size.height > 0 }) {
            // A window that is resized passes many shapes, and none of them is worth keeping.
            if places.count >= 12 { places = [:] }
            places[shape] = place
        }
        return arrangement
    }
}

/// What a person holds or may take on a picture, in the coordinates of the picture's view.
nonisolated struct PadHeldMarks: Equatable, Sendable {
    /// The handles of the selected mark.
    var handles: [CGPoint] = []
    /// Whether a finger or the Pencil draws or drags now.
    var isDrawing = false

    /// How far from a handle a finger still takes it.
    static let reach: CGFloat = 22

    /// Whether buttons at `place` give way: they stand on the part of the picture that is `shown`, and somebody draws on it or has a handle
    /// under or near them. Buttons beside the picture always stay.
    func isHidden(by place: CGRect, shown: CGRect) -> Bool {
        guard shown.width > 0, shown.height > 0, shown.intersects(place) else { return false }
        let near = place.insetBy(dx: -Self.reach, dy: -Self.reach), seen = shown.insetBy(dx: -1, dy: -1)
        return isDrawing || handles.contains { near.contains($0) && seen.contains($0) }
    }
}

/// The marks of all pictures on screen, each told by its own view.
@MainActor
@Observable
final class PadMarkBoard {
    /// The view that told of the marks: one that goes away takes only its own with it.
    final class Owner {}

    private var marks: [PadPicture.ID: (owner: Owner, marks: PadHeldMarks)] = [:]

    func set(_ new: PadHeldMarks, on picture: PadPicture.ID, by owner: Owner) {
        if let old = marks[picture], old.owner === owner, old.marks == new { return }
        marks[picture] = (owner, new)
    }

    func remove(from picture: PadPicture.ID, by owner: Owner) {
        if marks[picture]?.owner === owner { marks[picture] = nil }
    }

    func marks(on picture: PadPicture.ID) -> PadHeldMarks { marks[picture]?.marks ?? PadHeldMarks() }
}
