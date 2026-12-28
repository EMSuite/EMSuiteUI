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
    /// where low energies crowd them (Mg, Al and Si lie within 12 points of each other on a 20 keV plot); the quantified elements' alone
    /// where not even the symbols fit. `lines` are in the order of `x`, so the leaders never cross.
    static func names(of lines: [Line], within bounds: ClosedRange<CGFloat>, width: (_ text: String, _ quantified: Bool) -> CGFloat) -> [Name?] {
        func row(_ these: [Int], _ text: (Line) -> String) -> (names: [Name?], farthest: CGFloat)? {
            let wanted = these.map { lines[$0].x }
            let widths = these.map { width(text(lines[$0]), lines[$0].quantified) }
            guard let middles = spread(wanted, widths: widths, gap: gap, within: bounds) else { return nil }
            var names: [Name?] = lines.map { _ in nil }
            for (i, middle) in zip(these, middles) { names[i] = Name(text: text(lines[i]), middle: middle) }
            return (names, zip(wanted, middles).map { abs($0 - $1) }.max() ?? 0)
        }
        let all = Array(lines.indices)
        if let labels = row(all, { $0.label }), labels.farthest <= reach { return labels.names }
        return (row(all, { $0.symbol }) ?? row(all.filter { lines[$0].quantified }, { $0.symbol }))?.names ?? lines.map { _ in nil }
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
