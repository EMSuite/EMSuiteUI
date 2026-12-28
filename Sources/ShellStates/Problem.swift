//
//  Problem.swift
//  Role: an error as a person reads it: what did not happen, why in one sentence, and the ways out. The technical words (the system's
//        domain and code) are kept apart, for "Copy Details". A reader's own refusal is written for people already, so its sentence stands
//        as it is; a system error, which says "The operation couldn't be completed", is told by what it means for the file.
//

import Foundation

/// A way out of a problem. The app says which ones it can do; the screen shows those, in the problem's order, the first as the next step.
public nonisolated enum WayOut: Hashable, Sendable {
    case tryAgain
    /// Shows the open panel: for a file that moved, or one the app may only read once a person has picked it.
    case chooseFile
    /// Choose another folder or name to save to.
    case choosePlace
    case showInFiles
    /// The file belongs to the other app, named.
    case openIn(String)
    /// Something only this room can do ("Read Without Calibration").
    case other(String)
    /// Close the file, or the message where the data under it is still good.
    case close

    public var title: String {
        switch self {
        case .tryAgain: "Try Again"
        case .chooseFile: "Choose a File…"
        case .choosePlace: "Save Somewhere Else…"
        case .showInFiles:
            #if os(macOS)
            "Show in Finder"
            #else
            "Show in Files"
            #endif
        case .openIn(let app): "Open in \(app)"
        case .other(let title): title
        case .close: "Close"
        }
    }

    /// Whether taking it answers the message, so it goes: every way but a look at the file in the Finder.
    var endsProblem: Bool { self != .showInFiles }

    /// For the control's identifier in UI tests.
    var name: String {
        switch self {
        case .tryAgain: "tryAgain"
        case .chooseFile: "chooseFile"
        case .choosePlace: "choosePlace"
        case .showInFiles: "showInFiles"
        case .openIn: "openIn"
        case .other: "other"
        case .close: "close"
        }
    }
}

