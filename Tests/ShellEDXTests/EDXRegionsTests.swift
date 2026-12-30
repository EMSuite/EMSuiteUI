//
//  EDXRegionsTests.swift
//  The EDX room's part 2: ellipse and polygon regions, pinned regions and their CSV, the zeta and cross-section maps with their mass
//  thickness, the spectrum as `.msa`, and the maps figure. On EDXSessionTests' planted two-pixel Al-Mg-Si image.
//
//  WHAT IS PINNED (D12, D17): the room has no arithmetic of its own. A shape's spectrum is the kit's `SpectrumRegionShape` mask summed
//  (equal to the rectangle's where the shapes cover the same pixels); a map pixel is the kit's `EDXQuantification.quantify` on that
//  pixel's net counts to the bit; the pins CSV reads back; the MSA file is FormatoKit's writer and reads back through its reader.
//

import XCTest
import SwiftUI
import FormatoCore
import SpectroCore
import SpectroEDX
import FormatoMSA
@testable import ShellEDXModel
@testable import ShellSpectroscopy

nonisolated final class EDXRegionsTests: XCTestCase {

    @MainActor private func openRoom() async -> EDXSession {
        let session = EDXSession(host: .test)
        await session.bind(EDXSessionTests.source()).value
        await session.settled()
        return session
    }

    private static let left = EDXSessionTests.spectra().left.map { UInt64($0) }
    private static let both = zip(EDXSessionTests.spectra().left, EDXSessionTests.spectra().right).map { UInt64($0) + UInt64($1) }

    // MARK: Several regions

    /// The results header, the export stem and the CSVs name the kept region by its own name, so two regions' exports do not overwrite each other
    /// (seen 2026-11-05 on the owner's 1339 file: "Results · Region" and "…_Region quantification.csv" for Region 1 and Region 2 alike). (A shape selected but not kept
    /// stays "Region": testShapesCoveringTheSamePixelsSumTheSameSpectrum.) Red under: `region.name` (always "Region" for a shape) in the header and the export names.
    @MainActor func testTheHeaderAndTheExportsNameTheKeptRegion() async throws {
        let session = await openRoom()
        session.drawRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        session.drawRectangle(PixelRect(x0: 1, y0: 0, x1: 2, y1: 1))
        await session.settled()
        XCTAssertEqual(session.regionName, "Region 2")
        XCTAssertTrue(session.exportStem.hasSuffix("Region_2") || session.exportStem.hasSuffix("Region 2"), session.exportStem)
        let two = session.exportStem
        session.selectPin(session.pins[0].id)
        await session.settled()
        XCTAssertEqual(session.regionName, "Region 1")
        XCTAssertNotEqual(session.exportStem, two, "the two regions' exports share a name")
        XCTAssertTrue(try XCTUnwrap(session.spectrumCSV).contains("region: Region 1"))
        session.renamePin(session.pins[0].id, to: "Precipitate")
        XCTAssertEqual(session.regionName, "Precipitate")
    }

    /// A Stop before the selected region's sum lands leaves the last region's spectrum on the plot: it must not be exported under the new
    /// region's name (EMSuiteUI#373). Selected again, the region is summed and exports its own counts. Red under: exports that ask only for a spectrum.
    @MainActor func testAStoppedSumExportsNoSpectrumUnderTheNewRegionsName() async throws {
        let session = await openRoom()
        let left = PixelRect(x0: 0, y0: 0, x1: 1, y1: 1)
        XCTAssertTrue(session.hasSpectrumOfRegion)
        session.selectRectangle(left)
        XCTAssertNil(session.spectrumCSV, "the region is selected, its spectrum is not summed yet")
        session.stop()
        XCTAssertFalse(session.hasSpectrumOfRegion)
        XCTAssertEqual(session.spectrumCounts, Self.both, "the whole map's spectrum is still the one on the plot")
        XCTAssertNil(session.spectrumCSV)
        XCTAssertNil(try session.spectrumMSA())
        session.selectRectangle(left)
        await session.settled()
        XCTAssertTrue(session.hasSpectrumOfRegion)
        XCTAssertEqual(session.spectrumCounts, Self.left)
        XCTAssertTrue(try XCTUnwrap(session.spectrumCSV).contains("region: Region"))
        XCTAssertNotNil(try session.spectrumMSA())
    }

    /// After the same Stop the results are still the whole map's: they must say so, and the kept region's own numbers stay in the table, not under them.
    /// Red under: the results named after the selected region, and that region taken for theirs.
    @MainActor func testAStoppedSumLeavesTheResultsUnderTheirOwnRegionsName() async throws {
        let session = await openRoom()
        for symbol in ["Mg", "Al", "Si"] where !session.picks.contains(where: { $0.symbol == symbol }) { session.toggle(symbol) }
        await session.settled()
        session.drawRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        session.stop()
        await session.settled()
        XCTAssertEqual(session.regionName, "Region 1")
        XCTAssertFalse(session.isPlotOfRegion)
        XCTAssertFalse(session.windowRows.isEmpty)
        XCTAssertEqual(session.resultsName, "Whole map")
        XCTAssertNil(session.resultsPin)
        XCTAssertTrue(EDXRoomFormat.capsuleDetail(session).contains("Whole map · 2 px"), EDXRoomFormat.capsuleDetail(session))
        let rows = EDXRegionRows(session.pinRows, resultsOf: session.resultsPin?.id, hasFit: false)
        XCTAssertNil(rows.only)
        XCTAssertEqual(rows.listed.map(\.counts), [Self.left.reduce(0, +)])
        session.selectPin(session.pins[0].id)
        await session.settled()
        XCTAssertEqual(session.resultsName, "Region 1")
        XCTAssertEqual(session.resultsPin?.id, session.pins[0].id)
    }

    /// The plot's curve has the colour of the region its counts are of. Red under: the selected region taken for it before its sum lands; the
    /// region kept for it while a shape is dragged.
    @MainActor func testThePlotSaysWhichRegionItIsOf() async throws {
        let session = await openRoom()
        XCTAssertNil(session.plotPin, "the whole map is no kept region")
        session.drawRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        XCTAssertNil(session.plotPin, "the plot is still the whole map's")
        await session.settled()
        let region = try XCTUnwrap(session.plotPin)
        XCTAssertEqual(region.id, session.pins[0].id)
        XCTAssertEqual(session.pinSpectra[region.id], session.plot.data)
        await session.previewRegion(.wholeMap)?.value
        XCTAssertNil(session.plotPin, "the plot follows the shape under the pointer")
        await session.previewRegion(nil)?.value
        XCTAssertEqual(session.plotPin?.id, region.id)
    }

    /// A changed region's sum among the regions' lands after the plot's: until then its own curve lay beside its fit. Red under: every
    /// layer drawn from the regions' sums.
    @MainActor func testThePlotsOwnRegionHasThePlotsCounts() async throws {
        let session = await openRoom()
        session.drawRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        session.drawRectangle(PixelRect(x0: 1, y0: 0, x1: 2, y1: 1))
        await session.settled()
        var plot = session.plot
        plot.data = plot.data.map { $0 + 1 }
        let layers = EDXRegionBridge.layers(session, pixel: nil, plot: plot)
        XCTAssertEqual(layers.map(\.name), ["Region 1", "Region 2"])
        XCTAssertEqual(layers[1].counts, plot.data)
        XCTAssertEqual(layers[0].counts, session.pinSpectra[session.pins[0].id])
    }

    /// The fit of the region before stays until the new region's lands: its table carries the name of its own region (`set_eds` answers in between),
    /// and a Stop leaves no "Quantified" behind. Red under: a table named after the selected region; a status that asks only whether Quantify ran.
    @MainActor func testTheTableCarriesTheNameOfItsOwnRegion() async throws {
        let session = await openRoom()
        for symbol in ["Mg", "Al", "Si"] where !session.picks.contains(where: { $0.symbol == symbol }) { session.toggle(symbol) }
        await session.quantify()?.value
        await session.settled()
        let whole = try XCTUnwrap(session.resultsCSV, session.fitFailure ?? "no fit")
        XCTAssertTrue(whole.contains("region: Whole map"), whole)
        XCTAssertTrue(EDXRoomFormat.capsuleDetail(session).contains("Quantified"))
        session.drawRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        if let early = session.resultsCSV { XCTAssertEqual(early, whole, "the same numbers under the same name") }
        session.stop()
        XCTAssertNil(session.resultsCSV)
        XCTAssertFalse(EDXRoomFormat.capsuleDetail(session).contains("Quantified"), EDXRoomFormat.capsuleDetail(session))
        session.selectPin(session.pins[0].id)
        await session.settled()
        XCTAssertTrue(try XCTUnwrap(session.resultsCSV).contains("region: Region 1"))
    }

    /// A region renamed or given another colour while its sums run keeps both in the table. Red under: rows that land with the pins they were asked with.
    @MainActor func testARenamedRegionKeepsItsNewNameWhenItsSumsLand() async {
        let session = await openRoom()
        session.drawRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        let id = session.pins[0].id, blue = EDXPinColor(red: 0, green: 0, blue: 1)
        session.renamePin(id, to: "Matrix")
        session.setPinColor(id, blue)
        await session.settled()
        XCTAssertEqual(session.pinRows.map(\.pin.name), ["Matrix"])
        XCTAssertEqual(session.pinRows.map(\.pin.color), [blue])
        session.renamePin(id, to: "Precipitate")
        session.setPinColor(id, EDXPinColor(red: 1, green: 0, blue: 0))
        XCTAssertEqual(session.pinRows.map(\.pin), session.pins)
    }

    /// Every shape drawn is kept as the next numbered region: two drawn shapes are two regions, each with its own pooled spectrum (the kit's sum of its pixels,
    /// exact), a table row with its pixel count and counts, and hiding one drops its layer but keeps its row. A shape drawn twice is one region; a deleted
    /// region's number is not reused. Red under: a second drawing replacing the first; the layer of a hidden region kept; numbers recycled.
    @MainActor func testDrawnShapesAreKeptAsRegionsEachWithItsOwnSpectrum() async throws {
        let session = await openRoom()
        let leftPixel = PixelRect(x0: 0, y0: 0, x1: 1, y1: 1), rightPixel = PixelRect(x0: 1, y0: 0, x1: 2, y1: 1)
        session.drawRectangle(leftPixel)
        session.drawRectangle(rightPixel)
        session.drawRectangle(rightPixel)
        await session.settled()
        XCTAssertEqual(session.pins.map(\.name), ["Region 1", "Region 2"])
        XCTAssertEqual(session.pins.map(\.number), [1, 2])
        XCTAssertEqual(session.selectedPin?.name, "Region 2", "the last drawn is the one selected")
        let (a, b) = (session.pins[0], session.pins[1])
        XCTAssertEqual(session.pinSpectra[a.id], Self.left.map { Double($0) })
        XCTAssertEqual(session.pinSpectra[b.id], EDXSessionTests.spectra().right.map { Double($0) })
        XCTAssertEqual(session.pinRows.map(\.pixels), [1, 1])
        XCTAssertEqual(session.pinRows[0].counts, Self.left.reduce(0, +))

        session.setPinVisible(b.id, false)
        await session.settled()
        XCTAssertNotNil(session.pinSpectra[a.id]); XCTAssertNil(session.pinSpectra[b.id], "a hidden region has no layer")
        XCTAssertEqual(session.pinRows.count, 2, "but keeps its row in the table")

        session.removePin(a.id)
        session.drawRectangle(leftPixel)
        await session.settled()
        XCTAssertEqual(session.pins.map(\.number), [2, 3], "a deleted region's number is not handed on")
        XCTAssertEqual(session.pins.last?.name, "Region 3")
    }

    /// A region edited on the map (moved) takes its new pixels: its layer and, when it is the selected one, the spectrum follow; an edit onto another region's
    /// pixels or off the scan changes nothing. Red under: the pin edited but the selected region left on the old pixels.
    @MainActor func testAnEditedRegionTakesItsNewPixels() async throws {
        let session = await openRoom()
        let leftPixel = PixelRect(x0: 0, y0: 0, x1: 1, y1: 1), rightPixel = PixelRect(x0: 1, y0: 0, x1: 2, y1: 1)
        session.drawRectangle(leftPixel)
        await session.settled()
        let id = session.pins[0].id
        session.setPinRegion(id, .rectangle(rightPixel))
        await session.settled()
        XCTAssertEqual(session.pins[0].region, .rectangle(rightPixel))
        XCTAssertEqual(session.spectrumCounts, EDXSessionTests.spectra().right.map { UInt64($0) }, "the selected region's spectrum follows")
        XCTAssertEqual(session.pinSpectra[id], EDXSessionTests.spectra().right.map { Double($0) })
        session.drawRectangle(leftPixel)
        session.setPinRegion(id, .rectangle(leftPixel))   // another region's pixels
        session.setPinRegion(id, .rectangle(PixelRect(x0: 5, y0: 5, x1: 6, y1: 6)))   // off the scan
        XCTAssertEqual(session.pins[0].region, .rectangle(rightPixel))
        let line = try XCTUnwrap(session.drawLine(from: PixelPoint(x: 0, y: 0.5), to: PixelPoint(x: 2, y: 0.5)))
        session.setLineEnds(line.id, from: PixelPoint(x: 0.5, y: 0.5), to: PixelPoint(x: 1.7, y: 0.5))
        XCTAssertEqual(session.lines[0].from.x, 0.5); XCTAssertEqual(session.lines[0].to.x, 1.7)
        session.setLineEnds(line.id, from: PixelPoint(x: 0.5, y: 0.5), to: PixelPoint(x: 0.9, y: 0.5))
        XCTAssertEqual(session.lines[0].to.x, 1.7, "a line shorter than a pixel is refused")
    }

    /// A pixel's spectrum is that pixel's counts, and a pixel off the grid has none.
    @MainActor func testThePointersPixelSpectrumIsThePixelsCounts() async throws {
        let session = await openRoom()
        XCTAssertEqual(session.pixelSpectrum(x: 0, y: 0), Self.left.map { Double($0) })
        XCTAssertEqual(session.pixelSpectrum(x: 1, y: 0), EDXSessionTests.spectra().right.map { Double($0) })
        XCTAssertNil(session.pixelSpectrum(x: 2, y: 0)); XCTAssertNil(session.pixelSpectrum(x: 0, y: -1))
        // The static the room's hover calls off the main actor sums the same (EMSuiteUI#125).
        let source = try XCTUnwrap(session.source)
        XCTAssertEqual(EDXSession.pixelSpectrum(of: source, x: 1, y: 0), session.pixelSpectrum(x: 1, y: 0))
        XCTAssertNil(EDXSession.pixelSpectrum(of: source, x: 2, y: 0))
    }

    // MARK: Lines

    /// The profile along a line on a ramp map (value = column) reads the ramp: ImagoKit's sampler at pixel centres, the scan grid's convention (pixel i covers
    /// [i, i+1)). Red under: the half-pixel shift dropped (the samples run 0.5...9.5).
    func testAProfileAlongALineReadsTheMapAtPixelCentres() {
        let w = 10, h = 3
        let values = (0..<(w * h)).map { Double($0 % w) }
        let line = EDXLine(name: "Line 1", number: 1, from: PixelPoint(x: 0.5, y: 1.5), to: PixelPoint(x: 9.5, y: 1.5))
        let p = EDXLineProfiles.profile(values: values, width: w, height: h, along: line)
        XCTAssertEqual(p.samples.count, 10)
        for (i, v) in p.samples.enumerated() { XCTAssertEqual(v, Double(i), accuracy: 1e-6) }
        XCTAssertEqual(p.positions.last ?? 0, 9, accuracy: 1e-9)
        let short = EDXLine(name: "x", number: 1, from: PixelPoint(x: 1, y: 1), to: PixelPoint(x: 1.4, y: 1))
        XCTAssertTrue(EDXLineProfiles.profile(values: values, width: w, height: h, along: short).samples.isEmpty)
    }

    /// Lines are numbered apart from regions, clamped to the scan and dropped when shorter than a pixel; the profile needs maps and a selected line.
    @MainActor func testLinesAreKeptClampedAndNumbered() async {
        let session = await openRoom()
        XCTAssertNil(session.drawLine(from: PixelPoint(x: 0, y: 0), to: PixelPoint(x: 0.3, y: 0)), "shorter than a pixel")
        let line = session.drawLine(from: PixelPoint(x: -3, y: 0.5), to: PixelPoint(x: 9, y: 0.5))
        XCTAssertEqual(line?.name, "Line 1")
        XCTAssertEqual(line?.from.x, 0); XCTAssertEqual(line?.to.x, 2, "clamped to the 2-pixel scan")
        XCTAssertEqual(session.selectedLineID, line?.id)
        session.removeLine(line!.id)
        XCTAssertEqual(session.drawLine(from: PixelPoint(x: 0, y: 0.5), to: PixelPoint(x: 2, y: 0.5))?.name, "Line 2")
        XCTAssertTrue(session.pins.isEmpty, "a line is not a region")
    }

    // MARK: Calibrated profiles

    /// A line profile is in the file's pixel unit when it states a pixel size, in scan pixels when it does not. Red under: the spacing left in pixels (an uncalibrated
    /// axis labelled nm).
    @MainActor func testAProfileIsInTheFilesPixelUnitWhenItHasOne() async throws {
        let plain = EDXSession(host: .test)
        await plain.bind(EDXSessionTests.source()).value; await plain.settled()
        XCTAssertNil(plain.scanPixel, "no pixel size in the planted file")
        let calibrated = EDXSession(host: .test)
        await calibrated.bind(EDXSessionTests.source(pixelSizeNM: 0.5)).value; await calibrated.settled()
        XCTAssertEqual(calibrated.scanPixel?.size, 0.5); XCTAssertEqual(calibrated.scanPixel?.unit, "nm")
        calibrated.drawLine(from: PixelPoint(x: 0, y: 0.5), to: PixelPoint(x: 2, y: 0.5))
        plain.drawLine(from: PixelPoint(x: 0, y: 0.5), to: PixelPoint(x: 2, y: 0.5))
        let withSize = EDXRegionBridge.series(calibrated), without = EDXRegionBridge.series(plain)
        XCTAssertFalse(withSize.isEmpty)
        XCTAssertEqual(try XCTUnwrap(withSize.first).spacing, 0.5 * (try XCTUnwrap(without.first).spacing), accuracy: 1e-12)
    }

    // MARK: Shapes

    /// A polygon, an ellipse and a rectangle that cover the same pixels sum the same spectrum, exactly; shapes covering both pixels
    /// give the whole map. Red under: the polygon or ellipse mask ignored (whole map summed); a vertex order that changes the sum.
    @MainActor func testShapesCoveringTheSamePixelsSumTheSameSpectrum() async {
        let session = await openRoom()
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        await session.settled()
        let rectangle = session.spectrumCounts
        XCTAssertEqual(rectangle, Self.left)

        session.selectPolygon([PixelPoint(x: 0, y: 0), PixelPoint(x: 1, y: 0), PixelPoint(x: 1, y: 1), PixelPoint(x: 0, y: 1)])
        await session.settled()
        XCTAssertEqual(session.spectrumCounts, rectangle, "a polygon over the left pixel")
        XCTAssertEqual(session.regionPixels, 1)
        XCTAssertEqual(session.regionName, "Region")

        session.selectPolygon([PixelPoint(x: 0, y: 1), PixelPoint(x: 1, y: 1), PixelPoint(x: 1, y: 0), PixelPoint(x: 0, y: 0)])
        XCTAssertEqual(session.region.cacheKey.hasPrefix("poly:"), true)
        await session.settled()
        XCTAssertEqual(session.spectrumCounts, rectangle, "the other winding")

        session.selectEllipse(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        await session.settled()
        XCTAssertEqual(session.spectrumCounts, rectangle, "an ellipse in the left pixel")

        session.selectPolygon([PixelPoint(x: 0, y: 0), PixelPoint(x: 2, y: 0), PixelPoint(x: 2, y: 1), PixelPoint(x: 0, y: 1)])
        await session.settled()
        XCTAssertEqual(session.spectrumCounts, Self.both, "a polygon over both pixels is the whole map")
        XCTAssertEqual(session.regionPixels, 2)
        session.selectEllipse(PixelRect(x0: 0, y0: 0, x1: 2, y1: 1))
        await session.settled()
        XCTAssertEqual(session.spectrumCounts, Self.both, "an ellipse whose centres lie inside")
    }

    /// A polygon of two vertices, one off the grid and a zero-area rectangle change nothing. Red under: an empty region selected.
    @MainActor func testAShapeThatHoldsNoPixelChangesNothing() async {
        let session = await openRoom()
        session.selectPolygon([PixelPoint(x: 0, y: 0), PixelPoint(x: 1, y: 1)])
        session.selectPolygon([PixelPoint(x: 5, y: 5), PixelPoint(x: 6, y: 5), PixelPoint(x: 6, y: 6)])
        session.selectEllipse(PixelRect(x0: 1, y0: 0, x1: 1, y1: 1))
        XCTAssertEqual(session.region, .wholeMap)
    }

    // MARK: The keyboard route

    /// Return on a focused map draws the chosen tool's shape in the middle half of the scan (a pixel at least); the arrow tool draws nothing.
    /// Red under: no keyboard shape; a box off the middle; a shape with no pixel on a tiny scan.
    func testReturnDrawsTheToolsShapeInTheMiddleOfTheScan() {
        XCTAssertNil(EDXRegionBridge.keyboardShape(.pointer, nx: 10, ny: 6))
        XCTAssertEqual(EDXRegionBridge.keyboardShape(.rectangle, nx: 10, ny: 6), .rectangle(x0: 2, y0: 1, x1: 7, y1: 4))
        XCTAssertEqual(EDXRegionBridge.keyboardShape(.ellipse, nx: 10, ny: 6), .ellipse(x0: 2, y0: 1, x1: 7, y1: 4))
        XCTAssertEqual(EDXRegionBridge.keyboardShape(.polygon, nx: 10, ny: 6),
                       .polygon([RegionPoint(x: 2, y: 1), RegionPoint(x: 7, y: 1), RegionPoint(x: 7, y: 4), RegionPoint(x: 2, y: 4)]))
        XCTAssertEqual(EDXRegionBridge.keyboardShape(.line, nx: 10, ny: 6), .line(RegionPoint(x: 2, y: 3.5), RegionPoint(x: 7, y: 3.5)), "along the middle row of pixel centres")
        XCTAssertEqual(EDXRegionBridge.keyboardShape(.rectangle, nx: 2, ny: 1), .rectangle(x0: 0, y0: 0, x1: 1, y1: 1), "a pixel at least")
        XCTAssertNil(EDXRegionBridge.keyboardShape(.rectangle, nx: 0, ny: 0))
    }

    /// The arrows move a pixel, with shift ten; other keys move nothing.
    func testTheArrowKeysStepAPixelAndShiftTen() {
        XCTAssertEqual(EDXRegionBridge.arrowStep(.leftArrow, shift: false)?.dx, -1)
        XCTAssertEqual(EDXRegionBridge.arrowStep(.rightArrow, shift: true)?.dx, 10)
        XCTAssertEqual(EDXRegionBridge.arrowStep(.upArrow, shift: false)?.dy, -1)
        XCTAssertEqual(EDXRegionBridge.arrowStep(.downArrow, shift: true)?.dy, 10)
        XCTAssertNil(EDXRegionBridge.arrowStep(.return, shift: false))
    }

    /// The keyboard draws a region as the mouse does (kept, numbered, selected) and the arrows move the selected one, kept on the scan; with the arrow
    /// tool Return is left alone, and with nothing selected so are the arrows. A line drawn by keyboard is the selection the arrows move.
    /// Red under: Return ignored; the drawn region not selected; a nudge off the scan; the line not focused.
    @MainActor func testTheKeyboardDrawsAndMovesARegion() async throws {
        let session = await openRoom()
        let state = EDXRoomState()
        XCTAssertFalse(EDXRegionBridge.drawByKeyboard(in: session, state: state), "the arrow tool draws nothing")
        XCTAssertFalse(EDXRegionBridge.nudgeSelected(dx: 1, dy: 0, in: session, state: state), "nothing selected")
        state.tool = .rectangle
        XCTAssertTrue(EDXRegionBridge.drawByKeyboard(in: session, state: state))
        await session.settled()
        XCTAssertEqual(session.pins.map(\.name), ["Region 1"])
        XCTAssertEqual(session.selectedPin?.region, .rectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1)))
        XCTAssertTrue(EDXRegionBridge.nudgeSelected(dx: 1, dy: 0, in: session, state: state))
        await session.settled()
        XCTAssertEqual(session.selectedPin?.region, .rectangle(PixelRect(x0: 1, y0: 0, x1: 2, y1: 1)))
        XCTAssertEqual(session.spectrumCounts, EDXSessionTests.spectra().right.map { UInt64($0) }, "the moved region is summed")
        XCTAssertFalse(EDXRegionBridge.nudgeSelected(dx: 10, dy: 0, in: session, state: state), "kept on the scan")
        XCTAssertEqual(session.pins.count, 1)
        let pin = try XCTUnwrap(session.selectedPin)
        session.setPinVisible(pin.id, false)
        XCTAssertFalse(EDXRegionBridge.nudgeSelected(dx: -1, dy: 0, in: session, state: state), "a hidden region is not moved unseen")
        session.setPinVisible(pin.id, true)

        state.tool = .line
        XCTAssertTrue(EDXRegionBridge.drawByKeyboard(in: session, state: state))
        XCTAssertTrue(state.linesFocused)
        let line = try XCTUnwrap(session.lines.first)
        XCTAssertEqual(line.from.x, 0)
        XCTAssertEqual(line.to.x, 1)
        XCTAssertEqual(line.from.y, 0.5)
    }

    /// Delete with a line selected removes that line and never a region: with a region and a line drawn, the first Delete takes the
    /// line, the focus leaves the lines for the whole map, and a second Delete removes nothing. With two lines, Delete takes them
    /// one by one and still leaves the region.
    /// Red under: the second Delete falls through to the selected region and removes it (no undo).
    @MainActor func testDeleteWithTheLinesInFocusNeverRemovesARegion() async throws {
        let session = await openRoom()
        let state = EDXRoomState()
        state.tool = .rectangle
        XCTAssertTrue(EDXRegionBridge.drawByKeyboard(in: session, state: state))
        await session.settled()
        state.tool = .line
        XCTAssertTrue(EDXRegionBridge.drawByKeyboard(in: session, state: state))
        XCTAssertTrue(state.linesFocused)
        XCTAssertEqual(session.pins.count, 1)
        XCTAssertEqual(session.lines.count, 1)

        EDXRegionBridge.deleteSelected(in: session, state: state)
        await session.settled()
        XCTAssertTrue(session.lines.isEmpty, "the line goes")
        XCTAssertFalse(state.linesFocused, "no line is left to hold the focus")
        XCTAssertNil(session.selectedPin, "the selection is the whole map")
        EDXRegionBridge.deleteSelected(in: session, state: state)
        await session.settled()
        XCTAssertEqual(session.pins.map(\.name), ["Region 1"], "a second Delete removes nothing")

        XCTAssertTrue(EDXRegionBridge.drawByKeyboard(in: session, state: state))
        XCTAssertTrue(EDXRegionBridge.drawByKeyboard(in: session, state: state))
        XCTAssertEqual(session.lines.count, 2)
        EDXRegionBridge.deleteSelected(in: session, state: state)
        XCTAssertEqual(session.lines.count, 1)
        XCTAssertTrue(state.linesFocused, "the other line takes the selection")
        EDXRegionBridge.deleteSelected(in: session, state: state)
        XCTAssertTrue(session.lines.isEmpty)
        XCTAssertFalse(state.linesFocused)
        EDXRegionBridge.deleteSelected(in: session, state: state)
        await session.settled()
        XCTAssertEqual(session.pins.count, 1, "the region is still there")
    }

    func testTheRegionSentencesNameTheShape() {
        XCTAssertEqual(EDXRoomFormat.region(.ellipse(PixelRect(x0: 1, y0: 2, x1: 5, y1: 6)), pixels: 12), "Ellipse · x 1–4, y 2–5 · 12 px")
        XCTAssertEqual(EDXRoomFormat.region(.polygon([PixelPoint(x: 0, y: 0), PixelPoint(x: 3, y: 0), PixelPoint(x: 0, y: 3)]), pixels: 4), "Polygon · 3 vertices · 4 px")
    }

    /// The outline of a region in a picture of 100 × 50 points over a 10 × 5 grid: a rectangle, an ellipse and a polygon sit where their
    /// pixels sit; the whole map has none. Red under: x and y scales swapped.
    func testTheOutlineSitsOnThePixels() throws {
        let size = CGSize(width: 100, height: 50)
        XCTAssertNil(EDXMapOutline.outline(of: .wholeMap, in: size, nx: 10, ny: 5))
        let rect = try XCTUnwrap(EDXMapOutline.outline(of: .rectangle(PixelRect(x0: 2, y0: 1, x1: 6, y1: 4)), in: size, nx: 10, ny: 5)).boundingRect
        XCTAssertEqual(rect, CGRect(x: 20, y: 10, width: 40, height: 30))
        let ellipse = try XCTUnwrap(EDXMapOutline.outline(of: .ellipse(PixelRect(x0: 2, y0: 1, x1: 6, y1: 4)), in: size, nx: 10, ny: 5)).boundingRect
        XCTAssertEqual(ellipse.minX, 20, accuracy: 1e-9); XCTAssertEqual(ellipse.width, 40, accuracy: 1e-9)
        let poly = try XCTUnwrap(EDXMapOutline.outline(of: .polygon([PixelPoint(x: 1, y: 1), PixelPoint(x: 4.5, y: 1), PixelPoint(x: 1, y: 3)]), in: size, nx: 10, ny: 5)).boundingRect
        XCTAssertEqual(poly, CGRect(x: 10, y: 10, width: 35, height: 20))
    }

    // MARK: Pins

    /// A pin keeps a region under a name; selecting it sums it; a region is pinned once; rename and remove work; a new image clears
    /// the pins. Red under: the pin not selecting its region; a duplicate pin; pins kept across files.
    @MainActor func testPinsKeepSelectAndRename() async throws {
        let session = await openRoom()
        XCTAssertNil(session.selectedPin)
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        let first = try XCTUnwrap(session.pinRegion())
        XCTAssertEqual(first.name, "Region 1")
        XCTAssertEqual(session.selectedPin?.id, first.id)
        XCTAssertEqual(session.pinRegion()?.id, first.id, "a region already pinned is not pinned twice")
        XCTAssertEqual(session.pins.count, 1)
        session.selectEllipse(PixelRect(x0: 1, y0: 0, x1: 2, y1: 1))
        XCTAssertNil(session.selectedPin)
        let second = try XCTUnwrap(session.pinRegion(named: "  Matrix  "))
        XCTAssertEqual(second.name, "Matrix")
        session.selectPin(first.id)
        await session.settled()
        XCTAssertEqual(session.spectrumCounts, Self.left, "selecting a pin sums its region")
        XCTAssertEqual(session.selectedPin?.id, first.id)
        session.renamePin(first.id, to: "Precipitate")
        session.renamePin(first.id, to: "   ")
        XCTAssertEqual(session.pins.first?.name, "Precipitate", "an empty name is refused")
        session.removePin(second.id)
        XCTAssertEqual(session.pins.map(\.name), ["Precipitate"])
        await session.bind(EDXSessionTests.source()).value
        XCTAssertTrue(session.pins.isEmpty, "a new image starts with no pins")
    }

    /// The pins CSV: counts and nets are the kit's, the composition is empty until the factors are complete and then sums to 100, and
    /// the file reads back to the same pins (names with commas and quotes, every shape). Red under: a lossy geometry; an unquoted name.
    @MainActor func testPinsCSVRoundTrips() async throws {
        let session = await openRoom()
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        session.pinRegion(named: "Left, \"hot\"")
        session.selectEllipse(PixelRect(x0: 0, y0: 0, x1: 2, y1: 1))
        session.pinRegion(named: "Both")
        session.selectPolygon([PixelPoint(x: 0.25, y: 0), PixelPoint(x: 2, y: 0), PixelPoint(x: 2, y: 1)])
        session.pinRegion(named: "Tri")
        session.selectWholeMap()
        session.pinRegion()
        let maybeCSV = await session.pinsCSV()
        let csv = try XCTUnwrap(maybeCSV)
        let lines = csv.split(separator: "\n").map(String.init)
        let header = try XCTUnwrap(lines.first { !$0.hasPrefix("#") })
        XCTAssertTrue(header.hasPrefix("name,shape,geometry,pixels,counts,net_"), header)
        XCTAssertTrue(lines.contains { $0.hasPrefix("\"Left, \"\"hot\"\"\",rectangle,0 0 1 1,1,\(Self.left.reduce(0, +)),") }, csv)
        XCTAssertTrue(lines.contains { $0.hasPrefix("Both,ellipse,0 0 2 1,2,\(Self.both.reduce(0, +)),") }, csv)
        let nets = lines.filter { !$0.hasPrefix("#") && !$0.hasPrefix("name,") }
        XCTAssertEqual(nets.count, 4)
        XCTAssertTrue(nets.allSatisfy { $0.hasSuffix(",,,") || $0.split(separator: ",", omittingEmptySubsequences: false).suffix(2).allSatisfy(\.isEmpty) },
                      "no composition before the factors are complete")

        let back = try XCTUnwrap(EDXPins.parse(csv))
        XCTAssertEqual(back.map(\.name), session.pins.map(\.name))
        XCTAssertEqual(back.map(\.region), session.pins.map(\.region))

        var draft = EDXTypedKDraft(elements: session.quantifiedSymbols, current: session.method)
        for i in draft.rows.indices { draft.rows[i].k = 1 + 0.1 * Double(i) }
        draft.source = "test"
        session.commitTypedK(draft, date: "2026-10-21")
        let maybeTyped = await session.pinsCSV()
        let typed = try XCTUnwrap(maybeTyped)
        let both = try XCTUnwrap(typed.split(separator: "\n").first { $0.hasPrefix("Both,") })
        let cells = both.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        let n = session.quantifiedSymbols.count
        XCTAssertEqual(cells.count, 5 + 3 * n)
        let wt = cells[(5 + n)..<(5 + 2 * n)].compactMap(Double.init)
        XCTAssertEqual(wt.count, n)
        XCTAssertEqual(wt.reduce(0, +), 100, accuracy: 1e-3 * 100, "wt% of a pin sums to 100 (printed to six digits)")
        XCTAssertNil(EDXPins.parse("a,b\n1,2\n"), "not a pins file")
    }

    // MARK: Zeta and cross section

    @MainActor private func setZeta(_ session: EDXSession, method: EDXMapMethod) {
        var draft = EDXFactorsDraft(method: method, elements: session.quantifiedSymbols, current: session.dose)
        for i in draft.rows.indices { draft.rows[i].value = method == .zeta ? 1000 * (1 + 0.1 * Double(i)) : 200 * (1 + 0.1 * Double(i)) }
        draft.beamCurrentNA = 0.5; draft.liveTimeSeconds = 0.01; draft.probeAreaNm2 = 1.5
        draft.source = "test factors"
        session.commitFactors(draft, date: "2026-10-21")
    }

    /// The zeta method's maps are the kit's per pixel, to the bit, with the mass thickness as its own tile; the footer names the
    /// factors, the dose and the badge. Red under: the dose not passed; the mass-thickness tile missing.
    @MainActor func testZetaMapsAreTheKitsPerPixelWithMassThickness() async throws {
        let session = await openRoom()
        session.setMapMethod(.zeta)
        session.setMapMode(.massThickness)
        guard case .blocked(let why) = session.mapsState else { return XCTFail("\(session.mapsState)") }
        XCTAssertTrue(why.hasPrefix("Type a zeta factor for "), why)
        setZeta(session, method: .zeta)
        await session.settled()
        XCTAssertEqual(session.mapsState, .done)
        let maps = try XCTUnwrap(session.quantMaps)
        let mass = try XCTUnwrap(maps.massThickness)
        let setup = EDXQuantificationSetup(elements: maps.elements, method: .zeta(zetaFactors: maps.elements.indices.map { 1000 * (1 + 0.1 * Double($0)) }),
                                           beamCurrentNA: 0.5, liveTimeSeconds: 0.01)
        let net = try maps.elements.map { s in try XCTUnwrap(session.tiles.first { $0.symbol == s }).values }
        for p in 0..<2 {
            let direct = try EDXQuantification.quantify(intensities: net.map { $0[p] }, setup: setup)
            XCTAssertEqual(mass[p], try XCTUnwrap(direct.massThickness), "ρt at pixel \(p)")
            for e in maps.elements.indices { XCTAssertEqual(maps.weightPercent[e][p], direct.weightPercent[e]) }
        }
        let tile = try XCTUnwrap(session.shownTiles.first)
        XCTAssertEqual(session.shownTiles.count, 1)
        XCTAssertEqual(tile.mode, .massThickness)
        XCTAssertEqual(tile.values, mass)
        let footer = try XCTUnwrap(tile.footer)
        XCTAssertTrue(footer.contains("zeta factors: test factors") && footer.contains("0.5 nA, 0.01 s"), footer)
        XCTAssertFalse(footer.localizedCaseInsensitiveContains("validat"), footer)
        session.setMapMode(.weight)
        XCTAssertEqual(session.shownTiles.map(\.symbol), maps.elements)
        XCTAssertTrue(try XCTUnwrap(session.shownTiles.first?.footer).contains("zeta factors"))
    }

    /// Cross section needs the probe area as well, and gives its mass thickness; Cliff-Lorimer gives none and says so.
    /// Red under: the probe area left out of the setup; a mass-thickness tile for Cliff-Lorimer.
    @MainActor func testCrossSectionNeedsTheProbeAreaAndCliffLorimerHasNoMassThickness() async throws {
        let session = await openRoom()
        var typed = EDXTypedKDraft(elements: session.quantifiedSymbols, current: session.method)
        for i in typed.rows.indices { typed.rows[i].k = 1 + 0.1 * Double(i) }
        typed.source = "test"
        session.commitTypedK(typed, date: "2026-10-21")
        session.setMapMode(.massThickness)
        guard case .blocked(let none) = session.mapsState else { return XCTFail("\(session.mapsState)") }
        XCTAssertEqual(none, EDXQuantMaps.Refusal.noMassThickness.errorDescription)
        session.setMapMethod(.crossSection)
        setZeta(session, method: .crossSection)
        await session.settled()
        XCTAssertEqual(session.mapsState, .done)
        let maps = try XCTUnwrap(session.quantMaps)
        XCTAssertNotNil(maps.atoms)
        XCTAssertEqual(session.shownTiles.first?.mode, .massThickness)
        var draft = EDXFactorsDraft(method: .crossSection, elements: session.quantifiedSymbols, current: session.dose)
        draft.probeAreaNm2 = nil
        XCTAssertEqual(draft.incompleteReason, "Type the probe area.")
        session.setMapMethod(.cliffLorimer)
        guard case .blocked = session.mapsState else { return XCTFail("\(session.mapsState)") }
    }

    func testTheDoseSetupNamesWhatIsMissing() throws {
        var dose = EDXDoseInputs()
        let m = QuantificationMethod()
        XCTAssertThrowsError(try EDXQuantMaps.setup(method: m, mapMethod: .zeta, dose: dose, symbols: ["Al", "Si"])) {
            XCTAssertEqual($0 as? EDXQuantMaps.Refusal, .missingFactor(.zeta, ["Al", "Si"]))
        }
        dose.zeta = ["Al": 1, "Si": 2]
        XCTAssertThrowsError(try EDXQuantMaps.setup(method: m, mapMethod: .zeta, dose: dose, symbols: ["Al", "Si"])) { XCTAssertEqual($0 as? EDXQuantMaps.Refusal, .noSource) }
        dose.source = "x"
        XCTAssertThrowsError(try EDXQuantMaps.setup(method: m, mapMethod: .zeta, dose: dose, symbols: ["Al", "Si"])) { XCTAssertEqual($0 as? EDXQuantMaps.Refusal, .missingDose("beam current")) }
        dose.beamCurrentNA = 1
        XCTAssertThrowsError(try EDXQuantMaps.setup(method: m, mapMethod: .zeta, dose: dose, symbols: ["Al", "Si"])) { XCTAssertEqual($0 as? EDXQuantMaps.Refusal, .missingDose("live time")) }
        dose.liveTimeSeconds = 0.5
        let setup = try EDXQuantMaps.setup(method: m, mapMethod: .zeta, dose: dose, symbols: ["Al", "Si"])
        XCTAssertEqual(setup.method, .zeta(zetaFactors: [1, 2]))
        XCTAssertEqual(setup.beamCurrentNA, 1); XCTAssertEqual(setup.liveTimeSeconds, 0.5)
        dose.sectionsBarn = ["Al": 3, "Si": 4]
        XCTAssertThrowsError(try EDXQuantMaps.setup(method: m, mapMethod: .crossSection, dose: dose, symbols: ["Al", "Si"])) { XCTAssertEqual($0 as? EDXQuantMaps.Refusal, .missingDose("probe area")) }
        dose.probeAreaNm2 = 2
        XCTAssertEqual(try EDXQuantMaps.setup(method: m, mapMethod: .crossSection, dose: dose, symbols: ["Al", "Si"]).method, .crossSection(sectionsBarn: [3, 4], probeAreaNm2: 2))
    }

    // MARK: Files

    /// The spectrum as `.msa` is FormatoKit's writer: it reads back through FormatoKit's reader to the same counts and the same axis.
    /// Red under: counts rounded or reordered; the axis written in eV.
    @MainActor func testTheMSAFileReadsBackToTheSpectrum() async throws {
        let session = await openRoom()
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        await session.settled()
        let data = try XCTUnwrap(try session.spectrumMSA())
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.hasPrefix("#FORMAT      : EMSA/MAS Spectral Data File\r\n"), String(text.prefix(60)))
        XCTAssertTrue(text.contains("#SIGNALTYPE  : EDS"), String(text.prefix(900)))
        XCTAssertTrue(text.contains("#BEAMKV"), "the beam energy is written: " + String(text.prefix(900)))
        let back = try MSAReader.parse(bytes: data, fileName: "x.msa")
        let axis = try XCTUnwrap(session.source).energyAxis
        XCTAssertEqual(back.signal.axes[0].size, Self.left.count)
        XCTAssertEqual(back.signal.axes[0].scale, axis.scale, accuracy: 1e-9)
        XCTAssertEqual(back.signal.axes[0].offset, axis.offset, accuracy: 1e-9)
        XCTAssertEqual(back.signal.data.doubles(), Self.left.map { Double($0) })
    }

    /// The scale bar comes from the file's pixel size through ImagoKit; none without one. The figure renders a PNG.
    /// Red under: a bar with no pixel size; a figure that is not a PNG.
    @MainActor func testTheFigureRendersAPNGWithItsScaleBar() async throws {
        XCTAssertNil(EDXExports.scaleBar(pixelSize: nil, unit: "nm", nx: 100, ny: 100))
        XCTAssertNil(EDXExports.scaleBar(pixelSize: 0.5, unit: nil, nx: 100, ny: 100))
        let bar = try XCTUnwrap(EDXExports.scaleBar(pixelSize: 0.5, unit: "nm", nx: 100, ny: 100))
        XCTAssertTrue(bar.fraction > 0 && bar.fraction < 1, "\(bar)")
        XCTAssertTrue(bar.label.hasSuffix("nm"), bar.label)

        let session = await openRoom()
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        await session.settled()
        let content = try XCTUnwrap(session.figureContent())
        XCTAssertEqual(content.tiles.count, session.tiles.count)
        let png = try XCTUnwrap(EDXMapsFigure.png(content))
        XCTAssertEqual(Array(png.prefix(8)), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        XCTAssertGreaterThan(png.count, 500)
        // With and without the scale bar: two different pictures. Red under: the toggles not reaching the figure.
        let bare = try XCTUnwrap(session.figureContent(scaleBar: false, regions: false))
        XCTAssertFalse(bare.showsScaleBar); XCTAssertFalse(bare.showsRegion)
        XCTAssertNotEqual(try XCTUnwrap(EDXMapsFigure.png(bare)), png)
    }
}
