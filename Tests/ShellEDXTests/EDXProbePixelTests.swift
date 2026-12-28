// The pixel a tap reads on the maps (iPad): it stays, the pointer goes before it, the same tap takes it away, a new file starts without it.

import XCTest
@testable import ShellSpectroscopy

nonisolated final class EDXProbePixelTests: XCTestCase {
    @MainActor func testATapMarksAPixelAndTheSameTapTakesItAway() {
        let state = EDXRoomState()
        XCTAssertNil(state.readPixel)
        state.probe(x: 12, y: 34)
        XCTAssertEqual(state.readPixel, EDXHoverPixel(x: 12, y: 34))
        state.hoverPixel = EDXHoverPixel(x: 1, y: 2)
        XCTAssertEqual(state.readPixel, EDXHoverPixel(x: 1, y: 2), "a trackpad's pointer reads its own pixel")
        state.hoverPixel = nil
        XCTAssertEqual(state.readPixel, EDXHoverPixel(x: 12, y: 34))
        state.probe(x: 12, y: 34)
        XCTAssertNil(state.readPixel)
    }

    @MainActor func testANewFileStartsWithoutTheLastOnesReadings() {
        let state = EDXRoomState()
        state.probe(x: 500, y: 500)
        state.energyCursor = 1.5
        state.window = 0...2
        state.resetForNewFile()
        XCTAssertNil(state.readPixel)
        XCTAssertNil(state.energyCursor)
        XCTAssertNil(state.window)
    }
}
