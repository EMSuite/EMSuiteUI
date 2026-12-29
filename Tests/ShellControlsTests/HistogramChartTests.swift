import XCTest
@testable import ShellControls

/// Spec 2 lane F: the histogram's editable window edges, and the footer's default text.
nonisolated final class HistogramWindowRulesTests: XCTestCase {
    func testCommitDividesByScale() {
        XCTAssertEqual(HistogramWindowRules.commit(typed: 2060, scale: 4120, other: 1, isLow: true), 0.5, accuracy: 1e-6)
        XCTAssertEqual(HistogramWindowRules.commit(typed: 2060, scale: 4120, other: 0, isLow: false), 0.5, accuracy: 1e-6)
    }

    func testCommitClampsToUnitRange() {
        XCTAssertEqual(HistogramWindowRules.commit(typed: -50, scale: 4120, other: 1, isLow: true), 0)
        XCTAssertEqual(HistogramWindowRules.commit(typed: 9000, scale: 4120, other: 0, isLow: false), 1)
    }

    func testCommitKeepsTheEdgesOrdered() {
        // Low typed above the high edge: stays 0.01 below it.
        XCTAssertEqual(HistogramWindowRules.commit(typed: 4000, scale: 4120, other: 0.5, isLow: true), 0.49, accuracy: 1e-6)
        // High typed below the low edge: stays 0.01 above it.
        XCTAssertEqual(HistogramWindowRules.commit(typed: 100, scale: 4120, other: 0.5, isLow: false), 0.51, accuracy: 1e-6)
    }

    /// A scan of 35 to 60000 with a few hot pixels, shown from 146 to 352: 0.3 % of its range. Red before: the edges stayed 1 % of the range
    /// apart, so the low one could not be typed at all and the high one went to 746.
    func testAWindowNarrowerThanAHundredthOfTheRangeCanBeRefined() {
        let range: (Float, Float) = (35, 60000)
        func fraction(_ value: Float) -> Float { (value - range.0) / (range.1 - range.0) }
        func value(_ fraction: Float) -> Float { HistogramWindowRules.edge(fraction: fraction, dataMin: range.0, dataMax: range.1) }
        let (low, high) = (fraction(146), fraction(352)), gap = HistogramWindowRules.leastGap(low: low, high: high)
        func typed(_ number: Float, isLow: Bool) -> Float {
            value(HistogramWindowRules.commit(typed: number, scale: 1, other: isLow ? high : low, isLow: isLow, dataMin: range.0, dataMax: range.1, gap: gap))
        }
        XCTAssertEqual(typed(160, isLow: true), 160, accuracy: 0.1)
        XCTAssertEqual(typed(300, isLow: false), 300, accuracy: 0.1)
        XCTAssertEqual(typed(400, isLow: true), 350, accuracy: 1, "past the other edge: a hundredth of the window under it")
        // A press at the very left of the bars took the low edge to −248; one point beside it is 300, and the high edge goes there.
        XCTAssertEqual(value(HistogramWindowRules.moved(to: 0, other: high, isLow: true, gap: gap)), 35, accuracy: 0.1)
        XCTAssertEqual(value(HistogramWindowRules.moved(to: 1.0 / 226, other: low, isLow: false, gap: gap)), 300.3, accuracy: 0.5)
    }

    /// The same scan on its full range, as a picture stands after Reset Range: both numbers are taken as typed, whichever comes first. Red
    /// before: the edges stayed a hundredth of the window apart that was shown while typing, so 352 after 146 became 744, and typed first 635.
    func testTheFirstNumberTypedIntoAWideWindowIsTakenAsItIs() {
        let range: (Float, Float) = (35, 60000)
        for lowFirst in [true, false] {
            var (low, high) = (Float(0), Float(1))
            func type(_ number: Float, isLow: Bool) {
                let edge = HistogramWindowRules.commit(typed: number, scale: 1, other: isLow ? high : low, isLow: isLow, dataMin: range.0, dataMax: range.1,
                                                       gap: HistogramWindowRules.leastGap(low: low, high: high))
                if isLow { low = edge } else { high = edge }
            }
            for isLow in [lowFirst, !lowFirst] { type(isLow ? 146 : 352, isLow: isLow) }
            XCTAssertEqual(HistogramWindowRules.edge(fraction: low, dataMin: range.0, dataMax: range.1), 146, accuracy: 0.1, "low first: \(lowFirst)")
            XCTAssertEqual(HistogramWindowRules.edge(fraction: high, dataMin: range.0, dataMax: range.1), 352, accuracy: 0.1, "low first: \(lowFirst)")
        }
        // The other edge's own value is no window: it stops short of it.
        XCTAssertEqual(HistogramWindowRules.commit(typed: 0.5, scale: 1, other: 0.5, isLow: true, gap: 0.01), 0.49, accuracy: 1e-6)
        XCTAssertGreaterThan(HistogramWindowRules.commit(typed: Float(0.5).nextUp, scale: 1, other: 0.5, isLow: false, gap: 0.01), 0.5, "a hair beside it: still two edges")
    }

    func testTheLeastGapIsAHundredthOfTheWindowAndNeverZero() {
        XCTAssertEqual(HistogramWindowRules.leastGap(low: 0, high: 1), 0.01)
        XCTAssertEqual(HistogramWindowRules.leastGap(low: 0.2, high: 0.4), 0.002, accuracy: 1e-7)
        for (low, high) in [(Float(0.5), Float(0.5)), (0.6, 0.4), (.nan, 1)] {
            let gap = HistogramWindowRules.leastGap(low: low, high: high)
            XCTAssertTrue((1e-6...0.01).contains(gap), "\(low) to \(high): \(gap)")
        }
        XCTAssertGreaterThan(HistogramWindowRules.moved(to: 0, other: 0.999, isLow: false, gap: 1e-6), 0.999, "the last digits of a Float still tell them apart")
    }

    /// Wherever the edges stand and whatever is asked for, an edge stays inside the range and on its own side, and VoiceOver's sliders have
    /// a way to go: an empty range stops the process.
    func testAnEdgeStaysInsideTheRangeAndASliderIsNeverEmpty() {
        let places: [Float] = [-1, 0, 1e-7, 0.0019, 0.0053, 0.5, 0.995, 0.9999999, 1, 2]
        for other in places {
            for gap in [Float(1e-6), 0.0001, 0.01] {
                for isLow in [true, false] {
                    let range = HistogramWindowRules.sliderRange(isLow: isLow, other: other, gap: gap)
                    XCTAssertLessThan(range.lowerBound, range.upperBound, "\(isLow) \(other) \(gap)")
                    for fraction in places + [.infinity, -.infinity] {
                        XCTAssertTrue((0...1).contains(HistogramWindowRules.moved(to: fraction, other: other, isLow: isLow, gap: gap)))
                    }
                }
            }
        }
    }

    func testCommitMapsThroughTheDataRange() {
        // Data spans 0.2...0.8; the value 0.5 is the middle of the window range.
        XCTAssertEqual(HistogramWindowRules.commit(typed: 0.5, scale: 1, other: 1, isLow: true, dataMin: 0.2, dataMax: 0.8), 0.5, accuracy: 1e-6)
        XCTAssertEqual(HistogramWindowRules.edge(fraction: 0.5, dataMin: 0.2, dataMax: 0.8), 0.5, accuracy: 1e-6)
        XCTAssertEqual(HistogramWindowRules.edge(fraction: 0, dataMin: 0.2, dataMax: 0.8), 0.2, accuracy: 1e-6)
        XCTAssertEqual(HistogramWindowRules.edge(fraction: 1, dataMin: 0.2, dataMax: 0.8), 0.8, accuracy: 1e-6)
    }

    func testNonPositiveScaleIsTreatedAsOne() {
        XCTAssertEqual(HistogramWindowRules.commit(typed: 0.3, scale: 0, other: 1, isLow: true), 0.3, accuracy: 1e-6)
        XCTAssertEqual(HistogramWindowRules.safeScale(-3), 1)
        XCTAssertEqual(HistogramWindowRules.safeScale(0), 1)
        XCTAssertEqual(HistogramWindowRules.safeScale(4120), 4120)
    }

    /// The data's three numbers keep their captions whatever the window (EMSuiteUI#253). Red before: "min" / "max" turned into
    /// "low" / "high" once the window was narrowed, which read as an inconsistency between rooms.
    func testTheStatisticsCaptionsAreFixed() {
        XCTAssertEqual(HistogramWindowRules.statisticsCaptions, ["min", "mean", "max"])
    }

    /// The window's two numbers stand under their handles; at the line's ends and close together they make way for each other.
    func testEachNumberOfTheWindowStandsUnderItsHandle() {
        func starts(_ low: CGFloat, _ high: CGFloat) -> [CGFloat] {
            let place = HistogramWindowRules.numberStarts(low: low, high: high, lowWidth: 30, highWidth: 40, in: 248)
            return [place.low, place.high]
        }
        XCTAssertEqual(starts(62, 186), [47, 166], "centred under each")
        XCTAssertEqual(starts(0, 248), [0, 208], "inside the line at its ends")
        XCTAssertEqual(starts(100, 110), [68.5, 106.5], "two handles side by side: the numbers part by the same way, 8 pt between them")
        XCTAssertEqual(starts(0, 3), [0, 38], "and at the start of the line the second makes way alone")
        XCTAssertEqual(starts(245, 248), [170, 208], "as the first does at its end")
    }

    /// VoiceOver moves a handle over the part of the range that is drawn. Over the whole range of an image with one hot pixel its smallest step was
    /// thirty times the window.
    func testASliderRunsOverThePartThatIsDrawn() {
        let part: ClosedRange<Float> = 0.1...0.3
        XCTAssertEqual(HistogramWindowRules.sliderRange(isLow: true, other: 0.25, gap: 0.01, part: part).lowerBound, 0.1)
        XCTAssertEqual(HistogramWindowRules.sliderRange(isLow: true, other: 0.25, gap: 0.01, part: part).upperBound, 0.24, accuracy: 1e-6)
        XCTAssertEqual(HistogramWindowRules.sliderRange(isLow: false, other: 0.15, gap: 0.01, part: part).lowerBound, 0.16, accuracy: 1e-6)
        XCTAssertEqual(HistogramWindowRules.sliderRange(isLow: false, other: 0.15, gap: 0.01, part: part).upperBound, 0.3)
    }
}

