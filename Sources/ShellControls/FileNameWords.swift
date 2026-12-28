//
//  FileNameWords.swift
//  Role: where a file's name may go on in the next line. Without these places a long name in a narrow pane or in large type breaks in the
//        middle of its extension, or gets a hyphen that is not in it. First written for the library; one way for every screen that shows a name.
//

import Foundation

public nonisolated enum FileNameWords {
    /// `text` with invisible break places: after "_" and "-" and before an extension, but not within a number (2.4, -0.25). The text may be a
    /// name alone or a sentence with a name in it.
    public static func breakable(_ text: String) -> String {
        let gap = "\u{200B}"
        var result = "", part = ""
        func endPart() {
            // A long part without a sign may break anywhere.
            result += part.count > 16 ? part.map(String.init).joined(separator: gap) : part
            part = ""
        }
        for index in text.indices {
            let sign = text[index], next = text.index(after: index)
            let isBeforeDigit = next < text.endIndex && text[next].isNumber
            // "-0.25" and "1.5e-3", but not "2024-03" or "fibre-2".
            let before = text[..<index]
            let isMinus = isBeforeDigit && (before.last.map { !$0.isLetter && !$0.isNumber } ?? true
                || before.last == "e" && before.dropLast().last?.isNumber == true)
            switch sign {
            case "-" where isMinus: part.append(sign)
            case "_", "-":
                endPart()
                result += String(sign) + gap
            case "." where next < text.endIndex && text[next] != " " && !isBeforeDigit:
                endPart()
                result += gap + "."
            case " ":
                endPart()
                result += " "
            default: part.append(sign)
            }
        }
        endPart()
        return result
    }
}
