//
//  PadSentence.swift
//  Role: what the bottom line says and offers: one sentence, how sure it is, and the step's one verb. And the steps, with the rule when they
//        stand in the top row. No SwiftUI.
//

import CoreGraphics
import Foundation

/// The bottom line's sentence: the next thing to do, or the current result with its unit and its scope ("This grain 25.3 µm", "mean 14.0 µm
/// over 48 grains").
public nonisolated struct PadSentence: Equatable, Sendable {
    /// What the sentence is. The words must say the same: the mark before them only repeats it.
    public enum Status: Equatable, Sendable {
        /// Nothing yet: the sentence is what to do next.
        case empty
        case result
        /// A result to look at before it is used.
        case check
        /// Work in progress, with the part done if that is known.
        case working(Double?)
    }

    public let status: Status
    /// The first words, in bold. Attributed, for a subscript or a bar over an index.
    public let title: AttributedString
    public let detail: String?
    /// Whether the second words name a doubt ("Brightness is not final" while an image is still summed). The line keeps those at every text size.
    public let detailIsDoubt: Bool
    /// The sentence as VoiceOver says it, where the signs on screen would be read wrong ("Strain epsilon x x").
    private let spokenTitle: String?

    public init(_ status: Status, _ title: AttributedString, detail: String? = nil, detailIsDoubt: Bool = false, spokenTitle: String? = nil) {
        self.status = status
        self.title = title
        self.detail = detail
        self.detailIsDoubt = detailIsDoubt || status == .check
        self.spokenTitle = spokenTitle
    }

    public init(_ status: Status, _ title: String, detail: String? = nil, detailIsDoubt: Bool = false, spokenTitle: String? = nil) {
        self.init(status, AttributedString(title), detail: detail, detailIsDoubt: detailIsDoubt, spokenTitle: spokenTitle)
    }

    /// The whole line for VoiceOver.
    public var spoken: String {
        let head: String? = switch status {
        case .empty: nil
        case .result: "Result"
        case .check: "Result to check"
        case .working(let part): part.map { "Working, \(Self.percent($0)) percent" } ?? "Working"
        }
        let words = [spokenTitle ?? String(title.characters), detail].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: ". ")
        return [head, words].compactMap(\.self).joined(separator: ": ")
    }

    /// Whether the line has room for the second words. At the accessibility sizes the headline is alone, and the tray has them on top; a doubt
    /// is always named, and without a tray there is no other place for them.
    func showsDetail(atAccessibilitySize isLarge: Bool, hasTray: Bool = true) -> Bool { !isLarge || detailIsDoubt || !hasTray }

    /// Whole percent, 100 only when the work is done.
    static func percent(_ part: Double) -> Int {
        guard part.isFinite else { return 0 }
        return part >= 1 ? 100 : min(99, max(0, Int((part * 100).rounded(.down))))
    }
}

/// The step's one verb, at the end of the bottom line. The app gives none while its result is on screen, and gives it again when a
/// setting has changed or the result suggests a next action.
public struct PadVerb {
    public let title: String
    /// Why it cannot run now; nil when it can. A press shows it.
    public let disabledReason: String?
    /// A grey button instead of the blue one: Stop and Continue of a long run.
    public let isQuiet: Bool
    public let action: @MainActor () -> Void

    public init(_ title: String, isQuiet: Bool = false, disabledReason: String? = nil, action: @escaping @MainActor () -> Void) {
        self.title = title
        self.isQuiet = isQuiet
        self.disabledReason = disabledReason
        self.action = action
    }
}

/// One step of a room, as the top row names it.
public nonisolated struct PadStep<ID: Hashable>: Identifiable {
    public let id: ID
    public let title: String
    /// Why the step cannot be opened now; nil when it can.
    public let disabledReason: String?

    public init(id: ID, title: String, disabledReason: String? = nil) {
        self.id = id
        self.title = title
        self.disabledReason = disabledReason
    }
}

