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

    /// A phase says how bright each of its spots should be; the dot shows it, and a weak spot is still seen.
    func testAPredictedSpotIsAsLargeAsItShouldBeBright() {
        let places = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0)]
        func width(_ mark: SpotMark, _ strength: Double) -> CGFloat { mark.path(at: [places[0]], strengths: [strength]).boundingRect.width }
        for mark in [SpotMark.predicted, .secondPhase] {
            XCTAssertGreaterThanOrEqual(width(mark, 0), 2.4, "\(mark)")
            XCTAssertGreaterThan(width(mark, 1), 1.9 * width(mark, 0), "\(mark)")
            XCTAssertLessThan(width(mark, 1), 2 * SpotMark.ringRadius, "\(mark): inside the ring of the spot it explains")
        }
        for (strength, radius) in [(0.0, 1.2), (0.25, 2.3), (1, 3.4), (.nan, 1.2), (7, 3.4)] {
            XCTAssertEqual(width(.predicted, strength), 2 * radius, accuracy: 1e-9, "\(strength)")
            XCTAssertEqual(SpotMark.dotRadius(strength: strength), radius, accuracy: 1e-9, "\(strength)")
        }
        // A path of several pieces keeps them in single precision.
        XCTAssertEqual(SpotMark.predicted.path(at: places, strengths: [1]).boundingRect.maxX, 101.8, accuracy: 1e-4, "one without a strength is a plain dot")
        XCTAssertEqual(SpotMark.found.path(at: places, strengths: [0, 1]), SpotMark.found.path(at: places), "a found spot shows its own brightness")
    }

    /// A second phase's spots differ from the first's in shape as well as in colour, and double diffraction's from both in being hollow.
    func testASecondPhaseIsADiamondAndDoubleDiffractionIsHollow() {
        let place = [CGPoint(x: 50, y: 40)]
        let dot = SpotMark.predicted.path(at: place), diamond = SpotMark.secondPhase.path(at: place)
        XCTAssertEqual(diamond.boundingRect.width, 6.5, accuracy: 1e-9)
        XCTAssertTrue(dot.contains(CGPoint(x: 51.2, y: 41.2)), "a dot is round")
        XCTAssertFalse(SpotMark.secondPhase.path(at: place, strengths: [0]).contains(CGPoint(x: 51.5, y: 41.5)), "a diamond has no such corner")
        XCTAssertNotEqual(SpotMark.predicted.ink, SpotMark.secondPhase.ink)
        let hollow = SpotMark.predicted.path(at: place, strengths: [1], hollow: true).boundingRect.width
        XCTAssertEqual(hollow, SpotMark.predicted.path(at: place, strengths: [0], hollow: true).boundingRect.width, "all of one size: nothing says how bright")
        XCTAssertGreaterThan(hollow, 2 * SpotMark.dotRadius, "wide enough to see into")
        XCTAssertEqual(SpotMark.found.path(at: place, hollow: true), SpotMark.found.path(at: place), "a ring is hollow in any case")
    }

    /// The mark in hand is heavier, and Increase Contrast makes every line half as wide again; a hollow dot stays open under both.
    /// Mutation: a width that takes neither - red.
    func testALineIsHeavierForTheMarkInHandAndUnderIncreaseContrast() {
        for mark in SpotMark.allCases {
            XCTAssertEqual(mark.lineWidth(), PictureLook.markWidth)
            XCTAssertGreaterThan(mark.lineWidth(selected: true), mark.lineWidth())
            for hollow in [false, true] {
                XCTAssertEqual(mark.lineWidth(hollow: hollow, increasedContrast: true), 1.5 * mark.lineWidth(hollow: hollow), accuracy: 1e-9, "\(mark)")
            }
        }
        XCTAssertLessThan(SpotMark.predicted.lineWidth(hollow: true), PictureLook.markWidth)
        XCTAssertGreaterThan(2 * SpotMark.hollowRadius - SpotMark.predicted.lineWidth(hollow: true, increasedContrast: true), 2, "its middle stays open")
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
