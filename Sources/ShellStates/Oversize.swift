//
//  Oversize.swift
//  Role: a file larger than the memory: what it needs, what there is, and the ways to open it all the same with the size each one leaves.
//        Who measures the memory and knows the ways is the caller (the memory budget, the reader's options); here they become words and an
//        order.
//

import Foundation

public nonisolated struct Oversize: Equatable, Sendable {
    /// One way to open the file smaller, or without holding it.
    public struct Way: Equatable, Sendable, Identifiable {
        public let id: String
        /// "Every second detector pixel".
        public let title: String
        /// What it costs, in a few words: "Half the resolution in the patterns".
        public let note: String?
        /// The memory it takes; nil for a way that holds nothing ("Read from the drive").
        public let bytes: Int64?

        public init(id: String, title: String, note: String? = nil, bytes: Int64?) {
            self.id = id
            self.title = title
            self.note = note
            self.bytes = bytes
        }

        /// "4.6 GB", or nil for a way that holds nothing. Rounded down as the free memory is: a way that fits never reads larger than it.
        public func size(locale: Locale = .autoupdatingCurrent) -> String? {
            bytes.map { StateWords.memory($0, rounding: .down, locale: locale) }
        }
    }

    public let name: String
    public let needed: Int64
    /// What the app can take now.
    public let available: Int64
    /// The ways that fit, in the caller's order: the first is the one to recommend.
    public let ways: [Way]

    /// - Parameter ways: every way the reader knows, best first. One that does not fit is left out: a choice that fails is no choice.
    public init(name: String, needed: Int64, available: Int64, ways: [Way]) {
        self.name = name
        self.needed = needed
        self.available = max(available, 0)
        self.ways = ways.filter { ($0.bytes ?? 0) <= max(available, 0) }
    }

    public var title: String { "\(name) is too large to open whole" }

    /// "It needs 18.4 GB of memory, and this iPad has about 5.2 GB free for it."
    public func reason(locale: Locale = .autoupdatingCurrent) -> String {
        let sizes = "It needs \(StateWords.memory(needed, rounding: .up, locale: locale)) of memory, and \(StateWords.device) has about "
            + "\(StateWords.memory(available, rounding: .down, locale: locale)) free for it."
        return ways.isEmpty ? sizes + " No smaller version of it fits either. Closing other files may help." : sizes
    }
}
