// The steps slot and the window without a sidebar (EMSuiteUI#298), as an app writes them: both are opt-in, and the calls an
// app made before them still compile to the same types.

import AppKit
import ShellInspector
import SwiftUI
import XCTest
@testable import ShellLayout

nonisolated final class ToolbarStepsTests: XCTestCase {
    private enum Step: String, Sendable { case image, fft, particles }

    @MainActor private var steps: [ToolbarStep<Step>] {
        [ToolbarStep(.image, "Image"), ToolbarStep(.fft, "FFT"), ToolbarStep(.particles, "Particles")]
    }

    /// The call without `steps:` is the toolbar with no steps item: its Steps slot is `EmptyView`, which `body` leaves out.
    @MainActor func testAToolbarWithoutStepsHasNoStepsSlot() {
        let plain = ShellToolbar(display: { Text("d") }, verb: { Text("v") }, documentMenu: { Text("m") })
        XCTAssertTrue(type(of: plain) == ShellToolbar<EmptyView, Text, Text, NoToolbarItems, Text>.self)
        let stepped = ShellToolbar(steps: { ToolbarSteps(steps: steps, selection: .constant(Step.fft)) }, display: { Text("d") },
                                   verb: { Text("v") }, documentMenu: { Text("m") })
        XCTAssertTrue(type(of: stepped) == ShellToolbar<ToolbarSteps<Step>, Text, Text, NoToolbarItems, Text>.self)
    }

    /// The window without a sidebar is the window whose Sidebar slot is `EmptyView`: `ShellWindow` then builds no split view.
    @MainActor func testAWindowWithoutASidebarHasNoSidebarSlot() {
        let window = ShellWindow(navigation: PanelNavigation(), title: "t", canvas: { Text("c") }, inspector: { Text("i") },
                                 toolbar: { NoToolbarItems() })
        func sidebarSlot<S, C, I, T>(_: ShellWindow<S, C, I, T>) -> Any.Type { S.self }
        XCTAssertTrue(sidebarSlot(window) == EmptyView.self)
    }

    /// The switch is as wide as its titles need and no title is cut: more steps, a wider switch; in the roomy density it is
    /// at least 44 pt high, and in the regular one it is not made taller.
    @MainActor func testTheSwitchGrowsWithItsStepsAndIsATouchTargetWhenRoomy() {
        func size(_ view: some View) -> CGSize { NSHostingView(rootView: view).fittingSize }
        let two = size(ToolbarSteps(steps: Array(steps.prefix(2)), selection: .constant(Step.fft)))
        let three = size(ToolbarSteps(steps: steps, selection: .constant(Step.fft)))
        XCTAssertGreaterThan(three.width, two.width)
        XCTAssertLessThan(three.height, 44)
        let roomy = size(ToolbarSteps(steps: steps, selection: .constant(Step.fft)).environment(\.inspectorDensity, .roomy))
        XCTAssertGreaterThanOrEqual(roomy.height, 44)
    }
}
