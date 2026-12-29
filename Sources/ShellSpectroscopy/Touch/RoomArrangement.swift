//
//  RoomArrangement.swift
//  Role: how the spectroscopy rooms lie in a window that can have any shape (iPad): whether the colour mix stands beside the maps or
//        above them, whether the spectrum and the results fit side by side, and how the periodic table is laid out so that its cells
//        can be tapped. Pure, so tests hold them.
//

import CoreGraphics
import Foundation

nonisolated enum MapsArrangement {
    static let topShare: CGFloat = 0.45
    /// The least width of a map beside the mix that still shows its name and its scale bar, and of one with a button in its corner.
    static let tile: CGFloat = 110, touchTile: CGFloat = 160

    /// The mix's pane beside `count` maps: what the picture needs to fill the block's height, less only where the maps would come out under
    /// `smallestTile`, and never under a third for the mix. The pictures get the space that a fixed share left empty beside them.
    static func mixWidth(count: Int, aspect: CGFloat, in size: CGSize, smallestTile: CGFloat, spacing: CGFloat = 8) -> CGFloat {
        guard count > 0, aspect > 0, size.width > 0 else { return size.width }
        func tileWidth(beside mix: CGFloat) -> CGFloat {
            let box = CGSize(width: size.width - mix - 2 * spacing, height: size.height - 2 * spacing)
            return FittedTileLayout.best(count: count, aspect: aspect, in: box, spacing: spacing).tile.width
        }
        let least = (size.width / 3).rounded()
        var mix = min(((size.height - 2 * spacing) * aspect + 2 * spacing).rounded(), size.width)
        // The maps cannot be wider than they are beside the smallest mix; a block too small for that keeps what it can.
        let wanted = min(smallestTile, tileWidth(beside: least))
        while mix > least, tileWidth(beside: mix) < wanted { mix -= 4 }
        return max(mix, least)
    }

    /// Whether the mix above the maps shows more picture than the mix beside them, at the shares the two splits start with. A little
    /// more is not enough: the block would turn over at the smallest change of the window.
    static func isStacked(count: Int, aspect: CGFloat, in size: CGSize, spacing: CGFloat = 8) -> Bool {
        guard count > 0, aspect > 0 else { return false }
        func area(_ count: Int, _ width: CGFloat, _ height: CGFloat) -> CGFloat {
            let box = CGSize(width: max(width - 2 * spacing, 1), height: max(height - 2 * spacing, 1))
            let tile = FittedTileLayout.best(count: count, aspect: aspect, in: box, spacing: spacing).tile
            return CGFloat(count) * tile.width * tile.height
        }
        let mix = mixWidth(count: count, aspect: aspect, in: size, smallestTile: touchTile, spacing: spacing)
        let beside = area(1, mix, size.height) + area(count, size.width - mix, size.height)
        let above = area(1, size.width, size.height * topShare) + area(count, size.width, size.height * (1 - topShare))
        return above > 1.15 * beside
    }
}

/// What the block under the maps shows.
nonisolated enum LowerPane: String, CaseIterable, Identifiable {
    case spectrum, results

    var id: String { rawValue }
    var title: String { self == .spectrum ? "Spectrum" : "Results" }

    /// Whether both have their least width side by side.
    static func showsBoth(width: CGFloat, spectrum: CGFloat, results: CGFloat) -> Bool { width >= spectrum + results + 1 }
}

/// The periodic table under fingers: cells of 44 pt, so it does not fit an inspector and is a sheet.
nonisolated enum PeriodicTouchTable {
    static let cell: CGFloat = 44
    static let gap: CGFloat = 2

    /// The rows of a block, by atomic number; nil is an empty place.
    struct Block: Equatable, Identifiable {
        var id: String
        /// The block's words where it stands apart from the table; nil for the table itself.
        var title: String?
        var columns: Int
        var rows: [[Int?]]
    }

    static func width(columns: Int, cell: CGFloat = cell) -> CGFloat { CGFloat(columns) * cell + CGFloat(columns - 1) * gap }

    /// The whole table where 18 cells fit; below that the main groups, the transition metals and the rare earths as blocks of their own,
    /// in the order of the table.
    static func blocks(width available: CGFloat, isLarge: Bool = false) -> [Block] {
        let heavy = Array(87...118)
        if available >= width(columns: 18, cell: isLarge ? largeCell : cell) {
            return [Block(id: "table", title: nil, columns: 18, rows: PeriodicTableGrid.rows),
                    Block(id: "lanthanides", title: "Lanthanides", columns: 18, rows: chunks(Array(57...71), by: 18)),
                    Block(id: "heavy", title: "Period 7 and actinides", columns: 18, rows: chunks(heavy, by: 18))]
        }
        // Groups 1, 2 and 13 to 18, then groups 3 to 12.
        let main = PeriodicTableGrid.rows.map { Array($0[0..<2]) + Array($0[12..<18]) }
        let transition = PeriodicTableGrid.rows.dropFirst(3).map { Array($0[2..<12]) }
        return [Block(id: "main", title: "Main groups", columns: 8, rows: main),
                Block(id: "transition", title: "Transition metals", columns: 10, rows: Array(transition)),
                Block(id: "lanthanides", title: "Lanthanides", columns: 10, rows: chunks(Array(57...71), by: 10)),
                Block(id: "heavy", title: "Period 7 and actinides", columns: 10, rows: chunks(heavy, by: 10))]
    }

    /// The cells' width: 44 pt, less only where not even ten of them fit; the height stays 44.
    static func cellWidth(available: CGFloat, columns: Int) -> CGFloat {
        min(cell, max((available - CGFloat(columns - 1) * gap) / CGFloat(columns), 24))
    }

    /// The cells in the accessibility text sizes: as large as ten in a row allow, the same in every block, for the symbols to grow with them.
    static let largeCell: CGFloat = 72
    static func largeCellWidth(available: CGFloat, columns: Int) -> CGFloat {
        let most = CGFloat(max(columns, 10))
        return min(largeCell, max((available - (most - 1) * gap) / most, 24)).rounded(.down)
    }

    private static func chunks(_ numbers: [Int], by columns: Int) -> [[Int?]] {
        stride(from: 0, to: numbers.count, by: columns).map { start in
            let row = numbers[start..<min(start + columns, numbers.count)].map { Optional($0) }
            return row + [Int?](repeating: nil, count: columns - row.count)
        }
    }
}

/// Boxes in lines from the left, a new line where the next box does not fit; a box wider than the line stands alone on one.
nonisolated enum FlowLines {
    static func place(_ sizes: [CGSize], width: CGFloat, spacing: CGFloat) -> (origins: [CGPoint], size: CGSize) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for size in sizes {
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            origins.append(CGPoint(x: x, y: y))
            widest = max(widest, x + size.width)
            x += size.width + spacing
            line = max(line, size.height)
        }
        return (origins, CGSize(width: widest, height: sizes.isEmpty ? 0 : y + line))
    }
}
