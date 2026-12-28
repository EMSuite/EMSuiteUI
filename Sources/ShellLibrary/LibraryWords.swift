//
//  LibraryWords.swift
//  Role: the sentences of the library. Together in one file, so both apps say the same thing in the same words.
//

import Foundation

public nonisolated enum LibraryWords {
    public static let title = "Library"
    public static let recent = "Recent"
    public static let folders = "Folders"
    public static let examples = "Examples"
    public static let firstExamples = "Try it with an example"
    public static let nothingYet = "Files you open appear here with their pictures."
    public static let find = "Find…"
    public static let remove = "Remove"
    public static let chooseFolder = "Choose Folder…"
    public static let tryAgain = "Try Again"
    public static let stop = "Stop"
    public static let opening = "Opening"
    public static let looking = "Looking for the file"
    public static let isOpen = "Open now"
    public static let clearQuestion = "Remove all files and folders from the library? The files themselves stay where they are."

    public static func open(device: LibraryPlace.Device = .current) -> String { device == .mac ? "Open File…" : "Open from Files" }
    public static func openFolder(device: LibraryPlace.Device = .current) -> String { device == .mac ? "Open Folder…" : "Open Folder" }

    public static func title(of remedy: LibraryProblem.Remedy) -> String {
        switch remedy {
        case .find: find
        case .chooseFolder: chooseFolder
        case .tryAgain: tryAgain
        }
    }

    /// The app speaks English, so its dates do, wherever it is used: day before month, which nobody can misread. The clock is the person's own, of 12
    /// or 24 hours. Numbers keep the decimal sign of the person's region, as everywhere in the apps.
    public static func dates(for person: Locale = .autoupdatingCurrent) -> Locale {
        var english = Locale.Components(languageCode: .english, languageRegion: .unitedKingdom)
        english.hourCycle = person.hourCycle
        return Locale(components: english)
    }

    /// The years of the files' own dates, whatever calendar the person uses.
    public static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        return calendar
    }

    /// A name with the places where it may go on in the next line, after "_" and "-" and before the extension, but not within a number (2.4, -0.25).
    /// Without them a long name gets a hyphen that is not in it.
    static func breakable(_ name: String) -> String {
        let gap = "\u{200B}"
        var text = "", part = ""
        func endPart() {
            // A long part without a sign may break anywhere.
            text += part.count > 16 ? part.map(String.init).joined(separator: gap) : part
            part = ""
        }
        for index in name.indices {
            let sign = name[index], next = name.index(after: index)
            let isBeforeDigit = next < name.endIndex && name[next].isNumber
            switch sign {
            case "-" where isBeforeDigit: part.append(sign)
            case "_", "-":
                endPart()
                text += String(sign) + gap
            case "." where next < name.endIndex && name[next] != " " && !isBeforeDigit:
                endPart()
                text += gap + "."
            case " ":
                endPart()
                text += " "
            default: part.append(sign)
            }
        }
        endPart()
        return text
    }

    /// The line of a file in a folder: "2.4 GB · 3 Dec". `locale`: for both, else the library's own for each.
    public static func line(for item: LibraryListing.Item, now: Date = Date(), calendar: Calendar = LibraryWords.calendar,
                            locale: Locale? = nil) -> String {
        guard !item.isFolder else { return "Folder" }
        return [item.bytes.map { size($0, locale: locale ?? .autoupdatingCurrent) },
                item.modified.map { day($0, now: now, calendar: calendar, locale: locale ?? dates()) }]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// "TEM image · Yesterday"; the kind of the name's extension while the app has not said what the file is.
    public static func line(for file: LibraryFile, now: Date = Date(), calendar: Calendar = LibraryWords.calendar,
                            locale: Locale = LibraryWords.dates()) -> String {
        let kind = file.kind.isEmpty ? kind(ofName: file.name) : file.kind
        guard let opened = file.opened else { return kind + " · not opened yet" }
        return kind + " · " + day(opened, now: now, calendar: calendar, locale: locale)
    }

    /// "DM4 file".
    public static func kind(ofName name: String) -> String {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count > 1, let last = parts.last, !last.isEmpty else { return "File" }
        return last.uppercased() + " file"
    }

    /// "Today 14:02", "Yesterday", "Wednesday", "3 Dec", "3 Dec 2025": as exact as a person remembers it.
    public static func day(_ date: Date, now: Date = Date(), calendar: Calendar = LibraryWords.calendar,
                           locale: Locale = LibraryWords.dates()) -> String {
        func text(_ style: Date.FormatStyle) -> String {
            var style = style
            style.locale = locale
            style.calendar = calendar
            style.timeZone = calendar.timeZone
            return date.formatted(style)
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ...0 where date > now.addingTimeInterval(60): return text(.dateTime.day().month(.abbreviated).year())   // a clock that was wrong
        case ...0: return "Today " + text(.dateTime.hour().minute())
        case 1: return "Yesterday"
        case 2...6: return text(.dateTime.weekday(.wide))
        default:
            let sameYear = calendar.isDate(date, equalTo: now, toGranularity: .year)
            return sameYear ? text(.dateTime.day().month(.abbreviated)) : text(.dateTime.day().month(.abbreviated).year())
        }
    }

    /// "2.4 GB".
    public static func size(_ bytes: Int64, locale: Locale = .autoupdatingCurrent) -> String {
        max(bytes, 0).formatted(ByteCountFormatStyle(style: .file, allowedUnits: .all, spellsOutZero: false, locale: locale))
    }

    // MARK: Getting at a file

    public static func downloading(bytes: Int64?, locale: Locale = .autoupdatingCurrent) -> String {
        bytes.map { "Downloading, " + size($0, locale: locale) } ?? "Downloading"
    }

    public static func noSpace(needs: Int64, free: Int64, device: LibraryPlace.Device = .current, locale: Locale = .autoupdatingCurrent) -> String {
        "The download needs \(size(needs, locale: locale)), and \(size(free, locale: locale)) \(device == .mac ? "are free on this Mac" : "are free on this iPad")."
    }

    public static let gone = "Not found. It was moved or deleted, or its disk is not connected."
    public static let inTrash = "This file is in the Trash."
    public static let notReadable = "The app may no longer read this file. Choose it again with Find."

    public static func notConnected(volume: String) -> String { "On \(volume), which is not connected." }

    /// "scan.mib is read together with scan.hdr. Choose the folder that holds both, or pick both files together."
    public static func needsPartners(of name: String, missing: [String]) -> String {
        let others = list(missing)
        return "\(name) is read together with \(others). Choose the folder that holds \(missing.count > 1 ? "them" : "both"), or pick "
            + "\(missing.count > 1 ? "all of them" : "both files") together."
    }

    public static func wrongFolder(_ folder: String, name: String) -> String { "\(name) is not in “\(folder)”. Choose the folder it is in." }

    /// "scan.mib is read together with scan.hdr, which is not in its folder."
    public static func lacksPartners(of name: String, missing: [String]) -> String {
        let isSeveral = missing.count > 1 || missing.first?.hasSuffix(" files") == true
        return "\(name) is read together with \(list(missing)), which \(isSeveral ? "are" : "is") not in its folder. "
            + "Copy \(isSeveral ? "them" : "it") there and try again."
    }

    /// Why a folder can't be shown.
    public static func folder(_ name: String, _ problem: LibraryProblem) -> String {
        switch problem {
        case .gone: "“\(name)” was not found. It was moved or deleted, or its disk is not connected."
        case .inTrash: "“\(name)” is in the Trash."
        case .notReadable: "The app may no longer read “\(name)”. Choose it again."
        default: problem.sentence
        }
    }

    /// The app's own folder, by the name Files gives its place.
    public static func ownFolder(device: LibraryPlace.Device = .current) -> String { device.ownStorage }

    public static func emptyFolder(_ folder: String) -> String { "Nothing in “\(folder)” that this app opens." }

    public static func tooManyFiles(shown: Int) -> String { "The first \(shown.formatted()) files are shown." }

    /// "a", "a and b", "a, b and c", "a, b, c and 147 more".
    static func list(_ words: [String]) -> String {
        guard let last = words.last else { return "" }
        if words.count > 4 { return words.prefix(3).joined(separator: ", ") + " and \((words.count - 3).formatted()) more" }
        return words.count == 1 ? last : words.dropLast().joined(separator: ", ") + " and " + last
    }

    // MARK: VoiceOver

    /// A row said in one breath: name, what it is, where it is if another file has the name, and what is the matter with it.
    public static func spoken(name: String, line: String, place: String?, problem: String?) -> String {
        [name, line.replacingOccurrences(of: " · ", with: ", "), place?.replacingOccurrences(of: " › ", with: ", "), problem]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
