import ShellControls
import SwiftUI
import XCTest
@testable import ShellLayout

/// A panel's header gives up whole parts and keeps its name (#356).
nonisolated final class PanelHeaderTests: XCTestCase {
    private static let name = "Pattern"

    /// Mutation: the name yields to what stands beside it, as it did -> red.
    func testAShortNameIsWholeAtEveryWidthAndALongOneGivesWayDownToItsShare() {
        for offered in [CGFloat?.none, 0, 20, 100, 1000] {
            XCTAssertEqual(PanelNameLayout.width(offered: offered, whole: 52, keeps: 160), 52)
        }
        XCTAssertEqual(PanelNameLayout.width(offered: nil, whole: 400, keeps: 160), 400)
        XCTAssertEqual(PanelNameLayout.width(offered: 1000, whole: 400, keeps: 160), 400)
        XCTAssertEqual(PanelNameLayout.width(offered: 250, whole: 400, keeps: 160), 250)
        XCTAssertEqual(PanelNameLayout.width(offered: 0, whole: 400, keeps: 160), 160)
    }

    @MainActor private func nameWidth() -> CGFloat {
        PlatformHostingController(rootView: Text(Self.name).font(.headline).fixedSize())
            .sizeThatFits(in: CGSize(width: 1000, height: 100)).width
    }

    /// Controls that take every point they get leave the name whole, and the picture keeps the panel's width.
    @MainActor func testGreedyControlsLeaveTheNameWhole() {
        let needed = nameWidth()
        XCTAssertGreaterThan(needed, 30, "the name was measured")
        for width in stride(from: CGFloat(180), through: 660, by: 60) {
            let controls = PlatformProbe(frame: .zero), picture = PlatformProbe(frame: .zero)
            let stage = ProbeStage(size: CGSize(width: width, height: 240)) {
                CentrePanel(title: Self.name, toolLine: PictureToolLine(name: "Spot tool", instruction: "Click a spot to measure it.")) {
                    ProbeView(view: picture)
                } controls: {
                    ProbeView(view: controls).frame(maxWidth: .infinity)
                } readout: {
                    Text("0.0999 nm⁻¹/px")
                }
            }
            XCTAssertGreaterThanOrEqual(stage.frame(of: controls).minX, (LayoutPolicy.centrePanelPadding + needed).rounded(.down), "\(width) pt")
            XCTAssertEqual(stage.frame(of: picture).width, width - 2 * LayoutPolicy.centrePanelPadding, "\(width) pt")
        }
    }

    /// Mutation: the header without its minimum of 0 -> the panel gets wider than its place, and the picture with it.
    @MainActor func testControlsThatAreTooWideDoNotMoveThePicture() {
        let picture = PlatformProbe(frame: .zero)
        let stage = ProbeStage(size: CGSize(width: 180, height: 240)) {
            CentrePanel(title: Self.name) {
                ProbeView(view: picture)
            } controls: {
                Color.clear.frame(width: 400, height: 10)
            }
        }
        let frame = stage.frame(of: picture)
        XCTAssertEqual(frame.minX, LayoutPolicy.centrePanelPadding)
        XCTAssertEqual(frame.width, 180 - 2 * LayoutPolicy.centrePanelPadding)
    }

    /// A file's name shortens before a value goes. Mutation: the title asked before the readout -> the readout is not there.
    @MainActor func testALongNameLeavesTheReadoutItsPlace() {
        for width in stride(from: CGFloat(360), through: 600, by: 40) {
            let readout = PlatformProbe(frame: .zero)
            let stage = ProbeStage(size: CGSize(width: width, height: 240)) {
                CentrePanel(title: String(repeating: "twinned_nanowire_", count: 8) + "0042.dm4") {
                    Color.clear
                } readout: {
                    ProbeView(view: readout).frame(width: 120, height: 12)
                }
            }
            XCTAssertTrue(stage.shows(readout), "\(width) pt")
            XCTAssertEqual(stage.frame(of: readout).width, 120, "\(width) pt")
            XCTAssertLessThanOrEqual(stage.frame(of: readout).maxX, width - LayoutPolicy.centrePanelPadding, "\(width) pt")
        }
    }

    /// Mutation: the readout outside its `ViewThatFits` -> it is squeezed instead of left out.
    @MainActor func testTheReadoutIsWholeOrNotThere() {
        var seen: [Bool] = []
        for width in stride(from: CGFloat(100), through: 400, by: 20) {
            let readout = PlatformProbe(frame: .zero)
            let stage = ProbeStage(size: CGSize(width: width, height: 240)) {
                CentrePanel(title: Self.name) {
                    Color.clear
                } readout: {
                    ProbeView(view: readout).frame(width: 120, height: 12)
                }
            }
            let isShown = stage.shows(readout)
            if isShown {
                let frame = stage.frame(of: readout)
                XCTAssertEqual(frame.width, 120, "\(width) pt")
                XCTAssertLessThanOrEqual(frame.maxX, width - LayoutPolicy.centrePanelPadding, "\(width) pt")
            }
            seen.append(isShown)
        }
        XCTAssertEqual(seen.first, false)
        XCTAssertEqual(seen.last, true)
        XCTAssertEqual(seen, seen.sorted { !$0 && $1 }, "once there is room it stays")
    }
}
