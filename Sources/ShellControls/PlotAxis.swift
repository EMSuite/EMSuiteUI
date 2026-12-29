//
//  PlotAxis.swift
//  Role: one axis of a plot, worked out before anything is drawn: what it spans, the round numbers on it and their words, the power of
//        ten they share. Nothing here draws, so a test reads what a person will see, and no plot depends on what a framework picks.
//

import Foundation

/// One axis of a plot: `spanning` for the horizontal one, `fitting` for the vertical one, `log` for a quantity over many decades.
public nonisolated struct PlotAxis: Equatable, Sendable {
    /// A number on the axis and its words.
    public struct Tick: Equatable, Sendable {
        public let value: Double
        public let label: String

        public init(_ value: Double, label: String) {
            self.value = value
            self.label = label
        }
    }

    /// The axis's name and unit, with the power of ten its numbers share: "Distance (nm)", "Counts (× 10⁶)".
    public let name: String
    public let domain: ClosedRange<Double>
    public let ticks: [Tick]
    public let isLog: Bool

    /// An axis with numbers of your own; the three below choose them.
    public init(name: String, domain: ClosedRange<Double>, ticks: [Tick], isLog: Bool = false) {
        self.name = name
        self.domain = domain
        self.ticks = ticks
        self.isLog = isLog
    }

    /// Where the plot's base line stands: at zero, or at the foot of an axis that does not reach it.
    public var base: Double { !isLog && domain.contains(0) ? 0 : domain.lowerBound }

    /// An axis that ends exactly where `range` does, so that a curve fills the width. The numbers are the round ones inside it.
    ///
    /// - Parameter count: About how many numbers, one more or fewer; 3 or 4 for a plot under 100 pt.
    public static func spanning(_ name: String, _ range: ClosedRange<Double>, about count: Int = 5,
                                locale: Locale = .autoupdatingCurrent) -> PlotAxis {
        let (low, high) = opened(range.lowerBound, range.upperBound)
        return numbered(name, low...high, RoundNumbers.best(from: low, to: high, opensOut: false, about: count), locale: locale)
    }

    /// The same, from the first to the last of `values` in size, as an energy or a distance axis goes with its samples.
    public static func spanning(_ name: String, _ values: [Double], about count: Int = 5, locale: Locale = .autoupdatingCurrent) -> PlotAxis {
        let finite = values.filter(\.isFinite)
        return spanning(name, (finite.min() ?? 0)...(finite.max() ?? 1), about: count, locale: locale)
    }

    /// An axis that opens out a little around `values`, to a round number where one is near, so that the curve fills the plot and the axis
    /// holds still while the values change. It starts at zero, where a height means a size; without `includesZero` it stays close to the
    /// values, for a profile of 16-bit counts around 30000, which from zero is a flat line.
    public static func fitting(_ name: String, _ values: [Double], includesZero: Bool = true, about count: Int = 5,
                               locale: Locale = .autoupdatingCurrent) -> PlotAxis {
        let finite = values.filter(\.isFinite)
        var (low, high) = (finite.min() ?? 0, finite.max() ?? 1)
        if includesZero { (low, high) = (min(low, 0), max(high, 0)) }
        (low, high) = opened(low, high)
        let numbers = RoundNumbers.best(from: low, to: high, opensOut: true, about: count)
        return numbered(name, min(low, numbers.low)...max(high, numbers.high), numbers, locale: locale)
    }

    /// A logarithmic axis over whole decades around `values`, its numbers powers of ten: every decade, or every second, third … one where
    /// they would crowd. Zero and negative values have no place on it and are left out, as is one too small to tell from zero (`canDraw`).
    public static func log(_ name: String, _ values: [Double], about count: Int = 5) -> PlotAxis {
        let powers = values.filter(sizes.contains).map { log10($0) }
        let low = Int(((powers.min() ?? 0) + 1e-9).rounded(.down))
        let high = max(Int(((powers.max() ?? 1) - 1e-9).rounded(.up)), low + 1)
        let decades = low...high
        // Whole multiples of the stride: a new maximum adds a number at the top and leaves the others where they are.
        let stride = (1...).first { stride in decades.count { $0.isMultiple(of: stride) } <= max(count, 1) + 1 } ?? 1
        let ticks = decades.filter { $0.isMultiple(of: stride) }.map { Tick(pow(10, Double($0)), label: ReadingNumber.powerOfTen($0)) }
        return PlotAxis(name: name, domain: pow(10, Double(low))...pow(10, Double(high)), ticks: ticks, isLog: true)
    }

    /// Whether a sample of `value` has a place on the axis. A chart is given only those that do, or its curve breaks there: a zero, a negative
    /// value or no number at all has none on a logarithmic scale, and what Charts makes of one is not written down.
    ///
    ///     ForEach(samples.filter { axis.canDraw($0.counts) }) { … }
    public func canDraw(_ value: Double) -> Bool { isLog ? Self.sizes.contains(value) : value.isFinite }

    /// How far along the axis `value` stands: 0 at its lower end, 1 at its upper.
    func share(of value: Double) -> Double {
        let (low, high) = (domain.lowerBound, domain.upperBound)
        return isLog ? Foundation.log(value / low) / Foundation.log(high / low) : (value - low) / (high - low)
    }

    /// The room the plot keeps before and after the data, in points. A number is centred under its tick, so at the very end of the axis half of
    /// it stands beyond the data, and Charts leaves out a number that would stand beyond the plot. The room is inside the chart's own frame, and
    /// the quiet lines run on across it. A plot narrower than 150 pt has no room for these numbers in any case.
    func labelRoom(digitWidth: CGFloat) -> (start: CGFloat, end: CGFloat) {
        func room(_ tick: Tick?, _ fromTheEnd: (Double) -> Double) -> CGFloat {
            guard let tick else { return 4 }
            return max(CGFloat(tick.label.count) * digitWidth / 2 - CGFloat(fromTheEnd(share(of: tick.value))) * 150, 4)
        }
        return (room(ticks.first) { $0 }, room(ticks.last) { 1 - $0 })
    }

    // MARK: Words

    private static func numbered(_ name: String, _ domain: ClosedRange<Double>, _ numbers: RoundNumbers, locale: Locale) -> PlotAxis {
        // A number at the very end may miss it by the last bit; a chart would leave it out.
        let values = numbers.values.map { min(max($0, domain.lowerBound), domain.upperBound) }
        let (labels, power) = words(values, step: numbers.step, locale: locale)
        return PlotAxis(name: named(name, power: power), domain: domain, ticks: zip(values, labels).map { Tick($0, label: $1) })
    }

    /// The words of numbers `step` apart: each with the decimals the step needs ("0", "0.5", "1.0"), and the power of ten all of them share
    /// where they would be long written out; 0 for none.
    public static func words(_ values: [Double], step: Double, locale: Locale = .autoupdatingCurrent) -> (labels: [String], power: Int) {
        let largest = values.map { abs($0) }.max() ?? 0
        let power = ReadingNumber.isPlain(largest) ? 0 : ReadingNumber.scientific(largest, digits: 4)?.exponent ?? 0
        let places = places(of: RoundNumbers.scaled(step, -power))
        let labels = values.map { value in
            // Zero reached by adding steps up can be 5 × 10⁻¹⁷.
            abs(value) < abs(step) * 1e-9 ? "0" : ReadingNumber.plain(RoundNumbers.scaled(value, -power), places: places, keepsZeros: true, locale: locale)
        }
        return (labels, power)
    }

    /// The name with the power of ten its numbers share, beside the unit where there is one: "Counts (× 10⁶)", "Distance (× 10⁻³ nm)".
    static func named(_ name: String, power: Int) -> String {
        guard power != 0 else { return name }
        let factor = "× " + ReadingNumber.powerOfTen(power)
        guard name.hasSuffix(")"), let open = name.lastIndex(of: "(") else { return name.isEmpty ? factor : "\(name) (\(factor))" }
        return name[...open] + factor + " " + name[name.index(after: open)...]
    }

    /// The decimals that tell a number from the next one: none for a step of 200, one for 2.5, two for 0.05.
    private static func places(of step: Double) -> Int {
        (0..<mostPlaces).first { places in
            let whole = step * pow(10, Double(places))
            return whole > 0.5 && abs(whole - whole.rounded()) < 1e-6 * whole
        } ?? mostPlaces
    }

    /// Enough for the finest axis there is, `finest` of 0.001 in twenty steps. With fewer, neighbours that differ read alike.
    private static let mostPlaces = 14

    /// The narrowest range that counts as one, as a share of its size. Two neighbouring single-precision numbers are 6 × 10⁻⁸ apart, so any
    /// two values a picture can hold stay two; what is nearer is the last bits of a sum, and an axis over those had its numbers twice.
    private static let finest = 1e-8

    /// The sizes a step can be worked out for: a power of ten under 10⁻³⁰⁷ or over 10³⁰⁸ has no `Double` of its own. Data are far inside.
    private static let sizes = 1e-300...1e300

    /// A range that has a width: a single value gets room on both sides, so a flat line stands in the middle of its plot. Values too small to
    /// tell from zero count as zero, and a range beyond any number as none.
    private static func opened(_ low: Double, _ high: Double) -> (Double, Double) {
        let size = max(abs(low), abs(high))
        guard sizes.contains(size) else { return (0, 1) }
        guard high - low > max(size * finest, sizes.lowerBound) else { return (low - size / 10, high + size / 10) }
        return (low, high)
    }
}

