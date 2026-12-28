//
//  PlatformModifiers.swift
//  Role: the few SwiftUI modifiers macOS has and iPadOS lacks, each with what stands for it there. The Mac side is the plain modifier.
//

import SwiftUI

extension View {
    /// A button that reads as a link: the Mac's link style, iPad's borderless tint.
    package func linkButtonStyle() -> some View {
        #if os(macOS)
        buttonStyle(.link)
        #else
        buttonStyle(.borderless)
        #endif
    }

    /// Escape: the Mac's exit command, a hardware keyboard's Escape key on iPad.
    package func onEscape(perform action: @escaping () -> Void) -> some View {
        #if os(macOS)
        onExitCommand(perform: action)
        #else
        onKeyPress(.escape) { action(); return .handled }
        #endif
    }
}

/// An arrow key, on both platforms (`MoveCommandDirection` is not on iPadOS).
package enum ArrowKey { case left, right, up, down }

extension View {
    /// The arrow keys while the view has the keyboard focus: the Mac's move command, and on the iPad the keys of its keyboard.
    package func onArrowKey(perform action: @escaping (ArrowKey) -> Void) -> some View {
        #if os(macOS)
        onMoveCommand { direction in
            switch direction {
            case .left: action(.left)
            case .right: action(.right)
            case .up: action(.up)
            case .down: action(.down)
            @unknown default: break
            }
        }
        #else
        onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
            switch press.key {
            case .leftArrow: action(.left)
            case .rightArrow: action(.right)
            case .upArrow: action(.up)
            default: action(.down)
            }
            return .handled
        }
        #endif
    }
}
