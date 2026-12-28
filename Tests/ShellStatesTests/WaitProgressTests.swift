//
//  WaitProgressTests.swift
//  Plan 2.22: a wait says how far it is and how long it still takes from what the work reports, and says nothing it cannot know.
//

import Foundation
import XCTest
@testable import ShellStates

nonisolated final class WaitProgressTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_798_000_000)
    private let us = Locale(identifier: "en_US")

    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    /// A read of `total` bytes at `rate` per second, reported ten times a second.
    private func reading(total: Double, rate: Double, until end: TimeInterval) -> WaitProgress {
        var wait = WaitProgress(.bytes, total: total, startedAt: start)
        for tick in 0...Int(end * 10) { wait.advance(to: Double(tick) / 10 * rate, at: at(Double(tick) / 10)) }
        return wait
    }

    func testASteadyReadGivesTheAmountAndTheTimeLeft() {
        let wait = reading(total: 4.8e9, rate: 0.12e9, until: 10)
        let shown = wait.reading(at: at(10), locale: us)
        XCTAssertEqual(shown.fraction ?? 0, 0.25, accuracy: 1e-9)
        XCTAssertEqual(shown.amount, "1.2 of 4.8\u{00A0}GB")
        XCTAssertEqual(wait.secondsLeft(at: at(10)) ?? 0, 30, accuracy: 0.01)
        XCTAssertEqual(shown.line, "1.2 of 4.8\u{00A0}GB, about 30 seconds left")
    }

    func testNoTimeIsGivenBeforeItCanBeKnown() {
        XCTAssertNil(reading(total: 4.8e9, rate: 0.5e9, until: 1.9).secondsLeft(at: at(1.9)), "under two seconds")
        XCTAssertNil(reading(total: 4.8e9, rate: 1e7, until: 5).secondsLeft(at: at(5)), "under two percent")
        var open = WaitProgress(.count("patterns"), startedAt: start)
        open.advance(to: 300, at: at(5))
        XCTAssertEqual(open.reading(at: at(5)), WaitReading(fraction: nil, amount: "300 patterns", time: nil, isStalled: false))
        XCTAssertEqual(WaitProgress(startedAt: start).reading(at: at(60)), WaitReading(fraction: nil, amount: nil, time: nil, isStalled: false),
                       "a wait that reports nothing has a bar without an end, and is not called stalled")
    }

    func testTheTimeLeftFollowsTheLastSecondsNotTheWholeRun() {
        // 60 seconds at 10 a second, then 100 a second.
        var wait = WaitProgress(.count("patterns"), total: 9000, startedAt: start)
        for second in 0...60 { wait.advance(to: Double(second) * 10, at: at(Double(second))) }
        for second in 1...30 { wait.advance(to: 600 + Double(second) * 100, at: at(60 + Double(second))) }
        XCTAssertEqual(wait.secondsLeft(at: at(90)) ?? 0, 54, accuracy: 0.5, "5400 patterns left at 100 a second")
    }

    func testAWaitThatStandsStillSaysSoAndGivesNoTime() {
        let wait = reading(total: 4.8e9, rate: 0.12e9, until: 10)
        XCTAssertGreaterThan(wait.secondsLeft(at: at(16)) ?? 0, 40, "the time left grows while nothing arrives")
        let shown = wait.reading(at: at(52), locale: us)
        XCTAssertTrue(shown.isStalled)
        XCTAssertEqual(shown.time, "nothing new for 40 seconds")
        var again = wait
        again.advance(to: 1.3e9, at: at(53))
        XCTAssertFalse(again.isStalled(at: at(54)))
    }

    func testABarNeverRunsBackwardsOrPastItsEnd() {
        var wait = WaitProgress(.share, startedAt: start)
        wait.advance(to: 0.5, at: at(1))
        wait.advance(to: 0.3, at: at(2))
        wait.advance(to: .nan, at: at(3))
        XCTAssertEqual(wait.fraction, 0.5)
        wait.advance(to: 1.7, at: at(4))
        let end = wait.reading(at: at(60), locale: us)
        XCTAssertEqual(end, WaitReading(fraction: 1, amount: "100\u{00A0}%", time: nil, isStalled: false), "a finished wait is not stalled")
    }

    func testAWholeThatIsLearnedLaterIsTaken() {
        var wait = WaitProgress(.count("frames"), total: 0, startedAt: start)
        XCTAssertNil(wait.total, "no whole of nothing")
        wait.advance(to: 10, total: 40, at: at(1))
        XCTAssertEqual(wait.fraction, 0.25)
        XCTAssertEqual(wait.reading(at: at(1)).amount, "10 of 40 frames")
    }

    func testAHugeOrBrokenCountIsNoCrash() {
        var wait = WaitProgress(.bytes, total: .infinity, startedAt: start)
        XCTAssertNil(wait.total)
        wait.advance(to: 1e300, at: at(1))
        XCTAssertNotNil(wait.reading(at: at(1)).amount)
    }

    func testManyReportsKeepFewSamples() {
        // The window's rate at ten thousand reports, and equal waits stay equal values: nothing grows with the reports.
        var wait = WaitProgress(.share, startedAt: start)
        for tick in 1...10_000 { wait.advance(to: Double(tick) / 20_000, at: at(Double(tick) / 100)) }
        XCTAssertEqual(wait.secondsLeft(at: at(100)) ?? 0, 100, accuracy: 0.5)
        XCTAssertLessThanOrEqual(wait.sampleCount, 35)
    }
}
