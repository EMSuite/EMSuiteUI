//
//  PlatformViews.swift
//  Role: the calls of this module that macOS has and iPadOS lacks, each with what stands for it on iPad. The Mac side is the plain call.
//

import ShellControls
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

extension View {
    /// The delete key while the view has the keyboard focus: the Mac's delete command, and on iPad either delete key of its keyboard.
    func onDeleteKey(perform action: @escaping () -> Void) -> some View {
        #if os(macOS)
        onDeleteCommand(perform: action)
        #else
        onKeyPress(keys: [.delete, .deleteForward]) { _ in action(); return .handled }
        #endif
    }

    /// An on/off in a list: the Mac's checkbox. iPadOS has none; its switch says the same.
    func listToggleStyle() -> some View {
        #if os(macOS)
        toggleStyle(.checkbox)
        #else
        toggleStyle(.switch)
        #endif
    }

    /// A table of a few rows without the Mac's stripes, which run on under the last row. iPad draws none.
    func plainTableRows() -> some View {
        #if os(macOS)
        alternatingRowBackgrounds(.disabled)
        #else
        self
        #endif
    }
}

extension View {
    /// Digits and the decimal separator on the keyboard on screen, and the whole number selected when editing begins; a Mac has none of it.
    func numberKeyboard() -> some View {
        #if os(macOS)
        self
        #else
        keyboardType(.decimalPad).textFieldStyle(.roundedBorder).selectsNumberWhenEditingBegins()
        #endif
    }
}

extension View {
    /// Sets a switch without words of its own on the line of the row's words. iPad's switch has no text baseline, so it would stand on that
    /// line and hang into the next row; a Mac's needs nothing.
    func switchOnTheLine() -> some View {
        #if os(macOS)
        self
        #else
        modifier(SwitchOnTheLine())
        #endif
    }
}

#if !os(macOS)
/// As `InspectorSwitchRow` does it, for a row whose switch alone can be disabled while its help stays open.
private struct SwitchOnTheLine: ViewModifier {
    /// Half the height of a capital letter of the row's words.
    @ScaledMetric(relativeTo: .body) private var halfCapital: CGFloat = 6

    func body(content: Content) -> some View {
        content.alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + halfCapital }
    }
}
#endif

/// The frame of a sheet that types factors: the Mac's fixed width; on iPad the sheet's own, scrolling where the keyboard leaves less
/// than the rows need.
struct FactorSheetFrame: ViewModifier {
    let width: CGFloat

    func body(content: Content) -> some View {
        #if os(macOS)
        content.frame(width: width)
        #else
        ScrollView { content.frame(maxWidth: 560).frame(maxWidth: .infinity) }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .controlSize(.large)
        #endif
    }
}

extension Color {
    /// The ring around what has the keyboard focus, where the view draws it itself.
    static var keyboardFocus: Color {
        #if os(macOS)
        Color(nsColor: .keyboardFocusIndicatorColor)
        #else
        .accentColor
        #endif
    }
}

extension Text {
    /// An empty field's words in a sheet, readable in roomy rows. A real colour, as in `OptionalNumericField`: the hierarchical `.secondary`
    /// is a share of the prompt's own faint one.
    static func sheetPrompt(_ words: String, isRoomy: Bool) -> Text { isRoomy ? Text(words).foregroundStyle(Color.secondary) : Text(words) }
}
