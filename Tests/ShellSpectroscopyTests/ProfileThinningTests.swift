//
//  ProfileThinningTests.swift
//  The profile chart draws at most 2 × buckets marks for a long line and keeps every run's extremes (EMSuite/EMSuiteUI#129): one LineMark per
//  sample made each redraw cost the line's length.
//

import XCTest
@testable import ShellSpectroscopy

nonisolated final class ProfileThinningTests: XCTestCase {

    private func series(_ values: [Double]) -> ProfileSeries {
        ProfileSeries(id: "a", name: "Mg", color: RegionColor(red: 1, green: 0, blue: 0), values: values, spacing: 0.5)
    }

    func testAShortProfileIsDrawnSampleBySample() {
        let values = (0..<1000).map { Double($0 % 7) }
        let points = series(values).plotted(buckets: 512)
        XCTAssertEqual(points.map(\.index), Array(0..<1000))
        XCTAssertEqual(points.map(\.value), values)
    }

    func testALongProfileIsThinnedAndKeepsANarrowPeakAndDip() {
        var values = (0..<20_000).map { sin(Double($0) / 300) }
        values[7_777] = 50
        values[12_345] = -50
        let points = series(values).plotted(buckets: 512)
        XCTAssertLessThanOrEqual(points.count, 1024)
        XCTAssertTrue(points.contains(ProfileSeries.Point(index: 7_777, value: 50)))
        XCTAssertTrue(points.contains(ProfileSeries.Point(index: 12_345, value: -50)))
        XCTAssertEqual(points.map(\.index), points.map(\.index).sorted(), "the points stay in their order along the line")
        XCTAssertEqual(Set(points.map(\.index)).count, points.count, "no sample twice")
        XCTAssertEqual(points.first?.index, 0)
    }

    func testAThinnedRunSkipsNaN() {
        var values = [Double](repeating: 1, count: 4_000)
        for i in 0..<8 { values[i] = .nan }
        let points = series(values).plotted(buckets: 512)
        XCTAssertFalse(points.contains { $0.value.isNaN })
    }

    /// Nothing was measured there, so neither the curve nor its fill goes on across it.
    func testAMissingSampleBreaksTheCurve() {
        XCTAssertEqual(series([1, 2, .nan, 3, .nan, .nan, 4, 5]).runs().map { $0.map(\.index) }, [[0, 1], [3], [6, 7]])
        XCTAssertEqual(series([.nan, .nan]).runs(), [])
        XCTAssertEqual(series([1, 2, 3]).runs().map(\.count), [3])
    }

    /// The gap is there too where the line is long and its samples are thinned: a run ends at a missing sample that no mark was drawn for.
    func testAGapInALongProfileStaysAGap() {
        var values = (0..<4_000).map { Double($0 % 5) }
        for i in 1_000..<1_100 { values[i] = .nan }
        values[3_001] = .nan
        let runs = series(values).runs(buckets: 512)
        XCTAssertEqual(runs.count, 3)
        XCTAssertLessThan(runs[0].last?.index ?? .max, 1_000)
        XCTAssertGreaterThanOrEqual(runs[1].first?.index ?? 0, 1_100)
        XCTAssertLessThan(runs[1].last?.index ?? .max, 3_001)
        XCTAssertGreaterThan(runs[2].first?.index ?? 0, 3_001)
    }
}
