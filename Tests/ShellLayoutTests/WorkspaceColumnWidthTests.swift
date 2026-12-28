import SwiftUI
import XCTest
#if os(macOS)
import AppKit
#else
import UIKit
#endif
@testable import ShellLayout

/// The science keeps the column's width, whatever the strip below it says (#330) and the bottom area holds (#354): with a long status line the canvas
/// was wider than the column and the inspector covered its edge. Public parts only, so the tests also run on the layout before the fixes.
nonisolated final class WorkspaceColumnWidthTests: XCTestCase {
    /// Stands in the canvas and keeps the frame it was given.
    @MainActor private final class Probe {
        private(set) var frame: CGRect?

        func fill(_ geometry: GeometryProxy) -> Color {
            frame = geometry.frame(in: .named("column"))
            return .clear
        }
    }

    /// `paneWidth`: the bottom area is open, on a pane that needs this width.
    @MainActor private func canvasFrame(columnWidth: CGFloat, status: String, lastRun: String, style: ProcessAreaStyle = .panes,
                                        paneWidth: CGFloat? = nil) -> CGRect? {
        let probe = Probe()
        let navigation = PanelNavigation()
        let size = CGSize(width: columnWidth, height: 600)
        let column = WorkspaceColumn(
            navigation: navigation,
            tabs: [
                .output { Color.clear.frame(width: paneWidth) },
                ProcessTab(id: ProcessPaneID("lineage"), title: "Lineage", systemImage: "rectangle.trailinghalf.inset.filled") { EmptyView() },
            ],
            processAreaStyle: style,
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
        _ = NSApplication.shared
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: root)
        window.contentView = host
        host.frame = CGRect(origin: .zero, size: size)
        let lay = { host.layoutSubtreeIfNeeded() }
        #else
        // In a window: UIKit does not lay out a view that has none.
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = UIHostingController(rootView: root)
        window.isHidden = false
        let lay = { window.layoutIfNeeded() }
        #endif
        lay()
        if paneWidth != nil {
            // After the first layout: the column takes back its stored split when it appears.
            let shut = probe.frame
            navigation.showProcessArea = true
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            lay()
            guard let shut, let open = probe.frame, open.height < shut.height else { return nil }
        }
        return probe.frame
    }

    /// The reported window (a column of about 726 pt) and narrower ones. Red before: the canvas is 4 to 6 pt wider than
    /// the column.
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

    /// Red before: the pane's 900 pt become the column's width.
    @MainActor func testAPaneThatIsTooWideIsCutAndDoesNotWidenTheColumn() throws {
        for style in [ProcessAreaStyle.panes, .tabs] {
            for width in [CGFloat(360), 726] {
                let frame = try XCTUnwrap(canvasFrame(columnWidth: width, status: "", lastRun: "Disk detection — 0 s", style: style, paneWidth: 900),
                                          "the area did not open")
                XCTAssertEqual(frame.minX, 0, accuracy: 0.5, "\(style), \(width) pt: \(frame)")
                XCTAssertEqual(frame.width, width, accuracy: 0.5, "\(style), \(width) pt: \(frame)")
            }
        }
    }
}
