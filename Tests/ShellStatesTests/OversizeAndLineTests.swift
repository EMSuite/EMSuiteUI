//
//  OversizeAndLineTests.swift
//  Plan 2.22: a file larger than the memory offers only what fits; a state as one line says what its screen says.
//

import Foundation
import XCTest
@testable import ShellStates

nonisolated final class OversizeAndLineTests: XCTestCase {
    private let us = Locale(identifier: "en_US")
    private let ways = [
        Oversize.Way(id: "bin2", title: "Every second detector pixel", note: "Half the resolution in the patterns", bytes: 4_600_000_000),
        Oversize.Way(id: "half", title: "Half of the scan", bytes: 9_200_000_000),
        Oversize.Way(id: "stream", title: "Read from the drive", note: "Every calculation takes longer", bytes: nil),
    ]

    func testOnlyWhatFitsIsOfferedInTheCallersOrder() {
        let scan = Oversize(name: "scan.h5", needed: 18_400_000_000, available: 5_200_000_000, ways: ways)
        XCTAssertEqual(scan.ways.map(\.id), ["bin2", "stream"])
        XCTAssertEqual(scan.title, "scan.h5 is too large to open whole")
        XCTAssertEqual(scan.reason(locale: us), "It needs 18.4\u{00A0}GB of memory, and \(StateWords.device) has about 5.2\u{00A0}GB free for it.")
    }

    func testWhereNothingFitsItSaysSo() {
        let scan = Oversize(name: "scan.h5", needed: 18_400_000_000, available: -1, ways: Array(ways.prefix(2)))
        XCTAssertTrue(scan.ways.isEmpty)
        XCTAssertTrue(scan.reason(locale: us).hasSuffix("No smaller version of it fits either. Closing other files may help."))
        XCTAssertTrue(scan.reason(locale: us).contains("about 0\u{00A0}bytes free"))
    }

    func testALineSaysWhatTheScreenSays() throws {
        let reading = WaitReading(fraction: 0.25, amount: "1.2 of 4.8\u{00A0}GB", time: "about 30 seconds left", isStalled: false)
        XCTAssertEqual(StateLine(waiting: "Opening scan.h5", stage: "Reading the header", reading: reading),
                       StateLine(mark: .working, headline: "Opening scan.h5", detail: "1.2 of 4.8\u{00A0}GB, about 30 seconds left"))
        let quiet = WaitReading(fraction: nil, amount: nil, time: nil, isStalled: false)
        XCTAssertEqual(StateLine(waiting: "Opening scan.h5", stage: "Reading the header", reading: quiet).detail, "Reading the header")
        let problem = try XCTUnwrap(Problem(.open("scan.h5"), error: CocoaError(.fileReadCorruptFile)))
        XCTAssertEqual(StateLine(problem), StateLine(mark: .attention, headline: "Can't open scan.h5", detail: "The file is damaged or not complete."))
    }
}
