//
//  AgentDoor.swift
//  Role: The agent door both apps share: a local API through which an agent on this Mac (Claude, Codex, a script) looks at what
//        the app's windows show. The app hands it its tools (`AgentTool`); the door owns everything else: the listener on this
//        Mac's loopback address (`AgentDoorServer`), who may ask (`AgentDoorGate`), the list of open windows, the routes and
//        the MCP endpoint.
//
//  Off until the person turns it on (`AgentDoorSettingsSection`, bound to a preference the app keeps). While on, the app listens
//  on 127.0.0.1 only, on the app's own port (`preferredPort`, another when that one is taken), and answers only requests that
//  carry its token. The token is made once and kept in the app's preferences, so a connection command stays good; the person
//  makes a new one in Settings, which shuts out whoever had the old. Beside it the person can make named keys that expire, look only
//  or look and run, each revoked by itself (`AgentAccess.swift`). The app is an MCP server itself (`/mcp`, MCP's Streamable
//  HTTP transport, `AgentMCP.swift`): the Settings section's Copy Connection Command (`connectionCommand`) registers its address
//  and token with Claude Code, and nothing is installed beside the app, so the App Store build has the whole door. Nothing
//  leaves the Mac and the app sends nothing by itself.
//
//  Routes (the /v1 ones GET, for a script or a test):
//
//    POST /mcp               MCP (JSON-RPC 2.0): initialize, tools/list, tools/call; what an agent uses
//    /v1                     the app, the API version, the tools' names
//    /v1/tools               the tools in MCP's shape (name, title, description, input schema, annotations)
//    /v1/tools/<name>        run one: ?window=w1 (or none while one window is open), ?scale=1...3 for a picture
//
//  An app that sets `jobHost` also has the door's jobs: a list of steps run as one (`AgentJob.swift`).
//
//  `list_windows` is the door's own tool: every window enrols with a one-line summary of itself.
//  The sandbox needs `com.apple.security.network.server` for the listener.
//
//  On iPad the door is for tests alone: a debug build that a test on the Mac launched in the Simulator, with a key in the app's
//  environment, answers on a port of its own (`openForTest`), so the same recipe can be replayed on both and the numbers compared. The
//  Simulator shares the Mac's loopback address. A release build for iPad has no listener and makes no key: the tools compile, and
//  nothing can reach them. In a debug build `setEnabled` opens the door too, with the app's own token as on the Mac; the iPad apps have no
//  switch that calls it.
//

#if os(macOS)
import AppKit
#endif
import Foundation
import Observation

@Observable
public final class AgentDoor {
    /// The API's version: the `/v1` in every path, and `api` in `/v1`.
    public static let apiVersion = 1

    public enum Status: Equatable {
        case off
        case starting
        case listening(port: UInt16)
        case failed(String)
    }

    public private(set) var status: Status = .off
    /// Requests answered since the door last opened (the Settings row shows it, so the person sees an agent is there).
    public private(set) var requestCount = 0

    /// The app's name: in `/v1`, in the Settings text, in the connection command.
    public let appName: String
    public let appVersion: String
    /// The port the door asks for first; the system picks another when it is taken (`status` says which).
    public let preferredPort: UInt16
    /// The token a request must carry: 32 random bytes as hex, made once and kept (`defaults`) until `makeNewToken`.
    public private(set) var token: String
    /// Whether the token has left the app: its command was copied, or a request came with it. A token nobody holds is not listed.
    private(set) var tokenHandedOut: Bool
    private(set) var tokenLastUsed: Date?
    /// The named accesses, revoked ones too (`AgentAccess.swift`).
    var allAccesses: [AgentAccess]
    /// Whether a tool that acts may run: the second switch in Settings > Agents, off until the person turns it on (the app keeps
    /// the preference and sets this). Off, such a tool is listed but refused with a sentence that says how to allow it.
    public var runsAllowed = false
    /// How the app follows and stops a run, which lets an agent hand over a list of steps as one job (`AgentJob.swift`); nil: the
    /// door has no jobs.
    @ObservationIgnored public var jobHost: AgentJobHost?

    /// Another program holds the app's port, so what an agent sent there may be known to it: the token and the accesses given out
    /// before are shut out (EMSuite#202). True until the door opens again.
    public private(set) var portWasTaken = false

