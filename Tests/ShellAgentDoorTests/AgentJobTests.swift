//
//  AgentJobTests.swift
//  A list of steps run as one job (EMSuiteUI#306): checked before it runs, in order, stopped at the first failure, cancellable.
//

import Foundation
import XCTest
@testable import ShellAgentDoor

/// Stands in for an app's window: runs that end when the test says so.
private final class RunProbe {
    var started: [String] = []
    var startedRuns = 0
    /// Each run's end, by its number; a run without one is still going.
    var ends: [Int: AgentStepState] = [:]
    /// Runs end by themselves, as a quick one does.
    var endsAtOnce = true
    var stops = 0
}

nonisolated final class AgentJobTests: XCTestCase {

    @MainActor private func door(_ windows: [RunProbe], hosted: Bool = true) -> AgentDoor {
        let name = "AgentJobTests.\(UUID().uuidString)"
        let door = AgentDoor(appName: "TestApp", appVersion: "1.0", preferredPort: 0, defaults: UserDefaults(suiteName: name)!)
        door.register([
            AgentTool(name: "run_fit", title: "Fit", summary: "Fits.", input: .window,
                      parameters: [AgentParameter("order", .integer(1...5), summary: "The order.", required: true)], acts: true) { call in
                guard let probe = call.window?.state as? RunProbe else { return .refusal(status: 500, message: "not a probe") }
                probe.started.append("fit \(call.arguments["order"] ?? "") in \(call.window?.id ?? "")")
                probe.startedRuns += 1
                return .json(["run_id": probe.startedRuns])
            },
            AgentTool(name: "get_fit", title: "Fit result", summary: "The fit.", input: .window) { call in
                (call.window?.state as? RunProbe)?.started.append("read in \(call.window?.id ?? "")")
                return .json(["chi": 1.5])
            },
            AgentTool(name: "refuse", title: "Refuse", summary: "Refuses.", input: .window, acts: true) { _ in
                .refusal(status: 409, message: "Nothing to fit yet.")
            },
            AgentTool(name: "get_figure", title: "Figure", summary: "A picture from a tool of the window.", input: .window) { _ in .png(Data([1])) },
            AgentTool(name: "get_picture", title: "Picture", summary: "A picture.", input: .windowPicture) { _ in .png(Data()) },
        ])
        for probe in windows { door.enroll(probe) { [:] } }
        door.runsAllowed = true
        door.jobPollInterval = .milliseconds(2)
        if hosted {
            door.jobHost = AgentJobHost(stepState: { window, answer in
                guard let probe = window.state as? RunProbe, let run = answer["run_id"] as? Int else { return .finished() }
                return probe.ends[run] ?? (probe.endsAtOnce ? .finished() : .running(progress: "Fitting"))
            }, stop: { window in (window.state as? RunProbe)?.stops += 1 })
        }
        return door
    }

    /// A tool call through MCP: whether it was refused, and its JSON or its words.
    @MainActor private func call(
        _ door: AgentDoor, _ name: String, _ arguments: [String: Any]
    ) throws -> (refused: Bool, json: [String: Any], words: String) {
        let message: [String: Any] = ["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": name, "arguments": arguments]]
        let request = AgentHTTPRequest(method: "POST", path: "/mcp", query: [:], headers: [:],
                                       body: try JSONSerialization.data(withJSONObject: message))
        let answer = try XCTUnwrap(try JSONSerialization.jsonObject(with: door.route(request).body) as? [String: Any])
        let result = try XCTUnwrap(answer["result"] as? [String: Any], "\(answer)")
        let words = ((result["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
        return (result["isError"] as? Bool ?? false, result["structuredContent"] as? [String: Any] ?? [:], words)
    }

    @MainActor private func start(_ door: AgentDoor, _ steps: [[String: Any]], window: String? = nil) throws -> String {
        var arguments: [String: Any] = ["steps": steps]
        if let window { arguments["window"] = window }
        let started = try call(door, "run_steps", arguments)
        XCTAssertFalse(started.refused, started.words)
        return try XCTUnwrap(started.json["job_id"] as? String)
    }

    /// `get_job` until `state` is no longer running, or until `until` holds.
    @MainActor private func follow(_ door: AgentDoor, _ id: String, until: (([String: Any]) -> Bool)? = nil) async throws -> [String: Any] {
        for _ in 0..<2000 {
            let job = try call(door, "get_job", ["job_id": id]).json
            if until?(job) ?? (job["state"] as? String != "running") { return job }
            try await Task.sleep(for: .milliseconds(2))
        }
        XCTFail("the job did not get there in time")
        return [:]
    }

    private func steps(_ job: [String: Any]) -> [[String: Any]] { job["steps"] as? [[String: Any]] ?? [] }
    private func fit(_ order: Int) -> [String: Any] { ["tool": "run_fit", "arguments": ["order": order]] }

    @MainActor func testADoorWithoutAHostHasNoJobs() {
        let plain = door([], hosted: false)
        XCTAssertFalse(plain.allTools.contains { AgentDoor.jobToolNames.contains($0.name) })
        XCTAssertEqual(door([]).allTools.suffix(3).map(\.name), ["run_steps", "get_job", "cancel_job"])
        XCTAssertFalse(plain.mcpInstructions.contains("run_steps"))
    }

    @MainActor func testTheStepsRunInOrderAndTheirAnswersAreKept() async throws {
        let probe = RunProbe()
        let door = door([probe])
        let id = try start(door, [fit(1), ["tool": "get_fit"], fit(3)])
        let job = try await follow(door, id)
        XCTAssertEqual(job["state"] as? String, "finished")
        XCTAssertEqual(probe.started, ["fit 1 in w1", "read in w1", "fit 3 in w1"])
        XCTAssertEqual(steps(job).map { $0["state"] as? String }, ["finished", "finished", "finished"])
        XCTAssertEqual((steps(job)[1]["answer"] as? [String: Any])?["chi"] as? Double, 1.5)
        XCTAssertEqual((steps(job)[2]["answer"] as? [String: Any])?["run_id"] as? Int, 2)
    }

    /// The second step waits until the app says the first is done.
    @MainActor func testAStepWaitsForTheOneBefore() async throws {
        let probe = RunProbe()
        probe.endsAtOnce = false
        let door = door([probe])
        let id = try start(door, [fit(1), fit(2)])
        let waiting = try await follow(door, id) { ($0["step_in_progress"] as? Int) == 1 && (self.steps($0)[0]["message"] as? String) == "Fitting" }
        XCTAssertEqual(steps(waiting)[1]["state"] as? String, "waiting")
        XCTAssertEqual(probe.started, ["fit 1 in w1"])
        probe.ends = [1: .finished(), 2: .finished()]
        let ended = try await follow(door, id)
        XCTAssertEqual(ended["state"] as? String, "finished")
        XCTAssertEqual(probe.started, ["fit 1 in w1", "fit 2 in w1"])
    }

    /// Nothing runs when any step is wrong, and the refusal names the step.
    @MainActor func testEveryStepIsCheckedBeforeTheFirstRuns() throws {
        let probe = RunProbe()
        let door = door([probe])
        let wrong: [([String: Any], String)] = [
            (["tool": "nope"], "no tool nope"),
            (fit(9), "order must be between 1 and 5"),
            (["tool": "run_fit"], "order is required"),
            (["tool": "run_fit", "arguments": ["order": 1, "ordre": 2]], "run_fit takes no ordre"),
            (["tool": "run_fit", "arguments": ["order": 1, "ordre": NSNull()] as [String: Any]], "run_fit takes no ordre"),
            (["tool": "run_fit", "arguments": ["order": 1, "window": "w1"]], "leave out window"),
            (["tool": "run_steps", "arguments": ["steps": []]], "cannot be a step"),
            (["tool": "get_picture"], "answers with a picture"),
            (["tool": "run_fit", "order": 1], "order is not part of a step"),
        ]
        for (step, words) in wrong {
            let answer = try call(door, "run_steps", ["steps": [fit(1), step]])
            XCTAssertTrue(answer.refused)
            XCTAssertTrue(answer.words.contains("Step 2: ") && answer.words.contains(words), answer.words)
        }
        XCTAssertTrue(try call(door, "run_steps", ["steps": [Any]()]).refused)
        XCTAssertTrue(try call(door, "run_steps", ["steps": "nonsense"]).refused)
        XCTAssertTrue(probe.started.isEmpty)
    }

    @MainActor func testTheJobStopsAtTheFirstRefusalOrFailure() async throws {
        let probe = RunProbe()
        let door = door([probe])
        let refused = try await follow(door, try start(door, [fit(1), ["tool": "refuse"], fit(2)]))
        XCTAssertEqual(refused["state"] as? String, "failed")
        XCTAssertEqual(refused["message"] as? String, "Nothing to fit yet.")
        XCTAssertEqual(steps(refused).map { $0["state"] as? String }, ["finished", "failed", "waiting"])

        probe.ends = [2: .failed("The fit did not converge.")]
        let failed = try await follow(door, try start(door, [fit(1), fit(2)]))
        XCTAssertEqual(failed["message"] as? String, "The fit did not converge.")
        XCTAssertEqual(probe.started, ["fit 1 in w1", "fit 1 in w1"], "nothing runs after a failure")
    }

    /// The switch is read at each step, and ending a job needs no switch.
    @MainActor func testTheSwitchHoldsForJobs() async throws {
        let probe = RunProbe()
        probe.endsAtOnce = false
        let door = door([probe])
        let id = try start(door, [fit(1), fit(2)])
        _ = try await follow(door, id) { ($0["step_in_progress"] as? Int) == 1 }
        door.runsAllowed = false
        XCTAssertTrue(try call(door, "run_steps", ["steps": [fit(1)]]).refused)
        probe.ends = [1: .finished()]
        let ended = try await follow(door, id)
        XCTAssertEqual(ended["state"] as? String, "failed")
        XCTAssertTrue((ended["message"] as? String)?.contains("Let agents run analyses") ?? false)
        XCTAssertFalse(try call(door, "cancel_job", ["job_id": id]).refused)
    }

    @MainActor func testCancelStopsTheStepInProgress() async throws {
        let probe = RunProbe()
        probe.endsAtOnce = false
        let door = door([probe])
        let id = try start(door, [fit(1), fit(2)])
        _ = try await follow(door, id) { ($0["step_in_progress"] as? Int) == 1 }
        let second = try call(door, "run_steps", ["steps": [fit(1)]])
        XCTAssertTrue(second.refused && second.words.contains(id), "one job per window")
        let cancelled = try call(door, "cancel_job", ["job_id": id]).json
        XCTAssertEqual(cancelled["state"] as? String, "cancelled")
        XCTAssertEqual(probe.stops, 1)
        probe.ends = [1: .finished()]
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(probe.started, ["fit 1 in w1"], "no step runs after the cancel")
        XCTAssertTrue(try call(door, "get_job", ["job_id": "j99"]).refused)
    }

    /// A step that ended since the last look is not stopped: what runs in the window now is the person's.
    @MainActor func testCancelLeavesTheNextRunAlone() async throws {
        let probe = RunProbe()
        probe.endsAtOnce = false
        let door = door([probe])
        door.jobPollInterval = .seconds(60)
        let id = try start(door, [fit(1)])
        _ = try await follow(door, id) { ($0["step_in_progress"] as? Int) == 1 && (self.steps($0)[0]["message"] as? String) == "Fitting" }
        probe.ends = [1: .finished()]
        XCTAssertFalse(try call(door, "cancel_job", ["job_id": id]).refused)
        XCTAssertEqual(probe.stops, 0)
    }

    @MainActor func testAPictureFromAToolOfTheWindowFailsTheJob() async throws {
        let probe = RunProbe() // the door holds its windows weakly
        let door = door([probe])
        let job = try await follow(door, try start(door, [["tool": "get_figure"], fit(1)]))
        XCTAssertEqual(job["state"] as? String, "failed")
        XCTAssertTrue((job["message"] as? String)?.contains("picture") ?? false)
        XCTAssertEqual(probe.started, [], "the step after the picture never ran")
    }

    /// A job that would go on in a window where another job runs ends instead.
    @MainActor func testTwoJobsNeverShareAWindow() async throws {
        let first = RunProbe(), second = RunProbe()
        first.endsAtOnce = false
        second.endsAtOnce = false
        let door = door([first, second])
        let a = try start(door, [fit(1), fit(2)], window: "w1")
        let b = try start(door, [fit(1)], window: "w2")
        for id in [a, b] { _ = try await follow(door, id) { ($0["step_in_progress"] as? Int) == 1 } }
        first.ends = [1: .finished(window: second)]
        let ended = try await follow(door, a)
        XCTAssertEqual(ended["state"] as? String, "failed")
        XCTAssertEqual(ended["message"] as? String, "The step went on in w2, where job \(b) is running.")
        XCTAssertEqual(second.started, ["fit 1 in w2"])
        XCTAssertEqual(second.stops, 0)
        XCTAssertEqual(try call(door, "get_job", ["job_id": b]).json["state"] as? String, "running")
    }

    @MainActor func testANewTokenEndsTheJobs() async throws {
        let probe = RunProbe()
        probe.endsAtOnce = false
        let door = door([probe])
        let id = try start(door, [fit(1)])
        _ = try await follow(door, id) { ($0["step_in_progress"] as? Int) == 1 }
        door.makeNewToken()
        XCTAssertEqual(try call(door, "get_job", ["job_id": id]).json["state"] as? String, "cancelled")
        XCTAssertEqual(probe.stops, 1)
    }

    /// A step that opened a new window takes the job there; a window that closes ends it.
    @MainActor func testTheJobFollowsItsWindow() async throws {
        let first = RunProbe(), second = RunProbe()
        first.ends = [1: .finished(window: second)]
        let door = door([first, second])
        let moved = try await follow(door, try start(door, [fit(1), fit(2)], window: "w1"))
        XCTAssertEqual(moved["state"] as? String, "finished")
        XCTAssertEqual(second.started, ["fit 2 in w2"])

        second.endsAtOnce = false
        let id = try start(door, [fit(1)], window: "w2")
        _ = try await follow(door, id) { ($0["step_in_progress"] as? Int) == 1 }
        door.withdraw(second)
        let closed = try await follow(door, id)
        XCTAssertEqual(closed["state"] as? String, "failed")
        XCTAssertEqual(closed["message"] as? String, "Window w2 was closed.")
    }
}
