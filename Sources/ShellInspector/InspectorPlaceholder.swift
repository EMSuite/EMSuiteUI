//
//  InspectorPlaceholder.swift
//  Role: an inspector tab that has nothing to set or to list yet: what the place is for, in one quiet sentence. It is true before a file and
//        while one opens, so nothing flickers; the pane beside it says what to open, or what is opening.
//

import SwiftUI

public struct InspectorPlaceholder: View {
    private let text: String

    /// - Parameter text: what will stand here: "The map, its phases and its colours appear here."
    public init(_ text: String) { self.text = text }

    public var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 32)
            .accessibilityIdentifier("inspector.placeholder")
    }
}
