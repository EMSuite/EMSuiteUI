//
//  PadStage.swift
//  Role: what one step puts into the frame: its pictures with their zooms, its tools, and what its results need. And what the frame hands
//        back to the app for drawing a picture.
//

import ShellControls
import SwiftUI

/// One picture of a step with its zoom. The app owns the zoom model (`@State`), so a picture keeps its zoom while another step is open.
public struct PadPane: Identifiable {
    public let picture: PadPicture
    public let zoom: PaneZoomModel
    public var id: String { picture.id }

    /// - Parameters:
    ///   - id: Stable for the step, and the end of the picture's accessibility identifier ("pattern").
    ///   - name: What the picture shows ("Virtual image"), for VoiceOver and the zoom buttons.
    ///   - size: Width and height as drawn, in data pixels; only an `.image` needs them.
    ///   - place: Where a further picture stands; the first pane is the main picture.
    ///   - isStill: The picture does not zoom (a row of map tiles): the zoom buttons act on the others, and a tap on it is the app's.
    public init(id: String, name: String, size: CGSize = .zero, place: PadPicturePlace = .equal, kind: PadPictureKind = .image,
                isStill: Bool = false, zoom: PaneZoomModel) {
        self.picture = PadPicture(id: id, name: name, size: size, place: place, kind: kind, isStill: isStill)
        self.zoom = zoom
    }
}

/// What one step puts into the frame.
public struct PadStage<ToolID: Hashable> {
    /// The step's main picture, and up to two linked ones: a second (`.equal` or `.inset`) and a `.strip`. None before a file is open.
    public var panes: [PadPane]
    public var tools: [PictureTool<ToolID>]
    /// The tool in hand; nil for a step without tools.
    public var tool: Binding<ToolID>?
    /// Whether the strip answers the tools' keys. False where a menu of the app has the same keys: a key has one owner.
    public var answersShortcuts = true
    /// Whether the step has a colour key, which stands above the main picture.
    public var hasColourKey: Bool
    public var results: PadResults
    /// Whether the step has settings; nil for a step that has them once a file or a picture is there. Without any, the Settings button is off.
    public var hasSettings: Bool?

    public init(panes: [PadPane], tools: [PictureTool<ToolID>], tool: Binding<ToolID>, hasColourKey: Bool = false, results: PadResults = .none) {
        self.panes = panes
        self.tools = tools
        self.tool = tool
        self.hasColourKey = hasColourKey
        self.results = results
    }
}

extension PadStage where ToolID == Never {
    /// A step without tools.
    public init(panes: [PadPane], hasColourKey: Bool = false, results: PadResults = .none) {
        self.panes = panes
        self.tools = []
        self.tool = nil
        self.hasColourKey = hasColourKey
        self.results = results
    }
}

/// What the Undo and Redo buttons do and say.
public struct PadUndo {
    public let canUndo: Bool
    public let canRedo: Bool
    /// What would be undone, for VoiceOver: "Move Detector", or "Undo Move Detector" as `UndoManager` and `UndoAvailability` have it; nil says
    /// only "Undo".
    public let undoName: String?
    public let redoName: String?
    public let undo: @MainActor () -> Void
    public let redo: @MainActor () -> Void

    public init(canUndo: Bool, canRedo: Bool, undoName: String? = nil, redoName: String? = nil,
                undo: @escaping @MainActor () -> Void, redo: @escaping @MainActor () -> Void) {
        self.canUndo = canUndo
        self.canRedo = canRedo
        self.undoName = undoName
        self.redoName = redoName
        self.undo = undo
        self.redo = redo
    }

    var undoTitle: String { PadWording.title("Undo", undoName) }
    var redoTitle: String { PadWording.title("Redo", redoName) }
}

/// Where a picture stands, for the app's view of it. All rectangles are in the picture view's own coordinates: the frame lays the view out
/// at `size`, which is the whole window for one picture, and the picture's part of the free area for several.
public struct PadPictureContext: Identifiable {
    public let id: String
    public let zoom: PaneZoomModel
    /// Whether the zoom buttons and View > Zoom act on this picture.
    public let isActive: Bool
    /// The view's size: what a zoomed picture may fill.
    public let size: CGSize
    /// The part no glass covers now. Nothing to read or to press belongs outside it. It ends higher while the bottom line has more to say;
    /// `fit` stays, so the picture does not move with it.
    public let clear: CGRect
    /// The whole picture at 1x, undistorted, inside `clear`.
    public let fit: CGRect
    /// The smallest rectangle around `fit`, with the same middle, that covers the view: the pane of a view that zooms about its own middle.
    /// It may reach past the view's edges, and the frame clips it.
    public let pane: CGRect
    /// What stands over `clear` all the same: the zoom buttons, where they have their place on this view. Words and buttons beside a mark belong
    /// off it (`PictureCanvas(covered:)`). It does not follow the zoom, and stays while the buttons give way to a handle.
    public let covered: [CGRect]
    private let slot: PadPictureSlot
    private let clearSlot: PadPictureSlot
    let marks: PadMarkBoard

    init(slot: PadPictureSlot, glassBottom: CGFloat = .infinity, zoomButtons: CGRect = .zero, zoom: PaneZoomModel, isActive: Bool, marks: PadMarkBoard) {
        self.marks = marks
        let clearSlot = slot.under(glassAt: glassBottom)
        self.id = slot.id
        self.slot = slot
        self.clearSlot = clearSlot
        self.zoom = zoom
        self.isActive = isActive
        self.size = slot.cell.size
        self.covered = clearSlot.covered(by: zoomButtons)
        self.clear = clearSlot.clear.offsetBy(dx: -slot.cell.minX, dy: -slot.cell.minY)
        self.fit = slot.fit.offsetBy(dx: -slot.cell.minX, dy: -slot.cell.minY)
        self.pane = slot.centredPane.offsetBy(dx: -slot.cell.minX, dy: -slot.cell.minY)
    }

    /// Screen points for one data pixel at 1x; times `zoom.state.drawZoom` for now. A scale bar is made from it.
    public func pointsPerPixel(width: CGFloat) -> CGFloat { width > 0 ? fit.width / width : 0 }

    /// The part of the picture that can be seen now, clear of the glass, in the view's coordinates.
    @MainActor public var visible: CGRect { visible(in: clearSlot) }

    /// The same without regard to a line that has grown: the picture's own edge.
    @MainActor var outline: CGRect { visible(in: slot) }

    @MainActor private func visible(in slot: PadPictureSlot) -> CGRect {
        slot.visible(zoom: zoom.state.drawZoom, offset: zoom.state.effectiveOffset).offsetBy(dx: -slot.cell.minX, dy: -slot.cell.minY)
    }
}
