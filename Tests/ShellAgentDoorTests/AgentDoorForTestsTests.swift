//
//  AgentDoorForTestsTests.swift
//  The door of the iPad app, which a test that launched the app opens with its own key, in a debug build only. Runs in the iPad Simulator.
//

#if DEBUG && !os(macOS)
import Foundation
import XCTest
@testable import ShellAgentDoor

nonisolated final class AgentDoorForTestsTests: XCTestCase {
    private struct DoorDidNotOpen: Error { let status: String }

    private static let key = String(repeating: "0123456789abcdef", count: 4)

    @MainActor private func makeDoor(port: UInt16 = 0) throws -> AgentDoor {
        let suite = "agent-door-for-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        return AgentDoor(appName: "TestApp", appVersion: "1.0", preferredPort: port, defaults: defaults)
    }

    @MainActor private func waitUntilOpen(_ door: AgentDoor) async throws -> UInt16 {
        for _ in 0..<250 where door.status == .starting || door.status == .off { try await Task.sleep(for: .milliseconds(20)) }
        guard case .listening(let port) = door.status else { throw DoorDidNotOpen(status: "\(door.status)") }
        return port
    }

    @MainActor private func waitUntilReopened(_ door: AgentDoor) async throws -> UInt16 {
        for _ in 0..<250 {
            if case .listening(let port) = door.status { return port }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw DoorDidNotOpen(status: "\(door.status)")
    }

    @MainActor private func answer(on port: UInt16, key: String) async throws -> Int? {
        var request = URLRequest(url: try XCTUnwrap(URL(string: "http://127.0.0.1:\(port)/v1/tools/list_windows")))
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let (_, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        return (response as? HTTPURLResponse)?.statusCode
    }

    /// Red under: a door that opens in every debug build.
    @MainActor func testNobodyAskedSoItStaysShut() throws {
        let door = try makeDoor()
        XCTAssertFalse(door.openForTest(environment: ["PATH": "/usr/bin", AgentDoor.testRunsVariable: "1"]))
        XCTAssertEqual(door.status, .off)
        XCTAssertFalse(door.allowsRuns)
    }

    /// Red under: a key or a port taken as it comes.
    @MainActor func testAWrongKeyOrPortIsRefusedByName() throws {
        for (environment, name) in [([AgentDoor.testKeyVariable: "short"], AgentDoor.testKeyVariable),
                                    ([AgentDoor.testKeyVariable: Self.key, AgentDoor.testPortVariable: "0"], AgentDoor.testPortVariable),
                                    ([AgentDoor.testKeyVariable: Self.key, AgentDoor.testPortVariable: "70000"], AgentDoor.testPortVariable)] {
            let door = try makeDoor()
            XCTAssertFalse(door.openForTest(environment: environment))
            guard case .failed(let why) = door.status else { return XCTFail("\(door.status)") }
            XCTAssertTrue(why.contains(name), why)
            XCTAssertFalse(why.contains(Self.key), "the key is not repeated")
        }
    }

    /// The test's key opens it, the kept token and a named access do not, nothing of the test's is kept, and the app's preference cannot shut it.
    /// Red under: `reloadToken` or `setEnabled` without the look at `servesATest`.
    @MainActor func testTheTestsKeyIsTheOnlyOne() async throws {
        let door = try makeDoor()
        let kept = door.token
        let named = door.createAccess(name: "Reader", scope: .look).secret
        XCTAssertTrue(door.openForTest(environment: [AgentDoor.testKeyVariable: Self.key]))
        defer { door.close() }
        let port = try await waitUntilOpen(door)
        let mine = try await answer(on: port, key: Self.key)
        let old = try await answer(on: port, key: kept)
        XCTAssertEqual(mine, 200)
        let other = try await answer(on: port, key: named)
        XCTAssertEqual(old, 401)
        XCTAssertEqual(other, 401)
        XCTAssertEqual(door.defaults.string(forKey: AgentDoor.tokenKey), kept)
        door.setEnabled(false)
        XCTAssertEqual(door.status, .listening(port: port))
        XCTAssertFalse(door.mcpInstructions.contains("Settings"), "an iPad app has no Agents pane")
    }

    /// Each window sets the switch from the app's preference when it appears, after the door has opened.
    /// Red under: the test's answer kept in `runsAllowed`.
    @MainActor func testTheTestSaysWhetherToolsAct() async throws {
        for (asked, allowed) in [("1", true), ("0", false), (nil, false)] as [(String?, Bool)] {
            let door = try makeDoor()
            var environment = [AgentDoor.testKeyVariable: Self.key]
            environment[AgentDoor.testRunsVariable] = asked
            XCTAssertTrue(door.openForTest(environment: environment))
            defer { door.close() }
            door.runsAllowed = !allowed
            XCTAssertEqual(door.allowsRuns, allowed)
            _ = try await waitUntilOpen(door)
        }
    }

    /// Red under: a wrong key looked at before the open door is closed.
    @MainActor func testAWrongKeyLeavesNoOpenDoorBehind() async throws {
        let door = try makeDoor()
        door.setEnabled(true)
        defer { door.close() }
        let first = try await waitUntilOpen(door)
        XCTAssertFalse(door.openForTest(environment: [AgentDoor.testKeyVariable: "short"]))
        try await Task.sleep(for: .milliseconds(300))
        let answered = await AgentPortProbe.isAnswered(first)
        XCTAssertFalse(answered)
        door.setEnabled(true)
        _ = try await waitUntilReopened(door)
    }

    /// Red under: the fallback to a free port that a person's door has.
    @MainActor func testATakenPortFailsInsteadOfMoving() async throws {
        let first = try makeDoor()
        XCTAssertTrue(first.openForTest(environment: [AgentDoor.testKeyVariable: Self.key]))
        defer { first.close() }
        let taken = try await waitUntilOpen(first)
        let second = try makeDoor()
        XCTAssertTrue(second.openForTest(environment: [AgentDoor.testKeyVariable: Self.key, AgentDoor.testPortVariable: "\(taken)"]))
        defer { second.close() }
        for _ in 0..<250 where second.status == .starting { try await Task.sleep(for: .milliseconds(20)) }
        guard case .failed = second.status else { return XCTFail("\(second.status)") }
    }
}
#endif
