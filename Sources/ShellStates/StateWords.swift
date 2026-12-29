//
//  StateWords.swift
//  Role: the words of a wait: how much is done, how long it still takes, the size of a file. Foundation only, so the words are tested
//        without a screen, and both apps say the same thing for the same wait.
//

import Foundation

public nonisolated enum StateWords {
    /// "this Mac" or "this iPad", for a sentence about memory or a file's place.
    public static var device: String {
        #if os(macOS)
        "this Mac"
        #else
        "this iPad"
        #endif
    }

    // MARK: Sizes

    /// Finder's decimal units.
    private static let units: [(name: String, bytes: Double, places: Int)] = [("TB", 1e12, 2), ("GB", 1e9, 1), ("MB", 1e6, 0), ("kB", 1e3, 0)]

    /// The unit a size is told in: the largest one it still fills after rounding, so 999,960 kB is "1.0 GB" and never "1000 MB".
    private static func unit(for bytes: Double) -> (name: String, bytes: Double, places: Int)? {
        units.first { ((bytes / $0.bytes) * pow(10, Double($0.places))).rounded() >= pow(10, Double($0.places)) }
    }

    /// Between a number and its unit: a line never breaks there.
    static let gap = "\u{00A0}"

    /// "4.8 GB", "375 MB", "12 kB", "340 bytes", with the reader's decimal mark.
    public static func size(_ bytes: Int64, locale: Locale = .autoupdatingCurrent) -> String {
        let value = Double(max(bytes, 0))
        guard let unit = unit(for: value) else { return "\(max(bytes, 0))\(gap)\(bytes == 1 ? "byte" : "bytes")" }
        return number(value / unit.bytes, places: unit.places, locale: locale) + gap + unit.name
    }

    /// "1.2 of 4.8 GB": both in the total's unit, so the first number grows towards the second.
    public static func size(_ done: Int64, of total: Int64, locale: Locale = .autoupdatingCurrent) -> String {
        guard let unit = unit(for: Double(max(total, 0))) else { return "\(max(done, 0)) of \(size(total, locale: locale))" }
        let part = min(max(Double(done), 0), Double(total))
        return number(part / unit.bytes, places: unit.places, locale: locale) + " of " + size(total, locale: locale)
    }

    /// Memory as it is sold, in units of 1024: 16 GB in the computer reads "16.0 GB". A need is rounded up and what is free is rounded
    /// down, so a refusal never reads "needs 1.2 GB, has 1.2 GB".
    public static func memory(_ bytes: Int64, rounding: FloatingPointRoundingRule, locale: Locale = .autoupdatingCurrent) -> String {
        let megabyte = 1_048_576.0, value = Double(max(bytes, 0))
        let megabytes = (value / megabyte).rounded(rounding)
        guard megabytes >= 1024 else { return number(megabytes, places: 0, locale: locale) + gap + "MB" }
        let gigabytes = (value / megabyte / 1024 * 10).rounded(rounding) / 10
        if gigabytes < 1024 { return number(gigabytes, places: 1, locale: locale) + gap + "GB" }
        return number((value / megabyte / 1024 / 1024 * 10).rounded(rounding) / 10, places: 1, locale: locale) + gap + "TB"
    }

    private static func number(_ value: Double, places: Int, locale: Locale) -> String {
        let text = String(format: "%.*f", places, value)
        guard let mark = locale.decimalSeparator, mark != "." else { return text }
        return text.replacingOccurrences(of: ".", with: mark)
    }

    // MARK: Times

    /// "about 20 seconds left". Coarse on purpose: a wait is planned around, not timed, and a number that changes with every second
    /// draws the eye. Nil for a time nobody can know.
    public static func timeLeft(_ seconds: TimeInterval) -> String? {
        guard seconds.isFinite, seconds >= 0 else { return nil }
        let minutes = seconds / 60
        switch seconds {
        case ..<8: return "a few seconds left"
        case ..<55: return "about \(max(Int((seconds / 10).rounded()), 1) * 10) seconds left"
        case ..<90: return "about a minute left"
        case ..<570: return "about \(Int(minutes.rounded())) minutes left"
        case ..<3300: return "about \(Int((minutes / 5).rounded()) * 5) minutes left"
        case ..<5400: return "about an hour left"
        case ..<84_600: return "about \(Int((minutes / 60).rounded())) hours left"
        default: return "more than a day left"
        }
    }

    /// "40 seconds", "3 minutes": how long nothing has arrived.
    static func span(_ seconds: TimeInterval) -> String {
        let whole = Int(max(seconds, 0))
        if whole < 60 { return "\(whole / 10 * 10) seconds" }
        return whole < 120 ? "a minute" : "\(whole / 60) minutes"
    }

    /// Whole percent, rounded down so 100 means done. The small step up is for shares such as 0.57, which times 100 is 56.99999999999999.
    static func percent(_ fraction: Double) -> Int { Int(min(max(fraction, 0), 1) * 100 + 1e-9) }

    /// "37 percent", for VoiceOver.
    static func spokenPercent(_ fraction: Double) -> String { "\(percent(fraction)) percent" }
}
