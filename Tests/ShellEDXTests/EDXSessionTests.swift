//
//  EDXSessionTests.swift
//  The EDX room's owner, `EDXSession` (ShellEDXModel), and its compute (`EDXCompute`, TEMCore), on a planted spectrum.
//
//  THE TRUTH: `Fixtures/edx-planted-cell.json` is one noise-free Al-Mg-Si spectrum from SpectroKit's planted set
//  (Tests/SpectroEDXTests/Fixtures, cell M.s.N6.rho0p05, rounded to counts) with its planted true line areas: Al 1e6, Mg 5e4,
//  Si 1e4 counts. The room puts it in the left pixel of a 2 x 1 spectrum image, half of it in the right one.
//
//  WHAT IS PINNED, and how (D12): sums, windows and maps are integer counts and are exact; the fit through the room is the
//  kit's own `PooledQuantifier.run` on the same input and must equal it to the bit (the room adds no arithmetic); and the
//  fitted areas are compared with the planted truth within a tolerance written where it is used. The kit's own gates
//  (SpectroKit docs/edx-stage-gates-registration.md) are the reference for the kit's numbers; these tests are the room's wiring.
//

import XCTest
import SpectroCore
import SpectroEDX
@testable import ShellEDXModel

nonisolated final class EDXSessionTests: XCTestCase {

    // MARK: The planted image

    struct Planted: Decodable {
        struct Axis: Decodable { let channels: Int; let offset_keV: Double; let scale_keV: Double; let first_channel: Int }
        let axis: Axis
        let areas: [String: Double]
        let counts: [Int]
    }

    static let planted: Planted = {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/edx-planted-cell.json")
        return try! JSONDecoder().decode(Planted.self, from: Data(contentsOf: url))
    }()

    /// The left pixel holds the planted spectrum, the right one half of it (rounded half to even is not needed: counts / 2 floors).
    static func spectra() -> (left: [UInt32], right: [UInt32]) {
        let p = planted
        var left = [UInt32](repeating: 0, count: p.axis.channels), right = left
        for (j, c) in p.counts.enumerated() { left[p.axis.first_channel + j] = UInt32(c); right[p.axis.first_channel + j] = UInt32(c / 2) }
        return (left, right)
    }

    static func source(beam: Double? = 200, geometry: Bool = false, pixelSizeNM: Double? = nil, origin: SpectrumImageOrigin = .veloxEMD) -> LoadedSpectrumImage {
        let p = planted, (left, right) = spectra()
        var meta = SpectrumImageMetadata(fileName: "planted.emd", filePath: "/data/planted.emd", scanWidth: 2, scanHeight: 1,
                                         channelCount: p.axis.channels, energyOffsetEV: p.axis.offset_keV * 1000,
                                         energyDispersionEV: p.axis.scale_keV * 1000)
        meta.origin = origin
        meta.beamEnergyKeV = beam
        if let pixelSizeNM { meta.scanPixelSize = pixelSizeNM; meta.scanPixelUnit = "nm" }
        if geometry {
            // The detector segments of SpectroKit's planted Velox stream (four equal segments), with a tilt the stream does not state.
            let stream = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/velox-stream-spectrum.emd")
            meta.detectors = try! EDXRoomHost.test.open(stream) { _ in }.metadata.detectors
            meta.alphaTiltDegrees = -16.87; meta.betaTiltDegrees = 0
        }
        return LoadedSpectrumImage(image: DenseSpectrumImage(ny: 1, nx: 2, channels: p.axis.channels, counts: left + right),
                                   metadata: meta, energyAxis: EnergyAxis(offset: p.axis.offset_keV, scale: p.axis.scale_keV, size: p.axis.channels),
                                   scanImage: [10, 20])
    }

    @MainActor private func openRoom(beam: Double? = 200) async -> EDXSession {
        let session = EDXSession(host: .test)
        await session.bind(Self.source(beam: beam)).value
        await session.settled()
        return session
    }

    // MARK: Open

    /// Opening starts on the whole map and sums every pixel; Auto ID runs on open and applies what it proposes. Red under: the
    /// whole map summed over a mask; Auto ID not run on open; its picks not applied.
    @MainActor func testBindingSumsTheWholeMapAndAutoIDPicksTheElements() async {
        let session = await openRoom()
        let (left, right) = Self.spectra()
        XCTAssertEqual(session.region, .wholeMap)
        XCTAssertEqual(session.spectrumCounts, zip(left, right).map { UInt64($0) + UInt64($1) }, "the whole map is every pixel, exactly")
        XCTAssertEqual(session.regionPixels, 2)
        XCTAssertEqual(session.totalCounts, session.spectrumCounts.reduce(0, +))
        guard case .done(let outcome) = session.autoID else { return XCTFail("Auto ID did not finish: \(session.autoID)") }
        XCTAssertEqual(outcome.region, "Whole map")
        let picked = Set(session.picks.map(\.symbol))
        XCTAssertTrue(picked.isSuperset(of: ["Al", "Mg", "Si"]), "the planted elements are found: \(picked)")
        XCTAssertEqual(session.tiles.count, session.picks.filter { $0.role == .quantify }.count, "a map per quantified element")
        XCTAssertNil(session.fit, "nothing is quantified until the verb")
    }

    /// A file without a beam energy cannot run Auto ID; the sentence says what to type, and typing it makes the run possible.
    /// Red under: Auto ID running without a beam.
    @MainActor func testAutoIDNeedsTheBeamEnergy() async {
        let session = EDXSession(host: .test)
        await session.bind(Self.source(beam: nil)).value
        XCTAssertEqual(session.autoID, .failed(EDXCompute.autoIDNeedsBeamNote))
        XCTAssertTrue(session.picks.isEmpty)
        session.changeMethod { $0.beamEnergyKeV = 200 }
        XCTAssertEqual(session.beamEnergy, 200)
        await session.runAutoID()?.value
        await session.settled()
        guard case .done = session.autoID else { return XCTFail("\(session.autoID)") }
        XCTAssertTrue(Set(session.picks.map(\.symbol)).isSuperset(of: ["Al", "Mg", "Si"]))
    }

    /// A typed beam energy is the line windows' as well as the fit's, and it is read when it is typed, not when the file was opened. On a file that
    /// states none, typed 1 keV puts Al K (1.49 keV) above the beam: no Al map, the row says why as the kit's windows at 1 keV do, and a pinned
    /// region's row has no Al count; typed 200 keV brings them back, without the verb. Red under: the windows or the pin rows reading the file's
    /// beam energy only; a typed beam energy waiting for Quantify.
    @MainActor func testTheTypedBeamEnergyIsTheWindowsToo() async throws {
        let session = await openRoom(beam: nil)
        let source = try XCTUnwrap(session.source)
        session.toggle("Al")
        session.drawRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        await session.settled()
        XCTAssertTrue(session.tiles.contains { $0.symbol == "Al" }, "no beam energy: every line is a candidate")

        let atOne = ElementWindows.build(picks: [ElementWindows.Pick(symbol: "Al")], axis: source.energyAxis, beamEnergyKeV: 1)
        let refused = try XCTUnwrap(atOne.first?.failure, "precondition: the kit has no Al window at 1 keV")
        session.changeMethod { $0.beamEnergyKeV = 1 }
        await session.settled()
        XCTAssertFalse(session.tiles.contains { $0.symbol == "Al" }, "Al K is above a 1 keV beam")
        XCTAssertEqual(session.windowRows.first { $0.symbol == "Al" }?.failure, refused)
        XCTAssertEqual(session.pinRows.first?.net, [nil], "the pinned region reads the same windows")

        session.changeMethod { $0.beamEnergyKeV = 200 }
        await session.settled()
        XCTAssertTrue(session.tiles.contains { $0.symbol == "Al" })
        XCTAssertNotNil(session.pinRows.first?.net.first ?? nil)
    }

    // MARK: Region

    /// A rectangle sums only its pixels, exactly; the whole map comes back. Red under: the mask ignored; the cache keyed by
    /// the region's name instead of its pixels.
    @MainActor func testARegionSumsItsPixelsOnly() async {
        let session = await openRoom()
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        await session.settled()
        XCTAssertEqual(session.spectrumCounts, Self.spectra().left.map { UInt64($0) })
        XCTAssertEqual(session.regionPixels, 1)
        XCTAssertEqual(session.regionName, "Region")
        session.selectRectangle(PixelRect(x0: 1, y0: 0, x1: 2, y1: 1))
        await session.settled()
        XCTAssertEqual(session.spectrumCounts, Self.spectra().right.map { UInt64($0) }, "another rectangle is another sum")
        session.selectRectangle(PixelRect(x0: 5, y0: 5, x1: 9, y1: 9))
        XCTAssertEqual(session.region, .rectangle(PixelRect(x0: 1, y0: 0, x1: 2, y1: 1)), "a rectangle off the grid changes nothing")
        session.selectWholeMap()
        await session.settled()
        XCTAssertEqual(session.regionPixels, 2)
        XCTAssertEqual(session.spectrumCounts.reduce(0, +), session.totalCounts)
    }

    // MARK: Elements

    /// A click picks to quantify, a second takes it out and remembers that the person did; Auto ID does not put it back. An
    /// element the line table cannot serve is refused. Fit only keeps the element's lines but gives it no map. Red under: the
    /// dismissed set not consulted; an unavailable element picked; a map for a fit-only element.
    @MainActor func testPicksRolesAndDismissals() async {
        let session = await openRoom()
        XCTAssertTrue(session.picks.contains { $0.symbol == "Al" })
        session.toggle("Al")
        XCTAssertFalse(session.picks.contains { $0.symbol == "Al" })
        XCTAssertTrue(session.dismissed.contains("Al"))
        await session.runAutoID()?.value
        await session.settled()
        XCTAssertFalse(session.picks.contains { $0.symbol == "Al" }, "a person's removal is not undone by Auto ID")
        session.toggle("Al")
        XCTAssertEqual(session.picks.first { $0.symbol == "Al" }?.role, .quantify)
        XCTAssertFalse(session.dismissed.contains("Al"))
        session.setRole(.fitOnly, of: "Al")
        await session.settled()
        XCTAssertEqual(session.picks.first { $0.symbol == "Al" }?.manual, true)
        XCTAssertFalse(session.tiles.contains { $0.symbol == "Al" }, "a fit-only element has no map")
        XCTAssertTrue(session.windowRows.contains { $0.symbol == "Al" }, "but its window is read")
        let before = session.picks
        session.toggle("Be")
        session.toggle("Og")
        XCTAssertEqual(session.picks, before, "no usable line: refused")
        XCTAssertNotNil(EDXElements.unavailableReason(symbol: "Be"))
        XCTAssertNotNil(EDXElements.unavailableReason(symbol: "Og"))
        XCTAssertNil(EDXElements.unavailableReason(symbol: "Al"))
    }

    /// The maps are the kit's, window by window, and the table's counts are the kit's net counts in the region's spectrum. Red
    /// under: a map of the wrong window; counts read from the whole map while a region is selected.
    @MainActor func testMapsAndWindowCountsAreTheKits() async throws {
        let session = await openRoom()
        let source = try XCTUnwrap(session.source)
        XCTAssertFalse(session.tiles.isEmpty)
        XCTAssertFalse(session.windowRows.isEmpty)
        let windows = ElementWindows.build(picks: session.picks.map { ElementWindows.Pick(symbol: $0.symbol) },
                                           axis: source.energyAxis, beamEnergyKeV: source.metadata.beamEnergyKeV)
        let maps = ElementWindows.maps(image: source, windows: windows)
        for tile in session.tiles {
            let i = try XCTUnwrap(windows.firstIndex { $0.element == tile.symbol })
            XCTAssertEqual(tile.values, maps[i], "\(tile.symbol)")
        }
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        await session.settled()
        let counts = ElementWindows.netCounts(spectrum: session.spectrumCounts, windows: windows)
        for row in session.windowRows {
            let i = try XCTUnwrap(windows.firstIndex { $0.element == row.symbol })
            XCTAssertEqual(row.net, counts[i]?.net, "\(row.symbol)")
            XCTAssertEqual(row.sigma, counts[i]?.sigma, "\(row.symbol)")
        }
    }

    // MARK: Quantify

    /// The verb on the left pixel: the room's fit equals the kit's `PooledQuantifier.run` on the same input, to the bit, and the
    /// fitted areas land on the planted truth (tolerance written where it is used). Red under: the room changing the
    /// method before the fit; a different region's spectrum fitted; the k source not filled in.
    /// The planted continuum has an Al K edge, so the test chooses the continuum that has one; the default is checked below.
    @MainActor func testQuantifyEqualsTheKitAndRecoversThePlantedAreas() async throws {
        let session = await openRoom()
        session.changeMethod(background: .empiricalWithAlEdge)
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        await session.settled()
        await session.quantify()?.value
        await session.settled()
        let fit = try XCTUnwrap(session.fit, "fit failure: \(session.fitFailure ?? "none")")
        XCTAssertNil(session.fitFailure)
        XCTAssertTrue(session.quantifyActive)
        XCTAssertNotNil(fit.unlistedCheck, "the unlisted-line check landed on the fit")
        XCTAssertNotEqual(fit.abundanceCaveat, "unlisted-line check running")

        // The kit, called directly with the inputs the room describes.
        let source = try XCTUnwrap(session.source)
        var method = QuantificationMethod()
        method.choose(.empiricalWithAlEdge)
        method.elements = session.picks.map { QuantificationMethod.ElementState(symbol: $0.symbol, role: $0.role == .quantify ? .quantify : .fitOnly, isManual: $0.manual) }
            + session.dismissed.sorted().map { QuantificationMethod.ElementState(symbol: $0, role: .off, isManual: true) }
        let input = PooledQuantificationInput(counts: Self.spectra().left.map { UInt64($0) }, axis: source.energyAxis, method: method,
                                              metadata: source.metadata, regionName: "Region", pixelCount: 1)
        let direct = try PooledQuantifier.run(input, tables: EDXCompute.tables)
        XCTAssertEqual(fit.rows.map(\.element), direct.rows.map(\.element))
        for (a, b) in zip(fit.rows, direct.rows) {
            XCTAssertEqual(a.net, b.net, "\(a.element) net")
            XCTAssertEqual(a.sigma, b.sigma, "\(a.element) sigma")
            XCTAssertEqual(a.atomicPercent, b.atomicPercent, "\(a.element) at%")
            XCTAssertEqual(a.weightPercent, b.weightPercent, "\(a.element) wt%")
        }
        XCTAssertEqual(fit.method.kFactorSource, .computed)
        XCTAssertFalse(fit.method.kSource.isEmpty, "the run names where its k came from")

        // The fitted areas against the planted truth, and the same areas pinned. The fit recovers the planted areas to within the
        // kit's own bias on this spectrum: Al -1.29 %, Mg -0.98 %, Si -2.59 % (run of 2026-10-21, Debug with SWIFT_OPTIMIZATION_LEVEL=-O;
        // the fit's continuum is the kit's Kramers form, the planted one a different "family" form, and Si K-alpha sits beside Al
        // K-alpha, the weak-line bias the fit's own warning names). The bound is 3 %: a wiring fault (a wrong region, a wrong
        // window, an element left out) moves an area by far more. The pin is the regression: the room has no arithmetic of its own,
        // so these numbers move only when the kit's fit does, and then in a commit of their own with the reason.
        // Re-pinned 2026-11-02 for SpectroKit 0.13: the continuum step at the absorption edges is now broadened by the detector
        // resolution by default (SpectroKit#65). Was Al 987 084.19, Mg 49 511.78, Si 9 741.18 (SpectroKit 0.12).
        // Re-pinned 2026-11-27 for SpectroKit 0.17.2: the energy-axis refinement reads from 0.6 keV, so C and O K-alpha no longer
        // tilt the gain (SpectroKit#145). Was Al 987 248.63, Mg 49 506.71, Si 9 730.95 (SpectroKit 0.17.1); the kit-equality
        // checks above and the 3 % bound on the planted areas hold unchanged.
        let truth = Self.planted.areas
        let pinned: [(element: String, fitted: Double)] = [("Al", 987_302.5165502217), ("Mg", 49_506.01108543527), ("Si", 9_729.96221876264)]
        for (element, expected) in pinned {
            let row = try XCTUnwrap(fit.rows.first { $0.element == element }, element)
            let area = try XCTUnwrap(truth[element])
            XCTAssertEqual(row.net, area, accuracy: 0.03 * area, "\(element): fitted \(row.net), planted \(area)")
            XCTAssertEqual(row.net, expected, accuracy: 1e-7 * expected, "\(element) pinned")
        }
        XCTAssertEqual(fit.rows.compactMap(\.atomicPercent).reduce(0, +), 100, accuracy: 1e-6, "at% sums to 100")
    }

    /// Without a choice the room fits the kit's smooth background by maximum likelihood, whatever the specimen (SpectroKit#176), and each background
    /// that is chosen brings the estimator it was checked with (EMSuiteUI#395). Red under: a choice that leaves the estimator as it was.
    @MainActor func testABackgroundBringsItsEstimator() async throws {
        let session = await openRoom()
        XCTAssertEqual(session.method.background, .flexible)
        XCTAssertEqual(session.method.estimator, .poissonMaximumLikelihood)
        XCTAssertEqual(QuantificationMethod().estimator, QuantificationMethod().background.estimator, "the kit's default is such a pair")
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        await session.settled()
        await session.quantify()?.value
        await session.settled()
        var areas = [try XCTUnwrap(session.fit, session.fitFailure ?? "no fit").rows.map(\.net)]
        for background in [QuantificationMethod.Background.wholeRangePolynomial6, .empiricalWithAlEdge] {
            session.changeMethod(background: background)
            await session.settled()
            let fit = try XCTUnwrap(session.fit, session.fitFailure ?? "no fit")
            XCTAssertEqual(fit.method.background, background)
            XCTAssertEqual(fit.method.estimator, .leastSquares)
            XCTAssertFalse(areas.contains(fit.rows.map(\.net)), "the choice reaches the fit")
            areas.append(fit.rows.map(\.net))
        }
        session.changeMethod(background: .flexible)
        await session.settled()
        XCTAssertEqual(session.fit?.rows.map(\.net), areas[0], "and back")
    }

    /// Before the verb a setting only changes the method; after it the fit follows the setting. Red under: a setting refitting
    /// before Quantify; no refit after it.
    @MainActor func testSettingsRefitOnlyAfterTheVerb() async throws {
        let session = await openRoom()
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        session.changeMethod { $0.estimator = .leastSquares }
        await session.settled()
        XCTAssertNil(session.fit)
        XCTAssertEqual(session.method.estimator, .leastSquares)
        await session.quantify()?.value
        await session.settled()
        XCTAssertEqual(session.fit?.method.estimator, .leastSquares)
        session.changeMethod { $0.estimator = .poissonMaximumLikelihood }
        await session.settled()
        XCTAssertEqual(session.fit?.method.estimator, .poissonMaximumLikelihood, "live from the verb on")
    }

    /// A spectrum the app marks intensities-only (an SEM spectrum of a bulk sample: exSpy's `EDSSEMSpectrum` has no quantification) shows the
    /// fitted intensities, the same nets as the quantified fit, and no at%, wt% or k-free ratio; the reason stands as the refusal, in the CSV too.
    /// Clearing the mark brings the at% back. Red before: no such mark, the at% shown with ± on every SEM spectrum (walk 2026-11-26).
    @MainActor func testAnIntensitiesOnlySpectrumShowsTheNetsAndNoComposition() async throws {
        let session = await openRoom()
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        await session.settled()
        await session.quantify()?.value
        await session.settled()
        let quantified = try XCTUnwrap(session.fit)
        let reason = "SEM spectrum: line intensities only, as exSpy gives them"
        session.setIntensitiesOnly(reason)
        await session.settled()
        let fit = try XCTUnwrap(session.fit, session.fitFailure ?? "no fit")
        XCTAssertEqual(session.intensitiesOnly, reason)
        XCTAssertEqual(fit.abundanceRefusal, reason)
        XCTAssertFalse(fit.hasAbundance)
        XCTAssertEqual(fit.rows.map(\.element), quantified.rows.map(\.element))
        for (a, b) in zip(fit.rows, quantified.rows) {
            XCTAssertEqual(a.net, b.net, "\(a.element) net")
            XCTAssertNil(a.atomicPercent); XCTAssertNil(a.weightPercent); XCTAssertNil(a.kFreeRatio)
        }
        XCTAssertTrue(try XCTUnwrap(session.resultsCSV).contains(reason))
        session.setIntensitiesOnly(nil)
        await session.settled()
        XCTAssertEqual(session.fit?.rows.compactMap(\.atomicPercent).reduce(0, +) ?? 0, 100, accuracy: 1e-6, "at% back")
        // A new file starts quantifying again.
        session.setIntensitiesOnly(reason)
        await session.bind(Self.source(beam: 200)).value
        await session.settled()
        XCTAssertNil(session.intensitiesOnly)
    }

    /// L lines of Sn (Lα 3.444 keV; its Kα, 25.3 keV, lies past the spectrum) and lines of Gd (Mα 1.185, Lα 6.057 keV), energies in keV and counts.
    static let tin = [(3.444, 60_000.0), (3.663, 26_000), (3.750, 4_500), (3.905, 10_000), (4.131, 3_200)]
    static let gadolinium = [(1.185, 60_000.0), (6.057, 60_000.0), (6.713, 32_000), (6.831, 4_000), (7.103, 11_000), (7.786, 6_000)]

    /// The planted spectrum with more lines, at 130 eV resolution.
    static func source(adding lines: [(Double, Double)]) -> LoadedSpectrumImage {
        let plain = source(), p = planted
        var (left, right) = spectra()
        for (energy, counts) in lines {
            let sigma = (0.130 * 0.130 + 0.0025 * (energy - 5.895)).squareRoot() / 2.3548
            for i in left.indices {
                let away = (p.axis.offset_keV + Double(i) * p.axis.scale_keV - energy) / sigma
                let more = UInt32((counts * p.axis.scale_keV / (sigma * (2 * Double.pi).squareRoot()) * exp(-away * away / 2)).rounded())
                left[i] += more; right[i] += more / 2
            }
        }
        return LoadedSpectrumImage(image: DenseSpectrumImage(ny: 1, nx: 2, channels: p.axis.channels, counts: left + right), metadata: plain.metadata,
                                   energyAxis: plain.energyAxis, scanImage: plain.scanImage)
    }

    /// Line intensities need no k: in a room marked so, an element found by its L line is offered to Quantify and has its row (EMSuiteUI#407), whether the
    /// mark comes after Auto ID or before it. Red under: Auto ID judging by the computed k alone, so Sn was added fit only and had no net counts.
    @MainActor func testAnLLineElementHasItsRowWhereOnlyIntensitiesAreGiven() async throws {
        for marksFirst in [false, true] {
            let session = EDXSession(host: .test)
            await session.bind(Self.source(adding: Self.tin)).value
            await session.settled()
            let offered = try XCTUnwrap(session.alsoPossible.first { $0.symbol == "Sn" }, "\(session.autoID)")
            XCTAssertEqual(offered.role, .fitOnly, "with at%, no computed k for Sn L")
            XCTAssertTrue(offered.reason.contains("fit only (no computed k"), offered.reason)
            session.setIntensitiesOnly("SEM spectrum")
            if marksFirst { await session.runAutoID()?.value }
            await session.settled()
            let now = try XCTUnwrap(session.alsoPossible.first { $0.symbol == "Sn" })
            XCTAssertEqual(now.role, .quantify)
            XCTAssertFalse(now.reason.contains("fit only"), now.reason)
            session.addPossible("Sn")
            await session.quantify()?.value
            await session.settled()
            let fit = try XCTUnwrap(session.fit, session.fitFailure ?? "")
            let row = try XCTUnwrap(fit.rows.first { $0.element == "Sn" })
            XCTAssertEqual(row.groupID, "Sn_La")
            XCTAssertGreaterThan(row.net, 10 * row.sigma)
            XCTAssertTrue(fit.rows.allSatisfy { $0.atomicPercent == nil })
            XCTAssertEqual(session.notQuantified, [])
            session.setRole(.fitOnly, of: "Sn")
            await session.settled()
            XCTAssertEqual(session.notQuantified, [EDXNotQuantified(symbol: "Sn", reason: "set to fit only")], "the lack of a k is no reason here")
        }
    }

    /// The same for an element Auto ID adds by itself (Gd by Lα), with the mark after its run and during it; a role set by hand stays (EMSuiteUI#407).
    /// Red under: the added pick left fit only by `setIntensitiesOnly`, or by the landing of a run that had begun before the mark.
    @MainActor func testAnElementAddedFitOnlyGetsItsRowWithTheMark() async throws {
        func role(_ session: EDXSession) -> EDXRole? { session.picks.first { $0.symbol == "Gd" }?.role }
        let after = EDXSession(host: .test)
        await after.bind(Self.source(adding: Self.gadolinium)).value
        await after.settled()
        XCTAssertEqual(role(after), .fitOnly, "\(after.autoID)")
        after.setIntensitiesOnly("SEM spectrum")
        XCTAssertEqual(role(after), .quantify)
        XCTAssertNil(after.work, "nothing was done by hand")

        let during = EDXSession(host: .test)
        let opening = during.bind(Self.source(adding: Self.gadolinium))
        for _ in 0 ..< 10_000 { if case .running = during.autoID { break } else { try await Task.sleep(for: .milliseconds(1)) } }
        guard case .running = during.autoID else { return XCTFail("Auto ID runs with the open: \(during.autoID)") }
        during.setIntensitiesOnly("SEM spectrum")
        await opening.value
        await during.settled()
        XCTAssertEqual(role(during), .quantify)

        let byHand = EDXSession(host: .test)
        await byHand.bind(Self.source(adding: Self.gadolinium)).value
        await byHand.settled()
        byHand.setRole(.quantify, of: "Gd")
        byHand.setRole(.fitOnly, of: "Gd")
        byHand.setIntensitiesOnly("SEM spectrum")
        XCTAssertEqual(role(byHand), .fitOnly)
    }

    /// Nor does it matter whether Auto ID's last answer still names the element: after a new region, after a second run, and in work kept from before
    /// (EMSuiteUI#407). Red under: only the elements of the current answer getting their row; restored or completed work left as it was kept.
    @MainActor func testAnElementAddedFitOnlyGetsItsRowLaterToo() async throws {
        func role(_ session: EDXSession) -> EDXRole? { session.picks.first { $0.symbol == "Gd" }?.role }
        let source = Self.source(adding: Self.gadolinium)
        let session = EDXSession(host: .test)
        await session.bind(source).value
        await session.settled()
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        await session.settled()
        await session.runAutoID()?.value
        await session.settled()
        XCTAssertEqual(role(session), .fitOnly)
        session.toggle("Cu")
        let kept = try XCTUnwrap(session.work)
        XCTAssertNil(kept.intensitiesOnly)
        session.setIntensitiesOnly("SEM spectrum")
        XCTAssertEqual(role(session), .quantify, "added by the first run, listed in the second")
        await session.settled()

        var marked = kept
        marked.intensitiesOnly = "SEM spectrum"
        let restored = EDXSession(host: .test)
        await restored.bind(source, restoring: marked).value
        XCTAssertEqual(role(restored), .quantify, "kept fit only by an earlier version")

        for work in [kept, marked] {
            let completed = EDXSession(host: .test)
            await completed.bind(source).value
            await completed.settled()
            completed.toggle("Fe")
            if work.intensitiesOnly == nil { completed.setIntensitiesOnly("SEM spectrum") }
            XCTAssertTrue(completed.complete(from: work, on: source))
            XCTAssertEqual(role(completed), .quantify)
            await completed.settled()
        }
    }

    /// Quantify refuses with no quantified element; a fit-only room has no verb. Red under: the verb running on an empty set.
    @MainActor func testTheVerbNeedsAQuantifiedElement() async {
        let session = await openRoom()
        for pick in session.picks { session.setRole(.fitOnly, of: pick.symbol) }
        XCTAssertFalse(session.canQuantify)
        XCTAssertNotNil(session.quantifyBlocker)
        XCTAssertNil(session.quantify())
        XCTAssertFalse(session.quantifyActive)
    }

    // MARK: Export

    /// What the Export section writes: the results table under the app's name, the method with its hash, the spectrum. Red under:
    /// the kit's neutral title; the method JSON not the fit's; the spectrum not the region's.
    @MainActor func testTheExportsNameTheAppTheMethodAndTheRegion() async throws {
        let session = await openRoom()
        XCTAssertNil(session.resultsCSV, "no results before the verb")
        XCTAssertNil(session.methodJSON)
        let csv0 = try XCTUnwrap(session.spectrumCSV)
        XCTAssertTrue(csv0.contains("region: Whole map"))
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        await session.settled()
        await session.quantify()?.value
        await session.settled()
        let results = try XCTUnwrap(session.resultsCSV)
        XCTAssertTrue(results.hasPrefix("# Test Spectroscopy quantification, region: Region\n"))
        XCTAssertTrue(results.contains("\nelement,line,net_counts,"))
        let method = try XCTUnwrap(session.methodJSON)
        let fit = try XCTUnwrap(session.fit)
        XCTAssertEqual(method, SpectroscopyExport.methodJSON(fit.method))
        XCTAssertTrue(method.contains(fit.method.hash))
        let spectrum = try XCTUnwrap(session.spectrumCSV)
        let lines = spectrum.split(separator: "\n")
        XCTAssertEqual(lines.count, 3 + Self.planted.axis.channels, "two header lines, the column line, a row per channel")
        XCTAssertEqual(lines[2], "energy_keV,counts")
        XCTAssertEqual(session.exportStem, "planted_Region")
    }

    // MARK: Files

    /// A file that is not a spectrum image is refused in words, and the room stays as it was. Red under: the error swallowed;
    /// the room left "opening".
    @MainActor func testAFileThatIsNotASpectrumImageIsRefused() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("edx-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("notes.emd")
        try Data("not hdf5".utf8).write(to: url)
        let session = EDXSession(host: .test)
        var failure: String?
        session.onFailure = { failure = ($0 as? LocalizedError)?.errorDescription }
        await session.open(url: url).value
        XCTAssertEqual(failure, "notes.emd is not an EDX spectrum image.")
        XCTAssertFalse(session.hasImage)
        XCTAssertFalse(session.isOpening)
    }

    /// The open's status line names the file, as the other rooms' lines do, and a one-pixel file leaves out its 1 × 1 grid
    /// (Electron-Microscopy-Studio#1026). Red before: "Opened — 1 × 1 px, 1024 channels".
    func testTheOpenedLineNamesTheFile() {
        XCTAssertEqual(EDXSession.openedLine(fileName: "EDS_SEM_TM002.hspy", width: 1, height: 1, channels: 1024),
                       "Opened EDS_SEM_TM002.hspy — 1024 channels")
        XCTAssertEqual(EDXSession.openedLine(fileName: "map.emd", width: 215, height: 926, channels: 4096),
                       "Opened map.emd — 215 × 926 px, 4096 channels")
        XCTAssertEqual(EDXSession.openedLine(fileName: "", width: 4, height: 3, channels: 8), "Opened — 4 × 3 px, 8 channels")
    }

    /// A real Velox spectrum stream (SpectroKit's planted file: 4 x 3 pixels, 4096 channels of 20 eV from -1932.21348 eV) opens
    /// through the room: the grid, the axis and the sum are the file's. Red under: the reader not reached; the grid transposed.
    @MainActor func testAVeloxSpectrumStreamOpens() async throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/velox-stream-spectrum.emd")
        let session = EDXSession(host: .test)
        var events: [String] = []
        session.onEvent = { events.append($0) }
        await session.open(url: url).value
        await session.settled()
        let source = try XCTUnwrap(session.source)
        XCTAssertEqual(source.nx, 4)
        XCTAssertEqual(source.ny, 3)
        XCTAssertEqual(source.channels, 4096)
        XCTAssertEqual(source.energyAxis.scale, 0.02, accuracy: 1e-12)
        XCTAssertEqual(source.energyAxis.offset, -1.93221348, accuracy: 1e-9)
        XCTAssertEqual(session.regionPixels, 12)
        XCTAssertEqual(session.totalCounts, source.sum(mask: nil).reduce(0, +))
        XCTAssertGreaterThan(session.totalCounts, 0)
        XCTAssertEqual(events.first, "Opening velox-stream-spectrum.emd…")
        XCTAssertTrue(events.contains { $0.hasPrefix("Opened velox-stream-spectrum.emd — 4 × 3 px") }, "\(events)")
        XCTAssertNotEqual(SpectrumImageOpener.kind(ofFileAt: url.path), .other)
        session.close()
        XCTAssertFalse(session.hasImage)
        XCTAssertTrue(session.spectrumCounts.isEmpty)
    }

    /// A newer open replaces one in flight, and a progress update the replaced read sends late does not overwrite the newer
    /// read's progress. Red under: every progress callback writing `openProgress` (the bar jumps to the old read's 0.9).
    @MainActor func testALateProgressOfAReplacedOpenIsIgnored() async throws {
        let gates = OpenGates()
        var heard = gates.heard.makeAsyncIterator()
        let host = EDXRoomHost(appName: "Test", roomSource: "Test EDS room", regionsTitle: "Test EDS regions",
                               readableExtensions: ["emd"]) { url, progress in
            if url.lastPathComponent == "old.emd" {
                gates.say("old started"); gates.releaseOld.wait()
                progress(0.9); gates.say("old reported")
                throw CancellationError()
            }
            progress(0.1); gates.say("new started"); gates.releaseNew.wait()
            throw CancellationError()
        }
        let session = EDXSession(host: host)
        let old = session.open(url: URL(fileURLWithPath: "/nonexistent/old.emd"))
        let first = await heard.next()
        XCTAssertEqual(first, "old started")
        let new = session.open(url: URL(fileURLWithPath: "/nonexistent/new.emd"))
        let second = await heard.next()
        XCTAssertEqual(second, "new started")
        gates.releaseOld.signal()
        let third = await heard.next()
        XCTAssertEqual(third, "old reported")
        await old.value
        for _ in 0..<20 { await Task.yield() }
        XCTAssertTrue(session.isOpening, "the newer open is still reading")
        XCTAssertEqual(session.openProgress, 0.1, "the replaced read's late 0.9 is ignored")
        gates.releaseNew.signal()
        await new.value
        for _ in 0..<20 { await Task.yield() }
        XCTAssertFalse(session.isOpening)
    }

    /// Quantify with no beam energy fails in the kit's words and leaves no fit and no fitting flag. Red under: the failure swallowed.
    @MainActor func testAFitWithoutABeamEnergyFailsInWords() async {
        let session = EDXSession(host: .test)
        await session.bind(Self.source(beam: nil)).value
        session.toggle("Al")
        await session.quantify()?.value
        await session.settled()
        XCTAssertNil(session.fit)
        XCTAssertNotNil(session.fitFailure)
        XCTAssertFalse(session.isFitting)
    }

    /// A fit-only element is fitted but not quantified: it has no row in the table. Red under: the role mapped to quantify.
    @MainActor func testAFitOnlyElementGetsNoRow() async throws {
        let session = await openRoom()
        session.setRole(.fitOnly, of: "Si")
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        await session.quantify()?.value
        await session.settled()
        let fit = try XCTUnwrap(session.fit, session.fitFailure ?? "")
        XCTAssertFalse(fit.rows.contains { $0.element == "Si" })
        XCTAssertTrue(fit.rows.contains { $0.element == "Al" })
    }

    /// A picked element without a row says why, on screen and in the CSV (Electron-Microscopy-Studio#1466); one with a row is not named.
    /// Red under: the element left out of the table without a word; the reason of one given to the other; the CSV without the line.
    @MainActor func testAPickedElementWithoutARowSaysWhy() async throws {
        let session = await openRoom()
        session.toggle("Pb")
        session.setRole(.fitOnly, of: "Pb")
        session.setRole(.fitOnly, of: "Si")
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        await session.quantify()?.value
        await session.settled()
        XCTAssertNotNil(session.fit, session.fitFailure ?? "")
        let left = session.notQuantified
        XCTAssertEqual(Set(left.map(\.symbol)), ["Pb", "Si"])
        XCTAssertEqual(left.first { $0.symbol == "Si" }?.reason, "set to fit only", "Si has a K line that can carry a k")
        let lead = try XCTUnwrap(left.first { $0.symbol == "Pb" }?.reason)
        XCTAssertTrue(lead.hasPrefix("fit only: no computed k for L/M lines; K\u{03B1} 74.97 keV is past the "), lead)
        let line = try XCTUnwrap(session.notQuantifiedLine)
        let onScreen = try XCTUnwrap(session.notQuantifiedLine(for: Locale(identifier: "de_DE")))
        XCTAssertTrue(onScreen.contains("K\u{03B1} 74,97 keV"), "the panel's numbers have the reader's comma: \(onScreen)")
        XCTAssertEqual(session.notQuantifiedLine(for: Locale(identifier: "en_US")), line)
        XCTAssertEqual(session.notQuantifiedShortLine, "Not quantified: " + left.map(\.symbol).joined(separator: ", ") + " (see the notes)", "both names, for one line")
        let csv = try XCTUnwrap(session.resultsCSV).split(separator: "\n", omittingEmptySubsequences: false)
        XCTAssertEqual(csv[1], "# " + line, "under the title line")
        XCTAssertTrue(csv.contains { $0.hasPrefix("element,line,") })

        session.setRole(.quantify, of: "Si")
        session.toggle("Pb")
        await session.settled()
        XCTAssertNotNil(session.fit, session.fitFailure ?? "")
        XCTAssertEqual(session.notQuantified, [], "every picked element has a row")
        XCTAssertNil(session.notQuantifiedLine)
        XCTAssertFalse(try XCTUnwrap(session.resultsCSV).contains("Not quantified"))
    }

    /// The reason uses the beam the file states, not only a typed one, and a line the fitted range leaves out counts as no line.
    /// Red under: the method's typed beam alone (nil here), so Y at 15 kV reads "set to fit only"; every group of the kit taken for a fitted one, or only
    /// those whose line energy lies inside the range (B).
    @MainActor func testTheReasonKnowsTheFilesBeamAndTheFittedRange() async throws {
        let session = await openRoom(beam: 15)
        for el in ["Y", "K", "B"] {
            if !session.picks.contains(where: { $0.symbol == el }) { session.toggle(el) }
            session.setRole(.fitOnly, of: el)
        }
        await session.quantify()?.value
        await session.settled()
        XCTAssertNotNil(session.fit, session.fitFailure ?? "")
        XCTAssertNil(session.method.beamEnergyKeV, "the file states the beam")
        func reason(_ el: String) -> String? { session.notQuantified.first { $0.symbol == el }?.reason }
        XCTAssertEqual(reason("Y"), "fit only: no computed k for L/M lines; K\u{03B1} 14.96 keV is above half the 15 kV beam, too weakly excited")
        XCTAssertEqual(reason("K"), "set to fit only")
        XCTAssertEqual(reason("B"), "set to fit only", "K\u{03B1} 0.183 keV reaches into the range from 0.2 keV: the kit fits it")

        session.changeMethod { $0.fitToKeV = 2.5 }
        await session.settled()
        XCTAssertEqual(reason("K"), "no line in the fitted range, 0.2 to 2.5 keV", session.fitFailure ?? "")
    }

    /// Auto ID's report lists only what it applied: an element the person removed is not claimed. Red under: all suggestions stored.
    /// An automatic run (open, a region change) does not claim what the person took out; the Auto ID button asks for the whole proposal and does.
    /// Red under: the button honouring the dismissals (drive 6: deselect all, then Auto ID found nothing).
    @MainActor func testAutoIDDoesNotClaimWhatTheUserRemovedUnlessAskedExplicitly() async {
        let session = await openRoom()
        session.toggle("Al")
        await session.runAutoID()?.value
        await session.settled()
        guard case .done(let outcome) = session.autoID else { return XCTFail("\(session.autoID)") }
        XCTAssertFalse(outcome.suggestions.contains { $0.symbol == "Al" }, "an automatic run keeps the dismissal")
        XCTAssertFalse(session.picks.contains { $0.symbol == "Al" })
        await session.runAutoID(explicit: true)?.value
        await session.settled()
        XCTAssertTrue(session.picks.contains { $0.symbol == "Al" }, "the button finds Al again")
        XCTAssertTrue(session.dismissed.isEmpty)
    }

    /// The Auto ID button's run writes a status line; the automatic runs do not. Red under: no line (the button finished in silence).
    @MainActor func testTheAutoIDButtonWritesItsLine() async {
        let session = await openRoom()
        var lines: [String] = []
        session.onEvent = { lines.append($0) }
        session.toggle("Al")
        await session.runAutoID()?.value
        await session.settled()
        XCTAssertFalse(lines.contains { $0.hasPrefix("Auto ID") }, "an automatic run is silent: \(lines)")
        await session.runAutoID(explicit: true)?.value
        await session.settled()
        let line = lines.last { $0.hasPrefix("Auto ID") } ?? ""
        XCTAssertTrue(line.hasPrefix("Auto ID \u{2713}  added ") && line.contains("Al"), "\(lines)")
        XCTAssertEqual(EDXSession.autoIDStatusLine(added: [], region: "Whole map", failure: nil), "Auto ID \u{2713}  no new element \u{00B7} Whole map")
        XCTAssertEqual(EDXSession.autoIDStatusLine(added: ["Mg", "Si"], region: "Region 1", failure: nil), "Auto ID \u{2713}  added Mg, Si \u{00B7} Region 1")
        XCTAssertEqual(EDXSession.autoIDStatusLine(added: [], region: "Whole map", failure: "Auto ID could not fit this spectrum: x"),
                       "Auto ID could not fit this spectrum: x")
    }

    /// mac4DSTEM#108: a small phase's element (Mg in beta'' in Al) can fail the proposer's bar in the whole map's sum, so Auto ID
    /// also searches each phase region's own spectrum. What a phase adds names the phase; an element found already keeps its reason.
    /// Red under: the phase regions not searched (no `alsoSearched`, no `adding`).
    func testAutoIDAddsWhatAPhaseRegionShows() {
        typealias S = EDXCompute.Suggestion
        let whole = EDXCompute.AutoIDOutcome(region: "Whole map", suggestions: [S(symbol: "Al", role: .quantify, reason: "net 77 000 counts"),
                                                                                S(symbol: "Si", role: .quantify, reason: "net 1 800 counts")],
                                             suspects: [], excesses: [], notes: ["a note"])
        let phase = EDXCompute.AutoIDOutcome(region: "beta''", suggestions: [S(symbol: "Mg", role: .quantify, reason: "net 700 counts, 7.0 \u{00D7} L_D"),
                                                                             S(symbol: "Si", role: .fitOnly, reason: "again")],
                                             suspects: ["a suspect"], excesses: [], notes: [])
        let both = whole.adding(phase)
        XCTAssertEqual(both.region, "Whole map")
        XCTAssertEqual(both.alsoSearched, ["beta''"])
        XCTAssertEqual(both.suggestions, whole.suggestions + [S(symbol: "Mg", role: .quantify, reason: "in beta'': net 700 counts, 7.0 \u{00D7} L_D")])
        XCTAssertEqual(both.suspects, [], "the whole map's own doubts only")
        XCTAssertEqual(both.notes, ["a note"])

        let pools = [EDXPoolRegion(kind: "phase", name: "Al", mask: [true, false], key: "a@1"),
                     EDXPoolRegion(kind: "group", name: "Group 1", mask: [false, true], key: "g@1"),
                     EDXPoolRegion(kind: "notIndexed", name: "Not indexed", mask: [false, true], key: "n@1")]
        XCTAssertEqual(EDXCompute.autoIDPools(pools, region: .wholeMap).map(\.name), ["Al"], "the phases, not groups or the unindexed rest")
        XCTAssertEqual(EDXCompute.autoIDPools(pools, region: .rectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))), [], "a drawn region is searched alone")
    }

    /// New phase pools (a phase map published in the 4D window) start Auto ID again, and the run searches each phase's spectrum; the same
    /// pools applied again start nothing. Red under: Auto ID left as it was when the phases arrived.
    @MainActor func testNewPhasePoolsRunAutoIDOnEachPhase() async {
        let session = await openRoom()
        guard case .done(let first) = session.autoID else { return XCTFail("\(session.autoID)") }
        XCTAssertEqual(first.alsoSearched, [])
        let pools = [EDXPoolRegion(kind: "phase", name: "Left", mask: [true, false], key: "l@1"),
                     EDXPoolRegion(kind: "phase", name: "Right", mask: [false, true], key: "r@1"),
                     EDXPoolRegion(kind: "notIndexed", name: "Not indexed", mask: [false, false], key: "n@1")]
        session.applyPools(pools)
        XCTAssertEqual(session.autoID, .running, "the phases are searched as soon as they arrive")
        await session.settled()
        guard case .done(let second) = session.autoID else { return XCTFail("\(session.autoID)") }
        XCTAssertEqual(second.region, "Whole map")
        XCTAssertEqual(second.alsoSearched, ["Left", "Right"])
        XCTAssertTrue(Set(session.picks.map(\.symbol)).isSuperset(of: ["Al", "Mg", "Si"]))
        session.applyPools(pools)
        XCTAssertNotEqual(session.autoID, .running, "the same phases again: nothing to search")
    }

    /// A region still under the pointer: the spectrum follows it while the drag runs (Paul's drive, 2026-10-23: "I can drag it but see the
    /// changes only after I let go"); the selected region, the results and the fit wait for the release. Ending the preview without a new
    /// region puts the selected region's spectrum back; a region committed on release wins over a preview still in flight.
    @MainActor func testADragPreviewsTheSpectrumAndTheReleaseCommits() async {
        let session = EDXSession(host: .test)
        await session.bind(Self.source()).value
        await session.settled()
        let whole = session.plot.data, rows = session.windowRows
        let left = Self.spectra().left.map(Double.init)
        await session.previewRegion(.rectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1)))?.value
        XCTAssertEqual(session.plot.data, left, "the plot is the left pixel's spectrum while dragging")
        XCTAssertEqual(session.region, .wholeMap, "the selected region waits for the release")
        XCTAssertEqual(session.windowRows, rows, "the results wait for the release")
        XCTAssertEqual(session.plotName, "another region", "the counts beside the plot are not called the selected region's")
        await session.previewRegion(nil)?.value
        XCTAssertEqual(session.plot.data, whole, "no region was committed: the selected region's spectrum is back")
        XCTAssertEqual(session.plotName, session.regionName)

        // A preview in flight when the region is committed does not overwrite the committed spectrum.
        let late = session.previewRegion(.rectangle(PixelRect(x0: 1, y0: 0, x1: 2, y1: 1)))
        session.previewRegion(nil)
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        await late?.value
        await session.settled()
        XCTAssertEqual(session.plot.data, left)
        XCTAssertEqual(session.region, .rectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1)))
    }

    /// A region drawn while Auto ID runs restarts it on the new region. Red under: left idle.
    @MainActor func testARegionDrawnDuringAutoIDRestartsIt() async {
        let session = EDXSession(host: .test)
        let open = session.bind(Self.source())
        session.selectRectangle(PixelRect(x0: 0, y0: 0, x1: 1, y1: 1))
        await open.value
        await session.settled()
        if case .done(let outcome) = session.autoID { XCTAssertEqual(outcome.region, "Region") } else { XCTFail("\(session.autoID)") }
    }

    /// Auto ID refines the axis on the proposer's continuum, whatever Quantify's default is (SpectroKit#156 changed that default).
    /// Red under: the refinement taking the kit's default background.
    func testAutoIDRefinesOnTheProposersContinuum() {
        let method = EDXCompute.refinementMethod(listed: ["Al"], anchors: ["Al", "Cu"], beam: 200)
        XCTAssertEqual(method.background, .empiricalWithAlEdge)
        XCTAssertEqual(method.estimator, .leastSquares)
        XCTAssertEqual(method.elements.map(\.symbol), ["Al", "Cu"], "an anchor already listed is not added twice")
        XCTAssertEqual(method.beamEnergyKeV, 200)
    }

    /// The axis refinement before Auto ID needs two K lines three keV apart at three limits: one line, or two close ones, cannot anchor it.
    func testAutoIDRefinesOnTwoWellSeparatedKLinesOnly() {
        func c(_ el: String, _ group: String, _ e: Double, _ sig: Double) -> ElementCandidate {
            ElementCandidate(element: el, group: group, energyKeV: e, net: 1000 * sig, sigma: 10, sigmaZero: 10, criticalLevel: 500, detectionLimit: 1000,
                             conflicts: [], suggestedRole: .fitOnly, holeRegionNote: nil, misfit: 1)
        }
        func result(_ cs: [ElementCandidate]) -> ProposalResult { ProposalResult(candidates: cs, sumPeaks: [], refused: [], currie: .standard, notes: [], passes: 1, settled: true) }
        XCTAssertNil(EDXCompute.refinementAnchors(result([c("Cu", "Cu_Ka", 8.05, 20)])), "one line")
        XCTAssertNil(EDXCompute.refinementAnchors(result([c("Al", "Al_Ka", 1.49, 20), c("Si", "Si_Ka", 1.74, 20)])), "two lines too close")
        XCTAssertNil(EDXCompute.refinementAnchors(result([c("Al", "Al_Ka", 1.49, 20), c("Cu", "Cu_Ka", 8.05, 2)])), "the second below three limits")
        XCTAssertNil(EDXCompute.refinementAnchors(result([c("Al", "Al_Ka", 1.49, 20), c("Hf", "Hf_La", 7.9, 20)])), "an L line is no anchor")
        XCTAssertEqual(EDXCompute.refinementAnchors(result([c("Al", "Al_Ka", 1.49, 20), c("Cu", "Cu_Ka", 8.05, 5), c("Zr", "Zr_Ka", 15.78, 4)])), ["Al", "Cu", "Zr"])
    }

    /// A find the kit could not confirm (its K or L line outside the fitted range: `ElementCandidate.unconfirmable`) is listed as uncorroborated and never
    /// added (offered under "Also possible", EMSuiteUI#255); a proposed pick by an M line whose L line the kit confirmed is added (Pt by Mα on the owner's 1456, reported by its stronger Lα group).
    func testUnconfirmableFindsAreUncorroboratedAndConfirmedOnesAreAdded() {
        func c(_ el: String, _ group: String, _ e: Double, unconfirmable: Bool) -> ElementCandidate {
            ElementCandidate(element: el, group: group, energyKeV: e, net: 20_000, sigma: 10, sigmaZero: 10, criticalLevel: 500, detectionLimit: 1000,
                             conflicts: [], suggestedRole: .fitOnly, holeRegionNote: nil, misfit: 1,
                             possibleReason: unconfirmable ? "Found by its Lα alone." : nil, unconfirmable: unconfirmable)
        }
        let r = ProposalResult(candidates: [c("Ba", "Ba_La", 4.47, unconfirmable: true), c("Pt", "Pt_La", 9.44, unconfirmable: false)],
                               sumPeaks: [], refused: [], currie: .standard, notes: [], passes: 1, settled: true)
        let axis = EnergyAxis(offset: 0, scale: 0.01, size: 4000)
        let settings = FitSettings.standard(elements: [], axis: axis, resolutionMnKaEV: 130, beamEnergy: 200)
        let o = EDXCompute.outcome(of: r, settings: settings, axis: axis, computedK: true, regionName: "R")
        XCTAssertEqual(o.suggestions.map(\.symbol), ["Pt"])
        XCTAssertEqual(o.uncorroborated.count, 1)
        XCTAssertTrue(o.uncorroborated.first?.hasPrefix("Ba by") == true, "\(o.uncorroborated)")
    }

    /// An element found by its L group is quantified on its Kα when the spectrum holds that Kα at or below half the beam energy (Y at 200 kV,
    /// EMSuiteUI#142), and stays fit only, saying why, when the Kα is barely excited (Y Kα 14.96 keV at a 15 kV beam) or past the spectrum.
    /// Red under: the old rule (every L or M find fit only with a computed k).
    func testAnLFindIsQuantifiedOnItsKAlphaWhenTheSpectrumHoldsItWellExcited() throws {
        let y = ElementCandidate(element: "Y", group: "Y_La", energyKeV: 1.92, net: 20_000, sigma: 10, sigmaZero: 10, criticalLevel: 500,
                                 detectionLimit: 1000, conflicts: [], suggestedRole: .fitOnly, holeRegionNote: nil, misfit: 1)
        let r = ProposalResult(candidates: [y], sumPeaks: [], refused: [], currie: .standard, notes: [], passes: 1, settled: true)
        func suggestion(beam: Double, axis: EnergyAxis, computedK: Bool = true) throws -> EDXCompute.Suggestion {
            let settings = FitSettings.standard(elements: [], axis: axis, resolutionMnKaEV: 130, beamEnergy: beam)
            return try XCTUnwrap(EDXCompute.outcome(of: r, settings: settings, axis: axis, computedK: computedK, regionName: "R").suggestions.first)
        }
        let wide = EnergyAxis(offset: 0, scale: 0.01, size: 4000)   // 0 to 40 keV
        let tem = try suggestion(beam: 200, axis: wide)
        XCTAssertEqual(tem.role, .quantify, tem.reason)
        XCTAssertTrue(tem.reason.hasPrefix("quantified on K\u{03B1} (14.96 keV), found by"), tem.reason)

        let sem = try suggestion(beam: 15, axis: EnergyAxis(offset: 0, scale: 0.01, size: 2000))
        XCTAssertEqual(sem.role, .fitOnly, "Y K\u{03B1} at an overvoltage of 1.003 carries no k")
        XCTAssertTrue(sem.reason.contains("above half the 15 kV beam"), sem.reason)
        XCTAssertEqual(sem.withoutK, try suggestion(beam: 15, axis: EnergyAxis(offset: 0, scale: 0.01, size: 2000), computedK: false), "line intensities need no k (#407)")
        XCTAssertEqual(tem.withoutK, tem)
        let gallium = EDXCompute.Suggestion(symbol: "Ga", role: .fitOnly, reason: "of the ion beam?")
        XCTAssertEqual(gallium.withoutK, EDXCompute.Suggestion(symbol: "Ga", role: .quantify, reason: "of the ion beam?"), "no at% to keep it out of")

        let short = try suggestion(beam: 200, axis: EnergyAxis(offset: 0, scale: 0.01, size: 1000))   // 0 to 10 keV
        XCTAssertEqual(short.role, .fitOnly)
        XCTAssertTrue(short.reason.contains("past the spectrum"), short.reason)

        XCTAssertEqual(try suggestion(beam: 200, axis: wide, computedK: false).role, .quantify, "a typed k is not limited to K lines")
        XCTAssertEqual(try XCTUnwrap(EDXCompute.quantifiableKAlpha(of: "Y", axis: wide, beamEnergy: 30)), 14.958, accuracy: 0.01)
        XCTAssertNil(EDXCompute.quantifiableKAlpha(of: "Y", axis: wide, beamEnergy: 29))
    }

    /// Electron-Microscopy-Studio#1188 (the 2.6.1 walk, a Velox STEM spectrum image at 200 kV on an 80 keV axis): Auto ID added Pt, found by its
    /// Lα, as quantified, because the axis holds Pt Kα (66.8 keV) below half the beam; Quantify fits to 20 keV, has no Kα for Pt, and refused
    /// at% for every element. Pt is now fit only, saying the Kα is past the fit; a fit the person extended past it quantifies Pt on its Kα.
    /// Red under: the Kα checked against the axis alone.
    func testAnLFindWhoseKAlphaIsPastTheFitIsFitOnly() throws {
        let pt = ElementCandidate(element: "Pt", group: "Pt_La", energyKeV: 9.44, net: 140_000, sigma: 400, sigmaZero: 400, criticalLevel: 500,
                                  detectionLimit: 1000, conflicts: [], suggestedRole: .fitOnly, holeRegionNote: nil, misfit: 1)
        let r = ProposalResult(candidates: [pt], sumPeaks: [], refused: [], currie: .standard, notes: [], passes: 1, settled: true)
        let axis = EnergyAxis(offset: 0, scale: 0.02, size: 4096)   // 0 to 81.9 keV
        let settings = FitSettings.standard(elements: [], axis: axis, resolutionMnKaEV: 130, beamEnergy: 200)
        let fit = try XCTUnwrap(EDXCompute.outcome(of: r, settings: settings, axis: axis, computedK: true, regionName: "R").suggestions.first)
        XCTAssertEqual(fit.role, .fitOnly, fit.reason)
        XCTAssertTrue(fit.reason.contains("K\u{03B1} 66.83 keV is past the 20 keV fit"), fit.reason)
        XCTAssertNil(EDXCompute.quantifiableKAlpha(of: "Pt", axis: axis, beamEnergy: 200))
        let extended = try XCTUnwrap(EDXCompute.outcome(of: r, settings: settings, axis: axis, computedK: true, regionName: "R",
                                                        fitToKeV: 80).suggestions.first)
        XCTAssertEqual(extended.role, .quantify, extended.reason)
        XCTAssertEqual(try XCTUnwrap(EDXCompute.quantifiableKAlpha(of: "Pt", axis: axis, beamEnergy: 200, fitToKeV: 80)), 66.83, accuracy: 0.01)
    }

    /// A near miss is offered, never added (EMSuiteUI#143, Paul 18 Nov: "suggest them, one click to add"): Mg on AlMgSi passes L_C and
    /// L_D but loses to the fit-gain bar (gain 81 < 100), so the kit lists it as possible. The outcome carries it as "Also possible",
    /// not among the suggestions; a listed element and one beside a listed line are not offered; an unconfirmable find (Au by Lα) is offered,
    /// strongest first, saying it is unconfirmed (EMSuiteUI#255); a phase region that proposes it moves it to the suggestions. Red under: no
    /// `possible` (the near miss shown nowhere but the notes), and under the old rule that kept an unconfirmable find out of it.
    func testANearMissIsOfferedNotAdded() throws {
        func candidate(_ el: String, _ group: String, _ e: Double, net: Double, reason: String?, unconfirmable: Bool = false) -> ElementCandidate {
            ElementCandidate(element: el, group: group, energyKeV: e, net: net, sigma: 60, sigmaZero: 51.5, criticalLevel: 84.7, detectionLimit: 172,
                             conflicts: [], suggestedRole: .quantify, holeRegionNote: nil, misfit: 1, possibleReason: reason, unconfirmable: unconfirmable)
        }
        let al = candidate("Al", "Al_Ka", 1.486, net: 26_000, reason: nil)
        let mg = candidate("Mg", "Mg_Ka", 1.254, net: 544.1, reason: "Adding it improves the fit by 81, below the 100 a new line needs.")
        let au = candidate("Au", "Au_La", 9.713, net: 1014, reason: "its Ka is outside the range", unconfirmable: true)
        let r = ProposalResult(candidates: [al, mg, au], sumPeaks: [], refused: [], currie: .standard, notes: [], passes: 1, settled: true)
        XCTAssertEqual(r.possible.map(\.element), ["Mg", "Au"], "setup: the kit lists Mg as possible")
        let axis = EnergyAxis(offset: 0, scale: 0.01, size: 2000)
        let settings = FitSettings.standard(elements: [], axis: axis, resolutionMnKaEV: 130, beamEnergy: 200)
        let o = EDXCompute.outcome(of: r, settings: settings, axis: axis, computedK: true, regionName: "Whole map")
        XCTAssertEqual(o.suggestions.map(\.symbol), ["Al"], "Auto ID adds only what passed")
        XCTAssertEqual(o.possible.map(\.symbol), ["Au", "Mg"], "Au (5.9 L_D, unconfirmable) is offered ahead of Mg (3.2 L_D)")
        XCTAssertTrue(o.possible[0].reason.hasPrefix("unconfirmed, fit only (no computed k for L/M lines), by Au L"), o.possible[0].reason)
        XCTAssertTrue(o.possible[1].reason.contains("Adding it improves the fit by 81"), o.possible[1].reason)
        // Au Lα has no Kα in a 20 keV range for the computed k: offered fit only, so its lines leave the continuum and at% stays the others'
        // (the YAlO₃ grid's Au L lift the continuum under Y Kα and cut its net by a fifth). Mg is quantified on its Kα. A typed k takes L lines.
        XCTAssertEqual(o.possible.map(\.role), [.fitOnly, .quantify])
        XCTAssertEqual(EDXCompute.outcome(of: r, settings: settings, axis: axis, computedK: false, regionName: "R").possible.first?.role, .quantify)
        XCTAssertEqual(o.uncorroborated.count, 1, "the note stays")

        let listed = FitSettings.standard(elements: ["Mg"], axis: axis, resolutionMnKaEV: 130, beamEnergy: 200)
        XCTAssertEqual(EDXCompute.outcome(of: r, settings: listed, axis: axis, computedK: true, regionName: "R").possible.map(\.symbol), ["Au"],
                       "a listed element is not offered")

        let phase = EDXCompute.AutoIDOutcome(region: "beta''", suggestions: [EDXCompute.Suggestion(symbol: "Mg", role: .quantify, reason: "6.1 \u{00D7} L_D")],
                                             suspects: [], excesses: [], notes: [])
        let both = o.adding(phase)
        XCTAssertEqual(both.suggestions.map(\.symbol), ["Al", "Mg"])
        XCTAssertEqual(both.possible.map(\.symbol), ["Au"], "Mg found in a phase: a suggestion, no longer a near miss")
    }

    /// One peak is offered once (EMSuiteUI#255, the YAlO₃ spectrum's grid peaks): Au found by its Lα at 9.713 keV (unconfirmable, its K line past the
    /// range) and Pt, a weaker near miss by Lα 9.442 keV under the same peak, 271 eV away (within 2 FWHM(E), 321 eV at 130 eV Mn Kα). "Also possible"
    /// offers Au and not Pt; Au stays in the uncorroborated note and is never added. Red under: the old rule (Pt offered, Au not).
    func testAnUnconfirmableLFindIsOfferedAndItsWeakerNeighbourIsNot() {
        func candidate(_ el: String, _ group: String, _ e: Double, net: Double, reason: String?, unconfirmable: Bool = false) -> ElementCandidate {
            ElementCandidate(element: el, group: group, energyKeV: e, net: net, sigma: 60, sigmaZero: 51.5, criticalLevel: 84.7, detectionLimit: 172,
                             conflicts: [], suggestedRole: .quantify, holeRegionNote: nil, misfit: 1, possibleReason: reason, unconfirmable: unconfirmable)
        }
        let al = candidate("Al", "Al_Ka", 1.486, net: 26_000, reason: nil)
        let au = candidate("Au", "Au_La", 9.713, net: 1014, reason: "Found by its L\u{03B1} alone.", unconfirmable: true)
        let pt = candidate("Pt", "Pt_La", 9.442, net: 160, reason: "Adding it improves the fit by 40, below the 100 a new line needs.")
        let mg = candidate("Mg", "Mg_Ka", 1.254, net: 544.1, reason: "Adding it improves the fit by 81, below the 100 a new line needs.")
        let r = ProposalResult(candidates: [al, pt, mg, au], sumPeaks: [], refused: [], currie: .standard, notes: [], passes: 1, settled: true)
        XCTAssertTrue(r.possible.contains { $0.element == "Pt" }, "setup: the kit lists Pt as possible")
        let axis = EnergyAxis(offset: 0, scale: 0.01, size: 2000)
        let settings = FitSettings.standard(elements: [], axis: axis, resolutionMnKaEV: 130, beamEnergy: 200)
        let o = EDXCompute.outcome(of: r, settings: settings, axis: axis, computedK: true, regionName: "Whole map")
        XCTAssertEqual(o.suggestions.map(\.symbol), ["Al"], "Auto ID never adds an unconfirmable find")
        XCTAssertEqual(o.possible.map(\.symbol), ["Au", "Mg"], "Pt sits under Au's peak and is weaker: not offered twice")
        XCTAssertTrue(o.possible[0].reason.hasPrefix("unconfirmed, fit only (no computed k for L/M lines), by Au L"), o.possible[0].reason)
        XCTAssertTrue(o.uncorroborated.first?.hasPrefix("Au by") == true, "\(o.uncorroborated)")
    }

    /// The compute cache is bounded and least-recently-used first: past the budget the oldest map goes, a read keeps a map, the newest is
    /// kept even alone past the budget; spectra past their limit go the same way (EMSuiteUI#125). Red under: the unbounded dictionaries.
    func testTheComputeCacheKeepsItsBudgetLeastRecentlyUsedFirst() {
        let cache = EDXComputeCache(mapByteBudget: 2 * 4 * 8, spectrumLimit: 2)   // two maps of four pixels
        let m: [Double] = [1, 2, 3, 4]
        cache.setMap(m, "a"); cache.setMap(m, "b")
        XCTAssertNotNil(cache.map("a"), "a read is a use: b is now the oldest")
        cache.setMap(m, "c")
        XCTAssertEqual(cache.mapKeys, ["a", "c"])
        XCTAssertNil(cache.map("b"))
        cache.setMap([Double](repeating: 0, count: 100), "big")
        XCTAssertEqual(cache.mapKeys, ["big"], "the newest is kept alone past the budget")
        cache.setSpectrum([1], "r1"); cache.setSpectrum([2], "r2"); cache.setSpectrum([3], "r3")
        XCTAssertEqual(cache.spectrumKeys, ["r2", "r3"])
        XCTAssertNil(cache.spectrum("r1"))
    }

    /// Closing the room lets the file's cached maps and spectra go with it (EMSuiteUI#125). Red under: `close()` keeping the cache.
    @MainActor func testClosingTheRoomLetsTheCacheGo() async {
        let session = await openRoom()
        XCTAssertFalse(session.computeCache.spectrumKeys.isEmpty, "setup: the open summed the whole map")
        session.close()
        XCTAssertTrue(session.computeCache.spectrumKeys.isEmpty)
        XCTAssertTrue(session.computeCache.mapKeys.isEmpty)
    }

    /// The windows come back with their maps even when the cache cannot keep them all: what is returned is what was read or summed, never a
    /// second read of a cache that dropped one meanwhile. Red under: the maps read back from a cache too small for them.
    @MainActor func testTheWindowsKeepTheirMapsWhenTheCacheIsSmall() async throws {
        let session = await openRoom()
        let source = try XCTUnwrap(session.source)
        let picks = session.picks
        XCTAssertGreaterThan(picks.count, 1, "setup: Auto ID picked several elements")
        let tiny = EDXComputeCache(mapByteBudget: 1, spectrumLimit: 1)
        let w = EDXCompute.windows(source: source, spectrum: session.spectrumCounts, picks: picks, cache: tiny)
        XCTAssertEqual(w.maps.count, w.windows.count)
        for (window, map) in zip(w.windows, w.maps) where window.window != nil { XCTAssertNotNil(map, window.element) }
        XCTAssertEqual(tiny.mapKeys.count, 1, "the cache kept only the newest")
    }

    func testTheFittedCurveIsCutToTheFitRange() {
        let plot = EDXPlot(energyStart: 1, energyStep: 0.5, data: Array(repeating: 0, count: 10), model: (0..<10).map(Double.init), fitChannels: 5..<9)
        let part = plot.fitted(plot.model)
        XCTAssertEqual(part.values, [5, 6, 7, 8])
        XCTAssertEqual(part.start, 3.5, accuracy: 1e-12)
        XCTAssertTrue(plot.fitted([1, 2]).values.isEmpty, "a curve shorter than the range")
    }
}

/// The reads of a test host, held at a gate until the test releases them; each step is told to the test in words.
private nonisolated final class OpenGates: @unchecked Sendable {
    let releaseOld = DispatchSemaphore(value: 0)
    let releaseNew = DispatchSemaphore(value: 0)
    let heard: AsyncStream<String>
    private let tell: AsyncStream<String>.Continuation

    init() { (heard, tell) = AsyncStream.makeStream(of: String.self) }

    func say(_ step: String) { tell.yield(step) }
}