/// The file in the window, as the top row names it.
public nonisolated struct PadDocument: Equatable, Sendable {
    public let name: String
    /// Size and scale: "2048 × 2048, 19.04 pm per pixel".
    public let detail: String

    public init(name: String, detail: String) {
        self.name = name
        self.detail = detail
    }
}

/// How the top row is filled. The steps stand in it when they fit, measured in the text size of the moment, never at a fixed width.
public nonisolated enum PadTopRow {
    /// The most the file's name takes beside the steps; a longer one shortens in its middle.
    public static let nameWidth: CGFloat = 230
    /// The library button, the group of Undo and Redo, the group of Export and Settings, and the gaps and margins between all groups.
    static let buttonWidth: CGFloat = 50
    static let gaps: CGFloat = 70

    /// - Parameters:
    ///   - steps: The width of the steps' control at its own size.
    ///   - name: The width of the file's name at its own size.
    ///   - windowControls: What the window's own buttons take at the left.
    public static func showsSteps(window: CGFloat, steps: CGFloat, name: CGFloat, windowControls: CGFloat = 0) -> Bool {
        guard window >= PadMetrics.toolColumnLeastWidth, steps > 0 else { return false }
        return windowControls + 5 * buttonWidth + min(name, nameWidth) + steps + gaps <= window
    }

    /// The most the steps' menu takes of a narrow row, so that every button beside it stays: five, or three where the menu has the others.
    public static func menuWidth(window: CGFloat, windowControls: CGFloat = 0) -> CGFloat {
        let buttons: CGFloat = menuHasCommands(window: window, stepsAreMenu: true) ? 3 : 5
        return min(0.4 * window, max(100, window - windowControls - buttons * buttonWidth - gaps))
    }

    /// The most the file's name takes in a room without steps, where no menu shortens it: all its buttons stay in the row.
    static func nameWidth(window: CGFloat, windowControls: CGFloat = 0) -> CGFloat {
        min(nameWidth, max(60, window - windowControls - 5 * buttonWidth - gaps))
    }

    /// Under this width the steps' menu has Library and Redo at its end, and the row only the menu, Undo, Export and Settings.
    public static func menuHasCommands(window: CGFloat, stepsAreMenu: Bool) -> Bool { stepsAreMenu && window < PadMetrics.verbBesideSentenceLeastWidth }

    /// Redo stands beside Undo; in a narrow window only while there is something to redo (then at the left of Undo, which stays where it is), and not where the
    /// steps' menu has it.
    public static func showsRedo(window: CGFloat, canRedo: Bool, stepsAreMenu: Bool) -> Bool {
        window >= PadMetrics.toolColumnLeastWidth || canRedo && !menuHasCommands(window: window, stepsAreMenu: stepsAreMenu)
    }
}

/// The frame's words about words.
nonisolated enum PadWording {
    /// The words with a number and its unit held together, so that no line ends between "−0.86" and "%". A unit is a sign or up to five letters;
    /// a longer word ("4 distances") may go to the next line.
    static func bound(_ words: String) -> String { String(bound(AttributedString(words)).characters) }

    static func bound(_ words: AttributedString) -> AttributedString {
        var words = words
        let characters = Array(words.characters)
        for index in characters.indices.dropFirst() where characters[index] == " " && characters[index - 1].isNumber {
            let unit = characters[(index + 1)...].prefix { !$0.isWhitespace && !",;.)".contains($0) }
            guard let first = unit.first, !first.isNumber, first.isLetter || "%‰°".contains(first), unit.count <= 5 else { continue }
            let place = words.characters.index(words.startIndex, offsetBy: index)
            words.characters.replaceSubrange(place ..< words.characters.index(after: place), with: "\u{00A0}")
        }
        return words
    }

    /// "Undo Move Detector" from "Move Detector", and from the system's own title, which has the verb already.
    static func title(_ verb: String, _ name: String?) -> String {
        guard let name, !name.isEmpty, name != verb else { return verb }
        return name.hasPrefix(verb + " ") ? name : "\(verb) \(name)"
    }
}
