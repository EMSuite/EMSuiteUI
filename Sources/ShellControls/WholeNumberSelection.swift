//
//  WholeNumberSelection.swift
//  Role: on iPad a tap into a number field selects the whole number, so that the next digits replace it. UIKit puts the cursor behind the old
//        number, and a new one is typed onto it ("254,7250,5"). On the Mac Tab selects the number and a click sets the cursor, as in every
//        field there.
//

import SwiftUI
#if os(iOS)
import UIKit
#endif

extension View {
    /// The keyboard type of a number field on iPad. The iPad frame shows its small number pad for these types (`ShellPad`); elsewhere the system
    /// shows its keyboard with the digits. A field that takes a minus asks for the type that has one.
    @ViewBuilder
    func numberKeys(allowsNegative: Bool, isWhole: Bool) -> some View {
        #if os(iOS)
        keyboardType(allowsNegative ? .numbersAndPunctuation : isWhole ? .numberPad : .decimalPad)
        #else
        self
        #endif
    }

    /// Selects the text of the number field when editing begins in it: by a tap, the Tab key or a focus set by the app. A second tap sets the
    /// cursor. Does nothing on the Mac.
    ///
    /// UIKit, because SwiftUI's `TextField(text:selection:)` is set before the tap that begins the editing places its cursor.
    /// - Parameter isFocused: The focus of this field: every field of a form hears that one of them has begun.
    @ViewBuilder
    func selectsNumberWhenEditingBegins(_ isFocused: FocusState<Bool>.Binding) -> some View {
        #if os(iOS)
        onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
            guard let field = note.object as? UITextField else { return }
            // One turn later: the focus is known then, and the tap has placed its cursor.
            Task { if isFocused.wrappedValue, field.isEditing { field.selectWholeText() } }
        }
        #else
        self
        #endif
    }

    /// The same for a field that does not follow its own focus, such as an app's own `TextField` for a length. `NumberEntryField` has it already.
    public func selectsNumberWhenEditingBegins() -> some View { modifier(NumberSelection()) }
}

private struct NumberSelection: ViewModifier {
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        #if os(iOS)
        content.focused($isFocused).selectsNumberWhenEditingBegins($isFocused)
        #else
        content
        #endif
    }
}

#if os(iOS)
extension UITextField {
    /// `selectAll(_:)` would open the menu with Cut and Copy over the number as well.
    func selectWholeText() { selectedTextRange = textRange(from: beginningOfDocument, to: endOfDocument) }
}
#endif
