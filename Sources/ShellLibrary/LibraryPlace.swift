//
//  LibraryPlace.swift
//  Role: where a file lives, in words a person uses: "iCloud Drive › Scans", "On My iPad › Scans", "Lab SSD › 2026". A file's name alone
//        does not tell two copies apart, and an iPad's real paths are forty characters of numbers. String work on the saved path only: a
//        disk that is not there is never asked about while the library is drawn.
//

import Foundation

public nonisolated enum LibraryPlace {
    public enum Device: Sendable {
        case mac, iPad

        public static var current: Device {
            #if os(iOS)
            .iPad
            #else
            .mac
            #endif
        }

        var ownStorage: String { self == .mac ? "This Mac" : "On My iPad" }
    }

    /// The place of the file at `path` (as stored): where it is kept, then the folders that matter.
    public static func words(for path: String, device: Device = .current) -> String {
        let (root, folders) = parts(of: path, device: device)
        return ([root].compactMap { $0 } + folders.suffix(2)).joined(separator: " › ")
    }

    /// A place for each path whose name another path has too, long enough to tell them apart; nil for a name that is there once.
    public static func labels(for paths: [String], device: Device = .current) -> [String: String] {
        let byName = Dictionary(grouping: Set(paths), by: { LibraryPath.name($0).lowercased() })
        var labels: [String: String] = [:]
        for same in byName.values where same.count > 1 {
            let places = same.map { path in
                let (root, folders) = parts(of: path, device: device)
                return (path: path, root: root, folders: folders)
            }
            let deepest = places.map(\.folders.count).max() ?? 0
            // The fewest folders that tell all of them apart; every folder where only the place above them differs.
            let depth = (0...deepest).first { depth in
                Set(places.map { label($0.root, $0.folders, depth: depth) }).count == places.count
            } ?? deepest
            for place in places {
                let text = label(place.root, place.folders, depth: depth)
                let isShared = places.contains { $0.path != place.path && label($0.root, $0.folders, depth: depth) == text }
                labels[place.path] = isShared || text.isEmpty ? LibraryPath.folder(of: place.path) : text
            }
        }
        return labels
    }

    private static func label(_ root: String?, _ folders: [String], depth: Int) -> String {
        ([root].compactMap { $0 } + folders.suffix(depth)).joined(separator: " › ")
    }

    /// Where the path is kept, and the folders under that; nil for a root this does not know (another app's storage), whose folders
    /// are then cut to the ones with a name a person gave.
    private static func parts(of path: String, device: Device) -> (root: String?, folders: [String]) {
        var parts = path.split(separator: "/").map(String.init)
        if !parts.isEmpty { parts.removeLast() }
        // iCloud Drive, on both: …/Library/Mobile Documents/com~apple~CloudDocs/Scans. An app's own iCloud folder is named by its id.
        if let index = parts.firstIndex(of: "Mobile Documents") {
            var rest = Array(parts.dropFirst(index + 1))
            if let container = rest.first {
                rest.removeFirst()
                if container != "com~apple~CloudDocs" {
                    if rest.first == "Documents" { rest.removeFirst() }
                    if let app = container.split(separator: "~").last { rest.insert(String(app), at: 0) }
                }
            }
            return ("iCloud Drive", rest)
        }
        // Dropbox, OneDrive, Google Drive on the Mac: ~/Library/CloudStorage/Dropbox/Scans.
        if let index = parts.firstIndex(of: "CloudStorage"), index + 1 < parts.count {
            let service = parts[index + 1].split(separator: "-").first.map(String.init) ?? parts[index + 1]
            return (service, Array(parts.dropFirst(index + 2)))
        }
        // A USB disk or a server on the iPad: …/LiveFiles/com.apple.filesystems.userfsd/Lab SSD/2026.
        if let index = parts.firstIndex(of: "LiveFiles"), index + 2 < parts.count {
            return (parts[index + 2], Array(parts.dropFirst(index + 3)))
        }
        if parts.count >= 2, parts[0] == "Volumes" { return (parts[1], Array(parts.dropFirst(2))) }
        // Files kept on the iPad, and other apps' storage: …/AppGroup/<number>/File Provider Storage/Scans.
        if let index = parts.firstIndex(of: "File Provider Storage") {
            return (device == .iPad ? device.ownStorage : nil, Array(parts.dropFirst(index + 1)))
        }
        if parts.first == "~" {
            parts.removeFirst()
            if device == .iPad, parts.first == "Documents" { parts.removeFirst() }
            return (device.ownStorage, parts)
        }
        if device == .mac {
            if parts.count >= 2, parts[0] == "Users" { parts.removeFirst(2) }
            return (device.ownStorage, parts)
        }
        return (nil, parts.filter { UUID(uuidString: $0) == nil }.suffix(1).map { $0 })
    }
}
