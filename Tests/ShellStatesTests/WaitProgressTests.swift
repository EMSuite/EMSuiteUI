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

    /// 100 a second from `begin` on, ten reports a second.
    private func work(_ wait: inout WaitProgress, from begin: TimeInterval, for seconds: TimeInterval) {
        let done = wait.done
        for tick in 1...Int(seconds * 10) { wait.advance(to: done + Double(tick) * 10, at: at(begin + Double(tick) / 10)) }
    }

    func testTheSilenceBeforeTheFirstReportIsNotTheRate() {
        // A drive that takes a minute to wake up, then 100 a second.
        var wait = WaitProgress(.count("patterns"), total: 10_000, startedAt: start)
        work(&wait, from: 60, for: 5)
        XCTAssertEqual(wait.secondsLeft(at: at(65)) ?? 0, 95, accuracy: 1)
    }

    func testAPauseIsNotTheRate() {
        var wait = WaitProgress(.count("patterns"), total: 10_000, startedAt: start)
        work(&wait, from: 0, for: 30)
        work(&wait, from: 90, for: 5)
        XCTAssertEqual(wait.secondsLeft(at: at(95)) ?? 0, 65, accuracy: 1)
    }

    func testWorkThatReportsSeldomIsNotStandingStill() {
        // One report every 12 seconds, as an iteration gives.
        var wait = WaitProgress(.count("iterations"), total: 20, startedAt: start)
        for turn in 1...5 { wait.advance(to: Double(turn), at: at(Double(turn) * 12)) }
        XCTAssertFalse(wait.isStalled(at: at(71)))
        for since in [0.0, 6, 11.9] {
            XCTAssertEqual(wait.secondsLeft(at: at(60 + since)) ?? 0, 180, accuracy: 1, "\(since) seconds after a report")
        }
        XCTAssertTrue(wait.isStalled(at: at(60 + 40)), "three times the usual gap")
    }

    func testOneLongPauseDoesNotHideTheNextOne() {
        var wait = WaitProgress(.count("iterations"), total: 100, startedAt: start)
        for turn in 1...4 { wait.advance(to: Double(turn), at: at(Double(turn) * 5)) }
        wait.advance(to: 5, at: at(620))
        XCTAssertTrue(wait.isStalled(at: at(650)))
    }

    func testAPauseAfterTheFirstReportDoesNotHideTheNextOne() {
        var wait = WaitProgress(.count("iterations"), total: 100, startedAt: start)
        wait.advance(to: 1, at: at(5))
        for turn in 0...5 { wait.advance(to: Double(turn) + 2, at: at(605 + Double(turn) * 5)) }
        XCTAssertTrue(wait.isStalled(at: at(630 + 120)))
    }

    func testReportsInBurstsAreMeasuredFromBurstToBurst() {
        // Eight chunks together every 12 seconds: 240 chunks take 360 seconds.
        var wait = WaitProgress(.count("chunks"), total: 240, startedAt: start)
        for burst in 1...12 {
            for chunk in 0..<8 { wait.advance(to: Double(burst * 8 - 7 + chunk), at: at(Double(burst) * 12 + Double(chunk) * 0.01)) }
            guard let left = wait.secondsLeft(at: at(Double(burst) * 12 + 3)) else {
                XCTAssertLessThanOrEqual(burst, 2, "no time until a second burst can be measured")
                continue
            }
            XCTAssertEqual(left, Double(30 - burst) * 12, accuracy: 6)
        }
    }

    func testADrawingStartsEmptyWhereTheWholeIsKnown() {
        XCTAssertEqual(WaitProgress(.bytes, total: 100, startedAt: start).filled, 0)
        XCTAssertNil(WaitProgress(.bytes, startedAt: start).filled)
    }

    func testCountsAreGroupedAndPercentsKeepTheirLastOne() {
        var wait = WaitProgress(.count("patterns"), total: 262_144, startedAt: start)
        wait.advance(to: 65_536, at: at(1))
        XCTAssertEqual(wait.reading(at: at(1), locale: us).amount, "65,536 of 262,144 patterns")
        for whole in 0...100 { XCTAssertEqual(StateWords.percent(Double(whole) / 100), whole) }
        XCTAssertEqual(StateWords.percent(0.9999), 99, "100 means done")
    }
}
