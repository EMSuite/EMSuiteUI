import CoreGraphics
import Foundation
import XCTest
@testable import ShellControls

/// What stands on a picture must read on any picture, so its numbers are held here and its pictures in ShellSnapshotTests.
nonisolated final class PictureLookTests: XCTestCase {

    /// WCAG relative luminance of a gray level (0...1, sRGB).
    private func luminance(_ gray: Double) -> Double { gray <= 0.04045 ? gray / 12.92 : pow((gray + 0.055) / 1.055, 2.4) }
    private func contrast(_ a: Double, _ b: Double) -> Double {
        (max(luminance(a), luminance(b)) + 0.05) / (min(luminance(a), luminance(b)) + 0.05)
    }

    /// The worst picture for white words is a white one (a strain map near zero).
    func testThePlatesWordsReadOnAWhitePicture() {
        let plate = 1 - PictureLook.plateOpacity
        XCTAssertGreaterThanOrEqual(contrast(1, plate), 4.5)
        let second = PictureLook.secondaryOpacity + (1 - PictureLook.secondaryOpacity) * plate
        XCTAssertGreaterThanOrEqual(contrast(second, plate), 4.5, "a unit or a title, the plate's second words")
    }

    func testAMarkKeepsItsWidthAtAnyZoom() {
        XCTAssertEqual(PictureLook.onScreen(1.5, zoom: 4) * 4, 1.5)
        XCTAssertEqual(PictureLook.onScreen(1.5, zoom: 0), 1.5, "no zoom yet: as laid out")
        XCTAssertEqual(PictureLook.onScreen(1.5, zoom: .infinity), 1.5)
    }

    // MARK: The colour bar's layout

    private func size(_ width: CGFloat) -> CGSize { CGSize(width: width, height: 14) }

    /// The usual key: two lines high, the unit between the ends.
    @MainActor func testTheUnitStandsBetweenTheEndsWhereItFits() {
        let p = ColorbarLayout.placement(low: size(7), high: size(28), unit: size(40), zeroWord: .zero, zero: nil)
        XCTAssertEqual(p.size, CGSize(width: 140, height: 27))
        XCTAssertEqual(p.unit, CGPoint(x: 50, y: 13))
        XCTAssertEqual(p.high.x + 28, 140, "the high end stands under the strip's high end")
    }

    @MainActor func testAUnitWithNoRoomGetsItsOwnLine() {
        let p = ColorbarLayout.placement(low: size(50), high: size(50), unit: size(60), zeroWord: .zero, zero: nil)
        XCTAssertEqual(p.unit, CGPoint(x: 40, y: 27))
        XCTAssertEqual(p.size, CGSize(width: 140, height: 41))
    }

    /// Between the ends a shared power of ten would read as the low end's own: "1.2 × 10⁶ counts 3.4".
    @MainActor func testASharedPowerOfTenNeverStandsBetweenTheEnds() {
        let p = ColorbarLayout.placement(low: size(16), high: size(16), unit: size(60), zeroWord: .zero, zero: nil, unitStandsAlone: true)
        XCTAssertEqual(p.unit, CGPoint(x: 40, y: 27))
        XCTAssertEqual(p.size, CGSize(width: 140, height: 41))
    }

    @MainActor func testNoUnitTakesNoLine() {
        XCTAssertEqual(ColorbarLayout.placement(low: size(7), high: size(28), unit: .zero, zeroWord: .zero, zero: nil).size.height, 27)
    }

    /// "0" is written under its tick, not in the middle of the bar, and no word touches another.
    @MainActor func testZeroStandsUnderItsTickClearOfBothEnds() {
        for zero in [0.25, 0.4, 0.5, 0.75] as [CGFloat] {
            let p = ColorbarLayout.placement(low: size(60), high: size(44), unit: size(36), zeroWord: size(8), zero: zero)
            XCTAssertEqual(p.zero.x + 4, zero * p.size.width, accuracy: 1e-9)
            XCTAssertGreaterThanOrEqual(p.zero.x - 60, 8 - 1e-9, "\(zero): clear of the low end")
            XCTAssertGreaterThanOrEqual(p.high.x - (p.zero.x + 8), 8 - 1e-9, "\(zero): clear of the high end")
            XCTAssertEqual(p.unit.y, p.low.y + 14, "the unit makes way for zero")
        }
    }

    /// A range that hardly passes zero has its tick only: a word for it would make the bar endless.
    @MainActor func testZeroNearAnEndIsATickWithoutAWord() {
        XCTAssertFalse(ColorbarLayout.writesZero(at: 0.02))
        XCTAssertFalse(ColorbarLayout.writesZero(at: nil))
        let p = ColorbarLayout.placement(low: size(30), high: size(30), unit: .zero, zeroWord: size(8), zero: 0.02)
        XCTAssertEqual(p.size.width, 140)
    }
}
