//
//  OversizeAndLineTests.swift
//  Plan 2.22: a file larger than the memory offers only what fits; a state as one line says what its screen says.
//

import Foundation
import XCTest
@testable import ShellStates

nonisolated final class OversizeAndLineTests: XCTestCase {
    private let us = Locale(identifier: "en_US")
    private static let gigabyte: Int64 = 1 << 30
    private let ways = [
        Oversize.Way(id: "bin2", title: "Every second detector pixel", note: "Half the resolution in the patterns", bytes: 46 * (1 << 30) / 10),
        Oversize.Way(id: "half", title: "Half of the scan", bytes: 92 * (1 << 30) / 10),
        Oversize.Way(id: "stream", title: "Read from the drive", note: "Every calculation takes longer", bytes: nil),
    ]

    func testOnlyWhatFitsIsOfferedInTheCallersOrder() {
        let scan = Oversize(name: "scan.h5", needed: 184 * Self.gigabyte / 10, available: 53 * Self.gigabyte / 10 + 1, ways: ways)
        XCTAssertEqual(scan.ways.map(\.id), ["bin2", "stream"])
        XCTAssertEqual(scan.title, "scan.h5 is too large to open whole")
        XCTAssertEqual(scan.reason(locale: us), "It needs 18.4\u{00A0}GB of memory, and \(StateWords.device) has about 5.3\u{00A0}GB free for it.")
    }

    func testANeedIsRoundedUpAndWhatIsFreeDown() {
        let scan = Oversize(name: "a", needed: 121 * Self.gigabyte / 100, available: 119 * Self.gigabyte / 100, ways: [])
        XCTAssertTrue(scan.reason(locale: us).hasPrefix("It needs 1.3\u{00A0}GB of memory, and \(StateWords.device) has about 1.1\u{00A0}GB free"))
        XCTAssertEqual(StateWords.memory(16 * Self.gigabyte, rounding: .up, locale: us), "16.0\u{00A0}GB")
        XCTAssertEqual(StateWords.memory(Self.gigabyte - 1, rounding: .up, locale: us), "1.0\u{00A0}GB")
        XCTAssertEqual(StateWords.memory(Self.gigabyte - 1, rounding: .down, locale: us), "1023\u{00A0}MB")
        XCTAssertEqual(StateWords.memory(3 << 40, rounding: .up, locale: us), "3.0\u{00A0}TB")
        XCTAssertEqual(StateWords.memory(1, rounding: .up, locale: us), "1\u{00A0}MB")
    }

    func testWhereNothingFitsItSaysSo() {
        let scan = Oversize(name: "scan.h5", needed: 184 * Self.gigabyte / 10, available: -1, ways: Array(ways.prefix(2)))
        XCTAssertTrue(scan.ways.isEmpty)
        XCTAssertTrue(scan.reason(locale: us).hasSuffix("No smaller version of it fits either. Closing other files may help."))
        XCTAssertTrue(scan.reason(locale: us).contains("about 0\u{00A0}MB free"))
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

    func testAWayThatFitsNeverReadsLargerThanWhatIsFree() {
        let free = 538 * Self.gigabyte / 100
        let scan = Oversize(name: "a", needed: 9 * Self.gigabyte, available: free, ways: [.init(id: "w", title: "Half", bytes: 535 * Self.gigabyte / 100)])
        XCTAssertEqual(scan.ways.first?.size(locale: us), "5.3\u{00A0}GB")
        XCTAssertTrue(scan.reason(locale: us).contains("about 5.3\u{00A0}GB free"))
        XCTAssertEqual(StateWords.memory((1 << 40) - 1, rounding: .up, locale: us), "1.0\u{00A0}TB")
    }
}
