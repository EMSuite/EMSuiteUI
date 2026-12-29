//
//  EDXMapsBlock.swift
//  Role: the EDS room's maps (the corrected design, 2026-10-22): the colour mix as the ANCHOR tile on the left, where regions are drawn and edited (and shown nowhere else), the scan image and one
//        net-count (or composition) map per quantified element fitted into the rest; everything scales with the panes. The frame of a map (name, scale bar and its popover, one cursor; no chip, no
//        hover colour scale) is MacEMUI's `MapTileView`, the popover is its `MapDisplayPopover`; here are the pictures and the wiring to the session. The wt%, at% and Thickness tiles are drawn through
//        the display filter (`EDXMapFilter`), composition tiles only; the readout and every export use the raw values. The app's own marks
//        (`EDXRoomActions.mapOverlay`) go in each tile's overlay slot.
//

import ShellControls
import ShellLayout
import ShellMetal
import SwiftUI
import CoreGraphics
import SpectroCore
import SpectroEDX
import ShellEDXModel

/// One tile of the block: the scan image, an element's map or the colour mix.
public struct EDXGridItem: Identifiable {
    public enum Kind { case scan([Float]), map(EDXMapTile), mix([EDXMixMember]) }
    public let id: String
    public let kind: Kind

    public static let mixID = "colourMix"
}

/// One layer of the colour mix: the scan image (a grey layer) or an element's map.
public struct EDXMixMember: Identifiable {
    public let id: String
    public let tile: EDXMapTile?
    public let scan: [Float]?
    public var version: String { tile.map { "\($0.symbol)\($0.version)" } ?? "haadf" }
}

/// The tiles of the block: the colour mix is the anchor on the left (whatever is selected on the right, scan image included, nothing selected: an empty tile with its placeholder), the scan
/// image and the maps are the tiles on the right.
public enum EDXMapsComposition {
    public static let placeholder = "Select maps on the right to build the colour mix"
    /// Where the elements are chips over the picture.
    static let touchPlaceholder = "Tap an element above to give it a colour here"

    /// The ids a click can select: the scan image first, then the element maps.
    public static func selectable(scan: [Float]?, tiles: [EDXMapTile]) -> [String] { (scan == nil ? [] : ["haadf"]) + tiles.map(\.symbol) }

    public static func items(scan: [Float]?, tiles: [EDXMapTile], appearance: MapAppearance) -> (anchor: EDXGridItem?, rest: [EDXGridItem]) {
        let all = (scan.map { [EDXGridItem(id: "haadf", kind: .scan($0))] } ?? []) + tiles.map { EDXGridItem(id: $0.symbol, kind: .map($0)) }
        return (EDXGridItem(id: EDXGridItem.mixID, kind: .mix(mixMembers(scan: scan, tiles: tiles, appearance: appearance))), all)
    }

    /// The ids in the mix: the person's choice, else the elements (the scan image joins the mix only when clicked, as in Velox).
    public static func selection(_ mix: ColorMix, scan: [Float]?, tiles: [EDXMapTile]) -> [String] {
        let ids = selectable(scan: scan, tiles: tiles)
        return mix.isCustom ? ids.filter(mix.members.contains) : tiles.map(\.symbol)
    }

    /// The elements a mix starts with: the three with the most net counts in the whole scan (`maps`, the net maps), in the order of `symbols`.
    /// More colours than that add up to white. Empty where there are no more than three: they are all in.
    static func strongest(_ maps: [EDXMapTile], among symbols: [String]) -> [String] {
        guard symbols.count > 3 else { return [] }
        let sums = maps.filter { symbols.contains($0.symbol) }.map { map in (symbol: map.symbol, net: map.values.reduce(0) { $1.isFinite ? $0 + $1 : $0 }) }
        let ranked = sums.sorted { ($0.net, $1.symbol) > ($1.net, $0.symbol) }.prefix(3).map(\.symbol)
        return symbols.filter(ranked.contains)
    }

