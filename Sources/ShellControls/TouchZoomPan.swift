//
//  TouchZoomPan.swift
//  Role: `zoomPan` under fingers and a Pencil: two fingers zoom and pan the picture together, as in Photos and Maps, and one drags it.
//        UIKit: SwiftUI's `MagnifyGesture` reports no movement of the fingers' midpoint, and beside a `DragGesture` both would write the
//        same offset from one touch. The two-finger recognisers work over a tool's own one-finger gestures; the one-finger drag stays
//        SwiftUI's, so a tool inside the pane still comes first.
//

import SwiftUI
#if !os(macOS)
import UIKit
#endif

/// What the two-finger recognisers of one pane have seen since the fingers landed: they run together and end one by one.
/// Plain arithmetic on the pane's model, so it is built and tested on the Mac too.
@MainActor
final class TouchZoomSession {
    enum Part: Hashable { case pinch, pan }

    private var active: Set<Part> = []
    private var anchor = CGPoint.zero
    private var magnification: CGFloat = 1
    private var translation = CGSize.zero
    /// The parts that have begun since the fingers landed, and what each reported when the picture was last settled: a recogniser that
    /// ends and begins again counts from nothing while the other counts on.
    private var seen: Set<Part> = []
    private var settledMagnification: CGFloat = 1
    private var settledTranslation = CGSize.zero
    /// The one-finger drag a second finger interrupted, known by where it began: ignored for the rest of its life, or the picture
    /// would jump when a finger lifts.
    private var interruptedDrag: CGPoint?

    var isActive: Bool { !active.isEmpty }

    func takesDrag(from start: CGPoint) -> Bool {
        if isActive { interruptedDrag = start }
        return interruptedDrag != start
    }

    /// `location` is the fingers' midpoint in the box's points.
    func begin(_ part: Part, at location: CGPoint, model: PaneZoomModel, box: CGSize) {
        if active.isEmpty {
            seen = []
            magnification = 1
            translation = .zero
            settledMagnification = 1
            settledTranslation = .zero
            model.update { $0.settle(in: box) }
        } else if seen.contains(part) {
            // Begun again beside the other: keep what is shown and count both from here.
            model.update { $0.settle(in: box) }
            if part == .pinch { magnification = 1 } else { translation = .zero }
            settledMagnification = magnification
            settledTranslation = translation
            anchor = ZoomPan.anchor(for: location, in: box)
            active.insert(part)
            return
        }
        seen.insert(part)
        // The landing point: the midpoint now, less what the pan has moved it already.
        let landed = CGPoint(x: location.x - moved.width, y: location.y - moved.height)
        if active.isEmpty || part == .pinch { anchor = ZoomPan.anchor(for: landed, in: box) }
        active.insert(part)
    }

    func change(magnification: CGFloat? = nil, translation: CGSize? = nil, model: PaneZoomModel, box: CGSize) {
        guard isActive else { return }
        if let magnification { self.magnification = magnification }
        if let translation { self.translation = translation }
        model.update { $0.touch(magnification: self.magnification / settledMagnification, anchor: anchor, translation: moved, in: box) }
    }

    /// How far the fingers have moved since the picture was last settled.
    private var moved: CGSize {
        CGSize(width: translation.width - settledTranslation.width, height: translation.height - settledTranslation.height)
    }

    func end(_ part: Part, model: PaneZoomModel, box: CGSize) {
        guard active.remove(part) != nil, active.isEmpty else { return }
        model.update { $0.settle(in: box) }
    }
}

#if !os(macOS)
struct TouchZoomPan: ViewModifier {
    let model: PaneZoomModel
    let box: CGSize
    @State private var session = TouchZoomSession()
    @GestureState private var isDragging = false

    func body(content: Content) -> some View {
        content
            // At the fit there is nothing to move, and a list the picture stands in must scroll.
            .gesture(drag, isEnabled: model.canPan)
            .gesture(TwoFingerPinch(session: session, model: model, box: box))
            .gesture(TwoFingerPan(session: session, model: model, box: box))
            // A cancelled drag has no `onEnded`: keep what it showed.
            .onChange(of: isDragging) { _, dragging in
                if !dragging, !session.isActive { model.update { $0.settle(in: box) } }
            }
    }

    private var drag: some Gesture {
        DragGesture()
            .updating($isDragging) { _, dragging, _ in dragging = true }
            .onChanged { value in
                guard session.takesDrag(from: value.startLocation) else { return }
                model.update { $0.touch(magnification: 1, anchor: .zero, translation: value.translation, in: box) }
            }
            .onEnded { value in
                guard session.takesDrag(from: value.startLocation) else { return }
                model.update { $0.settle(in: box) }
            }
    }
}

/// Lets a pane's pinch and two-finger pan run together, and with nothing else.
final class TwoFingerDelegate: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizer(_ one: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        other.delegate is TwoFingerDelegate && one.view === other.view
    }
}

/// A pinch: two fingers, or a trackpad's.
private struct TwoFingerPinch: UIGestureRecognizerRepresentable {
    let session: TouchZoomSession
    let model: PaneZoomModel
    let box: CGSize

    func makeCoordinator(converter: CoordinateSpaceConverter) -> TwoFingerDelegate { TwoFingerDelegate() }

    func makeUIGestureRecognizer(context: Context) -> UIPinchGestureRecognizer {
        let recognizer = UIPinchGestureRecognizer()
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPinchGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began:
            session.begin(.pinch, at: context.converter.localLocation, model: model, box: box)
            session.change(magnification: recognizer.scale, model: model, box: box)
        case .changed: session.change(magnification: recognizer.scale, model: model, box: box)
        case .ended, .cancelled, .failed: session.end(.pinch, model: model, box: box)
        default: break
        }
    }
}

private struct TwoFingerPan: UIGestureRecognizerRepresentable {
    let session: TouchZoomSession
    let model: PaneZoomModel
    let box: CGSize

    func makeCoordinator(converter: CoordinateSpaceConverter) -> TwoFingerDelegate { TwoFingerDelegate() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.minimumNumberOfTouches = 2
        recognizer.maximumNumberOfTouches = 2
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let move = recognizer.translation(in: recognizer.view)
        switch recognizer.state {
        case .began:
            session.begin(.pan, at: context.converter.localLocation, model: model, box: box)
            session.change(translation: CGSize(width: move.x, height: move.y), model: model, box: box)
        case .changed: session.change(translation: CGSize(width: move.x, height: move.y), model: model, box: box)
        case .ended, .cancelled, .failed: session.end(.pan, model: model, box: box)
        default: break
        }
    }
}
#endif
