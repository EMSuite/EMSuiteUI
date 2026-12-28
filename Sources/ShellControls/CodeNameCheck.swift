//
//  CodeNameCheck.swift
//  Role: finds what a person should never read in a text on screen: a name from the code, a workshop term, a number as a program writes it, a
//        decimal mark of another region. For tests and UI journeys: give it every text a room shows and expect no findings.
//

import Foundation

public nonisolated enum CodeNameCheck {
    public struct Finding: Equatable, Sendable {
        public enum Kind: String, Sendable {
            /// "detector_px", "fitFailed", "Optional(3)".
            case codeName
            /// "the kit", "acceptance funnel" (`CodeNames.terms`).
            case term
            /// "8.75e-05", "nan".
            case programNumber
            /// "0.25" where the region writes "0,25".
            case decimalMark
        }

        public let kind: Kind
        public let found: String
        /// What to write instead, where that is known.
        public let instead: String?
    }

    /// What is wrong with `text`, in the order of the kinds. `names` are the person's own words, which may look like code: files, phases, samples.
    /// File names with an ending, addresses and paths are left out by themselves, and so are a Python package's names behind its own ("kikuchipy's
    /// cutoff_width"), up to the end of that sentence, line or "·". A name that has words here is always found.
    public static func findings(in text: String, names: [String] = [], locale: Locale = .autoupdatingCurrent) -> [Finding] {
        let text = names.filter { !$0.isEmpty }.reduce(text) { left, name in
            // Whole words only: a file called "scan" must not hide the "scan" in "detector_px_scan_px".
            left.replacingOccurrences(of: #"(?<![\p{L}\p{N}_])"# + NSRegularExpression.escapedPattern(for: name) + #"(?![\p{L}\p{N}_])"#, with: " ",
                                      options: .regularExpression)
        }
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init).filter { !isAddress($0) }
        let marks = words.indices.compactMap { decimalMark(words[$0], behind: $0 > 0 ? words[$0 - 1] : "", locale: locale) }
        let parts = text.split { $0 == "·" || $0.isNewline }.map { $0.split(whereSeparator: \.isWhitespace).map(String.init).filter { !isAddress($0) } }
        return parts.flatMap(codeNames) + terms(in: text) + words.compactMap(programNumber) + marks
    }

    /// The Python packages the apps' help texts name.
    private static let packages = ["abtem", "defdap", "exspy", "hyperspy", "kikuchipy", "numpy", "orix", "py4dstem", "pyebsdindex", "pyxem",
                                   "rosettasciio", "scikit-image", "scipy"]

    private static func codeNames(in words: [String]) -> [Finding] {
        var findings: [Finding] = []
        var cites = false
        for word in words {
            if packages.contains(where: word.lowercased().contains) { cites = true }
            findings += codeNames(inWord: word).filter { !cites || $0.instead != nil }
            if word.hasSuffix(".") { cites = false }
        }
        return findings
    }

    /// A stored unit or value has its words; for another name only the room knows what it means.
    private static func codeNames(inWord word: String) -> [Finding] {
        if let printed = word.range(of: #"Optional\(.*|\b[A-Z][A-Za-z]*Error(Domain)?\b.*"#, options: .regularExpression) {
            return [Finding(kind: .codeName, found: String(word[printed]), instead: nil)]
        }
        return word.split { !($0.isLetter || $0.isNumber || $0 == "_") }.map(String.init).filter(CodeNames.isCode).map { code in
            Finding(kind: .codeName, found: code, instead: UnitWords.values[code]?.name ?? CodeNames.values[code])
        }
    }

    private static func terms(in text: String) -> [Finding] {
        CodeNames.terms.compactMap { term in
            guard let range = text.range(of: "\\b\(term.code)(s|['’]s)?\\b", options: [.regularExpression, .caseInsensitive]) else { return nil }
            return Finding(kind: .term, found: String(text[range]), instead: term.plain)
        }
    }

    /// A power of ten behind an "e", or a value that is no number: also with its unit attached ("8.75e-05px", "nan%").
    private static func programNumber(_ word: String) -> Finding? {
        if let range = word.range(of: #"(?<![\p{L}\p{N}_])[-+−]?(nan|NaN|inf)(?![\p{L}\p{N}_])"#, options: .regularExpression) {
            return Finding(kind: .programNumber, found: String(word[range]), instead: "—")
        }
        let power = #"(?<![\p{L}\p{N}_])[-+−]?[0-9]+([.,][0-9]+)?[eE]([-+−][0-9]+|[0-9]+(?![\p{L}\p{N}_]))"#
        return word.range(of: power, options: .regularExpression).map { Finding(kind: .programNumber, found: String(word[$0]), instead: nil) }
    }

    /// One mark between digits that is not the region's. Three digits behind it may be thousands ("29.964" in German) unless a zero stands before
    /// it, so "5.653" in German is not found. Two marks are a version or a date, "[0,1]" is a list, and a system's version has a point everywhere.
    private static func decimalMark(_ word: String, behind previous: String, locale: Locale) -> Finding? {
        let foreign: Character = locale.decimalSeparator == "," ? "." : ","
        let front = word.prefix { !$0.isNumber }
        var number = word.dropFirst(front.count).prefix { $0.isNumber || $0 == "." || $0 == "," }
        while number.last?.isNumber == false { number.removeLast() }   // the comma or full stop of the sentence
        let parts = number.split(whereSeparator: { $0 == "." || $0 == "," })
        guard parts.count == 2, parts[1].count != 3 || parts[0] == "0", number.contains(foreign) else { return nil }
        let isList = foreign == "," && word.contains { "([{".contains($0) } && word.contains { ")]}".contains($0) }
        let isVersion = foreign == "." && ["ios", "ipados", "macos", "swift", "version", "xcode"].contains(previous.lowercased())
        // "L2,3" and "L_2,3" are an edge, "v2.7" a version.
        let isIndex = front.last.map { $0.isLetter || $0 == "_" } ?? false
        guard !isList, !isVersion, !isIndex else { return nil }
        return Finding(kind: .decimalMark, found: String(number), instead: number.replacingOccurrences(of: String(foreign), with: locale.decimalSeparator ?? "."))
    }

    /// "scan_01.dm4", "https://…", "~/Data/al_cube": the person's files, not the app's words.
    private static func isAddress(_ word: String) -> Bool {
        if word.contains("://") || word.hasPrefix("/") || word.hasPrefix("~/") { return true }
        let bare = word.trimmingCharacters(in: .punctuationCharacters)
        guard let dot = bare.lastIndex(of: ".") else { return false }
        let ending = bare[bare.index(after: dot)...]
        return bare[..<dot].contains(where: \.isLetter) && ending.count <= 7 && ending.first?.isLetter == true
            && ending.allSatisfy { $0.isLowercase || $0.isNumber }
    }
}
