// Snapshots of the shared views, in light and in dark (suite#137). They compare only on CI's macos-26 leg (SNAPSHOTS=1);
// elsewhere they skip. A new or changed picture fails the test and is attached to the pull request by CI; commit it under
// __Snapshots__/SharedViewSnapshotTests/ once it is reviewed (CONTRIBUTING.md, Snapshot tests).

import ShellControls
import ShellInspector
import ShellLayout
import ShellMetal
import ShellSnapshotTesting
import ShellSpectroscopy
import Foundation
import SwiftUI
import XCTest

nonisolated final class SharedViewSnapshotTests: XCTestCase {

    /// Draws `view` in both appearances and fails for each picture that is new or changed.
    @MainActor private func check<V: View>(_ name: String, size: CGSize, file: StaticString = #filePath, line: UInt = #line,
                                           @ViewBuilder _ view: () -> V) throws {
        try XCTSkipUnless(Snapshot.isEnabled, "snapshots are compared only where SNAPSHOTS=1 is set (CI's macos-26 leg)")
        let content = view()
        for appearance in SnapshotAppearance.allCases {
            let result = Snapshot.verify(content, named: name, size: size, appearance: appearance, testFile: file)
            if let failure = result.failure { XCTFail(failure, file: file, line: line) }
        }
    }

    @MainActor func testScaleBar() throws {
        try check("scale-bar", size: CGSize(width: 160, height: 40)) {
            ScaleBar(unitsPerPoint: 0.37, unitLabel: "nm").padding()
        }
    }

    @MainActor func testColorbars() throws {
        try check("colorbars", size: CGSize(width: 220, height: 240)) {
            VStack(alignment: .leading, spacing: 12) {
                Colorbar(colormap: .viridis, low: 0, high: 1250, unitLabel: "counts")
                Colorbar(colormap: .rdbu, low: -0.02, high: 0.02, unitLabel: "strain", marksZero: true)
                Colorbar(colormap: .gray, low: 0, high: 1, unitLabel: "a.u.", gamma: 0.5, showsMasked: true)
            }
            .padding()
        }
    }

    @MainActor func testInspectorSection() throws {
        try check("inspector-section", size: CGSize(width: 280, height: 220)) {
            InspectorSection("Calibration", status: "Read from file") {
                InspectorValueRow("Pixel size", "0.0999 nm⁻¹")
                InspectorValueRow("Camera length", "250 mm")
                InspectorValueRow("Source", "sha256:4f2a9c1e", mono: true)
                InspectorNote("Set from the gold ring standard.")
                InspectorWarning("Not quantitative: the pattern is saturated.")
            }
            .padding()
        }
    }

    /// The histogram with a narrowed window: the window's edges under their handles, the fixed min · mean · max, the footer's log switch
    /// beside Reset Range (EMSuiteUI#253).
    @MainActor func testHistogramChart() throws {
        let counts = (0..<64).map { i in Int(1000 * exp(-pow(Double(i) - 22, 2) / 80)) + 3 }
        try check("histogram-chart", size: CGSize(width: 280, height: 220)) {
            HistogramChart(counts: counts, statistics: HistogramStatistics(minimum: 0, maximum: 4095, mean: 1402),
                           rangeLo: .constant(0.1), rangeHi: .constant(0.8))
                .padding()
        }
    }

    /// An image of 16-bit counts with one hot pixel at 60,000, the window at the values of the image: the chart shows those, the arrow at max and
    /// the All values switch say that there are others.
    @MainActor private var hotPixel: some View {
        let levels = (0...59_800).map { level -> UInt32 in
            let distance = (Double(level) - 700) / 190
            return level == 59_800 ? 1 : UInt32(1000 * exp(-distance * distance / 2))
        }
        return HistogramChart(counts: [Int](repeating: 0, count: 96), statistics: HistogramStatistics(minimum: 200, maximum: 60_000, mean: 899),
                              rangeLo: .constant(0.0036), rangeHi: .constant(0.0199), detail: HistogramDetail(levels: levels))
    }

    @MainActor func testHistogramChartOfOneHotPixel() throws {
        try check("histogram-chart-hot-pixel", size: CGSize(width: 280, height: 240)) { hotPixel.padding() }
    }

    /// For fingers: larger grips that stand under the bars, numbers with a target of 44 pt.
    @MainActor func testHistogramChartRoomy() throws {
        try check("histogram-chart-roomy", size: CGSize(width: 360, height: 320)) { hotPixel.padding().environment(\.roomyControls, true) }
    }

    /// The shared on/off row (EMSuiteUI#253).
    @MainActor func testInspectorSwitchRow() throws {
        try check("inspector-switch-row", size: CGSize(width: 280, height: 90)) {
            VStack(alignment: .leading, spacing: 8) {
                InspectorSwitchRow("Objective aperture", isOn: .constant(true))
                InspectorSwitchRow("Frozen phonons", isOn: .constant(false))
            }
            .padding()
        }
    }

    /// The roomy density (EMSuiteUI#295): 44-pt rows on one grouped ground, large controls, the slider row on one line.
    @MainActor func testInspectorSectionRoomy() throws {
        try check("inspector-section-roomy", size: CGSize(width: 320, height: 540)) {
            VStack(alignment: .leading, spacing: 0) {
                InspectorSection("Display", expanded: .constant(true)) {
                    InspectorValueRow("Pixel size", "0.135 nm")
                    InspectorSwitchRow("Scale bar", isOn: .constant(true))
                    AdjustmentSlider("Gamma", value: .constant(1), in: 0.2...3)
                    InspectorRow("Colormap") { Text("Viridis").foregroundStyle(.secondary) }
                    SegmentedPicker(label: "Contrast", items: [(0, .title("Bright")), (1, .title("Dark"))], selection: .constant(0))
                    InspectorNote("Display only: the data are not changed.")
                    InspectorWarning("Not calibrated: the scale bar counts pixels.")
                }
                InspectorGroup {
                    InspectorActionRow {
                        Button("Reset") {}
                        Button("Export…") {}
                    }
                }
            }
            .environment(\.inspectorDensity, .roomy)
            .padding()
        }
    }

    // MARK: Picture tools (EMSuiteUI#304)

    @MainActor private static func diffractionTools() -> [PictureTool<Int>] {
        [PictureTool(id: 0, title: "Pan", systemImage: "hand.raised", instruction: "Drag to move the picture."),
         PictureTool(id: 1, title: "Spot", systemImage: "scope", instruction: "Click a spot to measure it."),
         PictureTool(id: 2, title: "Ring", systemImage: "circle.dashed", instruction: "Drag a ring onto a reflection."),
         PictureTool(id: 3, title: "Tilt", systemImage: "rotate.3d", instruction: "Drag to tilt.",
                     disabledReason: "The pattern has no centre.")]
    }

    /// A picture's stand-in (a Metal view is not in a cached bitmap): letterboxed at `aspect`, with its scale bar and colour key.
    @MainActor private static func picture(aspect: CGFloat) -> some View {
        ZStack {
            LinearGradient(colors: [.indigo, .black], startPoint: .top, endPoint: .bottom)
            PaneFooter {
                ScaleBar(unitsPerPoint: 0.004, unitLabel: "nm⁻¹")
            } trailing: {
                Colorbar(colormap: .viridis, low: 0, high: 1250, unitLabel: "counts")
            }
        }
        .aspectRatio(aspect, contentMode: .fit)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @MainActor func testPictureToolStrip() throws {
        try check("picture-tool-strip", size: CGSize(width: 110, height: 260)) {
            PictureToolStrip(tools: Self.diffractionTools(), selection: .constant(1)).padding()
        }
    }

    /// The strip beside the picture, the tool in hand in the header, the colour key above the zoom buttons.
    @MainActor func testPictureToolsOnAPanel() throws {
        let tools = Self.diffractionTools()
        try check("picture-tools-panel", size: CGSize(width: 620, height: 460)) {
            CentrePanel(title: "Diffraction", toolLine: PictureToolLine(tools[1])) {
                Self.picture(aspect: 1.2)
                    .pictureZoomControl(PaneZoomModel())
                    .pictureTools(tools, selection: .constant(1))
            } readout: {
                Text("x 96, y 412")
            }
        }
    }

    /// The zoom buttons over black and over white data, with a button off where it has nothing to do: at the fit, zoomed in, and at the
    /// smallest zoom.
    @MainActor func testZoomButtons() throws {
        let models = ([1, 4, 0.25] as [CGFloat]).map { (zoom: CGFloat) -> PaneZoomModel in
            let model = PaneZoomModel()
            model.state.zoom = zoom
            return model
        }
        try check("zoom-buttons", size: CGSize(width: 340, height: 180)) {
            HStack(spacing: 0) {
                ForEach([Color.black, .white], id: \.self) { data in
                    VStack(spacing: 0) {
                        ForEach(models.indices, id: \.self) { data.pictureZoomControl(models[$0]) }
                    }
                }
            }
        }
    }

    /// The region tools beside a map room's maps, the tool in hand named above them (the EDS and EELS rooms).
    @MainActor func testRegionToolsBesideMaps() throws {
        try check("region-tools-maps", size: CGSize(width: 620, height: 400)) {
            Self.picture(aspect: 1.5)
                .regionTools(.constant(.rectangle), room: "edx", answersShortcuts: false)
        }
    }

    /// The same with the maps' zoom buttons under the tools, as wide as the strip; in the lowest maps pane they stand beside it, and it scrolls.
    @MainActor func testRegionToolsWithZoomButtons() throws {
        var zoomed = MapViewTransform()
        zoomed.zoom(by: 2, about: CGPoint(x: 0.5, y: 0.5))
        for (name, height) in [("region-tools-zoom", 480.0), ("region-tools-zoom-low", 230.0)] {
            try check(name, size: CGSize(width: 620, height: height)) {
                Self.picture(aspect: 1.5)
                    .regionTools(.constant(.pointer), room: "edx", answersShortcuts: false, zoom: .constant(zoomed))
            }
        }
    }

    /// Two panels, one with tools: the other is as it was. The low window scrolls the strip.
    @MainActor func testPictureToolsInOneOfTwoPanels() throws {
        let tools = Self.diffractionTools()
        try check("picture-tools-two-panels", size: CGSize(width: 760, height: 240)) {
            WorkspaceCentre(storageKey: "snapshot.pictureTools") {
                CentrePanel(title: "Diffraction", toolLine: PictureToolLine(tools[2])) {
                    Self.picture(aspect: 1)
                        .pictureZoomControl(PaneZoomModel())
                        .pictureTools(tools, selection: .constant(2))
                }
            } trailing: {
                CentrePanel(title: "Image") { Self.picture(aspect: 1).pictureTools([PictureTool<Int>](), selection: .constant(0)) }
            }
        }
    }

    /// One header from wide to narrow: the instruction goes, then the tool's name, then the readout; the panel's name stays whole.
    @MainActor func testPanelHeaderFromWideToNarrow() throws {
        let tools = Self.diffractionTools()
        try check("panel-header-narrowing", size: CGSize(width: 480, height: 320)) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach([480.0, 360, 250, 180], id: \.self) { width in
                    CentrePanel(title: "Pattern", toolLine: PictureToolLine(tools[1])) {
                        Color.secondary.opacity(0.2)
                    } controls: {
                        Button("Fit") {}
                    } readout: {
                        Text("0.0999 nm⁻¹/px")
                    }
                    .frame(width: width, height: 80)
                }
            }
        }
    }

    /// A tight header with a file's name: the name shortens in the middle, the readout stays whole.
    @MainActor func testPanelHeaderWithALongTitle() throws {
        let tools = Self.diffractionTools()
        try check("panel-header-long-title", size: CGSize(width: 420, height: 90)) {
            CentrePanel(title: "twinned_nanowire_zone_axis_selected_area_0042.dm4", toolLine: PictureToolLine(tools[1])) {
                Color.secondary.opacity(0.2)
            } readout: {
                Text("0.0999 nm⁻¹/px")
            }
        }
    }

    @MainActor func testRunProgressBar() throws {
        try check("run-progress-bar", size: CGSize(width: 240, height: 40)) {
            // Determinate only: the indeterminate bar animates, so its picture depends on when it is drawn.
            RunProgressBar(progress: 0.4)
                .padding()
        }
    }
}
