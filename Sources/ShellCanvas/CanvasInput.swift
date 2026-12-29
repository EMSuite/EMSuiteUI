//
//  CanvasInput.swift
//  Role: where the touches come from. On iPad a UIView that hands every finger and the Pencil to the model, because SwiftUI's gestures
//        tell neither which finger is which nor finger from Pencil. On the Mac a drag from the first point on, and the trackpad's pinch.
//

import ShellControls
import SwiftUI

#if os(macOS)
struct CanvasInput: View {
    let model: CanvasModel
    let fit: () -> Void
    @State private var contact: CanvasContact?
    @GestureState private var isDragging = false

    var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(drag)
            .simultaneousGesture(pinch)
            .simultaneousGesture(TapGesture(count: 2).onEnded { if model.selection == nil, model.tool != .spot { fit() } })
            .onContinuousHover { phase in
                switch phase {
                case .active(let point): model.handle(.hovered(CanvasHover(source: .pointer, location: point)))
                case .ended: model.handle(.hovered(nil))
                }
            }
            // A cancelled drag has no `onEnded`.
            .onChange(of: isDragging) { _, dragging in
                if !dragging, let contact { model.cancelled(contact); self.contact = nil }
            }
            // Nor has one whose view goes away.
            .onDisappear { if let contact { model.cancelled(contact) } }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isDragging) { _, dragging, _ in dragging = true }
            .onChanged { value in
                if contact == nil {
                    let new = CanvasContact(id: 0, source: .pointer, location: value.startLocation)
                    contact = new
                    model.began(new)
                }
                contact?.location = value.location
                if let contact { model.moved(contact) }
            }
            .onEnded { value in
                guard var contact else { return }
                contact.location = value.location
                self.contact = nil
                model.ended(contact)
            }
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let geometry = model.geometry
                model.zoom.update { $0.pinch(magnification: value.magnification, anchor: geometry.anchor(for: value.startLocation), in: geometry.box) }
            }
            .onEnded { value in
                let geometry = model.geometry
                model.zoom.update { $0.endPinch(magnification: value.magnification, anchor: geometry.anchor(for: value.startLocation), in: geometry.box) }
            }
    }
}
#else
import UIKit

struct CanvasInput: UIViewRepresentable {
    let model: CanvasModel
    let fit: () -> Void

    func makeUIView(context: Context) -> CanvasTouchView { CanvasTouchView(model: model) }

    func updateUIView(_ view: CanvasTouchView, context: Context) {
        view.fit = fit
    }

    static func dismantleUIView(_ view: CanvasTouchView, coordinator: Void) { view.letGo() }
}

/// The one place that reads the system's touches: it numbers them and hands them on as plain values.
final class CanvasTouchView: UIView, UIPencilInteractionDelegate {
    /// The canvas makes a new view for a new model (`PictureCanvas`).
    let model: CanvasModel
    var fit: () -> Void = {}
    private var ids: [ObjectIdentifier: Int] = [:]
    private var nextID = 0
    /// Which touch each estimate still to be corrected belongs to.
    private var estimates: [Int: Int] = [:]