    /// The tiles that say for the whole block what is the same on all of its maps: the maps beside the mix are equally large and zoom together,
    /// so the first one's scale bar is every one's, and one display filter draws them all.
    struct Speaker: Equatable {
        /// The map beside the mix that has the scale bar (the mix, of another size, has its own).
        var scaleBar: String?
        /// The mix where it draws element maps, else the first element map.
        var filter: String?

        init(_ composition: (anchor: EDXGridItem?, rest: [EDXGridItem])) {
            scaleBar = composition.rest.first?.id
            if case .mix(let members)? = composition.anchor?.kind, members.contains(where: { $0.tile != nil }) {
                filter = EDXGridItem.mixID
            } else {
                filter = composition.rest.first { if case .map = $0.kind { true } else { false } }?.id
            }
        }
    }

    /// A click on a tile: in the mix or out. The choice becomes the person's (an empty choice is a valid one).
    public static func toggle(_ id: String, in mix: inout ColorMix, scan: [Float]?, tiles: [EDXMapTile]) {
        var chosen = Set(selection(mix, scan: scan, tiles: tiles))
        if !chosen.insert(id).inserted { chosen.remove(id) }
        mix.members = selectable(scan: scan, tiles: tiles).filter(chosen.contains)
        mix.isCustom = true
    }

    /// The layers of the mix in the order of the tiles: the person's selection, else every tile.
    public static func mixMembers(scan: [Float]?, tiles: [EDXMapTile], appearance: MapAppearance) -> [EDXMixMember] {
        let chosen = Set(selection(appearance.mix, scan: scan, tiles: tiles))
        var out: [EDXMixMember] = []
        if let scan, chosen.contains("haadf") { out.append(EDXMixMember(id: "haadf", tile: nil, scan: scan)) }
        out += tiles.filter { chosen.contains($0.symbol) }.map { EDXMixMember(id: $0.symbol, tile: $0, scan: nil) }
        return out
    }
}

struct EDXMapsBlock: View {
    let session: EDXSession
    @Bindable var state: EDXRoomState
    /// The app's marks over a tile (`EDXRoomActions.mapOverlay`); nil draws nothing.
    var overlay: ((_ tileID: String, _ context: MapTileOverlayContext) -> AnyView)? = nil
    /// Under a finger: the elements as chips above the picture.
    var showsElements = true

    @Environment(\.roomyControls) private var isRoomy

