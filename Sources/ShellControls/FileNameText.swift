//
//  FileNameText.swift
//  Role: a text that holds a file's name, breaking at the name's own places (`FileNameWords`).
//

import SwiftUI

/// Text that may hold a file's name: it breaks at the name's own places, and VoiceOver reads it without them.
public struct FileNameText: View {
    private let text: String
    private let longestPart: Int

    /// `longestPart`: how many characters without a sign to break at fit in one line. Give fewer than 32 in a narrow place.
    public init(_ text: String, longestPart: Int = 32) {
        self.text = text
        self.longestPart = longestPart
    }

    public var body: some View {
        Text(FileNameWords.breakable(text, longestPart: longestPart)).accessibilityLabel(text)
    }
}
