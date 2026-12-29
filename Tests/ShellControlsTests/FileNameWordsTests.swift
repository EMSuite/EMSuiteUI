//
//  FileNameWordsTests.swift
//  A name goes on in the next line at its own signs, never within a number or an extension, and no character is added to it.
//

import Foundation
import XCTest
@testable import ShellControls

nonisolated final class FileNameWordsTests: XCTestCase {
    func testANameBreaksAtItsSigns() {
        let cases = [("gold_standard_200kV.dm4", "gold_|standard_|200kV.dm4"), ("Map 2-a.h5oina", "Map 2-|a.h5oina"),
                     ("s.mib is not there.", "s.mib is not there."), ("superconductor", "superconductor"),
                     ("needs 2.4 GB at -0.25 nm, 1.5e-3", "needs 2.4 GB at -0.25 nm, 1.5e-3"),
                     ("nick-el_600C.h5oina", "nick-|el_|600C.h5oina"), ("Scan-20240301-0001.dm4", "Scan-|20240301-|0001.dm4"),
                     ("2024-03-01-12-30-45.mib", "2024-|03-|01-|12-|30-|45.mib"), ("fibre-2_-4.dm4", "fibre-|2_|-4.dm4"),
                     ("Can't open Scan20240301123045.dm4", "Can't open Scan20240301123045.dm4"),
                     ("NbSe2superconductor.3ds", "NbSe2superconductor.3ds"), ("/Volumes/Data/scan_1.dm4", "/|Volumes/|Data/|scan_|1.dm4"),
                     ("The page has no PhotometricInterpretation.", "The page has no PhotometricInterpretation."),
                     ("e.g. (it is short.) 1.5E-3... wait", "e.g. (it is short.) 1.5E-3... wait"), ("It ends.\nLine two", "It ends.\nLine two"),
                     ("", ""), ("-", "-|"), (".", "."),
                     ("Al-Cu overview.h5 is too large to open whole", "Al-|Cu overview.h5 is too large to open whole")]
        for (name, places) in cases {
            let words = FileNameWords.breakable(name)
            XCTAssertEqual(words.replacingOccurrences(of: "\u{200B}", with: "|"), places)
            XCTAssertEqual(words.replacingOccurrences(of: "\u{200B}", with: ""), name)
        }
    }

    /// ".dm4" alone in a line only where the name before it leaves no room.
    func testAnExtensionStaysWithItsNameWhereBothFit() {
        let cases = [("scan_123456789012.dm4", "scan_|123456789012.dm4"), ("scan_1234567890123.dm4", "scan_|1234567890123|.dm4"),
                     ("scan_256x256.hdr is not there.", "scan_|256x256.hdr is not there.")]
        for (name, places) in cases {
            XCTAssertEqual(FileNameWords.breakable(name, longestPart: 16).replacingOccurrences(of: "\u{200B}", with: "|"), places)
        }
        XCTAssertEqual(FileNameWords.breakable("12345678901234567.dm4", longestPart: 16).filter { $0 == "\u{200B}" }.count, 17)
    }

    func testALongPartOfANameBreaksAnywhere() {
        XCTAssertEqual(FileNameWords.breakable(String(repeating: "x", count: 33)).count, 65)
        XCTAssertEqual(FileNameWords.breakable(String(repeating: "x", count: 32)).count, 32)
    }
}