    var body: some View {
        // One read of each observed property, here, handed down as values.
        let tiles = session.shownTiles
        let mapsState = session.mapsState
        let nx = session.source?.nx ?? 0, ny = session.source?.ny ?? 0
        let scan = session.source?.scanImage
        let composition = EDXMapsComposition.items(scan: scan, tiles: tiles, appearance: state.appearance)
        let regions = EDXRegionBridge.set(session, linesFocused: state.linesFocused)
        let speaker = EDXMapsComposition.Speaker(composition)
        VStack(spacing: 0) {
            if nx * ny == 1 {
                // One pixel: a map would be one flat square. The spectrum and the composition below are the result.
                ContentUnavailableView("A single spectrum has no maps", systemImage: "waveform.path",
                                       description: Text("Its spectrum and its composition are the result."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("edx.noMaps")
            } else {
                // Under a finger the elements are chips over one large picture; the maps side by side are a press away.
                if isRoomy, showsElements { EDXElementChips(scan: scan, width: nx, tiles: tiles, state: state) }
                AnchoredMapsBlock(anchor: composition.anchor, items: isRoomy && !state.showsEachMap ? [] : composition.rest,
                                  aspect: CGFloat(max(nx, 1)) / CGFloat(max(ny, 1)), storageKey: "edx.mapsSplit",
                                  solo: $state.soloTile, soloEnabled: false) { item, size, isAnchor in
                    EDXMapTileHost(item: item, size: size, nx: nx, ny: ny, mapsState: mapsState,
                                   regions: isAnchor ? regions : nil, session: session, state: state, overlay: overlay, speaker: speaker)
                }
                // The maps are what the room zooms: the View menu's Zoom commands act on them.
                .mapZoomCommandTarget($state.mapView)
            }
        }
        // Once for a set of elements: a region that is drawn or left must not change the picture's colours.
        .onChange(of: tiles.map(\.symbol), initial: true) { _, symbols in
            state.startMix(with: EDXMapsComposition.strongest(session.tiles, among: symbols))
        }
        .accessibilityIdentifier("edx.maps")
    }
}

/// One tile with its picture made off the main actor, and the wiring of its regions, hover and popover.
struct EDXMapTileHost: View {
    let item: EDXGridItem
    let size: CGSize
    let nx: Int
    let ny: Int
    let mapsState: EDXMapsState
    let regions: SpectralRegionSet?
    let session: EDXSession
    @Bindable var state: EDXRoomState
    let overlay: ((_ tileID: String, _ context: MapTileOverlayContext) -> AnyView)?
    let speaker: EDXMapsComposition.Speaker
    @State private var image: CGImage?
    @Environment(\.roomyControls) private var isRoomy

    private var appearance: MapAppearance { state.appearance }

    /// Every tile but the colour mix is selected by a click: what is selected is what the mix on the left shows.
    private var isMix: Bool { if case .mix = item.kind { true } else { false } }
    private var tileID: String? { switch item.kind { case .scan: "haadf"; case .map(let tile): tile.symbol; case .mix: nil } }
    private var inMix: Bool? {
        guard let id = tileID else { return nil }
        return EDXMapsComposition.selection(appearance.mix, scan: session.source?.scanImage, tiles: session.shownTiles).contains(id)
    }
    private var toggleMix: (() -> Void)? {
        guard let id = tileID else { return nil }
        return { EDXMapsComposition.toggle(id, in: &state.appearance.mix, scan: session.source?.scanImage, tiles: session.shownTiles) }
    }

    /// The colours the tile's name stands beside, and the scale bar where this tile has it.
    private var key: MapTileKey {
        func color(_ id: String) -> RegionColor {
            appearance.coloring(for: id, default: id == "haadf" ? .colormap(.gray) : EDXRegionBridge.defaultColoring(id)).endColor
        }
        var members: [MapTileMember] = []
        if case .mix(let maps) = item.kind { members = maps.map { MapTileMember(name: $0.id == "haadf" ? "HAADF" : $0.id, color: color($0.id)) } }
        return MapTileKey(color: tileID.map(color), members: members, showsScaleBar: isMix || speaker.scaleBar == item.id)
    }

    /// The pixel read on all tiles, with this one's value; only where the maps are worked by touch, so a Mac's tile does not follow the
    /// pointer over its neighbours.
    private func probe(_ spec: Spec) -> MapTileProbe? {
        guard isRoomy else { return nil }
        let pixel = state.readPixel
        return MapTileProbe(pixel: pixel.map { (x: $0.x, y: $0.y) }, reading: pixel.flatMap { p in spec.valueText(p.x, p.y).map { tileID == "haadf" ? "HAADF " + $0 : $0 } },
                            onTap: { state.probe(x: $0, y: $1) })
    }

    var body: some View {
        let spec = Self.spec(for: item, appearance: appearance, filter: state.mapFilter, width: nx, memo: session.filteredMaps)
        MapTileView(title: spec.title, detail: spec.detail, image: image, size: size, scanWidth: nx, scanHeight: ny,
                    pixelSize: session.scanPixel?.size, pixelUnit: session.scanPixel?.unit,
                    regions: regions.map { set in
                        var tile = MapTileRegions(set: set, tool: state.tool,
                                       onRectangle: { state.linesFocused = false; session.drawRectangle(PixelRect(x0: $0, y0: $1, x1: $2, y1: $3)) },
                                       onEllipse: { state.linesFocused = false; session.drawEllipse(PixelRect(x0: $0, y0: $1, x1: $2, y1: $3)) },
                                       onPolygon: { state.linesFocused = false; session.drawPolygon($0.map { PixelPoint(x: $0.x, y: $0.y) }) },
                                       onLine: { if session.drawLine(from: PixelPoint(x: $0.x, y: $0.y), to: PixelPoint(x: $1.x, y: $1.y)) != nil { state.linesFocused = true } },
                                       onEdit: { EDXRegionBridge.edit($0, $1, in: session) },
                                       onDrag: { session.previewRegion($0.flatMap { EDXRegionBridge.region($0.geometry) }) },
                                       onSelect: { EDXRegionBridge.select($0, in: session, state: state) },
                                       onDelete: { EDXRegionBridge.deleteSelected(in: session, state: state) })
                        if isRoomy { tile.sketch = state.polygonSketch }
                        return tile
                    },
                    filteredTag: spec.filtered && speaker.filter == item.id,
                    inMix: inMix, onToggleMix: toggleMix, key: key, placeholder: isMix && spec.isEmpty ? (isRoomy ? EDXMapsComposition.touchPlaceholder : EDXMapsComposition.placeholder) : nil, transform: $state.mapView,
                    probe: probe(spec),
                    onHover: { pixel in
                        state.hoverPixel = pixel.map { EDXHoverPixel(x: $0.x, y: $0.y) }
                        state.readout = pixel.map { p in ["x \(p.x), y \(p.y)", spec.valueText(p.x, p.y)].compactMap { $0 }.joined(separator: " · ") }
                    },
                    controls: { controls },
                    // The app's marks over this tile (mac4DSTEM's precipitate glyphs), by the tile's id: the scan image, an element, the colour mix.
                    overlay: { context in
                        if let overlay { overlay(tileID ?? EDXGridItem.mixID, context) }
                    })
            // The keyboard route to a region, heard on the tile itself (it has the focus after a click, or by Tab), never by the split's divider beside it:
            // Return draws the chosen tool's shape in the middle of the scan, the arrows move the selected region a pixel (shift: ten). A pixel
            // marked by a tap goes first: the tap leaves the region selected, and a region has no undo.
            .onKeyPress(.return) { EDXRegionBridge.drawByKeyboard(in: session, state: state) ? .handled : .ignored }
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                guard let step = EDXRegionBridge.arrowStep(press.key, shift: press.modifiers.contains(.shift)) else { return .ignored }
                if isRoomy, state.stepProbe(dx: step.dx, dy: step.dy, width: nx, height: ny) { return .handled }
                return EDXRegionBridge.nudgeSelected(dx: step.dx, dy: step.dy, in: session, state: state) ? .handled : .ignored
            }
            // Busy is said, not only dimmed (EMSuiteUI Q8): a word on the tile beside the faded picture.
            .opacity(mapsState == .running ? 0.5 : 1)
            .overlay { if mapsState == .running { EDXMapTileBusyBadge() } }
            .task(id: spec.pictureKey) {
                if spec.isEmpty { image = nil; return }
                let make = spec.raster, (w, h) = (nx, ny)
                let made = await Task.detached(priority: .userInitiated) { EDXMapRaster.cgImage(rgba: make(), width: w, height: h) }.value
                // A newer picture's task replaced this one meanwhile (SwiftUI cancels it): the late raster never overwrites it (EMSuiteUI#125).
                guard !Task.isCancelled else { return }
                image = made
            }
    }

    /// The popover a tile's name opens (on iPad its scale bar): mac4DSTEM's display popover.
    private var controls: some View { EDXMapPopover(item: item, session: session, state: state) }

    /// Everything the tile shows that depends on its kind, as values.
    struct Spec {
        var title: String
        var detail: String?
        var valueText: (Int, Int) -> String?
        var raster: @Sendable () -> [UInt8]
        /// What the picture is made from; a new key is a new picture.
        var pictureKey: String
        /// The colour mix with nothing selected: no picture, the placeholder shows.
        var isEmpty = false
        /// The picture is drawn through the display filter (the tile's "filtered" tag).
        var filtered = false
        /// The colour bar that reads the picture, for a figure; nil for the scan image and the colour mix.
        var colourBar: @Sendable () -> EDXFigureColourBar? = { nil }
    }

    /// The filter a tile is drawn through: composition tiles only, never the net maps or the HAADF.
    static func filter(of tile: EDXMapTile, _ chosen: EDXMapFilter) -> EDXMapFilter { tile.mode == .net ? .off : chosen }

    /// `memo`: the session's filtered maps, so a tile's filter and window are made once per map, not per picture (nil: afresh).
    static func spec(for item: EDXGridItem, appearance: MapAppearance, filter chosen: EDXMapFilter, width: Int,
                     memo: EDXFilteredMaps? = nil) -> Spec {
        switch item.kind {
        case .scan(let scan):
            let coloring = appearance.coloring(for: "haadf", default: .colormap(.gray)), adjustment = appearance.adjustment(for: "haadf")
            return Spec(title: "HAADF", detail: nil,
                        valueText: { [width] x, y in
                            let i = y * width + x
                            return i < scan.count && scan[i].isFinite ? "\(Num.sig(Double(scan[i]), 4)) intensity" : nil
                        },
                        raster: { @Sendable in
                            let (values, upper) = EDXTileDisplay.shifted(scan)
                            return MapRaster.rgba(values: values, coloring: coloring, upper: upper, adjustment: adjustment)
                        },
                        pictureKey: "haadf-\(coloring.hashValue)-\(adjustment.hashValue)")
        case .map(let tile):
            let coloring = appearance.coloring(for: tile.symbol, default: EDXRegionBridge.defaultColoring(tile.symbol)), stored = appearance.adjustments[tile.symbol]
            let values = tile.values, width = tile.width, height = tile.height, top = tile.maxValue, filter = Self.filter(of: tile, chosen)
            let symbol = tile.symbol, version = tile.version, drawing = tile.drawing, unit = tile.mode.unit
            let display = { @Sendable in
                EDXTileDisplay.make(values: values, width: width, height: height, top: top, filter: filter, stored: stored,
                                    drawing: drawing, memo: memo.map { (maps: $0, symbol: symbol, version: version) })
            }
            return Spec(title: tile.symbol, detail: tile.mode == .massThickness ? unit : tile.line.replacingOccurrences(of: tile.symbol + " ", with: ""),
                        valueText: { [symbol = tile.symbol, mode = tile.mode] x, y in
                            let i = y * width + x
                            guard i < values.count else { return nil }
                            if values[i].isFinite { return "\(symbol) \(Num.sig(values[i], 4)) \(mode.unit)" }
                            // The picture may be bright here, made from the counts around the pixel.
                            return mode == .net ? nil : "\(symbol) no \(mode.unit) in this pixel alone"
                        },
                        raster: { @Sendable in
                            let d = display()
                            // A missing pixel is the scale's bottom: no width, no hatching.
                            return MapRaster.rgba(values: d.values, coloring: coloring, upper: d.upper > 0 ? d.upper : nil, adjustment: d.adjustment)
                        },
                        pictureKey: "\(tile.symbol)-\(tile.version)-\(coloring.hashValue)-\(stored.hashValue)-\(filter.rawValue)", filtered: filter.isOn,
                        colourBar: { @Sendable in
                            let d = display()
                            return EDXFigureColourBar.make(of: d.values, upper: d.upper, adjustment: d.adjustment, unit: unit) {
                                MapRaster.rgba(values: $0, coloring: coloring, upper: 1, adjustment: d.adjustment)
                            }
                        })
        case .mix(let members):
            let parts = members.map { member -> (layer: @Sendable () -> MapRaster.MixLayer, key: String) in
                if let tile = member.tile {
                    let color = appearance.coloring(for: tile.symbol, default: EDXRegionBridge.defaultColoring(tile.symbol)).endColor, stored = appearance.adjustments[tile.symbol]
                    let values = tile.values, width = tile.width, height = tile.height, top = tile.maxValue, filter = Self.filter(of: tile, chosen)
                    let symbol = tile.symbol, version = tile.version, drawing = tile.drawing
                    return ({ @Sendable in
                        let d = EDXTileDisplay.make(values: values, width: width, height: height, top: top, filter: filter, stored: stored,
                                                   drawing: drawing, memo: memo.map { (maps: $0, symbol: symbol, version: version) })
                        return MapRaster.MixLayer(values: d.values, color: color, upper: d.upper > 0 ? d.upper : nil, adjustment: d.adjustment)
                    }, "\(member.id)-\(color.hashValue)-\(stored.hashValue)-\(filter.rawValue)")
                }
                // The scan image is a grey layer under the colours: its finite range shifted to start at 0.
                let scan = member.scan ?? [], adjustment = appearance.adjustment(for: "haadf")
                return ({ @Sendable in
                    MapRaster.MixLayer(values: EDXTileDisplay.shifted(scan).values, color: RegionColor(red: 0.5, green: 0.5, blue: 0.5), adjustment: adjustment)
                }, "haadf-\(adjustment.hashValue)")
            }
            let count = members.first.map { $0.tile?.values.count ?? $0.scan?.count ?? 0 } ?? 0
            let layers = parts.map(\.layer)
            return Spec(title: "Colour mix", detail: members.isEmpty ? nil : members.map { $0.id == "haadf" ? "HAADF" : $0.id }.joined(separator: " + "),
                        valueText: { _, _ in nil },
                        raster: { @Sendable in MapRaster.mix(layers.map { $0() }, count: count) },
                        pictureKey: members.isEmpty ? "mix-empty" : "mix-" + members.map { "\($0.version)" }.joined() + "-" + parts.map(\.key).joined(separator: "|"),
                        isEmpty: members.isEmpty, filtered: members.contains { $0.tile.map { Self.filter(of: $0, chosen).isOn } ?? false })
        }
    }
}

/// What a numeric tile draws (pure, made off the main actor): the values through the display filter, for a composition tile the composition of the pooled
/// counts (`EDXDrawnComposition`); the scale's top (the raw map's maximum, so the filter does not rescale a map, or the drawn one's where that is larger);
/// and the contrast window: the stored one, else the map's own (`EDXFilteredMaps.Result.displayRange`).
nonisolated struct EDXTileDisplay {
    var values: [Double]
    var upper: Double
    var adjustment: MapAdjustment
    /// The map's own window, which it opens with.
    var fallback: MapAdjustment

    /// What Reset Range makes of the window `shown`: one set by hand goes back to the map's own, the map's own opens to the whole range, so that the
    /// link always does something. The gamma stays, it is no range. nil where the whole range is the map's own and is shown.
    static func afterReset(_ shown: MapAdjustment, own: MapAdjustment) -> MapAdjustment? {
        guard shown.low == own.low, shown.high == own.high else { return MapAdjustment(low: own.low, high: own.high, gamma: shown.gamma) }
        return own.low == 0 && own.high == 1 ? nil : MapAdjustment(gamma: shown.gamma)
    }

    /// The tile a session's map draws. `memo` (the session's `filteredMaps`, the map's symbol and version) keeps the filtered values and the
    /// percentile window between pictures, so a contrast or gamma tick only recolours (MacEMUI#158); nil makes them afresh.
    static func make(values: [Double], width: Int, height: Int, top: Double, filter: EDXMapFilter, stored: MapAdjustment?,
                     drawing: EDXTileDrawing? = nil, memo: (maps: EDXFilteredMaps, symbol: String, version: Int)? = nil) -> EDXTileDisplay {
        let drawn = memo.map {
            $0.maps.result(symbol: $0.symbol, version: $0.version, filter: filter, values: values, width: width, height: height, drawing: drawing)
        } ?? EDXFilteredMaps.make(filter: filter, values: values, width: width, height: height, drawing: drawing)
        // A drawn pixel can be above every raw one: where one element was seen alone the raw map has no value.
        let upper = drawing == nil ? top : drawn.values.reduce(top) { $1.isFinite ? max($0, $1) : $0 }
        var fallback = MapAdjustment()
        if upper > 0, let range = drawn.displayRange { fallback = MapAdjustment(low: range.lowerBound / upper, high: range.upperBound / upper) }
        return EDXTileDisplay(values: drawn.values, upper: upper, adjustment: stored ?? fallback, fallback: fallback)
    }

    /// The scan image's finite range shifted to start at 0, and the span (the full scale).
    static func shifted(_ scan: [Float]) -> (values: [Double], upper: Double) {
        let finite = scan.filter(\.isFinite)
        let lo = Double(finite.min() ?? 0), hi = Double(finite.max() ?? 1)
        return (scan.map { $0.isFinite ? Double($0) - lo : .nan }, hi > lo ? hi - lo : 1)
    }
}

/// The popover of a tile: `MapDisplayPopover` over the session's values. The histogram is made once per tile and filter, off the main actor.
private struct EDXMapPopover: View {
    let item: EDXGridItem
    let session: EDXSession
    @Bindable var state: EDXRoomState
    @State private var shown: Shown?