    init(model: CanvasModel) {
        self.model = model
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
        isAccessibilityElement = false
        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hover)))
        // Only a trackpad's pinch: the fingers' own comes with the touches.
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinch))
        pinch.allowedTouchTypes = []
        addGestureRecognizer(pinch)
        addInteraction(UIPencilInteraction(delegate: self))
        // The system announces no change of it; it changes in Settings, so it is read again when the app comes back.
        NotificationCenter.default.addObserver(self, selector: #selector(readPencilSetting), name: UIApplication.didBecomeActiveNotification, object: nil)
        readPencilSetting()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// Settings > Apple Pencil > Only Draw with Apple Pencil.
    @objc private func readPencilSetting() { model.fingersDraw = !UIPencilInteraction.prefersPencilOnlyDrawing }

    // MARK: Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            nextID += 1
            ids[ObjectIdentifier(touch)] = nextID
            if let contact = contact(touch) { model.began(contact) }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let id = ids[ObjectIdentifier(touch)] else { continue }
            // The Pencil reports up to 240 points a second: a freehand outline takes them all.
            for step in event?.coalescedTouches(for: touch) ?? [touch] { model.moved(contact(step, id: id)) }
        }
    }

    /// The Pencil's radio values come a moment after the touch.
    override func touchesEstimatedPropertiesUpdated(_ touches: Set<UITouch>) {
        for touch in touches {
            guard let index = touch.estimationUpdateIndex?.intValue, let id = estimates.removeValue(forKey: index) else { continue }
            var contact = contact(touch, id: id)
            contact.estimate = index
            model.handle(.corrected(contact))
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let contact = contact(touch) else { continue }
            ids[ObjectIdentifier(touch)] = nil
            let used = model.ended(contact)
            if touch.tapCount == 2, !used, model.tool != .spot { fit() }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let contact = contact(touch) else { continue }
            ids[ObjectIdentifier(touch)] = nil
            model.cancelled(contact)
        }
    }

    /// The view goes: what is still on the glass is over for its model.
    func letGo() {
        for id in ids.values { model.cancelled(CanvasContact(id: id, source: .finger, location: .zero)) }
        ids = [:]
    }

    private func contact(_ touch: UITouch) -> CanvasContact? {
        ids[ObjectIdentifier(touch)].map { contact(touch, id: $0) }
    }

    private func contact(_ touch: UITouch, id: Int) -> CanvasContact {
        let source: CanvasContact.Source = switch touch.type {
        case .pencil: .pencil
        case .indirectPointer: .pointer
        default: .finger
        }
        var estimate: Int?
        if let index = touch.estimationUpdateIndex?.intValue, !touch.estimatedPropertiesExpectingUpdates.isEmpty {
            estimate = index
            estimates[index] = id
        }
        let full = touch.maximumPossibleForce
        return CanvasContact(id: id, source: source, location: touch.preciseLocation(in: self), time: touch.timestamp,
                             pressure: full > 0 ? min(touch.force / full, 1) : 0, altitude: source == .pencil ? touch.altitudeAngle : .pi / 2,
                             estimate: estimate)
    }

    // MARK: Double tap and squeeze

    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        pressed(.doubleTap, UIPencilInteraction.preferredTapAction, at: tap.hoverPose?.location)
    }

    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        if squeeze.phase == .ended { pressed(.squeeze, UIPencilInteraction.preferredSqueezeAction, at: squeeze.hoverPose?.location) }
    }

    func pressed(_ kind: CanvasPencilPress.Kind, _ action: UIPencilPreferredAction, at location: CGPoint?) {
        let wish: CanvasPencilPress.Wish = switch action {
        case .switchPrevious: .previousTool
        case .switchEraser: .eraser
        case .showColorPalette, .showInkAttributes, .showContextualPalette: .palette
        default: .nothing
        }
        model.handle(.pressed(CanvasPencilPress(kind, wish: wish, location: location)))
    }

    // MARK: Pointer and trackpad

    @objc private func hover(_ recognizer: UIHoverGestureRecognizer) {
        switch recognizer.state {
        case .began, .changed:
            // Only the Pencil has a height.
            let height = recognizer.zOffset
            model.handle(.hovered(CanvasHover(source: height > 0 ? .pencil : .pointer, location: recognizer.location(in: self), height: height)))
        default: model.handle(.hovered(nil))
        }
    }

    @objc private func pinch(_ recognizer: UIPinchGestureRecognizer) {
        guard recognizer.state == .began || recognizer.state == .changed else { return }
        let geometry = model.geometry
        let anchor = geometry.anchor(for: recognizer.location(in: self))
        model.zoom.update { $0.step(by: recognizer.scale, in: geometry.box, anchor: anchor) }
        recognizer.scale = 1
    }
}
#endif
