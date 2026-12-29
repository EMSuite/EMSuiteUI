import Combine
import ShellControls
import SwiftUI
import XCTest
@testable import ShellInspector
import ShellLayout

/// `AdjustmentSlider.clamp(_:to:)` — the one piece of the inspector's
/// Lightroom-style slider row that is not a view and can be tested without
/// hosting one. It is the sole place a typed `TextField` value can land
/// outside the slider's own `range` before it reaches the bound `value`.
nonisolated final class InspectorRowsTests: XCTestCase {
    @MainActor func testClampLeavesAValueInsideRangeUnchanged() {
        XCTAssertEqual(AdjustmentSlider.clamp(0.5, to: 0.2...3.0), 0.5)
    }

    @MainActor func testClampPullsAValueBelowRangeUpToTheLowerBound() {
        XCTAssertEqual(AdjustmentSlider.clamp(-4, to: 0.2...3.0), 0.2)
    }

    @MainActor func testClampPullsAValueAboveRangeDownToTheUpperBound() {
        XCTAssertEqual(AdjustmentSlider.clamp(99, to: 0.2...3.0), 3.0)
    }

    /// VoiceOver's increment and decrement on the combined adjustment row: one step, else a tenth of the range,
    /// never past either end. Red under: `nudged` ignoring `step`, not clamping, or stepping by the whole range.
    @MainActor func testAnAccessibilityNudgeMovesOneStepOrATenthOfTheRangeWithinIt() {
        XCTAssertEqual(AdjustmentSlider.nudged(1, up: true, step: 0.5, in: 0...3), 1.5)
        XCTAssertEqual(AdjustmentSlider.nudged(1, up: false, step: 0.5, in: 0...3), 0.5)
        XCTAssertEqual(AdjustmentSlider.nudged(1, up: true, step: nil, in: 0...3), 1.3, accuracy: 1e-12)
        XCTAssertEqual(AdjustmentSlider.nudged(2.9, up: true, step: 0.5, in: 0...3), 3)
        XCTAssertEqual(AdjustmentSlider.nudged(0.1, up: false, step: nil, in: 0...3), 0)
        XCTAssertEqual(AdjustmentSlider.nudged(1, up: true, step: 0, in: 0...3), 1.3, accuracy: 1e-12, "a zero step is no step")
    }

    @MainActor func testClampAtEitherBoundReturnsThatBoundExactly() {
        XCTAssertEqual(AdjustmentSlider.clamp(0.2, to: 0.2...3.0), 0.2)
        XCTAssertEqual(AdjustmentSlider.clamp(3.0, to: 0.2...3.0), 3.0)
    }
}

/// `InspectorSection.sceneStorageKey(scope:title:)` — the other piece of the
/// inspector vocabulary that is pure and testable without hosting a view.
/// Two sections that share a title (F1: "Dataset" in the Info tab and
/// "Dataset" among the Settings tab's own actions) must resolve to two
/// different `@SceneStorage` keys once each is given its own `inspectorScope`,
/// or their expansion states collapse together.
nonisolated final class InspectorSectionScopeKeyTests: XCTestCase {
    @MainActor func testTheSameTitleUnderTwoScopesYieldsTwoDifferentKeys() {
        let infoKey = InspectorSection<EmptyView>.sceneStorageKey(scope: "info", title: "Dataset")
        let settingsKey = InspectorSection<EmptyView>.sceneStorageKey(scope: "settings", title: "Dataset")
        XCTAssertNotEqual(infoKey, settingsKey)
    }

    @MainActor func testTheKeyEmbedsScopeAndTitleInOrder() {
        XCTAssertEqual(
            InspectorSection<EmptyView>.sceneStorageKey(scope: "settings.map", title: "Result"),
            "inspector.section.settings.map.Result"
        )
    }
}

/// `InspectorMetrics` repeats numbers the apps read from `LayoutPolicy` (ShellInspector cannot import ShellLayout); the two must not drift.
nonisolated final class InspectorMetricsConsistencyTests: XCTestCase {
    @MainActor func testTheInspectorsNumbersAreLayoutPolicys() {
        XCTAssertEqual(InspectorMetrics.rowSpacing, LayoutPolicy.inspectorRowSpacing)
        XCTAssertEqual(InspectorMetrics.adjustmentValueWidth, LayoutPolicy.adjustmentValueWidth)
        XCTAssertEqual(InspectorMetrics.numericFieldWidth, LayoutPolicy.numericFieldWidth)
    }
}

