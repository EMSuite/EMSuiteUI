//
//  EmptyScreen.swift
//  Role: a pane with nothing in it yet: a drawing of what belongs there, what is missing in one sentence, and the one next step.
//

import SwiftUI

/// A button of an empty pane.
public struct StateAction {
    public let title: String
    /// Blue. Leave it off where the window already has its blue step (the iPad frame's bottom line, a room's Run button).
    public let isNextStep: Bool
    public let perform: () -> Void

    public init(_ title: String, isNextStep: Bool = true, perform: @escaping () -> Void) {
        self.title = title
        self.isNextStep = isNextStep
        self.perform = perform
    }
}

public struct EmptyScreen: View {
    private let title: String
    private let text: String
    private let drawing: StateDrawing
    private let action: StateAction?
    private let secondAction: StateAction?

    /// - Parameters:
    ///   - title: what is not here, "No spectrum here yet".
    ///   - text: one sentence that says how it gets here.
    ///   - drawing: what will stand here.
    ///   - action: the next step. Nil where the step is elsewhere in the window; the sentence then names it.
    ///   - secondAction: at most one more, always plain ("Try an Example").
    public init(_ title: String, text: String, drawing: StateDrawing, action: StateAction? = nil, secondAction: StateAction? = nil) {
        self.title = title
        self.text = text
        self.drawing = drawing
        self.action = action
        self.secondAction = secondAction
    }

    public var body: some View {
        StateColumn { width in
            StateDrawingView(drawing).frame(width: width)
        } words: {
            VStack(spacing: 20) {
                StateHeading(title: title, text: text)
                if action != nil || secondAction != nil {
                    StateButtons {
                        if let action {
                            StateButton(title: action.title, isNextStep: action.isNextStep, perform: action.perform)
                                .accessibilityIdentifier("state.empty.action")
                        }
                        if let secondAction {
                            StateButton(title: secondAction.title, perform: secondAction.perform)
                                .accessibilityIdentifier("state.empty.secondAction")
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("state.empty")
    }
}
