//
//  MapTileView.swift
//  Role: one map of a spectroscopy room as the corrected design draws it (2026-10-22): the picture at the size the grid gives it, its name in the corner behind a dot in its colour, which opens
//        the map's colour controls (on iPad the scale bar does), a calibrated scale bar, ONE cursor (only the tile under the pointer marks the pixel), and, on the anchor
//        tile only, the regions and the tools that draw and edit them. Nothing is drawn over a picture but the cursor (no chip, no hover colour scale): the status line
//        carries the value, the histogram in the popover the scale. The picture itself (the pixels) and the numbers are the app's; this is the frame.
//        The picture sits in the shared `ImageViewport` (zoom and pan by the panes' routes), through a per-tile `PaneZoomModel` kept equal to the room's one
//        `MapViewTransform` (`MapTileZoomSync`). An app may draw its own marks over the picture in the overlay slot (mac4DSTEM: its precipitate glyphs).
//

import Combine
import ShellControls
import ShellMetal
import SwiftUI

/// The regions and tools of the anchor tile: what is drawn over it and what drawing and editing hand back (scan pixels).
public struct MapTileRegions {
    public var set: SpectralRegionSet
    public var tool: RegionTool
    public var onRectangle: (Int, Int, Int, Int) -> Void
    public var onEllipse: (Int, Int, Int, Int) -> Void
    public var onPolygon: ([RegionPoint]) -> Void
    public var onLine: (RegionPoint, RegionPoint) -> Void
    public var onEdit: (UUID, RegionGeometry) -> Void
    public var onDrag: (RegionDragUpdate?) -> Void
    /// A click on a region selects it (nil: on none); the delete key removes the selected region.
    public var onSelect: (UUID?) -> Void
    public var onDelete: () -> Void
    /// The polygon being drawn, where it outlives the tile: turning the iPad lays the maps out anew, and a half-drawn polygon stays. nil: the
    /// tile's own.
    var sketch: PolygonSketch?

    public init(set: SpectralRegionSet, tool: RegionTool,
                onRectangle: @escaping (Int, Int, Int, Int) -> Void, onEllipse: @escaping (Int, Int, Int, Int) -> Void,
                onPolygon: @escaping ([RegionPoint]) -> Void, onLine: @escaping (RegionPoint, RegionPoint) -> Void,
                onEdit: @escaping (UUID, RegionGeometry) -> Void, onDrag: @escaping (RegionDragUpdate?) -> Void = { _ in },
                onSelect: @escaping (UUID?) -> Void = { _ in }, onDelete: @escaping () -> Void = {}) {
        self.set = set; self.tool = tool
        self.onRectangle = onRectangle; self.onEllipse = onEllipse; self.onPolygon = onPolygon; self.onLine = onLine; self.onEdit = onEdit; self.onDrag = onDrag
        self.onSelect = onSelect; self.onDelete = onDelete
    }
}

/// What the overlay slot of a tile is handed: it is laid out at `size` (the tile, in the picture's own unzoomed points) and zooms and
/// pans with the picture, so a mark at a scan pixel is placed by `size / scanWidth` and `size / scanHeight` alone. `zoom` is the live
/// zoom, for strokes and labels of a constant on-screen width (divide by it).
public struct MapTileOverlayContext: Equatable, Sendable {
    public var size: CGSize
    public var scanWidth: Int
    public var scanHeight: Int
    public var zoom: CGFloat

    public init(size: CGSize, scanWidth: Int, scanHeight: Int, zoom: CGFloat) {
        self.size = size; self.scanWidth = scanWidth; self.scanHeight = scanHeight; self.zoom = zoom
    }
}

/// Holds a tile's `PaneZoomModel` for `@StateObject`, whose autoclosure runs once per tile identity. It publishes nothing itself: the views
/// that read the model observe the model (`@Observable`), never this holder.
final class PaneZoomHolder: ObservableObject {
    let model = PaneZoomModel()
    init(state: ZoomPan) { model.state = state }
}

/// One map of the colour mix, as the mix's own plate names it.
public nonisolated struct MapTileMember: Equatable, Hashable, Sendable {
    public var name: String
    public var color: RegionColor

    public init(name: String, color: RegionColor) { self.name = name; self.color = color }
}

