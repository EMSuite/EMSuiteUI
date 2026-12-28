//
//  EDXRoomSnapshotTests.swift
//  Pictures of the EDS room with an image in it: on the Mac as its window shows it, on iPad (`<name>.ipad.<appearance>.png`) held both
//  ways, in a narrow window and with the largest text. The image is made here: an aluminium foil, thicker to the right, with precipitates
//  that hold magnesium and silicon, from the planted spectrum of EDXSessionTests with counting noise of a fixed seed.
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

    private static func image() -> LoadedSpectrumImage {
        let p = EDXSessionTests.planted
        var foil = [Double](repeating: 0, count: channels), particle = foil
        for channel in p.axis.first_channel ..< channels { foil[channel] = Double(p.counts[channel - p.axis.first_channel]) / 4000 }
        for (energy, counts) in [(1.254, 60.0), (1.740, 45.0)] {
            for channel in 0 ..< channels {
                let away = (p.axis.offset_keV + Double(channel) * p.axis.scale_keV - energy) / 0.036
                particle[channel] += counts * p.axis.scale_keV / (0.036 * (2 * Double.pi).squareRoot()) * exp(-away * away / 2)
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
        return LoadedSpectrumImage(image: DenseSpectrumImage(ny: height, nx: width, channels: channels, counts: counts), metadata: meta,
                                   energyAxis: EnergyAxis(offset: p.axis.offset_keV, scale: p.axis.scale_keV, size: channels), scanImage: survey)
    }

    // MARK: The room

    /// The image open with its elements found, a region round the largest precipitate and the fit of it.
    @MainActor private func openRoom() async -> EDXSession {
        let session = EDXSession(host: .test)
        await session.bind(Self.image()).value
        await session.settled()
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

    @MainActor func testTheSettings() async throws {
        try XCTSkipUnless(Snapshot.isEnabled, "snapshots are compared only where SNAPSHOTS=1 is set")
        let session = await openRoom()
        let settings = ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                EDXRoomSettings(session: session, state: EDXRoomState(), actions: EDXRoomActions(report: { _ in }, present: { _ in }))
            }
            .padding()
        }
        #if os(macOS)
        await check("settings", settings, size: CGSize(width: 300, height: 900))
        #else
        await check("settings", settings.environment(\.inspectorDensity, .roomy), size: CGSize(width: 320, height: 1000))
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
