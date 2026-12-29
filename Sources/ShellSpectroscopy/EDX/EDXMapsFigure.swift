//
//  EDXMapsFigure.swift
//  Role: the maps as one PNG (the Export section's "Maps as PNG…"): the shown tiles in a grid, each with its title, the regions
//        where the room draws them (every shown pin and line on the colour mix, in its own colour; on every tile when the figure
//        has no mix), a scale bar from the file's pixel size and its colour bar with the values at the two ends; under the grid, once,
//        how the compositions were made. The picture is a SwiftUI view rendered by `ImageRenderer`; the pixels of a
//        tile are `EDXMapRaster`'s, the bar's numbers ImagoKit's (`EDXExports.scaleBar`). Presentation only.
//

import SwiftUI
import SpectroCore
import SpectroEDX
import ImageIO
import UniformTypeIdentifiers
import ShellEDXModel

/// One picture of the figure made by its room (the EELS room's maps and colour mix): the title, the detail beside it, the RGBA pixels and the footer.
public struct EDXFigureCell: Identifiable {
    public private(set) var id: String
    public private(set) var title: String
    package private(set) var detail: String
    public private(set) var rgba: [UInt8]
    public private(set) var width: Int
    public private(set) var height: Int
    public private(set) var footer: String?
    /// The colour bar under the picture: the ramp it is drawn with and the values at its ends. nil: no bar (a colour mix, a flat map).
    public private(set) var colourBar: EDXFigureColourBar?

    public init(id: String, title: String, detail: String, rgba: [UInt8], width: Int, height: Int, footer: String?,
                colourBar: EDXFigureColourBar? = nil) {
        self.id = id; self.title = title; self.detail = detail; self.rgba = rgba; self.width = width; self.height = height; self.footer = footer
        self.colourBar = colourBar
    }
}

/// A cell's colour bar (Electron-Microscopy-Studio#861): the ramp the cell's picture is drawn with, `width` × 1 RGBA from the low end to the
/// high end, and the values at those ends in words with their unit ("0.21", "0.85 t/λ"). The room makes both with the same colouring,
/// window and gamma as the picture, so the bar reads the picture.
public nonisolated struct EDXFigureColourBar: Equatable, Sendable {
    public private(set) var rgba: [UInt8]
    public private(set) var width: Int
    public private(set) var low: String
    public private(set) var high: String

    public init(rgba: [UInt8], width: Int, low: String, high: String) {
        self.rgba = rgba; self.width = width; self.low = low; self.high = high
    }

    /// The bar of `values` drawn from 0 to `upper` through `adjustment`: `colours` paints values on a scale of 0 to 1 with the map's own colours and
    /// gamma. Its ends are the values at the window's two ends, in the figure's locale (a point, as its other numbers), with ≤ or ≥
    /// where the window leaves out values of the map: they are drawn in the end's colour. nil with no scale.
    package static func make(of values: [Double], upper: Double, adjustment: MapAdjustment, unit: String, colours: ([Double]) -> [UInt8]) -> EDXFigureColourBar? {
        guard upper > 0, upper.isFinite, adjustment.high > adjustment.low else { return nil }
        let steps = 256
        let fractions = (0..<steps).map { adjustment.low + (adjustment.high - adjustment.low) * Double($0) / Double(steps - 1) }
        let low = end(adjustment.low * upper), high = end(adjustment.high * upper)
        // A net count can be below 0. An end that rounds to the largest value is that value.
        let isBelow = adjustment.low > 0 || values.contains { $0 < 0 }, isAbove = high != end(upper)
        return EDXFigureColourBar(rgba: colours(fractions), width: steps, low: (isBelow ? "\u{2264} " : "") + low,
                                  high: (isAbove ? "\u{2265} " : "") + high + " " + unit)
    }

    private static func end(_ value: Double) -> String {
        let locale = Locale(identifier: "en_US_POSIX")
        return abs(value) >= 100 ? Num.fixed(value, 0, locale: locale) : Num.sig(value, 3, locale: locale)
    }
}

/// A map's pixels as the room draws it and the colour bar that reads them.
nonisolated struct EDXFigurePicture: Sendable {
    var rgba: [UInt8]
    var colourBar: EDXFigureColourBar?
}

