import Foundation
import XCTest
@testable import ShellControls

/// The numbers a person reads, on the screen and in a figure: "8.75 × 10⁻⁵" is how a paper writes them, "8.75e-05" how a program does.
nonisolated final class ReadingNumberTests: XCTestCase {
    private let de = Locale(identifier: "de_DE"), en = Locale(identifier: "en_US_POSIX")

    func testPlainNumbersCarryNoTrailingZerosAndNoGrouping() {
        for (value, text) in [(0, "0"), (0.88, "0.88"), (5, "5"), (12.3456, "12.35"), (99.996, "100"), (999.96, "1000"), (0.001, "0.001"),
                              (11600, "11600"), (87654.4, "87654")] {
            XCTAssertEqual(ReadingNumber.text(value, locale: en), text)
        }
    }

    func testVeryLargeAndVerySmallNumbersArePowersOfTen() {
        XCTAssertEqual(ReadingNumber.text(1_250_000, locale: en), "1.25 × 10⁶")
        XCTAssertEqual(ReadingNumber.text(5.681e-5, locale: de), "5,681 × 10⁻⁵")
        XCTAssertEqual(ReadingNumber.text(-1e-12, locale: en), "\u{2212}1 × 10⁻¹²")
        XCTAssertEqual(ReadingNumber.text(1e100, locale: en), "1 × 10¹⁰⁰")
    }

    /// Rounding may carry into the next power: never "10 × 10⁻⁴".
    func testRoundingCarriesIntoTheExponent() {
        XCTAssertEqual(ReadingNumber.text(9.9996e-4, locale: en), "1 × 10⁻³")
        XCTAssertEqual(ReadingNumber.text(9.999e-4, digits: 3, locale: en), "1 × 10⁻³")
    }

    func testAMinusSignIsNotAHyphenAndZeroHasNone() {
        XCTAssertEqual(ReadingNumber.text(-0.02908, locale: de), "\u{2212}0,02908")
        XCTAssertEqual(ReadingNumber.plain(-0.0001, places: 2, locale: en), "0")
        XCTAssertEqual(ReadingNumber.plain(-2.5, places: 0, locale: en), "\u{2212}2")
    }

    func testWhatIsNoNumberIsADash() {
        XCTAssertEqual(ReadingNumber.text(.nan), "—")
        XCTAssertEqual(ReadingNumber.plain(.infinity, places: 2), "—")
    }

    // MARK: The colour bar's words

    private func words(_ low: Double, _ high: Double, _ unit: String = "") -> [String] {
        let words = ColorbarWords(low: low, high: high, unit: unit, locale: en)
        return [words.low, words.high, words.unit]
    }

    func testTheEndsAreAsFineAsTheRange() {
        XCTAssertEqual(words(0, 1250, "counts"), ["0", "1250", "counts"])
        XCTAssertEqual(words(0, 87500, "counts"), ["0", "87500", "counts"])
        XCTAssertEqual(words(-0.02, 0.02, "strain"), ["\u{2212}0.02", "0.02", "strain"])
        XCTAssertEqual(words(-0.005681, 0.005681, "strain"), ["\u{2212}0.00568", "0.00568", "strain"])
        XCTAssertEqual(words(4.95, 5.05, "nm"), ["4.95", "5.05", "nm"])
        XCTAssertEqual(words(-180, 180, "°"), ["\u{2212}180", "180", "°"])
    }

    /// A small end beside a large one keeps its own value: 0.88 is not 1, and a ten-thousandth is not 0.
    func testASmallEndIsNotRoundedAway() {
        XCTAssertEqual(words(0.88, 11600, "counts"), ["0.88", "11600", "counts"])
        XCTAssertEqual(words(0.0001, 1), ["0.0001", "1", ""])
        XCTAssertEqual(words(1e-17, 1), ["0", "1", ""], "the arithmetic's dust is zero")
    }

    /// Both ends share one power of ten, said once with the unit.
    func testASharedPowerOfTenStandsWithTheUnit() {
        XCTAssertEqual(words(-1.23456e-5, 1.23456e-5, "strain"), ["\u{2212}1.235", "1.235", "× 10⁻⁵ strain"])
        XCTAssertEqual(words(0, 1.25e7), ["0", "1.25", "× 10⁷"])
    }

    func testAnEmptyOrBrokenRangeStillHasWords() {
        XCTAssertEqual(words(0, 0, "counts"), ["0", "0", "counts"])
        XCTAssertEqual(words(5, 5), ["5", "5", ""])
        XCTAssertEqual(words(.nan, 1, "nm"), ["—", "1", "nm"])
    }
}