/// The footer showed seven significant digits (macTEM) and "1.23e+03" (mac4DSTEM). The default is four significant digits, whole
/// numbers from 1000, in the reader's decimal mark, never grouped.
nonisolated final class HistogramDefaultTextTests: XCTestCase {
    private let en = Locale(identifier: "en_US"), de = Locale(identifier: "de_DE")

    func testFourSignificantDigitsBelowAThousand() {
        XCTAssertEqual(HistogramChart.defaultValueText(0.123456, locale: en), "0.1235")
        XCTAssertEqual(HistogramChart.defaultValueText(0.123456, locale: de), "0,1235")
        XCTAssertEqual(HistogramChart.defaultValueText(12.3456, locale: en), "12.35")
        XCTAssertEqual(HistogramChart.defaultValueText(0, locale: en), "0")
        XCTAssertEqual(HistogramChart.defaultValueText(-0.5, locale: en), "-0.5")
    }

    func testWholeNumbersFromAThousandUpAreNeverRoundedIntoTheIntegerPart() {
        XCTAssertEqual(HistogramChart.defaultValueText(65535, locale: en), "65535")
        XCTAssertEqual(HistogramChart.defaultValueText(4120, locale: de), "4120")
        XCTAssertEqual(HistogramChart.defaultValueText(1234.5678, locale: en), "1235")
    }

    func testScaleAppliesAndANonFiniteValueIsADash() {
        XCTAssertEqual(HistogramChart.defaultValueText(0.5, scale: 4120, locale: en), "2060")
        XCTAssertEqual(HistogramChart.defaultValueText(0.5, scale: -3, locale: en), "0.5", "a non-positive scale is 1")
        XCTAssertEqual(HistogramChart.defaultValueText(.nan, locale: en), "\u{2014}")
    }
}