/// The action row's one layout (MacEMUI#158): buttons side by side at equal shares while their ideal widths fit, a wider button keeping
/// its own width, else stacked (nil). One layout over the same buttons keeps a popover a button owns open when the row flips.
nonisolated final class InspectorActionRowLayoutTests: XCTestCase {
    @MainActor func testEqualSharesWhenEveryButtonFitsItsShare() {
        XCTAssertEqual(InspectorActionRowLayout.rowWidths(ideal: [40, 60], width: 206, spacing: 6), [100, 100])
    }

    @MainActor func testAWideButtonKeepsItsIdealWidth() {
        XCTAssertEqual(InspectorActionRowLayout.rowWidths(ideal: [30, 150, 20], width: 252, spacing: 6), [45, 150, 45])
    }

    @MainActor func testTooWideStacks() {
        XCTAssertNil(InspectorActionRowLayout.rowWidths(ideal: [100, 100], width: 205, spacing: 6))
        XCTAssertEqual(InspectorActionRowLayout.rowWidths(ideal: [100, 100], width: 206, spacing: 6), [100, 100])
    }

    @MainActor func testNoWidthOfferedIsTheIdealRow() {
        XCTAssertEqual(InspectorActionRowLayout.rowWidths(ideal: [40, 60], width: nil, spacing: 6), [40, 60])
        XCTAssertEqual(InspectorActionRowLayout.rowWidths(ideal: [], width: 100, spacing: 6), [])
    }
}

