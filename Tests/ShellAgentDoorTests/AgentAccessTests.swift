//
//  AgentAccessTests.swift
//  Named access (EMSuiteUI#306): what each scope may do, when it ends, whose job is whose, what the preferences and the file hold,
//  and that the token of before stays good.
//

#if os(macOS)
import AppKit
#else
import UIKit
#endif
import Foundation
import XCTest
@testable import ShellAgentDoor

private final class TestClock {
    var time = Date(timeIntervalSinceReferenceDate: 800_000_000)
}

/// Stands in for an app's window: a run goes on until the test ends it.
private final class Bench {
    var started = 0
    var stops = 0
    var done = false
}

nonisolated final class AgentAccessTests: XCTestCase {

    private static let port: UInt16 = 5000

    @MainActor private func suite() throws -> (name: String, defaults: UserDefaults) {
        let name = "AgentAccessTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        return (name, defaults)
    }

    @MainActor private func door(_ defaults: UserDefaults, bench: Bench? = nil, clock: TestClock = TestClock()) -> AgentDoor {
        let door = AgentDoor(appName: "TestApp", appVersion: "1.0", preferredPort: 0, defaults: defaults)
        door.now = { clock.time }
        door.register([
            AgentTool(name: "get_fit", title: "Fit result", summary: "The fit.", input: .noWindow) { _ in .json(["chi": 1.5]) },
            AgentTool(name: "run_fit", title: "Fit", summary: "Fits.", input: .window, acts: true) { call in
                (call.window?.state as? Bench)?.started += 1
                return .json(["started": true])
            },
        ])
        if let bench { door.enroll(bench) { [:] } }
        door.runsAllowed = true
        door.jobPollInterval = .milliseconds(2)
        door.jobHost = AgentJobHost(stepState: { window, _ in
            (window.state as? Bench)?.done ?? true ? .finished() : .running(progress: nil)
        }, stop: { window in (window.state as? Bench)?.stops += 1 })
        return door
    }

    private func request(_ path: String, secret: String, method: String = "GET", body: Data = Data()) -> AgentHTTPRequest {
        AgentHTTPRequest(method: method, path: path, query: [:],
                         headers: ["host": "127.0.0.1:\(Self.port)", "authorization": "Bearer \(secret)"], body: body)
    }

    private func object(_ data: Data) throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// A tool call through the gate: whether it was refused, its JSON, its words.
    @MainActor private func call(
        _ door: AgentDoor, _ secret: String, _ name: String, _ arguments: [String: Any] = [:]
    ) throws -> (refused: Bool, json: [String: Any], words: String) {
        let message: [String: Any] = ["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": name, "arguments": arguments]]
        let body = try JSONSerialization.data(withJSONObject: message)
        let response = door.answer(request("/mcp", secret: secret, method: "POST", body: body), port: Self.port)
        XCTAssertEqual(response.status, 200, String(decoding: response.body, as: UTF8.self))
        let result = try XCTUnwrap(try object(response.body)["result"] as? [String: Any])
        let words = ((result["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
        return (result["isError"] as? Bool ?? false, result["structuredContent"] as? [String: Any] ?? [:], words)
    }

    /// `/v1` with this key: the status, and the refusal's words.
    @MainActor private func knock(_ door: AgentDoor, _ secret: String) throws -> (status: Int, words: String) {
        let response = door.answer(request("/v1", secret: secret), port: Self.port)
        return (response.status, try object(response.body)["error"] as? String ?? "")
    }

    @MainActor private func startJob(_ door: AgentDoor, _ secret: String) throws -> String {
        let started = try call(door, secret, "run_steps", ["steps": [["tool": "run_fit"], ["tool": "run_fit"]]])
        XCTAssertFalse(started.refused, started.words)
        return try XCTUnwrap(started.json["job_id"] as? String)
    }

    /// Waits until `condition` holds.
    @MainActor private func wait(_ what: String, until condition: () -> Bool) async throws {
        for _ in 0..<2000 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(2))
        }
        XCTFail("\(what) did not happen in time")
    }

    // MARK: The token of before

    /// An update finds the preferences of the version before: the token alone.
    /// Red under: a token made anew, one that needs an entry in the list, or a list that hides it.
    @MainActor func testATokenFromBeforeTheUpdateStaysGood() async throws {
        let (_, defaults) = try suite()
        let old = String(repeating: "ab", count: 32)
        defaults.set(old, forKey: AgentDoor.tokenKey)
        let bench = Bench()
        bench.done = true
        let door = door(defaults, bench: bench)
        XCTAssertEqual(door.token, old)
        XCTAssertTrue(door.tokenHandedOut, "someone may hold it, so it is listed")
        XCTAssertTrue(door.accesses.isEmpty)
        XCTAssertEqual(try knock(door, old).status, 200)
        XCTAssertFalse(try call(door, old, "run_fit").refused)
        let id = try startJob(door, old)
        try await wait("the job") { door.jobs.first { $0.id == id }?.state == .finished }
        XCTAssertEqual(bench.started, 3, "a call and a job of two steps")

        door.makeNewToken()
        XCTAssertFalse(door.tokenHandedOut)
        let refused = try knock(door, old)
        XCTAssertEqual(refused.status, 401)
        XCTAssertTrue(refused.words.contains("Missing or wrong token"))
    }

    /// A token nobody was given is not listed, and stays unlisted after a relaunch; its first copy or use lists it.
    @MainActor func testANewTokenIsListedOnceItIsHandedOut() throws {
        let (_, defaults) = try suite()
        XCTAssertFalse(self.door(defaults).tokenHandedOut)
        let door = self.door(defaults)
        XCTAssertFalse(door.tokenHandedOut)
        XCTAssertEqual(try knock(door, door.token).status, 200)
        XCTAssertTrue(door.tokenHandedOut)
        XCTAssertNotNil(door.tokenLastUsed)
        let again = self.door(defaults)
        XCTAssertTrue(again.tokenHandedOut)
        XCTAssertEqual(again.tokenLastUsed, door.tokenLastUsed)
    }

    // MARK: Scope

    @MainActor func testLookOnlyLooksAndRunsNothing() throws {
        let (_, defaults) = try suite()
        let bench = Bench()
        bench.done = true
        let door = door(defaults, bench: bench)
        let look = door.createAccess(name: "Reader", scope: .look).secret
        XCTAssertFalse(try call(door, look, "get_fit").refused)
        XCTAssertFalse(try call(door, look, "list_windows").refused)
        for name in ["run_fit", "run_steps", "cancel_job"] {
            let answer = try call(door, look, name, name == "run_steps" ? ["steps": [["tool": "get_fit"]]] : [:])
            XCTAssertTrue(answer.refused, name)
            XCTAssertTrue(answer.words.contains("look but not run"), answer.words)
        }
        XCTAssertEqual(bench.started, 0)
        XCTAssertTrue(door.jobs.isEmpty)
        let index = try object(door.answer(request("/v1", secret: look), port: Self.port).body)
        XCTAssertEqual(index["access"] as? String, "read-only")
    }

    /// The switch stays the limit for every access.
    @MainActor func testLookAndRunNeedsTheSwitchToo() throws {
        let (_, defaults) = try suite()
        let bench = Bench()
        let door = door(defaults, bench: bench)
        let run = door.createAccess(name: "Runner", scope: .lookAndRun).secret
        XCTAssertFalse(try call(door, run, "run_fit").refused)
        door.runsAllowed = false
        let refused = try call(door, run, "run_fit")
        XCTAssertTrue(refused.refused && refused.words.contains("Let agents run analyses"), refused.words)
        XCTAssertFalse(try call(door, run, "get_fit").refused)
        XCTAssertEqual(bench.started, 1)
    }

    // MARK: The end

    @MainActor func testAnExpiredOrRevokedAccessIsToldWhichAndAWrongKeyIsNot() throws {
        let (_, defaults) = try suite()
        let clock = TestClock()
        let door = door(defaults, clock: clock)
        let week = door.createAccess(name: "Week", scope: .look, lifetime: .week)
        let month = door.createAccess(name: "Month", scope: .look)
        XCTAssertEqual(month.access.expires.timeIntervalSince(month.access.created), 30 * 86_400)

        clock.time += 7 * 86_400 - 1
        XCTAssertEqual(try knock(door, week.secret).status, 200)
        clock.time += 1
        let expired = try knock(door, week.secret)
        XCTAssertEqual(expired.status, 401)
        XCTAssertTrue(expired.words.contains("\"Week\" has expired"), expired.words)
        XCTAssertEqual(try knock(door, month.secret).status, 200, "the other one goes on")
        XCTAssertEqual(door.accesses.map(\.name), ["Week", "Month"], "an expired one stays listed until it is removed")

        door.revokeAccess(month.access.id)
        let revoked = try knock(door, month.secret)
        XCTAssertEqual(revoked.status, 401)
        XCTAssertTrue(revoked.words.contains("\"Month\" was revoked"), revoked.words)
        door.revokeAccess(week.access.id)
        XCTAssertTrue(try knock(door, week.secret).words.contains("has expired"), "it had expired before it was removed")
        XCTAssertTrue(door.accesses.isEmpty)

        let wrong = try knock(door, AgentDoor.makeToken())
        XCTAssertEqual(wrong.status, 401)
        XCTAssertTrue(wrong.words.hasPrefix("Missing or wrong token"))
        XCTAssertFalse(wrong.words.contains("Month") || wrong.words.contains("Week"))
        XCTAssertEqual(try knock(door, week.access.secretHash).status, 401, "the kept hash opens nothing")
        XCTAssertEqual(door.requestCount, 2, "a refused request is not counted as answered")

        // A web page is refused as one, whatever key it has.
        let open = door.createAccess(name: "Open", scope: .look).secret
        var page = request("/v1", secret: open)
        page.headers["origin"] = "https://example.com"
        XCTAssertEqual(door.answer(page, port: Self.port).status, 403)
    }

    @MainActor func testARevokedAccessStaysShutWhenTheClockIsSetBack() throws {
        let (_, defaults) = try suite()
        let clock = TestClock()
        let door = door(defaults, clock: clock)
        let day = door.createAccess(name: "Day", scope: .look, lifetime: .day)
        clock.time += 2 * 86_400
        door.revokeAccess(day.access.id)
        clock.time -= 2 * 86_400
        XCTAssertEqual(try knock(door, day.secret).status, 401)
    }

    /// Two copies of the app share the preferences: what one revokes, the other shuts out, and its own writing brings nothing back.
    @MainActor func testASecondCopyOfTheAppSeesTheRevoke() throws {
        let (_, defaults) = try suite()
        let clock = TestClock()
        let first = door(defaults, clock: clock), second = door(defaults, clock: clock)
        let made = first.createAccess(name: "Shared", scope: .look)
        XCTAssertEqual(try knock(second, made.secret).status, 200)
        first.revokeAccess(made.access.id)
        clock.time += 3600
        XCTAssertEqual(try knock(second, made.secret).status, 401)
        _ = second.createAccess(name: "Other", scope: .look)
        XCTAssertEqual(try knock(first, made.secret).status, 401)
    }

    /// Only the person's acts write the list, so a use noted by one copy cannot undo a revoke the other is just writing.
    @MainActor func testAUseDoesNotWriteTheList() throws {
        let (_, defaults) = try suite()
        let door = door(defaults)
        let made = door.createAccess(name: "Reader", scope: .look)
        let list = defaults.data(forKey: AgentDoor.accessesKey)
        XCTAssertEqual(try knock(door, made.secret).status, 200)
        XCTAssertNotNil(door.accesses.first?.lastUsed)
        XCTAssertEqual(defaults.data(forKey: AgentDoor.accessesKey), list)
        XCTAssertNotNil(self.door(defaults).accesses.first?.lastUsed, "kept all the same")
    }

    /// Once seen expired, an access stays shut when the clock is set back, after a relaunch too.
    @MainActor func testAnExpiredAccessStaysShutWhenTheClockIsSetBack() throws {
        let (_, defaults) = try suite()
        let clock = TestClock()
        let door = door(defaults, clock: clock)
        let day = door.createAccess(name: "Day", scope: .look, lifetime: .day)
        let week = door.createAccess(name: "Week", scope: .look, lifetime: .week)
        clock.time += 2 * 86_400
        XCTAssertEqual(try knock(door, week.secret).status, 200, "any request notes what has expired")
        clock.time -= 2 * 86_400
        for one in [door, self.door(defaults, clock: clock)] {
            let refused = try knock(one, day.secret)
            XCTAssertEqual(refused.status, 401)
            XCTAssertTrue(refused.words.contains("has expired"), refused.words)
            XCTAssertEqual(try knock(one, week.secret).status, 200)
        }
        XCTAssertEqual(door.accesses.first?.standing(at: clock.time), .expired, "and the list says so")
    }

    /// A new token made in a second copy of the app shuts the old one out of the first, and ends its job there.
    @MainActor func testASecondCopyOfTheAppSeesTheNewToken() async throws {
        let (_, defaults) = try suite()
        let bench = Bench()
        let first = door(defaults, bench: bench), second = door(defaults)
        let old = first.token
        XCTAssertEqual(second.token, old)
        _ = try startJob(first, old)
        try await wait("the first step") { bench.started == 1 && first.jobs[0].steps[0].answer != nil }
        second.makeNewToken()
        try await wait("the end") { first.jobs[0].state != .running }
        XCTAssertEqual(first.jobs[0].state, .cancelled)
        XCTAssertEqual(bench.started, 1)
        XCTAssertEqual(bench.stops, 1)
        XCTAssertEqual(try knock(first, old).status, 401)
        XCTAssertEqual(try knock(first, second.token).status, 200)
    }

    @MainActor func testTheOldestRevokedAccessesAreForgotten() throws {
        let (_, defaults) = try suite()
        let clock = TestClock()
        let door = door(defaults, clock: clock)
        let kept = door.createAccess(name: "Kept", scope: .look)
        var made: [String] = []
        for index in 0...AgentDoor.keptRevoked {
            let one = door.createAccess(name: "\(index)", scope: .look)
            made.append(one.secret)
            clock.time += 1
            door.revokeAccess(one.access.id)
        }
        XCTAssertEqual(door.allAccesses.count, AgentDoor.keptRevoked + 1)
        XCTAssertTrue(try knock(door, made[0]).words.hasPrefix("Missing or wrong token"))
        XCTAssertTrue(try knock(door, made[1]).words.contains("was revoked"))
        XCTAssertEqual(try knock(door, kept.secret).status, 200)
    }

    // MARK: Jobs

    @MainActor func testRevokingEndsThatAccesssJobAndNoOther() async throws {
        let (_, defaults) = try suite()
        let bench = Bench()
        let door = door(defaults, bench: bench)
        let run = door.createAccess(name: "Runner", scope: .lookAndRun)
        let other = door.createAccess(name: "Other", scope: .lookAndRun)
        let id = try startJob(door, run.secret)
        try await wait("the first step") { bench.started == 1 && door.jobs[0].steps[0].answer != nil }
        door.revokeAccess(other.access.id)
        door.makeNewToken()
        XCTAssertEqual(door.jobs[0].state, .running, "someone else's end is not this job's")
        XCTAssertEqual(try call(door, run.secret, "get_job", ["job_id": id]).json["state"] as? String, "running")
        door.revokeAccess(run.access.id)
        XCTAssertEqual(door.jobs[0].state, .cancelled)
        XCTAssertEqual(bench.stops, 1)
        bench.done = true
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(bench.started, 1, "no step runs after the revoke")
    }

    @MainActor func testAJobEndsWhenItsAccessExpires() async throws {
        let (_, defaults) = try suite()
        let bench = Bench()
        let clock = TestClock()
        let door = door(defaults, bench: bench, clock: clock)
        let run = door.createAccess(name: "Runner", scope: .lookAndRun, lifetime: .day)
        _ = try startJob(door, run.secret)
        try await wait("the first step") { bench.started == 1 && door.jobs[0].steps[0].answer != nil }
        clock.time += 86_400
        try await wait("the end") { door.jobs[0].state != .running }
        XCTAssertEqual(door.jobs[0].state, .cancelled)
        XCTAssertTrue(door.jobs[0].message?.contains("has expired") ?? false)
        XCTAssertEqual(bench.started, 1)
        XCTAssertEqual(bench.stops, 1)
    }

    @MainActor func testAJobIsItsStartersOnly() async throws {
        let (_, defaults) = try suite()
        let bench = Bench()
        let door = door(defaults, bench: bench)
        let run = door.createAccess(name: "Runner", scope: .lookAndRun).secret
        let other = door.createAccess(name: "Other", scope: .lookAndRun).secret
        let id = try startJob(door, run)
        try await wait("the first step") { bench.started == 1 }
        for secret in [other, door.token] {
            for tool in ["get_job", "cancel_job"] {
                let answer = try call(door, secret, tool, ["job_id": id])
                XCTAssertTrue(answer.refused && answer.words.contains("No job \(id)"), answer.words)
            }
            let busy = try call(door, secret, "run_steps", ["steps": [["tool": "run_fit"]]])
            XCTAssertTrue(busy.refused && busy.words.contains("Another agent's job") && !busy.words.contains(id), busy.words)
        }
        XCTAssertEqual(try call(door, run, "cancel_job", ["job_id": id]).json["state"] as? String, "cancelled")
        XCTAssertEqual(bench.stops, 1)
    }

    // MARK: What is kept and handed over

    @MainActor func testThePreferencesHoldNoKey() throws {
        let (name, defaults) = try suite()
        let door = door(defaults)
        let made = door.createAccess(name: " Reader\n", scope: .lookAndRun, lifetime: .quarter)
        XCTAssertEqual(made.access.name, "Reader")
        XCTAssertTrue(AgentDoor.isToken(made.secret), "the desktop extension takes a key of the token's shape")
        XCTAssertEqual(try knock(door, made.secret).status, 200)
        let kept = try XCTUnwrap(UserDefaults.standard.persistentDomain(forName: name))
        XCTAssertNotNil(kept[AgentDoor.accessesKey])
        for (key, value) in kept {
            let text = (value as? Data).map { String(decoding: $0, as: UTF8.self) } ?? "\(value)"
            XCTAssertFalse(text.contains(made.secret), key)
        }
        XCTAssertEqual(made.access.secretHash, AgentAccess.hash(made.secret))
        XCTAssertEqual(AgentAccess.hash("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")

        let again = self.door(defaults)
        XCTAssertEqual(again.accesses.map(\.id), [made.access.id])
        XCTAssertNotNil(again.accesses.first?.lastUsed)
        XCTAssertEqual(try knock(again, made.secret).status, 200, "good after a relaunch")
    }

    @MainActor func testTheConfigurationFileHoldsTheAddressAndTheKeyForItsOwnerOnly() throws {
        let secret = AgentDoor.makeToken()
        let data = try XCTUnwrap(AgentDoor.mcpConfiguration(serverName: "testapp", url: "http://127.0.0.1:5000/mcp", secret: secret))
        let servers = try XCTUnwrap(try object(data)["mcpServers"] as? [String: Any])
        let server = try XCTUnwrap(servers["testapp"] as? [String: Any])
        XCTAssertEqual(servers.count, 1)
        XCTAssertEqual(server["type"] as? String, "http")
        XCTAssertEqual(server["url"] as? String, "http://127.0.0.1:5000/mcp")
        XCTAssertEqual(server["headers"] as? [String: String], ["Authorization": "Bearer \(secret)"])

        // Over an older, longer file everyone could read, too.
        let url = FileManager.default.temporaryDirectory.appending(path: "agent access \(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data(repeating: 32, count: 5000).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path(percentEncoded: false))
        // Whether the disk honours owners is the runner's affair, so the answer is not asserted; the mode is.
        _ = try AgentKeyFile.write(data, to: url)
        XCTAssertEqual(try Data(contentsOf: url), data)
        let mode = try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
        XCTAssertThrowsError(try AgentKeyFile.write(data, to: url.appending(path: "nowhere.json")))

        XCTAssertEqual(try Data(contentsOf: url), data)

        let (_, defaults) = try suite()
        XCTAssertNil(door(defaults).mcpConfiguration(secret: secret), "a door that is not open has no address")
    }

    /// A save that fails leaves what was there, and a link is not written through.
    @MainActor func testAFailedSaveLosesNothing() throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appending(path: "agent access \(UUID().uuidString)")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let path = folder.path(percentEncoded: false)
        defer {
            try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
            try? files.removeItem(at: folder)
        }
        let new = Data("new".utf8), old = Data("old".utf8)
        let first = folder.appending(path: "first.json")
        XCTAssertNoThrow(try AgentKeyFile.write(new, to: first), "where there was none")
        XCTAssertEqual(try Data(contentsOf: first), new)

        let other = folder.appending(path: "other.json"), link = folder.appending(path: "link.json")
        try old.write(to: other)
        try files.createSymbolicLink(at: link, withDestinationURL: other)
        XCTAssertThrowsError(try AgentKeyFile.write(new, to: link))
        XCTAssertEqual(try Data(contentsOf: other), old)

        // A folder that takes no new file: refused, or replaced whole, never left empty.
        try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: path)
        let saved = (try? AgentKeyFile.write(new, to: other)) != nil
        XCTAssertEqual(try Data(contentsOf: other), saved ? new : old)
        XCTAssertEqual(try files.contentsOfDirectory(atPath: path).sorted(), ["first.json", "link.json", "other.json"], "nothing left behind")
    }

    #if os(macOS)
    @MainActor func testACopiedCommandIsMarkedConcealed() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("AgentAccessTests.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        AgentClipboard.copy("claude mcp add", to: pasteboard)
        XCTAssertEqual(pasteboard.string(forType: .string), "claude mcp add")
        XCTAssertTrue(pasteboard.types?.contains(NSPasteboard.PasteboardType(AgentClipboard.concealedType)) ?? false)
    }
    #else
    @MainActor func testACopiedCommandIsMarkedConcealed() {
        let pasteboard = UIPasteboard.withUniqueName()
        defer { UIPasteboard.remove(withName: pasteboard.name) }
        AgentClipboard.copy("claude mcp add", to: pasteboard)
        XCTAssertEqual(pasteboard.string, "claude mcp add")
        XCTAssertTrue(pasteboard.contains(pasteboardTypes: [AgentClipboard.concealedType]))
    }
    #endif

    @MainActor func testTheWordsInSettings() throws {
        let (_, defaults) = try suite()
        let clock = TestClock()
        let access = door(defaults, clock: clock).createAccess(name: "Reader", scope: .look).access
        XCTAssertTrue(access.details(at: clock.time).hasPrefix("Look only \u{00B7} expires "))
        XCTAssertTrue(access.details(at: clock.time).hasSuffix("not used yet"))
        XCTAssertTrue(access.details(at: access.expires).contains("expired "))
        XCTAssertTrue(AgentAccessSection.tokenDetails(lastUsed: nil).contains("does not expire"))
        XCTAssertEqual(AgentAccess.Lifetime.allCases.map(\.words), ["1 day", "7 days", "30 days", "90 days", "1 year"])
        for lists in [false, true] {
            let words = AgentDoorSettingsSection.explanation(appName: "TestApp", canSee: "maps", canRun: "run", lists: lists)
            XCTAssertTrue(words.contains("Whether your agent asks you before each step"), "the door cannot promise what the client does")
            XCTAssertTrue(words.contains("is the agent's own setting"))
            XCTAssertTrue(words.contains("press New Token to shut out a command you gave away"), "without the list, as before")
        }
        // New Token leaves the named accesses alone, so with the list the text names Revoke.
        let listed = AgentDoorSettingsSection.explanation(appName: "TestApp", canSee: "maps", accessList: true)
        XCTAssertTrue(listed.contains("press Revoke in the list below"))
        XCTAssertFalse(listed.contains("New Token"))
        XCTAssertTrue(listed.contains("shared Mac"), "who else reaches the port is said (EMSuite#202)")
    }
}
