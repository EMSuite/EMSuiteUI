//
//  StateSnapshotTests.swift
//  Plan 2.22: the loading, empty, error and "too large" screens in light and dark, in a short pane and in large type. Compared where SNAPSHOTS=1
//  is set (CI's snapshot leg). A test has no screen and cannot draw a material, so the panel is drawn as with Reduce Transparency. A wait with no count is left out: its spinner turns.
//

import Foundation
import ShellSnapshotTesting
import SwiftUI
import XCTest
@testable import ShellStates

nonisolated final class StateSnapshotTests: XCTestCase {
    @MainActor private static let pane = CGSize(width: 760, height: 560)

    @MainActor private func check<V: View>(_ view: V, _ name: String, size: CGSize = pane,
                                           appearances: [SnapshotAppearance] = SnapshotAppearance.allCases, line: UInt = #line) throws {
        try XCTSkipUnless(Snapshot.isEnabled, "snapshots are compared only where SNAPSHOTS=1 is set")
        // The test's window is never in front, and the Mac draws the next step blue only there.
        let shown = view.environment(\.locale, Locale(identifier: "en_US")).environment(\.appearsActive, true)
        for appearance in appearances {
            let result = Snapshot.verify(shown, named: name, size: size, appearance: appearance)
            if let failure = result.failure { XCTFail("\(name): \(failure)", line: line) }
        }
    }

    /// Twelve seconds in, 45 % done.
    @MainActor private func loading(inFrame: Bool = false) -> LoadingScreen {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var progress = WaitProgress(.count("patterns"), total: 900, startedAt: start)
        for second in 1...12 { progress.advance(to: Double(second) * 405 / 12, at: start.addingTimeInterval(Double(second))) }
        return LoadingScreen("Opening Si/SiGe layers", stage: "Reading the patterns", progress: progress, preview: nil, drawing: .scan,
                             wordsInFrame: inFrame, answersKeys: false, stop: {}, moment: start.addingTimeInterval(12))
    }

    @MainActor private func problem() throws -> Problem {
        let drive = NSError(domain: NSPOSIXErrorDomain, code: Int(POSIXErrorCode.EIO.rawValue))
        let error = NSError(domain: NSCocoaErrorDomain, code: 256,
                            userInfo: [NSUnderlyingErrorKey: drive, NSLocalizedDescriptionKey: "The file couldn’t be opened."])
        return try XCTUnwrap(Problem(.open("Si/SiGe layers.h5"), error: error))
    }

    @MainActor private let everyWay: [WayOut: () -> Void] = [.tryAgain: {}, .chooseFile: {}, .showInFiles: {}, .close: {}]

    @MainActor func testLoading() throws { try check(loading(), "loading") }

    @MainActor func testLoadingWithItsWordsInTheFrame() throws { try check(loading(inFrame: true), "loading-in-frame", appearances: [.dark]) }

    @MainActor func testAWaitWithoutAKnownWholeIsSpokenByItsCount() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var progress = WaitProgress(.count("patterns"), startedAt: start)
        progress.advance(to: 65_536, at: start.addingTimeInterval(1))
        XCTAssertEqual(LoadingScreen.spoken(progress.reading(at: start.addingTimeInterval(1), locale: Locale(identifier: "en_US"))), "65,536 patterns")
    }

    @MainActor func testEmpty() throws {
        try check(EmptyScreen("No spectrum here yet", text: "This file holds images only. Open a file with an EDS or EELS spectrum image.",
                              drawing: .spectrum, action: StateAction("Open…") {}, secondAction: StateAction("Try an Example") {}), "empty")
    }

    @MainActor func testTheDrawings() throws {
        let all = VStack(spacing: 24) { ForEach(StateDrawing.allCases, id: \.self) { StateDrawingView($0).frame(width: 220) } }
        try check(all, "drawings", size: CGSize(width: 280, height: 860))
    }

    @MainActor func testProblem() throws {
        try check(ProblemScreen(problem(), answersKeys: false, actions: everyWay, showsDetails: true), "problem")
    }

    @MainActor func testProblemInAShortPaneGivesUpItsMarkNotItsButtons() throws {
        try check(ProblemScreen(problem(), actions: everyWay), "problem-short", size: CGSize(width: 340, height: 210), appearances: [.light])
    }

    @MainActor func testProblemOverAPicture() throws {
        let refused: [(name: String, error: any Error)] = [("grid 1.dm4", CocoaError(.fileReadCorruptFile)),
                                                           ("grid 2.dm4", CocoaError(.fileReadNoPermission))]
        let several = try XCTUnwrap(Problem(files: refused, opened: 3))
        let picture = LinearGradient(colors: [.black, .gray, .white], startPoint: .topLeading, endPoint: .bottomTrailing)
        let pane = picture.problemPanel(.constant(several), actions: everyWay).environment(\.stateIsOpaque, true)
        try check(pane, "problem-panel")
        try check(pane, "problem-panel-narrow", size: CGSize(width: 340, height: 560), appearances: [.dark])
    }

    @MainActor func testTooLarge() throws {
        let gigabyte: Int64 = 1 << 30, free = 55 * gigabyte / 10
        let scan = Oversize(name: "Al-Cu overview.h5", needed: 184 * gigabyte / 10, available: free, ways: [
            .init(id: "bin2", title: "Every second detector pixel", note: "Half the resolution in the patterns", bytes: 46 * gigabyte / 10),
            .init(id: "stream", title: "Read from the drive", note: "Every calculation takes longer", bytes: nil),
        ])
        let screen = OversizeScreen(scan, choose: { _ in }, close: {})
        try check(screen, "too-large")
        #if !os(macOS)
        // The Mac has no text size setting.
        try check(screen.dynamicTypeSize(.accessibility3), "too-large-large-type", size: CGSize(width: 760, height: 900), appearances: [.light])
        try check(screen.dynamicTypeSize(.accessibility5), "too-large-narrow-largest-type", size: CGSize(width: 320, height: 1100), appearances: [.dark])
        #endif
    }
}