/// One on/off row for both apps (control-placement §3, EMSuiteUI#253): the title once, at the leading edge; a switch with its
/// label hidden; the title its spoken name. Red before: there was no such row, and the apps drew `Aperture ☐ Objective aperture`.
nonisolated final class InspectorSwitchRowTests: XCTestCase {
    @MainActor func testTheRowKeepsItsTitle() {
        XCTAssertEqual(InspectorSwitchRow("Frozen phonons", isOn: .constant(true)).title, "Frozen phonons")
    }

    func testTheSwitchIsASwitchWithItsLabelHiddenAndTheTitleSpoken() throws {
        let root = URL(fileURLWithPath: #filePath).resolvingSymlinksInPath()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let rows = try String(contentsOf: root.appendingPathComponent("Sources/ShellInspector/InspectorRows.swift"), encoding: .utf8)
        let expected = [
            "        InspectorRow(title, help: help) {",
            "            Toggle(title, isOn: isOn)",
            "                .toggleStyle(.switch)",
            "                .labelsHidden()",
            "                .accessibilityLabel(title)",
        ].joined(separator: "\n")
        XCTAssertTrue(rows.contains(expected))
    }
}

/// The inspector's density (EMSuiteUI#295): `.roomy` rows are at least 44 pt high, measured on the hosted rows; the default on
/// the Mac is `.regular`, whose rows keep the height of their content, and on iPad `.roomy` (EMSuiteUI#293). Red under: a row that does
/// not read the density, or the other default.
nonisolated final class InspectorDensityTests: XCTestCase {
    @MainActor private func height(_ row: some View, _ density: InspectorDensity?) -> CGFloat {
        let sized = row.frame(width: 320)
        if let density {
            return ownSize(sized.environment(\.inspectorDensity, density)).height
        }
        return ownSize(sized).height
    }

    @MainActor private func rows() -> [(String, AnyView)] {
        [
            ("row", AnyView(InspectorRow("Mode") { Text("Fast") })),
            ("switch", AnyView(InspectorSwitchRow("Aperture", isOn: .constant(true)))),
            ("value", AnyView(InspectorValueRow("Pixel size", "0.135 nm"))),
            ("slider", AnyView(AdjustmentSlider("Gamma", value: .constant(1), in: 0.2...3))),
            ("actions", AnyView(InspectorActionRow { Button("Run") {} })),
        ]
    }

    @MainActor func testEveryRoomyRowIsAtLeast44PointsHigh() {
        for (name, row) in rows() {
            XCTAssertGreaterThanOrEqual(height(row, .roomy), 44, name)
        }
    }

    #if os(macOS)
    @MainActor func testTheDefaultIsRegularAndLeavesARowAtItsOwnHeight() {
        XCTAssertEqual(EnvironmentValues().inspectorDensity, .regular)
        for (name, row) in rows() {
            let plain = height(row, nil)
            XCTAssertEqual(height(row, .regular), plain, name)
            // The regular slider row is two lines (label and value over the slider) and measures 44 pt by itself.
            if name != "slider" { XCTAssertLessThan(plain, 44, name) }
        }
    }
    #else
    @MainActor func testTheDefaultIsRoomy() {
        XCTAssertEqual(EnvironmentValues().inspectorDensity, .roomy)
        XCTAssertTrue(EnvironmentValues().roomyControls)
        for (name, row) in rows() {
            XCTAssertEqual(height(row, nil), height(row, .roomy), name)
        }
    }
    #endif

    @MainActor func testARoomySectionsTitleRowIsATarget() {
        let section = InspectorSection("Display", expanded: .constant(false)) { InspectorValueRow("A", "1") }
        XCTAssertGreaterThanOrEqual(height(section, .roomy), 44)
    }

    /// The buttons themselves, not only their row: the row less its own padding. Red under: a system-sized button in a tall row.
    @MainActor func testARoomyButtonIsATarget() {
        let inset = 2 * InspectorDensity.roomy.notePadding
        XCTAssertEqual(height(InspectorActionRow { Button("Run") {} }, .roomy) - inset, 44, accuracy: 2)
        XCTAssertLessThan(height(InspectorActionRow { Button("Run") {} }, .regular), 36)
    }

    @MainActor func testTheSharedControlsFollowTheDensity() {
        let picker = SegmentedPicker(label: "Mode", items: [(0, .title("Dark")), (1, .title("Bright"))], selection: .constant(0))
        XCTAssertGreaterThanOrEqual(height(picker, .roomy), 44)
        XCTAssertLessThan(height(picker, .regular), 36)
        var environment = EnvironmentValues()
        environment.inspectorDensity = .roomy
        XCTAssertTrue(environment.roomyControls)
        environment.inspectorDensity = .regular
        XCTAssertFalse(environment.roomyControls)
    }

    /// Rows on glass: at larger text a label or value that does not fit beside the other goes under it, whole. Red under: a row that keeps one
    /// line whatever the size, or one that changes at the standard size, where the Mac's windows are.
    @MainActor func testAtLargerTextALegibleRowPutsTheControlUnderItsLabel() {
        func size(_ row: some View, _ legibility: InspectorLegibility, _ type: DynamicTypeSize) -> CGSize {
            ownSize(row.frame(width: 240).environment(\.inspectorDensity, .roomy).environment(\.inspectorLegibility, legibility).dynamicTypeSize(type))
        }
        for (name, row) in rows() where name != "actions" {
            XCTAssertEqual(size(row, .high, .large), size(row, .standard, .large), name)
        }
        XCTAssertFalse(InspectorLegibility.standard.stacks(at: .accessibility5))
        XCTAssertFalse(InspectorLegibility.high.stacks(at: .large))
        XCTAssertTrue(InspectorLegibility.high.stacks(at: .xLarge))
        let row = InspectorRow("Colour range of the map") { Text("Automatic, 2 to 98 %").fixedSize() }
        XCTAssertGreaterThan(size(row, .high, .xLarge).height, size(row, .standard, .xLarge).height + 4)
        XCTAssertTrue(InspectorLabelPair.fits(label: 100, control: 88, width: 200))
        XCTAssertFalse(InspectorLabelPair.fits(label: 100, control: 89, width: 200))
        XCTAssertTrue(InspectorLabelPair.fits(label: 100, control: 89, width: nil))
        // A path is whole on glass, where no pointer can read the rest of it.
        let path = InspectorValueRow("File", String(repeating: "folder/", count: 12), mono: true)
        XCTAssertGreaterThan(size(path, .high, .large).height, size(path, .standard, .large).height + 8)
        XCTAssertEqual(InspectorLegibility.standard.fieldWidth(64, scale: 3), 64)
        XCTAssertEqual(InspectorLegibility.high.fieldWidth(64, scale: 0.8), 64)
        XCTAssertEqual(InspectorLegibility.high.fieldWidth(64, scale: 1.5), 96)
        XCTAssertEqual(InspectorLegibility.high.fieldWidth(64, scale: 3), 192)
        XCTAssertEqual(InspectorSliderLayout.slider(label: 60, value: 76, width: 240), 80)
        XCTAssertNil(InspectorSliderLayout.slider(label: 61, value: 76, width: 240))
    }

    /// A slider's label at the largest text in a narrow window has a line of its own and breaks between words, never between letters.
    /// Red on iPad under a label that shares its line with a field of a fixed width; the Mac's text does not grow, so there it cannot fail.
    @MainActor func testALongSliderLabelHasItsOwnLineAtTheLargestText() {
        func height(_ label: String, _ type: DynamicTypeSize) -> CGFloat {
            ownSize(AdjustmentSlider(label, value: .constant(12), in: 0...50, unit: "mrad").frame(width: 295)
                .environment(\.inspectorDensity, .roomy).environment(\.inspectorLegibility, .high).dynamicTypeSize(type)).height
        }
        // Both labels are one word that fits the row: the longer one takes no more lines than the short one's own.
        let line = ownSize(Text("Threshold").font(.body).dynamicTypeSize(.accessibility5).fixedSize()).height
        XCTAssertLessThan(height("Threshold", .accessibility5), height("On", .accessibility5) + 1.5 * line)
    }

    /// The same on both, with views of a fixed size: a wide label and value stand over each other and over the slider, a narrow pair shares a line.
    @MainActor func testTheSliderRowPutsUnderEachOtherWhatDoesNotFit() {
        func height(label: CGFloat, isOneLine: Bool) -> CGFloat {
            ownSize(InspectorSliderLayout(isOneLine: isOneLine, padding: 8) {
                Color.clear.frame(width: label, height: 20)
                Color.clear.frame(height: 30)
                Color.clear.frame(width: 100, height: 20)
            }.frame(width: 300)).height
        }
        XCTAssertEqual(height(label: 60, isOneLine: true), 30)
        XCTAssertEqual(height(label: 60, isOneLine: false), 8 + 20 + 4 + 30 + 8)
        XCTAssertEqual(height(label: 100, isOneLine: true), 8 + 20 + 4 + 30 + 8, "the slider would have less than 80 pt")
        XCTAssertEqual(height(label: 200, isOneLine: false), 8 + 20 + 4 + 20 + 4 + 30 + 8)
    }

    /// A number that is being typed outlives a change of the text size. Red under an `if` between a row's arrangements, and on iPad, where the
    /// text grows, under a `ViewThatFits`.
    @MainActor func testALegibleRowKeepsItsControlWhenTheTextGrows() {
        final class Seen: ObservableObject {
            @Published var size = DynamicTypeSize.large
            var ids: Set<UUID> = []
            var sizes: Set<DynamicTypeSize> = []
        }
        struct Control: View {
            let seen: Seen
            @State private var id = UUID()
            @Environment(\.dynamicTypeSize) private var size
            var body: some View {
                let _ = (seen.ids.insert(id), seen.sizes.insert(size))
                Color.clear.frame(width: 150, height: 20)
            }
        }
        struct Host: View {
            @ObservedObject var seen: Seen
            var body: some View {
                InspectorRow("Mode") { Control(seen: seen) }
                    .frame(width: 240).environment(\.inspectorLegibility, .high).dynamicTypeSize(seen.size)
            }
        }
        let seen = Seen(), host = LiveHost(Host(seen: seen))
        host.layOut()
        seen.size = .accessibility5
        RunLoop.main.run(until: .now + 0.05)
        host.layOut()
        XCTAssertEqual(seen.sizes, [.large, .accessibility5])
        XCTAssertEqual(seen.ids.count, 1)
    }

    /// A row's help text (EMSuiteUI#322): in `.roomy` the label opens it and shows so; without a text, and in `.regular` with one, the
    /// row is what it was. Measured on the hosted rows' ideal widths: the mark is what makes a row wider.
    /// Red under: a mark in `.regular`, a mark without a text, or a row that does not hand its text to its label.
    @MainActor func testOnlyARoomyRowWithAHelpTextHasTheMark() {
        func width(_ row: some View, _ density: InspectorDensity) -> CGFloat {
            ownSize(row.environment(\.inspectorDensity, density).fixedSize()).width
        }
        let rows: [(String, (String?) -> AnyView)] = [
            ("row", { AnyView(InspectorRow("Mode", help: $0) { Text("Fast") }) }),
            ("switch", { AnyView(InspectorSwitchRow("Aperture", help: $0, isOn: .constant(true))) }),
            ("value", { AnyView(InspectorValueRow("Pixel size", "0.135 nm", help: $0)) }),
            ("slider", { AnyView(AdjustmentSlider("Gamma", help: $0, value: .constant(1), in: 0.2...3, defaultValue: 1)) }),
        ]
        for (name, row) in rows {
            XCTAssertGreaterThan(width(row("What it means."), .roomy), width(row(nil), .roomy) + 8, name)
            XCTAssertEqual(width(row(" "), .roomy), width(row(nil), .roomy), name)
            XCTAssertEqual(width(row("What it means."), .regular), width(row(nil), .regular), name)
            XCTAssertEqual(height(row("What it means."), .regular), height(row(nil), .regular), name)
            XCTAssertEqual(height(row("What it means."), .roomy), height(row(nil), .roomy), accuracy: 2, name)
        }
        XCTAssertTrue(InspectorHelp.opens("What it means.", density: .roomy))
        XCTAssertFalse(InspectorHelp.opens("What it means.", density: .regular))
        XCTAssertEqual(InspectorHelp.buttonName("Gamma"), "About Gamma")
    }

    /// The label that opens a text is 44 pt high itself, so its press target stays inside the row: over a stacked value, and beside a
    /// control taller than that (EMSuiteUI#322). Red under: a target that only lies over the label.
    @MainActor func testAStackedValueRowHoldsItsTarget() {
        let long = String(repeating: "relative reference ", count: 4)
        let row = InspectorValueRow(long, long, help: "What it means.")
        XCTAssertGreaterThanOrEqual(height(row, .roomy), 44 + 14)
        XCTAssertEqual(height(row, .regular), height(InspectorValueRow(long, long), .regular))
        // One line of value under the label, and the row still keeps clear of the hairline below it.
        XCTAssertGreaterThanOrEqual(height(InspectorValueRow(long, "3.92 px", help: "What it means."), .roomy), 44 + 14 + 8)
        XCTAssertGreaterThan(height(InspectorValueRow(long, "3.92 px"), .roomy), 44)
        func tall(_ help: String?) -> some View { InspectorRow("Mode", help: help) { VStack { Text("Fast"); Color.clear.frame(width: 40, height: 80) } } }
        XCTAssertGreaterThan(height(tall("What it means."), .roomy), height(tall(nil), .roomy) + 6)
    }

    /// A help text that changes, comes or goes leaves the row's own state alone: a field keeps its focus, a slider its drag. A probe in the
    /// row draws its own identity, which is new when SwiftUI builds the row anew.
    /// Red under: a branch on the text around the row, on hover, in the popover or among the VoiceOver actions.
    @MainActor func testAChangingHelpTextKeepsTheRow() {
        final class Help: ObservableObject { @Published var text = "" }
        final class Seen { var ids: Set<UUID> = []; var texts: [String] = [] }
        struct Probe: View {
            let seen: Seen
            @State private var id = UUID()
            var body: some View { seen.ids.insert(id); return Text("Fast") }
        }
        struct Host: View {
            @ObservedObject var help: Help
            let seen: Seen
            var body: some View { seen.texts.append(help.text); return InspectorRow("Mode", help: help.text) { Probe(seen: seen) } }
        }
        for density in InspectorDensity.allCases {
            let help = Help(), seen = Seen()
            let host = LiveHost(Host(help: help, seen: seen).environment(\.inspectorDensity, density))
            host.layOut()
            let texts = ["Short: what it means.", String(repeating: "A long first phrase with no end ", count: 5), "", "Again."]
            for text in texts {
                help.text = text
                RunLoop.main.run(until: .now + 0.05)
                host.layOut()
            }
            XCTAssertTrue(Set(seen.texts).isSuperset(of: texts), "every text reached the hosted row, \(density)")
            XCTAssertEqual(seen.ids.count, 1, "\(density)")
        }
    }

    @MainActor func testTheDensitysNumbers() {
        XCTAssertNil(InspectorDensity.regular.minRowHeight)
        XCTAssertEqual(InspectorDensity.roomy.minRowHeight, 44)
        XCTAssertEqual(InspectorDensity.roomy.controlSize, .large)
        XCTAssertEqual(InspectorDensity.regular.controlSize, .regular)
        XCTAssertEqual(InspectorDensity.roomy.sectionSpacing, 12)
        XCTAssertEqual(InspectorDensity.regular.sectionSpacing, 2 * InspectorMetrics.sectionPadding)
    }
}
