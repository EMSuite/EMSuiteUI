//
//  PlatformHosting.swift
//  The hosting controller these tests measure with, AppKit's on the Mac and UIKit's on iPad (EMSuiteUI#293).
//

import SwiftUI
#if os(macOS)
import AppKit

typealias PlatformHostingController = NSHostingController
#else
import UIKit

typealias PlatformHostingController = UIHostingController
#endif

/// The size a view takes by itself.
@MainActor func ownSize(_ view: some View) -> CGSize {
    #if os(macOS)
    NSHostingView(rootView: view).fittingSize
    #else
    UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: 10_000, height: 10_000))
    #endif
}

/// A view that stays hosted while a test changes what it shows.
@MainActor final class LiveHost<Content: View> {
    #if os(macOS)
    private let view: NSHostingView<Content>

    init(_ content: Content) { view = NSHostingView(rootView: content) }

    func layOut() { view.layoutSubtreeIfNeeded() }
    #else
    /// In a window: UIKit does not update a view that has none.
    private let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 800))

    init(_ content: Content) {
        window.rootViewController = UIHostingController(rootView: content)
        window.isHidden = false
    }

    func layOut() { window.rootViewController?.view.setNeedsLayout(); window.layoutIfNeeded() }
    #endif
}
