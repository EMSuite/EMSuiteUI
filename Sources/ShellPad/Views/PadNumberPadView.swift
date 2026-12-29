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
    @State var pad = PadNumberPad()

    var body: some View {
        ZStack(alignment: .topLeading) {
            PadNumberFieldWatch(pad: pad)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            if let field = pad.field {
                PadNumberKeyboard(keys: field.keys, identifiers: identifiers, press: pad.press)
                    .placed(in: place(of: field.rect))
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: pad.field == nil)
        // The window was turned or the tray moved: the field stands elsewhere once that has come to rest.
        .task(id: [layout.tray, layout.settings ?? .zero]) {
            guard pad.field != nil, (try? await Task.sleep(for: .milliseconds(400))) != nil else { return }
            pad.measure()
        }
    }

    private func place(of field: CGRect) -> CGRect {
        let middle = CGPoint(x: field.midX, y: field.midY)
        return PadNumberPadPlace.rect(field: field, glass: [layout.settings, layout.tray].compactMap { $0 }.first { $0.contains(middle) },
                                      area: CGRect(x: 0, y: safeTop, width: layout.window.width, height: max(0, layout.window.height - safeTop)))
    }
}

/// The field that is edited now, and what the keys do to it.
@Observable
final class PadNumberPad {
    struct Field: Equatable {
        /// In the frame's coordinates.
        var rect: CGRect
        let keys: PadNumberKeys
    }

    private(set) var field: Field?
    @ObservationIgnored private weak var input: UITextField?
    @ObservationIgnored private weak var frame: UIView?

    func begin(_ input: UITextField, keys: PadNumberKeys, in frame: UIView) {
        self.input = input
        self.frame = frame
        // An empty view in the keyboard's place. It stays with the field, so the next time no keyboard begins to rise.
        if input.inputView == nil {
            input.allowsNumberPadPopover = false
            input.inputView = UIView()
            input.inputAssistantItem.leadingBarButtonGroups = []
            input.inputAssistantItem.trailingBarButtonGroups = []
            input.reloadInputViews()
        }
        field = Field(rect: input.convert(input.bounds, to: frame), keys: keys)
    }

    func end(_ input: UITextField) {
        if input === self.input { field = nil }
    }

    /// Where the field is now; a field that has gone takes the pad with it.
    func measure() {
        guard let input, let frame, input.isFirstResponder, input.window != nil else { return field = nil }
        field?.rect = input.convert(input.bounds, to: frame)
    }

    func press(_ key: PadNumberKey) {
        guard let input, input.isFirstResponder else { return field = nil }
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
    }
}

/// UIKit, because SwiftUI can't take the keyboard from a field: an invisible view that hears which text field of the frame is edited.
private struct PadNumberFieldWatch: UIViewRepresentable {
    let pad: PadNumberPad

    func makeUIView(context: Context) -> Watcher { Watcher(pad: pad) }
    func updateUIView(_ view: Watcher, context: Context) {}

    final class Watcher: UIView {
        private let pad: PadNumberPad

        init(pad: PadNumberPad) {
            self.pad = pad
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            NotificationCenter.default.addObserver(self, selector: #selector(began), name: UITextField.textDidBeginEditingNotification, object: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(ended), name: UITextField.textDidEndEditingNotification, object: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        @objc private func began(_ note: Notification) {
            guard let field = note.object as? UITextField, let keys = PadNumberKeys(field.keyboardType), holds(field) else { return }
            pad.begin(field, keys: keys, in: self)
        }

        @objc private func ended(_ note: Notification) {
            if let field = note.object as? UITextField { pad.end(field) }
        }

        /// Whether the field stands in the frame's own screen: a sheet or a popover would cover the pad, and another window has its own.
        private func holds(_ field: UITextField) -> Bool {
            let controller = sequence(first: self as UIResponder, next: \.next).first { $0 is UIViewController } as? UIViewController
            return controller?.viewIfLoaded.map(field.isDescendant) ?? false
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
