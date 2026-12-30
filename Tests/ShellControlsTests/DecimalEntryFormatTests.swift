//
//  DecimalEntryFormatTests.swift
//  2026-09-30: in a region whose decimal separator
//  is a comma, the system's lenient number parse read a typed period as
//  grouping — `0.0275` → 275, `0.020` → 20, `0.2` → 0 (which cleared the
//  file's Q). Reproduced in the app (en_US with the German region) and with
//  `FloatingPointParseStrategy` directly. These pin `DecimalEntryFormat`,
//  which every numeric field now parses and displays through.
//

import Foundation
import XCTest
@testable import ShellControls

nonisolated final class DecimalEntryFormatTests: XCTestCase {
    private let german = Locale(identifier: "en_US@rg=dezzzz")
    private let american = Locale(identifier: "en_US")

    private func decimal(_ locale: Locale) -> DecimalEntryFormat<FloatingPointFormatStyle<Double>> {
        DecimalEntryFormat(FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...6)).locale(locale),
                           locale: locale)
    }

    private func parse(_ text: String, _ locale: Locale) throws -> Double {
        try decimal(locale).parseStrategy.parse(text)
    }

    /// The owner's own numbers, typed with a period in the German region —
    /// each was silently off by 10³–10⁴ (or zero) before.
    func testAPeriodIsTheDecimalPointInACommaRegion() throws {
        XCTAssertEqual(try parse("0.0275", german), 0.0275, accuracy: 1e-12)
        XCTAssertEqual(try parse("0.020", german), 0.02, accuracy: 1e-12)
        XCTAssertEqual(try parse("0.2", german), 0.2, accuracy: 1e-12)
        XCTAssertEqual(try parse("19.50", german), 19.5, accuracy: 1e-12)
        XCTAssertEqual(try parse("200.5", german), 200.5, accuracy: 1e-12)
        XCTAssertEqual(try parse("0,0275", german), 0.0275, accuracy: 1e-12)
    }

    func testACommaIsTheDecimalPointInAPeriodRegion() throws {
        XCTAssertEqual(try parse("0,2", american), 0.2, accuracy: 1e-12)
        XCTAssertEqual(try parse("0,020", american), 0.02, accuracy: 1e-12)
        XCTAssertEqual(try parse("0.0275", american), 0.0275, accuracy: 1e-12)
    }

    func testBothSeparatorsMeanTheLastIsTheDecimalPoint() throws {
        for locale in [german, american] {
            XCTAssertEqual(try parse("1.234,5", locale), 1234.5, accuracy: 1e-9)
            XCTAssertEqual(try parse("1,234.5", locale), 1234.5, accuracy: 1e-9)
            XCTAssertEqual(try parse("1.000.000", locale), 1_000_000, accuracy: 1e-6)
        }
    }

    /// What a field shows, committed unchanged, is the value it showed —
    /// which needs the display ungrouped: `1.600` would read back as 1.6.
    func testTheDisplayRoundTripsWithoutGrouping() throws {
        for locale in [german, american] {
            let format = decimal(locale)
            XCTAssertEqual(format.format(1600), "1600")
            for value in [1600, 0.045741, 0.02, 200, 1234.5, 0.000001, -0.5] {
                XCTAssertEqual(try format.parseStrategy.parse(format.format(value)), value,
                               accuracy: 1e-9, "\(locale.identifier): \(format.format(value))")
            }
        }
    }

    /// Refuter (2026-09-30): repeated separators read as grouping without a
    /// group-size check turned typos back into the 10³–10⁴ error — `0.0.275`
    /// → 275, `300.5.` → 3005. A typo is refused, so the field keeps its value.
    func testTyposAreRefusedNotRead() {
        for locale in [german, american] {
            for typo in ["0.0.275", "300.5.", "1,5,", "0..2", "1.23,4", "0,02,5"] {
                XCTAssertThrowsError(try parse(typo, locale), "\(locale.identifier): \(typo)")
            }
        }
    }

    /// An integer field takes a separator only as grouping, never truncates:
    /// `1.600` iterations is 1600, not 1; `1.9` is refused, not 1.
    func testIntegerFieldsTakeSeparatorsOnlyAsGrouping() throws {
        for locale in [german, american] {
            let format = DecimalEntryFormat(IntegerFormatStyle<Int>.number.locale(locale), locale: locale)
            XCTAssertEqual(format.format(1600), "1600")
            XCTAssertEqual(try format.parseStrategy.parse("1600"), 1600)
            XCTAssertEqual(try format.parseStrategy.parse("1.600"), 1600)
            XCTAssertEqual(try format.parseStrategy.parse("1,600"), 1600)
            XCTAssertThrowsError(try format.parseStrategy.parse("1.9"))
        }
    }

    /// An empty entry is not a number: it throws, so the field keeps the value
    /// in effect instead of committing zero.
    func testAnEmptyEntryIsNotZero() {
        XCTAssertThrowsError(try parse("", german))
        XCTAssertThrowsError(try parse("  ", american))
    }
}

