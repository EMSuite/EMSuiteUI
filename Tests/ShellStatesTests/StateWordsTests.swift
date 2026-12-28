//
//  StateWordsTests.swift
//  Plan 2.22: sizes and times read as a person says them, and never as a number that is not one.
//

import Foundation
import XCTest
@testable import ShellStates

nonisolated final class StateWordsTests: XCTestCase {
    private let us = Locale(identifier: "en_US")
    private let german = Locale(identifier: "de_DE")

    func testASizeIsToldInTheLargestUnitItFills() {
        let cases: [(Int64, String)] = [(0, "0 bytes"), (1, "1 byte"), (340, "340 bytes"), (12_000, "12 kB"), (375_400_000, "375 MB"),
                                        (4_800_000_000, "4.8 GB"), (1_250_000_000_000, "1.25 TB"), (-5, "0 bytes")]
        for (bytes, words) in cases { XCTAssertEqual(StateWords.size(bytes, locale: us), words) }
        XCTAssertEqual(StateWords.size(4_800_000_000, locale: german), "4,8 GB")
    }

    func testASizeThatRoundsUpToAThousandTakesTheNextUnit() {
        XCTAssertEqual(StateWords.size(999_960_000, locale: us), "1.0 GB")
        XCTAssertEqual(StateWords.size(999_999, locale: us), "1 MB")
    }

    func testAPartIsToldInTheUnitOfTheWhole() {
        XCTAssertEqual(StateWords.size(12_000_000, of: 4_800_000_000, locale: us), "0.0 of 4.8 GB")
        XCTAssertEqual(StateWords.size(1_200_000_000, of: 4_800_000_000, locale: us), "1.2 of 4.8 GB")
        XCTAssertEqual(StateWords.size(9_000_000_000, of: 4_800_000_000, locale: us), "4.8 of 4.8 GB", "a part is never more than the whole")
    }

    func testTimeLeftIsCoarse() {
        let cases: [(TimeInterval, String?)] = [
            (0, "a few seconds left"), (7.9, "a few seconds left"), (8, "about 10 seconds left"), (24, "about 20 seconds left"),
            (54.9, "about 50 seconds left"), (55, "about a minute left"), (90, "about 2 minutes left"), (569, "about 9 minutes left"),
            (570, "about 10 minutes left"), (3299, "about 55 minutes left"), (3300, "about an hour left"), (5400, "about 2 hours left"),
            (84_599, "about 23 hours left"), (84_600, "more than a day left"), (.infinity, nil), (.nan, nil), (-1, nil),
        ]
        for (seconds, words) in cases { XCTAssertEqual(StateWords.timeLeft(seconds), words, "\(seconds) s") }
    }
}
