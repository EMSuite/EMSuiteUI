import CoreGraphics
import SwiftUI
import XCTest
@testable import ShellControls

/// A mark's meaning is in its shape and in its colour, and it keeps its size on screen; how it looks is in ShellSnapshotTests.
nonisolated final class PictureMarksTests: XCTestCase {

    func testEachSpotMarkIsToldApartWithoutColour() {
        XCTAssertTrue(SpotMark.found.dash.isEmpty)
        XCTAssertFalse(SpotMark.unexplained.dash.isEmpty, "a dashed ring beside a solid one")
        let place = [CGPoint(x: 50, y: 40)]
        XCTAssertEqual(SpotMark.found.path(at: place).boundingRect.width, 17, accuracy: 1e-9)
        XCTAssertEqual(SpotMark.predicted.path(at: place).boundingRect.width, 3.6, accuracy: 1e-9, "a dot, not a small ring")
    }

    func testAMarkKeepsItsSizeOnScreenAndARingTheProbesSize() {
        let place = [CGPoint(x: 50, y: 40)]
        for zoom in [0.5, 1, 4, 32] as [CGFloat] {
            XCTAssertEqual(SpotMark.found.path(at: place, zoom: zoom).boundingRect.width * zoom, 17, accuracy: 1e-9, "\(zoom)")
            XCTAssertEqual(SpotMark.predicted.path(at: place, radius: 30, zoom: zoom).boundingRect.width * zoom, 3.6, accuracy: 1e-9, "\(zoom): no probe size for a dot")
            XCTAssertEqual(SpotMark.found.path(at: place, radius: 6, zoom: zoom).boundingRect.width, 12, accuracy: 1e-9, "\(zoom): the probe grows with the picture")
        }
    }

    func testEveryPlaceIsInTheOnePath() {
        let path = SpotMark.found.path(at: [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 60)])
        XCTAssertEqual(path.boundingRect, CGRect(x: -8.5, y: -8.5, width: 117, height: 77))
        XCTAssertTrue(SpotMark.found.path(at: []).isEmpty)
    }

    /// The dot says "it lies off", so it shows only where the eye can see that.
    func testAPredictionShowsInItsRingOnlyWhereItLiesOff() {
        let found = CGPoint(x: 10, y: 10)
        XCTAssertFalse(SpotMark.showsPrediction(CGPoint(x: 11, y: 11), foundAt: found))
        XCTAssertTrue(SpotMark.showsPrediction(CGPoint(x: 11, y: 11), foundAt: found, zoom: 2), "zoomed in, the same offset is seen")
        XCTAssertTrue(SpotMark.showsPrediction(CGPoint(x: 13, y: 10), foundAt: found))
    }

    /// Black data end where the dark ground begins, and a white map where the light one does.
    func testTheGroundIsNeitherBlackNorWhite() {
        for (scheme, edge) in [(ColorScheme.dark, 0.0), (.light, 255)] {
            let ground = PictureStage.rgb(in: scheme)
            for channel in [ground.red, ground.green, ground.blue] { XCTAssertGreaterThanOrEqual(abs(channel - edge), 18) }
        }
    }
}