public nonisolated struct Problem: Equatable, Sendable, Identifiable {
    /// What was tried.
    public enum Attempt: Equatable, Sendable {
        case open(String)
        case save(String)
        /// A calculation by its name on the screen ("Index").
        case run(String)

        var title: String {
            switch self {
            case .open(let file): "Can't open \(file)"
            case .save(let file): "Can't save \(file)"
            case .run(let name): "\(name) did not finish"
            }
        }

        /// For an error that has no words of its own.
        var failure: String {
            switch self {
            case .open: "The file could not be read."
            case .save: "The file could not be written."
            case .run: "Something went wrong in the calculation."
            }
        }
    }

    /// One file of several that did not open.
    public struct File: Equatable, Sendable, Identifiable {
        public let id: Int
        public let name: String
        public let reason: String
    }

    public let id: UUID
    /// "Can't open grid.dm4".
    public var title: String
    /// One sentence, or what the reader says.
    public var reason: String
    /// The ways out that make sense here, best first.
    public var waysOut: [WayOut]
    /// The technical words, for "Copy Details"; nil where the reason is all there is.
    public var details: String?
    /// The files, where one Open refused several.
    public var files: [File] = []

    public init(title: String, reason: String, waysOut: [WayOut] = [.close], details: String? = nil) {
        id = UUID()
        self.title = title
        self.reason = reason
        self.waysOut = waysOut
        self.details = details
    }

    /// `error` met during `attempt`. Nil when the person stopped it: that is no problem, and nothing is shown.
    ///
    /// - Parameter wasStopped: the app knows best, `Task.isCancelled` of the work: a kit's own error for it is known here by its name only.
    public init?(_ attempt: Attempt, error: any Error, wasStopped: Bool = false) {
        guard !wasStopped, !Self.isCancellation(error) else { return nil }
        let cause = Cause(error), own = Self.sentence(error)
        self.init(title: attempt.title, reason: cause?.sentence(for: attempt) ?? own ?? attempt.failure, waysOut: Self.waysOut(attempt, cause),
                  details: Self.technical(error, own))
    }

    /// The files one Open refused, `opened` others being open now. One file reads as that file's own problem.
    public init?(files: [(name: String, error: any Error)], opened: Int = 0) {
        let failed = files.compactMap { file in Problem(.open(file.name), error: file.error).map { (file.name, $0) } }
        guard let first = failed.first?.1 else { return nil }
        if failed.count == 1 {
            self = first
            return
        }
        self.init(title: opened > 0
                      ? "\(failed.count) of \(failed.count + opened) files can't be opened"
                      : "\(failed.count) files can't be opened",
                  reason: opened > 0 ? "The others are open." : "", waysOut: [.chooseFile, .close],
                  details: failed.map { "\($0.0): \($0.1.details ?? $0.1.reason)" }.joined(separator: "\n"))
        self.files = failed.enumerated().map { File(id: $0.offset, name: $0.element.0, reason: $0.element.1.reason) }
    }

    /// Everything, as plain text to paste into a mail.
    public var copyText: String {
        var lines = [title]
        if !reason.isEmpty { lines.append(reason) }
        if let details { lines.append(details) }
        return lines.joined(separator: "\n")
    }

    // MARK: Words

    /// The error's own sentence: the system's, or a kit's, which gives it as `LocalizedError` or as its description. Nil where it has none;
    /// `localizedDescription` would then say "The operation couldn't be completed. (Module.Type error 0.)".
    static func sentence(_ error: any Error) -> String? {
        if isSystem(error) { return error.localizedDescription }
        let words = (error as? any LocalizedError)?.errorDescription ?? ((error as Any) as? any CustomStringConvertible)?.description
        // Apple's runtime may answer the second cast with the error as an NSError, whose description is no sentence.
        return words.flatMap { $0.isEmpty || $0.hasPrefix("Error Domain=") ? nil : $0 }
    }

    /// For a system error its sentence with the domains and codes; for one without words its name; nil where the sentence says it all.
    static func technical(_ error: any Error, _ sentence: String?) -> String? {
        guard isSystem(error) else { return sentence == nil ? String(reflecting: error) : nil }
        let codes = chain(error).map { "\($0.domain) \($0.code)" }.joined(separator: ", from ")
        return "\(error.localizedDescription) (\(codes))"
    }

    private static func waysOut(_ attempt: Attempt, _ cause: Cause?) -> [WayOut] {
        switch (attempt, cause) {
        case (.open, .missing), (.open, .notAllowed): [.chooseFile, .close]
        case (.open, .unreachable), (.open, .inCloud), (.open, .noMemory): [.tryAgain, .close]
        case (.open, _): [.chooseFile, .showInFiles, .close]
        case (.save, .unreachable), (.save, .inCloud): [.tryAgain, .choosePlace, .close]
        case (.save, _): [.choosePlace, .close]
        case (.run, .missing), (.run, .notAllowed): [.chooseFile, .tryAgain, .close]
        case (.run, _): [.tryAgain, .close]
        }
    }

    // MARK: The system's errors

    /// An error the system made, not one of a kit's or an app's own.
    static func isSystem(_ error: any Error) -> Bool {
        type(of: error) is NSError.Type || error is CocoaError || error is POSIXError || error is URLError
    }

    /// The error and what it was made from, outermost first. At most eight, so an error that holds itself ends.
    static func chain(_ error: any Error) -> [NSError] {
        var all = [error as NSError]
        while all.count < 8, let next = all.last?.userInfo[NSUnderlyingErrorKey] as? any Error { all.append(next as NSError) }
        return all
    }

    static func isCancellation(_ error: any Error) -> Bool {
        if error is CancellationError { return true }
        if !isSystem(error) {
            // The kits' own: `FormatoCancelled`, `ProposerError.cancelled`, "The template generation was cancelled." By name, so this target
            // needs no kit. Only a full stop is taken off the end: a text or a path held in a case ends in its quote and bracket.
            return [String(describing: type(of: error)), String(describing: error)].contains { name in
                name.lowercased().trimmingCharacters(in: ["."]).hasSuffix("cancelled")
            }
        }
        return chain(error).contains { e in
            switch e.domain {
            case NSCocoaErrorDomain: e.code == CocoaError.Code.userCancelled.rawValue
            case NSURLErrorDomain: e.code == URLError.Code.cancelled.rawValue
            case NSPOSIXErrorDomain: e.code == Int(POSIXErrorCode.ECANCELED.rawValue)
            default: false
            }
        }
    }

    /// What a system error means for the file.
    enum Cause: Equatable {
        case missing, notAllowed, unreachable, inCloud, full, readOnly, noMemory, damaged

        /// Nil for an error of the app's own (its sentence is better than a guess) and for a code with no plain meaning.
        init?(_ error: any Error) {
            guard Problem.isSystem(error) else { return nil }
            // The innermost error knows most: Cocoa's "unknown read error" stands on the drive's own "input/output error".
            guard let found = Problem.chain(error).reversed().lazy.compactMap(Self.init(system:)).first else { return nil }
            self = found
        }

        private init?(system e: NSError) {
            switch e.domain {
            case NSCocoaErrorDomain: self.init(cocoa: e.code)
            case NSPOSIXErrorDomain: self.init(posix: e.code)
            default: return nil
            }
        }

        private init?(cocoa code: Int) {
            // Numbers, not names: Foundation on Linux, where these words are tested, lacks the iCloud ones.
            switch code {
            case 4, 260: self = .missing            // fileNoSuchFile, fileReadNoSuchFile
            case 257, 513: self = .notAllowed       // fileReadNoPermission, fileWriteNoPermission
            case 259: self = .damaged               // fileReadCorruptFile
            case 263: self = .noMemory              // fileReadTooLarge
            case 640: self = .full                  // fileWriteOutOfSpace
            case 642: self = .readOnly              // fileWriteVolumeReadOnly
            case 4353, 4355: self = .inCloud        // ubiquitousFileUnavailable, ubiquitousFileUbiquityServerNotAvailable
            default: return nil
            }
        }

        private init?(posix code: Int) {
            switch Int32(exactly: code).flatMap(POSIXErrorCode.init(rawValue:)) {
            case .ENOENT: self = .missing
            case .EPERM, .EACCES: self = .notAllowed
            case .EIO, .ENXIO, .ENODEV, .ESTALE, .ETIMEDOUT, .ENOTCONN, .EHOSTDOWN, .EHOSTUNREACH, .ENETDOWN, .ENETUNREACH: self = .unreachable
            case .ENOSPC, .EDQUOT: self = .full
            case .EROFS: self = .readOnly
            case .ENOMEM: self = .noMemory
            default: return nil
            }
        }

        /// The title of an open names the file; a calculation's names the calculation.
        private func subject(_ attempt: Attempt) -> String {
            if case .run = attempt { "The file" } else { "It" }
        }

        func sentence(for attempt: Attempt) -> String {
            switch self {
            case .missing:
                if case .save = attempt { return "The folder is no longer there." }
                return "\(subject(attempt)) is no longer where it was. It may have been moved, renamed or deleted."
            case .notAllowed:
                if case .save = attempt { return "The app may not write to this folder." }
                return "The app may not read \(subject(attempt).lowercased()) yet. Choosing the file once gives it access."
            case .unreachable: return "The drive or server stopped answering. Check that it is connected."
            case .inCloud:
                if case .save = attempt { return "The folder is in iCloud and could not be reached. Check the internet connection." }
                return "\(subject(attempt)) is in iCloud and could not be downloaded. Check the internet connection."
            case .full: return "There is no space left on the drive."
            case .readOnly: return "The drive can only be read, not written to."
            case .noMemory: return "There is not enough free memory for it on \(StateWords.device)."
            case .damaged: return "The file is damaged or not complete."
            }
        }
    }
}
