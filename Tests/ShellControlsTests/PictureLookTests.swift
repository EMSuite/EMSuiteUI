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
        XCTAssertGreaterThanOrEqual(contrast(1, plate), 7)
        let second = PictureLook.secondaryOpacity + (1 - PictureLook.secondaryOpacity) * plate
        XCTAssertGreaterThanOrEqual(contrast(second, plate), 6, "a unit or a title, the plate's second words")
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
    @MainActor func testZeroStandsUnderItsTickClearOfBothEnds() throws {
        for zero in [0.5, 0.55, 0.6] as [CGFloat] {
            let p = ColorbarLayout.placement(low: size(60), high: size(44), unit: size(36), zeroWord: size(8), zero: zero)
            let word = try XCTUnwrap(p.zero, "\(zero)")
            XCTAssertEqual(word.x + 4, zero * p.size.width, accuracy: 1e-9)
            XCTAssertGreaterThanOrEqual(word.x - 60, 8 - 1e-9, "\(zero): clear of the low end")
            XCTAssertGreaterThanOrEqual(p.high.x - (word.x + 8), 8 - 1e-9, "\(zero): clear of the high end")
            XCTAssertEqual(p.unit.y, p.low.y + 14, "the unit makes way for zero")
        }
        XCTAssertNotNil(ColorbarLayout.placement(low: size(12), high: size(7), unit: .zero, zeroWord: size(8), zero: 0.25).zero, "−2 to 6 has room")
    }

    /// The bar hardly grows for one digit (by a tenth at most): a zero off the middle has its tick, and its word only where there is room.
    @MainActor func testTheBarStaysNarrowWhereZeroHasNoRoom() {
        for zero in [0.02, 0.2, 0.4, 0.8] as [CGFloat] {
            let p = ColorbarLayout.placement(low: size(60), high: size(44), unit: size(36), zeroWord: size(8), zero: zero)
            XCTAssertNil(p.zero, "\(zero)")
            XCTAssertEqual(p.size.width, 140, "\(zero)")
        }
        XCTAssertNil(ColorbarLayout.widthWithZero(at: nil, low: 7, high: 7, word: 8))
        XCTAssertNil(ColorbarLayout.widthWithZero(at: 0, low: 7, high: 7, word: 8))
    }

    /// A range that is the same on both sides always has its "0", however long its ends are.
    @MainActor func testASymmetricRangeAlwaysNamesZero() throws {
        for end in stride(from: 5, through: 120, by: 5) as StrideThrough<CGFloat> {
            let p = ColorbarLayout.placement(low: size(end + 7), high: size(end), unit: size(36), zeroWord: size(7), zero: 0.5)
            XCTAssertNotNil(p.zero, "\(end)")
            XCTAssertLessThanOrEqual(p.size.width, 1.1 * max(140, 2 * end + 30))
        }
    }
}