/// Drive 2026-09-30: the field committed every parseable prefix while typing.
/// `NumberEntryField` commits on Return / focus loss by this rule only.
nonisolated final class NumberEntryCommitRuleTests: XCTestCase {
    private typealias Field = NumberEntryField<Double, FloatingPointFormatStyle<Double>>
    private let entry = DecimalEntryFormat(
        FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...6)).locale(Locale(identifier: "en_US@rg=dezzzz")),
        locale: Locale(identifier: "en_US@rg=dezzzz"))

    func testATypoKeepsTheValueInsteadOfItsLastGoodPrefix() {
        XCTAssertEqual(Field.resolve(typed: "0.0.275", current: 0.1904, emptyClears: false, entry: entry), .keep)
        XCTAssertEqual(Field.resolve(typed: "300.5.", current: 200, emptyClears: false, entry: entry), .keep)
    }

    /// A number typed onto the old one ("254,7" and "250,5", iPad Simulator, 2026-12-29) went away without a word.
    func testATypedTextThatIsNoNumberIsRefusedAndOneLeftAloneIsNot() {
        for typed in ["254,7250,5", "0.0.275", "abc", "1.2.3"] {
            XCTAssertEqual(Field.resolve(typed: typed, current: 254.7, emptyClears: false, entry: entry, edited: true), .refused, typed)
            XCTAssertEqual(Field.resolve(typed: typed, current: nil, emptyClears: true, entry: entry, edited: true), .refused, typed)
            XCTAssertEqual(Field.resolve(typed: typed, current: 254.7, emptyClears: false, entry: entry), .keep, typed)
        }
        // Neither the value typed again nor an emptied field is a refusal.
        XCTAssertEqual(Field.resolve(typed: "254,7", current: 254.7, emptyClears: false, entry: entry, edited: true), .keep)
        XCTAssertEqual(Field.resolve(typed: " ", current: 254.7, emptyClears: false, entry: entry, edited: true), .keep)
        // A value the field cannot read back, left alone: nothing was typed, so nothing is refused.
        XCTAssertEqual(Field.resolve(typed: entry.format(.infinity), current: .infinity, emptyClears: false, entry: entry), .keep)
    }

    func testARefusalNamesTheTextAndTheValueThatStays() {
        let refusal = NumberRefusal(typed: "254,7250,5", kept: "254,7")
        XCTAssertEqual(refusal.headline, "“254,7250,5” is not a number.")
        XCTAssertEqual(refusal.detail, "The value is still 254,7.")
        XCTAssertEqual(NumberRefusal(typed: "1.5", kept: nil, isWhole: true).headline, "“1.5” can’t be used as a whole number.")
        XCTAssertEqual(NumberRefusal(typed: "x", kept: nil).detail, "No value is set.")
        XCTAssertEqual(NumberRefusal(typed: String(repeating: "7,", count: 40), kept: nil).headline.count, 24 + 1 + 2 + " is not a number.".count)
    }

    /// Return refuses, and the loss of the focus that follows leaves the note. The field is done once, when the note is closed.
    func testTheNoteStaysUntilItIsClosedAndThenTheFieldIsDone() {
        let refusal = NumberRefusal(typed: "254,7250,5", kept: "254,7")
        var note = NumberNote()
        XCTAssertTrue(note.committed(.keep), "a field left alone is done at once")
        XCTAssertFalse(note.committed(.refused(refusal)))
        XCTAssertFalse(note.committed(.keep), "the loss of the focus after Return")
        XCTAssertEqual(note.refusal, refusal)
        XCTAssertTrue(note.closed())
        XCTAssertNil(note.refusal)
        XCTAssertFalse(note.closed(), "done once")
    }

    /// The note names the value that holds, so it ends before that changes.
    func testTheNoteEndsWhenThePersonTypesOnOrTheFieldGoes() {
        let refusal = NumberRefusal(typed: "254,7250,5", kept: "254,7")
        var note = NumberNote()
        _ = note.committed(.refused(refusal))
        note.typed()
        XCTAssertNil(note.refusal)
        XCTAssertFalse(note.closed(), "the popover closes after it, and the field is still in use")
        XCTAssertTrue(note.committed(.set), "the good number ends the field")
        _ = note.committed(.refused(refusal))
        XCTAssertTrue(note.committed(.set))
        XCTAssertNil(note.refusal)
        _ = note.committed(.refused(refusal))
        XCTAssertTrue(note.committed(.keep, isLeaving: true), "the field is taken away")
        XCTAssertNil(note.refusal)
    }

    func testAnEmptyFieldKeepsOrClearsAsTheFieldSays() {
        XCTAssertEqual(Field.resolve(typed: "  ", current: 0.1904, emptyClears: false, entry: entry), .keep)
        XCTAssertEqual(Field.resolve(typed: "", current: 0.3, emptyClears: true, entry: entry), .set(nil))
        XCTAssertEqual(Field.resolve(typed: "", current: nil, emptyClears: true, entry: entry), .keep)
    }

    func testTheSameValueDoesNotCommitAndANewOneDoes() {
        XCTAssertEqual(Field.resolve(typed: "0,1904", current: 0.1904, emptyClears: false, entry: entry), .keep)
        XCTAssertEqual(Field.resolve(typed: "0.0275", current: 0.1904, emptyClears: false, entry: entry), .set(0.0275))
    }

    /// MacEMUI#42 and #35: with 0.1234 stored and 0.12 shown, typing the shown text sets 0.12; leaving the field
    /// untouched (blur, Return, teardown) still keeps 0.1234, in a comma region and a period region.
    func testTypingTheShownTextOverAFinerValueSetsItAndLeavingTheFieldKeeps() {
        for identifier in ["en_US@rg=dezzzz", "en_US"] {
            let locale = Locale(identifier: identifier)
            let twoDigits = DecimalEntryFormat(
                FloatingPointFormatStyle<Double>.number.precision(.fractionLength(2)).locale(locale), locale: locale)
            let shown = twoDigits.format(0.1234)
            XCTAssertEqual(shown, identifier == "en_US" ? "0.12" : "0,12")
            XCTAssertEqual(Field.resolve(typed: shown, current: 0.1234, emptyClears: false, entry: twoDigits,
                                         edited: true), .set(0.12), identifier)
            XCTAssertEqual(Field.resolve(typed: shown, current: 0.1234, emptyClears: false, entry: twoDigits,
                                         edited: false), .keep, identifier)
            XCTAssertEqual(Field.resolve(typed: shown, current: 0.1234, emptyClears: false, entry: twoDigits),
                           .keep, identifier)
            // An edit to the value already stored is still no change (no provenance flip).
            XCTAssertEqual(Field.resolve(typed: shown, current: 0.12, emptyClears: false, entry: twoDigits,
                                         edited: true), .keep, identifier)
        }
    }

    /// A Float 0.3 is 0.30000001: typing "0.3" over it parses to the same Float, so it keeps.
    func testTypingTheShownTextOfAFloatThatIsAlreadyThatValueKeeps() {
        let locale = Locale(identifier: "en_US")
        let floatEntry = DecimalEntryFormat(
            FloatingPointFormatStyle<Float>.number.precision(.fractionLength(0...6)).locale(locale), locale: locale)
        XCTAssertEqual(NumberEntryField<Float, FloatingPointFormatStyle<Float>>.resolve(
            typed: "0.3", current: Float(0.3), emptyClears: false, entry: floatEntry, edited: true), .keep)
    }
}
