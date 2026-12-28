//
//  CrystalStyleControlsTests.swift
//  EMSuiteUI#202: the crystal's Style and Perspective controls as rows of a form, in light and dark, with polyhedra on offer and
//  without. Here because this target already draws snapshots of the crystal view's module. The pictures compare only on CI's macos-26 leg
//  (SNAPSHOTS=1); new ones are attached to the PR and committed under __Snapshots__/CrystalStyleControlsTests/ once reviewed.
//

import ShellCrystal
import ShellSnapshotTesting
import SwiftUI
import XCTest

nonisolated final class CrystalStyleControlsTests: XCTestCase {
    @MainActor private func check(_ name: String, style: CrystalStyle, hasPolyhedra: Bool, perspective: Bool, width: CGFloat = 320) throws {
        try XCTSkipUnless(Snapshot.isEnabled, "snapshots are compared only where SNAPSHOTS=1 is set (CI's macos-26 leg)")
        let view = Form {
            Section("Crystal") {
                CrystalStylePicker(selection: .constant(style), hasPolyhedra: hasPolyhedra)
                CrystalPerspectiveToggle(isOn: .constant(perspective))
            }
        }
        .formStyle(.grouped)
        for appearance in SnapshotAppearance.allCases {
            let result = Snapshot.verify(view, named: name, size: CGSize(width: width, height: 280), appearance: appearance)
            if let failure = result.failure { XCTFail(failure) }
        }
    }

    @MainActor func testSnapshotWithPolyhedra() throws { try check("crystal-style", style: .polyhedra, hasPolyhedra: true, perspective: true) }

    /// The narrowest inspector shows the longest name whole.
    @MainActor func testSnapshotInTheNarrowestInspector() throws {
        try check("crystal-style-narrow", style: .ballAndStick, hasPolyhedra: false, perspective: false, width: 280)
    }

    @MainActor func testSnapshotWithoutPolyhedra() throws { try check("crystal-style-no-polyhedra", style: .ballAndStick, hasPolyhedra: false, perspective: false) }
}
