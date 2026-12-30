//
//  EDXRoomDisplay.swift
//  Role: the EDS room's map display as the agent door reads and sets it (Electron-Microscopy-Studio#672): each map the room shows, its
//        colouring, contrast window and gamma from the room's own `MapAppearance`, the values its tile draws (through the display filter,
//        as the scale bar's popover bins them), and the maps figure drawn now, as Maps as PNG… draws it, with the person's colours.
//
//        ONE SOURCE PER FACT: the values and the default window are `EDXTileDisplay.make`'s (the tile's and the popover's); the pictures
//        are `EDXMapTileHost.spec`'s rasters (`EDXRoomState.figurePictureJobs`, shared with the export) and `EDXMapsFigure.png`.
//

import Foundation
import ShellEDXModel
import ShellMetal
import SpectroCore

/// One map the room shows, as its tile draws it.
package struct EDXMapDisplay {
    /// The map's id in the appearance: the element's symbol, or "haadf" for the scan image.
    package var id: String
    package var title: String
    /// What the values are ("net counts", "wt%", "intensity").
    package var unit: String
    /// The scan image: coloured by a colormap; an element map is black to one colour.
    package var isReference: Bool
    /// The values the tile draws (composition maps through the display filter); NaN where the kit made none.
    package var values: [Double]
    /// The value that is full scale (fraction 1).
    package var top: Double
    /// The colouring until the person changes it.
    package var defaultColoring: MapColoring
    /// The window Reset Range returns to (the full range, or the percentile window of a filtered map).
    package var fallback: MapAdjustment
}

extension EDXRoomState {
    /// Every map the room shows, the scan image first, as its tile draws it.
    @MainActor package func mapDisplays(of session: EDXSession) -> [EDXMapDisplay] {
        var out: [EDXMapDisplay] = []
        if let scan = session.source?.scanImage {
            let (values, upper) = EDXTileDisplay.shifted(scan)
            out.append(EDXMapDisplay(id: "haadf", title: "HAADF", unit: "intensity", isReference: true, values: values, top: upper,
                                     defaultColoring: .colormap(.gray), fallback: MapAdjustment()))
        }
        let memo = session.filteredMaps
        for tile in session.shownTiles {
            let d = EDXTileDisplay.make(values: tile.values, width: tile.width, height: tile.height, top: tile.maxValue,
                                        filter: EDXMapTileHost.filter(of: tile, mapFilter), stored: nil,
                                        drawing: tile.drawing, memo: (maps: memo, symbol: tile.symbol, version: tile.version))
            out.append(EDXMapDisplay(id: tile.symbol, title: tile.line, unit: tile.mode.unit, isReference: false, values: d.values,
                                     top: d.upper, defaultColoring: EDXRegionBridge.defaultColoring(tile.symbol), fallback: d.fallback))
        }
        return out
    }

    /// The window a map is drawn with: the person's, or the one Reset Range returns to.
    package func effectiveAdjustment(of map: EDXMapDisplay) -> MapAdjustment { appearance.adjustments[map.id] ?? map.fallback }

    /// Sets a map's window and gamma as the scale bar's popover does: the window Reset Range returns to is not stored.
    package func setAdjustment(_ adjustment: MapAdjustment, of map: EDXMapDisplay) {
        appearance.adjustments[map.id] = adjustment == map.fallback ? nil : adjustment
    }

    /// What the room reads at the marked pixel and energy: the chips' and the spectrum header's numbers.
    package struct PointReading {
        package var pixel: (x: Int, y: Int)?
        /// Each shown map's own value at the pixel, before the display filter; NaN where it has none.
        package var values: [(id: String, unit: String, value: Double)] = []
        package var energy: Double?
        /// Of the plotted spectrum (the region's), in the channel at the energy.
        package var counts: Double?
        package var names: [EDXPeakNames.Name] = []
    }

    @MainActor package static func isInSpectrum(_ energy: Double, of session: EDXSession) -> Bool { SpectrumCursor.channel(at: energy, in: session.plot) != nil }

    @MainActor package func pointReading(of session: EDXSession) -> PointReading {
        var out = PointReading()
        if let pixel = probePixel, let source = session.source, pixel.x < source.nx, pixel.y < source.ny {
            out.pixel = (pixel.x, pixel.y)
            let i = pixel.y * source.nx + pixel.x
            if let scan = source.scanImage { out.values.append((id: "haadf", unit: "intensity", value: scan.indices.contains(i) ? Double(scan[i]) : .nan)) }
            for tile in session.shownTiles {
                out.values.append((id: tile.symbol, unit: tile.mode.unit, value: tile.values.indices.contains(i) ? tile.values[i] : .nan))
            }
        }
        if let energy = energyCursor, let channel = SpectrumCursor.channel(at: energy, in: session.plot) {
            out.energy = energy
            out.counts = session.plot.data[channel]
            out.names = EDXPeakNames.names(at: energy, picked: session.picks.map(\.symbol), beam: session.beamEnergy)
        }
        return out
    }

    /// The maps figure as Maps as PNG… draws it (the person's colours, contrast, gamma and display filter, the regions and scale bar by the
    /// export's switches), made now on the main actor: the agent door answers at once.
    @MainActor package func mapsPNGNow(of session: EDXSession, maps: [String]? = nil, mix: Bool = true) -> Data? {
        mapsContentNow(of: session, maps: maps, mix: mix).flatMap { EDXMapsFigure.png($0) }
    }

    /// The maps figure's content with the pictures the tiles draw, made now, for an app that lays the figure into one of its own: a content
    /// without them is drawn from each pixel's own numbers, which at low counts is another picture than the room's (EMSuiteUI#357).
    /// `maps`: only these element maps, in this order (nil: every shown map); `mix`: whether the colour mix is drawn first. nil when the
    /// room shows no map.
    @MainActor public func mapsContentNow(of session: EDXSession, maps: [String]? = nil, mix: Bool = true) -> EDXFigureContent? {
        let mixIDs = Set(EDXMapsComposition.selection(appearance.mix, scan: session.source?.scanImage, tiles: session.shownTiles))
        let mixTiles = mix ? session.shownTiles.filter { mixIDs.contains($0.symbol) } : []
        guard var content = session.figureContent(scaleBar: exportScaleBar, regions: exportRegions, mix: mixTiles, linesFocused: linesFocused) else {
            return nil
        }
        if let maps { content.keepTiles(maps) }
        guard !content.tiles.isEmpty || !content.mix.isEmpty else { return nil }
        var pictures: [String: EDXFigurePicture] = [:]
        // Only the pictures this figure draws: they are made on the main actor.
        let drawn = Set(content.tiles.map(\.symbol) + (content.mix.isEmpty ? [] : [EDXFigureContent.mixKey]))
        for job in Self.figurePictureJobs(of: session, appearance: appearance, filter: mapFilter) where drawn.contains(job.key) && pictures[job.key] == nil {
            pictures[job.key] = job.picture()
        }
        content.rasters = pictures.mapValues(\.rgba)
        content.colourBars = pictures.compactMapValues(\.colourBar)
        content.pictureNotes = Self.drawings(of: content.tiles).compactMapValues { $0.note(mapFilter) }
        return content
    }
}
