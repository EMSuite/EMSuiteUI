//
//  UnitWords.swift
//  Role: the words a stored unit is shown with. A file, a session and the agent door keep the unit they were written with ("nm^-1",
//        "detector_px"); a person reads "nm⁻¹" and "detector px". One table for both apps, so the same map says the same in every room.
//        Display only: nothing stored changes. SwiftUI-free and off the main actor, for an app's figure renderer.
//

import Foundation
import ImagoCore

public nonisolated struct UnitWords: Equatable, Sendable {
    /// Behind a number or under a colour bar: "nm", "Å⁻¹", "detector px". Empty where the number has no unit.
    public let label: String
    /// On its own, where a row says what the values are: "detector pixels", "no unit", "yes or no".
    public let name: String
    /// Behind a number as VoiceOver says it: "nanometres", where "nm" is read letter by letter. Empty where `label` is.
    public let spoken: String

    private init(_ label: String, name: String? = nil, spoken: String? = nil) {
        self.label = label
        self.name = name ?? label
        self.spoken = label.isEmpty ? "" : spoken ?? self.name
    }

    /// The words for a unit as it is stored. A spelling nobody knows is shown as it is, but a code name ("some_new_unit") loses its underscores.
    public init(_ stored: String?) {
        let unit = (stored ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if let words = Self.values[unit] ?? Self.physical(unit) {
            self = words
        } else {
            self.init(CodeNames.isCode(unit) ? CodeNames.spaced(unit) : unit)
        }
    }

    /// What the apps store for a map whose values are no physical quantity, or one in pixels.
    static let values: [String: UnitWords] = [
        "": UnitWords("", name: "no unit"),
        "dimensionless": UnitWords("", name: "no unit"),
        "boolean": UnitWords("", name: "yes or no"),
        "flag": UnitWords("", name: "yes or no"),
        "rgba": UnitWords("", name: "colour"),
        "group": UnitWords("", name: "group number"),
        "phase": UnitWords("", name: "phase number"),
        "cosine": UnitWords("similarity", name: "similarity (cosine)"),
        "detector_px": UnitWords("detector px", name: "detector pixels"),
        "detector_px_scan_px": UnitWords("detector px × scan px", name: "detector pixels × scan pixels", spoken: "detector pixels times scan pixels"),
        "log_intensity": UnitWords("log intensity", name: "logarithm of the intensity"),
        "normalized_intensity": UnitWords("relative intensity"),
        "arbitrary_phase": UnitWords("arb. units", name: "phase in arbitrary units", spoken: "arbitrary units"),
        "inv_angstrom": inverse("Å", spoken: "ångströms"),
    ]

    /// Lengths, inverse lengths, angles and pixels in the spellings files use.
    private static func physical(_ unit: String) -> UnitWords? {
        let folded = LengthUnit.normalized(unit)
        if folded.hasSuffix("/px"), let words = physical(String(folded.dropLast(3))) { return UnitWords(words.label + "/px", spoken: words.spoken + " per pixel") }
        switch folded {
        case "px", "pix", "[pix]", "[px]", "pixel", "pixels": return UnitWords("px", spoken: "pixels")
        case "rad", "radian", "radians": return UnitWords("rad", spoken: "radians")
        case "mrad", "milliradian", "milliradians": return UnitWords("mrad", spoken: "milliradians")
        case "deg", "degree", "degrees", "°": return UnitWords("°", spoken: "degrees")
        default: break
        }
        if let (label, spoken) = length(folded) { return UnitWords(label, spoken: spoken) }
        if let (label, spoken) = squareBase(folded).flatMap(lengthOrPixels) { return UnitWords(label + "²", spoken: "square " + spoken) }
        if let base = inverseBase(folded) {
            if let (label, spoken) = lengthOrPixels(base) { return inverse(label, spoken: spoken) }
            if let (label, spoken) = squareBase(base).flatMap(lengthOrPixels) { return UnitWords(label + "⁻²", spoken: "inverse square " + spoken) }
        }
        return nil
    }

    private static func lengthOrPixels(_ unit: String) -> (label: String, spoken: String)? {
        ["px", "pixel", "pixels"].contains(unit) ? ("px", "pixels") : length(unit)
    }

    private static func inverse(_ label: String, spoken: String) -> UnitWords { UnitWords(label + "⁻¹", spoken: "inverse " + spoken) }

    /// The "nm" of "1/nm", "nm^-1" and "nm⁻¹", the "nm²" of "1/nm²", "nm^-2" and "nm⁻²".
    private static func inverseBase(_ folded: String) -> String? {
        if folded.hasPrefix("1/") { return String(folded.dropFirst(2)) }
        for ending in ["^-2", "⁻²"] where folded.hasSuffix(ending) { return String(folded.dropLast(ending.count)) + "²" }
        for ending in ["^-1", "⁻¹"] where folded.hasSuffix(ending) { return String(folded.dropLast(ending.count)) }
        return nil
    }

    /// The "nm" of "nm²" and "nm^2".
    private static func squareBase(_ folded: String) -> String? {
        for ending in ["^2", "²"] where folded.hasSuffix(ending) { return String(folded.dropLast(ending.count)) }
        return nil
    }

    /// The label of a length, found by its size in ImagoKit's table, so the spellings are listed once.
    static func length(_ unit: String) -> (label: String, spoken: String)? {
        switch LengthUnit.nanometres(per: unit) {
        case 1e9: ("m", "metres")
        case 1e6: ("mm", "millimetres")
        case 1e3: ("µm", "micrometres")
        case 1: ("nm", "nanometres")
        case 0.1: ("Å", "ångströms")
        case 1e-3: ("pm", "picometres")
        default: nil
        }
    }
}