/// What a tile says about its colours and its size.
public nonisolated struct MapTileKey: Equatable, Sendable {
    /// The map's own colour: the dot before its name, full while the map is in the colour mix and a ring while it is not.
    public var color: RegionColor?
    /// On the colour mix: the maps in it, so that the picture says which colour is which element.
    public var members: [MapTileMember]
    /// Off on the maps beside one that has the bar already: they are equally large and zoom together. A tile whose bar is a button keeps it.
    public var showsScaleBar: Bool

    public init(color: RegionColor? = nil, members: [MapTileMember] = [], showsScaleBar: Bool = true) {
        self.color = color; self.members = members; self.showsScaleBar = showsScaleBar
    }
}

public struct MapTileView<Controls: View, Overlay: View>: View {
    private let title: String
    private let detail: String?
    private let image: CGImage?
    private let size: CGSize
    private let scanWidth: Int
    private let scanHeight: Int
    private let pixelSize: Double?
    private let pixelUnit: String?
    private let filteredTag: Bool
    private let key: MapTileKey
    private let regions: MapTileRegions?
    private let inMix: Bool?
    private let onToggleMix: (() -> Void)?
    private let probe: MapTileProbe?
    private let onHover: ((x: Int, y: Int)?) -> Void
    private let controls: Controls
    private let overlay: (MapTileOverlayContext) -> Overlay
    private let placeholder: String?
    @Binding private var transform: MapViewTransform
    /// This tile's pane zoom for its `ImageViewport`: the shared transform in this tile's points (`MapTileZoomSync`).
    @StateObject private var zoomHolder: PaneZoomHolder
    private var zoomModel: PaneZoomModel { zoomHolder.model }
    @State private var local: MapPixel?
    @FocusState private var focused: Bool
    @State private var showControls = false
    @State private var ownSketch = PolygonSketch()
    private var sketch: PolygonSketch { regions?.sketch ?? ownSketch }
    @Environment(\.roomyControls) private var isRoomy

    /// - `pixelSize` / `pixelUnit`: the scan's real-space step ("nm") for the scale bar; nil draws the bar in scan pixels.
    /// - `inMix` / `onToggleMix`: on an element map, whether the map is in the colour mix (its dot is full) and the click that adds it or takes it out; nil on tiles that are not selectable.
    /// - `key`: the colours the name stands beside, and whether the tile has a scale bar.
    /// - `regions`: set on the anchor tile only. `filteredTag`: the picture is drawn through a display filter; a small tag beside the name says so.
    /// - `transform`: the room's one zoom and pan, shared by every tile.
    /// - `probe`: for a map worked by touch (`roomyControls`): a tap reads the pixel instead of toggling the mix, which gets a button of its
    ///   own in the corner, and the pixel is marked on every map with that map's value. nil, or on a Mac that is not roomy: as before.
    /// - `controls`: the content of the popover the name opens, on iPad the scale bar (the map's colour, histogram and gamma).
    /// - `overlay`: the app's marks over the picture, under the regions; it zooms with the picture and takes no clicks (`MapTileOverlayContext`).
    public init(title: String, detail: String? = nil, image: CGImage?, size: CGSize, scanWidth: Int, scanHeight: Int,
                pixelSize: Double? = nil, pixelUnit: String? = nil, regions: MapTileRegions? = nil, filteredTag: Bool = false,
                inMix: Bool? = nil, onToggleMix: (() -> Void)? = nil, key: MapTileKey = MapTileKey(), placeholder: String? = nil,
                transform: Binding<MapViewTransform> = .constant(MapViewTransform()), probe: MapTileProbe? = nil, onHover: @escaping ((x: Int, y: Int)?) -> Void,
                @ViewBuilder controls: () -> Controls,
                @ViewBuilder overlay: @escaping (MapTileOverlayContext) -> Overlay) {
        self.placeholder = placeholder; self._transform = transform
        self.title = title; self.detail = detail; self.image = image; self.size = size; self.scanWidth = scanWidth; self.scanHeight = scanHeight
        self.pixelSize = pixelSize; self.pixelUnit = pixelUnit; self.filteredTag = filteredTag; self.regions = regions; self.key = key; self.inMix = inMix; self.onToggleMix = onToggleMix
        self.probe = probe; self.onHover = onHover; self.controls = controls(); self.overlay = overlay
        // The first state is the shared transform already, so the first frame draws it (the sync below keeps it so). Made once, when the tile
        // first appears: `@StateObject` takes an autoclosure, where `State(initialValue:)` built a model on every init of every tile and
        // SwiftUI kept only the first (MacEMUI#158).
        let first = transform.wrappedValue.paneState(in: size)
        self._zoomHolder = StateObject(wrappedValue: PaneZoomHolder(state: first))
    }