    struct Shown {
        var counts: [Int]
        var statistics: HistogramStatistics
        var title: String
        var fallback: MapAdjustment
    }

    private var id: String? { switch item.kind { case .scan: "haadf"; case .map(let tile): tile.symbol; case .mix: nil } }
    private var fallback: MapAdjustment { shown?.fallback ?? MapAdjustment() }
    private var effective: MapAdjustment { id.flatMap { state.appearance.adjustments[$0] } ?? fallback }
    private var afterReset: MapAdjustment? { EDXTileDisplay.afterReset(effective, own: fallback) }
    private var resetHelp: String {
        let leadsBack = afterReset?.low == fallback.low && afterReset?.high == fallback.high
        return leadsBack ? "Back to the range the map opened with" : ShellSpectroscopy.MapDisplayPopover.fullRangeHelp
    }
    /// The window is stored unless it is the default one.
    private func commit(_ a: MapAdjustment) { if let id { state.appearance.adjustments[id] = a == fallback ? nil : a } }
    private func binding(_ keyPath: WritableKeyPath<MapAdjustment, Double>) -> Binding<Double> {
        Binding(get: { effective[keyPath: keyPath] }, set: { var a = effective; a[keyPath: keyPath] = $0; commit(a) })
    }

    var body: some View {
        let scan = session.source?.scanImage, tiles = session.shownTiles
        ShellSpectroscopy.MapDisplayPopover(kind: kind(scan: scan, tiles: tiles), histogram: shown.map { MapDisplayHistogram(counts: $0.counts, statistics: $0.statistics, title: $0.title) },
                          low: binding(\.low), high: binding(\.high), gamma: binding(\.gamma),
                          reset: { if let afterReset { commit(afterReset) } },
                          resetHelp: resetHelp,
                          offersReset: afterReset != nil)
            .modifier(PopoverForm())
            .task(id: key) {
                let made = await Self.histogram(of: item.kind, filter: state.mapFilter, memo: session.filteredMaps)
                guard !Task.isCancelled else { return }
                shown = made
            }
    }

