//
//  AgentJob.swift
//  Role: A list of steps run as one job (EMSuiteUI#306): `run_steps` takes the steps and answers a job id at once, `get_job` says how
//        far it is, `cancel_job` ends it. A step is a call of one of the app's own tools, run through the door's one way to run a
//        tool (`AgentDoor.run`): the same checks, the same "Let agents run analyses" switch, the same window.
//
//  The steps run one after another in one window. Every step is checked before the first runs, and the job stops at the first step
//  that is refused or fails. A tool answers before its run ends, so the app says when a step is done (`AgentJobHost.stepState`); a door
//  without a host has no jobs and lists none of the three tools. Jobs live in memory, the last `keptJobs` of them.
//
//  A job belongs to the access that started it (`AgentAccess.swift`): only that one sees and cancels it, and it ends when the access is
//  revoked or expires.
//

import Foundation

/// How a step that acts stands, as the app reads it from the window.
public enum AgentStepState {
    /// Not done yet; `progress` in the app's words ("Matching, 40 %"), when it has any.
    case running(progress: String?)
    /// Done. `window` is the app's state of the window the work now lives in, when the step opened a new one: the next steps run
    /// there. nil: the same window.
    case finished(window: AnyObject? = nil)
    /// It ended without its result: the error, or that the person stopped it, in one sentence.
    case failed(String)
}

/// What the door cannot know about a job's steps, from the app.
public struct AgentJobHost {
    /// How the step that gave `answer` stands in `window`. Asked right after an acting tool answered, then about four times a second
    /// until the step is no longer running. `answer` is the tool's own JSON, so an app that numbers its runs finds the number there and
    /// never takes an earlier run's end for this one's.
    public let stepState: @MainActor (_ window: AgentWindow, _ answer: [String: Any]) -> AgentStepState
    /// Stops what runs in the window, as its Stop button does.
    public let stop: @MainActor (_ window: AgentWindow) -> Void

    public init(stepState: @escaping @MainActor (_ window: AgentWindow, _ answer: [String: Any]) -> AgentStepState,
                stop: @escaping @MainActor (_ window: AgentWindow) -> Void) {
        self.stepState = stepState
        self.stop = stop
    }
}

/// One job: its steps and how far each is.
final class AgentJob {
    enum State: String {
        case waiting, running, finished, failed, cancelled
    }

    struct Step {
        let tool: AgentTool
        let query: [String: String]
        var state = State.waiting
        var answer: [String: Any]?
        /// Why it failed, or the app's progress while it runs.
        var message: String?
        var startedAt: Date?
        var endedAt: Date?
    }

    let id: String
    /// Who started it.
    let accessID: String
    /// Where the next step runs.
    var windowID: String
    var steps: [Step]
    var state = State.running
    /// Why the job stopped before its end.
    var message: String?
    let startedAt = Date()
    var endedAt: Date?
    var task: Task<Void, Never>?

    init(id: String, accessID: String, windowID: String, steps: [Step]) {
        self.id = id
        self.accessID = accessID
        self.windowID = windowID
        self.steps = steps
    }

    func end(_ new: State, message: String? = nil) {
        guard state == .running else { return }
        state = new
        self.message = message
        endedAt = Date()
        if let index = steps.firstIndex(where: { $0.state == .running }) {
            steps[index].state = new
            steps[index].message = message
            steps[index].endedAt = endedAt
        }
    }

    var json: [String: Any] {
        func seconds(_ from: Date?, _ to: Date?) -> Any { AgentJSON.number(from.map { (to ?? Date()).timeIntervalSince($0) }) }
        return [
            "job_id": id,
            "window": windowID,
            "state": state.rawValue,
            "message": AgentJSON.orNull(message),
            "step_in_progress": AgentJSON.orNull(steps.firstIndex { $0.state == .running }.map { $0 + 1 }),
            "elapsed_seconds": seconds(startedAt, endedAt),
            "steps": steps.enumerated().map { index, step in
                [
                    "step": index + 1,
                    "tool": step.tool.name,
                    "state": step.state.rawValue,
                    "answer": AgentJSON.orNull(step.answer),
                    "message": AgentJSON.orNull(step.message),
                    "seconds": seconds(step.startedAt, step.endedAt),
                ] as [String: Any]
            },
        ]
    }
}

extension AgentDoor {
    static let runStepsName = "run_steps"
    static let getJobName = "get_job"
    static let cancelJobName = "cancel_job"
    static let jobToolNames = [runStepsName, getJobName, cancelJobName]
    static let maximumSteps = 100
    /// How many jobs are remembered, the oldest forgotten first.
    static let keptJobs = 20

