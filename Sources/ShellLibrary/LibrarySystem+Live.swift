//
//  LibrarySystem+Live.swift
//  Role: the system's own answers (Foundation on macOS and iPadOS). Not compiled where Foundation has no bookmarks (Linux, where the
//        logic's tests run).
//
//        The two systems differ in one thing. macOS makes a scoped bookmark only when asked (`.withSecurityScope`), and refuses a writable
//        one for a file the app may only read. On iPadOS the options do not exist: a bookmark made while the scope is held carries it,
//        and resolving one begins the scope by itself unless told not to (`.withoutImplicitStartAccessing`); it is told not to, so that
//        every scope is begun and ended by `LibraryScopes` and none is left open.
//

#if canImport(Darwin)
import Foundation

public nonisolated extension LibrarySystem {
    static let live = LibrarySystem(
        makeBookmark: { url in
            #if os(macOS)
            do {
                return try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
            } catch {
                return try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                                            includingResourceValuesForKeys: nil, relativeTo: nil)
            }
            #else
            return try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            #endif
        },
        resolve: { data in
            var isStale = false
            #if os(macOS)
            let options: URL.BookmarkResolutionOptions = [.withSecurityScope, .withoutUI, .withoutMounting]
            #else
            let options: URL.BookmarkResolutionOptions = [.withoutUI, .withoutMounting, .withoutImplicitStartAccessing]
            #endif
            let url = try URL(resolvingBookmarkData: data, options: options, relativeTo: nil, bookmarkDataIsStale: &isStale)
            return (url, isStale)
        },
        begin: { $0.startAccessingSecurityScopedResource() },
        end: { $0.stopAccessingSecurityScopedResource() },
        isReadable: { url in
            // Opened, not asked about: the sandbox lets an app see that a file is there and still refuses to open it.
            let descriptor = open(url.path(percentEncoded: false), O_RDONLY)
            guard descriptor >= 0 else { return false }
            close(descriptor)
            return true
        },
        facts: { try facts(of: $0) },
        contents: { folder in
            // Coordinated: a folder of another service (iCloud Drive, a server) is fetched by its provider before it is listed.
            var listed: Result<[(url: URL, facts: LibraryFacts)], any Error> = .success([])
            var refusal: NSError?
            NSFileCoordinator().coordinate(readingItemAt: folder, options: [.withoutChanges], error: &refusal) { folder in
                listed = Result {
                    try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
                        .compactMap { url in (try? facts(of: url)).map { (url: url, facts: $0) } }
                }
            }
            if let refusal { throw refusal }
            return try listed.get()
        },
        download: { try await fetch($0) },
        freeSpace: { url in
            // The file itself first: an iPad opens a picked file to the app and not its folder. Then this device, where downloads go.
            for place in [url, URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)] {
                if let free = try? place.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
                   free > 0 { return free }
            }
            return nil
        },
        isConnected: { FileManager.default.fileExists(atPath: "/Volumes/\($0)") })

    private static var keys: Set<URLResourceKey> {
        [.isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey, .ubiquitousItemDownloadingStatusKey]
    }

    private static func facts(of url: URL) throws -> LibraryFacts {
        var url = url
        url.removeAllCachedResourceValues()   // a download that has just ended must not read as still missing
        let values = try url.resourceValues(forKeys: keys)
        let isFolder = values.isDirectory == true && values.isPackage != true
        // The status alone: a file of another service than iCloud may have one too.
        let isElsewhere = values.ubiquitousItemDownloadingStatus == .notDownloaded
        return LibraryFacts(isFolder: isFolder, bytes: isFolder ? nil : values.fileSize.map(Int64.init), modified: values.contentModificationDate,
                            isElsewhere: isElsewhere)
    }

    /// A coordinated read makes the file's provider fetch it, iCloud and every other service alike, and returns when it is there.
    /// Nothing is read here. `cancel()` is the one call a coordinator takes from another thread.
    private static func fetch(_ url: URL) async throws {
        let coordinator = Coordinator()
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                coordinator.value.coordinate(with: [.readingIntent(with: url, options: .withoutChanges)], queue: OperationQueue()) { error in
                    if let error {
                        let cancelled = (error as? CocoaError)?.code == .userCancelled
                        continuation.resume(throwing: cancelled ? CancellationError() : error)
                    } else {
                        continuation.resume()
                    }
                }
            }
        } onCancel: {
            coordinator.value.cancel()
        }
    }

    private final class Coordinator: @unchecked Sendable { let value = NSFileCoordinator() }
}
#endif