    private var key: String {
        switch item.kind { case .scan: "haadf"; case .map(let tile): "\(tile.symbol)-\(tile.version)-\(EDXMapTileHost.filter(of: tile, state.mapFilter).rawValue)"; case .mix: "mix" }
    }

    private func kind(scan: [Float]?, tiles: [EDXMapTile]) -> ShellSpectroscopy.MapDisplayPopover.Kind {
        switch item.kind {
        case .scan:
            return .reference(colormap: Binding(
                get: { if case .colormap(let k) = state.appearance.coloring(for: "haadf", default: .colormap(.gray)) { k } else { .gray } },
                set: { state.appearance.set(.colormap($0), for: "haadf") }))
        case .map(let tile):
            let fallback = EDXRegionBridge.defaultColoring(tile.symbol)
            return .element(color: Binding(get: { state.appearance.coloring(for: tile.symbol, default: fallback).endColor },
                                           set: { state.appearance.set(.color($0), for: tile.symbol) }))
        case .mix:
            let items = EDXMapsComposition.selectable(scan: scan, tiles: tiles).map {
                MapColorItem(id: $0, title: $0 == "haadf" ? "HAADF" : $0, defaultColoring: $0 == "haadf" ? .colormap(.gray) : EDXRegionBridge.defaultColoring($0))
            }
            return .mix(items: items,
                        isIn: { EDXMapsComposition.selection(state.appearance.mix, scan: scan, tiles: tiles).contains($0) },
                        toggle: { EDXMapsComposition.toggle($0, in: &state.appearance.mix, scan: scan, tiles: tiles) })
        }
    }

