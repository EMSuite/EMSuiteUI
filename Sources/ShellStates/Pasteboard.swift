//
//  Pasteboard.swift
//  Role: plain text on the pasteboard. AppKit and UIKit: SwiftUI has no call that copies from a button's action.
//

#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum Pasteboard {
    static func copy(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}
