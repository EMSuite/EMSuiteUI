//
//  EDXRoomSnapshotTests.swift
//  Pictures of the EDS room with an image in it: on the Mac as its window shows it, on iPad (`<name>.ipad.<appearance>.png`) held both
//  ways, in a narrow window and with the largest text. The image is made here: an aluminium foil, thicker to the right, with precipitates
//  that hold magnesium and silicon (and oxygen where the density is shown), from the planted spectrum of EDXSessionTests with counting noise of a fixed seed.
//  Compared only where SNAPSHOTS=1 is set.
//

import Foundation
import ShellInspector
import ShellSnapshotTesting
import SpectroCore
import SpectroEDX
import SwiftUI
import XCTest
@testable import ShellEDXModel
@testable import ShellSpectroscopy

nonisolated final class EDXRoomSnapshotTests: XCTestCase {

    // MARK: The image

    private static let width = 64, height = 48, channels = 1152

    /// Precipitates in scan pixels: centre and radius.
    private static let precipitates: [(x: Double, y: Double, r: Double)] = [(14, 12, 5), (40, 9, 3.5), (27, 27, 7), (52, 33, 5.5), (10, 39, 4), (38, 42, 3)]

    /// With `oxide` the particles hold oxygen too, and the file gives the detector and the tilt that the absorption correction needs.
    static func image(oxide: Bool = false) -> LoadedSpectrumImage {
        let p = EDXSessionTests.planted
        var foil = [Double](repeating: 0, count: channels), particle = foil
        for channel in p.axis.first_channel ..< channels { foil[channel] = Double(p.counts[channel - p.axis.first_channel]) / 4000 }
        // Each element's Kα and Kβ, as strong to each other as the fit has them.
        let lines = ([("Mg", 60.0), ("Si", 45.0)] + (oxide ? [("O", 90.0)] : [])).flatMap { symbol, counts in
            ["Ka", "Kb"].compactMap { XRayLines.line("\(symbol)_\($0)") }.map { (energy: $0.energy, counts: counts * $0.weight) }
        }
        for (energy, counts) in lines {
            // As wide as this detector's lines are at that energy.
            let width = (XRayLines.fwhm(resolutionMnKaEV: ElementWindows.defaultResolutionMnKaEV, atEnergy: energy) ?? 0.08) / 2.3548
            for channel in 0 ..< channels {
                let away = (p.axis.offset_keV + Double(channel) * p.axis.scale_keV - energy) / width
                particle[channel] += counts * p.axis.scale_keV / (width * (2 * Double.pi).squareRoot()) * exp(-away * away / 2)
            }
        }
        var seed: UInt64 = 20_261_228
        func random() -> Double {   // SplitMix64, so the noise is the same everywhere
            seed &+= 0x9E37_79B9_7F4A_7C15
            var z = seed
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
        }
        func poisson(_ mean: Double) -> UInt32 {
            let limit = exp(-mean)
            var product = random(), count: UInt32 = 0
            while product > limit { product *= random(); count += 1 }
            return count
        }
        var counts: [UInt32] = [], survey: [Float] = []
        counts.reserveCapacity(width * height * channels)
        for y in 0 ..< height {
            for x in 0 ..< width {
                let share = precipitates.map { 1 / (1 + exp(2 * (hypot(Double(x) - $0.x, Double(y) - $0.y) - $0.r))) }.max() ?? 0
                let thickness = 0.7 + 0.6 * Double(x) / Double(width)
                for channel in 0 ..< channels {
                    let mean = thickness * (foil[channel] * (1 - 0.6 * share) + particle[channel] * share)
                    counts.append(mean > 0 ? poisson(mean) : 0)
                }
                survey.append(Float(thickness * (1 - 0.25 * share)))
            }
        }
        var meta = SpectrumImageMetadata(fileName: "Al-Mg-Si precipitates.emd", filePath: "/data/Al-Mg-Si precipitates.emd", scanWidth: width, scanHeight: height,
                                         channelCount: channels, energyOffsetEV: p.axis.offset_keV * 1000, energyDispersionEV: p.axis.scale_keV * 1000)
        meta.origin = .veloxEMD
        meta.beamEnergyKeV = 200
        meta.scanPixelSize = 1.2; meta.scanPixelUnit = "nm"
        if oxide {
            meta.alphaTiltDegrees = 0; meta.betaTiltDegrees = 0
            meta.detectors = [45.0, 135, 225, 315].enumerated().map {
                SpectrumDetectorSegment(name: "Segment \($0.offset + 1)", azimuthDegrees: $0.element, elevationDegrees: 18, solidAngle: 0.2)
            }
        }
        return LoadedSpectrumImage(image: DenseSpectrumImage(ny: height, nx: width, channels: channels, counts: counts), metadata: meta,
                                   energyAxis: EnergyAxis(offset: p.axis.offset_keV, scale: p.axis.scale_keV, size: channels), scanImage: survey)
    }

    // MARK: The room

    /// The image open with its elements found, a region round the largest precipitate and the fit of it.
    @MainActor func openRoom(oxide: Bool = false) async -> EDXSession {
        let session = EDXSession(host: .test)
        await session.bind(Self.image(oxide: oxide)).value
        await session.settled()
        if oxide {
            for symbol in ["O", "Mg", "Al", "Si"] where !session.picks.contains(where: { $0.symbol == symbol }) { session.toggle(symbol) }
            session.changeMethod { $0.thickness = .init(nanometres: 100, sigmaNanometres: 0) }
        }
        session.drawEllipse(PixelRect(x0: 19, y0: 19, x1: 35, y1: 35))
        await session.quantify()?.value
        await session.settled()
        return session
    }

    @MainActor private func check<V: View>(_ name: String, _ view: V, size: CGSize, file: StaticString = #filePath, line: UInt = #line) async {
        for appearance in SnapshotAppearance.allCases {
            // The maps are made in tasks of the view.
            let result = await Snapshot.verify(view, named: name, size: size, appearance: appearance, settling: 1, testFile: file)
            if let failure = result.failure { XCTFail(failure, file: file, line: line) }
        }
    }

    @MainActor func testTheRoom() async throws {
        try XCTSkipUnless(Snapshot.isEnabled, "snapshots are compared only where SNAPSHOTS=1 is set")
        let session = await openRoom(), state = EDXRoomState()
        let room = EDXRoom(session: session, state: state, actions: EDXRoomActions(report: { _ in }, present: { _ in }), openExtensions: ["emd"])
        #if os(macOS)
        await check("room", room, size: CGSize(width: 1100, height: 800))
        // The centre of a window 1389 and one 1280 pt wide, sidebar and settings open: the mix at 500 pt or more, no column cut off.
        await check("room-1389", room, size: CGSize(width: 835, height: 780))
        await check("room-1280", room, size: CGSize(width: 726, height: 700))
        #else
        await check("room-landscape", room, size: CGSize(width: 1080, height: 860))
        // A pixel and an energy read by a tap.
        state.probe(x: 27, y: 27)
        state.energyCursor = 1.74
        await check("room-read", room, size: CGSize(width: 1080, height: 860))
        await check("room-portrait", room, size: CGSize(width: 820, height: 1060))
        await check("room-narrow", room, size: CGSize(width: 480, height: 860))
        state.showsEachMap = true
        await check("room-each-map", room, size: CGSize(width: 820, height: 1060))
        state.showsEachMap = false
        await check("room-largest-text", room.dynamicTypeSize(.accessibility5), size: CGSize(width: 820, height: 1060))
        await check("room-narrow-largest-text", room.dynamicTypeSize(.accessibility5), size: CGSize(width: 375, height: 860))
        #endif
    }

    /// An oxide in a film of known thickness: first without a density, which the line under the results says, then with one typed.
    @MainActor func testAnOxideWithAndWithoutADensity() async throws {
        try XCTSkipUnless(Snapshot.isEnabled, "snapshots are compared only where SNAPSHOTS=1 is set")
        let session = await openRoom(oxide: true)
        let fit = try XCTUnwrap(session.fit)
        XCTAssertNotNil(EDXRoomFormat.densityCaveat(fit))
        XCTAssertEqual(EDXRoomFormat.caveat(of: fit), EDXRoomFormat.densityCaveat(fit), "the picture is of this caveat")
        let actions = EDXRoomActions(report: { _ in }, present: { _ in })
        #if os(macOS)
        let size = CGSize(width: 835, height: 780)
        #else
        let size = CGSize(width: 820, height: 1060)
        #endif
        await check("density-missing", EDXRoom(session: session, state: EDXRoomState(), actions: actions, openExtensions: ["emd"]), size: size)
        session.changeMethod { $0.densityGPerCm3 = 3.6 }
        await session.settled()
        XCTAssertEqual(session.fit.flatMap { EDXRoomFormat.density(of: $0) }?.isTyped, true)
        await check("density-typed", EDXRoom(session: session, state: EDXRoomState(), actions: actions, openExtensions: ["emd"]), size: size)
        await checkSettings("density-settings", session)
    }

    /// Four elements and two regions before Quantify, the most columns the table has: none is cut off, whatever the width.
    @MainActor func testManyColumns() async throws {
        try XCTSkipUnless(Snapshot.isEnabled, "snapshots are compared only where SNAPSHOTS=1 is set")
        var rows = (await openRoom(oxide: true)).pinRows
        XCTAssertEqual(rows.first?.elements.count, 4)
        rows = [("Region 1", 208), ("Region 2", 154)].map { name, pixels in
            EDXPins.Row(pin: EDXPin(name: name, region: .wholeMap, number: name == "Region 1" ? 1 : 2), pixels: pixels, counts: 145_213, elements: rows[0].elements,
                        net: [18_928, 9_617, 126_704, 7_345], weightPercent: [21.4, 13.2, 58.1, 7.3], atomicPercent: [31.2, 12.7, 50.0, 6.1])
        }
        let table = EDXRegionTable(regions: EDXRegionRows(rows, resultsOf: nil, hasFit: false))
        for width in [700, 400, 300] { await check("regions-\(width)", table, size: CGSize(width: width, height: 420)) }
    }

    /// Two regions kept: they are compared by at%, and the only net counts on screen are the fit's.
    @MainActor func testTwoRegions() async throws {
        try XCTSkipUnless(Snapshot.isEnabled, "snapshots are compared only where SNAPSHOTS=1 is set")
        let session = await openRoom()
        session.drawEllipse(PixelRect(x0: 45, y0: 26, x1: 59, y1: 40))
        await session.settled()
        XCTAssertEqual(session.pinRows.count, 2)
        let room = EDXRoom(session: session, state: EDXRoomState(), actions: EDXRoomActions(report: { _ in }, present: { _ in }), openExtensions: ["emd"])
        #if os(macOS)
        await check("room-regions", room, size: CGSize(width: 835, height: 780))
        await check("room-regions-1280", room, size: CGSize(width: 726, height: 700))
        // The least width the results' pane takes: the regions beside each other, their at% in sight.
        await check("results-narrow", EDXResults(session: session), size: CGSize(width: 300, height: 320))
        #else
        await check("room-regions", room, size: CGSize(width: 820, height: 1060))
        #endif
    }

    /// A fitted element without at% (Pb: its Kα lies past the spectrum) is named under the results with the reason; beside a second region the Mac's line is
    /// short and the reason is in the notes (Electron-Microscopy-Studio#1466).
    @MainActor func testAnElementWithoutAtPercent() async throws {
        try XCTSkipUnless(Snapshot.isEnabled, "snapshots are compared only where SNAPSHOTS=1 is set")
        let session = await openRoom()
        session.toggle("Pb")
        session.setRole(.fitOnly, of: "Pb")
        await session.settled()
        XCTAssertEqual(session.notQuantified.map(\.symbol), ["Pb"], "the picture is of this line")
        XCTAssertFalse(session.fit?.rows.contains { $0.element == "Pb" } ?? true)
        let results = EDXResults(session: session)
        #if os(macOS)
        await check("not-quantified", results, size: CGSize(width: 300, height: 320))
        #else
        await check("not-quantified", results, size: CGSize(width: 400, height: 480))
        await check("not-quantified-largest-text", results.dynamicTypeSize(.accessibility5), size: CGSize(width: 400, height: 1400))
        #endif
        session.drawEllipse(PixelRect(x0: 45, y0: 26, x1: 59, y1: 40))
        await session.settled()
        XCTAssertEqual(session.pinRows.count, 2)
        await check("not-quantified-regions", results, size: CGSize(width: 400, height: 480))
    }

    #if !os(macOS)
    /// The room's public parts laid out by somebody else, as the iPad's window does: no pane, no tool strip, no hint of the room's own.
    @MainActor func testTheRoomFromItsParts() async throws {
        try XCTSkipUnless(Snapshot.isEnabled, "snapshots are compared only where SNAPSHOTS=1 is set")
        let session = await openRoom(), state = EDXRoomState()
        let actions = EDXRoomActions(report: { _ in }, present: { _ in })
        let parts = VStack(spacing: 0) {
            EDXMixElements(session: session, state: state)
            EDXMixPicture(session: session, state: state, actions: actions).frame(height: 420)
            EDXSpectrumPicture(session: session, state: state, showsHeader: false).frame(height: 240)
            Text(state.sentence(for: session).title).font(.headline).padding(.top)
            Text(state.sentence(for: session).detail ?? "").padding([.horizontal, .bottom])
            EDXResults(session: session)
        }
        .edxRoomLife(session: session, state: state, actions: actions, openExtensions: ["emd"])
        await check("room-parts", parts, size: CGSize(width: 820, height: 1060))
    }
    #endif

    /// The exported figure of the wt% maps: a scale under every map, and how all of them were made once under the grid (EMSuiteUI#391).
    @MainActor func testTheMapsFigure() async throws {
        try XCTSkipUnless(Snapshot.isEnabled, "snapshots are compared only where SNAPSHOTS=1 is set")
        let session = await openRoom(), state = EDXRoomState()
        session.setMapMode(.weight)
        await session.settled()
        let content = try XCTUnwrap(state.mapsContentNow(of: session))
        XCTAssertEqual(content.colourBars.count, content.tiles.count)
        await check("maps-figure", EDXMapsFigure(content: content), size: CGSize(width: 960, height: 900))
    }

    @MainActor func testTheSettings() async throws {
        try XCTSkipUnless(Snapshot.isEnabled, "snapshots are compared only where SNAPSHOTS=1 is set")
        await checkSettings("settings", await openRoom())
    }

    /// The sheet for typed k-factors, empty: "required" and "default" are all that says what a field wants (EMSuiteUI#393).
    @MainActor func testTheTypedKSheet() async throws {
        try XCTSkipUnless(Snapshot.isEnabled, "snapshots are compared only where SNAPSHOTS=1 is set")
        await check("typed-k-sheet", EDXTypedKSheet(session: await openRoom()), size: CGSize(width: 420, height: 420))
    }

    @MainActor private func checkSettings(_ name: String, _ session: EDXSession) async {
        let settings = ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                EDXRoomSettings(session: session, state: EDXRoomState(), actions: EDXRoomActions(report: { _ in }, present: { _ in }))
            }
            .padding()
        }
        #if os(macOS)
        await check(name, settings, size: CGSize(width: 300, height: 900))
        #else
        await check(name, settings.environment(\.inspectorDensity, .roomy), size: CGSize(width: 320, height: 1000))
        #endif
    }

    @MainActor func testThePeriodicTable() async throws {
        try XCTSkipUnless(Snapshot.isEnabled, "snapshots are compared only where SNAPSHOTS=1 is set")
        #if os(macOS)
        throw XCTSkip("the sheet is the iPad's; the Mac's table is in the settings")
        #else
        let session = await openRoom()
        let sheet = PeriodicTouchSheet(actions: EDXPeriodicActions.make(session))
        await check("elements", sheet, size: CGSize(width: 780, height: 640))
        await check("elements-narrow", sheet, size: CGSize(width: 440, height: 760))
        await check("elements-largest-text", sheet.dynamicTypeSize(.accessibility5), size: CGSize(width: 780, height: 900))
        #endif
    }
}