/// What the figure draws; a plain value so a test can build one without a session.
public struct EDXFigureContent {
    public private(set) var title: String
    package private(set) var subtitle: String
    public private(set) var tiles: [EDXMapTile]
    public private(set) var region: EDXRegion
    public private(set) var nx: Int
    public private(set) var ny: Int
    package private(set) var bar: (fraction: Double, label: String)?
    /// The maps in the colour mix; drawn as the first tile when there are any.
    public private(set) var mix: [EDXMapTile] = []
    /// Whether the scale bar and the selected region are drawn (the export's two toggles).
    package private(set) var showsScaleBar = true
    package private(set) var showsRegion = true
    /// Pictures another room made (the EELS maps, its colour mix first), drawn after the EDS tiles with the same frame, region and scale bar.
    package private(set) var cells: [EDXFigureCell] = []
    /// The room's pins and lines as its colour mix draws them (hidden ones stay hidden, the selected one heavier). nil: only `region`, in white, on every tile.
    public private(set) var regions: SpectralRegionSet?
    /// The RGBA pixels of each map as the room draws it (by symbol; `EDXFigureContent.mixKey` for the colour mix): its colour, contrast window,
    /// gamma and display filter, made off the main actor by the same code as the room's tiles (EMSuiteUI#125: the figure drew every map in its
    /// default colours, so the export was not the picture on screen). A map without one is drawn in its default colouring.
    package var rasters: [String: [UInt8]] = [:]
    package static let mixKey = "colourMix"
    /// What each picture of `rasters` was made from, by symbol (`EDXTileDrawing.note`).
    package var pictureNotes: [String: String] = [:]
    /// The colour bar of each picture of `rasters`, by symbol, made with it (EMSuiteUI#391). A map with no value above 0 has none.
    package var colourBars: [String: EDXFigureColourBar] = [:]

    /// The colour bar under a map: its picture's, or the default colouring's from 0 to the largest value.
    package func colourBar(of tile: EDXMapTile) -> EDXFigureColourBar? {
        if rasters[tile.symbol] != nil { return colourBars[tile.symbol] }
        return EDXFigureColourBar.make(of: tile.values, upper: tile.maxValue, adjustment: MapAdjustment(), unit: tile.mode.unit) {
            EDXMapRaster.rgba(values: $0, hue: EDXRoomFormat.hue(symbol: tile.symbol))
        }
    }

    private func words(of tile: EDXMapTile) -> [String] {
        // Beside a picture made from pooled counts its own note says what is empty; the gaps are those of the single pixels' numbers.
        (rasters[tile.symbol] == nil ? nil : pictureNotes[tile.symbol]).map { [$0] + tile.words } ?? tile.gaps + tile.words
    }

    /// How the maps were made, said once under the grid: every statement that holds for all of them.
    package var method: String? {
        guard let first = tiles.first else { return nil }
        let others = tiles.dropFirst().map { words(of: $0) }
        return Self.line(words(of: first).filter { word in others.allSatisfy { $0.contains(word) } })
    }

    /// What holds for this map and not for all, under it.
    package func footer(of tile: EDXMapTile) -> String? {
        let all = tiles.map { words(of: $0) }
        return Self.line(words(of: tile).filter { word in !all.allSatisfy { $0.contains(word) } })
    }

    private static func line(_ words: [String]) -> String? { words.isEmpty ? nil : words.joined(separator: " \u{00B7} ") }

    /// Keeps only these maps, in this order (an agent's "Fe and Ni side by side", Electron-Microscopy-Studio#672).
    package mutating func keepTiles(_ symbols: [String]) {
        tiles = symbols.compactMap { symbol in tiles.first { $0.symbol == symbol } }
    }

    public init(title: String, subtitle: String, tiles: [EDXMapTile], region: EDXRegion, nx: Int, ny: Int, bar: (fraction: Double, label: String)?,
                mix: [EDXMapTile] = [], showsScaleBar: Bool = true, showsRegion: Bool = true, cells: [EDXFigureCell] = [], regions: SpectralRegionSet? = nil) {
        self.title = title; self.subtitle = subtitle; self.tiles = tiles; self.region = region; self.nx = nx; self.ny = ny; self.bar = bar
        self.mix = mix; self.showsScaleBar = showsScaleBar; self.showsRegion = showsRegion; self.cells = cells; self.regions = regions
    }

