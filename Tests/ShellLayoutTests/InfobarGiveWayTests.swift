import XCTest
@testable import ShellLayout

/// The infobar's give-way order in a narrow window (Paul, 2026-11-14): the task words keep their width; the run line drops ETA, then
/// elapsed, then the count.
nonisolated final class InfobarGiveWayTests: XCTestCase {
    /// Mutation: the parts dropped from the front -> red (the count goes first).
    func testTheRunLineDropsETAThenElapsedThenTheCount() {
        let line = OperationMetricsFormat.runLine(done: 800, total: 160_000, elapsed: 3, eta: 22, rate: nil, unit: "patterns")
        let lines = OperationMetricsFormat.runLineFallbacks(line)
        XCTAssertEqual(lines.count, 4)
        XCTAssertEqual(lines[0], line)
        XCTAssertTrue(lines[0].contains("ETA"))
        XCTAssertFalse(lines[1].contains("ETA"))
        XCTAssertTrue(lines[1].hasPrefix(lines[2] + " · "))
        XCTAssertEqual(lines[2], "\(SystemMonitor.count(800)) / \(SystemMonitor.count(160_000))")
        XCTAssertEqual(lines[3], "")
    }

    func testALineWithoutTimesFallsBackToTheCountThenNothing() {
        XCTAssertEqual(OperationMetricsFormat.runLineFallbacks("0 / 10"), ["0 / 10", ""])
        XCTAssertEqual(OperationMetricsFormat.runLineFallbacks(""), [""])
    }

    /// Mutation: the run's priority back above the status words while running -> red.
    func testTheTaskWordsOutlastTheRunNumbersAndTheGlanceGivesWayFirst() {
        let running = LayoutPolicy.infobarPriorities(isRunning: true)
        XCTAssertGreaterThan(running.status, running.run)
        XCTAssertGreaterThan(running.run, running.glance)
        let idle = LayoutPolicy.infobarPriorities(isRunning: false)
        XCTAssertGreaterThan(idle.status, idle.run)
        XCTAssertGreaterThan(idle.run, idle.glance, "views of one priority do not keep each other's minimum free (#330)")
    }
}

/// The strip never widens the column (#330): with a long status line the canvas was laid out wider than its column, and the inspector covered
/// the edge of the map and a pane toggle.
nonisolated final class InfobarWidthTests: XCTestCase {
    private enum Slot: CaseIterable { case empty, lastRun, running }

    @MainActor @ViewBuilder private func run(_ slot: Slot) -> some View {
        switch slot {
        case .empty: EmptyView()
        case .lastRun: InfobarLastRun("Detect All Disks on the selected region — 12:35, cancelled")
        case .running: InfobarRunReadout(operation: "Detect Disks", progress: 0.4, line: { _ in "800 / 160,000 · 0:03 · ETA 0:22" }, onCancel: {})
        }
    }

    @MainActor private func glance() -> InfobarGlance { InfobarGlance { "1.4 GB · resident" } }
    private static let widths = stride(from: CGFloat(360), through: 700, by: 20)
    private static let texts = ["", "Saved.", String(repeating: "Origin from Bragg peaks. ", count: 8)]

    @MainActor private func panes() -> [ProcessTab] {
        [.output { EmptyView() }, ProcessTab(id: ProcessPaneID("lineage"), title: "Lineage", systemImage: "rectangle.trailinghalf.inset.filled") { EmptyView() }]
    }

    /// Mutations: the glance with the "Last run" line's priority; the "Last run" line without its floor.
    @MainActor func testTheRowNeedsNoMoreThanTheColumn() {
        for slot in Slot.allCases {
            for text in Self.texts {
                for width in Self.widths {
                    let strip = Infobar(navigation: PanelNavigation(), tabs: panes(), processAreaStyle: .panes, hasDocument: true, availableHeight: 600,
                                        statusText: text, isRunning: slot == .running, run: run(slot), glance: glance())
                    let row = PlatformHostingController(rootView: strip.row).sizeThatFits(in: CGSize(width: width, height: 100)).width
                    XCTAssertLessThanOrEqual(row, width + 0.5, "\(slot), \(text.count) characters")
                }
            }
        }
    }

    /// Down to a column in which even the fixed parts do not fit. Mutation: the strip's frame without `minWidth: 0`.
    @MainActor func testTheStripIsAsWideAsItsColumnEvenWhenTheRowIsNot() {
        for width in [CGFloat(80), 160, 360, 700] {
            let strip = Infobar(navigation: PanelNavigation(), tabs: panes(), processAreaStyle: .panes, hasDocument: true, availableHeight: 600,
                                statusText: Self.texts[2], isRunning: false, run: run(.lastRun), glance: glance())
            XCTAssertEqual(PlatformHostingController(rootView: strip).sizeThatFits(in: CGSize(width: width, height: 100)).width, width, accuracy: 0.5)
        }
    }
}
