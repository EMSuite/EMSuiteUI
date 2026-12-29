//
//  EDXLineNames.swift
//  Role: the names of the marked lines over the EDX room's spectrum: one row, in the order of energy, each as near to its line as its
//        neighbours let it stand. Pure: the canvas measures the words and draws them; a test holds that no two touch and none leaves the plot.
//

import CoreGraphics

nonisolated enum EDXLineNames {
    /// A marked line as the row sees it: its place across the plot and what it can be called.
    struct Line: Equatable {
        var x: CGFloat
        /// "Al Kα".
        var label: String
        /// "Al".
        var symbol: String
        var quantified: Bool
    }

    /// What stands in the row for a line, and where its middle is.
    struct Name: Equatable {
        var text: String
        var middle: CGFloat
    }

    /// The least room between two names.
    static let gap: CGFloat = 8
    /// How far aside of its line a whole label may stand. Further out its leader lies nearly flat, and the symbol alone is the clearer name.
    static let reach: CGFloat = 36

    /// The name of each line, nil for a line left to its leader. Whole labels where each can stand near its line; the elements' symbols
    /// where low energies crowd them (Mg, Al and Si lie within 12 points of each other on a 20 keV plot). Where not even the symbols fit
    /// side by side, one after the other gives way until the rest does. A name that gave way and fits after all stands again, the last one
    /// first: a wide neighbour that went after it left the room. So no name is missing that would still have a place. `lines` are in the
    /// order of `x`, so the leaders never cross.
    ///
    /// `width` measures a word: each label and each symbol once, for the row is laid out at every step of a zoom.
    static func names(of lines: [Line], within bounds: ClosedRange<CGFloat>, width: (_ text: String, _ quantified: Bool) -> CGFloat) -> [Name?] {
        func row(_ these: [Int], _ text: (Line) -> String, _ widths: [CGFloat]) -> (names: [Name?], farthest: CGFloat)? {
            let wanted = these.map { lines[$0].x }
            guard let middles = spread(wanted, widths: these.map { widths[$0] }, gap: gap, within: bounds) else { return nil }
            var names: [Name?] = lines.map { _ in nil }
            for (i, middle) in zip(these, middles) { names[i] = Name(text: text(lines[i]), middle: middle) }
            return (names, zip(wanted, middles).map { abs($0 - $1) }.max() ?? 0)
        }
        let all = Array(lines.indices)
        if let labels = row(all, { $0.label }, lines.map { width($0.label, $0.quantified) }), labels.farthest <= reach { return labels.names }
        let widths = lines.map { width($0.symbol, $0.quantified) }
        func symbols(_ these: [Int]) -> [Name?]? { row(these, { $0.symbol }, widths)?.names }
        var named = all, gaveWay: [Int] = [], names = symbols(all)
        while names == nil, !named.isEmpty {
            gaveWay.append(named.remove(at: givesWay(named, of: lines, widths: widths)))
            names = symbols(named)
        }
        for i in gaveWay.reversed() {
            let more = (named + [i]).sorted()
            if let fuller = symbols(more) { (named, names) = (more, fuller) }
        }
        return names ?? lines.map { _ in nil }
    }

    /// Which place of `named` loses its name first: a line that only takes part in the fit before a quantified one; of those the one in the
    /// thickest crowd, whose neighbours on both sides are nearest to each other; among equals the widest word, which makes the most room.
    private static func givesWay(_ named: [Int], of lines: [Line], widths: [CGFloat]) -> Int {
        func room(_ i: Int) -> CGFloat {
            // The first and the last have one neighbour: as far again on the open side.
            let x: CGFloat = lines[named[i]].x
            let left: CGFloat? = i > 0 ? x - lines[named[i - 1]].x : nil
            let right: CGFloat? = i + 1 < named.count ? lines[named[i + 1]].x - x : nil
            guard let near = left ?? right, let far = right ?? left else { return 0 }
            return near + far
        }
        let fitOnly = named.indices.filter { !lines[named[$0]].quantified }
        return (fitOnly.isEmpty ? Array(named.indices) : fitOnly).min { (room($0), -widths[named[$0]]) < (room($1), -widths[named[$1]]) } ?? 0
    }

    /// The middles of names `widths` wide that want to stand at `wanted` (in ascending order): at least `gap` apart, inside `bounds`, and
    /// with that as near to where they want to be as they can (least squares). Nil where they do not fit side by side.
    static func spread(_ wanted: [CGFloat], widths: [CGFloat], gap: CGFloat, within bounds: ClosedRange<CGFloat>) -> [CGFloat]? {
        guard let first = widths.first, let last = widths.last, wanted.count == widths.count else { return [] }
        // How far each stands from the first when all of them touch. Less this, a row in order is a row that never falls.
        var packed: [CGFloat] = [0]
        for i in widths.indices.dropFirst() { packed.append(packed[i - 1] + (widths[i - 1] + widths[i]) / 2 + gap) }
        let low = bounds.lowerBound + first / 2
        let high = bounds.upperBound - last / 2 - packed[widths.count - 1]
        guard low <= high else { return nil }
        // Names that push each other move as one block, to the mean of what they want (pool adjacent violators).
        var blocks: [(sum: CGFloat, count: Int)] = []
        for (x, offset) in zip(wanted, packed) {
            blocks.append((x - offset, 1))
            while blocks.count > 1 {
                let (left, right) = (blocks[blocks.count - 2], blocks[blocks.count - 1])
                guard left.sum / CGFloat(left.count) > right.sum / CGFloat(right.count) else { break }
                blocks.removeLast(2)
                blocks.append((left.sum + right.sum, left.count + right.count))
            }
        }
        let shifts = blocks.flatMap { block in (0..<block.count).map { _ in min(max(block.sum / CGFloat(block.count), low), high) } }
        return zip(packed, shifts).map { $0 + $1 }
    }
}
