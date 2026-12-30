//
//  EDXMapsTests.swift
//  The EDX room's composition maps (wt%, at%), typed k-factors and Stop: `EDXQuantMaps` and `EDXTypedKDraft` (ShellEDXModel) and the
//  maps pass of `EDXSession` (ShellEDXModel), on EDXSessionTests' planted two-pixel Al-Mg-Si image.
//
//  WHAT IS PINNED (D12, D17): the room has no arithmetic of its own, so a map pixel equals the kit's `EDXQuantification.quantify`
//  on that pixel's net counts to the bit; the composition sums to 100; the same room's pooled fit with the same typed k lands within
//  a written bound of the map (two estimators of the same areas: the fit's and the window's). The kit's own gates (SpectroKit
//  docs/parity.md) are the reference for the kit's numbers; these tests are the room's wiring.
//

import XCTest
import SpectroCore
import SpectroEDX
@testable import ShellEDXModel
@testable import ShellSpectroscopy

nonisolated final class EDXMapsTests: XCTestCase {

    /// Arbitrary positive Cliff-Lorimer k-factors (Si as the unit): the test is of wiring, the values are not a reference.
    static let k: [String: Double] = ["Al": 1.12, "Mg": 1.31, "Si": 1.0]
    static let source = "test k-factors (EDXMapsTests)"

    @MainActor private func openRoom() async -> EDXSession {
        let session = EDXSession(host: .test)
        await session.bind(EDXSessionTests.source()).value
        await session.settled()
        return session
    }

    @MainActor private func type(_ session: EDXSession, source: String = EDXMapsTests.source) {
        var draft = EDXTypedKDraft(elements: session.quantifiedSymbols, current: session.method)
        for i in draft.rows.indices { draft.rows[i].k = Self.k[draft.rows[i].element] ?? 1.0 }
        draft.source = source
        session.commitTypedK(draft, date: "2026-10-21")
    }

    /// The net-count maps of the quantified elements, the way the room hands them to the kit.
    @MainActor private func nets(_ session: EDXSession, _ symbols: [String]) throws -> [[Double]] {
        try symbols.map { s in try XCTUnwrap(session.tiles.first { $0.symbol == s }, s).values }
    }

    // MARK: The maps are the kit's

    /// With typed k, wt% and at% maps are the kit's per-pixel Cliff-Lorimer on the net-count maps, to the bit; the tiles carry the
    /// kit's values, the k source; at% is the conversion of the same wt% pixel. Red under: arithmetic of the room's
    /// own; the wrong element order; the badge missing from a footer.
    @MainActor func testTypedKMapsAreTheKitsPerPixelQuantification() async throws {
        let session = await openRoom()
        type(session)
        session.setMapMode(.weight)
        await session.settled()
        XCTAssertEqual(session.mapsState, .done)
        let maps = try XCTUnwrap(session.quantMaps)
        XCTAssertTrue(Set(maps.elements).isSuperset(of: ["Al", "Mg", "Si"]))
        XCTAssertEqual(maps.validation, "none")

        let net = try nets(session, maps.elements)
        let setup = EDXQuantificationSetup(elements: maps.elements, method: .cliffLorimer(kFactors: maps.elements.map { Self.k[$0] ?? 1.0 }, thicknessNm: nil))
        for p in 0..<2 {
            let direct = try EDXQuantification.quantify(intensities: net.map { $0[p] }, setup: setup)
            for e in maps.elements.indices {
                XCTAssertEqual(maps.weightPercent[e][p], direct.weightPercent[e], "\(maps.elements[e]) wt% at pixel \(p)")
                XCTAssertEqual(maps.atomicPercent[e][p], direct.atomicPercent[e], "\(maps.elements[e]) at% at pixel \(p)")
            }
            XCTAssertEqual(maps.weightPercent.reduce(0) { $0 + $1[p] }, 100, accuracy: 1e-9, "wt% sums to 100")
            XCTAssertEqual(maps.atomicPercent.reduce(0) { $0 + $1[p] }, 100, accuracy: 1e-9, "at% sums to 100")
        }

        XCTAssertEqual(session.shownTiles.map(\.symbol), maps.elements)
        for (i, tile) in session.shownTiles.enumerated() {
            XCTAssertEqual(tile.mode, .weight)
            XCTAssertEqual(tile.values, maps.weightPercent[i])
            let footer = try XCTUnwrap(tile.footer)
            XCTAssertFalse(footer.localizedCaseInsensitiveContains("validat"), "no validation label on a tile: \(footer)")
            XCTAssertTrue(footer.contains("typed k: \(Self.source)"), footer)
            XCTAssertTrue(footer.contains("absorption not applied: no thickness was typed"), footer)
        }
        session.setMapMode(.atomic)
        XCTAssertEqual(session.mapsState, .done, "at% is the same pass: no second run")
        XCTAssertEqual(session.shownTiles.map(\.values), maps.atomicPercent)
        session.setMapMode(.net)
        XCTAssertEqual(session.shownTiles, session.tiles)
        XCTAssertTrue(session.shownTiles.allSatisfy { $0.mode == .net && $0.footer == nil })
    }

    /// An intensities-only spectrum image (an SEM map of a bulk sample) draws no composition map: wt%, at% and mass thickness are refused
    /// with the reason, net counts stay, and clearing the mark brings the maps back. Red before: the table dropped the at% while the
    /// maps still drew thin-film wt% and at% on an SEM map (review 2026-11-26).
    @MainActor func testAnIntensitiesOnlyImageDrawsNoCompositionMaps() async throws {
        let session = await openRoom()
        type(session)
        let reason = "SEM map: line intensities only, as exSpy gives them"
        session.setMapMode(.weight)
        await session.settled()
        XCTAssertEqual(session.mapsState, .done)
        session.setIntensitiesOnly(reason)
        await session.settled()
        XCTAssertEqual(session.mapsState, .blocked(EDXSession.mapsRefusal(reason)))
        XCTAssertNil(session.quantMaps)
        for mode in [EDXMapMode.atomic, .massThickness] {
            session.setMapMode(mode)
            await session.settled()
            XCTAssertEqual(session.mapsState, .blocked(EDXSession.mapsRefusal(reason)), "\(mode)")
        }
        session.setMapMode(.net)
        XCTAssertEqual(session.shownTiles, session.tiles, "net counts are intensities: still drawn")
        session.setIntensitiesOnly(nil)
        session.setMapMode(.weight)
        await session.settled()
        XCTAssertEqual(session.mapsState, .done)
    }

    /// One quantified spectrum and a small map against the previous path: the room's pooled fit of the left pixel with the same typed
    /// k, and the left pixel of the map. The two estimate the same line areas (the fit's, the window's), so they agree within the bound
    /// below, which is the fit's own bias on this spectrum (SpectroKit gates: areas within 3 % of planted) carried through the
    /// composition. Red under: the map using another k order than the fit; the fit ignoring the typed k.
    @MainActor func testMapAgreesWithThePooledFitOnTheSameTypedK() async throws {
        let session = await openRoom()
        type(session)
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 2, y1: 1))
        session.setMapMode(.weight)
        await session.settled()
        let maps = try XCTUnwrap(session.quantMaps)
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        await session.settled()
        await session.quantify()?.value
        await session.settled()
        let fit = try XCTUnwrap(session.fit, session.fitFailure ?? "no fit")
        XCTAssertEqual(fit.method.kFactorSource, .typed)
        XCTAssertEqual(fit.method.kSource, Self.source)
        let left = try XCTUnwrap(session.quantMaps)
        for row in fit.rows {
            guard let wt = row.weightPercent, let e = left.elements.firstIndex(of: row.element) else { continue }
            let delta = abs(wt - left.weightPercent[e][0])
            XCTContext.runActivity(named: "\(row.element): fit \(wt) wt%, map \(left.weightPercent[e][0]) wt%, delta \(delta)") { _ in }
            XCTAssertEqual(left.weightPercent[e][0], wt, accuracy: 0.5, "\(row.element) wt%")
        }
        _ = maps
    }

    // MARK: What the maps need

    /// The computed k comes from the fit: before Quantify the strip says so and the net tiles stay; once the fit has run the maps are
    /// the kit's per-pixel Cliff-Lorimer with the fit's own k, to the bit; switching to typed k follows. Red under: a guessed k;
    /// the maps not following the fit.
    @MainActor func testComputedKComesFromTheFit() async throws {
        let session = await openRoom()
        session.setMapMode(.atomic)
        guard case .blocked(let why) = session.mapsState else { return XCTFail("\(session.mapsState)") }
        XCTAssertTrue(why.contains("press Quantify"), why)
        XCTAssertEqual(session.shownTiles, session.tiles, "net tiles stay while the maps cannot be made")
        XCTAssertNil(session.quantMaps)

        await session.quantify()?.value
        await session.settled()
        XCTAssertEqual(session.mapsState, .done, "\(session.mapsState)")
        let fit = try XCTUnwrap(session.fit, session.fitFailure ?? "no fit")
        let fitK = try XCTUnwrap(fit.kFactors)
        let maps = try XCTUnwrap(session.quantMaps)
        let net = try nets(session, maps.elements)
        let setup = EDXQuantificationSetup(elements: maps.elements, method: .cliffLorimer(kFactors: maps.elements.map { s in fitK.first { $0.element == s }!.k }, thicknessNm: nil))
        for p in 0..<2 {
            let direct = try EDXQuantification.quantify(intensities: net.map { $0[p] }, setup: setup)
            for e in maps.elements.indices {
                XCTAssertEqual(maps.weightPercent[e][p], direct.weightPercent[e], "\(maps.elements[e]) wt% at pixel \(p)")
                XCTAssertEqual(maps.atomicPercent[e][p], direct.atomicPercent[e])
            }
        }
        let footer = try XCTUnwrap(session.shownTiles.first?.footer)
        // As a paper names them. Red under: other words in SpectroKit, which `sourceForFigure` reads; its sentence would come back with file names.
        XCTAssertTrue(footer.contains("computed k: cross sections of Bote and Salvat (2008), fluorescence yields of Krause (1979), generic silicon "
                                      + "drift detector (10 nm Al, 450 µm Si) with FFAST absorption coefficients, relative to "), footer)
        for word in [".csv", "getDefault", "omega", "epsilon"] { XCTAssertFalse(footer.contains(word), "\(word) in \(footer)") }
        XCTAssertFalse(footer.localizedCaseInsensitiveContains("validat"), footer)

        type(session)
        await session.settled()
        XCTAssertTrue(try XCTUnwrap(session.shownTiles.first?.footer).contains("typed k: \(Self.source)"))
        session.setKFactorSource(.computed)
        await session.settled()
        XCTAssertTrue(try XCTUnwrap(session.shownTiles.first?.footer).contains("computed k: "), "back to the fit's k")
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        await session.settled()
        XCTAssertEqual(session.mapsState, .done)
        XCTAssertFalse(try XCTUnwrap(session.shownTiles.first?.footer).contains("left out"), "a region never masks the maps")
    }

    /// With the file's geometry and a typed thickness the maps apply the kit's absorption (one take-off angle) and the footer says so;
    /// a mass thickness appears; without the geometry, or the thickness, it says why. Red under: absorption claimed but not passed
    /// to the kit; a Cliff-Lorimer mass-thickness tile with no correction.
    @MainActor func testAbsorptionIsAppliedToTheMapsWhenTheFileAndThicknessAllowIt() async throws {
        let session = EDXSession(host: .test)
        await session.bind(EDXSessionTests.source(geometry: true)).value
        await session.settled()
        type(session)
        session.setMapMode(.weight)
        await session.settled()
        XCTAssertTrue(try XCTUnwrap(session.shownTiles.first?.footer).contains("absorption not applied: no thickness was typed"))
        session.changeMethod { $0.thickness = .init(nanometres: 80, sigmaNanometres: 8) }
        await session.settled()
        let footer = try XCTUnwrap(session.shownTiles.first?.footer)
        XCTAssertTrue(footer.contains("absorption applied (take-off "), footer)
        let maps = try XCTUnwrap(session.quantMaps)
        let angle = try EDXQuantification.takeOffDegrees(metadata: try XCTUnwrap(session.source).metadata)
        let net = try nets(session, maps.elements)
        let energies = try maps.elements.map { try XCTUnwrap(XRayLines.line("\($0)_Ka")?.energy) }
        let setup = EDXQuantificationSetup(elements: maps.elements, method: .cliffLorimer(kFactors: maps.elements.map { Self.k[$0] ?? 1.0 }, thicknessNm: 80),
                                           absorption: EDXAbsorptionSetting(takeOffDegrees: angle, lineEnergiesKeV: energies))
        let direct = try EDXQuantification.quantify(intensities: net.map { $0[0] }, setup: setup)
        for e in maps.elements.indices { XCTAssertEqual(maps.weightPercent[e][0], direct.weightPercent[e], "\(maps.elements[e])") }
        XCTAssertNotNil(maps.massThickness, "Cliff-Lorimer with absorption gives a mass thickness")
        session.setMapMode(.massThickness)
        XCTAssertEqual(session.shownTiles.first?.mode, .massThickness)

        let plain = await openRoom()
        type(plain)
        plain.changeMethod { $0.thickness = .init(nanometres: 80, sigmaNanometres: 8) }
        plain.setMapMode(.weight)
        await plain.settled()
        let why = try XCTUnwrap(plain.shownTiles.first?.footer)
        XCTAssertTrue(why.contains("absorption not applied: "), why)
        XCTAssertFalse(why.contains("no thickness"), "the thickness is typed; the geometry is what is missing: \(why)")
    }

    /// A missing k names its element; a missing source is its own sentence; one quantified element is not a composition.
    /// Red under: a default k filled in; a source-less set accepted.
    func testTheSetupNamesWhatIsMissing() throws {
        var m = QuantificationMethod()
        m.kFactorSource = .typed
        m.typedK = [.init(element: "Al", k: 1.1)]
        XCTAssertThrowsError(try EDXQuantMaps.setup(method: m, symbols: ["Al", "Si"])) {
            XCTAssertEqual($0 as? EDXQuantMaps.Refusal, .missingK(["Si"]))
            XCTAssertEqual(($0 as? LocalizedError)?.errorDescription, "Type a k-factor for Si under Quantification.")
        }
        m.typedK.append(.init(element: "Si", k: 1.0))
        XCTAssertThrowsError(try EDXQuantMaps.setup(method: m, symbols: ["Al", "Si"])) { XCTAssertEqual($0 as? EDXQuantMaps.Refusal, .noSource) }
        m.kSource = "Williams and Carter, table 35.1"; m.kDate = "2026-10-21"
        XCTAssertThrowsError(try EDXQuantMaps.setup(method: m, symbols: ["Al"])) { XCTAssertEqual($0 as? EDXQuantMaps.Refusal, .tooFewElements(1)) }
        let setup = try EDXQuantMaps.setup(method: m, symbols: ["Al", "Si"])
        XCTAssertEqual(setup.elements, ["Al", "Si"])
        XCTAssertEqual(setup.method, .cliffLorimer(kFactors: [1.1, 1.0], thicknessNm: nil))
        XCTAssertNil(setup.absorption)
        m.kFactorSource = .computed
        XCTAssertThrowsError(try EDXQuantMaps.setup(method: m, symbols: ["Al", "Si"])) { XCTAssertEqual($0 as? EDXQuantMaps.Refusal, .needsFit) }
    }

    // MARK: Region, failures

    /// The maps cover the whole scan whatever the region: the region defines the results table and the fit, never the maps.
    /// Red under: the region passed to the composition pass as the mask (the pixel outside is 0 and the footer counts it).
    @MainActor func testTheMapsCoverTheWholeScanWhateverTheRegion() async throws {
        let session = await openRoom()
        type(session)
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        session.setMapMode(.weight)
        await session.settled()
        let maps = try XCTUnwrap(session.quantMaps)
        for e in maps.elements.indices {
            XCTAssertGreaterThan(maps.weightPercent[e][1], 0, "outside the region, still composed")
        }
        XCTAssertFalse(try XCTUnwrap(session.shownTiles.first?.footer).contains("left out"))
    }

    /// A pixel the kit cannot quantify comes back NaN with its reason, counted in the words, and the others are unaffected.
    /// Red under: the failure drawn as zero; the count or reason dropped.
    func testAFailedPixelIsNaNWithItsReasonInTheWords() throws {
        var m = QuantificationMethod()
        m.kFactorSource = .typed
        m.typedK = [.init(element: "Al", k: 1.0), .init(element: "Si", k: 1.0)]
        m.kSource = "unit"; m.kDate = "2026-10-21"
        let setup = try EDXQuantMaps.setup(method: m, symbols: ["Al", "Si"])
        let maps = try EDXQuantMaps.run(maps: [[10, -5, 30], [10, 5, 10]], nx: 3, ny: 1, setup: setup, region: .wholeMap)
        XCTAssertTrue(maps.weightPercent[0][1].isNaN)
        XCTAssertNotNil(maps.failures[1])
        XCTAssertEqual(maps.weightPercent[0][0] + maps.weightPercent[1][0], 100, accuracy: 1e-9)
        let why = "fewer than two elements counted, or a net count below 0"
        XCTAssertEqual(EDXQuantMaps.gaps(maps, masked: 0), ["1 of 3 pixels has no composition of its own: " + why])
        XCTAssertEqual(EDXQuantMaps.words(factorText: "typed k: unit", absorptionText: "absorption not applied to maps"),
                       ["no \u{03C3} for a single pixel", "typed k: unit", "absorption not applied to maps"])
        // The kit's sentence for a pixel with one element alone, or none. Red under: other words for it in SpectroKit, which this reads.
        let few = try EDXQuantMaps.run(maps: [[10, 0, 30], [0, 0, 10]], nx: 3, ny: 1, setup: setup, region: .wholeMap)
        XCTAssertEqual(EDXQuantMaps.gaps(few, masked: 0), ["2 of 3 pixels have no composition of their own: " + why], "\(few.failures)")
        var other = maps
        other.failures[1] = "The iteration did not converge."
        XCTAssertEqual(EDXQuantMaps.gaps(other, masked: 0), ["1 of 3 pixels failed: The iteration did not converge"])
    }

    /// A NaN composition pixel is hatched, not black like a zero; a finite pixel is unchanged by the width.
    /// Red under: NaN drawn as zero (indistinguishable from a masked pixel).
    func testANaNPixelIsHatched() {
        let values: [Double] = [.nan, .nan, .nan, .nan, .nan, .nan, .nan, 10]
        let px = EDXMapRaster.rgba(values: values, hue: 0, width: 8)
        XCTAssertEqual(Array(px[0..<4]), [120, 120, 120, 255])
        XCTAssertEqual(Array(px[12..<16]), [40, 40, 40, 255], "stripes alternate every three pixels")
        XCTAssertEqual(px[28], 255, "the finite maximum is still full red")
        XCTAssertEqual(Array(EDXMapRaster.rgba(values: values, hue: 0)[0..<4]), [0, 0, 0, 255], "without a width: black as before")
    }

    // MARK: Typed k draft

    /// The sheet's draft commits only when every element has a positive k, no σ is negative and the source is named.
    /// Red under: Done enabled with a missing k or an empty source.
    func testTheDraftIsCompleteOnlyWithEveryKAndASource() {
        var d = EDXTypedKDraft(elements: ["Al", "Si"], current: QuantificationMethod())
        XCTAssertEqual(d.incompleteReason, "Type a positive k for Al, Si.")
        d.rows[0].k = 1.1
        XCTAssertEqual(d.incompleteReason, "Type a positive k for Si.")
        d.rows[1].k = 0
        XCTAssertEqual(d.incompleteReason, "Type a positive k for Si.", "zero is not a k")
        d.rows[1].k = 1.0
        XCTAssertEqual(d.incompleteReason, "Name where the k-factors come from.")
        d.source = "  \n"
        XCTAssertFalse(d.isComplete)
        d.source = "Williams and Carter"
        d.rows[1].sigmaPercent = -3
        XCTAssertEqual(d.incompleteReason, "σ of Si must not be negative.")
        d.rows[1].sigmaPercent = 10
        XCTAssertTrue(d.isComplete)
        XCTAssertEqual(d.entries, [.init(element: "Al", k: 1.1, relativeSigma: nil), .init(element: "Si", k: 1.0, relativeSigma: 0.1)])
    }

    /// Reopening the sheet shows what was typed; committing writes the method and the date; an incomplete draft writes nothing.
    @MainActor func testCommitWritesTheMethodAndReopeningShowsIt() async {
        let session = await openRoom()
        var bad = EDXTypedKDraft(elements: session.quantifiedSymbols, current: session.method)
        session.commitTypedK(bad, date: "2026-10-21")
        XCTAssertEqual(session.method.kFactorSource, .computed, "an incomplete draft writes nothing")
        type(session)
        XCTAssertEqual(session.method.kFactorSource, .typed)
        XCTAssertEqual(session.method.kDate, "2026-10-21")
        XCTAssertEqual(session.method.kSource, Self.source)
        bad = EDXTypedKDraft(elements: session.quantifiedSymbols, current: session.method)
        XCTAssertTrue(bad.isComplete, "the draft starts from the method")
        XCTAssertEqual(bad.rows.first { $0.element == "Al" }?.k, Self.k["Al"])
    }

    // MARK: Stop

    /// Stop ends an open's chain (the first spectrum, then Auto ID) and leaves the room usable. Red under: Auto ID starting after
    /// the stop; the busy flag left on.
    @MainActor func testStopEndsTheChainAfterAnOpen() async {
        let session = EDXSession(host: .test)
        let chain = session.bind(EDXSessionTests.source())
        XCTAssertTrue(session.isBusy, "the first spectrum is being summed")
        session.stop()
        XCTAssertFalse(session.isBusy)
        await chain.value
        await session.settled()
        XCTAssertEqual(session.autoID, .idle, "Auto ID did not start after Stop")
        XCTAssertTrue(session.picks.isEmpty)
        session.selectWholeMap()   // no change: still whole map
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        await session.settled()
        XCTAssertEqual(session.spectrumCounts, EDXSessionTests.spectra().left.map { UInt64($0) }, "the room works after a Stop")
        await session.runAutoID()?.value
        await session.settled()
        XCTAssertTrue(Set(session.picks.map(\.symbol)).isSuperset(of: ["Al", "Mg", "Si"]))
        XCTAssertFalse(session.isBusy)
    }

    /// Stop on a running fit clears it with the reason (a half-made number is not shown), and Quantify runs it again.
    /// Red under: the previous fit left on screen; the fitting flag stuck.
    @MainActor func testStopOnAFitClearsItAndQuantifyRunsItAgain() async throws {
        let session = await openRoom()
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        await session.settled()
        session.quantify()
        XCTAssertTrue(session.isFitting)
        XCTAssertTrue(session.isBusy)
        session.stop()
        XCTAssertFalse(session.isFitting)
        XCTAssertFalse(session.isBusy)
        XCTAssertNil(session.fit)
        XCTAssertEqual(session.fitFailure, "Stopped.")
        await session.settled()
        XCTAssertNil(session.fit, "the stopped pass did not land")
        await session.quantify()?.value
        await session.settled()
        XCTAssertNotNil(session.fit)
        XCTAssertNil(session.fitFailure)
    }

    /// Stop with nothing running changes nothing.
    @MainActor func testStopWithNothingRunningIsANoOp() async {
        let session = await openRoom()
        var events: [String] = []
        session.onEvent = { events.append($0) }
        session.stop()
        XCTAssertTrue(events.isEmpty)
        XCTAssertFalse(session.picks.isEmpty)
    }

    // MARK: The display filter of the quantified maps (EDXMapFilter)

    /// A contrast or gamma tick makes a tile's picture again; the filter and the percentile sort are made once per map version and filter, not
    /// per picture (MacEMUI#158). The kept result equals a fresh one, a new version or filter makes it again, and a net map's window, which needs no
    /// filter, is found once too.
    func testTheFilteredMapIsMadeOncePerVersionAndFilter() {
        var a = [Double](repeating: 0, count: 9); a[4] = 9; a[0] = 3
        let maps = EDXFilteredMaps()
        func tile(_ version: Int, _ filter: EDXMapFilter, stored: MapAdjustment? = nil) -> EDXTileDisplay {
            EDXTileDisplay.make(values: a, width: 3, height: 3, top: 9, filter: filter, stored: stored, memo: (maps: maps, symbol: "Al", version: version))
        }
        let fresh = EDXTileDisplay.make(values: a, width: 3, height: 3, top: 9, filter: .mean3x3, stored: nil)
        let first = tile(1, .mean3x3)
        XCTAssertEqual(first.values, fresh.values)
        XCTAssertEqual(first.fallback, fresh.fallback)
        for gamma in [0.5, 1.5, 2.0] { _ = tile(1, .mean3x3, stored: MapAdjustment(low: 0, high: 1, gamma: gamma)) }
        XCTAssertEqual(maps.computeCount, 1, "three contrast ticks filter nothing again")
        _ = tile(2, .mean3x3)
        _ = tile(2, .gaussian1px)
        XCTAssertEqual(maps.computeCount, 3, "a new version or filter is made again")
        for _ in 1...2 { XCTAssertEqual(tile(2, .off).values, a) }
        XCTAssertEqual(maps.computeCount, 4, "a net map: its window is found once")
    }

    /// A net map opens on its brightest structure (`EDXMapFilter.netRange`): one hot pixel does not set the top, a small particle does, and a map too
    /// small or too empty to tell keeps its whole range. Red under: 0 to the maximum (one pixel of 1000 leaves counts of 3 black); a percentile
    /// alone, or a 3 × 3 median (a precipitate of 2 × 2 pixels and a line one pixel wide drawn like the noise).
    func testANetMapOpensOnItsBrightestStructure() {
        let side = 100
        func top(_ values: [Double]) -> Double? { EDXMapFilter.netRange(of: values, width: side, height: side)?.upperBound }
        var map = (0..<side * side).map { Double($0 * 7 % 5) - 1 }   // -1 to 3: a net map is below 0 where the background is
        XCTAssertEqual(top(map), 3)
        map[50 * side + 50] = 1000
        map[0] = .nan
        XCTAssertEqual(top(map), 3, "one hot pixel")
        for y in 20..<22 { for x in 30..<32 { map[y * side + x] = 40 } }
        XCTAssertEqual(top(map), 40, "a precipitate of 2 × 2 pixels, not the hot one")
        for step in 0..<10 { map[(70 + step) * side + 20 + step] = 60 }
        XCTAssertEqual(top(map), 60, "a slanted line, one pixel wide")
        for y in 0..<side { map[y * side + 99] = 80 }
        XCTAssertEqual(top(map), 80, "a bright edge, one pixel wide but 1 % of the map")
        map[0] = .infinity; map[1] = .infinity
        XCTAssertEqual(top(map), 80, "no number, however many of them")

        let shown = EDXTileDisplay.make(values: map, width: side, height: side, top: 1000, filter: .off, stored: nil)
        XCTAssertEqual(shown.adjustment, MapAdjustment(low: 0, high: 0.08))
        XCTAssertEqual(shown.upper, 1000, "the scale stays the whole one, so the histogram shows what lies beyond the window")
        let chosen = MapAdjustment(low: 0.1, high: 0.9)
        XCTAssertEqual(EDXTileDisplay.make(values: map, width: side, height: side, top: 1000, filter: .off, stored: chosen).adjustment, chosen, "the person's own stays")

        // Reset Range: from the map's own window to the whole range, and from there or from a window set by hand back.
        XCTAssertEqual(EDXTileDisplay.afterReset(shown.fallback, own: shown.fallback), MapAdjustment())
        XCTAssertEqual(EDXTileDisplay.afterReset(MapAdjustment(), own: shown.fallback), shown.fallback)
        XCTAssertEqual(EDXTileDisplay.afterReset(chosen, own: shown.fallback), shown.fallback)
        XCTAssertEqual(EDXTileDisplay.afterReset(MapAdjustment(gamma: 2), own: shown.fallback), MapAdjustment(low: 0, high: 0.08, gamma: 2), "the gamma stays")
        XCTAssertNil(EDXTileDisplay.afterReset(MapAdjustment(gamma: 2), own: MapAdjustment()), "all of it is shown: no link that does nothing")

        XCTAssertEqual(EDXMapFilter.netRange(of: [4, 12], width: 2, height: 1), 0...12, "two pixels: the whole range")
        var empty = [Double](repeating: 0, count: side * side); empty[7] = 3
        XCTAssertNil(top(empty), "nothing but one pixel: the whole range")
        XCTAssertNil(top([Double](repeating: -2, count: side * side)))
        XCTAssertNil(EDXMapFilter.netRange(of: [1, 2, 3], width: 2, height: 2), "a wrong shape")
    }

    /// A single 9 at the centre of a 3 × 3: the 3 × 3 average makes every pixel 1 (the window holds the centre; reflect keeps the edges inside the picture);
    /// off is the identity; a NaN pixel stays NaN and the others average over the finite ones only.
    func testTheKernelOnAKnownArray() {
        var a = [Double](repeating: 0, count: 9); a[4] = 9
        XCTAssertEqual(EDXMapFilter.mean3x3.apply(a, width: 3, height: 3), [Double](repeating: 1, count: 9))
        XCTAssertEqual(EDXMapFilter.off.apply(a, width: 3, height: 3), a)
        let gaussian = EDXMapFilter.gaussian1px.apply(a, width: 3, height: 3)
        XCTAssertEqual(gaussian.reduce(0, +), 9, accuracy: 1e-9, "a symmetric kernel with reflected edges keeps the total")
        XCTAssertLessThan(gaussian[4], 9); XCTAssertGreaterThan(gaussian[0], 0)
        var b = [Double](repeating: 2, count: 9); b[4] = .nan
        let out = EDXMapFilter.mean3x3.apply(b, width: 3, height: 3)
        XCTAssertTrue(out[4].isNaN, "a missing pixel is not invented")
        XCTAssertEqual(out.enumerated().filter { $0.offset != 4 }.map(\.element), [Double](repeating: 2, count: 8), "NaN is skipped, not counted as 0")
        XCTAssertEqual(EDXMapFilter.mean3x3.apply([1, 2], width: 3, height: 3), [1, 2], "a wrong shape is left alone")
    }

    func testTheDisplayRangeIsThe1stTo99thPercentile() throws {
        let values = (0...100).map(Double.init) + [.nan]
        let range = try XCTUnwrap(EDXMapFilter.displayRange(of: values))
        XCTAssertEqual(range.lowerBound, 1, accuracy: 1e-12); XCTAssertEqual(range.upperBound, 99, accuracy: 1e-12)
        XCTAssertNil(EDXMapFilter.displayRange(of: [3, 3, .nan]))
        XCTAssertNil(EDXMapFilter.displayRange(of: []))
    }
}
