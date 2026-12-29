//
//  LibraryFileSets.swift
//  Role: which files belong together. Microscopes write one measurement into several files (a Merlin `.mib` with its `.hdr`, an Oxford
//        `.ebsp` with its `.ctf`), and the app's readers need all of them. The library shows such a set as one row, opens it when its files
//        are picked together, and knows which file is missing when only one was picked: on an iPad the app may read the picked file only
//        and cannot even see what lies beside it.
//

import Foundation

/// One way files belong together, by their extensions (lower case).
public nonisolated struct LibraryFileSet: Sendable, Hashable {
    /// The files the app is handed; each gives a row its name.
    public var leads: [String]
    /// The files read with it, of the same name. Two leads of one name share them (`m.up1` and `m.up2` with one `m.ang`).
    public var others: [String]
    /// For a picked extension, the extensions it cannot be read without.
    public var needs: [String: [String]]
    /// Of the files read with a lead, those that are also a measurement by themselves: `m.spc` beside `m.spd` is a spectrum. One that was picked
    /// is opened, not its lead.
    public var alone: [String]
    /// The lead names its other file inside itself, so the two may have different names (EMPAD: `acquisition_1.xml`, `scan_x256_y256.raw`).
    /// They are one measurement when they are picked together; else the app reads the name, and asks for the folder (`LibraryNeedsFolder`).
    public var namesOthersItself: Bool
    /// The extension whose files carry a number after the shared name: `default1.mib` to `default64.mib` beside `default.hdr`,
    /// `map_1.ser` beside `map.emi`.
    public var numbered: String?
    public var numbering: Numbering
    /// Files of a fixed name that lie beside the lead (`Setting.txt` of a NORDIF scan).
    public var beside: [String]

    public enum Numbering: Sendable, Hashable {
        /// `default1` to `default64`, no zero in front, beside a `default.hdr` that has no `default.mib`: Merlin, as FormatoKit's `MerlinSet` reads it.
        case anyNumber
        /// `<name>_0` to `<name>_9` and nothing else, also beside a file that has this very name (`scan_1.ser` is of `scan.emi`, not of `scan_1.emi`): TIA.
        case underscoreDigit
    }

    public init(leads: [String], others: [String] = [], needs: [String: [String]] = [:], alone: [String] = [], numbered: String? = nil,
                numbering: Numbering = .anyNumber, beside: [String] = [], namesOthersItself: Bool = false) {
        self.leads = leads
        self.others = others
        self.needs = needs
        self.alone = alone
        self.numbered = numbered
        self.numbering = numbering
        self.beside = beside
        self.namesOthersItself = namesOthersItself
    }

    /// Whether `lead` opens without its file of extension `other`: patterns without their map.
    func opens(_ lead: String, without other: String) -> Bool {
        leads.contains(lead) && others.contains(other) && other != numbered && !namesOthersItself && needs[lead]?.contains(other) != true
    }

    /// Whether a file of extension `ext` is only ever read with a lead, and asks for none by itself: the `.txt` of an SEM picture.
    func onlyReads(_ ext: String) -> Bool { others.contains(ext) && !alone.contains(ext) && needs[ext] == nil }

    /// 4DSTEM Studio's: Merlin, and an EMPAD scan with its header.
    public static let fourDSTEMStudio: [LibraryFileSet] = [
        LibraryFileSet(leads: ["mib"], others: ["hdr"], needs: ["mib": ["hdr"], "hdr": ["mib"]], numbered: "mib"),
        LibraryFileSet(leads: ["xml"], others: ["raw"], namesOthersItself: true),
    ]

    /// Electron Microscopy Studio's; a `.ctf` or `.ang` opens without its patterns, as a map, and patterns open without a map: EDAX and Oxford EBSD, EDAX EDS maps and lines, TIA, NORDIF, SEM pictures.
    public static let electronMicroscopyStudio: [LibraryFileSet] = [
        LibraryFileSet(leads: ["up1", "up2"], others: ["ang"]),
        LibraryFileSet(leads: ["ebsp"], others: ["ctf"]),
        LibraryFileSet(leads: ["spd"], others: ["spc", "ipr"], needs: ["spd": ["spc"]], alone: ["spc"]),
        LibraryFileSet(leads: ["lsd"], others: ["spc", "csv"], needs: ["lsd": ["spc"]], alone: ["spc"]),
        LibraryFileSet(leads: ["emi"], others: ["ser"], needs: ["emi": ["ser"]], alone: ["ser"], numbered: "ser", numbering: .underscoreDigit),
        LibraryFileSet(leads: ["dat"], beside: ["Setting.txt"]),
        // Hitachi and JEOL SEMs write a picture's scale into a text file of its name. The picture opens without it.
        LibraryFileSet(leads: ["bmp", "tif", "tiff"], others: ["txt"]),
    ]
}

