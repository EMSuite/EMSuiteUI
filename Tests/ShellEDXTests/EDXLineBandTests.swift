// The energies a map is summed over, as the spectrum shows them: a channel's energy is its middle, so a band begins half a channel before.

import XCTest
import SpectroCore
import SpectroEDX
@testable import ShellEDXModel

nonisolated final class EDXLineBandTests: XCTestCase {

    func testABandHasTheEdgesOfItsChannels() {
        func line(_ element: String, _ window: ResolvedWindow?) -> LineWindow {
            LineWindow(element: element, id: element + "_Ka", energy: 1, fwhm: 0.08, window: window, failure: window == nil ? "none" : nil, conflicts: [])
        }
        let bands = EDXLineBand.bands([line("Al", ResolvedWindow(signal: 100 ..< 110, background: nil)), line("H", nil), line("Si", ResolvedWindow(signal: 5 ..< 5, background: nil))],
                                      axis: EnergyAxis(offset: 0.5, scale: 0.01, size: 400))
        XCTAssertEqual(bands.map(\.symbol), ["Al"])
        XCTAssertEqual(bands[0].range.lowerBound, 1.495, accuracy: 1e-12)
        XCTAssertEqual(bands[0].range.upperBound, 1.595, accuracy: 1e-12)
    }

    /// Through the room: a band per picked element, round its line, and none for the next file until its elements are found.
    @MainActor func testTheRoomHasABandPerElement() async throws {
        let session = EDXSession(host: .test)
        await session.bind(EDXSessionTests.source()).value
        await session.settled()
        let aluminium = try XCTUnwrap(session.lineBands.first { $0.symbol == "Al" })
        XCTAssertTrue(aluminium.range.contains(1.487))
        XCTAssertEqual(Set(session.lineBands.map(\.symbol)), Set(session.markers.map(\.symbol)))
        session.bind(EDXSessionTests.source())
        XCTAssertEqual(session.lineBands, [])
        await session.settled()
    }
}
