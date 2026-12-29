import CoreGraphics
import XCTest
@testable import ShellSpectroscopy

/// The scales under the EDS spectrum's curves (`EDXSpectrumScale`): 1 to 3 keV across 400 points, 1000 counts up 200.
nonisolated final class EDXSpectrumScaleTests: XCTestCase {
    private let scale = EDXSpectrumScale(window: 1...3, area: CGRect(x: 50, y: 30, width: 400, height: 200), top: 1000)

    func testAnEnergyGoesAcrossAndACountUp() {
        XCTAssertEqual([1, 2, 3].map(scale.x), [50, 250, 450])
        XCTAssertEqual([0, 500, 1000].map(scale.y), [230, 130, 30])
        XCTAssertEqual(scale.y(-20), 230, "nothing is drawn under the base line")
    }

    /// Red before: a peak higher than the plot had a flat roof on its edge, as a saturated one has.
    func testAPeakHigherThanThePlotLeavesItAtTheTop() {
        XCTAssertEqual(scale.y(1500), -70)
        XCTAssertLessThan(scale.y(3000), scale.y(1500), "its flank goes on")
        XCTAssertEqual(scale.y(1e9), scale.y(1e12), "but not without end")
    }

    /// The channel at or before each edge and the one after it, so that the line reaches both, and none the spectrum does not have.
    func testTheChannelsOfAWindow() {
        XCTAssertEqual(scale.channels(from: 0, step: 0.008, count: 4096), 125..<376)
        XCTAssertEqual(scale.channels(from: 0.004, step: 0.008, count: 4096), 124..<376)
        XCTAssertEqual(scale.channels(from: 0, step: 0.008, count: 200), 125..<200, "the spectrum ends inside the window")
        XCTAssertTrue(scale.channels(from: 5, step: 0.008, count: 4096).isEmpty, "it starts after it")
        XCTAssertTrue(scale.channels(from: 0, step: 0, count: 4096).isEmpty)
    }
}
