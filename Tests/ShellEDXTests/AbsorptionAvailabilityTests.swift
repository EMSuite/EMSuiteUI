//
//  AbsorptionAvailabilityTests.swift
//  The Absorption switch is off and disabled exactly where the fit would refuse the correction: a file without its stage tilt or its detector
//  geometry. It stood on beside the fit's "Absorption not applied", which said two things at once (seen driving a GMS 4D + EDS file, Nov 2026),
//  and then off for every GMS file, also for one whose tilt and detector the kit reads and corrects with.
//

import XCTest
import SpectroCore
import SpectroEDX
@testable import ShellEDXModel

nonisolated final class AbsorptionAvailabilityTests: XCTestCase {
    private func metadata(_ origin: SpectrumImageOrigin?, tilt: Double?, detectors: [SpectrumDetectorSegment]) -> SpectrumImageMetadata {
        var meta = SpectrumImageMetadata(fileName: "a", filePath: "/a", scanWidth: 1, scanHeight: 1, channelCount: 8, energyOffsetEV: 0, energyDispersionEV: 10)
        meta.origin = origin
        meta.alphaTiltDegrees = tilt
        meta.detectors = detectors
        return meta
    }

    private let segment = SpectrumDetectorSegment(name: "EDS", azimuthDegrees: 45, elevationDegrees: 18, solidAngle: 0.2)

    func testAFileWithoutTiltOrDetectorHasNoCorrectionAndSaysWhy() throws {
        for origin in [SpectrumImageOrigin.gmsDM4, .veloxEMD, nil] {
            let untilted = try XCTUnwrap(EDXSession.absorptionUnavailableReason(metadata: metadata(origin, tilt: nil, detectors: [segment])))
            XCTAssertTrue(untilted.contains("tilt"), untilted)
            XCTAssertNotNil(EDXSession.absorptionUnavailableReason(metadata: metadata(origin, tilt: 0, detectors: [])), "\(String(describing: origin))")
        }
    }

    func testAFileThatStatesBothHasTheSwitch() {
        XCTAssertNil(EDXSession.absorptionUnavailableReason(metadata: nil), "no file")
        XCTAssertNil(EDXSession.absorptionUnavailableReason(metadata: metadata(.veloxEMD, tilt: 0, detectors: [segment])))
        // Real GMS files state no solid angle; one detector needs none.
        let one = SpectrumDetectorSegment(name: "EDS", azimuthDegrees: 45, elevationDegrees: 18)
        XCTAssertNil(EDXSession.absorptionUnavailableReason(metadata: metadata(.gmsDM4, tilt: 0, detectors: [one])))
    }
}
