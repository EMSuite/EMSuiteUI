//
//  EDXFigureAsShownTests.swift
//  The maps PNG is the picture on screen (EMSuiteUI#125): each map in the person's colour, contrast window and gamma, made by the same code as
//  the room's tiles; the save panel's bytes go when it closes. On EDXSessionTests' planted two-pixel image.
//

import XCTest
import SpectroCore
import SpectroEDX
@testable import ShellEDXModel
@testable import ShellSpectroscopy

nonisolated final class EDXFigureAsShownTests: XCTestCase {

    /// The figure's raster of a map is the room's tile raster under the same appearance, and a contrast window the person set changes it.
    /// Red under: no rasters handed to the figure (it drew every map in its default colouring, whatever the room showed).
    @MainActor func testTheFiguresMapsAreTheRoomsTilesUnderThePersonsAppearance() async throws {
        let session = EDXSession(host: .test)
        await session.bind(EDXSessionTests.source()).value
        await session.settled()
        let tile = try XCTUnwrap(session.shownTiles.first, "precondition: a map to draw")
        let state = EDXRoomState()

        let plain = await EDXRoomState.figurePictures(of: session, appearance: state.appearance, filter: state.mapFilter).mapValues(\.rgba)
        var appearance = state.appearance
        appearance.adjustments[tile.symbol] = MapAdjustment(low: 0.4, high: 0.6, gamma: 0.3)
        let windowed = await EDXRoomState.figurePictures(of: session, appearance: appearance, filter: state.mapFilter).mapValues(\.rgba)

        let room = EDXMapTileHost.spec(for: EDXGridItem(id: tile.symbol, kind: .map(tile)), appearance: appearance, filter: state.mapFilter,
                                       width: tile.width, memo: session.filteredMaps).raster()
        XCTAssertEqual(windowed[tile.symbol], room, "the figure's map is the room's tile")
        XCTAssertNotNil(plain[tile.symbol])
        XCTAssertNotEqual(plain[tile.symbol], windowed[tile.symbol], "the person's window changes the exported map")
        XCTAssertNotNil(windowed[EDXFigureContent.mixKey], "the colour mix as the room draws it")
    }

    /// The colour bar reads the picture beside it: a pixel has the colour that stands at its value, and the ends are the window's, not the largest
    /// value (EMSuiteUI#391). Red under: a bar from 0 to the maximum under a map with a contrast window; a bar without the gamma.
    @MainActor func testTheColourBarReadsThePicture() async throws {
        let values: [Double] = [0, 100, 200, 250, 300, 400], adjustment = MapAdjustment(low: 0.25, high: 0.75, gamma: 0.5)
        let tile = EDXMapTile(symbol: "Al", width: 6, height: 1, values: values, version: 1, line: "Al K\u{03B1}", note: nil)
        var appearance = MapAppearance()
        appearance.adjustments["Al"] = adjustment
        let spec = EDXMapTileHost.spec(for: EDXGridItem(id: "Al", kind: .map(tile)), appearance: appearance, filter: .off, width: 6)
        let bar = try XCTUnwrap(spec.colourBar()), picture = spec.raster()
        XCTAssertEqual(bar.low, "\u{2264} 100", "darker values are drawn like it")
        XCTAssertEqual(bar.high, "\u{2265} 300 " + EDXMapMode.net.unit)
        for (i, value) in values.enumerated() {
            let step = Int((min(max((value - 100) / 200, 0), 1) * Double(bar.width - 1)).rounded())
            for channel in 0..<3 {
                XCTAssertEqual(Double(picture[4 * i + channel]), Double(bar.rgba[4 * step + channel]), accuracy: 3, "value \(value), channel \(channel)")
            }
        }
        XCTAssertNil(EDXFigureColourBar.make(of: [0], upper: 0, adjustment: adjustment, unit: "wt%") { _ in [] }, "a map without a value above 0 has no scale")
        let counts = try XCTUnwrap(EDXFigureColourBar.make(of: [-2, .nan, 8], upper: 8, adjustment: MapAdjustment(), unit: "net counts") { _ in [] })
        XCTAssertEqual(counts.low, "\u{2264} 0", "a net count below 0 is drawn like 0"); XCTAssertEqual(counts.high, "8 net counts")
        let pure = try XCTUnwrap(EDXFigureColourBar.make(of: [0, 100], upper: 100, adjustment: MapAdjustment(high: 0.9997), unit: "wt%") { _ in [] })
        XCTAssertEqual(pure.high, "100 wt%", "nothing is above 100 wt%")
    }

    /// A composition tile and the colour mix are drawn from the counts, the readout and the figure's words tell that from the pixel's own number
    /// (EMSuiteUI#357). Red under: a pixel where aluminium was counted alone drawn black.
    @MainActor func testACompositionIsDrawnFromTheCounts() throws {
        let setup = EDXQuantificationSetup(elements: ["Al", "Cu"], method: .cliffLorimer(kFactors: [1, 1], thicknessNm: nil))
        let drawn = EDXDrawnComposition(netCounts: [[200, 5], [0, 5]], width: 2, height: 1, setup: setup)
        let tile = EDXMapTile(symbol: "Al", width: 2, height: 1, values: [.nan, 50], version: 1, line: "Al K\u{03B1}", mode: .weight,
                              words: ["typed k: unit"], gaps: ["1 of 2 pixels has none"], drawing: EDXTileDrawing(composition: drawn, element: 0, mode: .weight))
        for item in [EDXGridItem(id: "Al", kind: .map(tile)), EDXGridItem(id: EDXGridItem.mixID, kind: .mix([EDXMixMember(id: "Al", tile: tile, scan: nil)]))] {
            let raster = EDXMapTileHost.spec(for: item, appearance: MapAppearance(), filter: .off, width: 2).raster()
            let brightness = [0, 4].map { i in raster[i..<(i + 3)].map(Int.init).reduce(0, +) }
            XCTAssertGreaterThan(brightness[0], brightness[1], "all aluminium is brighter than half: \(item.id)")
        }
        let spec = EDXMapTileHost.spec(for: EDXGridItem(id: "Al", kind: .map(tile)), appearance: MapAppearance(), filter: .off, width: 2)
        XCTAssertEqual(spec.valueText(0, 0), "Al no wt% in this pixel alone")
        XCTAssertEqual(spec.valueText(1, 0)?.hasSuffix("wt%"), true)

        var content = EDXFigureContent(title: "t", subtitle: "", tiles: [tile], region: .wholeMap, nx: 2, ny: 1, bar: nil)
        XCTAssertEqual(content.method, "1 of 2 pixels has none \u{00B7} typed k: unit", "without the room's pictures the figure draws the numbers")
        XCTAssertNil(content.footer(of: tile), "said once")
        XCTAssertEqual(content.colourBar(of: tile)?.high, "50 wt%", "and its scale is theirs")
        content.rasters = ["Al": spec.raster()]
        content.pictureNotes = ["Al": try XCTUnwrap(tile.drawing?.note(.off))]
        XCTAssertEqual(content.method, "Drawn from each pixel's counts, negative counts as 0, 100 % where only one element was counted \u{00B7} typed k: unit",
                       "the gaps of the numbers are not the picture's")
        // The picture reaches 100 %, the numbers only 50: the scale is the picture's.
        var whole = MapAppearance()
        whole.adjustments["Al"] = MapAdjustment()
        let scale = EDXMapTileHost.spec(for: EDXGridItem(id: "Al", kind: .map(tile)), appearance: whole, filter: .off, width: 2).colourBar()
        XCTAssertEqual(scale?.low, "0"); XCTAssertEqual(scale?.high, "100 wt%")
    }

    /// An app that lays the maps into a figure of its own gets the room's pictures with them, and what they were made from (EMSuiteUI#357).
    /// Red under: a content without rasters, which the figure draws from each pixel's own numbers; its notes left out.
    @MainActor func testAContentMadeNowCarriesTheRoomsPictures() async throws {
        let session = EDXSession(host: .test)
        await session.bind(EDXSessionTests.source()).value
        await session.settled()
        var draft = EDXTypedKDraft(elements: session.quantifiedSymbols, current: session.method)
        for i in draft.rows.indices { draft.rows[i].k = 1 }
        draft.source = "test"
        session.commitTypedK(draft, date: "2026-12-28")
        session.setMapMode(.weight)
        await session.settled()
        let tile = try XCTUnwrap(session.shownTiles.first)
        XCTAssertNotNil(tile.drawing, "precondition: a composition drawn from the counts")

        let state = EDXRoomState()
        let content = try XCTUnwrap(state.mapsContentNow(of: session, mix: false))
        XCTAssertEqual(content.tiles.map(\.symbol), session.shownTiles.map(\.symbol))
        XCTAssertTrue(content.mix.isEmpty, "no colour mix where the app draws none")
        XCTAssertEqual(Set(content.rasters.keys), Set(content.tiles.map(\.symbol)), "a picture for every map and none it does not draw")
        let room = EDXMapTileHost.spec(for: EDXGridItem(id: tile.symbol, kind: .map(tile)), appearance: state.appearance, filter: state.mapFilter,
                                       width: tile.width, memo: session.filteredMaps).raster()
        XCTAssertEqual(content.rasters[tile.symbol], room, "the figure's map is the room's tile")
        XCTAssertEqual(content.method?.contains("Drawn from"), true, "its words name the counts")
        // Every map says its scale, and what holds for all of them stands once (EMSuiteUI#391).
        XCTAssertGreaterThan(content.tiles.count, 1, "precondition: maps that share their method")
        XCTAssertEqual(content.method?.contains("typed k: test"), true)
        for tile in content.tiles {
            XCTAssertNil(content.footer(of: tile), "\(tile.symbol) repeats the method")
            let bar = try XCTUnwrap(content.colourBar(of: tile), tile.symbol)
            XCTAssertTrue(bar.high.hasSuffix(" wt%"), bar.high)
            XCTAssertEqual(bar.rgba.count, 4 * bar.width)
        }
        XCTAssertNil(content.colourBars[EDXFigureContent.mixKey], "a mix of colours has no one scale")
        XCTAssertNil(state.mapsContentNow(of: session, maps: [], mix: false), "no map asked for, no figure")
        XCTAssertNotNil(state.mapsContentNow(of: session)?.rasters[EDXFigureContent.mixKey], "with the mix its picture too")
    }

    /// The app's finishing step gets the bytes made, the kind and the session, and what it returns is what is written. Red before:
    /// the bytes were written as made, so the app had no place to put its methods record (Electron-Microscopy-Studio#817).
    @MainActor func testTheAppsFinishingStepShapesTheBytesWritten() async throws {
        let session = EDXSession(host: .test)
        await session.bind(EDXSessionTests.source()).value
        await session.settled()
        let state = EDXRoomState()
        var seen: [EDXExportKind] = []
        state.finishExport = { data, kind, _ in
            seen.append(kind)
            return Data("# finished\n".utf8) + data
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("edx-finish-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        var said = ""
        await state.export(.spectrum, from: session, directory: dir) { said = $0 }
        XCTAssertEqual(seen, [.spectrum])
        let name = try XCTUnwrap(said.split(separator: " ", maxSplits: 1).last.map(String.init), said)
        let written = try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)
        XCTAssertEqual(written, "# finished\n" + (session.spectrumCSV ?? ""))
    }

    /// The bytes made for the save panel go when it closes. Red under: `exportData` kept after the save.
    @MainActor func testTheExportsBytesGoWhenThePanelCloses() async {
        let session = EDXSession(host: .test)
        await session.bind(EDXSessionTests.source()).value
        await session.settled()
        let state = EDXRoomState()
        await state.export(.spectrum, from: session) { _ in }
        XCTAssertEqual(state.exporting, .spectrum)
        XCTAssertFalse(state.exportData.isEmpty, "setup: the spectrum CSV was made for the panel")
        state.exportFinished()
        XCTAssertNil(state.exporting)
        XCTAssertTrue(state.exportData.isEmpty)
    }
}
