import Observation
import SwiftUI
import XCTest
#if os(macOS)
import AppKit
#else
import UIKit
#endif
@testable import ShellLayout

/// The rules that keep a room's picture still, as numbers (plan 2.26).
nonisolated final class SteadyPictureRuleTests: XCTestCase {
    /// Mutation: the picture centred in its pane -> red.
    func testABottomAreaMovesNothingWhileThePictureFitsAboveIt() {
        let column = CGSize(width: 726, height: 714), aspect: CGFloat = 2
        let shut = LayoutPolicy.pictureFrame(in: column, aspect: aspect)
        for fraction in stride(from: 0.05, through: 0.45, by: 0.05) {
            let canvas = ProcessAreaLayout.heights(fraction: fraction, available: column.height).canvas
            XCTAssertEqual(LayoutPolicy.pictureFrame(in: CGSize(width: column.width, height: canvas), aspect: aspect), shut)
        }
    }

    func testWithoutRoomThePictureShrinksButStaysAtTheTopAndCentred() {
        let frame = LayoutPolicy.pictureFrame(in: CGSize(width: 726, height: 400), aspect: 1)
        XCTAssertEqual(frame, CGRect(x: 163, y: 0, width: 400, height: 400))
        XCTAssertEqual(LayoutPolicy.pictureFrame(in: .zero, aspect: 1), .zero)
    }

    /// Mutation: `offerProcessPane` opens the area, as `selectProcessPane` does -> red.
    @MainActor func testAnOfferedTabWaitsInAShutArea() {
        let spots = ProcessPaneID("spots")
        let navigation = PanelNavigation()
        navigation.offerProcessPane(spots)
        XCTAssertFalse(navigation.showProcessArea, "the app never takes height from the picture")
        XCTAssertEqual(navigation.selectedProcessPane, spots)
        XCTAssertEqual(navigation.waitingProcessPane, spots)

        navigation.showProcessArea = true
        XCTAssertNil(navigation.waitingProcessPane, "seen")
        XCTAssertEqual(navigation.selectedProcessPane, spots, "the area opens on what was offered")
        navigation.showProcessArea = false
        XCTAssertNil(navigation.waitingProcessPane)
    }

    @MainActor func testAnOfferedTabComesToTheFrontOfAnOpenAreaAndKeepsItsHeight() {
        let navigation = PanelNavigation()
        navigation.processFraction = 0.4
        navigation.offerProcessPane(ProcessPaneID("spots"))
        XCTAssertEqual(navigation.processFraction, 0.4)
        XCTAssertEqual(navigation.selectedProcessPane, ProcessPaneID("spots"))
        XCTAssertNil(navigation.waitingProcessPane)
    }
}