    /// Whether a tile draws the regions: with the room's set, the colour mix only (as in the room), or every tile when the figure has no mix;
    /// without it, every tile (the selected region).
    package func drawsRegions(onMix isMix: Bool) -> Bool {
        guard showsRegion else { return false }
        guard regions != nil else { return true }
        return isMix || mix.isEmpty
    }
}

public struct EDXMapsFigure: View {
    let content: EDXFigureContent

    public init(content: EDXFigureContent) { self.content = content }
    static let cellWidth: CGFloat = 300
    static let columns = 3
    static let spacing: CGFloat = 10

    public var body: some View {
        let cols = max(1, min(Self.columns, content.tiles.count + content.cells.count))
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(content.title).font(.headline)
                Text(content.subtitle).font(.caption).foregroundStyle(.white.opacity(0.7))
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.cellWidth), spacing: Self.spacing, alignment: .top), count: cols), alignment: .leading, spacing: 12) {
                if !content.mix.isEmpty { mixCell }
                ForEach(content.tiles) { tile in cell(tile) }
                ForEach(content.cells) { c in cell(c) }
            }
            if let method = content.method {
                // As wide as the grid: without a width the line would set the figure's.
                Text(method).font(.caption2).foregroundStyle(.white.opacity(0.7)).fixedSize(horizontal: false, vertical: true)
                    .frame(width: CGFloat(cols) * Self.cellWidth + CGFloat(cols - 1) * Self.spacing, alignment: .leading)
            }
        }
        .padding(16)
        .foregroundStyle(.white)
        .background(Color(white: 0.11))
        .environment(\.colorScheme, .dark)
    }

    private var mixCell: some View {
        let first = content.mix[0]
        let rgba = content.rasters[EDXFigureContent.mixKey] ?? MapRaster.mix(
            content.mix.map { MapRaster.MixLayer(values: $0.values, color: EDXRegionBridge.defaultColoring($0.symbol).endColor) }, count: first.values.count)
        let image = EDXMapRaster.cgImage(rgba: rgba, width: first.width, height: first.height)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("Colour mix").font(.callout.weight(.semibold))
                Text(content.mix.map(\.symbol).joined(separator: " + ")).font(.callout).foregroundStyle(.white.opacity(0.7))
            }
            Color.black
                .aspectRatio(CGFloat(max(first.width, 1)) / CGFloat(max(first.height, 1)), contentMode: .fit)
                .overlay { if let image { Image(decorative: image, scale: 1).interpolation(.none).resizable() } }
                .overlay { GeometryReader { geo in overlay(size: geo.size, isMix: true) } }
        }
        .frame(width: Self.cellWidth, alignment: .leading)
    }

    private func cell(_ tile: EDXMapTile) -> some View {
        let rgba = content.rasters[tile.symbol]
            ?? EDXMapRaster.rgba(values: tile.values, hue: EDXRoomFormat.hue(symbol: tile.symbol), width: tile.width)
        let image = EDXMapRaster.cgImage(rgba: rgba, width: tile.width, height: tile.height)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(tile.symbol).font(.callout.weight(.semibold))
                Text(tile.line).font(.callout).foregroundStyle(.white.opacity(0.7))
            }
            Color.black
                .aspectRatio(CGFloat(max(tile.width, 1)) / CGFloat(max(tile.height, 1)), contentMode: .fit)
                .overlay { if let image { Image(decorative: image, scale: 1).interpolation(.none).resizable() } }
                .overlay { GeometryReader { geo in overlay(size: geo.size) } }
            if let bar = content.colourBar(of: tile) { colourBar(bar) }
            if let footer = content.footer(of: tile) {
                Text(footer).font(.caption2).foregroundStyle(.white.opacity(0.7)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: Self.cellWidth, alignment: .leading)
    }

    private func cell(_ c: EDXFigureCell) -> some View {
        let image = EDXMapRaster.cgImage(rgba: c.rgba, width: c.width, height: c.height)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(c.title).font(.callout.weight(.semibold))
                Text(c.detail).font(.callout).foregroundStyle(.white.opacity(0.7))
            }
            Color.black
                .aspectRatio(CGFloat(max(c.width, 1)) / CGFloat(max(c.height, 1)), contentMode: .fit)
                .overlay { if let image { Image(decorative: image, scale: 1).interpolation(.none).resizable() } }
                .overlay { GeometryReader { geo in overlay(size: geo.size) } }
            if let bar = c.colourBar { colourBar(bar) }
            if let footer = c.footer {
                Text(footer).font(.caption2).foregroundStyle(.white.opacity(0.7)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: Self.cellWidth, alignment: .leading)
    }

    /// The low value, the ramp and the high value on one line under the picture, the ramp as wide as the line leaves.
    private func colourBar(_ bar: EDXFigureColourBar) -> some View {
        HStack(spacing: 6) {
            Text(bar.low).font(.caption2.monospacedDigit())
            Group {
                if let ramp = EDXMapRaster.cgImage(rgba: bar.rgba, width: bar.width, height: 1) {
                    Image(decorative: ramp, scale: 1).interpolation(.medium).resizable()
                } else {
                    Color.clear
                }
            }
            .frame(height: EDXLayout.figureColourBarThickness)
            .overlay { Rectangle().stroke(.white.opacity(0.4), lineWidth: 0.5) }
            Text(bar.high).font(.caption2.monospacedDigit())
        }
    }

    private func overlay(size: CGSize, isMix: Bool = false) -> some View {
        ZStack(alignment: .bottomLeading) {
            if content.drawsRegions(onMix: isMix) {
                if let set = content.regions {
                    RegionOverlay(set: set, scanWidth: content.nx, scanHeight: content.ny)
                } else if let outline = EDXMapOutline.outline(of: content.region, in: size, nx: content.nx, ny: content.ny) {
                    outline.stroke(.white, lineWidth: 1.5)
                }
            }
            if content.showsScaleBar, let bar = content.bar {
                VStack(alignment: .leading, spacing: 2) {
                    Text(bar.label).font(.caption2.monospaced())
                    Rectangle().frame(width: size.width * bar.fraction, height: EDXLayout.figureBarThickness)
                }
                .padding(6)
                .background(.black.opacity(0.45))
                .padding(6)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .bottomLeading)
    }

    /// The figure as an image at 2× (mac4DSTEM: the window's figure export takes it as one panel), or nil if the renderer made none.
    @MainActor public static func cgImage(_ content: EDXFigureContent) -> CGImage? {
        let renderer = ImageRenderer(content: EDXMapsFigure(content: content))
        renderer.scale = 2
        return renderer.cgImage
    }

    /// The PNG of the figure at 2×, or nil if the renderer made no image.
    @MainActor public static func png(_ content: EDXFigureContent) -> Data? {
        guard let image = cgImage(content) else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }
}