    /// The probe where the tile is worked by touch; nil leaves every gesture as the Mac has it.
    private var touchProbe: MapTileProbe? { isRoomy ? probe : nil }
    /// The marked pixel: the pointer's on this tile, else the one read on all of them.
    private var markedPixel: (x: Int, y: Int)? { local.map { (x: $0.x, y: $0.y) } ?? touchProbe?.pixel }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black
            // The picture and what is drawn on it zoom and pan together in the shared viewport; the name and scale bar stay at the tile's corners.
            // The viewport publishes nothing to View > Zoom: the room publishes the shared transform once (`mapZoomCommandTarget`).
            ImageViewport(zoomModel, box: size, accessibilityActions: false, isCommandTarget: false, publishesCommands: false) { zoom in
                picture(zoom)
            }
            if image == nil, let placeholder {
                Text(placeholder).font(.callout).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center).padding(16)
                    .frame(width: size.width, height: size.height).allowsHitTesting(false)
                    .dynamicTypeSize(...PictureLook.largestType)
                    .accessibilityIdentifier("maps.placeholder")
            }
            HStack(spacing: 6) {
                namePlate
                if filteredTag {
                    Text("filtered").foregroundStyle(.white.opacity(PictureLook.secondaryOpacity))
                        .lineLimit(1).fixedSize()
                        .pictureLabelPlate()
                        .allowsHitTesting(false)
                        .accessibilityLabel("Display filter on")
                        .accessibilityIdentifier("maps.filteredTag")
                }
            }
            .dynamicTypeSize(...PictureLook.largestType)
            .padding(6)
            // The corner buttons' room, so a long name ends before them.
            .padding(.trailing, touchProbe == nil ? 0 : CGFloat(cornerButtonCount) * PictureControlMetrics.target)
        }
        .frame(width: size.width, height: size.height)
        .coordinateSpace(.named("mapTile"))
        .clipped()
        .overlay(alignment: .bottomLeading) { scaleBar }
        .overlay(alignment: .topTrailing) { if touchProbe != nil { cornerButtons } }
        .clipShape(RoundedRectangle(cornerRadius: 3))
        // A hairline edge: a bright map would otherwise run into a light window.
        .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(.separator) }
        // The keyboard focus, drawn here: the system ring is off (it ran outside the clipped tile), and a focusable tile with no ring
        // left a keyboard user not knowing which map Space or Delete acts on (EMSuiteUI#126).
        .overlay {
            if focused {
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(Color.keyboardFocus, lineWidth: 3)
                    .padding(-3)
                    .allowsHitTesting(false)
            }
        }
        // The one zoom of the room: this tile's pane and the shared transform kept equal both ways (a gesture in flight here is shared live,
        // never echoed back; nothing stays below the fit).
        .onChange(of: zoomModel.state) { _, state in
            let sync = MapTileZoomSync.fromPane(state, shared: transform, size: size)
            if let shared = sync.shared { transform = shared }
            if let pane = sync.pane { zoomModel.state = pane }
        }
        .onChange(of: transform) { _, shared in
            if let pane = MapTileZoomSync.fromShared(shared, pane: zoomModel.state, size: size) { zoomModel.state = pane }
        }
        .onChange(of: size) { _, newSize in
            if let pane = MapTileZoomSync.fromShared(transform, pane: zoomModel.state, size: newSize) { zoomModel.state = pane }
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onDeleteKey { regions?.onDelete() }
        // Space on the focused map does what a click does on it: in the colour mix or out (EMSuiteUI#126: nothing mouse-only).
        .onKeyPress(.space) {
            guard let onToggleMix else { return .ignored }
            onToggleMix()
            return .handled
        }
        .help(onToggleMix == nil || touchProbe != nil ? "" : (inMix == true ? "Shown in the colour mix: click to take it out" : "Click to show this map in the colour mix"))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityName)
        // What the dot before the name shows; on iPad the corner button says it.
        .accessibilityValue(touchProbe?.reading ?? (inMix == true && !isRoomy ? "In the colour mix" : ""))
        // VoiceOver's zoom and pan actions, the viewport's, listed once, on the labelled tile.
        .zoomPanAccessibilityActions(zoomModel, box: size)
        .modifier(MixAccessibilityAction(name: TileClickAction.mixActionName(inMix: inMix), toggle: onToggleMix))
        .accessibilityAction(named: "Colour Controls") { showControls = true }
    }

    /// The name opens the colour controls where there are any; under a finger the scale bar does, which has a target of its own size.
    private var isNameButton: Bool { !isRoomy && Controls.self != EmptyView.self }

    /// The map's name on its plate (a shadow alone left it unreadable on a white map, macTEM#563).
    @ViewBuilder private var namePlate: some View {
        if isNameButton {
            // A button, not a tap gesture: the keyboard reaches it, and VoiceOver presses it (EMSuiteUI#126).
            Button { showControls.toggle() } label: {
                MapTileName(title: title, detail: detail, inMix: inMix, key: key, opens: true).pictureLabelPlate().contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // A region can begin under the name while a tool is in hand.
            .allowsHitTesting(regions.map { $0.tool == .pointer } ?? true)
            .help("Colour, range and gamma of this map")
            .popover(isPresented: $showControls, arrowEdge: .top) { controls.padding(12).frame(width: 260) }
            .accessibilityLabel("Colours of \(title)")
            .accessibilityHint("Opens the colour controls of this map")
            .accessibilityIdentifier("maps.name.\(title)")
        } else {
            MapTileName(title: title, detail: detail, inMix: inMix, key: key, reading: touchProbe?.reading).pictureLabelPlate().allowsHitTesting(false)
        }
    }

    /// How many of `cornerButtons` stand side by side.
    private var cornerButtonCount: Int {
        guard onToggleMix == nil, let regions else { return 1 }
        return regions.tool == .polygon && !sketch.isEmpty ? 3 : regions.set.selected == nil ? 1 : 2
    }

    /// What the keyboard and the click do on a Mac, as buttons: the mix, the polygon in hand, the selected region.
    @ViewBuilder private var cornerButtons: some View {
        if let onToggleMix {
            PictureButton(inMix == true ? "checkmark.circle.fill" : "circle", label: "Show in the colour mix", action: onToggleMix)
                .accessibilityAddTraits(inMix == true ? .isSelected : [])
                .accessibilityIdentifier("maps.inMix.\(title)")
        } else if let regions {
            if regions.tool == .polygon, !sketch.isEmpty {
                HStack(spacing: 0) {
                    PictureButton("xmark", label: "Discard the polygon") { sketch.clear() }
                    PictureButton("arrow.uturn.backward", label: "Take back the last corner") { sketch.removeLast() }
                    PictureButton("checkmark", label: "Close the polygon") { if let corners = sketch.close() { regions.onPolygon(corners) } }
                        .disabled(!sketch.canClose)
                        .accessibilityIdentifier("maps.polygon.close")
                }
            } else if let selected = regions.set.selected {
                HStack(spacing: 0) {
                    // A tap beside the region reads a pixel, so leaving the region has a button.
                    PictureButton("xmark", label: "Leave \(selected.name), show the whole map") { regions.onSelect(nil) }
                        .accessibilityIdentifier("maps.region.leave")
                    // In two steps: the button lies where a finger reads pixels, and a region has no undo.
                    Menu {
                        Button("Delete \(selected.name)", systemImage: "trash", role: .destructive, action: regions.onDelete)
                    } label: {
                        PictureButtonFace(symbol: "trash")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Delete \(selected.name)")
                    .accessibilityIdentifier("maps.region.delete")
                }
            }
        }
    }

    /// The picture with what is drawn on it, at the live zoom.
    private func picture(_ zoom: ZoomPan) -> some View {
        // What the tile draws: the live zoom never below the fit (a pinch out shows the fit, as every other tile does), the same
        // transform the regions map their points through.
        let view = MapViewTransform(pane: zoom, in: size)
        return ZStack(alignment: .topLeading) {
            if let image { Image(decorative: image, scale: 1).interpolation(.none).resizable() }
            overlay(MapTileOverlayContext(size: size, scanWidth: scanWidth, scanHeight: scanHeight, zoom: view.zoom))
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .allowsHitTesting(false)
            // The regions and their tools (anchor tile) or just the hover (every other tile). Only the tile under the pointer draws the cursor.
            if let regions {
                RegionDrawingLayer(tool: regions.tool, set: regions.set, scanWidth: scanWidth, scanHeight: scanHeight, pointer: markedPixel,
                                   onRectangle: regions.onRectangle, onEllipse: regions.onEllipse, onPolygon: regions.onPolygon, onLine: regions.onLine,
                                   onHover: { setPointer($0) }, onEdit: regions.onEdit, onDrag: regions.onDrag, view: view,
                                   onPan: { transform.pan(by: $0, in: size) }, onSelect: { focused = true; regions.onSelect($0) })
                    .touch(sketch: sketch, isPinching: zoomModel.hasTwoFingers || MapTileZoomSync.inFlight(zoom), onProbe: touchProbe.map { probe in { x, y in focused = true; probe.onTap(x, y) } },
                           onDoubleTap: touchProbe == nil ? nil : { zoomByTap(at: $0) })
            } else {
                HoverReader(scanWidth: scanWidth, scanHeight: scanHeight) { setPointer($0) }
                RegionOverlay(set: SpectralRegionSet(), scanWidth: scanWidth, scanHeight: scanHeight, pixel: markedPixel, strokeScale: 1 / view.zoom)
            }
            if let pixel = touchProbe?.pixel {
                ProbeCross(pixel: pixel, scanWidth: scanWidth, scanHeight: scanHeight, zoom: view.zoom)
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        // The tile's clicks, inside the viewport so they come before its own double click: one gesture, the double click tried first, so it
        // never also fires the single click (the single click waits for the double-click interval, as in Finder and Preview).
        .gesture(clicks, isEnabled: touchProbe == nil)
        .gesture(taps(in: view), isEnabled: touchProbe != nil)
        .zoomPanPlacement(view.paneState(in: size))
    }

    private var clicks: some Gesture {
        TapGesture(count: 2).onEnded { perform(TileClickAction.effects(clickCount: 2, selectable: onToggleMix != nil)) }
            .exclusively(before: TapGesture().onEnded { perform(TileClickAction.effects(clickCount: 1, selectable: onToggleMix != nil)) })
    }

    private func taps(in view: MapViewTransform) -> some Gesture {
        SpatialTapGesture(count: 2, coordinateSpace: .named("mapTile")).onEnded { zoomByTap(at: $0.location) }
            .exclusively(before: SpatialTapGesture(coordinateSpace: .named("mapTile")).onEnded { readPixel(at: $0.location, view: view) })
    }

    /// A tap reads the pixel under it; the same pixel again is for the app to answer (it takes the mark away).
    private func readPixel(at point: CGPoint, view: MapViewTransform) {
        focused = true
        guard let pixel = RegionDrawing.pixel(at: view.contentPoint(forTile: point, in: size), in: size, scanWidth: scanWidth, scanHeight: scanHeight) else { return }
        touchProbe?.onTap(pixel.x, pixel.y)
    }

    private func zoomByTap(at point: CGPoint) {
        focused = true
        transform.zoomByDoubleTap(at: point, in: size)
    }

    private var accessibilityName: String {
        guard let detail else { return "\(title) map" }
        return "\(title) map, \(detail)"
    }

    private func perform(_ effects: Set<TileClickAction>) {
        if effects.contains(.focus) { focused = true }
        if effects.contains(.toggleMix) { onToggleMix?() }
        if effects.contains(.resetView) { transform.reset() }
    }

    /// The pointer moves many times within one pixel: the state and the app are told only when the pixel changes.
    private func setPointer(_ pixel: (x: Int, y: Int)?) {
        let new = pixel.map { MapPixel(x: $0.x, y: $0.y) }
        guard new != local else { return }
        local = new
        onHover(pixel)
    }

    /// On a small tile the bar is short enough to leave the map in sight.
    private var bar: some View {
        let perPoint = (pixelSize ?? 1) * Double(scanWidth) / max(Double(size.width), 1) / Double(transform.zoom)
        return ScaleBar(unitsPerPoint: perPoint, unitLabel: pixelUnit ?? "px", targetPoints: min(ScaleBar.targetPoints, 0.4 * Double(size.width)))
            .dynamicTypeSize(...PictureLook.largestType)
            .padding(4)
    }

    @ViewBuilder private var scaleBar: some View {
        if isRoomy {
            Button { showControls.toggle() } label: {
                bar.frame(minWidth: PictureControlMetrics.target, minHeight: PictureControlMetrics.target, alignment: .bottomLeading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Colour, range and gamma of this map")
            .popover(isPresented: $showControls, arrowEdge: .top) { controls.padding(12).frame(width: 340).presentationCompactAdaptation(.popover) }
            .accessibilityHint("Opens the colour controls of this map")
            .accessibilityIdentifier("maps.scaleBar.\(title)")
        } else if key.showsScaleBar {
            bar.allowsHitTesting(false)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("maps.scaleBar.\(title)")
        }
    }
}

/// What a click on a map tile does, by its click count. Pure, so a test holds that a double click only resets the view.
nonisolated enum TileClickAction: Hashable, Sendable {
    case focus, toggleMix, resetView

    /// The VoiceOver action that does what a click does on a selectable map; nil on a map outside the colour mix's choice.
    static func mixActionName(inMix: Bool?) -> String? {
        guard let inMix else { return nil }
        return inMix ? "Take Out of Colour Mix" : "Show in Colour Mix"
    }

    /// A single click focuses the tile and, on a selectable map, toggles it in the colour mix; a double click focuses it and returns
    /// to the whole scan, and nothing else.
    static func effects(clickCount: Int, selectable: Bool) -> Set<TileClickAction> {
        switch clickCount {
        case ..<1: []
        case 1: selectable ? [.focus, .toggleMix] : [.focus]
        default: [.focus, .resetView]
        }
    }
}

/// A scan pixel; Equatable so a state holding it is not rewritten for the same pixel.
struct MapPixel: Equatable { var x: Int; var y: Int }

/// The pointer's pixel over a picture, nothing else (the element maps); a drag here is the viewport's pan.
private struct HoverReader: View {
    let scanWidth: Int
    let scanHeight: Int
    let onHover: ((x: Int, y: Int)?) -> Void

    var body: some View {
        GeometryReader { geo in
            Color.clear.contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let p): onHover(RegionDrawing.pixel(at: p, in: geo.size, scanWidth: scanWidth, scanHeight: scanHeight))
                    case .ended: onHover(nil)
                    }
                }
        }
    }
}

extension MapTileView where Overlay == EmptyView {
    /// A tile with nothing of the app's drawn over its picture.
    public init(title: String, detail: String? = nil, image: CGImage?, size: CGSize, scanWidth: Int, scanHeight: Int,
                pixelSize: Double? = nil, pixelUnit: String? = nil, regions: MapTileRegions? = nil, filteredTag: Bool = false,
                inMix: Bool? = nil, onToggleMix: (() -> Void)? = nil, key: MapTileKey = MapTileKey(), placeholder: String? = nil,
                transform: Binding<MapViewTransform> = .constant(MapViewTransform()), probe: MapTileProbe? = nil, onHover: @escaping ((x: Int, y: Int)?) -> Void,
                @ViewBuilder controls: () -> Controls) {
        self.init(title: title, detail: detail, image: image, size: size, scanWidth: scanWidth, scanHeight: scanHeight, pixelSize: pixelSize, pixelUnit: pixelUnit,
                  regions: regions, filteredTag: filteredTag, inMix: inMix, onToggleMix: onToggleMix, key: key, placeholder: placeholder, transform: transform,
                  probe: probe, onHover: onHover, controls: controls, overlay: { _ in EmptyView() })
    }
}

/// A named VoiceOver action, attached only when there is one to offer.
private struct MixAccessibilityAction: ViewModifier {
    let name: String?
    let toggle: (() -> Void)?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let name, let toggle {
            content.accessibilityAction(named: name, toggle)
        } else {
            content
        }
    }
}
