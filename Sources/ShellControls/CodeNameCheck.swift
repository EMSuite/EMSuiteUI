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
    /// File names with an ending, addresses and paths are left out by themselves.
    public static func findings(in text: String, names: [String] = [], locale: Locale = .autoupdatingCurrent) -> [Finding] {
        // Longest first, so "scan_01" does not cut "scan_01_dark" in two.
        let own = names.filter { !$0.isEmpty }.sorted { $0.count > $1.count }
        let text = own.reduce(text) { $0.replacingOccurrences(of: $1, with: " ") }
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init).filter { !isAddress($0) }
        return words.flatMap(codeNames) + terms(in: text) + words.compactMap(programNumber) + words.compactMap { decimalMark($0, locale: locale) }
    }

    private static func codeNames(in word: String) -> [Finding] {
        if word.contains("Optional(") { return [Finding(kind: .codeName, found: word, instead: nil)] }
        return word.split { !($0.isLetter || $0.isNumber || $0 == "_") }.map(String.init).filter(CodeNames.isCode).map { code in
            Finding(kind: .codeName, found: code, instead: UnitWords.values[code]?.label ?? CodeNames.words(code))
        }
    }

    private static func terms(in text: String) -> [Finding] {
        CodeNames.terms.compactMap { term in
            guard let range = text.range(of: "\\b\(term.code)(s|['’]s)?\\b", options: [.regularExpression, .caseInsensitive]) else { return nil }
            return Finding(kind: .term, found: String(text[range]), instead: term.plain)
        }
    }

    private static func programNumber(_ word: String) -> Finding? {
        let bare = word.trimmingCharacters(in: CharacterSet(charactersIn: "()[]{},;:.±≈<>≤≥=\"“”"))
        if ["nan", "-nan", "inf", "-inf", "+inf", "infinity", "-infinity"].contains(bare.lowercased()) {
            return Finding(kind: .programNumber, found: bare, instead: "—")
        }
        guard let range = bare.range(of: "[-+]?[0-9]+([.,][0-9]+)?[eE][-+]?[0-9]+", options: .regularExpression), range == bare.startIndex..<bare.endIndex else { return nil }
        return Finding(kind: .programNumber, found: bare, instead: nil)
    }

    /// One mark between digits that is not the region's. Three digits behind it may be thousands ("29.964" in German), two marks are a version or a date.
    private static func decimalMark(_ word: String, locale: Locale) -> Finding? {
        let foreign: Character = locale.decimalSeparator == "," ? "." : ","
        var number = word.drop { !$0.isNumber }.prefix { $0.isNumber || $0 == "." || $0 == "," }
        while number.last?.isNumber == false { number.removeLast() }   // the comma or full stop of the sentence
        let parts = number.split(whereSeparator: { $0 == "." || $0 == "," })
        guard parts.count == 2, parts[1].count != 3, number.contains(foreign) else { return nil }
        return Finding(kind: .decimalMark, found: String(number), instead: number.replacingOccurrences(of: String(foreign), with: locale.decimalSeparator ?? "."))
    }

    /// "scan_01.dm4", "https://…", "~/Data/al_cube": the person's files, not the app's words.
    private static func isAddress(_ word: String) -> Bool {
        if word.contains("://") || word.hasPrefix("/") || word.hasPrefix("~/") { return true }
        let bare = word.trimmingCharacters(in: .punctuationCharacters)
        guard let dot = bare.lastIndex(of: ".") else { return false }
        let ending = bare[bare.index(after: dot)...]
        return bare[..<dot].contains(where: \.isLetter) && (1...7).contains(ending.count) && ending.contains(where: \.isLetter)
            && ending.allSatisfy { $0.isLowercase || $0.isNumber }
    }
}
