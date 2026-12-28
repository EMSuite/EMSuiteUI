//
//  PadFrameSnapshotTests.swift
//  Plan item 2.5: the iPad frame at the five widths it has rules for, in light, dark and the largest text. iPad only: the top row is the
//  iPad's toolbar. Compared where SNAPSHOTS=1; the references are recorded on a Mac with SNAPSHOT_RECORD=1. A package's tests have no
//  screen, so the pictures leave out the glass: they hold the places, the words and the text sizes.
//

#if os(iOS)
import ShellPad
import ShellSnapshotTesting
import SwiftUI
import XCTest

nonisolated final class PadFrameSnapshotTests: XCTestCase {
    /// 13 inch lying and upright, 11 inch lying and upright, half of a 13 inch.
    @MainActor private static let windows = [CGSize(width: 1376, height: 1032), CGSize(width: 1032, height: 1376), CGSize(width: 1210, height: 834),
                                             CGSize(width: 834, height: 1210), CGSize(width: 507, height: 1032)]

    @MainActor private func check(_ scene: PadDemo.Scene, named name: String, isTrayOpen: Bool = false, textSize: DynamicTypeSize = .large,
                                  file: StaticString = #filePath, line: UInt = #line) throws {
        try XCTSkipUnless(Snapshot.isEnabled, "snapshots are compared only where SNAPSHOTS=1 is set")
        for window in Self.windows {
            for appearance in SnapshotAppearance.allCases {
                let state = PadFrameState()
                state.setTray(open: isTrayOpen, in: PadSituation(window: window, hasResults: true))
                let result = Snapshot.verify(PadDemo(scene, frame: state).dynamicTypeSize(textSize),
                                             named: "\(name)-\(Int(window.width))x\(Int(window.height))", size: window, appearance: appearance)
                if let failure = result.failure { XCTFail(failure, file: file, line: line) }
            }
        }
    }

    @MainActor func testOnePictureWithItsTableClosed() throws { try check(.measure, named: "measure") }
    @MainActor func testOnePictureWithItsTableOpen() throws { try check(.measure, named: "measure-open", isTrayOpen: true) }
    @MainActor func testTwoPicturesWithAKey() throws { try check(.strain, named: "strain") }
    @MainActor func testTwoPicturesWithAPlot() throws { try check(.strain, named: "strain-open", isTrayOpen: true) }
    @MainActor func testBeforeAFileIsOpen() throws { try check(.start, named: "start") }
    @MainActor func testARunInProgress() throws { try check(.running, named: "running") }
    @MainActor func testTheLargestText() throws { try check(.measure, named: "largest-text", isTrayOpen: true, textSize: .accessibility5) }
}
#endif
