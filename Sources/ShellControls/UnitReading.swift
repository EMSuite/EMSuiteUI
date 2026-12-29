//
//  UnitReading.swift
//  Role: a number with its unit as a person reads it: the digits are `ReadingNumber`'s, the unit is `UnitWords`', and a length stands
//        in the unit that suits its size: "2.57 nm" where the file says 0.00257 µm. Display only: files and the
//        agent door keep the stored pair. An exported figure passes `en_US_POSIX`: every file has a decimal point.
//

import Foundation
import ImagoCore

public nonisolated struct UnitReading: Equatable, Sendable {
    /// "2.57", in the reader's decimal mark.
    public let number: String
    /// "nm"; empty for a number without a unit.
    public let unit: String
    /// "2.57 nm" as VoiceOver says it: "2.57 nanometres".
    public let spoken: String

    /// "2.57 nm", "12.5°", "0.88".
    public var text: String { unit.isEmpty ? number : number + (unit == "°" ? "" : " ") + unit }

    private init(number: String, words: UnitWords) {
        self.number = number
        unit = words.label
        let said = number == "1" && words.spoken != words.label ? Self.singular(words.spoken) : words.spoken
        spoken = number == "—" ? "no value" : words.label.isEmpty ? number : number + " " + said
    }

    /// "inverse ångström per pixel" of "inverse ångströms per pixel", "detector pixel times scan pixel" of "detector pixels times scan pixels".
    private static func singular(_ spoken: String) -> String {
        spoken.split(separator: " ").map { $0.hasSuffix("s") && $0 != "times" ? $0.dropLast() : $0 }.joined(separator: " ")
    }

    /// A value in the unit it is stored in; a value that is no number is "—" without a unit.
    public init(_ value: Double, unit: String?, digits: Int = 4, locale: Locale = .autoupdatingCurrent) {
        self.init(number: ReadingNumber.text(value, digits: digits, locale: locale), words: UnitWords(value.isFinite ? unit : nil))
    }

    /// A length in the unit that suits its size (`LengthSteps` says which lengths take part). Inverse lengths, pixels and everything else keep their unit.
    public init(length value: Double, unit: String?, steps: LengthSteps = .size, digits: Int = 3, locale: Locale = .autoupdatingCurrent) {
        let step = steps.step(for: value, unit: unit, digits: digits)
        self.init(step.map { value * $0.factor } ?? value, unit: step?.unit ?? unit, digits: digits, locale: locale)
    }
}

/// The units a length may be read in, and the numbers that suit them.
public nonisolated enum LengthSteps: Sendable {
    /// A size or a distance: nm, µm or mm with a number from 1 to below 1000, as the scale bar. Below 1 nm it stays in nm; Å and pm stay.
    case size
    /// A length per pixel: pm, nm, µm or mm with a number from 0.1 to below 100, also from Å (Electron Microscopy Studio issue 1314).
    /// It takes the length alone ("nm"); a room writes the "/px" itself, because "nm/px" is no length and keeps its unit.
    case pixelSize

    /// The unit `value` reads best in, and what to multiply the stored numbers with. The number is rounded first, so 999.96 nm is 1 µm;
    /// an exact half in the last digit may round down in the new unit (999,500 nm is 0.999 mm). A table asks once, with its largest
    /// value, and shows every row in that unit. nil for a zero, no number, or a unit that takes no part.
    public func step(for value: Double, unit: String?, digits: Int = 3) -> (unit: String, factor: Double)? {
        guard value.isFinite, value != 0, let unit, let stored = UnitWords.length(unit)?.label, takes(stored),
              let nanometres = LengthUnit.nanometres(per: unit) else { return nil }
        let below = self == .size ? 1000.0 : 100
        let steps: [(unit: String, perNanometre: Double, nanometres: Double)] =
            (self == .size ? [] : [("pm", 1e3, 1)]) + [("nm", 1, 1), ("µm", 1, 1e3), ("mm", 1, 1e6)]
        let fitting = steps.first { step in
            let rounded = Double(String(format: "%.*e", max(digits, 1) - 1, abs(value * nanometres * step.perNanometre / step.nanometres)))
            return (rounded ?? .infinity) < below
        }
        guard let step = fitting ?? steps.last else { return nil }
        return (step.unit, nanometres * step.perNanometre / step.nanometres)
    }

    /// Crystallographers read a cell in Å, so a size in Å or pm stays; the pixel size of an image has one rule for every file.
    private func takes(_ stored: String) -> Bool { self == .pixelSize || !["Å", "pm"].contains(stored) }
}
