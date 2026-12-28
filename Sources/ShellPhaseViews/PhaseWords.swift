//
//  PhaseWords.swift
//  Role: the device's name in the phase views' sentences.
//

enum PhaseWords {
    /// What the person is holding: "Mac" or "iPad".
    #if os(macOS)
    nonisolated static let device = "Mac"
    #else
    nonisolated static let device = "iPad"
    #endif
}
