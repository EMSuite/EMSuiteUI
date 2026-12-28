//
//  ReadingNumber.swift
//  Role: a number as a person writes it, for the screen and for figures: a real minus sign, the reader's decimal mark, no grouping, and
//        "8.75 × 10⁻⁵" where a program writes "8.75e-05". Copied text, tables and everything a program reads keep their plain form.
//        SwiftUI-free and off the main actor, so an app's figure renderer can write the same number the screen shows.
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
        // The C format rounds first and names the exponent after: 9.9996e-4 becomes 1.000e-03, not "10 × 10⁻⁴".
        let parts = String(format: "%.*e", digits - 1, abs(value)).split(separator: "e")
        guard parts.count == 2, let exponent = Int(parts[1]) else { return "—" }
        if isPlain(value) {
            return plain(value, places: max(abs(value) >= 1000 ? 0 : digits - 1 - exponent, 0), locale: locale)
        }
        let mantissa = localised(trimmed(String(parts[0])), locale: locale)
        return (value < 0 ? minus : "") + mantissa + " × " + powerOfTen(exponent)
    }

    /// `value` with at most `places` decimals, trailing zeros dropped, never "−0".
    public static func plain(_ value: Double, places: Int, locale: Locale = .autoupdatingCurrent) -> String {
        guard value.isFinite else { return "—" }
        let text = trimmed(String(format: "%.*f", max(places, 0), abs(value)))
        return (value < 0 && text != "0" ? minus : "") + localised(text, locale: locale)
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

    public init(low: Double, high: Double, unit: String, locale: Locale = .autoupdatingCurrent) {
        let largest = max(abs(low), abs(high))
        guard low.isFinite, high.isFinite, largest > 0 else {
            self.low = ReadingNumber.text(low, locale: locale)
            self.high = ReadingNumber.text(high, locale: locale)
            self.unit = unit
            return
        }
        let exponent = ReadingNumber.isPlain(largest) ? 0 : Int(floor(log10(largest)))
        let factor = pow(10, Double(exponent))
        let (from, to) = (low / factor, high / factor)
        // Four digits of the range, so both ends are as fine as a step on the bar the eye can tell.
        let span = from == to ? abs(to) : abs(to - from)
        let places = 3 - Int(floor(log10(span)))
        self.low = Self.end(from, span: span, places: places, locale: locale)
        self.high = Self.end(to, span: span, places: places, locale: locale)
        self.unit = [exponent == 0 ? nil : "× " + ReadingNumber.powerOfTen(exponent), unit.isEmpty ? nil : unit].compactMap { $0 }.joined(separator: " ")
    }

    /// One end with the decimals of the range, or more where they would change it by over 5 % ("0.88" beside "11600" is not "1").
    /// What is a millionth of the range is zero: the arithmetic's dust, not a value.
    private static func end(_ value: Double, span: Double, places: Int, locale: Locale) -> String {
        guard abs(value) >= span * 1e-6 else { return "0" }
        let step = pow(10, Double(-max(places, 0)))
        let shown = (value / step).rounded() * step
        let own = abs(shown - value) > 0.05 * abs(value) ? max(places, 1 - Int(floor(log10(abs(value))))) : places
        return ReadingNumber.plain(value, places: min(max(own, 0), 12), locale: locale)
    }
}
