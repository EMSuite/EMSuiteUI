// How the spectroscopy rooms lie in a window of any shape: the panes' shares, the mix beside or above the maps, the lower pane, and
// the periodic table with cells a finger can hit.

import CoreGraphics
import XCTest
@testable import ShellSpectroscopy

nonisolated final class RoomArrangementTests: XCTestCase {
    func testTheDividerFollowsTheFingerFromWhereItIsDrawn() {
        let limits: PaneShare.Limits = (0.2, 0.7)
        XCTAssertEqual(PaneShare.moved(0.5, by: 100, usable: 1000, limits: limits), 0.6, accuracy: 1e-9)
        XCTAssertEqual(PaneShare.moved(0.5, by: 900, usable: 1000, limits: limits), 0.7, accuracy: 1e-9)
        XCTAssertEqual(PaneShare.moved(0.9, by: -100, usable: 1000, limits: limits), 0.6, accuracy: 1e-9, "stored at 0.9, drawn at 0.7")
        XCTAssertEqual(PaneShare.moved(0.5, by: 100, usable: 0, limits: limits), 0.5)
        XCTAssertEqual(PaneShare.percent(0.9, limits: limits), 70)
    }

    func testTheDividersZoneIsAFingerWideAtItsHandle() {
        let side = PaneDividerZone.rects(.sideBySide, in: CGRect(x: 300, y: 0, width: 1, height: 600))
        XCTAssertTrue(side.contains { $0.contains(CGPoint(x: 280, y: 300)) }, "22 pt either side of the handle")
        XCTAssertFalse(side.contains { $0.contains(CGPoint(x: 280, y: 50)) }, "away from it the panes keep their own drags")
        XCTAssertTrue(side.contains { $0.contains(CGPoint(x: 292, y: 50)) })
        let stacked = PaneDividerZone.rects(.stacked, in: CGRect(x: 0, y: 400, width: 800, height: 1))
        XCTAssertTrue(stacked.contains { $0.contains(CGPoint(x: 360, y: 381)) })
        XCTAssertFalse(stacked.contains { $0.contains(CGPoint(x: 100, y: 381)) })
        XCTAssertTrue(stacked.contains { $0.width >= 44 && $0.height >= 44 })
    }

    func testTheMixStandsAboveTheMapsInAnUprightWindow() {
        XCTAssertFalse(MapsArrangement.isStacked(count: 4, aspect: 1, in: CGSize(width: 1100, height: 450)))
        XCTAssertTrue(MapsArrangement.isStacked(count: 4, aspect: 1, in: CGSize(width: 500, height: 800)))
        XCTAssertFalse(MapsArrangement.isStacked(count: 0, aspect: 1, in: CGSize(width: 500, height: 800)))
        XCTAssertFalse(MapsArrangement.isStacked(count: 4, aspect: 1, in: .zero))
    }

    /// A window 1389 pt wide with the sidebar, the settings and the tool strip leaves the block about 763 pt; the mix had a fixed 0.32 of it.
    func testTheMixTakesTheRoomItsPictureNeeds() {
        func tile(_ count: Int, _ aspect: CGFloat, _ size: CGSize, beside mix: CGFloat) -> CGFloat {
            FittedTileLayout.best(count: count, aspect: aspect, in: CGSize(width: size.width - mix - 16, height: size.height - 16)).tile.width
        }
        for (count, aspect, height) in [(4, CGFloat(4) / 3, CGFloat(440)), (3, 4 / 3, 440), (4, 1, 520), (6, 1, 520), (8, 1.5, 440)] {
            let size = CGSize(width: 763, height: height)
            let mix = MapsArrangement.mixWidth(count: count, aspect: aspect, in: size, smallestTile: MapsArrangement.tile)
            XCTAssertGreaterThanOrEqual(mix - 16, 500, "\(count) maps, aspect \(aspect)")
            XCTAssertLessThanOrEqual((mix - 16) / aspect, height - 16 + 1, "no wider than its picture")
            XCTAssertGreaterThanOrEqual(tile(count, aspect, size, beside: mix), MapsArrangement.tile, "\(count) maps, aspect \(aspect)")
        }
        // Where the maps cannot reach that width, the mix keeps a third and the maps what is left.
        let small = CGSize(width: 420, height: 300)
        XCTAssertGreaterThanOrEqual(MapsArrangement.mixWidth(count: 9, aspect: 1, in: small, smallestTile: 160), 140)
        XCTAssertLessThanOrEqual(MapsArrangement.mixWidth(count: 9, aspect: 1, in: small, smallestTile: 160), 420)
        XCTAssertEqual(MapsArrangement.mixWidth(count: 4, aspect: 1, in: .zero, smallestTile: 160), 0)
    }

    func testTheSpectrumAndTheResultsNeedTheirLeastWidths() {
        XCTAssertTrue(LowerPane.showsBoth(width: 581, spectrum: 280, results: 300))
        XCTAssertFalse(LowerPane.showsBoth(width: 580, spectrum: 280, results: 300))
    }

    /// Every element once in either form, each row as wide as its block, no cell under 44 pt where the sheet has room.
    func testEveryElementIsOnTheTableOnceAtAnyWidth() {
        for width in [CGFloat(300), 458, 700, 826, 1200] {
            let blocks = PeriodicTouchTable.blocks(width: width)
            XCTAssertEqual(blocks.flatMap { $0.rows.joined().compactMap { $0 } }.sorted(), Array(1...118), "width \(width)")
            for block in blocks {
                XCTAssertTrue(block.rows.allSatisfy { $0.count == block.columns }, "\(block.id) at \(width)")
                let cell = PeriodicTouchTable.cellWidth(available: width, columns: block.columns)
                if width >= 458 { XCTAssertEqual(cell, 44, "\(block.id) at \(width)") } else { XCTAssertGreaterThanOrEqual(cell, 24) }
                XCTAssertLessThanOrEqual(PeriodicTouchTable.width(columns: block.columns, cell: cell), width)
            }
            XCTAssertEqual(Set(blocks.map(\.id)).count, blocks.count)
        }
        XCTAssertEqual(PeriodicTouchTable.blocks(width: 826).first?.columns, 18)
        XCTAssertEqual(PeriodicTouchTable.blocks(width: 825).first?.columns, 8)
    }

    /// In the accessibility text sizes the cells grow as far as ten in a row allow, the same in every block, and never leave the sheet.
    func testTheLargeCellsAreOneSizeAndFit() {
        for width in [CGFloat(408), 748, 1000, 1400] {
            let blocks = PeriodicTouchTable.blocks(width: width, isLarge: true)
            XCTAssertEqual(blocks.flatMap { $0.rows.joined().compactMap { $0 } }.sorted(), Array(1...118))
            let cells = Set(blocks.map { PeriodicTouchTable.largeCellWidth(available: width, columns: $0.columns) })
            XCTAssertEqual(cells.count, 1, "width \(width)")
            for block in blocks { XCTAssertLessThanOrEqual(PeriodicTouchTable.width(columns: block.columns, cell: cells.first ?? 0), width) }
        }
        XCTAssertEqual(PeriodicTouchTable.largeCellWidth(available: 748, columns: 8), 72)
        XCTAssertEqual(PeriodicTouchTable.blocks(width: 1000, isLarge: true).first?.columns, 8, "18 large cells need 1330 pt")
    }

    func testTheChipsWrap() {
        let chip = CGSize(width: 50, height: 44)
        let placed = FlowLines.place([chip, chip, chip], width: 110, spacing: 8)
        XCTAssertEqual(placed.origins, [CGPoint(x: 0, y: 0), CGPoint(x: 58, y: 0), CGPoint(x: 0, y: 52)])
        XCTAssertEqual(placed.size, CGSize(width: 108, height: 96))
        XCTAssertEqual(FlowLines.place([], width: 100, spacing: 8).size, .zero)
        XCTAssertEqual(FlowLines.place([CGSize(width: 200, height: 44), chip], width: 100, spacing: 8).origins, [.zero, CGPoint(x: 0, y: 52)])
    }

    /// The block hangs under the top edge on the Mac, where a taller pane leaves it in place; it never leaves a pane it just fits.
    func testTheTilesKeepTheirPlaceWhenThePaneUnderThemMoves() {
        let block = CGSize(width: 300, height: 200)
        func origin(_ height: CGFloat, isHung: Bool) -> CGPoint {
            FittedTileLayout.origin(of: block, in: CGRect(x: 10, y: 20, width: 500, height: height), isHung: isHung, spacing: 8)
        }
        XCTAssertEqual(origin(300, isHung: true), CGPoint(x: 110, y: 28))
        XCTAssertEqual(origin(420, isHung: true), origin(300, isHung: true))
        XCTAssertEqual(origin(300, isHung: false), CGPoint(x: 110, y: 70))
        XCTAssertEqual(origin(208, isHung: true).y, 24, "less than the gap is left: shared above and below")
    }
}
