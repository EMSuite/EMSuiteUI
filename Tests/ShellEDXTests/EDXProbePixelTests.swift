// The pixel a tap reads on the maps (iPad): it stays, the pointer goes before it, the same tap takes it away, a new file starts without it.

import XCTest
@testable import ShellEDXModel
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

    @MainActor func testTheArrowsStepTheMarkInsideTheScan() {
        let state = EDXRoomState()
        XCTAssertFalse(state.stepProbe(dx: 1, dy: 0, width: 20, height: 10), "no mark, the key is left to others")
        state.probe(x: 18, y: 0)
        XCTAssertTrue(state.stepProbe(dx: 10, dy: -1, width: 20, height: 10))
        XCTAssertEqual(state.probePixel, EDXHoverPixel(x: 19, y: 0))
    }

    @MainActor func testThePeaksNameIsSaidWithItsNeighbours() {
        let names = EDXPeakNames.names(at: 1.740, picked: ["Si"], beam: 200)
        XCTAssertEqual(EDXSpectrumHeader.words(Array(names.prefix(1))), "Si Kα")
        XCTAssertTrue(EDXSpectrumHeader.words(names)?.hasPrefix("Si Kα, near ") ?? false)
        XCTAssertNil(EDXSpectrumHeader.words([]))
    }

    /// The room's own choice follows the elements until the person makes one.
    @MainActor func testTheMixStartsWithTheThreeStrongestElements() {
        func row(_ symbol: String, _ net: Double, failure: String? = nil) -> EDXWindowRow {
            EDXWindowRow(symbol: symbol, line: symbol, net: net, sigma: 1, note: nil, failure: failure)
        }
        let rows = [row("O", 600), row("Cr", 700), row("Fe", 90), row("Ni", 3000), row("Zn", 9000, failure: "no window")]
        XCTAssertEqual(EDXMapsComposition.strongest(rows, among: ["O", "Cr", "Fe", "Ni", "Zn"]), ["O", "Cr", "Ni"])
        XCTAssertEqual(EDXMapsComposition.strongest(rows, among: ["O", "Cr", "Ni"]), [], "three are all in")

        let state = EDXRoomState()
        state.startMix(with: ["O", "Cr", "Ni"])
        XCTAssertEqual(state.appearance.mix.members, ["O", "Cr", "Ni"])
        state.startMix(with: ["Al", "Mg", "Si"])
        XCTAssertEqual(state.appearance.mix.members, ["Al", "Mg", "Si"])
        state.startMix(with: [])
        XCTAssertFalse(state.appearance.mix.isCustom)
        state.appearance.mix.members = ["Fe"]; state.appearance.mix.isCustom = true
        state.startMix(with: ["O", "Cr", "Ni"])
        XCTAssertEqual(state.appearance.mix.members, ["Fe"], "the person's choice stays")
    }

    @MainActor func testAChipSaysTheRawValueAtThePixel() {
        XCTAssertEqual(EDXElementChips.value([1.0, 2, 3, 4], at: EDXHoverPixel(x: 1, y: 1), width: 2), Num.sig(4, 4))
        XCTAssertNil(EDXElementChips.value([1.0, 2, 3, .nan], at: EDXHoverPixel(x: 1, y: 1), width: 2))
        XCTAssertNil(EDXElementChips.value([1.0, 2], at: EDXHoverPixel(x: 1, y: 1), width: 2))
    }

    @MainActor func testANewFileStartsWithoutTheLastOnesReadings() {
        let state = EDXRoomState()
        state.probe(x: 500, y: 500)
        state.energyCursor = 1.5
        state.window = 0...2
        state.polygonSketch.add(RegionPoint(x: 1, y: 1))
        state.appearance.mix.isCustom = true
        XCTAssertNotEqual(state.appearance, MapAppearance())
        state.resetForNewFile()
        XCTAssertNil(state.readPixel)
        XCTAssertNil(state.energyCursor)
        XCTAssertNil(state.window)
        XCTAssertTrue(state.polygonSketch.isEmpty)
        XCTAssertEqual(state.appearance, MapAppearance())
    }
}