/// Files that are opened as one: the lead, the files with it that are at hand, and the names of those it cannot be read without.
public nonisolated struct LibraryPick: Sendable, Hashable, Identifiable {
    public var url: URL
    public var partners: [URL]
    public var missing: [String]

    public init(url: URL, partners: [URL] = [], missing: [String] = []) {
        self.url = url
        self.partners = partners
        self.missing = missing
    }

    public var id: URL { url }
    public var all: [URL] { [url] + partners }
}

public nonisolated enum LibraryGrouping {
    /// `urls` as the measurements they are, in the order they came; a file no set knows is a measurement of its own.
    /// In a `folder` that is listed, a file that is a measurement by itself stands there too, and files of different names are not guessed to be one.
    public static func picks(from urls: [URL], sets: [LibraryFileSet], inFolder: Bool = false) -> [LibraryPick] {
        var seen = Set<String>()
        let files = urls.enumerated().map { File(url: $1, index: $0) }.filter { seen.insert($0.path).inserted }
        /// In a measurement as its lead or one of its numbered files, and in no other.
        var taken = Set<Int>()
        /// Read with a lead, perhaps with several; no measurement of its own.
        var used = Set<Int>()
        var picks: [(index: Int, pick: LibraryPick)] = []
        var gaps: [Key: Int] = [:]
        /// The lowest number with a header of its own, by the name before the number: from there on the files are scans of their own.
        lazy var ownHeaders: [Key: Int] = {
            var lowest: [Key: Int] = [:]
            for file in files where sets.contains(where: { $0.isHeader(file.ext) }) {
                guard let stem = file.stem.withoutNumber, let number = Int(file.stem.dropFirst(stem.count)) else { continue }
                let key = Key(folder: file.folder, stem: stem)
                lowest[key] = min(number, lowest[key] ?? number)
            }
            return lowest
        }()

        let index = Dictionary(grouping: files, by: { Key(folder: $0.folder, stem: $0.stem) })
        for set in sets {
            // The header of a numbered set takes its numbered files first. A file with a header of its own name stays with that one. A Merlin header
            // with a file of its own name is that one's: run.hdr and run.mib are a pair. It also serves run1.mib, run2.mib as a second measurement.
            // Merlin counts from 1 without a gap: a run3.mib without a run2.mib is another scan, or its save is not all here.
            if let numbered = set.numbered {
                let headers = files.filter { set.isHeader($0.ext) && !taken.contains($0.index) }
                let isTIA = set.numbering == .underscoreDigit
                let stems = Set(headers.map { Key(folder: $0.folder, stem: $0.stem) })
                var members: [Key: [File]] = [:]
                for file in files where file.ext == numbered && !taken.contains(file.index) {
                    let own = Key(folder: file.folder, stem: file.stem)
                    guard isTIA || index[own]?.contains(where: { set.isHeader($0.ext) }) != true else { continue }
                    guard let stem = isTIA ? file.stem.withoutUnderscoreDigit : file.stem.withoutNumber else { continue }
                    let key = Key(folder: file.folder, stem: stem)
                    if stems.contains(key) { members[key, default: []].append(file) }
                }
                for header in headers where !taken.contains(header.index) {
                    let key = Key(folder: header.folder, stem: header.stem)
                    guard var members = members[key] else { continue }
                    if !isTIA { members = members.countedFromOne(after: key.stem) }
                    if members.isEmpty { continue }
                    if isTIA || index[key]?.contains(where: { $0.ext == numbered }) != true {
                        add(set, [header] + members)
                    } else {
                        add(set, members, with: [header])
                    }
                }
            }
            let beside = set.beside.isEmpty ? [:] : Dictionary(grouping: files.filter { file in
                set.beside.contains { $0.lowercased() == file.name.lowercased() }
            }, by: \.folder)
            for file in files where set.leads.contains(file.ext) && !taken.contains(file.index) {
                let same = (index[Key(folder: file.folder, stem: file.stem)] ?? []).filter { other in
                    !taken.contains(other.index) && set.others.contains(other.ext) && !(set.numbering == .underscoreDigit && other.ext == set.numbered)
                }
                let named = (beside[file.folder] ?? []).filter { $0.index != file.index }
                // A lead on its own is left for a later set that knows more of it.
                if !same.isEmpty || !named.isEmpty { add(set, [file], with: same + named) }
            }
            if set.namesOthersItself, !inFolder {
                let left = Dictionary(grouping: files.filter { !taken.contains($0.index) && !used.contains($0.index) && (set.leads + set.others).contains($0.ext) }, by: \.folder)
                for pair in left.values where pair.count == 2 {
                    if let lead = pair.first(where: { set.leads.contains($0.ext) }), let other = pair.first(where: { set.others.contains($0.ext) }) {
                        add(set, [lead], with: [other])
                    }
                }
            }
        }
        for file in files where !taken.contains(file.index) && !used.contains(file.index) {
            picks.append((file.index, LibraryPick(url: file.url, missing: before(file).map { [$0] } ?? missing(beside: file, in: sets))))
        }
        return picks.sorted { $0.index < $1.index }.map(\.pick)

        /// run2.mib, for a run3.mib whose run.hdr is in the folder with it: the first number its save lacks. Nil where that would not help.
        func before(_ file: File) -> String? {
            guard inFolder, let set = sets.first(where: { $0.numbered == file.ext && $0.numbering != .underscoreDigit }), let stem = file.stem.withoutNumber
            else { return nil }
            let key = Key(folder: file.folder, stem: stem)
            let gap = gaps[key] ?? firstGap(key, set)
            gaps[key] = gap
            guard let own = Int(file.stem.dropFirst(stem.count)), gap > 0, gap < own, own < ownHeaders[key] ?? .max else { return nil }
            return "\(file.name.prefix(stem.count))\(gap)\(file.name.suffix(file.ext.count + 1))"
        }

        /// The first number that is not there; 0 where the save has no header, or that is run.mib's alone.
        func firstGap(_ key: Key, _ set: LibraryFileSet) -> Int {
            guard has(set, header: key.stem, in: key.folder) else { return 0 }
            func isThere(_ stem: String) -> Bool { index[Key(folder: key.folder, stem: stem)]?.contains { $0.ext == set.numbered } == true }
            var number = 1
            while isThere("\(key.stem)\(number)") { number += 1 }
            return number == 1 && isThere(key.stem) ? 0 : number
        }

        func has(_ set: LibraryFileSet, header stem: String, in folder: String) -> Bool {
            index[Key(folder: folder, stem: stem)]?.contains { set.isHeader($0.ext) } == true
        }

        func add(_ set: LibraryFileSet, _ own: [File], with shared: [File] = []) {
            let members = own + shared
            let sorted = members.sorted { a, b in
                let (first, second) = (set.rank(a), set.rank(b))
                return first == second ? a.name.compare(b.name, options: [.numeric, .caseInsensitive]) == .orderedAscending : first < second
            }
            guard let lead = sorted.first else { return }
            taken.formUnion(own.map(\.index))
            used.formUnion(shared.filter { !inFolder || !set.alone.contains($0.ext) }.map(\.index))
            let there = Set(members.map(\.ext))
            let needed = (set.needs[lead.ext] ?? []).filter { !there.contains($0) }
            picks.append((own.map(\.index).min() ?? lead.index,
                          LibraryPick(url: lead.url, partners: sorted.dropFirst().map(\.url), missing: names(of: needed, beside: lead, in: set))))
        }
    }

    /// The names a file on its own cannot be read without.
    private static func missing(beside file: File, in sets: [LibraryFileSet]) -> [String] {
        for set in sets {
            if let needs = set.needs[file.ext], !needs.isEmpty { return names(of: needs, beside: file, in: set) }
            if set.leads.contains(file.ext), !set.beside.isEmpty { return set.beside }
        }
        return []
    }

    /// The missing files by name; by their kind where the name can't be told from here (`default17.mib` belongs to `default.hdr`, or to
    /// `default17.hdr`).
    private static func names(of extensions: [String], beside file: File, in set: LibraryFileSet) -> [String] {
        extensions.map { other in
            if other == set.numbered { return "its .\(other) files" }
            if file.ext == set.numbered, file.stem.last?.isNumber == true { return "its .\(other) file" }
            return file.sibling(other)
        }
    }

    private struct Key: Hashable { let folder: String, stem: String }

    fileprivate struct File {
        let url: URL, index: Int, path: String, folder: String, name: String, stem: String, ext: String

        init(url: URL, index: Int) {
            self.url = url
            self.index = index
            path = LibraryPath.plain(url.standardizedFileURL.path)
            folder = LibraryPath.folder(of: path)
            name = LibraryPath.name(path)
            ext = url.pathExtension.lowercased()
            stem = (ext.isEmpty ? name : String(name.dropLast(ext.count + 1))).lowercased()
        }

        /// The name of the file beside this one with another extension, in upper case where this one's is.
        func sibling(_ other: String) -> String {
            let own = name.suffix(ext.count)
            let isUpper = !ext.isEmpty && own == own.uppercased() && own != own.lowercased()
            return name.dropLast(ext.count) + (isUpper ? other.uppercased() : other)
        }
    }
}

