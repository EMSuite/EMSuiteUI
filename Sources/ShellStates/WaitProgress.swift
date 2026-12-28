//
//  WaitProgress.swift
//  Role: how far a wait has got and how long it still takes, from the counts the work reports. The time left follows the last seconds,
//        not the whole run: a drive that wakes up, or a file whose second half is compressed, corrects itself. What cannot be known is
//        absent, never invented.
//

import Foundation

/// The progress of one wait. The caller keeps the value, calls `advance` as often as the work reports (many times a second is fine) and
/// asks `reading` once a second.
public nonisolated struct WaitProgress: Equatable, Sendable {
    /// What is counted.
    public enum Measure: Equatable, Sendable {
        /// Bytes read or written: "1.2 of 4.8 GB".
        case bytes
        /// Things done, named in the plural: "312 of 900 patterns".
        case count(String)
        /// Only a share is known: "37 %".
        case share
    }

    public let measure: Measure
    /// The whole of it; 1 for a share. Nil while it is not known: the bar then has no end and no time is given.
    public private(set) var total: Double?
    public private(set) var done: Double = 0
    public let startedAt: Date

    private struct Sample: Equatable, Sendable {
        let time: Date
        let done: Double
    }

    /// Counts of the last `window` seconds, oldest first, at most one each `spacing`; the first one may be older than the window.
    private var samples: [Sample]
    /// When the last sample was begun: it takes in what is reported within `spacing` of it.
    private var sampledFrom: Date
    var sampleCount: Int { samples.count }
    /// When `done` last grew.
    private var lastGrowth: Date
    /// The usual time between two reports (or bursts of them), the last ones counting most; nil until there were two.
    private var usualGap: TimeInterval?

    private static let window: TimeInterval = 15
    private static let spacing: TimeInterval = 0.5
    /// Before this much time and this share are done an estimate is noise.
    private static let minimumElapsed: TimeInterval = 2
    private static let minimumShare = 0.02
    /// Nothing arrived for this long: the wait says so.
    private static let stallAfter: TimeInterval = 10
    /// A first gap longer than this is more likely a pause than the work's own pace.
    private static let longestFirstGap: TimeInterval = 60
    /// Work that reports seldom (one report for each iteration) is not standing still between two reports.
    private var stallLimit: TimeInterval { max(Self.stallAfter, 3 * (usualGap ?? 0)) }

    public init(_ measure: Measure = .share, total: Double? = nil, startedAt: Date = .now) {
        self.measure = measure
        self.total = Self.usable(total) ?? (measure == .share ? 1 : nil)
        self.startedAt = startedAt
        samples = [Sample(time: startedAt, done: 0)]
        lastGrowth = startedAt
        sampledFrom = startedAt
    }

    private static func usable(_ total: Double?) -> Double? {
        total.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }

    /// The work reports `done`, and its `total` once it knows it. A count that is no number, or one that goes back, is ignored. A bar goes
    /// back only when the total itself grows.
    public mutating func advance(to done: Double, total: Double? = nil, at time: Date = .now) {
        if let total = Self.usable(total) { self.total = total }
        guard done.isFinite, done > self.done else { return }
        let isFirst = self.done == 0, stoodStill = time.timeIntervalSince(lastGrowth) >= stallLimit
        self.done = done
        lastGrowth = max(lastGrowth, time)
        let gap = time.timeIntervalSince(sampledFrom), sample = Sample(time: time, done: done)
        // Reports close together are one: the last of them stands, so a burst after a silence is work of that silence.
        if !isFirst, gap < Self.spacing {
            if gap >= 0 { samples[samples.count - 1] = sample }
            return
        }
        if !isFirst { usualGap = usualGap.map { 0.7 * $0 + 0.3 * min(gap, stallLimit) } ?? min(gap, Self.longestFirstGap) }
        sampledFrom = time
        // The time before the first report (a drive that wakes up, a long header) and a pause are not the work's rate: it is measured anew.
        if isFirst || stoodStill { samples = [] }
        samples.append(sample)
        // The newest sample older than the window stays: it is where the window's rate starts.
        while samples.count > 2, time.timeIntervalSince(samples[1].time) >= Self.window { samples.removeFirst() }
    }

    /// The share that stands in a drawing which fills: 0 while the whole is known and nothing has come, nil while the whole is not known.
    var filled: Double? { total == nil ? nil : fraction ?? 0 }

    /// 0...1, or nil while the whole is not known or nothing was reported yet.
    public var fraction: Double? {
        guard let total, done > 0 else { return nil }
        return min(done / total, 1)
    }

    /// Seconds left at the rate of the last seconds, or nil while nobody can know.
    public func secondsLeft(at now: Date) -> TimeInterval? {
        guard let total, let fraction, fraction >= Self.minimumShare, fraction < 1,
              !isStalled(at: now), let first = samples.first else { return nil }
        // Up to now, not up to the last count: while nothing arrives the time left grows instead of standing still. The usual silence between
        // two reports does not count, or the time left would swing with each iteration.
        let silent = max(now.timeIntervalSince(lastGrowth), 0)
        let span = now.timeIntervalSince(first.time) - min(silent, usualGap ?? 0)
        guard span >= Self.minimumElapsed, done > first.done else { return nil }
        return (total - done) * span / (done - first.done)
    }

    /// The work counts, and nothing has arrived for a while.
    public func isStalled(at now: Date) -> Bool {
        done > 0 && fraction != 1 && now.timeIntervalSince(lastGrowth) >= stallLimit
    }

    /// The words and the bar at `now`.
    public func reading(at now: Date, locale: Locale = .autoupdatingCurrent) -> WaitReading {
        let stalled = isStalled(at: now)
        return WaitReading(fraction: fraction, amount: amount(locale: locale),
                           time: stalled ? "nothing new for \(StateWords.span(now.timeIntervalSince(lastGrowth)))"
                               : secondsLeft(at: now).flatMap(StateWords.timeLeft),
                           isStalled: stalled)
    }

    private func amount(locale: Locale) -> String? {
        guard done > 0 else { return nil }
        switch measure {
        case .bytes:
            guard let total else { return StateWords.size(Self.whole(done), locale: locale) }
            return StateWords.size(Self.whole(done), of: Self.whole(total), locale: locale)
        case .count(let things):
            let words = { (count: Double) in Self.whole(count).formatted(.number.locale(locale)) }
            guard let total else { return "\(words(done)) \(things)" }
            return "\(words(min(done, total))) of \(words(total)) \(things)"
        case .share:
            return fraction.map { "\(StateWords.percent($0))\(StateWords.gap)%" }
        }
    }

    /// A count as a whole number; one past Int64 is capped, never a trap.
    private static func whole(_ value: Double) -> Int64 { Int64(min(max(value, 0), 9e18)) }
}

/// What a wait shows at one moment.
public nonisolated struct WaitReading: Equatable, Sendable {
    /// 0...1, or nil: a bar without an end.
    public var fraction: Double?
    /// "1.2 of 4.8 GB".
    public var amount: String?
    /// "about 20 seconds left", or "nothing new for 40 seconds".
    public var time: String?
    public var isStalled: Bool

    /// Both on one line, for a line that has no bar.
    public var line: String? {
        let parts = [amount, time].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}
