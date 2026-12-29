import Foundation
import SwiftUI
import XCTest
@testable import ShellControls

/// The inks and the lines of every plot (`PlotLook`): each is seen on both grounds, and none is told from another by its colour alone.
nonisolated final class PlotLookTests: XCTestCase {

    /// WCAG contrast of two sRGB colours, 0 to 255.
    private func contrast(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> Double {
        func luminance(_ c: (Double, Double, Double)) -> Double {
            func linear(_ v: Double) -> Double { v / 255 <= 0.04045 ? v / 255 / 12.92 : pow((v / 255 + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(c.0) + 0.7152 * linear(c.1) + 0.0722 * linear(c.2)
        }
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    /// The least a thin line needs to be seen is 3 to 1 (WCAG 1.4.11): on a white pane and on an inspector's grey card, on a dark pane, its card
    /// and plain black.
    func testEveryInkIsSeenOnBothGrounds() {
        for ink in PlotInk.allCases {
            let light = ink.rgb(in: .light), dark = ink.rgb(in: .dark)
            for ground in [255.0, 232] {
                XCTAssertGreaterThanOrEqual(contrast((light.red, light.green, light.blue), (ground, ground, ground)), 3, "\(ink) on light \(ground)")
            }
            for ground in [0.0, 30, 50] {
                XCTAssertGreaterThanOrEqual(contrast((dark.red, dark.green, dark.blue), (ground, ground, ground)), 3, "\(ink) on dark \(ground)")
            }
        }
    }

    /// Printed in black and white, or seen without red and green, the curves are still four different things.
    func testNoInkIsToldByItsColourAlone() {
        for (i, a) in PlotInk.allCases.enumerated() {
            for b in PlotInk.allCases[(i + 1)...] {
                XCTAssertTrue(a.dash != b.dash || a.isFilled != b.isFilled || a.stroke().lineWidth != b.stroke().lineWidth, "\(a) and \(b)")
            }
        }
    }

    func testIncreaseContrastThickensTheCurvesAndDarkensTheQuietLines() {
        XCTAssertEqual(PlotLook.lineWidth(), 1.5)
        XCTAssertEqual(PlotLook.lineWidth(increasedContrast: true), 2)
        for ink in PlotInk.allCases { XCTAssertGreaterThan(ink.stroke(increasedContrast: true).lineWidth, ink.stroke().lineWidth) }
        for rule in PlotRule.allCases { XCTAssertGreaterThan(rule.opacity(increasedContrast: true), rule.opacity(increasedContrast: false)) }
    }

    /// The base line carries the curve, so it is a little stronger than the grid behind it, and both stay under the curve.
    func testTheGridIsQuieterThanTheBaseLineAndTheBaseLineThanACurve() {
        XCTAssertLessThan(PlotRule.grid.width, PlotRule.base.width)
        XCTAssertLessThan(PlotRule.base.width, PlotInk.measured.stroke().lineWidth)
        XCTAssertLessThan(PlotRule.grid.opacity(increasedContrast: false), PlotRule.base.opacity(increasedContrast: false))
    }
}

/// The axes of every plot (`PlotAxis`): what they span, the numbers on them and their words.
nonisolated final class PlotAxisTests: XCTestCase {
    private let en = Locale(identifier: "en_US"), de = Locale(identifier: "de_DE")
    private func labels(_ axis: PlotAxis) -> [String] { axis.ticks.map(\.label) }

    // MARK: What it spans

    /// Charts opened a 1003 nm profile to 1500 nm, so a third of the plot was empty.
    func testTheHorizontalAxisEndsWithTheData() {
        let axis = PlotAxis.spanning("Distance (nm)", 0...1003.7, locale: en)
        XCTAssertEqual(axis.domain, 0...1003.7)
        XCTAssertEqual(labels(axis), ["0", "200", "400", "600", "800", "1000"])
        XCTAssertEqual(PlotAxis.spanning("q", [3, .nan, 1, 2]).domain, 1...3, "from samples in any order")
    }

    func testTheVerticalAxisOpensALittleFromZero() {
        let near = PlotAxis.fitting("Counts", [310, 950, 20], locale: en)
        XCTAssertEqual(near.domain, 0...1000, "a round number is near")
        XCTAssertEqual(labels(near), ["0", "200", "400", "600", "800", "1000"])
        XCTAssertEqual(near.base, 0)
        let far = PlotAxis.fitting("Counts", [1520], about: 4, locale: en)
        XCTAssertEqual(far.domain, 0...1625, "2000 would leave a quarter of the plot empty")
        XCTAssertEqual(labels(far), ["0", "500", "1000", "1500"])
    }

    /// Net counts scatter around zero: a dip to −40 under a profile of 1500 opened the axis to −1000.
    func testNoiseUnderZeroCostsASliverOfThePlot() {
        let axis = PlotAxis.fitting("Net counts", [-40, 1520], about: 4, locale: en)
        XCTAssertEqual(axis.domain, -125...1625)
        XCTAssertEqual(labels(axis), ["0", "500", "1000", "1500"])
        XCTAssertEqual(axis.base, 0, "the curve still stands on zero")
        XCTAssertEqual(labels(.fitting("Shift", [-0.9, 0.95], about: 4, locale: en)), ["\u{2212}1.0", "\u{2212}0.5", "0", "0.5", "1.0"], "a real negative has its numbers")
    }

    /// Whatever the values, an end opens by less than half a step: at least two thirds of the height belong to the curve, and from zero, where
    /// only the top opens, five sixths.
    func testTheCurveFillsThePlot() {
        for i in 1...2000 {
            let high = pow(1.0137, Double(i)) * 1e-6
            for low in [0, 0.3 * high, 0.9 * high, -0.02 * high, -high] {
                let axis = PlotAxis.fitting("y", [low, high], includesZero: low <= 0)
                let share = (high - low) / (axis.domain.upperBound - axis.domain.lowerBound)
                XCTAssertGreaterThan(share, low == 0 ? 5.0 / 6 : 2.0 / 3, "\(low) to \(high)")
            }
        }
    }

    /// 16-bit counts around 30000 are a flat line on an axis from zero.
    func testAnAxisWithoutZeroStaysCloseToTheValues() {
        let axis = PlotAxis.fitting("Value", [1510, 2460], includesZero: false, locale: en)
        XCTAssertEqual(axis.domain, 1500...2500)
        XCTAssertEqual(labels(axis), ["1600", "1800", "2000", "2200", "2400"])
        XCTAssertEqual(axis.base, 1500, "the plot stands on the foot of its axis")
    }

    /// A transfer function runs from −1 to 1: its base line is the zero in the middle.
    func testAFixedRangeKeepsItsZeroInTheMiddle() {
        let axis = PlotAxis.spanning("Transfer", -1...1, locale: en)
        XCTAssertEqual(axis.domain, -1...1)
        XCTAssertEqual(labels(axis), ["\u{2212}1.0", "\u{2212}0.5", "0", "0.5", "1.0"])
        XCTAssertEqual(axis.base, 0)
    }

    func testOneValueOrNoneStillMakesAnAxis() {
        XCTAssertEqual(PlotAxis.spanning("x", 0...0).domain, 0...1)
        XCTAssertEqual(PlotAxis.fitting("y", []).domain, 0...1)
        XCTAssertEqual(PlotAxis.fitting("y", [.nan, .infinity]).domain, 0...1)
        XCTAssertEqual(PlotAxis.spanning("x", -.greatestFiniteMagnitude ... .greatestFiniteMagnitude).domain, 0...1, "no number for its width")
        let flat = PlotAxis.fitting("y", [30000, 30000], includesZero: false)
        XCTAssertLessThan(flat.domain.lowerBound, 30000)
        XCTAssertGreaterThan(flat.domain.upperBound, 30000)
    }

    /// 0 to 1e-308 made an axis without end, and 5e-324 stopped the app: no power of ten is small enough to step there. A counter's empty
    /// channel divided by a large dose can be such a value.
    func testAValueTooSmallToStepFromCountsAsZero() {
        for size in [Double.leastNonzeroMagnitude, 1e-320, 1e-308, .leastNormalMagnitude, 1e-301] {
            for axis in [PlotAxis.spanning("x", 0...size), .spanning("x", -size...size), .fitting("y", [size]), .fitting("y", [size, size], includesZero: false), .log("I", [size])] {
                XCTAssertTrue((2...7).contains(axis.ticks.count), "\(size): \(axis.ticks.count) numbers")
                XCTAssertGreaterThan(axis.domain.upperBound, axis.domain.lowerBound)
                XCTAssertTrue(axis.domain.upperBound >= 1, "\(size)")
            }
        }
        let wide = PlotAxis.log("I", [5e-324, 1, 1.7e308])
        XCTAssertTrue(wide.domain.lowerBound > 0 && wide.domain.upperBound.isFinite, "a logarithmic axis never reaches zero or infinity")
    }

    /// The smallest and the largest ranges that still have an axis of their own.
    func testAnAxisOfAnySizeDataCanHave() {
        for size in [3e-300, 1e-200, 1e-30, 1e30, 1e200, 6e299] {
            for axis in [PlotAxis.spanning("x", 0...size), .fitting("y", [size]), .fitting("y", [size, size], includesZero: false), .spanning("x", size...size * 1.5)] {
                XCTAssertTrue((2...7).contains(axis.ticks.count), "\(size): \(axis.ticks.count) numbers")
                XCTAssertTrue(axis.domain.contains(size), "\(size)")
                XCTAssertEqual(Set(axis.ticks.map(\.label)).count, axis.ticks.count, "\(size): two numbers read the same")
            }
        }
    }

    /// Ranges of every size and width, down to the last bits of a sum. Red before: 10¹² to 10¹² + 2 was numbered 1.000000000000,
    /// 1.000000000001, 1.000000000001.
    func testNoTwoNumbersOnAnAxisReadAlike() {
        var state: UInt64 = 3
        func random(_ from: Double, _ to: Double) -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return from + Double(state >> 11) / Double(1 << 53) * (to - from)
        }
        for _ in 0..<20_000 {
            let size = pow(10, random(-12, 15)) * (random(0, 1) < 0.5 ? -1 : 1), high = size + abs(size) * pow(10, random(-16, 1))
            let count = 3 + Int(random(0, 6))
            for axis in [PlotAxis.spanning("x", size...high, about: count, locale: en),
                         .fitting("y", [size, high], includesZero: false, about: count, locale: en)] {
                let numbers = axis.ticks.map { Double($0.label.replacingOccurrences(of: "\u{2212}", with: "-")) ?? .nan }
                XCTAssertTrue(zip(numbers, numbers.dropFirst()).allSatisfy(<), "\(size) to \(high): \(labels(axis))")
            }
        }
    }

    /// A picture holds single-precision numbers: two that are next to each other are still two values, and the axis shows both. The last bits
    /// of a sum are one value, a flat line in the middle.
    func testNeighbouringSinglePrecisionNumbersStayTwoValues() {
        for value in [Float(1), 1.9999, 30000, 1e7, 0.0013, 3e-9] {
            let range = Double(value)...Double(value.nextUp)
            XCTAssertEqual(PlotAxis.spanning("x", range, locale: en).domain, range, "\(value)")
        }
        let sum = PlotAxis.spanning("x", 0.3...(0.1 + 0.2), locale: en)
        XCTAssertEqual(sum.domain.lowerBound, 0.27, accuracy: 1e-9)
        XCTAssertEqual(sum.domain.upperBound, 0.33, accuracy: 1e-9)
    }

    func testWhereAValueStandsAlongTheAxis() {
        XCTAssertEqual(PlotAxis.spanning("x", 0...200).share(of: 50), 0.25)
        XCTAssertEqual(PlotAxis.log("I", [1e-4, 1]).share(of: 1e-3), 0.25, accuracy: 1e-12)
    }

    // MARK: The numbers

    /// Every number along the horizontal axis stands within the plot, the first and the last one too, each centred under its tick: Charts leaves
    /// out a number that would stand beyond it. Red before: the plot kept room at its end only, and the "0" of every chart was missing.
    func testEveryNumberStandsWithinThePlot() {
        let axes: [PlotAxis] = [.spanning("Angle", [0, 60]), .spanning("Distance", [0, 1003], about: 4), .spanning("Frequency", [0.05, 8.03]),
                                .spanning("Shift", [-12.5, 12.5]), .spanning("Energy", [12500.25, 12500.75]), .log("Power", [3, 4e9])]
        for axis in axes {
            let room = axis.labelRoom(digitWidth: 7)
            for width in [220.0, 256, 400, 900] {
                for tick in axis.ticks {
                    let middle = Double(room.start) + axis.share(of: tick.value) * (width - Double(room.start) - Double(room.end))
                    let half = Double(tick.label.count) * 3.5
                    XCTAssertGreaterThanOrEqual(middle - half, 0, "\(tick.label) of \(axis.name) at \(width) pt")
                    XCTAssertLessThanOrEqual(middle + half, width, "\(tick.label) of \(axis.name) at \(width) pt")
                }
            }
        }
    }

    /// Over 4000 ranges of every size: round steps, equally spaced, inside the axis, and as many of them as asked for, one more or fewer.
    func testTheNumbersAreRoundAndNeverCrowd() {
        var seed: UInt64 = 7
        func random() -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(seed >> 11) / Double(1 << 53)
        }
        var outside = 0
        for _ in 0..<4000 {
            let size = pow(10, random() * 14 - 7), from = random() < 0.4 ? 0 : (random() * 4 - 2) * size
            let range = from...(from + size), about = 3 + Int(random() * 4)
            for axis in [PlotAxis.spanning("x", range, about: about), .fitting("y", [range.lowerBound, range.upperBound], includesZero: false, about: about)] {
                let values = axis.ticks.map(\.value)
                XCTAssertGreaterThanOrEqual(values.count, 2, "\(range)")
                XCTAssertLessThanOrEqual(values.count, about + 3, "\(range), about \(about)")
                if abs(values.count - about) > 1 { outside += 1 }
                XCTAssertTrue(values.allSatisfy(axis.domain.contains), "\(range)")
                XCTAssertTrue(axis.domain.contains(range.lowerBound) && axis.domain.contains(range.upperBound), "\(range)")
                let step = values[1] - values[0], mantissa = step / pow(10, floor(log10(step) + 1e-6))
                XCTAssertTrue([1, 2, 2.5, 5].contains { abs($0 - mantissa) < 1e-3 }, "\(range): a step of \(step)")
                for (a, b) in zip(values, values.dropFirst()) { XCTAssertEqual(b - a, step, accuracy: 1e-6 * step, "\(range)") }
                XCTAssertEqual(Set(axis.ticks.map(\.label)).count, values.count, "\(range): two numbers read the same")
            }
        }
        XCTAssertLessThan(outside, 400, "of 8000 axes, few have more or fewer numbers than asked for")
    }

    /// 2.5 is a step only where 1, 2 and 5 leave too few numbers or too many.
    func testAStepOfTwoAndAHalfIsTheLastResort() {
        XCTAssertEqual(labels(.fitting("Counts", [950], locale: en)), ["0", "200", "400", "600", "800", "1000"])
        XCTAssertEqual(labels(.spanning("Counts", 0...13_400, locale: en)), ["0", "2500", "5000", "7500", "10000", "12500"])
    }

    func testASmallPlotHasFewerNumbers() {
        XCTAssertEqual(labels(.fitting("Counts", [950], about: 3, locale: en)), ["0", "500", "1000"])
        XCTAssertEqual(labels(.spanning("x", 0...10, about: 3, locale: en)), ["0", "5", "10"])
    }

    // MARK: Their words

    /// Under each other, "1.0" over "0.5"; the reader's decimal mark, a real minus sign, and zero without decimals.
    func testTheNumbersAreWrittenAsAPersonWritesThem() {
        XCTAssertEqual(labels(.spanning("x", 0...2, locale: de)), ["0", "0,5", "1,0", "1,5", "2,0"])
        XCTAssertEqual(labels(.spanning("x", -0.4...0.4, locale: en)), ["\u{2212}0.4", "\u{2212}0.2", "0", "0.2", "0.4"])
        XCTAssertEqual(labels(.spanning("x", 0...40_000, locale: de)), ["0", "10000", "20000", "30000", "40000"], "no grouping")
        XCTAssertEqual(PlotAxis.spanning("x", 0...0.8, locale: en).ticks.map(\.value), [0, 0.2, 0.4, 0.6, 0.8], "never 0.6000000000000001")
    }

    /// "4e+10" five times over says nothing about the pattern: the power is said once, with the name.
    func testALongPowerOfTenIsSaidOnceInTheName() {
        let power = PlotAxis.fitting("Mean |F|²", [3.7e10], locale: en)
        XCTAssertEqual(power.name, "Mean |F|² (× 10¹⁰)")
        XCTAssertEqual(labels(power), ["0", "1", "2", "3", "4"])
        let small = PlotAxis.spanning("Shift (nm)", 0...2e-5, locale: en)
        XCTAssertEqual(small.name, "Shift (× 10⁻⁵ nm)", "inside the unit's brackets")
        XCTAssertEqual(labels(small), ["0", "0.5", "1.0", "1.5", "2.0"])
        XCTAssertEqual(PlotAxis.spanning("2θ (°)", 10...90, locale: en).name, "2θ (°)", "nothing to add")
        XCTAssertEqual(PlotAxis.named("", power: 6), "× 10⁶")
    }

    // MARK: Decades

    func testALogAxisHasItsNumbersOnDecades() {
        let axis = PlotAxis.log("Intensity", [3.2e-7, 0.4])
        XCTAssertTrue(axis.isLog)
        XCTAssertEqual(axis.domain.lowerBound, 1e-7, accuracy: 1e-20)
        XCTAssertEqual(axis.domain.upperBound, 1)
        XCTAssertEqual(labels(axis), ["10⁻⁶", "10⁻⁴", "10⁻²", "10⁰"], "every second one of eight")
        XCTAssertEqual(axis.base, axis.domain.lowerBound, "a log axis has no zero")
        XCTAssertEqual(labels(.log("I", [2e3, 3e4, 4e5])), ["10³", "10⁴", "10⁵", "10⁶"])
    }

    /// An empty bin of a radial profile is a zero: it is no point on a logarithmic plot.
    func testOnlyASizeHasAPlaceOnALogAxis() {
        let samples = [0, -2, .nan, .infinity, 1e-320, 3, 400]
        XCTAssertEqual(samples.map(PlotAxis.log("I", samples).canDraw), [false, false, false, false, false, true, true])
        XCTAssertEqual(samples.map(PlotAxis.fitting("I", samples).canDraw), [true, true, false, false, true, true, true])
    }

    func testALogAxisWithinOneDecadeOrWithoutAValueHasTwoNumbers() {
        XCTAssertEqual(labels(.log("I", [6e3, 9e3])), ["10³", "10⁴"])
        XCTAssertEqual(labels(.log("I", [1e3, 1e3])), ["10³", "10⁴"], "a power of ten is the foot of its own decade")
        XCTAssertEqual(labels(.log("I", [0, -5, .nan])), ["10⁰", "10¹"], "nothing to draw is no crash")
    }

    /// Two to forty decades: at most six numbers, at least two, each on the axis.
    func testDecadesNeverCrowd() {
        for from in -30...10 {
            for span in 2...40 {
                let axis = PlotAxis.log("I", [pow(10, Double(from)) * 1.5, pow(10, Double(from + span)) * 0.5])
                XCTAssertTrue((2...6).contains(axis.ticks.count), "10^\(from), \(span) decades: \(labels(axis))")
                XCTAssertTrue(axis.ticks.allSatisfy { axis.domain.contains($0.value) }, "10^\(from), \(span) decades")
            }
        }
    }
}