private nonisolated extension LibraryFileSet {
    /// The files of a numbered set that carry the plain name.
    func isHeader(_ ext: String) -> Bool { numbered != nil && ext != numbered && (leads + others).contains(ext) }

    func rank(_ file: LibraryGrouping.File) -> Int { (leads + others).firstIndex(of: file.ext) ?? Int.max }
}

private nonisolated extension [LibraryGrouping.File] {
    /// default1, default2, default3 of "default", up to the first number that is not there.
    func countedFromOne(after stem: String) -> [LibraryGrouping.File] {
        let numbers = Dictionary(map { ($0.stem.dropFirst(stem.count), $0) }, uniquingKeysWith: { first, _ in first })
        var run: [LibraryGrouping.File] = []
        while let next = numbers["\(run.count + 1)"] { run.append(next) }
        return run
    }
}

private nonisolated extension String {
    /// "scan_1" is of "scan"; "scan1" and "scan_12" are of nothing.
    var withoutUnderscoreDigit: String? {
        guard let last, last.isASCII, last.isNumber, dropLast().last == "_", count > 2 else { return nil }
        return String(dropLast(2))
    }

    /// "default17" is of "default"; "default017", "17" and "default" are of nothing.
    var withoutNumber: String? {
        let number = reversed().prefix { $0.isASCII && $0.isNumber }
        guard let first = number.last, first != "0", number.count < count else { return nil }
        return String(dropLast(number.count))
    }
}
