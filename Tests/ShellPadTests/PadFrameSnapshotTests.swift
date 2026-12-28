//
//  PadFrameSnapshotTests.swift
//  Plan item 2.5: the iPad frame at the widths it has rules for, in light, dark and the largest text. iPad only: the top row is the
//  iPad's toolbar. Compared where SNAPSHOTS=1; the references are recorded on a Mac with SNAPSHOT_RECORD=1. A package's tests have no
//  screen and cannot draw glass, so the frame is drawn as with Reduce Transparency; the system's top row keeps its glass colours and shows
//  only its places. Glass is looked at in the running app.
//

#if os(iOS)
@testable import ShellPad
import ShellSnapshotTesting
import SwiftUI
import UIKit
import XCTest

nonisolated final class PadFrameSnapshotTests: XCTestCase {
    /// 13 inch lying and upright, 11 inch lying and upright, half and a third of a 13 inch.
    @MainActor private static let windows = [CGSize(width: 1376, height: 1032), CGSize(width: 1032, height: 1376), CGSize(width: 1210, height: 834),
                                             CGSize(width: 834, height: 1210), CGSize(width: 507, height: 1032), CGSize(width: 375, height: 1032)]

    @MainActor private func check(_ scene: PadDemo.Scene, named name: String, isTrayOpen: Bool = false, textSize: DynamicTypeSize = .large,
                                  file: StaticString = #filePath, line: UInt = #line) throws {
        try XCTSkipUnless(Snapshot.isEnabled, "snapshots are compared only where SNAPSHOTS=1 is set")
        for window in Self.windows {
            for appearance in SnapshotAppearance.allCases {
                let state = PadFrameState()
                state.setTray(open: isTrayOpen, in: PadSituation(window: window, hasResults: true))
                let result = Snapshot.verify(view(scene, state, textSize), named: "\(name)-\(Int(window.width))x\(Int(window.height))",
                                             size: window, appearance: appearance)
                if let failure = result.failure { XCTFail(failure, file: file, line: line) }
            }
        }
    }

    /// At rest: a picture taken in the middle of a movement holds nothing.
    @MainActor private func view(_ scene: PadDemo.Scene, _ state: PadFrameState, _ textSize: DynamicTypeSize) -> some View {
        PadDemo(scene, frame: state)
            .dynamicTypeSize(textSize)
            .environment(\.padIsOpaque, true)
            .transaction {
                $0.animation = nil
                $0.disablesAnimations = true
            }
    }

    /// Runs always, without a comparison: every scene is laid out, from no size at all through the sizes a window passes when it is resized.
    @MainActor func testEverySceneIsLaidOutAtAnySize() {
        for scene in PadDemo.Scene.allCases {
            let host = UIHostingController(rootView: view(scene, PadFrameState(), .large))
            let window = UIWindow(frame: .zero)
            window.rootViewController = host
            window.isHidden = false
            for size in [.zero, CGSize(width: 1, height: 1), CGSize(width: 320, height: 240)] + Self.windows + [.zero] {
                window.frame = CGRect(origin: .zero, size: size)
                host.view.frame = window.bounds
                host.view.setNeedsLayout()
                host.view.layoutIfNeeded()
            }
            window.isHidden = true
        }
    }

    @MainActor func testOnePictureWithItsTableClosed() throws { try check(.measure, named: "measure") }
    @MainActor func testOnePictureWithItsTableOpen() throws { try check(.measure, named: "measure-open", isTrayOpen: true) }
    @MainActor func testTwoPicturesWithAKey() throws { try check(.strain, named: "strain") }
    @MainActor func testTwoPicturesWithAPlot() throws { try check(.strain, named: "strain-open", isTrayOpen: true) }
    @MainActor func testASmallPictureAndAStrip() throws { try check(.disks, named: "disks") }
    @MainActor func testASpectrumUnderItsMap() throws { try check(.elements, named: "elements") }
    @MainActor func testBeforeAFileIsOpen() throws { try check(.start, named: "start") }
    @MainActor func testARunInProgress() throws { try check(.running, named: "running") }
    @MainActor func testTheLargestText() throws { try check(.measure, named: "largest-text", isTrayOpen: true, textSize: .accessibility5) }
}
#endif
