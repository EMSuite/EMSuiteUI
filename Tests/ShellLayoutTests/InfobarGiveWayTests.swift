import SwiftUI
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
        XCTAssertEqual(idle.run, idle.glance)
        XCTAssertGreaterThanOrEqual(LayoutPolicy.infobarLastRunMinimumWidth, LayoutPolicy.statusGlanceMinimumWidth, "equal shares, so equal floors (#330)")
    }
}

/// What the strip needs and what it takes, at any width of its column (#330). `WorkspaceColumnWidthTests` has the column around it.
nonisolated final class InfobarWidthTests: XCTestCase {
    private enum Slot: CaseIterable { case empty, shortLastRun, longLastRun, running }

    @MainActor @ViewBuilder private func run(_ slot: Slot) -> some View {
        switch slot {
        case .empty: EmptyView()
        case .shortLastRun: InfobarLastRun("Detect Disks — 2:35")
        case .longLastRun: InfobarLastRun("Detect All Disks on the selected region — 12:35, cancelled")
        case .running: InfobarRunReadout(operation: "Detect Disks", progress: 0.4, line: { _ in "800 / 160,000 · 0:03 · ETA 0:22" }, onCancel: {})
        }
    }

    private static let widths = stride(from: CGFloat(360), through: 760, by: 20)
    private static let texts = ["", "Saved.", String(repeating: "Origin from Bragg peaks. ", count: 8)]

    @MainActor private func strip(_ slot: Slot, _ text: String) -> Infobar<some View, InfobarGlance> {
        let panes: [ProcessTab] = [
            .output { EmptyView() },
            ProcessTab(id: ProcessPaneID("lineage"), title: "Lineage", systemImage: "rectangle.trailinghalf.inset.filled") { EmptyView() },
        ]
        return Infobar(navigation: PanelNavigation(), tabs: panes, processAreaStyle: .panes, hasDocument: true, availableHeight: 600,
                       statusText: text, isRunning: slot == .running, run: run(slot), glance: InfobarGlance { "1.4 GB · resident" })
    }

    @MainActor private func width(_ view: some View, offered: CGFloat) -> CGFloat {
        PlatformHostingController(rootView: view).sizeThatFits(in: CGSize(width: offered, height: 100)).width
    }

    /// Mutation: the "Last run" line with `compressibleSlotMinimum` as its floor -> red with a long status line and the short line.
    @MainActor func testTheRowTakesNoMoreThanItIsOfferedDownToItsFixedParts() {
        for slot in Slot.allCases {
            for text in Self.texts {
                let row = strip(slot, text).row
                let narrowest = width(row, offered: 0)
                if slot != .running { XCTAssertLessThan(narrowest, 360, "\(slot): an idle row fits every column a window allows") }
                for offered in Self.widths {
                    XCTAssertLessThanOrEqual(width(row, offered: offered), max(offered, narrowest) + 0.5,
                                             "\(slot), \(text.count) characters, \(offered) pt offered")
                }
            }
        }
    }

    /// An app's own buttons in the idle slot cannot shrink, so the row keeps their width free. Mutation: a floor around the slot itself -> red, and
    /// the buttons would lie over the memory icon.
    @MainActor func testTheIdleSlotKeepsTheWidthOfWhatCannotShrink() {
        func narrowest(_ buttons: CGFloat) -> CGFloat {
            let strip = Infobar(navigation: PanelNavigation(), tabs: [.output { EmptyView() }], processAreaStyle: .tabs, hasDocument: true,
                                availableHeight: 600, statusText: Self.texts[2], isRunning: false,
                                run: Color.clear.frame(width: buttons, height: 10), glance: InfobarGlance { "1.4 GB · resident" })
            return width(strip.row, offered: 0)
        }
        XCTAssertEqual(narrowest(90) - narrowest(40), 50, accuracy: 0.5)
    }

    /// Down to a column in which even the fixed parts do not fit. Mutation: the strip's frame without `minWidth: 0` -> red.
    @MainActor func testTheStripIsAsWideAsItsColumnEvenWhenTheRowIsNot() {
        for slot in Slot.allCases {
            for offered in [CGFloat(80), 160, 360, 726] {
                XCTAssertEqual(width(strip(slot, Self.texts[2]), offered: offered), offered, accuracy: 0.5, "\(slot)")
            }
        }
    }
}
