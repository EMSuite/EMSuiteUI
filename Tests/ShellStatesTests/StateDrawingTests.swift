//
//  StateDrawingTests.swift
//  Plan 2.22: the drawings stay inside their frame, are light enough to redraw, and fill from the top as a file arrives.
//

import Foundation
import XCTest
@testable import ShellStates

nonisolated final class StateDrawingTests: XCTestCase {
    func testEveryDrawingStaysInItsFrame() {
        for drawing in StateDrawing.allCases {
            XCTAssertFalse(drawing.marks.isEmpty, drawing.rawValue)
            XCTAssertLessThan(drawing.marks.count, 400, drawing.rawValue)
            for mark in drawing.marks {
                XCTAssertTrue((0...1).contains(mark.strength), drawing.rawValue)
                let (points, reach): ([StateDrawing.Point], Double) = switch mark {
                case .dot(let p, let radius, _): ([p], radius)
                case .area(let points, _): (points, 0)
                case .line(let points, let width, _): (points, width / 2)
                }
                for p in points {
                    XCTAssertTrue(p.x - reach >= 0 && p.x + reach <= StateDrawing.width && p.y - reach >= 0 && p.y + reach <= StateDrawing.height,
                                  "\(drawing.rawValue): \(p)")
                }
            }
        }
    }

    func testTheGrainsCoverTheFrameWithoutOverlap() {
        let areas = StateDrawing.map.marks.map { mark -> Double in
            guard case .area(let p, _) = mark else { return 0 }
            return abs(p.indices.reduce(0) { $0 + p[$1].x * p[($1 + 1) % p.count].y - p[($1 + 1) % p.count].x * p[$1].y }) / 2
        }
        XCTAssertEqual(areas.count, 14)
        let frame = (StateDrawing.width - 8) * (StateDrawing.height - 8)
        XCTAssertGreaterThan(areas.reduce(0, +), 0.88 * frame)
        XCTAssertLessThan(areas.reduce(0, +), frame)
    }

    func testAWaitFillsTheDrawingFromTheFirstMark() {
        XCTAssertEqual(StateDrawing.share(of: 0, in: 100, filled: nil), 1, "an empty pane's drawing stands in full")
        XCTAssertEqual(StateDrawing.share(of: 24, in: 100, filled: 0.25), 1)
        XCTAssertLessThan(StateDrawing.share(of: 25, in: 100, filled: 0.25), 0.5)
        XCTAssertEqual(StateDrawing.share(of: 99, in: 100, filled: 1), 1)
        XCTAssertEqual(StateDrawing.share(of: 2, in: 3, filled: 0.1), 1, "a spectrum is one curve and does not fill")
    }
}