    /// The three tools of a door whose app runs jobs; none otherwise.
    var jobTools: [AgentTool] {
        guard jobHost != nil else { return [] }
        let jobID = AgentParameter("job_id", .text, summary: "The job's id, from run_steps.", required: true)
        return [
            AgentTool(name: Self.runStepsName, title: "Run a list of steps",
                      summary: "Runs a list of this app's tools one after another in one window, as one job, and answers a job_id at once; "
                          + "get_job follows it. Before you call this, show the person the whole list of steps: they are asked once for all of "
                          + "them. Every step is checked before the first runs, and the job stops at the first step that is refused or fails. "
                          + "A tool that answers with a picture cannot be a step: call it when the job has ended.",
                      input: .window,
                      parameters: [AgentParameter("steps", listOf: Self.stepSchema, maximum: Self.maximumSteps,
                                                  summary: "The steps in order: each names a tool and its arguments, without window.")],
                      acts: true) { [weak self] call in
                self?.startJob(call) ?? .refusal(status: 503, message: "The agent door is closed.")
            },
            AgentTool(name: Self.getJobName, title: "Job",
                      summary: "How far a job of run_steps is: running, finished, failed or cancelled, the step in progress, each finished "
                          + "step's answer, why it stopped, and the time it took.",
                      input: .noWindow, parameters: [jobID]) { [weak self] call in
                self?.withJob(call) { .json($0.json) } ?? .refusal(status: 503, message: "The agent door is closed.")
            },
            AgentTool(name: Self.cancelJobName, title: "Cancel job",
                      summary: "Ends a job of run_steps and stops the step in progress, as the window's Stop does. What finished steps did stays.",
                      input: .noWindow, parameters: [jobID], acts: true) { [weak self] call in
                self?.withJob(call) { job in
                    self?.cancel(job, message: "Cancelled by the agent.")
                    return .json(job.json)
                } ?? .refusal(status: 503, message: "The agent door is closed.")
            },
        ]
    }

    private static var stepSchema: [String: Any] {
        ["type": "object",
         "properties": ["tool": ["type": "string", "description": "The tool's name, as tools/list gives it."],
                        "arguments": ["type": "object", "description": "Its arguments, as for a call of its own."]],
         "required": ["tool"], "additionalProperties": false]
    }

    private func withJob(_ call: AgentToolCall, _ body: (AgentJob) -> AgentToolOutput) -> AgentToolOutput {
        let id = call.arguments["job_id"] ?? ""
        guard let job = jobs.first(where: { $0.id == id && $0.accessID == call.accessID }) else {
            return .refusal(status: 404, message: "No job \(id). \(appName) remembers the last \(Self.keptJobs) jobs since it was opened.")
        }
        return body(job)
    }

    /// `run_steps`: reads and checks every step, then starts the job.
    private func startJob(_ call: AgentToolCall) -> AgentToolOutput {
        guard let window = call.window else { return .refusal(status: 500, message: "run_steps found no window.") }
        if let other = runningJob(in: window.id) {
            return .refusal(status: 409, message: other.accessID == call.accessID
                ? "Job \(other.id) is running in \(window.id). Wait for it (get_job) or end it (cancel_job)."
                : "Another agent's job is running in \(window.id). Wait until it has ended.")
        }
        let steps: [AgentJob.Step]
        switch readSteps(call.arguments["steps"] ?? "") {
        case .success(let read): steps = read
        case .failure(let problem): return .refusal(status: 400, message: "Nothing was run. " + problem.words)
        }
        let job = AgentJob(id: "j\(nextJobNumber)", accessID: call.accessID, windowID: window.id, steps: steps)
        nextJobNumber += 1
        jobs.append(job)
        while jobs.count > Self.keptJobs, let old = jobs.firstIndex(where: { $0.state != .running }) { jobs.remove(at: old) }
        job.task = Task { [weak self] in await self?.perform(job) }
        return .json(["job_id": job.id, "window": window.id, "steps": steps.count, "state": job.state.rawValue])
    }

    /// The job at work in a window; at most one, so two lists never act on the same data.
    private func runningJob(in windowID: String) -> AgentJob? {
        jobs.first { $0.state == .running && $0.windowID == windowID }
    }

    struct StepProblem: Error {
        let words: String
    }