    /// The histogram of what the tile draws, over 0 to the scale's top (the window is a fraction of that range, as the picture applies it).
    private static func histogram(of kind: EDXGridItem.Kind, filter chosen: EDXMapFilter, memo: EDXFilteredMaps?) async -> Shown? {
        switch kind {
        case .mix: return nil
        case .scan(let scan):
            return await Task.detached(priority: .userInitiated) {
                let (values, upper) = EDXTileDisplay.shifted(scan)
                return make(values: values, top: upper, fallback: MapAdjustment(), title: "Histogram")
            }.value
        case .map(let tile):
            let values = tile.values, (w, h, top) = (tile.width, tile.height, tile.maxValue), filter = EDXMapTileHost.filter(of: tile, chosen)
            let (symbol, version, drawing) = (tile.symbol, tile.version, tile.drawing)
            return await Task.detached(priority: .userInitiated) {
                let d = EDXTileDisplay.make(values: values, width: w, height: h, top: top, filter: filter, stored: nil,
                                            drawing: drawing, memo: memo.map { (maps: $0, symbol: symbol, version: version) })
                return make(values: d.values, top: d.upper, fallback: d.fallback, title: filter.isOn ? "Histogram · filtered, \(filter.title)" : "Histogram")
            }.value
        }
    }

