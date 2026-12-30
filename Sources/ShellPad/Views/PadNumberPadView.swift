//
//  PadNumberPadView.swift
//  Role: shows the number pad while a number field of the frame is edited, in place of the keyboard. A field asks for it with its keyboard type:
//        `numberPad` for whole numbers, `decimalPad` with the separator, `numbersAndPunctuation` with a minus too. A field in a sheet keeps the
//        system's keyboard, and a hardware keyboard types into the field as always.
//

#if os(iOS)
import SwiftUI
import UIKit

struct PadNumberPadLayer: View {
    let layout: PadFrameLayout
    let safeTop: CGFloat
    let identifiers: PadIdentifiers
    /// Told what the pad needs of the tray while its field is edited, so a low tray grows (`PadFrameLayout.Input.numberPadBody`).
    @Binding var trayBody: CGFloat
    let scrolling: PadScrolling
    @State var pad = PadNumberPad()
    /// The field the pad is shown for: set together with `trayBody`, so the pad appears where the tray will be.
    @State private var field: PadNumberPad.Field?

    var body: some View {
        ZStack(alignment: .topLeading) {
            PadNumberFieldWatch(pad: pad)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            if let field, field.ground == .none || glass.rect(field.ground) != nil {
                PadNumberKeyboard(keys: field.keys, identifiers: identifiers, press: pad.press)
                    .placed(in: place(of: field))
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: field == nil)
        .onAppear {
            scrolling.ended = { [weak pad] in pad?.measure() }
            pad.glass = glass
        }
        .onChange(of: glass) { pad.glassChanged(to: $1) }
        .onChange(of: pad.field) { old, new in
            field = new
            if trayBody != pad.trayBody { trayBody = pad.trayBody }
            if old == nil, new != nil { AccessibilityNotification.Announcement("Number pad shown").post() }
        }
        // The window was turned or the tray moved: the field stands elsewhere once that has come to rest.
        .task(id: glass) {
            guard pad.field != nil, (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
            pad.measure()
        }
    }

    private var glass: PadNumberPad.Glass { PadNumberPad.Glass(panel: layout.settings, trayBody: layout.trayBody) }

    private func place(of field: PadNumberPad.Field) -> CGRect {
        let ground = glass.rect(field.ground)
        // A tray that grows takes its field along; the glass may still be on its way there.
        var rect = field.rect
        if let ground {
            // A field that was scrolled out of sight is no place to keep free.
            rect = rect.offsetBy(dx: 0, dy: ground.minY - (field.groundTop ?? ground.minY)).part(in: ground)
        }
        return PadNumberPadPlace.rect(field: rect, glass: ground, line: CGRect(x: layout.tray.minX, y: layout.tray.minY, width: layout.tray.width, height: layout.lineHeight),
                                      area: CGRect(x: 0, y: safeTop, width: layout.window.width, height: max(0, layout.window.height - safeTop)))
    }
}

/// The field that is edited now, and what the keys do to it.
@Observable
final class PadNumberPad {
    enum Ground { case panel, tray, none }

    /// The two places that hold the settings.
    struct Glass: Equatable {
        var panel: CGRect?
        /// The open tray under its line.
        var trayBody: CGRect?

        func rect(_ ground: Ground) -> CGRect? {
            switch ground {
            case .panel: panel
            case .tray: trayBody
            case .none: nil
            }
        }

        func ground(of field: CGRect) -> Ground {
            let middle = CGPoint(x: field.midX, y: field.midY)
            return panel?.contains(middle) == true ? .panel : trayBody?.contains(middle) == true ? .tray : .none
        }
    }

    struct Field: Equatable {
        /// In the frame's coordinates, when it was measured.
        var rect: CGRect
        let ground: Ground
        /// Where that ground began then.
        var groundTop: CGFloat?
        let keys: PadNumberKeys
    }

    private(set) var field: Field?
    /// What the pad needs of the tray under its line; zero without a field there. It never shrinks while the field is edited, so
    /// the tray does not go up and down.
    private(set) var trayBody: CGFloat = 0
    @ObservationIgnored fileprivate(set) var glass = Glass()
    @ObservationIgnored private weak var input: UITextField?
    @ObservationIgnored private weak var frame: UIView?

    /// Puts an empty view in the keyboard's place. Before the tap that begins the editing (`Watcher`), so no keyboard begins to rise; it stays
    /// with the field.
    func prepare(_ input: UITextField) {
        guard input.inputView == nil else { return }
        input.allowsNumberPadPopover = false
        input.inputView = UIView()
        input.inputAssistantItem.leadingBarButtonGroups = []
        input.inputAssistantItem.trailingBarButtonGroups = []
        if input.isFirstResponder { input.reloadInputViews() }
    }

    func begin(_ input: UITextField, keys: PadNumberKeys, in frame: UIView) {
        self.input = input
        self.frame = frame
        prepare(input)
        let rect = input.convert(input.bounds, to: frame), ground = glass.ground(of: rect)
        field = Field(rect: rect, ground: ground, groundTop: glass.rect(ground)?.minY, keys: keys)
        trayBody = 0
        makeRoom(isAskedAgain: false)
    }

    /// A tray that grew can move its list, and a person can scroll it: the pad needs a place off the field again then.
    private func makeRoom(isAskedAgain: Bool) {
        guard let field, field.ground == .tray, let body = glass.trayBody else { return }
        trayBody = max(trayBody, PadNumberPadPlace.leastBody(field: field.rect, in: body, isAskedAgain: isAskedAgain))
    }

    /// The tray was closed or the panel has made room for it: the field in it is out of reach, and its editing ends as with Done.
    func glassChanged(to new: Glass) {
        glass = new
        if let field, field.ground != .none, new.rect(field.ground) == nil {
            input?.resignFirstResponder()
            close()
        }
    }

    func end(_ input: UITextField) {
        if input === self.input { close() }
    }

    /// Where the field is now; a field that has gone takes the pad with it.
    func measure() {
        guard let old = field else { return }
        guard let input, let frame, input.isFirstResponder, input.window != nil else { return close() }
        // A field reached with the Tab key can come into sight only now.
        let rect = input.convert(input.bounds, to: frame), ground = old.ground == .none ? glass.ground(of: rect) : old.ground
        field = Field(rect: rect, ground: ground, groundTop: glass.rect(ground)?.minY, keys: old.keys)
        makeRoom(isAskedAgain: true)
    }

    private func close() {
        field = nil
        trayBody = 0
    }

    func press(_ key: PadNumberKey) {
        guard let input, input.isFirstResponder else { return close() }
        // The field keeps its number when the editing ends, as after a tap into another one.
        if key == .done { input.resignFirstResponder(); return }
        let start = input.beginningOfDocument, selected = input.selectedTextRange
        let from = selected.map { input.offset(from: start, to: $0.start) } ?? 0, to = selected.map { input.offset(from: start, to: $0.end) } ?? 0
        for edit in PadNumberEdit.edits(for: key, text: input.text ?? "", selection: from..<max(from, to),
                                        separator: Locale.autoupdatingCurrent.decimalSeparator ?? ".") {
            switch edit {
            case .insert(let text): input.insertText(text)
            case .delete: input.deleteBackward()
            case .select(let range):
                let start = input.beginningOfDocument
                guard let from = input.position(from: start, offset: range.lowerBound), let to = input.position(from: start, offset: range.upperBound) else { continue }
                input.selectedTextRange = input.textRange(from: from, to: to)
            }
        }
        // The key has said its own name; this is what the number has become.
        if UIAccessibility.isVoiceOverRunning { AccessibilityNotification.Announcement(input.text ?? "").post() }
    }
}

/// UIKit, because SwiftUI can't take the keyboard from a field: an invisible view that finds the frame's number fields and hears which is edited.
private struct PadNumberFieldWatch: UIViewRepresentable {
    let pad: PadNumberPad

    func makeUIView(context: Context) -> Watcher { Watcher(pad: pad) }
    func updateUIView(_ view: Watcher, context: Context) {}

    final class Watcher: UIView {
        private let pad: PadNumberPad
        /// A finger that goes down anywhere in the frame may be about to tap a field.
        private let touch = PadTouchDown.Recognizer()

        init(pad: PadNumberPad) {
            self.pad = pad
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            touch.cancelsTouchesInView = false
            touch.touched = { [weak self] in self?.prepareFields() }
            NotificationCenter.default.addObserver(self, selector: #selector(began), name: UITextField.textDidBeginEditingNotification, object: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(ended), name: UITextField.textDidEndEditingNotification, object: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            touch.view?.removeGestureRecognizer(touch)
            if window != nil { screen?.addGestureRecognizer(touch) }
        }

        /// The frame's own screen: a sheet or a popover would cover the pad and another window has its own, so their fields keep the keyboard.
        private var screen: UIView? {
            (sequence(first: self as UIResponder, next: \.next).first { $0 is UIViewController } as? UIViewController)?.viewIfLoaded
        }

        private func prepareFields() {
            var views = [screen].compactMap { $0 }
            while let view = views.popLast() {
                if let field = view as? UITextField {
                    if PadNumberKeys(field.keyboardType) != nil { pad.prepare(field) }
                } else {
                    views += view.subviews
                }
            }
        }

        @objc private func began(_ note: Notification) {
            guard let field = note.object as? UITextField, let keys = PadNumberKeys(field.keyboardType), let screen, field.isDescendant(of: screen) else { return }
            pad.begin(field, keys: keys, in: self)
        }

        @objc private func ended(_ note: Notification) {
            if let field = note.object as? UITextField { pad.end(field) }
        }
    }
}

private nonisolated extension PadNumberKeys {
    init?(_ type: UIKeyboardType) {
        switch type {
        case .numberPad: self.init(hasSeparator: false)
        case .decimalPad: self.init()
        case .numbersAndPunctuation: self.init(hasMinus: true)
        default: return nil
        }
    }
}

private struct PadNumberKeyboard: View {
    let keys: PadNumberKeys
    let identifiers: PadIdentifiers
    let press: (PadNumberKey) -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        ZStack(alignment: .topLeading) {
            ForEach(keys.places) { place in
                PadNumberKeyButton(key: place.key, identifier: identifiers.keyPrefix + place.key.name) { press(place.key) }
                    .placed(in: place.rect)
            }
        }
        .frame(width: PadNumberKeys.size.width, height: PadNumberKeys.size.height, alignment: .topLeading)
        // A finger between two keys does not reach the settings behind them.
        .contentShape(shape)
        .onTapGesture {}
        .padSurface(shape, isDense: true)
        .overlay { shape.strokeBorder(.primary.opacity(0.12), lineWidth: 1).allowsHitTesting(false) }
        .shadow(color: .black.opacity(0.22), radius: 14, y: 4)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Number pad")
        .accessibilityAction(.escape) { press(.done) }
        .accessibilityIdentifier(identifiers.numberPad)
    }
}

private struct PadNumberKeyButton: View {
    let key: PadNumberKey
    let identifier: String
    let press: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button(action: press) {
            face
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .foregroundStyle(key == .done ? Color.white : Color.primary)
                .background(key == .done ? PadLook.accentFill : Color.primary.opacity(0.09), in: shape)
                .contentShape(shape)
        }
        .buttonStyle(PadNumberKeyStyle())
        .buttonRepeatBehavior(key == .delete ? .enabled : .disabled)
        .padPointer()
        .accessibilityLabel(key.spoken)
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder private var face: some View {
        switch key {
        case .digit(let digit): Text(verbatim: String(digit)).font(.title2)
        case .separator: Text(verbatim: Locale.autoupdatingCurrent.decimalSeparator ?? ".").font(.title2.weight(.semibold))
        case .minus: Image(systemName: "minus").font(.title3)
        case .delete: Image(systemName: "delete.left").font(.title3)
        case .done: Text("Done").font(.body.weight(.semibold))
        }
    }
}

private struct PadNumberKeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(configuration.isPressed ? 0.45 : 1) }
}

private extension PadNumberKey {
    /// In the identifier: "pad.key.5", "pad.key.done".
    var name: String {
        switch self {
        case .digit(let digit): String(digit)
        case .separator: "separator"
        case .minus: "minus"
        case .delete: "delete"
        case .done: "done"
        }
    }

    var spoken: String {
        switch self {
        case .digit(let digit): String(digit)
        case .separator: "Decimal separator"
        case .minus: "Change sign"
        case .delete: "Delete"
        case .done: "Done"
        }
    }
}
#endif