/// Equally spaced round numbers on an axis: the whole multiples `first` to `last` of 1, 2, 2.5 or 5 times a power of ten.
private nonisolated struct RoundNumbers {
    let mantissa: Double
    let exponent: Int
    /// The axis's ends, in steps.
    private let ends: (low: Double, high: Double)
    private let first: Double
    private let last: Double

    init(mantissa: Double, exponent: Int, from low: Double, to high: Double, opensOut: Bool) {
        self.mantissa = mantissa
        self.exponent = exponent
        let step = Self.scaled(mantissa, exponent)
        ends = opensOut ? (-Self.opened(-low / step), Self.opened(high / step)) : (low / step, high / step)
        first = (ends.low - Self.slack).rounded(.up)
        last = (ends.high + Self.slack).rounded(.down)
    }

    /// A range that ends on a multiple but for the last bit of the division ends on it.
    private static let slack = 1e-9

    /// Where an axis that reaches up to `x` steps ends: at the next whole one where that is less than half a step on, else at the next
    /// quarter. Noise that dips a little under zero then costs a sliver of the plot, not a whole step of it.
    private static func opened(_ x: Double) -> Double {
        let whole = (x - slack).rounded(.up)
        return whole - x < 0.5 ? whole : ((x - slack) * 4).rounded(.up) / 4
    }

    var step: Double { Self.scaled(mantissa, exponent) }
    var count: Double { last - first + 1 }
    var values: [Double] { stride(from: first, through: last, by: 1).map(value) }
    var low: Double { value(ends.low) }
    var high: Double { value(ends.high) }

    private func value(_ steps: Double) -> Double { Self.scaled(steps * mantissa, exponent) + 0 }   // + 0: never −0

    /// `x` times a power of ten, dividing by it where it is negative: 3 × 0.1 is 0.30000000000000004, 3 / 10 is 0.3.
    static func scaled(_ x: Double, _ exponent: Int) -> Double {
        exponent >= 0 ? x * pow(10, Double(exponent)) : x / pow(10, Double(-exponent))
    }

    /// The step that puts about `count` numbers on the axis, one more or fewer: 1, 2 or 5 times a power of ten, 2.5 times one only where
    /// none of those does. Between two that are as near, the finer.
    static func best(from low: Double, to high: Double, opensOut: Bool, about count: Int) -> RoundNumbers {
        let wanted = Double(max(count, 2))
        let power = Int(log10((high - low) / wanted).rounded(.down))
        func candidates(_ mantissas: [Double]) -> [RoundNumbers] {
            (power - 1 ... power + 1).flatMap { exponent in
                mantissas.map { RoundNumbers(mantissa: $0, exponent: exponent, from: low, to: high, opensOut: opensOut) }
            }
        }
        func nearest(_ these: [RoundNumbers]) -> RoundNumbers? {
            these.min { (abs($0.count - wanted), -$0.count) < (abs($1.count - wanted), -$1.count) }
        }
        func close(_ these: [RoundNumbers]) -> [RoundNumbers] { these.filter { abs($0.count - wanted) <= 1 } }
        let usual = candidates([1, 2, 5]), all = usual + candidates([2.5])
        return nearest(close(usual)) ?? nearest(close(all)) ?? nearest(all) ?? usual[0]
    }
}
