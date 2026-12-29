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

    /// A small end beside a large one keeps its own value: 0.88 is not 1, and a ten-millionth is not 0.
    func testASmallEndIsNotRoundedAway() {
        XCTAssertEqual(words(0.88, 11600, "counts"), ["0.88", "11600", "counts"])
        XCTAssertEqual(words(0.0123, 11600), ["0.012", "11600", ""])
        XCTAssertEqual(words(1.234e-7, 1), ["1.2 × 10⁻⁷", "1", ""])
        XCTAssertEqual(words(1e-17, 1), ["0", "1", ""], "the arithmetic's dust is zero")
    }

    /// A pattern on a log scale runs over many powers of ten: under the large end's power the small one was "0" or "0.0001".
    func testEndsFarApartKeepTheirOwnPowers() {
        XCTAssertEqual(words(50, 1e8, "counts"), ["50", "1 × 10⁸", "counts"])
        XCTAssertEqual(words(5, 1e7), ["5", "1 × 10⁷", ""])
        XCTAssertEqual(words(100, 5e6), ["100", "5 × 10⁶", ""])
        XCTAssertEqual(words(3.4, 3e6), ["3.4", "3 × 10⁶", ""])
        XCTAssertEqual(words(2e-9, 4e-4), ["2 × 10⁻⁹", "4 × 10⁻⁴", ""])
        XCTAssertFalse(ColorbarWords(low: 50, high: 1e8, unit: "counts").sharesPower)
    }

    /// Both ends share one power of ten, said once with the unit.
    func testASharedPowerOfTenStandsWithTheUnit() {
        XCTAssertEqual(words(-1.23456e-5, 1.23456e-5, "strain"), ["\u{2212}1.235", "1.235", "× 10⁻⁵ strain"])
        XCTAssertEqual(words(0, 1.25e7), ["0", "1.25", "× 10⁷"])
        XCTAssertEqual(words(1.2e6, 3.4e6, "counts"), ["1.2", "3.4", "× 10⁶ counts"])
        XCTAssertEqual(words(0, 9.99996e-4), ["0", "1", "× 10⁻³"], "rounding carries into the power")
        XCTAssertTrue(ColorbarWords(low: 1.2e6, high: 3.4e6, unit: "counts").sharesPower)
        XCTAssertFalse(ColorbarWords(low: 0, high: 87500, unit: "counts").sharesPower)
    }

    /// The bar itself in a German region: a decimal comma in both ends and in what VoiceOver says.
    func testTheBarsWordsUseTheReadersDecimalMark() {
        let words = ColorbarWords(low: -0.00853, high: 0.0147, unit: "strain", locale: Locale(identifier: "de_DE"))
        XCTAssertEqual([words.low, words.high], ["\u{2212}0,00853", "0,0147"])
        XCTAssertEqual(words.spokenRange, "\u{2212}0,00853 to 0,0147")
    }

    /// VoiceOver says the digits on screen, each end with its own power of ten.
    func testTheRangeIsSaidWithThePowerAtEachEnd() {
        XCTAssertEqual(ColorbarWords(low: -1.23456e-5, high: 1.23456e-5, unit: "strain", locale: en).spokenRange,
                       "\u{2212}1.235 × 10⁻⁵ to 1.235 × 10⁻⁵")
        XCTAssertEqual(ColorbarWords(low: 0, high: 1.25e7, unit: "", locale: en).spokenRange, "0 to 1.25 × 10⁷")
        XCTAssertEqual(ColorbarWords(low: 50, high: 1e8, unit: "counts", locale: en).spokenRange, "50 to 1 × 10⁸")
        XCTAssertEqual(ColorbarWords(low: 0.88, high: 11600, unit: "counts", locale: en).spokenRange, "0.88 to 11600")
    }

    func testAnEmptyOrBrokenRangeStillHasWords() {
        XCTAssertEqual(words(0, 0, "counts"), ["0", "0", "counts"])
        XCTAssertEqual(words(5, 5), ["5", "5", ""])
        XCTAssertEqual(words(.nan, 1, "nm"), ["—", "1", "nm"])
        XCTAssertEqual(words(0, .leastNonzeroMagnitude, "nm"), ["0", "4.941 × 10⁻³²⁴", "nm"], "smaller than a power of ten can divide")
    }
}
