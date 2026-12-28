//
//  FileNameWordsTests.swift
//  A name goes on in the next line at its own signs, never within a number or an extension, and no character is added to it.
//

import Foundation
import XCTest
@testable import ShellControls

nonisolated final class FileNameWordsTests: XCTestCase {
    func testANameBreaksAtItsSigns() {
        let cases = [("gold_standard_200kV.dm4", "gold_|standard_|200kV|.dm4"), ("Map 2-a.h5oina", "Map 2-|a|.h5oina"),
                     ("s.mib is not there.", "s|.mib is not there."), ("superconductor", "superconductor"),
                     ("needs 2.4 GB at -0.25 nm, 1.5e-3", "needs 2.4 GB at -0.25 nm, 1.5e-3"),
                     ("Al-Cu overview.h5 is too large to open whole", "Al-|Cu overview|.h5 is too large to open whole")]
        for (name, places) in cases {
            let words = FileNameWords.breakable(name)
            XCTAssertEqual(words.replacingOccurrences(of: "\u{200B}", with: "|"), places)
            XCTAssertEqual(words.replacingOccurrences(of: "\u{200B}", with: ""), name)
        }
    }

    func testALongPartOfANameBreaksAnywhere() {
        XCTAssertEqual(FileNameWords.breakable(String(repeating: "x", count: 17)).count, 33)
        XCTAssertEqual(FileNameWords.breakable(String(repeating: "x", count: 16)).count, 16)
    }
}