    /// The steps of `text` (a JSON array), each checked as its own call would be; the first problem names its step.
    private func readSteps(_ text: String) -> Result<[AgentJob.Step], StepProblem> {
        guard let list = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [Any] else {
            return .failure(StepProblem(words: "steps must be a list of {\"tool\": ..., \"arguments\": {...}}."))
        }
        guard !list.isEmpty else { return .failure(StepProblem(words: "steps is empty.")) }
        guard list.count <= Self.maximumSteps else {
            return .failure(StepProblem(words: "\(list.count) steps are more than the \(Self.maximumSteps) one job takes."))
        }
        let known = allTools
        var steps: [AgentJob.Step] = []
        for (index, item) in list.enumerated() {
            func problem(_ words: String) -> Result<[AgentJob.Step], StepProblem> { .failure(StepProblem(words: "Step \(index + 1): \(words)")) }
            guard let step = item as? [String: Any], let name = step["tool"] as? String else {
                return problem("give the tool's name as \"tool\" and its arguments as \"arguments\".")
            }
            if let extra = step.keys.sorted().first(where: { $0 != "tool" && $0 != "arguments" }) {
                return problem("\(extra) is not part of a step; a tool's inputs go inside \"arguments\".")
            }
            guard let tool = known.first(where: { $0.name == name }) else { return problem("no tool \(name). tools/list lists them.") }
            guard !Self.jobToolNames.contains(name) else { return problem("\(name) cannot be a step of a job.") }
            guard tool.input != .windowPicture else {
                return problem("\(name) answers with a picture, which a job does not keep. Call it when the job has ended.")
            }
            let stated = step["arguments"] ?? [String: Any]()
            guard let arguments = stated as? [String: Any] else { return problem("arguments must be an object.") }
            guard arguments["window"] == nil else { return problem("leave out window: the job's steps run in the job's window.") }
            guard arguments["scale"] == nil else { return problem("\(name) takes no scale.") }
            // Here as well as in `problem(with:)`: an unknown input given as null is not in the query.
            if let refusal = tool.unknownInput(in: arguments.keys) ?? Self.wronglyTyped(arguments) { return problem(refusal) }
            let query = Self.query(arguments)
            if let refusal = tool.problem(with: query) { return problem(refusal) }
            steps.append(AgentJob.Step(tool: tool, query: query))
        }
        return .success(steps)
    }

    // MARK: Running

    private func perform(_ job: AgentJob) async {
        for index in job.steps.indices {
            // Between two steps the window gets its turn: a list of steps that end at once must not hold it, nor keep cancel_job out.
            if index > 0 { try? await Task.sleep(for: .milliseconds(1)) }
            guard job.state == .running, !endIfShut(job) else { return }
            job.steps[index].state = .running
            job.steps[index].startedAt = Date()
            let step = job.steps[index]
            var query = step.query
            if step.tool.input != .noWindow { query["window"] = job.windowID }
            let response = run(step.tool, query: query, as: job.accessID)
            let answer = (try? JSONSerialization.jsonObject(with: response.body)) as? [String: Any] ?? [:]
            guard response.status == 200 else {
                job.end(.failed, message: answer["error"] as? String ?? "\(step.tool.name) was refused (\(response.status)).")
                return
            }
            // Some tools of a window answer with a picture too, which only the answer tells.
            guard !response.contentType.hasPrefix("image/") else {
                job.end(.failed, message: "\(step.tool.name) answers with a picture, which a job does not keep. Call it by itself.")
                return
            }
            job.steps[index].answer = answer
            if step.tool.acts, await !waitForEnd(of: index, in: job, answer: answer) { return }
            // cancel_job, the door closing or a new token may have ended the job while the step was running.
            guard job.state == .running else { return }
            job.steps[index].state = .finished
            job.steps[index].message = nil
            job.steps[index].endedAt = Date()
        }
        job.end(.finished)
    }

    /// Follows an acting step until the app says it is done; false when the job ended instead.
    private func waitForEnd(of index: Int, in job: AgentJob, answer: [String: Any]) async -> Bool {
        while job.state == .running {
            if endIfShut(job) { return false }
            guard let host = jobHost, let window = liveWindow(job.windowID) else {
                job.end(.failed, message: "Window \(job.windowID) was closed.")
                return false
            }
            switch host.stepState(window, answer) {
            case .running(let progress):
                job.steps[index].message = progress
            case .finished(let moved):
                if let moved {
                    guard let next = windowID(of: moved) else {
                        job.end(.failed, message: "The step opened a new window that is no longer there.")
                        return false
                    }
                    if next != job.windowID, let other = runningJob(in: next) {
                        job.end(.failed, message: "The step went on in \(next), where "
                            + (other.accessID == job.accessID ? "job \(other.id)" : "another agent's job") + " is running.")
                        return false
                    }
                    job.windowID = next
                }
                return true
            case .failed(let why):
                job.end(.failed, message: why)
                return false
            }
            try? await Task.sleep(for: jobPollInterval)
        }
        return false
    }

    /// Ends `job` when the access that started it has expired or was revoked since; true when the job is over.
    private func endIfShut(_ job: AgentJob) -> Bool {
        if let why = whyShut(job.accessID) { cancel(job, message: why) }
        return job.state != .running
    }

    /// Ends `job` and stops the step in progress.
    func cancel(_ job: AgentJob, message: String) {
        guard job.state == .running else { return }
        let acting = job.steps.first { $0.state == .running && $0.tool.acts }
        job.end(.cancelled, message: message)
        job.task?.cancel()
        // Asked once more: a step that ended since the last look has nothing to stop, and what runs now is the person's own.
        guard let answer = acting?.answer, let host = jobHost, let window = liveWindow(job.windowID),
              case .running = host.stepState(window, answer) else { return }
        host.stop(window)
    }

    /// Ends the running jobs of one access, whose holder is shut out; of all when none is named: the door closes.
    func cancelJobs(of accessID: String? = nil, message: String) {
        for job in jobs where accessID == nil || job.accessID == accessID { cancel(job, message: message) }
    }
}
