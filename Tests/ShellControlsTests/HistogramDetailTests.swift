import XCTest
@testable import ShellControls

/// What a histogram is counted from at any zoom, and which part of the range it shows. Red before: the bins were 96 over the whole range
/// whatever the image. One hot pixel made one bar of it, and an 8-bit image a comb.
nonisolated final class HistogramDetailTests: XCTestCase {
    /// 256 levels in 96 bins, two in one and three in the next: np.histogram of this image runs from 200 to 300 and back in every third bar.
    func testAnEvenEightBitImageIsFlat() {
        let detail = HistogramDetail(levels: Array(repeating: 100, count: 256))
        let bars = detail.counts(in: HistogramPart.whole, bins: 96)
        XCTAssertEqual(bars.count, 96)
        for bar in bars { XCTAssertEqual(bar, 25600.0 / 96, accuracy: 1e-6) }
        XCTAssertTrue(detail.isComplete)
    }

    func testEveryValueIsCountedOnceWhateverThePart() {
        let levels = (0..<1000).map { UInt32(($0 * 7919) % 613) }, all = Double(levels.reduce(0, +))
        let detail = HistogramDetail(levels: levels)
        XCTAssertEqual(detail.counts(in: HistogramPart.whole, bins: 96).reduce(0, +), all, accuracy: 1e-6)
        let parts: [ClosedRange<Float>] = [0...0.125, 0.125...0.5, 0.5...1]
        XCTAssertEqual(parts.map { detail.counts(in: $0, bins: 7).reduce(0, +) }.reduce(0, +), all, accuracy: 1e-6)
    }

    /// Counts of a few electrons: each number a step as wide as the next, none of them split by an empty bar.
    func testFewLevelsAreSteps() {
        let bars = HistogramDetail(levels: [8, 4, 2, 6]).counts(in: HistogramPart.whole, bins: 8)
        XCTAssertEqual(bars, [4, 4, 2, 2, 1, 1, 3, 3])
        XCTAssertEqual(HistogramDetail(levels: [8, 4, 2, 6]).counts(in: 0.25...0.75, bins: 2), [4, 2])
        XCTAssertEqual(HistogramDetail(levels: [8, 4, 2, 6]).counts(in: 0...1, bins: 0), [])
    }

    func testASampleIsCountedAtItsPlaces() {
        let detail = HistogramDetail(sorted: [0, 0.1, 0.25, 0.25, 0.5, 0.74, 0.75, 1])
        XCTAssertEqual(detail.counts(in: HistogramPart.whole, bins: 4), [2, 2, 2, 2], "a value on an edge belongs to the bar that begins there")
        XCTAssertEqual(detail.counts(in: 0.25...0.75, bins: 2), [2, 3], "and the last bar holds the part's end")
        XCTAssertEqual(HistogramDetail(sorted: []).counts(in: HistogramPart.whole, bins: 3), [0, 0, 0])
        XCTAssertFalse(detail.isComplete, "a sample does not replace the caller's bins over the whole range")
        XCTAssertEqual(HistogramDetail(levels: [], orSorted: [0, 1]), HistogramDetail(sorted: [0, 1]))
        XCTAssertEqual(HistogramDetail(levels: [4, 2], orSorted: [0, 1]), HistogramDetail(levels: [4, 2]))
    }

    /// The image that was seen on the iPad: 273 to 1,000,000 with one pixel at the top, its window 383 to 1616.
    func testOneHotPixelLeavesTheHandlesApart() {
        let span: Float = 1_000_000 - 273
        let low = (383 - 273) / span, high = (1616 - 273) / span
        let part = HistogramPart.around(low: low, high: high)
        XCTAssertEqual(part.lowerBound, 0, "nothing lies under the range's own end")
        XCTAssertEqual(part.upperBound * span + 273, 2232.5, accuracy: 1)
        XCTAssertEqual(HistogramPart.place(of: high, in: part) - HistogramPart.place(of: low, in: part), 0.63, accuracy: 0.01, "of the chart's width; it was 0.001")
        XCTAssertEqual(HistogramPart.fraction(at: HistogramPart.place(of: high, in: part), in: part), high, accuracy: 1e-7)
    }

    func testAWindowOfAQuarterOrMoreIsSeenInTheWhole() {
        XCTAssertEqual(HistogramPart.around(low: 0.1, high: 0.35), HistogramPart.whole)
        XCTAssertEqual(HistogramPart.around(low: 0, high: 1), HistogramPart.whole)
        XCTAssertEqual(HistogramPart.around(low: 0.4, high: 0.6).lowerBound, 0.3, accuracy: 1e-6)
        XCTAssertEqual(HistogramPart.around(low: 0.4, high: 0.6).upperBound, 0.7, accuracy: 1e-6)
        XCTAssertEqual(HistogramPart.around(low: 0.95, high: 1).upperBound, 1)
        XCTAssertEqual(HistogramPart.around(low: 0.5, high: 0.5), HistogramPart.whole, "an empty window has no part")
        XCTAssertEqual(HistogramPart.around(low: .nan, high: 0.5), HistogramPart.whole)
    }

    /// The chart does not move under a handle that was let go, until the window no longer sits well in it.
    func testThePartStaysUntilTheWindowLeavesIt() {
        let part: ClosedRange<Float> = 0.02...0.06
        XCTAssertEqual(HistogramPart.around(low: 0.03, high: 0.05, last: part), part)
        XCTAssertEqual(HistogramPart.around(low: 0.03, high: 0.036, last: part), part, "narrower, but still an eighth of it")
        let closer = HistogramPart.around(low: 0.03, high: 0.034, last: part)
        XCTAssertEqual(closer.lowerBound, 0.028, accuracy: 1e-6)
        XCTAssertEqual(closer.upperBound, 0.036, accuracy: 1e-6)
        // Dragged to the end: there is more beyond, and the next drag reaches it.
        let further = HistogramPart.around(low: 0.03, high: 0.06, last: part)
        XCTAssertEqual(further.upperBound, 0.075, accuracy: 1e-6)
        XCTAssertEqual(HistogramPart.around(low: 0.03, high: 0.9, last: part), HistogramPart.whole)
        XCTAssertEqual(HistogramPart.around(low: 0, high: 0.03, last: 0...0.06), 0...0.06, "the range's own end is no end to leave")
        XCTAssertEqual(HistogramPart.around(low: 0.2, high: 0.4, last: HistogramPart.whole), HistogramPart.whole)
    }

    /// The chart stores the part that it shows and asks again with it: the answer must be the same one.
    func testAPartFitsItsOwnWindow() {
        for low in stride(from: Float(0), to: 1, by: 0.037) {
            for width in [Float(1e-6), 1e-4, 0.003, 0.1, 0.24, 0.26, 0.9] where low + width <= 1 {
                let part = HistogramPart.around(low: low, high: low + width)
                XCTAssertEqual(HistogramPart.around(low: low, high: low + width, last: part), part, "\(low), \(width)")
            }
        }
    }
}
