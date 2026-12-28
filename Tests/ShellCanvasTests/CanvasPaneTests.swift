//
//  CanvasPaneTests.swift
//  Role: the canvas in a window that changes its size, as an iPad does when it is turned.
//

import SwiftUI
import XCTest
@testable import ShellCanvas

nonisolated final class CanvasPaneTests: XCTestCase {
    /// Red under: the canvas's frame without its minimum of 0; the picture then holds the canvas at its larger size.
    @MainActor func testThePaneFollowsAWindowThatShrinks() {
        let model = CanvasModel(image: CGSize(width: 800, height: 700))
        let canvas = PictureCanvas(model, label: { _ in "" }) { Color.gray.canvasPlacement($0) } actions: { _ in EmptyView() }
        let window = Window(canvas)
        for size in [CGSize(width: 834, height: 1100), CGSize(width: 1210, height: 700), CGSize(width: 507, height: 600), CGSize(width: 1210, height: 834)] {
            window.resize(to: size)
            XCTAssertEqual(model.pane.width, size.width, accuracy: 0.5)
            XCTAssertEqual(model.pane.height, size.height, accuracy: 0.5)
        }
    }
}

/// A view in a window without a safe area, which can change its size.
@MainActor private final class Window<Content: View> {
    #if os(macOS)
    private let view: NSHostingView<Content>

    init(_ content: Content) { view = NSHostingView(rootView: content); view.sizingOptions = [] }

    func resize(to size: CGSize) { view.frame = CGRect(origin: .zero, size: size); settle { view.layoutSubtreeIfNeeded() } }
    #else
    private let window = UIWindow(frame: .zero)

    init(_ content: Content) {
        let host = UIHostingController(rootView: content)
        host.safeAreaRegions = []
        window.rootViewController = host
        window.isHidden = false
    }

    func resize(to size: CGSize) { window.frame = CGRect(origin: .zero, size: size); settle { window.layoutIfNeeded() } }
    #endif

    private func settle(_ layOut: () -> Void) {
        for _ in 0..<4 { layOut(); RunLoop.main.run(until: .now + 0.02) }
    }
}
