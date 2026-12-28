//
//  CodeNames.swift
//  Role: plain words for the names programs use. `words` turns a stored key into a row title ("fit_rms_px" is "Fit RMS (px)");
//        `terms` lists what the two apps have said to people in their own workshop language, with the words to use instead.
//        Stored keys and values never change.
//

import Foundation

public nonisolated enum CodeNames {
    /// A programmer's term as it stood on screen, and what a microscopist reads instead.
    public struct Term: Equatable, Sendable {
        public let code: String
        public let plain: String
    }

    /// Whole words, in any case, with their plural or genitive. "Save to Results" is no code name but the second name of one thing.
    public static let terms: [Term] = [
        Term(code: "the kit", plain: "the app"),
        Term(code: "sidecar", plain: "session file"),
        Term(code: "backend", plain: "processor"),
        Term(code: "Accelerate CPU", plain: "processor (CPU)"),
        Term(code: "Metal GPU", plain: "graphics (GPU)"),
        Term(code: "acceptance funnel", plain: "why peaks were kept or left out"),
        Term(code: "robust trim", plain: "outlier removal"),
        Term(code: "Save to Results", plain: "Save to Session"),
    ]

    /// Stored values whose own words would not say enough.
    static let values = [
        "imported_file": "From the file",
        "session_sidecar": "From the session file",
        "measured_in_app": "Measured here",
        "mixed_sources": "From several sources",
    ]

    /// Short forms as the field writes them.
    private static let shortForms: [String: String] = {
        let capitals = ["acom", "adf", "bf", "cbed", "ci", "com", "cpu", "df", "dpc", "ebsd", "eds", "edx", "eels", "fft", "gpu", "haadf", "id", "ipf", "kam", "kde",
                        "mlls", "odf", "rms", "saed", "stem", "tem", "zlp"]
        var forms = Dictionary(uniqueKeysWithValues: capitals.map { ($0, $0.uppercased()) })
        forms["idpc"] = "iDPC"
        return forms
    }()

    /// The words in a key that name a unit.
    private static let units = ["a": "Å", "angstrom": "Å", "nm": "nm", "um": "µm", "mm": "mm", "px": "px", "mrad": "mrad", "rad": "rad", "deg": "°", "kev": "keV", "ev": "eV",
                                "kv": "kV", "ms": "ms", "s": "s", "percent": "%", "counts": "counts"]

    /// A stored key or value as a row title: "minimum_object_area_px" is "Minimum object area (px)", "phaseMap" is "Phase map". Text that is
    /// no key comes back as it is.
    public static func words(_ key: String) -> String {
        if let value = values[key] { return value }
        // One small word is a key too: "connectivity", "rms". A unit's own spelling is not.
        guard isCode(key) || (key.count > 1 && units[key] == nil && key.allSatisfy { $0.isASCII && $0.isLowercase }) else { return key }
        if isCode(key), let unit = UnitWords.values[key] { return title(unit.name) }
        let (name, unit) = unitApart(key)
        let text = title(terms.reduce(spaced(name)) { $0.replacingOccurrences(of: $1.code, with: $1.plain, options: .caseInsensitive) })
        return unit.isEmpty ? text : text + " (\(unit))"
    }

    /// A capital in front, but not on a single letter, which is a symbol (the ellipse's a and b), nor on iDPC.
    private static func title(_ text: String) -> String {
        text.prefix { $0 != " " }.count == 1 || text.hasPrefix("iDPC") ? text : text.prefix(1).uppercased() + text.dropFirst()
    }

    /// "fit_rms_px" is "fit_rms" in "px", "q_inv_nm" is "q" in "nm⁻¹", "scan_step_nm_per_px" is "scan_step" in "nm/px".
    private static func unitApart(_ key: String) -> (name: String, unit: String) {
        var parts = key.split(separator: "_").map(String.init)
        func take() -> String? {
            // "a" and "counts" alone are a symbol and a name as often as a unit.
            guard parts.count > 1, let last = parts.last?.lowercased(), let label = units[last] else { return nil }
            let before = parts[parts.count - 2].lowercased()
            if before == "inv" {
                parts.removeLast(2)
                return label + "⁻¹"
            }
            guard before == "per" || !["a", "counts"].contains(last) else { return nil }
            parts.removeLast()
            return label
        }
        guard var unit = take() else { return (key, "") }
        if parts.last?.lowercased() == "per" {
            // "q_per_angstrom": what stands above is no unit, or the whole key is one.
            guard parts.count > 2, let above = units[parts[parts.count - 2].lowercased()] else { return (key, "") }
            parts.removeLast(2)
            unit = above + "/" + unit
        }
        return parts.isEmpty ? (key, "") : (parts.joined(separator: "_"), unit)
    }

    /// "log_intensity" as "log intensity", "phaseMap" as "phase map", "fit_rms" as "fit RMS".
    static func spaced(_ code: String) -> String {
        code.split(separator: "_").map { part in
            // "eV" is no camel case.
            if units[part.lowercased()] != nil { return String(part) }
            var out = "", previous: Character = " "
            for letter in part {
                out += letter.isUppercase && previous.isLowercase ? " " + letter.lowercased() : String(letter)
                previous = letter
            }
            return out.split(separator: " ").map { shortForms[$0.lowercased()] ?? String($0) }.joined(separator: " ")
        }.joined(separator: " ")
    }

    /// Whether one word is a name from the code: "detector_px", "acom_Phi", "fitFailed". Not a symbol with an index (L_D, q_max, P6_3mc),
    /// not a unit or a product (keV, iDPC, macOS, py4DSTEM).
    static func isCode(_ word: String) -> Bool {
        guard word.first?.isLetter == true, word.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }) else { return false }
        let parts = word.split(separator: "_", omittingEmptySubsequences: false)
        if parts.count > 1 {
            // "d_hkl" is a symbol, "a_px" a key.
            if parts.count == 2, parts[0].count == 1, parts[1].count <= 3, units[String(parts[1])] == nil { return false }
            return word.first?.isLowercase == true && parts.allSatisfy { !$0.isEmpty } && parts.contains { $0.count > 1 && $0.allSatisfy(\.isLetter) }
        }
        return isCamelCase(word)
    }

    /// Two small letters, then a capital with a small letter behind it.
    private static func isCamelCase(_ word: String) -> Bool {
        let letters = Array(word)
        guard letters.count > 3, letters[0].isLowercase, letters[1].isLowercase else { return false }
        return letters.indices.dropFirst(2).dropLast().contains { letters[$0].isUppercase && letters[$0 - 1].isLowercase && letters[$0 + 1].isLowercase }
    }
}
