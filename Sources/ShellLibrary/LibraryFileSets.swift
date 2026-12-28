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
    /// For a picked extension, the files it cannot be read without, each as the extensions it may have.
    public var needs: [String: [[String]]]
    /// The lead names its other file inside itself, so the two may have different names (EMPAD: `acquisition_1.xml`, `scan_x256_y256.raw`).
    /// They are one measurement where one of each is left over; else the app reads the name and asks for the folder (`LibraryNeedsFolder`).
    public var namesOthersItself: Bool
    /// The extension whose files may carry a number after the shared name: `default1.mib` to `default64.mib` beside `default.hdr`,
    /// `map_1.ser` beside `map.emi`.
    public var numbered: String?
    /// Files of a fixed name that lie beside the lead (`Setting.txt` of a NORDIF scan).
    public var beside: [String]

    public init(leads: [String], others: [String] = [], needs: [String: [[String]]] = [:], numbered: String? = nil, beside: [String] = [],
                namesOthersItself: Bool = false) {
        self.leads = leads
        self.others = others
        self.needs = needs
        self.numbered = numbered
        self.beside = beside
        self.namesOthersItself = namesOthersItself
    }

    /// 4DSTEM Studio's: Merlin, and an EMPAD scan with its header.
    public static let fourDSTEMStudio: [LibraryFileSet] = [
        LibraryFileSet(leads: ["mib"], others: ["hdr"], needs: ["mib": [["hdr"]], "hdr": [["mib"]]], numbered: "mib"),
        LibraryFileSet(leads: ["xml"], others: ["raw"], namesOthersItself: true),
    ]

    /// Electron Microscopy Studio's: EDAX and Oxford EBSD, EDAX EDS maps and lines, TIA, NORDIF.
    public static let electronMicroscopyStudio: [LibraryFileSet] = [
        LibraryFileSet(leads: ["up1", "up2"], others: ["ang"], needs: ["ang": [["up1", "up2"]]]),
        LibraryFileSet(leads: ["ebsp"], others: ["ctf"], needs: ["ctf": [["ebsp"]]]),
        LibraryFileSet(leads: ["spd"], others: ["spc", "ipr"], needs: ["spd": [["spc"]]]),
        LibraryFileSet(leads: ["lsd"], others: ["spc", "csv"], needs: ["lsd": [["spc"]]]),
        LibraryFileSet(leads: ["emi"], others: ["ser"], needs: ["emi": [["ser"]]], numbered: "ser"),
        LibraryFileSet(leads: ["dat"], beside: ["Setting.txt"]),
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
    public static func picks(from urls: [URL], sets: [LibraryFileSet]) -> [LibraryPick] {
        var seen = Set<String>()
        let files = urls.enumerated().map { File(url: $1, index: $0) }.filter { seen.insert($0.path).inserted }
        /// In a measurement as its lead or one of its numbered files, and in no other.
        var taken = Set<Int>()
        /// Read with a lead, perhaps with several; no measurement of its own.
        var used = Set<Int>()
        var picks: [(index: Int, pick: LibraryPick)] = []

        let index = Dictionary(grouping: files, by: { Key(folder: $0.folder, stem: $0.stem) })
        for set in sets {
            // The header of a numbered set takes its numbered files first; one with a header of its own name stays with that one.
            if let numbered = set.numbered {
                let headers = files.filter { set.isHeader($0.ext) && !taken.contains($0.index) }
                let stems = Set(headers.map { Key(folder: $0.folder, stem: $0.stem) }.filter { key in
                    // scan_1.hdr beside scan_1.mib is a pair, and scan_12.mib is another scan.
                    key.stem.last?.isNumber != true || index[key]?.contains { $0.ext == numbered } != true
                })
                var members: [Key: [File]] = [:]
                for file in files where file.ext == numbered && !taken.contains(file.index) {
                    let own = Key(folder: file.folder, stem: file.stem)
                    guard index[own]?.contains(where: { set.isHeader($0.ext) }) != true else { continue }
                    if let key = file.stem.withoutNumber.lazy.map({ Key(folder: file.folder, stem: $0) }).first(where: stems.contains) {
                        members[key, default: []].append(file)
                    }
                }
                for header in headers where !taken.contains(header.index) {
                    let key = Key(folder: header.folder, stem: header.stem)
                    guard let members = members[key] else { continue }
                    add(set, [header] + (index[key] ?? []).filter { $0.ext == numbered && !taken.contains($0.index) } + members)
                }
            }
            let beside = set.beside.isEmpty ? [:] : Dictionary(grouping: files.filter { file in
                set.beside.contains { $0.lowercased() == file.name.lowercased() }
            }, by: \.folder)
            for file in files where set.leads.contains(file.ext) && !taken.contains(file.index) {
                let same = (index[Key(folder: file.folder, stem: file.stem)] ?? []).filter { !taken.contains($0.index) && set.others.contains($0.ext) }
                let named = (beside[file.folder] ?? []).filter { $0.index != file.index }
                // A lead on its own is left for a later set that knows more of it.
                if !same.isEmpty || !named.isEmpty { add(set, [file], with: same + named) }
            }
            if set.namesOthersItself {
                let left = Dictionary(grouping: files.filter { !taken.contains($0.index) && !used.contains($0.index) && (set.leads + set.others).contains($0.ext) }, by: \.folder)
                for pair in left.values where pair.count == 2 {
                    if let lead = pair.first(where: { set.leads.contains($0.ext) }), let other = pair.first(where: { set.others.contains($0.ext) }) {
                        add(set, [lead], with: [other])
                    }
                }
            }
        }
        for file in files where !taken.contains(file.index) && !used.contains(file.index) {
            picks.append((file.index, LibraryPick(url: file.url, missing: missing(beside: file, in: sets))))
        }
        return picks.sorted { $0.index < $1.index }.map(\.pick)

        func add(_ set: LibraryFileSet, _ own: [File], with shared: [File] = []) {
            let members = own + shared
            let sorted = members.sorted { a, b in
                let (first, second) = (set.rank(a), set.rank(b))
                return first == second ? a.name.compare(b.name, options: [.numeric, .caseInsensitive]) == .orderedAscending : first < second
            }
            guard let lead = sorted.first else { return }
            taken.formUnion(own.map(\.index))
            used.formUnion(shared.map(\.index))
            let there = Set(members.map(\.ext))
            let needed = (set.needs[lead.ext] ?? []).filter { there.isDisjoint(with: $0) }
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
    private static func names(of needs: [[String]], beside file: File, in set: LibraryFileSet) -> [String] {
        needs.map { others in
            others.map { other in
                if other == set.numbered { return "its .\(other) files" }
                if file.ext == set.numbered, file.stem.last?.isNumber == true { return "its .\(other) file" }
                return file.sibling(other)
            }.joined(separator: " or ")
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

private nonisolated extension String {
    /// The names this one is a numbered file of, shortest first: "default_17" is of "default", "20281" of "2", "20", "202" and "2028".
    var withoutNumber: [String] {
        let digits = reversed().prefix(while: \.isNumber).count
        guard digits > 0 else { return [] }
        let base = dropLast(digits)
        var names = (digits > 1 || !base.isEmpty) ? (0..<digits).map { String(prefix(base.count + $0)) } : []
        if base.last == "_" || base.last == "-" { names[0] = String(base.dropLast()) }
        return names.filter { !$0.isEmpty }
    }
}