/// The same rules in the real column: a platform view stands where the picture is, and its frame is read while words, runs and tabs come and
/// go around it. The widths are the centre's in a window of 1280, 1389 and 1710 points with both panels open.
nonisolated final class SteadyPictureColumnTests: XCTestCase {
    private enum Slot: CaseIterable { case empty, lastRun, running }

    @MainActor @Observable fileprivate final class Room {
        var status = ""
        var step: String?
        var isRunning = false
        var hasLastRun = false
        var tabs: [ProcessPaneID] = []
        var aspect: CGFloat = 1
    }

    private struct Column: View {
        let room: Room
        let navigation: PanelNavigation
        let probe: PlatformProbe

        var body: some View {
            WorkspaceColumn(
                navigation: navigation,
                tabs: room.tabs.map { id in ProcessTab(id: id, title: id.rawValue, systemImage: "tablecells") { Text(id.rawValue) } }
                    + [.output { Text("Output") }],
                processAreaStyle: .tabs, hasDocument: true, statusText: room.status, isRunning: room.isRunning
            ) {
                VStack(spacing: 0) {
                    SteadyRow(isReserved: true) {
                        if let step = room.step { Text(step).font(.callout).lineLimit(2) }
                    }
                    GeometryReader { pane in
                        let box = LayoutPolicy.fitted(in: pane.size, aspect: room.aspect)
                        ProbeView(view: probe)
                            .frame(width: box.width, height: box.height)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: LayoutPolicy.pictureAlignment)
                    }
                }
            } run: {
                if room.isRunning {
                    InfobarRunReadout(operation: "Detect Disks", progress: 0.4, line: { _ in "800 / 160,000 · 0:03 · ETA 0:22" }, onCancel: {})
                } else if room.hasLastRun {
                    InfobarLastRun("Detect All Disks — 12:35")
                }
            } glance: {
                InfobarGlance { "1.4 GB · resident" }
            }
        }
    }

    private static let long = String(repeating: "Origin from Bragg peaks. ", count: 12)

    /// Long status lines are #330's and have a test of their own. Mutations: the row without its height; the words measured instead of laid
    /// over it.
    @MainActor func testWordsRunsAndTabsLeaveThePictureWhereItIs() {
        for width in [CGFloat(726), 835, 1156] {
            let room = Room(), navigation = PanelNavigation()
            let stage = Stage(size: CGSize(width: width, height: 748)) { Column(room: room, navigation: navigation, probe: $0) }
            let resting = stage.pictureFrame()
            XCTAssertGreaterThan(resting.height, 600, "the picture is drawn")
            for status in ["", "Saved."] {
                for step in [nil, "Next: Detect Disks", Self.long] {
                    for slot in Slot.allCases {
                        room.status = status
                        room.step = step
                        room.isRunning = slot == .running
                        room.hasLastRun = slot == .lastRun
                        XCTAssertEqual(stage.pictureFrame(), resting,
                                       "status \(status.count), step \(step?.count ?? 0) characters, \(slot), column \(width)")
                    }
                }
            }
            let spots = ProcessPaneID("Spots")
            room.tabs = [spots, ProcessPaneID("Peaks")]
            navigation.offerProcessPane(spots)
            XCTAssertEqual(stage.pictureFrame(), resting, "tabs that come, and one that is offered")

            // The stage does follow the room: without this a window that never redraws would pass.
            room.aspect = 2
            XCTAssertNotEqual(stage.pictureFrame(), resting)
        }
    }

    /// Mutation: `LayoutPolicy.pictureAlignment` is the centre -> red.
    @MainActor func testTheBottomAreaLeavesAWidePictureWhereItIs() {
        let room = Room(), navigation = PanelNavigation()
        room.aspect = 2
        let stage = Stage(size: CGSize(width: 726, height: 748)) { Column(room: room, navigation: navigation, probe: $0) }
        let resting = stage.pictureFrame()
        XCTAssertGreaterThan(resting.height, 300, "the picture is drawn")
        navigation.showProcessArea = true
        XCTAssertEqual(stage.pictureFrame(), resting)
        navigation.selectProcessPane(ProcessPaneID("Peaks"))
        XCTAssertEqual(stage.pictureFrame(), resting)
        // A picture as high as its pane has no room under it: it gets smaller, and its top stays.
        room.aspect = 1
        let low = stage.pictureFrame()
        navigation.showProcessArea = false
        let tall = stage.pictureFrame()
        XCTAssertLessThan(low.height, tall.height)
        XCTAssertEqual(low.minY, tall.minY)
        XCTAssertEqual(low.midX, tall.midX, accuracy: 1)
    }
}

// MARK: - The stage

/// A view of its size in a window that is never shown, and where its picture stands.
@MainActor private final class Stage {
    private let probe = PlatformProbe(frame: .zero)
    private let window: PlatformWindow
    private let controller: PlatformViewController
    private let host: PlatformView

    init<Content: View>(size: CGSize, @ViewBuilder content: (PlatformProbe) -> Content) {
        let controller = PlatformHostingController(rootView: content(probe).frame(width: size.width, height: size.height))
        self.controller = controller
        host = controller.view
        #if os(macOS)
        _ = NSApplication.shared
        window = PlatformWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        #else
        window = PlatformWindow(frame: CGRect(origin: .zero, size: size))
        controller.safeAreaRegions = []
        window.rootViewController = controller
        window.isHidden = false
        #endif
        host.frame = CGRect(origin: .zero, size: size)
    }

    /// The picture's frame in the window's content, whole points.
    func pictureFrame() -> CGRect {
        lay()
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        lay()
        let frame = probe.convert(probe.bounds, to: host)
        return CGRect(x: frame.minX.rounded(), y: frame.minY.rounded(), width: frame.width.rounded(), height: frame.height.rounded())
    }

    private func lay() {
        #if os(macOS)
        host.layoutSubtreeIfNeeded()
        #else
        host.layoutIfNeeded()
        #endif
    }
}

#if os(macOS)
private typealias PlatformWindow = NSWindow
private typealias PlatformView = NSView
private typealias PlatformViewController = NSViewController
private typealias PlatformProbe = NSView

private struct ProbeView: NSViewRepresentable {
    let view: PlatformProbe
    func makeNSView(context: Context) -> PlatformProbe { view }
    func updateNSView(_ view: PlatformProbe, context: Context) {}
}
#else
private typealias PlatformWindow = UIWindow
private typealias PlatformView = UIView
private typealias PlatformViewController = UIViewController
private typealias PlatformProbe = UIView

private struct ProbeView: UIViewRepresentable {
    let view: PlatformProbe
    func makeUIView(context: Context) -> PlatformProbe { view }
    func updateUIView(_ view: PlatformProbe, context: Context) {}
}
#endif