    private nonisolated static func make(values: [Double], top: Double, fallback: MapAdjustment, title: String) -> Shown? {
        let finite = values.filter(\.isFinite)
        guard top > 0, !finite.isEmpty else { return nil }
        let statistics = HistogramStatistics(minimum: 0, maximum: Float(top), mean: Float(finite.reduce(0, +) / Double(finite.count)))
        return Shown(counts: MapHistogram.bins(values: values, range: 0...top), statistics: statistics, title: title, fallback: fallback)
    }
}

/// The Mac's grouped form at its content's height; iPad's rows have their own look and scroll in a popover that is too low.
private struct PopoverForm: ViewModifier {
    func body(content: Content) -> some View {
        #if os(macOS)
        content.formStyle(.grouped).scrollContentBackground(.hidden).fixedSize(horizontal: false, vertical: true)
        #else
        content
        #endif
    }
}

/// The outline of a region in the points of a picture (the maps figure draws it); nil for the whole map.
nonisolated enum EDXMapOutline {
    /// The selected region's outline in the picture's points; nil for the whole map (no outline).
    static func outline(of region: EDXRegion, in size: CGSize, nx: Int, ny: Int) -> Path? {
        guard nx > 0, ny > 0 else { return nil }
        let sx = size.width / CGFloat(nx), sy = size.height / CGFloat(ny)
        func box(_ r: PixelRect) -> CGRect { CGRect(x: CGFloat(r.x0) * sx, y: CGFloat(r.y0) * sy, width: CGFloat(r.width) * sx, height: CGFloat(r.height) * sy) }
        switch region {
        case .wholeMap, .pool: return nil
        case .rectangle(let r): return Path(box(r))
        case .ellipse(let r): return Path(ellipseIn: box(r))
        case .polygon(let v):
            guard let first = v.first else { return nil }
            return Path { p in
                p.move(to: CGPoint(x: first.x * sx, y: first.y * sy))
                for q in v.dropFirst() { p.addLine(to: CGPoint(x: q.x * sx, y: q.y * sy)) }
                p.closeSubpath()
            }
        }
    }}

/// A tile's "Updating" badge while its maps are computed: the second signal beside the faded picture, legible on the dark stage in
/// both appearances. VoiceOver hears the inspector's status line, so the badge is one plain element with the same word.
struct EDXMapTileBusyBadge: View {
    nonisolated static let text = "Updating…"

    var body: some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.small).accessibilityHidden(true)
            Text(Self.text)
        }
        .picturePlate()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("edx.mapTile.busy")
    }
}
