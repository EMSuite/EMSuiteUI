import SwiftUI
import XCTest
#if os(macOS)
import AppKit
#else
import UIKit
#endif
@testable import ShellLayout

/// The science keeps its place and the column's width, whatever the strip below it says (#330): with a long status line the canvas moved right and the
/// inspector covered its edge. Public parts only, so the test also runs on the layout before the fix.
nonisolated final class WorkspaceColumnWidthTests: XCTestCase {
    /// Stands in the canvas and keeps the frame it was given.
    @MainActor private final class Probe {
        private(set) var frame: CGRect?

        func fill(_ geometry: GeometryProxy) -> Color {
            frame = geometry.frame(in: .named("column"))
            return .clear
        }
    }

    @MainActor private func canvasFrame(columnWidth: CGFloat, status: String, lastRun: String) -> CGRect? {
        let probe = Probe()
        let size = CGSize(width: columnWidth, height: 600)
        let column = WorkspaceColumn(
            navigation: PanelNavigation(),
            tabs: [
                .output { EmptyView() },
                ProcessTab(id: ProcessPaneID("lineage"), title: "Lineage", systemImage: "rectangle.trailinghalf.inset.filled") { EmptyView() },
            ],
            hasDocument: true, statusText: status, isRunning: false
        ) {
            GeometryReader { probe.fill($0) }
        } run: {
            InfobarLastRun(lastRun)
        } glance: {
            InfobarGlance { "1.4 GB · resident" }
        }
        let root = column.frame(width: size.width, height: size.height).coordinateSpace(.named("column"))
        #if os(macOS)
        let host = NSHostingView(rootView: root)
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        #else
        // In a window: UIKit does not lay out a view that has none.
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = UIHostingController(rootView: root)
        window.isHidden = false
        window.layoutIfNeeded()
        #endif
        return probe.frame
    }

    /// The reported window (a column of about 726 pt) and narrower ones. Red before: the canvas starts right of the column's edge.
    @MainActor func testTheCanvasFillsTheColumnUnderAnyStatusLine() throws {
        let long = String(repeating: "Origin from Bragg peaks ✓ fit RMS 0.465 px (Plane). ", count: 4)
        for status in ["", "Origin from Bragg peaks ✓ fit RMS 0.465 px (Plane)", long] {
            for lastRun in ["Disk detection — 0 s", "Detect All Disks on the selected region — 12:35, cancelled"] {
                for width in [CGFloat(360), 480, 600, 726] {
                    let frame = try XCTUnwrap(canvasFrame(columnWidth: width, status: status, lastRun: lastRun), "the canvas was not laid out")
                    let words = "\(status.count) characters, \(lastRun.count) in the last run, \(width) pt: \(frame)"
                    XCTAssertEqual(frame.minX, 0, accuracy: 0.5, words)
                    XCTAssertEqual(frame.width, width, accuracy: 0.5, words)
                }
            }
        }
    }
}