extension EDXSession {
    /// The room's pins and lines; a selected region that is no pin (a shape not kept) joins them in white, as the figure drew it before.
    func figureRegions(linesFocused: Bool) -> SpectralRegionSet {
        var set = EDXRegionBridge.set(self, linesFocused: linesFocused)
        if selectedPin == nil, let g = EDXRegionBridge.geometry(region) {
            let id = UUID()
            set = SpectralRegionSet(regions: set.regions + [SpectralRegion(id: id, name: "Selected", color: RegionColor(red: 1, green: 1, blue: 1), isVisible: true, geometry: g)],
                                    selectedID: linesFocused ? set.selectedID : id)
        }
        return set
    }

    /// The figure's content without pictures: the tiles the grid shows, the pins and lines as the colour mix shows them, the file's scale bar.
    /// Drawn like this it shows each pixel's own numbers; `EDXRoomState.mapsContentNow` adds the pictures on screen (EMSuiteUI#357).
    /// `linesFocused` says whether the selection (drawn heavier) is a line, as the room's state does.
    public func figureContent(scaleBar: Bool = true, regions: Bool = true, mix: [EDXMapTile] = [], linesFocused: Bool = false) -> EDXFigureContent? {
        guard let source else { return nil }
        let m = source.metadata
        return EDXFigureContent(title: fileName,
                                subtitle: EDXRoomFormat.region(region, pixels: region.pixelCount(nx: source.nx, ny: source.ny)) + " \u{00B7} " + (mapMode == .net ? "net counts" : mapMode.title),
                                tiles: shownTiles, region: region, nx: source.nx, ny: source.ny,
                                bar: EDXExports.scaleBar(pixelSize: m.scanPixelSize, unit: m.scanPixelUnit, nx: source.nx, ny: source.ny),
                                mix: mix, showsScaleBar: scaleBar, showsRegion: regions,
                                regions: figureRegions(linesFocused: linesFocused))
    }
}
