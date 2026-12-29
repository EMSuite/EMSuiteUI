//
//  ReadingNumber.swift
//  Role: a number as a person reads it on screen: a real minus sign, the reader's decimal mark, no grouping, and "8.75 × 10⁻⁵" where a
//        program writes "8.75e-05". A file keeps a decimal point whatever the reader's region is: whoever writes one of these into an
//        exported figure hands in `Locale(identifier: "en_US_POSIX")`. Copied text and tables keep their plain form.
//        SwiftUI-free and off the main actor, so a figure's renderer can use it too.
//

import Foundation

public nonisolated enum ReadingNumber {
    /// U+2212, as wide as a digit; a hyphen is not a minus sign.
    public static let minus = "\u{2212}"

    /// Magnitudes written out in full: from a thousandth up to below a million. Outside, a power of ten.
    static func isPlain(_ value: Double) -> Bool { value == 0 || (0.001..<1_000_000).contains(abs(value)) }

    /// `value` for reading: whole from 1000 up (a count prints exactly), else at most `digits` significant digits, no trailing zeros;
    /// "1.25 × 10⁶" and "5.68 × 10⁻⁵" outside `isPlain`. "—" for a value that is no number.
    public static func text(_ value: Double, digits: Int = 4, locale: Locale = .autoupdatingCurrent) -> String {
        guard value.isFinite else { return "—" }
        if value == 0 { return "0" }
        let digits = max(digits, 1)
        guard let (mantissa, exponent) = scientific(value, digits: digits) else { return "—" }
        if isPlain(value) {
            return plain(value, places: max(abs(value) >= 1000 ? 0 : digits - 1 - exponent, 0), locale: locale)
        }
        return (value < 0 ? minus : "") + localised(trimmed(mantissa), locale: locale) + " × " + powerOfTen(exponent)
    }

    /// The size of `value` at `digits` significant digits as "1.250" and 6. The C format rounds first and names the power after:
    /// 9.9996e-4 is 1.000 and -3, never "10 × 10⁻⁴".
    static func scientific(_ value: Double, digits: Int) -> (mantissa: String, exponent: Int)? {
        let parts = String(format: "%.*e", max(digits, 1) - 1, abs(value)).split(separator: "e")
        guard parts.count == 2, let exponent = Int(parts[1]) else { return nil }
        return (String(parts[0]), exponent)
    }

    /// `value` with at most `places` decimals, trailing zeros dropped, never "−0". `keepsZeros` writes all of them, for numbers that stand
    /// under each other on an axis ("1.0" over "0.5").
    public static func plain(_ value: Double, places: Int, keepsZeros: Bool = false, locale: Locale = .autoupdatingCurrent) -> String {
        guard value.isFinite else { return "—" }
        let digits = String(format: "%.*f", max(places, 0), abs(value))
        let text = keepsZeros ? digits : trimmed(digits)
        return (value < 0 && text.contains { $0 != "0" && $0 != "." } ? minus : "") + localised(text, locale: locale)
    }

    /// "10⁴", "10⁻⁵".
    public static func powerOfTen(_ exponent: Int) -> String {
        let raised: [Character: Character] = ["-": "⁻", "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹"]
        return "10" + String(String(exponent).compactMap { raised[$0] })
    }

    /// C digits without the zeros after their point ("0.8800" is "0.88", "5.000" is "5").
    private static func trimmed(_ digits: String) -> String {
        guard digits.contains(".") else { return digits }
        let kept = digits.reversed().drop { $0 == "0" }.drop { $0 == "." }
        return String(kept.reversed())
    }

    private static func localised(_ digits: String, locale: Locale) -> String {
        guard let mark = locale.decimalSeparator, mark != "." else { return digits }
        return digits.replacingOccurrences(of: ".", with: mark)
    }
}

/// The words of a colour bar: its two ends and the unit under them. A power of ten both ends share is said once, with the unit
/// ("−1.23", "1.23", "× 10⁻⁵ strain"), so a small strain range is two short numbers, not two long ones.
public nonisolated struct ColorbarWords: Equatable, Sendable {
    public var low: String
    public var high: String
    /// The shared power of ten and the unit; empty where there is neither.
    public var unit: String
    /// The power of ten both ends share ("× 10⁻⁵"); empty where each end is the number it is.
    public private(set) var power = ""
    /// `unit` begins with a power of ten that belongs to both ends. It then stands on a line of its own: between the ends,
    /// "1.2 × 10⁶ counts 3.4" reads as the low end's own power.
    public var sharesPower: Bool { !power.isEmpty }
    /// The range as it is said, without the unit: "−1.235 × 10⁻⁵ to 1.235 × 10⁻⁵", the digits on screen and each end with its power.
    public var spokenRange: String {
        [low, high].map { sharesPower && $0 != "0" ? "\($0) \(power)" : $0 }.joined(separator: " to ")
    }

    public init(low: Double, high: Double, unit: String, locale: Locale = .autoupdatingCurrent) {
        self.low = ReadingNumber.text(low, locale: locale)
        self.high = ReadingNumber.text(high, locale: locale)
        self.unit = unit
        let largest = max(abs(low), abs(high)), smallest = min(abs(low), abs(high))
        // Under the smallest normal number a power of ten is no longer there to divide by.
        guard low.isFinite, high.isFinite, largest >= .leastNormalMagnitude,
              let exponent = ReadingNumber.isPlain(largest) ? 0 : ReadingNumber.scientific(largest, digits: 4)?.exponent else { return }
        // A small end beside a large one (50 to 10⁸, a pattern on a log scale) would become a long fraction or nothing under the large
        // end's power, so each keeps the number it is.
        if exponent != 0, smallest < largest / 100, !Self.isDust(smallest, besides: largest) { return }
        let factor = pow(10, Double(exponent))
        let (from, to) = (low / factor, high / factor)
        // Four digits of the range, so both ends are as fine as a step on the bar the eye can tell.
        let span = from == to ? abs(to) : abs(to - from)
        let places = 3 - Int(floor(log10(span)))
        self.low = Self.end(from, span: span, places: places, locale: locale)
        self.high = Self.end(to, span: span, places: places, locale: locale)
        guard exponent != 0 else { return }
        power = "× " + ReadingNumber.powerOfTen(exponent)
        self.unit = power + (unit.isEmpty ? "" : " " + unit)
    }

    /// What the arithmetic leaves of a zero, not a value.
    private static func isDust(_ value: Double, besides span: Double) -> Bool { abs(value) < span * 1e-12 }

    /// One end with the decimals of the range, or as the number it is where they would change it by over 5 % ("0.88" beside "11600" is not "1").
    private static func end(_ value: Double, span: Double, places: Int, locale: Locale) -> String {
        if isDust(value, besides: span) { return "0" }
        let places = min(max(places, 0), 12)
        let step = pow(10, Double(-places))
        let shown = (value / step).rounded() * step
        return abs(shown - value) > 0.05 * abs(value) ? ReadingNumber.text(value, digits: 2, locale: locale)
            : ReadingNumber.plain(value, places: places, locale: locale)
    }
}
