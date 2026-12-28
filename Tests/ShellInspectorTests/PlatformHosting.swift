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