/// VoiceOver names each contrast-limit readout and reads its value after the name; the switches of the agent door's Settings section
/// carry their row's words (Electron-Microscopy-Studio#1023). Red before: the readouts were announced as a bare "0" or "20109", the
/// switches as a bare switch.
nonisolated final class HistogramAccessibilityTests: XCTestCase {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).resolvingSymlinksInPath()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    func testTheLimitReadoutsHaveANameAndAValue() throws {
        XCTAssertEqual(HistogramChart.edgeAccessibilityLabel(isLow: true), "Low limit")
        XCTAssertEqual(HistogramChart.edgeAccessibilityLabel(isLow: false), "High limit")
        let chart = try source("Sources/ShellControls/HistogramChart.swift")
        XCTAssertTrue(chart.contains(".accessibilityLabel(Self.edgeAccessibilityLabel(isLow: isLow))\n                .accessibilityValue(valueText(edge))"))
    }

    /// The log switch sits in the footer line beside Reset Range (control-placement §5, EMSuiteUI#253). Red before: it was a
    /// row of its own, "Log y-axis" in a label and a switch, and Reset Range a line beneath it. The switch that draws every value stands under it.
    func testTheLogSwitchSitsInTheFooterBesideResetRange() throws {
        let chart = try source("Sources/ShellControls/HistogramChart.swift")
        XCTAssertEqual(HistogramWindowRules.logSwitchTitle, "Log y-axis")
        XCTAssertEqual(HistogramWindowRules.allValuesTitle, "All values")
        XCTAssertTrue(chart.contains("HStack(spacing: 8) {\n                logSwitch\n                Spacer(minLength: 0)\n                resetButton\n"),
                      "Reset Range is on the switch's line")
        XCTAssertTrue(chart.contains("if hasPart {\n            footerSwitch(HistogramWindowRules.allValuesTitle, isOn: $showsAll)"))
        XCTAssertTrue(chart.contains(".controlSize(isRoomy ? .regular : .mini)"))
        XCTAssertFalse(chart.contains("Text(\"Log y-axis\")"), "no separate label row")
    }

    func testTheAgentSwitchesAreLabelled() throws {
        let section = try source("Sources/ShellAgentDoor/AgentDoorSettingsSection.swift")
        XCTAssertTrue(section.contains(".accessibilityLabel(\"Let agents on this Mac look at open windows\")"))
        XCTAssertTrue(section.contains(".accessibilityLabel(\"Let agents run analyses\")"))
    }
}
