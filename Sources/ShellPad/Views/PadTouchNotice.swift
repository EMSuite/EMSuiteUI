//
//  PadTouchNotice.swift
//  Role: says that a picture was touched, and takes no touch from it.
//

import SwiftUI
#if os(iOS)
import UIKit
// The subclass methods come only with this submodule.
// swiftlint:disable:next duplicate_imports
import UIKit.UIGestureRecognizerSubclass
#endif

/// Calls `touched` when a finger, a Pencil or a pointer goes down on the view. A SwiftUI gesture that begins with the touch would keep UIKit's
/// pinch and two-finger pan (`touchZoomPan`) from beginning; this recognizer fails at once, so it is in nobody's way.
struct PadTouchNotice: ViewModifier {
    let touched: () -> Void

    func body(content: Content) -> some View {
        #if os(iOS)
        content.gesture(PadTouchDown(touched: touched))
        #else
        content.simultaneousGesture(TapGesture().onEnded(touched))
        #endif
    }
}

#if os(iOS)
private struct PadTouchDown: UIGestureRecognizerRepresentable {
    let touched: () -> Void

    func makeUIGestureRecognizer(context: Context) -> Recognizer { Recognizer() }

    func updateUIGestureRecognizer(_ recognizer: Recognizer, context: Context) { recognizer.touched = touched }

    final class Recognizer: UIGestureRecognizer {
        var touched: (() -> Void)?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            super.touchesBegan(touches, with: event)
            touched?()
            state = .failed
        }
    }
}
#endif
