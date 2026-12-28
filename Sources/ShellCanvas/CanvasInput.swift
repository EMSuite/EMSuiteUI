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
                case .active(let point): model.hovered(at: point)
                case .ended: model.hovered(at: nil)
                }
            }
            // A cancelled drag has no `onEnded`.
            .onChange(of: isDragging) { _, dragging in
                if !dragging, let contact { model.cancelled(contact); self.contact = nil }
            }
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
                model.zoom.update { $0.pinch(magnification: value.magnification, anchor: ZoomPan.anchor(for: value.startLocation, in: geometry.pane), in: geometry.box) }
            }
            .onEnded { value in
                let geometry = model.geometry
                model.zoom.update { $0.endPinch(magnification: value.magnification, anchor: ZoomPan.anchor(for: value.startLocation, in: geometry.pane), in: geometry.box) }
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
        view.model = model
        view.fit = fit
    }
}

final class CanvasTouchView: UIView {
    var model: CanvasModel
    var fit: () -> Void = {}
    private var ids: [ObjectIdentifier: Int] = [:]
    private var nextID = 0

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
        NotificationCenter.default.addObserver(self, selector: #selector(readPencilSetting),
                                               name: UIPencilInteraction.prefersPencilOnlyDrawingDidChangeNotification, object: nil)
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
            // The Pencil reports up to 240 points a second: a freehand outline takes them all.
            let steps = touch.type == .pencil ? event?.coalescedTouches(for: touch) ?? [touch] : [touch]
            for step in steps {
                if var contact = contact(touch) {
                    contact.location = step.preciseLocation(in: self)
                    model.moved(contact)
                }
            }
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

    private func contact(_ touch: UITouch) -> CanvasContact? {
        guard let id = ids[ObjectIdentifier(touch)] else { return nil }
        let source: CanvasContact.Source = switch touch.type {
        case .pencil: .pencil
        case .indirectPointer: .pointer
        default: .finger
        }
        return CanvasContact(id: id, source: source, location: touch.preciseLocation(in: self))
    }

    // MARK: Pointer and trackpad

    @objc private func hover(_ recognizer: UIHoverGestureRecognizer) {
        switch recognizer.state {
        case .began, .changed: model.hovered(at: recognizer.location(in: self))
        default: model.hovered(at: nil)
        }
    }

    @objc private func pinch(_ recognizer: UIPinchGestureRecognizer) {
        guard recognizer.state == .began || recognizer.state == .changed else { return }
        let geometry = model.geometry
        let anchor = ZoomPan.anchor(for: recognizer.location(in: self), in: geometry.pane)
        model.zoom.update { $0.step(by: recognizer.scale, in: geometry.box, anchor: anchor) }
        recognizer.scale = 1
    }
}
#endif
