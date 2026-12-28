//
//  StateLine.swift
//  Role: a state as one line, for the frame of the iPad (its bottom line: a dot, a headline, a detail, one button) and for a status line.
//        The words are the screens' own, so a wait reads the same in the picture area and in the line under it.
//

import Foundation

public nonisolated struct StateLine: Equatable, Sendable {
    /// The dot before the words. The words say the same: the colour is never alone.
    public enum Mark: Equatable, Sendable {
        case nothingYet
        case working
        case attention
    }

    public var mark: Mark
    public var headline: String
    public var detail: String?

    public init(mark: Mark, headline: String, detail: String? = nil) {
        self.mark = mark
        self.headline = headline
        self.detail = detail
    }

    /// A wait: "Opening Si/SiGe layers", "1.2 of 4.8 GB, about 20 seconds left"; the stage until there is an amount.
    public init(waiting title: String, stage: String? = nil, reading: WaitReading?) {
        self.init(mark: reading?.isStalled == true ? .attention : .working, headline: title, detail: reading?.line ?? stage)
    }

    public init(_ problem: Problem) {
        self.init(mark: .attention, headline: problem.title, detail: problem.reason.isEmpty ? nil : problem.reason)
    }

    public init(_ oversize: Oversize, locale: Locale = .autoupdatingCurrent) {
        self.init(mark: .attention, headline: oversize.title, detail: oversize.reason(locale: locale))
    }
}
