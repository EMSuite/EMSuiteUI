//
//  FileNameWords.swift
//  Role: where a file's name may go on in the next line. Without these places a long name in a narrow pane or in large type breaks in the
//        middle of its extension, or gets a hyphen that is not in it. First written for the library; one way for every screen that shows a name.
//

import Foundation

public nonisolated enum FileNameWords {
    /// `text` with invisible break places: after "_", "-" and "/", but not within a number (2.4, -0.25, 1.5e-3). The text may be a name alone or a
    /// sentence with a name in it. `longestPart`: a part with more characters fills the pane's line, so it may break anywhere; shorter ones go to the
    /// next line whole, with their extension.
    public static func breakable(_ text: String, longestPart: Int = 32) -> String {
        let gap = "\u{200B}"
        var result = "", part = ""
        func endPart() {
            result += part.count > longestPart ? part.map(String.init).joined(separator: gap) : part
            part = ""
        }
        for index in text.indices {
            let sign = text[index]
            switch sign {
            case "-" where isMinus(at: index, in: text): part.append(sign)
            case "_", "-", "/":
                endPart()
                result += String(sign) + gap
            case "." where startsExtension(at: index, in: text) && part.count + extensionLength(at: index, in: text) > longestPart:
                // Too long together: the extension alone in a line is still better than a break within it.
                endPart()
                result += gap + "."
            case " ", "\n":
                endPart()
                result.append(sign)
            default: part.append(sign)
            }
        }
        endPart()
        return result
    }

    /// "-0.25" and "1.5e-3", but not "2024-03" or "fibre-2".
    private static func isMinus(at index: String.Index, in text: String) -> Bool {
        guard text[text.index(after: index)...].first?.isNumber == true else { return false }
        let before = text[..<index]
        guard let last = before.last, last.isLetter || last.isNumber else { return true }
        return (last == "e" || last == "E") && before.dropLast().last?.isNumber == true
    }

    /// ".dm4" and the ".3ds" of "map.3ds", but not the point of "2.4", "e.g." or "(is short.)".
    private static func startsExtension(at index: String.Index, in text: String) -> Bool {
        let after = text[text.index(after: index)...].prefix(2)
        guard after.count == 2, after.allSatisfy({ $0.isLetter || $0.isNumber }), let first = after.first else { return false }
        return first.isLetter || text[..<index].last?.isLetter == true
    }

    /// 4 for ".dm4".
    private static func extensionLength(at index: String.Index, in text: String) -> Int {
        1 + text[text.index(after: index)...].prefix { $0.isLetter || $0.isNumber }.count
    }
}
