//
//  LibraryNaming.swift
//  Role: the one name that is being changed in a library. It is kept here and not in its row, so that a tap anywhere else, another row's Rename and the
//        panel's Escape all end the same one.
//

#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
import Observation

@MainActor @Observable
final class LibraryNaming {
    /// The entry whose name is a field now.
    private(set) var id: LibraryEntry.ID?
    var text = ""
    /// Where the field is on screen: a tap in it does not end it.
    @ObservationIgnored var frame = CGRect.null
    @ObservationIgnored private var keep: (String) -> Void = { _ in }

    /// Another name that was being changed is kept first.
    func begin(_ id: LibraryEntry.ID, name: String, keep: @escaping (String) -> Void) {
        end(keeping: true)
        text = name
        frame = .null
        self.keep = keep
        self.id = id
    }

    /// `only`: for a field that leaves the screen; another one may have begun meanwhile.
    func end(keeping: Bool, only: LibraryEntry.ID? = nil) {
        guard let id, only == nil || only == id else { return }
        self.id = nil
        if keeping { keep(text) }
        keep = { _ in }
    }

    func tapped(at point: CGPoint) {
        if !frame.contains(point) { end(keeping: true) }
    }
}
