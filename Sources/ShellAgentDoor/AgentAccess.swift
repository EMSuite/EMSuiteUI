//
//  AgentAccess.swift
//  Role: Named access for an agent (EMSuiteUI#306): a key of its own with a name, a scope (look only, or look and run) and an end, which
//        the person revokes by itself in Settings > Agents. Beside it stays the door's one token, the connection command's
//        (`AgentDoor.token`): it looks and runs, has no end, and New Token replaces it.
//
//  A key is 32 random bytes as hex, like the token. It is shown once, when it is made; the app's preferences keep its SHA-256 only,
//  so a copy of the preferences opens nothing. (A key this long cannot be guessed from its hash, so no slow hash is needed.) No
//  Keychain: the hash is no secret.
//

import CryptoKit
import Darwin
import Foundation

/// One named access, as the app's preferences keep it.
nonisolated struct AgentAccess: Codable, Equatable, Identifiable, Sendable {
    nonisolated enum Scope: String, Codable, CaseIterable, Sendable {
        case look, lookAndRun

        var words: String {
            switch self {
            case .look: return "Look only"
            case .lookAndRun: return "Look and run"
            }
        }
    }

    /// How long a new access lasts, in days.
    nonisolated enum Lifetime: Int, CaseIterable, Sendable {
        case day = 1, week = 7, month = 30, quarter = 90, year = 365

        var words: String { self == .day ? "1 day" : self == .year ? "1 year" : "\(rawValue) days" }
        var seconds: TimeInterval { TimeInterval(rawValue) * 86_400 }
    }

    nonisolated enum Standing: Equatable, Sendable {
        case active, expired, revoked
    }

    /// Who asks with the connection command's token, where a named access has its `id`.
    static let connectionID = "connection"

    let id: String
    let name: String
    let scope: Scope
    let created: Date
    let expires: Date
    /// SHA-256 of the key, as hex.
    let secretHash: String
    var revoked: Date?
    /// To the minute. This and `seenExpired` are kept beside the list, not in it (`keptAccesses`).
    var lastUsed: Date?
    /// The clock was past `expires` once: shut for good, also when it is set back.
    var seenExpired = false

    private nonisolated enum CodingKeys: String, CodingKey {
        case id, name, scope, created, expires, secretHash, revoked
    }

    static func hash(_ secret: String) -> String {
        SHA256.hash(data: Data(secret.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Whether it may be used. Whichever came first is named; a revoked one stays shut whatever the clock says.
    func standing(at now: Date) -> Standing {
        if seenExpired { return .expired }
        if let revoked { return revoked < expires ? .revoked : .expired }
        return now < expires ? .active : .expired
    }

    /// The row's second line in Settings.
    func details(at now: Date) -> String {
        let day = expires.formatted(date: .abbreviated, time: .omitted)
        return [scope.words, standing(at: now) == .active ? "expires \(day)" : "expired \(day)", Self.lastUsedWords(lastUsed)]
            .joined(separator: " \u{00B7} ")
    }

    static func lastUsedWords(_ lastUsed: Date?) -> String {
        lastUsed.map { "last used \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "not used yet"
    }
}

extension AgentDoor {
    static let accessesKey = "agentDoor.accesses"
    static let lastUsedKey = "agentDoor.accesses.lastUsed"
    static let seenExpiredKey = "agentDoor.accesses.seenExpired"
    /// How many revoked accesses are remembered, so that whoever still holds one is told so; the oldest is forgotten first.
    static let keptRevoked = 20

    /// The accesses Settings lists: every one the person has not revoked, expired ones too.
    var accesses: [AgentAccess] { allAccesses.filter { $0.revoked == nil } }

    /// The list, with what is noted beside it. Only the person's own acts (New Access, Revoke) write the list; a use and an end have keys
    /// of their own, so that a second running copy of the app that notes a use can never undo a revoke.
    static func keptAccesses(in defaults: UserDefaults) -> [AgentAccess] {
        let list = defaults.data(forKey: accessesKey).flatMap { try? JSONDecoder().decode([AgentAccess].self, from: $0) } ?? []
        let used = defaults.dictionary(forKey: lastUsedKey) ?? [:]
        let expired = Set(defaults.stringArray(forKey: seenExpiredKey) ?? [])
        return list.map { access in
            var access = access
            access.lastUsed = used[access.id] as? Date
            access.seenExpired = expired.contains(access.id)
            return access
        }
    }

    /// Makes an access. `secret` is its key, which exists nowhere else: hand it over now.
    func createAccess(name: String, scope: AgentAccess.Scope,
                      lifetime: AgentAccess.Lifetime = .month) -> (access: AgentAccess, secret: String) {
        let secret = Self.makeToken()
        let created = now()
        let access = AgentAccess(id: UUID().uuidString, name: name.trimmingCharacters(in: .whitespacesAndNewlines), scope: scope,
                                 created: created, expires: created.addingTimeInterval(lifetime.seconds),
                                 secretHash: AgentAccess.hash(secret))
        reloadAccesses()
        keep(allAccesses + [access])
        return (access, secret)
    }

    /// Shuts out whoever holds this access and ends its jobs; nobody else notices.
    func revokeAccess(_ id: String, because reason: String = "The person revoked this access.") {
        reloadAccesses()
        guard let index = allAccesses.firstIndex(where: { $0.id == id }), allAccesses[index].revoked == nil else { return }
        var list = allAccesses
        list[index].revoked = now()
        keep(list)
        cancelJobs(of: id, message: reason)
    }

    /// Reads the list again: a second running copy of the app shares it, and what was revoked there is shut here too. What has expired
    /// by now is noted.
    func reloadAccesses() {
        var kept = Self.keptAccesses(in: defaults)
        let time = now()
        let ended = kept.filter { $0.revoked == nil && !$0.seenExpired && $0.expires <= time }.map(\.id)
        if !ended.isEmpty {
            defaults.set((defaults.stringArray(forKey: Self.seenExpiredKey) ?? []) + ended, forKey: Self.seenExpiredKey)
            kept = Self.keptAccesses(in: defaults)
        }
        if kept != allAccesses { allAccesses = kept }
    }

    private func keep(_ list: [AgentAccess]) {
        let revoked = list.filter { $0.revoked != nil }.sorted { ($0.revoked ?? .distantPast) < ($1.revoked ?? .distantPast) }
        let forgotten = Set(revoked.dropLast(Self.keptRevoked).map(\.id))
        allAccesses = list.filter { !forgotten.contains($0.id) }
        guard let data = try? JSONEncoder().encode(allAccesses) else { return }
        defaults.set(data, forKey: Self.accessesKey)
        // The notes on accesses that are gone go too.
        let ids = Set(allAccesses.map(\.id))
        defaults.set((defaults.dictionary(forKey: Self.lastUsedKey) ?? [:]).filter { ids.contains($0.key) }, forKey: Self.lastUsedKey)
        defaults.set((defaults.stringArray(forKey: Self.seenExpiredKey) ?? []).filter { ids.contains($0) }, forKey: Self.seenExpiredKey)
    }

    // MARK: Who asks

    /// Whose request this is (an access's id, or `AgentAccess.connectionID`), or why it gets no answer.
    func admit(_ request: AgentHTTPRequest, port: UInt16) -> Result<String, Refusal> {
        reloadToken()
        guard let refusal = AgentDoorGate.refusal(for: request, token: token, port: port) else {
            noteTokenUse()
            return .success(AgentAccess.connectionID)
        }
        // The token is the gate's last check, so a 401 has passed the others.
        guard refusal.status == 401, let secret = AgentDoorGate.bearerToken(request.headers["authorization"]),
              let access = accessHeld(by: secret) else { return .failure(Refusal(response: refusal)) }
        if let why = whyShut(access.id) { return .failure(Refusal(response: .error(401, why))) }
        noteUse(of: access.id)
        return .success(access.id)
    }

    /// The access `secret` is the key of. Every access is compared, each in constant time.
    private func accessHeld(by secret: String) -> AgentAccess? {
        guard !servesATest else { return nil }   // the test's key is the only one
        reloadAccesses()
        let hash = AgentAccess.hash(secret)
        var found: AgentAccess?
        for access in allAccesses where AgentDoorGate.sameBytes(access.secretHash, hash) { found = access }
        return found
    }

    /// Why an access no longer opens the door, in a sentence for its holder; nil while it does. A job asks before each step.
    func whyShut(_ accessID: String) -> String? {
        guard accessID != AgentAccess.connectionID else {
            reloadToken()   // ends the token's jobs itself when there is a new one
            return nil
        }
        reloadAccesses()
        let renew = "The person can make a new one in \(appName)'s Settings > Agents."
        guard let access = allAccesses.first(where: { $0.id == accessID }) else { return "This access was revoked. \(renew)" }
        switch access.standing(at: now()) {
        case .active: return nil
        case .expired: return "The access \"\(access.name)\" has expired. \(renew)"
        case .revoked: return "The access \"\(access.name)\" was revoked. \(renew)"
        }
    }

    /// Whether an access may run the tools that act. The switch "Let agents run analyses" (`runsAllowed`) is the limit for all.
    func mayRun(_ accessID: String) -> Bool {
        accessID == AgentAccess.connectionID || allAccesses.first { $0.id == accessID }?.scope == .lookAndRun
    }

    private func noteUse(of id: String) {
        guard let index = allAccesses.firstIndex(where: { $0.id == id }), isNews(allAccesses[index].lastUsed) else { return }
        let used = now()
        allAccesses[index].lastUsed = used
        var notes = defaults.dictionary(forKey: Self.lastUsedKey) ?? [:]
        notes[id] = used
        defaults.set(notes, forKey: Self.lastUsedKey)
    }

    /// Whether a use now is worth writing down: once a minute, not at every request.
    func isNews(_ lastUsed: Date?) -> Bool {
        lastUsed.map { abs(now().timeIntervalSince($0)) >= 60 } ?? true
    }

    // MARK: The configuration file

    /// The MCP configuration that connects a client with this key; nil while the door is not open.
    func mcpConfiguration(secret: String) -> Data? {
        mcpURL.flatMap { Self.mcpConfiguration(serverName: serverName, url: $0, secret: secret) }
    }

    /// The `mcpServers` file Claude Code reads (`--mcp-config`, `.mcp.json`; an entry with a `url` needs its `type`). Other clients have
    /// shapes of their own: VS Code `servers`, Codex TOML.
    nonisolated static func mcpConfiguration(serverName: String, url: String, secret: String) -> Data? {
        let server: [String: Any] = ["type": "http", "url": url, "headers": ["Authorization": "Bearer \(secret)"]]
        return try? JSONSerialization.data(withJSONObject: ["mcpServers": [serverName: server]],
                                           options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }
}

/// Writes a file that holds a key.
nonisolated enum AgentKeyFile {
    /// The person picked a link: what it points to is not what they were asked to replace.
    nonisolated struct IsALink: LocalizedError {
        let name: String
        var errorDescription: String? { "\(name) is a link to another file. Save under another name." }
    }

    /// Writes `data` to `url` with mode 600: whole into a new file, which then takes the place of an old one, so that a failure at any
    /// point leaves the old file as it was. The new file lies in the folder macOS gives for replacing this one (same disk, open to a
    /// sandboxed app with the save panel's grant), Apple's documented way. Not tried in a sandboxed build yet; were it refused there,
    /// the save would fail with its reason and nothing would be lost.
    ///
    /// False when the mode does not keep others out: the disk has no permissions or ignores owners (most external ones), or is a server's.
    static func write(_ data: Data, to url: URL) throws -> Bool {
        let files = FileManager.default
        if (try? files.destinationOfSymbolicLink(atPath: url.path(percentEncoded: false))) != nil {
            throw IsALink(name: url.lastPathComponent)
        }
        let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
        defer { try? files.removeItem(at: folder) }
        let new = folder.appending(path: url.lastPathComponent)
        let descriptor = open(new.path(percentEncoded: false), O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try file.write(contentsOf: data)
        try file.close()
        if files.fileExists(atPath: url.path(percentEncoded: false)) {
            _ = try files.replaceItemAt(url, withItemAt: new, options: .usingNewMetadataOnly)
        } else {
            try files.moveItem(at: new, to: url)
        }
        return keepsOthersOut(url.path(percentEncoded: false))
    }

    /// Whether only the owner may open the file, after setting that once more: replacing can carry the old file's mode over.
    private static func keepsOthersOut(_ path: String) -> Bool {
        _ = chmod(path, 0o600)
        var status = stat()
        var disk = statfs()
        guard lstat(path, &status) == 0, status.st_mode & 0o077 == 0, statfs(path, &disk) == 0 else { return false }
        return disk.f_flags & UInt32(MNT_IGNORE_OWNERSHIP) == 0 && disk.f_flags & UInt32(MNT_LOCAL) != 0
    }
}
