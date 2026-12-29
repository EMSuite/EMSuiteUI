//
//  SidewaysDrag.swift
//  Role: a finger's drag that begins only sideways, for a control in a list that scrolls up and down. UIKit: a SwiftUI `DragGesture` cannot
//        refuse a direction, so it either takes the scroll or loses to it.
//

import SwiftUI
#if !os(macOS)
import UIKit
#endif

/// Whether a finger that moves this fast goes sideways rather than up or down.
nonisolated enum SidewaysMove {
    static func isSideways(_ speed: CGSize) -> Bool { abs(speed.width) > abs(speed.height) }
}

#if !os(macOS)
struct SidewaysDrag: UIGestureRecognizerRepresentable {
    /// Where the finger landed and where it is, in the view's points.
    let onChange: (_ start: CGFloat, _ now: CGFloat) -> Void
    /// The end, and a cancellation too.
    let onEnd: () -> Void

    init(onChange: @escaping (_ start: CGFloat, _ now: CGFloat) -> Void, onEnd: @escaping () -> Void) {
        self.onChange = onChange
        self.onEnd = onEnd
    }

    final class Delegate: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let speed = pan.velocity(in: pan.view)
            return SidewaysMove.isSideways(CGSize(width: speed.x, height: speed.y))
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Delegate { Delegate() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed:
            let now = context.converter.localLocation.x
            onChange(now - recognizer.translation(in: recognizer.view).x, now)
        case .ended, .cancelled, .failed: onEnd()
        default: break
        }
    }
}
#endif
