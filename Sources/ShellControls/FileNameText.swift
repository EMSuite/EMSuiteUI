//
//  FileNameText.swift
//  Role: a text that holds a file's name, breaking at the name's own places (`FileNameWords`).
//

import SwiftUI

/// Text that may hold a file's name: it breaks at the name's own places, and VoiceOver reads it without them.
public struct FileNameText: View {
    private let text: String

    public init(_ text: String) {
        self.text = text
    }

    public var body: some View {
        Text(FileNameWords.breakable(text)).accessibilityLabel(text)
    }
}