    @ObservationIgnored let defaults: UserDefaults
    /// Whether the app's port is held by another copy of this app (the same person's, with the same keys); a test sets its own.
    @ObservationIgnored var anotherCopyRuns: () -> Bool = {
        #if os(macOS)
        guard let id = Bundle.main.bundleIdentifier else { return false }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).contains { $0 != .current }
        #else
        return false   // iPadOS runs an app once
        #endif
    }
    #if os(macOS) || DEBUG
    @ObservationIgnored private var server: AgentDoorServer?
    #endif
    /// Whether the test that opened the door lets tools act; nil: no test did. Then neither a key nor a switch the app keeps counts.
    @ObservationIgnored private var testAllowsRuns: Bool?
    var servesATest: Bool { testAllowsRuns != nil }
    /// Whether a tool that acts may run now.
    var allowsRuns: Bool { testAllowsRuns ?? runsAllowed }
    @ObservationIgnored private var askedForPreferredPort = false
    /// Counts the openings, so a look at the port that outlives its opening is dropped.
    @ObservationIgnored private var opening = 0
    /// This door has listened on the app's port, so its own closing socket may still answer there.
    @ObservationIgnored private var heldPreferredPort = false
    @ObservationIgnored private var tools: [AgentTool] = []

    private struct Enrolled {
        let id: String
        weak var state: AnyObject?
        let summary: () -> [String: Any]
    }
    @ObservationIgnored private var windows: [Enrolled] = []
    @ObservationIgnored private var nextWindowNumber = 1
    @ObservationIgnored var jobs: [AgentJob] = []
    @ObservationIgnored var nextJobNumber = 1
    /// How often a job asks the app whether its step is done; a test asks faster.
    @ObservationIgnored var jobPollInterval: Duration = .milliseconds(250)

    /// The clock, for what expires; a test sets its own.
    @ObservationIgnored var now: () -> Date = { Date() }

    static let tokenKey = "agentDoor.token"
    static let tokenUnusedKey = "agentDoor.token.notHandedOut"
    static let tokenLastUsedKey = "agentDoor.token.lastUsed"

    /// `defaults` keeps the token (the app's own preferences; a test passes its own suite).
    public init(appName: String, appVersion: String, preferredPort: UInt16, defaults: UserDefaults = .standard) {
        self.appName = appName
        self.appVersion = appVersion
        self.preferredPort = preferredPort
        self.defaults = defaults
        allAccesses = Self.keptAccesses(in: defaults)
        if let kept = defaults.string(forKey: Self.tokenKey), Self.isToken(kept) {
            token = kept
            // No mark: a token from before the marks, which someone may hold.
            tokenHandedOut = !defaults.bool(forKey: Self.tokenUnusedKey)
            tokenLastUsed = defaults.object(forKey: Self.tokenLastUsedKey) as? Date
        } else {
            #if os(macOS) || DEBUG
            let made = Self.makeToken()
            token = made
            tokenHandedOut = false
            tokenLastUsed = nil
            defaults.set(made, forKey: Self.tokenKey)
            defaults.set(true, forKey: Self.tokenUnusedKey)
            #else
            token = ""   // no door, no key
            tokenHandedOut = false
            tokenLastUsed = nil
            #endif
        }
    }

    /// A new token: whoever had the old one is shut out, their jobs end, and the connection command must be copied again. The named
    /// accesses stay.
    public func makeNewToken() { makeNewToken(because: "The person made a new token.") }

    private func makeNewToken(because reason: String) {
        cancelJobs(of: AgentAccess.connectionID, message: reason)
        token = Self.makeToken()
        tokenHandedOut = false
        tokenLastUsed = nil
        defaults.set(token, forKey: Self.tokenKey)
        defaults.set(true, forKey: Self.tokenUnusedKey)
        defaults.removeObject(forKey: Self.tokenLastUsedKey)
    }

    /// Reads the token again: New Token or Revoke in a second running copy of the app shuts the old one out here too, and ends its jobs.
    func reloadToken() {
        guard !servesATest, let kept = defaults.string(forKey: Self.tokenKey), Self.isToken(kept), kept != token else { return }
        token = kept
        tokenHandedOut = !defaults.bool(forKey: Self.tokenUnusedKey)
        tokenLastUsed = defaults.object(forKey: Self.tokenLastUsedKey) as? Date
        cancelJobs(of: AgentAccess.connectionID, message: "The person made a new token.")
    }

    /// The connection command was copied: from now on someone may hold the token.
    func noteTokenHandedOut() {
        guard !tokenHandedOut else { return }
        tokenHandedOut = true
        defaults.removeObject(forKey: Self.tokenUnusedKey)
    }

    func noteTokenUse() {
        guard !servesATest else { return }   // the kept token is another one
        noteTokenHandedOut()
        guard isNews(tokenLastUsed) else { return }
        let used = now()
        tokenLastUsed = used
        defaults.set(used, forKey: Self.tokenLastUsedKey)
    }

    nonisolated static func isToken(_ text: String) -> Bool {
        text.count == 64 && text.allSatisfy(\.isHexDigit)
    }

    /// The name an MCP client registers the app under: the app's name in lower case, each run of characters other than
    /// letters and digits one hyphen ("mac4dstem"; "4DSTEM Studio" is "4dstem-studio"). A name with a space split the
    /// connection command into two words, and the App Store builds' names have one (guideline 5.2.5).
    public var serverName: String { Self.serverName(appName) }

    nonisolated static func serverName(_ appName: String) -> String {
        var name = ""
        for character in appName.lowercased() {
            if character.isASCII && (character.isLetter || character.isNumber) {
                name.append(character)
            } else if !name.isEmpty && name.last != "-" {
                name.append("-")
            }
        }
        while name.last == "-" { name.removeLast() }
        return name
    }

    /// The address an MCP client connects to; nil while the door is not open.
    public var mcpURL: String? {
        guard case .listening(let port) = status else { return nil }
        return "http://127.0.0.1:\(port)/mcp"
    }

    /// What registers this app with Claude Code as an MCP server over HTTP, with the door's address and token; nil while the door
    /// is not open. Nothing else is installed: the app is the server.
    public func connectionCommand() -> String? { connectionCommand(secret: token) }

    /// The same with the key of a named access.
    func connectionCommand(secret: String) -> String? {
        guard let mcpURL else { return nil }
        return "claude mcp add --transport http \(serverName) \(mcpURL) --header \"Authorization: Bearer \(secret)\""
    }

    // MARK: Tools

    /// The app's tools, in the order an agent should meet them. A name the door already has (its own `list_windows`, or a second
    /// tool of one name) is a programming error.
    public func register(_ added: [AgentTool]) {
        for tool in added {
            let isTheDoors = tool.name == Self.listWindowsName || Self.jobToolNames.contains(tool.name)
            precondition(!isTheDoors && !tools.contains { $0.name == tool.name }, "agent tool \(tool.name) is registered twice")
            tools.append(tool)
        }
    }

    static let listWindowsName = "list_windows"

    /// The door's own tool, then the app's, then those of the jobs.
    var allTools: [AgentTool] {
        let list = AgentTool(name: Self.listWindowsName, title: "List windows",
                             summary: "The open \(appName) windows, one line each: the id the other tools take, the file, what the window shows.",
                             input: .noWindow) { [weak self] _ in
            .json(["windows": self?.liveWindows.map { $0.summary } ?? []])
        }
        return [list] + tools + jobTools
    }

    // MARK: Open and close

    /// Opens or closes the door. Asking for the state it already has does nothing, so every window may ask. A door a test opened stays
    /// open, whatever the app's preference says.
    public func setEnabled(_ enabled: Bool) {
        guard !servesATest else { return }
        if enabled { open() } else { close() }
    }

    #if DEBUG && !os(macOS)
    /// What a test on the Mac launches the app with (`SIMCTL_CHILD_` before each name for `xcrun simctl launch`, or XCUITest's
    /// `launchEnvironment`): the key its requests carry, 64 hexadecimal digits; `1` to let tools that act run; and another port than
    /// the app's, for two simulators at once.
    public nonisolated static let testKeyVariable = "EMSUITE_DOOR_KEY"
    public nonisolated static let testRunsVariable = "EMSUITE_DOOR_RUNS"
    public nonisolated static let testPortVariable = "EMSUITE_DOOR_PORT"

    /// Opens the door for the test that launched the app, and says whether a test asked for it. Without a key in the environment nothing
    /// happens. Called once at launch, before the first window: from then on the app's preferences have no say.
    /// The door answers on the port it was asked for or not at all: a test that found another app there would compare the wrong numbers.
    @discardableResult
    public func openForTest(environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        guard let key = environment[Self.testKeyVariable] else { return false }
        close()
        guard Self.isToken(key) else { return refuseTest("\(Self.testKeyVariable) is not 64 hexadecimal digits.") }
        var port = preferredPort
        if let stated = environment[Self.testPortVariable] {
            guard let number = UInt16(stated), number > 0 else { return refuseTest("\(Self.testPortVariable) is not a port.") }
            port = number
        }
        testAllowsRuns = environment[Self.testRunsVariable] == "1"
        token = key
        opening += 1
        requestCount = 0
        askedForPreferredPort = false
        listen(on: port)
        return true
    }

    private func refuseTest(_ why: String) -> Bool {
        status = .failed(why)
        NSLog("The agent door did not open: %@", why)   // the test on the Mac sees no more than a refused connection
        return false
    }
    #endif

    #if os(macOS) || DEBUG
    private func open() {
        guard server == nil else { return }
        opening += 1
        requestCount = 0
        portWasTaken = false
        reloadAccesses()
        askedForPreferredPort = true
        listen(on: preferredPort)
    }

    private func listen(on port: UInt16?) {
        let made = AgentDoorServer { [weak self] request in
            self?.respond(to: request) ?? .error(503, "The agent door is closed.")
        }
        made.onStateChange = { [weak self] new in self?.serverChanged(new) }
        server = made
        made.start(port: port)
    }

    func close() {
        cancelJobs(message: "The agent door was closed.")
        guard let running = server else { status = .off; return }
        running.onStateChange = nil
        server = nil
        running.stop()
        status = .off
    }

    private func serverChanged(_ new: AgentDoorServer.State) {
        switch new {
        case .stopped:
            status = .off
        case .starting:
            status = .starting
        case .listening(let port):
            if port == preferredPort { heldPreferredPort = true }
            status = .listening(port: port)
        case .failed(let why):
            server?.onStateChange = nil
            server?.stop()
            server = nil
            // The app's port is taken (another copy of the app, another program): any free one will do, and the pane says which.
            if askedForPreferredPort {
                askedForPreferredPort = false
                listen(on: nil)
                if !anotherCopyRuns() { Task { await shutOutIfThePortIsTaken() } }
                return
            }
            cancelJobs(message: "The agent door closed.")
            status = .failed(why)
            if servesATest { NSLog("The agent door closed: %@", why) }
        }
    }

    /// An agent sends its key to the app's port with its first request, whoever listens there: on a Mac with several people signed in,
    /// a program of another account too. So once another program holds the port, every key handed out before is shut out. The commands
    /// that carry them name that port and do not reach the app any more, so nothing that still works is lost.
    private func shutOutIfThePortIsTaken() async {
        let asked = opening
        if heldPreferredPort { try? await Task.sleep(for: .seconds(1)) }   // the door's own old listener has closed by then
        guard opening == asked, server != nil, await AgentPortProbe.isAnswered(preferredPort) else { return }
        guard opening == asked, server != nil else { return }
        let reason = "Another program took \(appName)'s port."
        portWasTaken = true
        reloadToken()
        if tokenHandedOut { makeNewToken(because: reason) }
        reloadAccesses()
        for access in accesses where access.standing(at: now()) == .active { revokeAccess(access.id, because: reason) }
    }

    #else
    private func open() {}   // a release build for iPad
    func close() {}
    #endif

    /// 32 random bytes as hex, from the system's generator.
    nonisolated static func makeToken() -> String {
        var generator = SystemRandomNumberGenerator()
        return (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &generator)) }.joined()
    }

    // MARK: Windows

    /// A window appeared. `summary` is its one line in `list_windows` (the door adds `id`). A second call for the same state keeps
    /// its name.
    public func enroll(_ state: AnyObject, summary: @escaping () -> [String: Any]) {
        windows.removeAll { $0.state == nil }
        guard !windows.contains(where: { $0.state === state }) else { return }
        windows.append(Enrolled(id: "w\(nextWindowNumber)", state: state, summary: summary))
        nextWindowNumber += 1
    }

    /// A window closed.
    public func withdraw(_ state: AnyObject) {
        windows.removeAll { $0.state == nil || $0.state === state }
    }

    /// The open windows, oldest first, each with its summary line.
    var liveWindows: [(window: AgentWindow, summary: [String: Any])] {
        windows.compactMap { enrolled in
            guard let state = enrolled.state else { return nil }
            var line = enrolled.summary()
            line["id"] = enrolled.id
            return (AgentWindow(id: enrolled.id, state: state), line)
        }
    }

    /// The open window named `id`.
    func liveWindow(_ id: String) -> AgentWindow? {
        guard let state = windows.first(where: { $0.id == id })?.state else { return nil }
        return AgentWindow(id: id, state: state)
    }

    /// The name of the window whose state is `state`.
    func windowID(of state: AnyObject) -> String? { windows.first { $0.state === state }?.id }

    // MARK: Requests

    /// Answers one request: the gate first, then the route.
    func respond(to request: AgentHTTPRequest) -> AgentHTTPResponse {
        guard case .listening(let port) = status else { return .error(503, "The agent door is closed.") }
        return answer(request, port: port)
    }

    func answer(_ request: AgentHTTPRequest, port: UInt16) -> AgentHTTPResponse {
        switch admit(request, port: port) {
        case .success(let accessID):
            requestCount += 1
            return route(request, as: accessID)
        case .failure(let refusal):
            return refusal.response
        }
    }

    /// Which answer a request gets, the gate passed. `accessID` says who asks; left out (tests), the connection command's token.
    func route(_ request: AgentHTTPRequest, as accessID: String = AgentAccess.connectionID) -> AgentHTTPResponse {
        if request.path == "/mcp" { return mcpResponse(to: request, as: accessID) }
        guard request.method == "GET" else { return .error(405, "Every /v1 route is a GET; tools that act run through MCP (POST /mcp).") }
        let parts = request.path.split(separator: "/").map(String.init)
        let tools = allTools
        switch parts {
        case ["v1"]:
            return .json(["app": appName, "app_version": appVersion, "api": Self.apiVersion,
                          "access": tools.contains(where: \.acts) && allowsRuns && mayRun(accessID) ? "look and run" : "read-only",
                          "tools": tools.map(\.name)])
        case ["v1", "tools"]:
            return .json(["tools": tools.map(\.descriptor)])
        case let path where path.count == 3 && path[0] == "v1" && path[1] == "tools":
            guard let tool = tools.first(where: { $0.name == path[2] }) else {
                return .error(404, "No tool \(path[2]). GET /v1/tools lists them.")
            }
            guard !tool.acts else { return .error(405, "\(tool.name) changes a window, so it runs through MCP (POST /mcp), not a GET.") }
            return run(tool, query: request.query, as: accessID)
        default:
            return .error(404, "Unknown path. GET /v1 says what this door answers.")
        }
    }

    private var howToAllowRuns: String {
        #if DEBUG && !os(macOS)
        if servesATest { return "The test that opened the door allows it with \(Self.testRunsVariable)=1." }
        #endif
        return "The person can allow it with \"Let agents run analyses\" in \(appName)'s Settings > Agents."
    }

    func run(_ tool: AgentTool, query: [String: String], as accessID: String) -> AgentHTTPResponse {
        if tool.acts, !mayRun(accessID) {
            return .error(403, "This access lets an agent look but not run analyses, so \(tool.name) was not run. The person can make "
                + "one that runs in \(appName)'s Settings > Agents.")
        }
        // Ending a job is always allowed: the switch may have gone off while it ran.
        if tool.acts, !allowsRuns, tool.name != Self.cancelJobName {
            return .error(403, "\(appName) lets agents look but not run analyses. \(howToAllowRuns)")
        }
        if let problem = tool.problem(with: query) { return .error(400, problem) }
        var window: AgentWindow?
        if tool.input != .noWindow {
            switch resolveWindow(query["window"]) {
            case .success(let found): window = found
            case .failure(let refusal): return refusal.response
            }
        }
        let call = AgentToolCall(window: window, scale: Self.scale(query["scale"]), arguments: query, accessID: accessID)
        switch tool.run(call) {
        case .json(let object): return .json(object)
        case .encodedJSON(let data): return .json(encoded: data)
        case .png(let data): return .png(data)
        case .refusal(let status, let message): return .error(status, message)
        }
    }

    struct Refusal: Error {
        let response: AgentHTTPResponse
    }

    /// The window `id` names; with none (or `current`), the only open window.
    private func resolveWindow(_ id: String?) -> Result<AgentWindow, Refusal> {
        let open = liveWindows
        guard let id, !id.isEmpty, id != "current" else {
            if open.count == 1 { return .success(open[0].window) }
            if open.isEmpty { return .failure(Refusal(response: .error(404, "No \(appName) window is open."))) }
            let names = open.map { "\($0.window.id) (\($0.summary["file_name"] as? String ?? "no file"))" }.joined(separator: ", ")
            return .failure(Refusal(response: .error(409, "Several windows are open; name one: \(names).")))
        }
        guard let found = open.first(where: { $0.window.id == id }) else {
            return .failure(Refusal(response: .error(404, "No window \(id). list_windows lists the open windows.")))
        }
        return .success(found.window)
    }

    /// `scale` 1, 2 or 3; anything else is 1.
    nonisolated static func scale(_ stated: String?) -> Int {
        guard let value = stated.flatMap({ Int($0) }), (1...3).contains(value) else { return 1 }
        return value
    }
}
