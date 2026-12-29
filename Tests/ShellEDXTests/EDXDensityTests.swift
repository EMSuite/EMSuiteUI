//
//  EDXDensityTests.swift
//  Role: the typed density of the absorption correction in the EDS room (EMSuiteUI#380), on a planted oxide. The numbers of the correction are
//        SpectroKit's (TypedDensityTests there, against exSpy); here is that the typed number reaches the fit, the maps, the export and the kept
//        work, and that the room says which density was taken.
//

import XCTest
import SpectroCore
import SpectroEDX
@testable import ShellEDXModel
@testable import ShellSpectroscopy

nonisolated final class EDXDensityTests: XCTestCase {
    /// Two pixels of a noise-free Mg-O spectrum on a low background, with a detector the correction can use.
    private static func oxide(_ path: String = "/data/MgO.emd") -> LoadedSpectrumImage {
        let channels = 1024, offset = -0.2, scale = 0.01, sigma = 0.035
        let counts: [UInt32] = (0 ..< channels).map { channel in
            let energy = offset + Double(channel) * scale
            guard energy > 0.1 else { return 0 }
            let lines = [(0.525, 60_000.0), (1.254, 100_000.0)].reduce(0.0) { sum, line in
                let away = (energy - line.0) / sigma
                return sum + line.1 * scale / (sigma * (2 * Double.pi).squareRoot()) * exp(-away * away / 2)
            }
            return UInt32((lines + 60 * exp(-energy / 4)).rounded())
        }
        var meta = SpectrumImageMetadata(fileName: "MgO.emd", filePath: path, scanWidth: 2, scanHeight: 1, channelCount: channels,
                                         energyOffsetEV: offset * 1000, energyDispersionEV: scale * 1000)
        meta.origin = .veloxEMD
        meta.beamEnergyKeV = 200
        meta.alphaTiltDegrees = 0; meta.betaTiltDegrees = 0
        meta.detectors = [45.0, 135, 225, 315].enumerated().map {
            SpectrumDetectorSegment(name: "Segment \($0.offset + 1)", azimuthDegrees: $0.element, elevationDegrees: 18, solidAngle: 0.2)
        }
        return LoadedSpectrumImage(image: DenseSpectrumImage(ny: 1, nx: 2, channels: channels, counts: counts + counts), metadata: meta,
                                   energyAxis: EnergyAxis(offset: offset, scale: scale, size: channels), scanImage: [10, 20])
    }

    /// Mg and O fitted in a film of 100 nm, without a density.
    @MainActor private func openRoom() async throws -> EDXSession {
        let session = EDXSession(host: .test)
        await session.bind(Self.oxide()).value
        await session.settled()
        for pick in session.picks where !["Mg", "O"].contains(pick.symbol) { session.toggle(pick.symbol) }
        for symbol in ["Mg", "O"] where !session.picks.contains(where: { $0.symbol == symbol }) { session.toggle(symbol) }
        session.changeMethod { $0.thickness = .init(nanometres: 100, sigmaNanometres: 0) }
        await session.quantify()?.value
        await session.settled()
        return session
    }

    @MainActor private func oxygen(_ session: EDXSession) throws -> Double {
        try XCTUnwrap(session.fit?.rows.first { $0.element == "O" }?.atomicPercent, session.fitFailure ?? "no at%")
    }

    /// The kit's warning asks for the density; once it is typed the warning goes, the correction grows and the room says which density was taken.
    @MainActor func testTheWarningGoesOnceADensityIsTyped() async throws {
        let session = try await openRoom()
        var fit = try XCTUnwrap(session.fit, session.fitFailure ?? "no fit")
        let warning = try XCTUnwrap(EDXRoomFormat.densityCaveat(fit), "\(fit.absorption) \(fit.warnings)")
        XCTAssertTrue(fit.warnings.contains(warning))
        XCTAssertNil(EDXRoomFormat.absorptionCaveat(fit), "the correction itself was applied")
        let mean = try XCTUnwrap(fit.absorptionDensity)
        XCTAssertEqual(mean.source, .meanOfElements)
        XCTAssertLessThan(mean.gPerCm3, 1.74, "O as a gas pulls the mean below Mg's own density")
        let taken = Num.sig(mean.gPerCm3, 3, locale: Locale(identifier: "de_DE"))
        XCTAssertEqual(EDXRoomFormat.densityUsed(fit, locale: Locale(identifier: "de_DE")), "\(taken) g/cm³ from the elements")
        XCTAssertEqual(EDXRoomFormat.shortDensityCaveat(fit, locale: Locale(identifier: "de_DE")), "Density not typed, using \(taken) g/cm³")
        let before = try oxygen(session)

        session.changeMethod { $0.densityGPerCm3 = 3.58 }
        await session.settled()
        fit = try XCTUnwrap(session.fit, session.fitFailure ?? "no fit")
        XCTAssertNil(EDXRoomFormat.densityCaveat(fit)); XCTAssertNil(EDXRoomFormat.shortDensityCaveat(fit))
        XCTAssertFalse(fit.warnings.contains { $0.contains("density") }, "\(fit.warnings)")
        XCTAssertEqual(EDXRoomFormat.densityUsed(fit, locale: Locale(identifier: "de_DE")), "3,58 g/cm³ typed")
        XCTAssertGreaterThan(try oxygen(session), before, "O is absorbed most, so more of it comes back")
        XCTAssertTrue(try XCTUnwrap(session.resultsCSV).contains("density 3.58 g/cm³ (typed)"), "the export states it")
        XCTAssertEqual(fit.method.densityGPerCm3, 3.58)
        fit.abundanceRefusal = "no k-factor"
        XCTAssertNil(EDXRoomFormat.densityUsed(fit), "without an at% nothing was corrected")

        session.changeMethod { $0.densityGPerCm3 = nil }
        await session.settled()
        XCTAssertEqual(try oxygen(session), before, "cleared: the elements' mean again")
    }

    /// The bottom line has room for one caveat: where the fit misses its spectrum (this planted one, by more than its noise) it is that, not the
    /// absorption. It hangs on the fit's numbers: red under the room looking for the kit's words, which SpectroKit#176 changed.
    @MainActor func testAFitThatMissesTheSpectrumSaysSoFirst() async throws {
        let session = try await openRoom()
        session.changeMethod { $0.thickness = nil }
        await session.settled()
        let fit = try XCTUnwrap(session.fit, session.fitFailure ?? "no fit")
        XCTAssertTrue(fit.rows.contains { $0.misfitFactor > 1.2 })
        XCTAssertNotNil(EDXRoomFormat.absorptionCaveat(fit))
        let misfit = try XCTUnwrap(EDXRoomFormat.misfitCaveat(fit), "\(fit.warnings)")
        XCTAssertEqual(EDXRoomFormat.caveat(of: fit), misfit, "the line under the results names the same one")
        XCTAssertTrue(fit.warnings.contains(misfit), "SpectroKit's warning changed, mend EDXRoomFormat.misfitCaveat(_:): \(fit.warnings)")
        let notes = EDXRoomFormat.notes(of: fit)
        XCTAssertEqual(notes.first, misfit)
        XCTAssertTrue(notes.contains(try XCTUnwrap(EDXRoomFormat.absorptionCaveat(fit))), "the second warning is still to be read: \(notes)")
        XCTAssertEqual(Set(notes).count, notes.count, "each once: \(notes)")
        let bad = fit.rows.filter { $0.misfitFactor >= 1.2 }.map(\.element).joined(separator: ", ")
        XCTAssertEqual(EDXRoomFormat.shortCaveat(of: fit), "Poor fit, affects \(bad)")
        XCTAssertEqual(EDXRoomFormat.sentenceCaveat(of: fit), "the fit misses the spectrum by more than its noise, which concerns \(bad): "
            + "the values can be off by more than their σ", "without the advice")
        var local = fit
        local.warnings = ["the σ is larger than counting alone gives (Mg 1.3 times) because the fit misses the spectrum around this line by more than its noise"]
        XCTAssertEqual(EDXRoomFormat.shortCaveat(of: local), "Poor fit around \(bad)", "no contradiction to a good number for the whole fit")
        XCTAssertEqual(EDXRoomFormat.sentenceCaveat(of: local), "the fit misses the spectrum around \(bad) by more than its noise: "
            + "the values can be off by more than their σ")
        var good = fit
        for i in good.rows.indices { good.rows[i].misfitFactor = 1.19 }
        XCTAssertNil(EDXRoomFormat.misfitCaveat(good))
        XCTAssertEqual(EDXRoomFormat.sentenceCaveat(of: good), EDXRoomFormat.absorptionCaveat(good), "then the next doubt")
    }

    /// A corrected fit whose only doubt is a line nobody listed: the sentence and the line under the results both say so, and the notes say it once.
    @MainActor func testUnlistedLinesAreNamedInBothPlaces() async throws {
        let session = try await openRoom()
        session.changeMethod { $0.densityGPerCm3 = 3.58 }
        await session.settled()
        var fit = try XCTUnwrap(session.fit, session.fitFailure ?? "no fit")
        for i in fit.rows.indices { fit.rows[i].misfitFactor = 1 }
        fit.warnings = []; fit.unlistedCheck = nil; fit.abundanceCaveat = "unlisted-line check running"
        XCTAssertNil(EDXRoomFormat.caveat(of: fit), "a check that runs is no caveat")
        XCTAssertNil(EDXRoomFormat.shortCaveat(of: fit))

        let words = "assumes the listed elements only; unlisted: Cu (net 900)"
        fit.unlistedCheck = .init(candidates: [.init(element: "Cu", group: "Cu_Ka", net: 900, detectionLimit: 300, sumPeakQuestion: false)], moves: [])
        fit.abundanceCaveat = words
        XCTAssertEqual(EDXRoomFormat.caveat(of: fit), "the at% " + words)
        XCTAssertEqual(EDXRoomFormat.sentenceCaveat(of: fit), "the at% " + words)
        XCTAssertEqual(EDXRoomFormat.shortCaveat(of: fit), "Unlisted lines: Cu")
        XCTAssertEqual(EDXRoomFormat.notes(of: fit), ["the at% " + words])

        fit.unlistedCheck = .init(candidates: [.init(element: "Lu", group: "Lu_Ma", net: 900, detectionLimit: 300, sumPeakQuestion: false, besideLine: "Al Kα")], moves: [])
        XCTAssertEqual(EDXRoomFormat.shortCaveat(of: fit), "Unexplained excess in the spectrum", "beside a listed line it is no element")
        XCTAssertNil(EDXRoomFormat.cleanCheck(fit), "what was found stands among the notes, not again below them")

        fit.unlistedCheck = .failed("the proposer has no axis"); fit.abundanceCaveat = nil
        XCTAssertEqual(EDXRoomFormat.shortCaveat(of: fit), "Unlisted lines not checked", "a check that could not run is said in sight")
        XCTAssertEqual(EDXRoomFormat.notes(of: fit), ["Unlisted lines: not checked (the proposer has no axis)"], "and it counts as a note")
        XCTAssertNil(EDXRoomFormat.cleanCheck(fit))

        // An SEM spectrum has no at% to doubt, but a missing element changes its line intensities too.
        fit.unlistedCheck = .init(candidates: [.init(element: "Cu", group: "Cu_Ka", net: 900, detectionLimit: 300, sumPeakQuestion: false)], moves: [])
        fit.abundanceCaveat = words
        let sem = EDXSession.shown(fit, intensitiesOnly: "SEM")
        XCTAssertTrue(EDXRoomFormat.notes(of: sem).contains("Unlisted lines found: Cu"), "\(EDXRoomFormat.notes(of: sem))")
        XCTAssertEqual(EDXRoomFormat.shortCaveat(of: sem), "Unlisted lines: Cu")
        var refused = fit
        refused.abundanceRefusal = "no k-factor for Mg"
        XCTAssertFalse(refused.hasAbundance)
        XCTAssertEqual(EDXRoomFormat.shortCaveat(of: refused), "Unlisted lines: Cu", "also where a missing factor leaves no at%")
        XCTAssertTrue(EDXRoomFormat.notes(of: refused).contains("the fit " + words), "\(EDXRoomFormat.notes(of: refused))")
        fit.abundanceCaveat = nil

        fit.unlistedCheck = .init(candidates: [], moves: [])
        XCTAssertNil(EDXRoomFormat.caveat(of: fit))
        XCTAssertEqual(EDXRoomFormat.notes(of: fit), [])
        XCTAssertEqual(EDXRoomFormat.cleanCheck(fit), "Unlisted lines: none at or above L_D")
    }

    /// The density is the fit's own number (SpectroKit#172); its warning is still the kit's sentence, which the notes would say twice if the room
    /// no longer found it.
    @MainActor func testTheDensityComesFromTheFitAndItsWarningOnce() async throws {
        let session = try await openRoom()
        for typed in [nil, 3.58] as [Double?] {
            session.changeMethod { $0.densityGPerCm3 = typed }
            await session.settled()
            let fit = try XCTUnwrap(session.fit, session.fitFailure ?? "no fit")
            XCTAssertEqual(fit.absorptionDensity?.source, typed == nil ? .meanOfElements : .typed)
            if let typed { XCTAssertEqual(fit.absorptionDensity?.gPerCm3, typed) }
            let caveat = EDXRoomFormat.densityCaveat(fit)
            XCTAssertEqual(caveat == nil, typed != nil)
            XCTAssertTrue(caveat.map(fit.warnings.contains) ?? true, "SpectroKit's warning changed, mend EDXRoomFormat.densityCaveat(_:): \(fit.warnings)")
            XCTAssertEqual(EDXRoomFormat.notes(of: fit).count { $0.contains("specimen's density") }, typed == nil ? 1 : 0)
            var reworded = fit
            reworded.warnings = []
            XCTAssertEqual(EDXRoomFormat.densityCaveat(reworded) == nil, typed != nil, "other words in the kit never hide the doubt")
        }
    }

    /// The maps take the density of the results, and their footer says so.
    @MainActor func testTheMapsTakeTheTypedDensity() async throws {
        let session = try await openRoom()
        session.setMapMode(.atomic)
        await session.settled()
        func oxygenMap() throws -> Double {
            let maps = try XCTUnwrap(session.quantMaps)
            return maps.atomicPercent[try XCTUnwrap(maps.elements.firstIndex(of: "O"))][0]
        }
        let before = try oxygenMap()
        XCTAssertTrue(try XCTUnwrap(session.shownTiles.first?.footer).contains("density: weight mean of each pixel's elements"))
        session.changeMethod { $0.densityGPerCm3 = 3.58 }
        await session.settled()
        XCTAssertTrue(try XCTUnwrap(session.shownTiles.first?.footer).contains("density 3.58 g/cm³ (typed)"))
        XCTAssertGreaterThan(try oxygenMap(), before)
        session.setMapMode(.massThickness)
        XCTAssertTrue(try XCTUnwrap(session.shownTiles.first?.footer).contains("(typed), so the same in every pixel"))
    }

    /// Zeta factors and cross sections measure the mass thickness, and a density needs a thickness: elsewhere the kit refuses it, for every map.
    func testTheDensityGoesOnlyWhereTheKitTakesIt() throws {
        var method = QuantificationMethod()
        method.densityGPerCm3 = 3.58
        method.kFactorSource = .typed; method.kSource = "test"; method.kDate = "2026"
        method.typedK = [.init(element: "Mg", k: 1), .init(element: "O", k: 1)]
        let energies = ["Mg": 1.254, "O": 0.525], metadata = Self.oxide().metadata
        func density(_ mapMethod: EDXMapMethod) throws -> Double? {
            var dose = EDXDoseInputs()
            dose.zeta = ["Mg": 100, "O": 200]; dose.sectionsBarn = ["Mg": 100, "O": 50]; dose.source = "test"
            dose.beamCurrentNA = 1; dose.liveTimeSeconds = 1; dose.probeAreaNm2 = 1
            return try EDXQuantMaps.prepare(method: method, mapMethod: mapMethod, dose: dose, symbols: ["Mg", "O"], lineEnergies: energies,
                                            metadata: metadata).setup.densityGPerCm3
        }
        XCTAssertNil(try density(.cliffLorimer), "no thickness")
        method.thickness = .init(nanometres: 100, sigmaNanometres: 0)
        XCTAssertEqual(try density(.cliffLorimer), 3.58)
        XCTAssertNil(try density(.zeta)); XCTAssertNil(try density(.crossSection))
        method.absorptionCorrection = false
        XCTAssertNil(try density(.cliffLorimer), "nothing is corrected")
    }

    /// Thickness and density belong to the specimen: another file starts without them, the same file opened again keeps them.
    @MainActor func testAnotherFileStartsWithoutTheSpecimensNumbers() async throws {
        let session = try await openRoom()
        session.changeMethod { $0.densityGPerCm3 = 3.58 }
        await session.bind(Self.oxide()).value
        XCTAssertEqual(session.method.densityGPerCm3, 3.58)
        XCTAssertEqual(session.method.thickness?.nanometres, 100)
        await session.bind(Self.oxide("/data/another.emd")).value
        XCTAssertNil(session.method.densityGPerCm3)
        XCTAssertNil(session.method.thickness)

        session.changeMethod { $0.densityGPerCm3 = 3.58 }
        session.close()
        await session.bind(Self.oxide("/data/third.emd")).value
        XCTAssertNil(session.method.densityGPerCm3, "also when the old file was closed first")
    }

    func testADensityNoSpecimenHasIsRefused() {
        XCTAssertEqual(EDXRoomFormat.density(entered: 3.58).gPerCm3, 3.58)
        for v in [0, -1, Double.nan] { XCTAssertNil(EDXRoomFormat.density(entered: v).gPerCm3); XCTAssertNil(EDXRoomFormat.density(entered: v).refusal) }
        let slip = EDXRoomFormat.density(entered: 3580)
        XCTAssertNil(slip.gPerCm3)
        XCTAssertNotNil(slip.refusal)
    }

    /// Kept with the file, and a density typed before the kept work arrives is not lost to it.
    @MainActor func testTheDensityIsKeptWithTheWork() async throws {
        let first = try await openRoom()
        let without = try XCTUnwrap(first.work)
        first.changeMethod { $0.densityGPerCm3 = 3.58 }
        await first.settled()
        let restored = EDXSession(host: .test)
        await restored.bind(Self.oxide(), restoring: first.work).value
        await restored.settled()
        XCTAssertEqual(restored.method.densityGPerCm3, 3.58)

        let image = Self.oxide(), late = EDXSession(host: .test)
        await late.bind(image).value
        await late.settled()
        late.changeMethod { $0.densityGPerCm3 = 3.6 }
        XCTAssertTrue(late.complete(from: without, on: image))
        await late.settled()
        XCTAssertEqual(late.method.thickness?.nanometres, 100, "the kept work's")
        XCTAssertEqual(late.method.densityGPerCm3, 3.6, "typed since the file opened")
    }
}
