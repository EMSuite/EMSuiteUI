// The shared agent door: reading a request, who may ask, the routes, the tool slot, the window list, and the whole way once over
// the loopback address. The apps' own tools are tested in each app.

import CoreGraphics
import Foundation
import Network
import XCTest
@testable import ShellAgentDoor

private nonisolated struct DoorDidNotOpen: Error {
    let status: String
}

/// Stands in for an app's window state.
private final class Probe {
    let file: String
    init(_ file: String) { self.file = file }
}

nonisolated final class AgentDoorTests: XCTestCase {

    // MARK: Reading a request

    @MainActor func testAWholeRequestIsReadWithItsPathQueryAndHeaders() {
        let bytes = Data("GET /v1/tools/get_image?window=w1&scale=2 HTTP/1.1\r\nHost: 127.0.0.1:5000\r\nAuthorization: Bearer abc\r\n\r\n".utf8)
        guard case .request(let request) = AgentHTTP.parse(bytes) else { return XCTFail("not read as a request") }
        XCTAssertEqual(request.method, "GET")
        XCTAssertEqual(request.path, "/v1/tools/get_image")
        XCTAssertEqual(request.query, ["window": "w1", "scale": "2"])
        XCTAssertEqual(request.headers["host"], "127.0.0.1:5000")
        XCTAssertEqual(request.headers["authorization"], "Bearer abc")
        XCTAssertTrue(request.body.isEmpty)
    }

    /// Bytes arrive in pieces: until the blank line and the stated body are there, the answer is "more", never a guess.
    @MainActor func testARequestInPiecesWaitsForItsEndAndItsBody() {
        let whole = Data("POST /v1/x HTTP/1.1\r\nHost: h\r\nContent-Length: 5\r\n\r\nhello".utf8)
        for cut in [10, whole.count - 6, whole.count - 1] {
            XCTAssertEqual(AgentHTTP.parse(whole.prefix(cut)), .incomplete, "cut at \(cut)")
        }
        guard case .request(let request) = AgentHTTP.parse(whole) else { return XCTFail("not read as a request") }
        XCTAssertEqual(request.body, Data("hello".utf8))
        let padded = Data("xx".utf8) + whole
        XCTAssertEqual(AgentHTTP.parse(padded.dropFirst(2)), .request(request), "a slice that does not start at 0 reads the same")
    }

    @MainActor func testWhatIsNotARequestIsRefusedByName() {
        func malformed(_ text: String) -> Bool {
            if case .malformed = AgentHTTP.parse(Data(text.utf8)) { return true }
            return false
        }
        XCTAssertTrue(malformed("hello\r\n\r\n"))
        XCTAssertTrue(malformed("GET nopath HTTP/1.1\r\n\r\n"))
        XCTAssertTrue(malformed("GET / HTTP/1.1\r\nbroken header\r\n\r\n"))
        XCTAssertTrue(malformed("POST / HTTP/1.1\r\nContent-Length: many\r\n\r\n"))
        XCTAssertTrue(malformed("POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n"))
        XCTAssertTrue(malformed("POST / HTTP/1.1\r\nContent-Length: \(AgentHTTP.maximumBodyBytes + 1)\r\n\r\n"))
        // Two of a header that decides who may ask or where the request ends (EMSuiteUI#128); two of another are nobody's business.
        for twice in ["Host: a\r\nhost: b", "Authorization: Bearer a\r\nAuthorization: Bearer b", "Origin:\r\nOrigin: a",
                      "Content-Length: 0\r\nContent-Length: 0"] {
            XCTAssertTrue(malformed("GET / HTTP/1.1\r\n\(twice)\r\n\r\n"), twice)
        }
        XCTAssertFalse(malformed("GET / HTTP/1.1\r\nAccept: a\r\nAccept: b\r\n\r\n"))
        XCTAssertTrue(malformed("GET /" + String(repeating: "a", count: AgentHTTP.maximumHeaderBytes + 10)), "headers that never end are cut off")
    }

    @MainActor func testAResponseStatesItsLengthAndClosesTheConnection() {
        let response = AgentHTTPResponse.json(["b": 1, "a": "x"])
        let wire = String(decoding: response.serialized(), as: UTF8.self)
        XCTAssertTrue(wire.hasPrefix("HTTP/1.1 200 OK\r\n"))
        XCTAssertTrue(wire.contains("Content-Length: \(response.body.count)\r\n"))
        XCTAssertTrue(wire.contains("Connection: close\r\n"))
        XCTAssertTrue(wire.hasSuffix("\r\n\r\n{\"a\":\"x\",\"b\":1}"), "sorted keys, the body after one blank line")
        XCTAssertEqual(AgentHTTPResponse.json(["x": Double.nan]).status, 500, "a number JSON cannot carry is a 500, not an exception")
    }

    // MARK: Who may ask

    private func request(_ path: String = "/v1", method: String = "GET", token: String? = "secret", host: String = "127.0.0.1:5000",
                         origin: String? = nil, query: [String: String] = [:]) -> AgentHTTPRequest {
        var headers = ["host": host]
        if let token { headers["authorization"] = "Bearer \(token)" }
        if let origin { headers["origin"] = origin }
        return AgentHTTPRequest(method: method, path: path, query: query, headers: headers)
    }

    /// Mutation: drop any one of the three checks in `AgentDoorGate.refusal` and one line here goes red.
    @MainActor func testOnlyTheTokenHolderOnThisMacPasses() {
        func status(_ request: AgentHTTPRequest) -> Int? { AgentDoorGate.refusal(for: request, token: "secret", port: 5000)?.status }
        XCTAssertNil(status(request()))
        XCTAssertNil(status(request(host: "localhost:5000")))
        XCTAssertNil(status(request(host: "LocalHost:5000")), "a host name has no case")
        XCTAssertEqual(status(request(token: nil)), 401)
        XCTAssertEqual(status(request(token: "secreT")), 401)
        XCTAssertEqual(status(request(token: "secret-and-more")), 401)
        XCTAssertEqual(status(request(host: "evil.example:5000")), 403, "a page that reached the port through its own DNS name")
        XCTAssertEqual(status(request(host: "127.0.0.1:5001")), 403)
        XCTAssertEqual(status(request(origin: "https://example.com")), 403, "a web page, token or not")
        XCTAssertEqual(AgentDoorGate.refusal(for: request(token: ""), token: "", port: 5000)?.status, 401, "an empty token opens nothing")
    }

    // MARK: Routes and the tool slot

    @MainActor private func door(_ windows: [Probe] = []) -> AgentDoor {
        let door = AgentDoor(appName: "TestApp", appVersion: "1.0", preferredPort: 0, defaults: Self.freshDefaults())
        door.register([
            AgentTool(name: "get_file", title: "File", summary: "The window's file.", input: .window) { call in
                guard let probe = call.window?.state as? Probe else { return .refusal(status: 500, message: "not a probe") }
                return .json(["file": probe.file, "window": call.window?.id ?? ""])
            },
            AgentTool(name: "get_scale", title: "Scale", summary: "The scale asked for.", input: .windowPicture) { call in
                .json(["scale": call.scale])
            },
            AgentTool(name: "get_nothing", title: "Nothing", summary: "Nothing yet.", input: .noWindow) { _ in
                .refusal(status: 404, message: "Nothing to show yet.")
            },
        ])
        for probe in windows { door.enroll(probe) { ["file_name": probe.file] } }
        return door
    }

    private func object(_ response: AgentHTTPResponse) throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: response.body) as? [String: Any])
    }

    @MainActor func testTheDoorIsReadOnlyAndNamesItsTools() throws {
        let door = door()
        XCTAssertEqual(door.route(request(method: "POST")).status, 405, "the /v1 routes are GETs")
        XCTAssertEqual(door.route(request("/")).status, 404)
        XCTAssertEqual(door.route(request("/v1/nothing")).status, 404)
        XCTAssertEqual(door.route(request("/v1/tools/no_such_tool")).status, 404)
        let index = try object(door.route(request("/v1")))
        XCTAssertEqual(index["access"] as? String, "read-only")
        XCTAssertEqual(index["app"] as? String, "TestApp")
        XCTAssertEqual(index["tools"] as? [String], ["list_windows", "get_file", "get_scale", "get_nothing"], "the door's own first, then the app's in order")
    }

    /// `/v1/tools` is what MCP's `tools/list` answers: the shape must be MCP's.
    @MainActor func testToolsAreDescribedInMCPsShape() throws {
        let tools = try XCTUnwrap(try object(door().route(request("/v1/tools")))["tools"] as? [[String: Any]])
        XCTAssertEqual(tools.count, 4)
        for tool in tools {
            XCTAssertNotNil(tool["name"] as? String)
            XCTAssertNotNil(tool["description"] as? String)
            let schema = try XCTUnwrap(tool["inputSchema"] as? [String: Any])
            XCTAssertEqual(schema["type"] as? String, "object")
            XCTAssertEqual((tool["annotations"] as? [String: Any])?["readOnlyHint"] as? Bool, true)
        }
        func properties(_ name: String) -> [String] {
            let tool = tools.first { $0["name"] as? String == name }
            return ((tool?["inputSchema"] as? [String: Any])?["properties"] as? [String: Any])?.keys.sorted() ?? ["missing"]
        }
        XCTAssertEqual(properties("list_windows"), [])
        XCTAssertEqual(properties("get_file"), ["window"])
        XCTAssertEqual(properties("get_scale"), ["scale", "window"])
    }

    /// No window named: the only open one. With none or several, the refusal says which there are.
    @MainActor func testAToolFindsItsWindow() throws {
        let a = Probe("a.h5"), b = Probe("b.h5")
        XCTAssertEqual(door().route(request("/v1/tools/get_file")).status, 404, "no window open")
        let one = door([a])
        XCTAssertEqual(try object(one.route(request("/v1/tools/get_file")))["file"] as? String, "a.h5")
        XCTAssertEqual(try object(one.route(request("/v1/tools/get_file", query: ["window": "current"])))["file"] as? String, "a.h5")
        let two = door([a, b])
        let ambiguous = two.route(request("/v1/tools/get_file"))
        XCTAssertEqual(ambiguous.status, 409)
        XCTAssertTrue(String(decoding: ambiguous.body, as: UTF8.self).contains("w2 (b.h5)"), "the refusal names the windows")
        XCTAssertEqual(try object(two.route(request("/v1/tools/get_file", query: ["window": "w2"])))["file"] as? String, "b.h5")
        XCTAssertEqual(two.route(request("/v1/tools/get_file", query: ["window": "w9"])).status, 404)
        XCTAssertEqual(two.route(request("/v1/tools/get_nothing")).status, 404, "a tool's refusal keeps its status")
        let list = try XCTUnwrap(try object(two.route(request("/v1/tools/list_windows")))["windows"] as? [[String: Any]])
        XCTAssertEqual(list.map { $0["id"] as? String }, ["w1", "w2"])
        XCTAssertEqual(list.map { $0["file_name"] as? String }, ["a.h5", "b.h5"])
    }

    /// A misspelt input is named, never ignored: the call would run with a setting the agent did not choose (EMSuiteUI#128).
    /// `window` and `scale` are the door's own and pass everywhere, as clients add them to every call.
    /// Red under: `AgentTool.problem(with:)` without its first check.
    @MainActor func testAnInputTheToolDoesNotHaveIsRefused() throws {
        let door = door([Probe("a.h5")])
        let wrong = door.route(request("/v1/tools/get_file", query: ["file": "b.h5"]))
        XCTAssertEqual(wrong.status, 400)
        XCTAssertEqual(try object(wrong)["error"] as? String, "get_file takes no file.")
        XCTAssertEqual(door.route(request("/v1/tools/list_windows", query: ["window": "w1", "scale": "2"])).status, 200)
        let tool = AgentTool(name: "run_fit", title: "Fit", summary: "Fits.", input: .window,
                             parameters: [AgentParameter("order", .number(1...5), summary: "The order.")], acts: true) { _ in .json([:]) }
        XCTAssertEqual(tool.problem(with: ["ordre": "2"]), "run_fit takes no ordre. It takes order.")
        XCTAssertNil(tool.problem(with: ["order": "2", "window": "w1"]))
    }

    @MainActor func testAPictureScaleIsOneTwoOrThree() throws {
        let door = door([Probe("a.h5")])
        func scale(_ stated: String?) throws -> Int? {
            try object(door.route(request("/v1/tools/get_scale", query: stated.map { ["scale": $0] } ?? [:])))["scale"] as? Int
        }
        XCTAssertEqual(try scale(nil), 1)
        XCTAssertEqual(try scale("2"), 2)
        XCTAssertEqual(try scale("3"), 3)
        XCTAssertEqual(try scale("4"), 1)
        XCTAssertEqual(try scale("x"), 1)
    }

    @MainActor func testAPNGIsWrittenFromAPicture() throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 4, height: 3, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        guard case .png(let data) = AgentJSON.picture(context.makeImage()) else { return XCTFail("no PNG") }
        XCTAssertEqual(Array(data.prefix(4)), [0x89, 0x50, 0x4E, 0x47])
        guard case .refusal(let status, _) = AgentJSON.picture(nil) else { return XCTFail("no picture is a refusal") }
        XCTAssertEqual(status, 500)
        XCTAssertTrue(AgentJSON.number(Double.nan) is NSNull)
        XCTAssertEqual(AgentJSON.number(Float(2.5)) as? Double, 2.5)
    }

    @MainActor func testToolNamesAreMCPsShape() {
        XCTAssertTrue(AgentTool.isValidName("get_result_image2"))
        XCTAssertFalse(AgentTool.isValidName(""))
        XCTAssertFalse(AgentTool.isValidName("Get"))
        XCTAssertFalse(AgentTool.isValidName("get/image"))
        XCTAssertFalse(AgentTool.isValidName("get-image"))
    }

    // MARK: Windows and Settings

    @MainActor func testWindowsAreNamedInOrderAndForgottenWhenTheyClose() {
        let door = door()
        let first = Probe("1"), second = Probe("2")
        door.enroll(first) { [:] }; door.enroll(second) { [:] }; door.enroll(first) { [:] }
        XCTAssertEqual(door.liveWindows.map { $0.window.id }, ["w1", "w2"])
        door.withdraw(first)
        XCTAssertEqual(door.liveWindows.map { $0.window.id }, ["w2"])
        door.enroll(first) { [:] }
        XCTAssertEqual(door.liveWindows.map { $0.window.id }, ["w2", "w3"], "a name is never given twice")
    }

    @MainActor func testAWindowThatIsGoneIsNotListed() {
        let door = door()
        do {
            let passing = Probe("gone")
            door.enroll(passing) { [:] }
            XCTAssertEqual(door.liveWindows.count, 1)
        }
        XCTAssertEqual(door.liveWindows.count, 0, "the door holds a window weakly")
    }

    #if os(macOS)
    @MainActor func testTheStatusRowSaysWhatTheDoorIsDoing() {
        XCTAssertEqual(AgentDoorSettingsSection.statusText(.off, requests: 0), "Off")
        XCTAssertEqual(AgentDoorSettingsSection.statusText(.listening(port: 5000), requests: 0), "On (port 5000), no agent has asked yet")
        XCTAssertEqual(AgentDoorSettingsSection.statusText(.listening(port: 5000), requests: 1), "On (port 5000), 1 request answered")
        XCTAssertEqual(AgentDoorSettingsSection.statusText(.listening(port: 5000), requests: 3), "On (port 5000), 3 requests answered")
        XCTAssertEqual(AgentDoorSettingsSection.statusText(.failed("no"), requests: 0), "Could not open: no")
        XCTAssertTrue(AgentDoorSettingsSection.explanation(appName: "macTEM", canSee: "images").contains("cannot change anything"))
        let runs = AgentDoorSettingsSection.explanation(appName: "mac4DSTEM", canSee: "maps", canRun: "run disk detection")
        XCTAssertTrue(runs.contains("it can also run disk detection"))
        XCTAssertTrue(runs.contains("Stop in the window cancels it"))
        XCTAssertFalse(runs.contains("cannot change anything"))
    }
    #endif

    @MainActor func testTheTokenIsNewAndLong() {
        let a = AgentDoor.makeToken(), b = AgentDoor.makeToken()
        XCTAssertEqual(a.count, 64)
        XCTAssertNotEqual(a, b)
        XCTAssertTrue(a.allSatisfy(\.isHexDigit))
    }

    // MARK: The whole way once

    /// A suite of its own per door, removed after the test.
    nonisolated private static func freshDefaults() -> UserDefaults {
        let suite = "agent-door-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    /// The token is made once and kept, so a copied command stays good across launches; New Token replaces it.
    /// Red under: a token made each time the door opens (the old design), or New Token that does not persist.
    @MainActor func testTheTokenIsKeptUntilANewOneIsMade() {
        let defaults = Self.freshDefaults()
        let first = AgentDoor(appName: "TestApp", appVersion: "1.0", preferredPort: 0, defaults: defaults)
        XCTAssertTrue(AgentDoor.isToken(first.token))
        let again = AgentDoor(appName: "TestApp", appVersion: "1.0", preferredPort: 0, defaults: defaults)
        XCTAssertEqual(again.token, first.token, "the same token after a relaunch")
        again.makeNewToken()
        XCTAssertNotEqual(again.token, first.token)
        XCTAssertEqual(AgentDoor(appName: "TestApp", appVersion: "1.0", preferredPort: 0, defaults: defaults).token, again.token)
        defaults.set("not a token", forKey: AgentDoor.tokenKey)
        XCTAssertTrue(AgentDoor.isToken(AgentDoor(appName: "TestApp", appVersion: "1.0", preferredPort: 0, defaults: defaults).token),
                      "a damaged stored token is replaced")
    }

    @MainActor private func waitUntilOpen(_ door: AgentDoor) async throws -> UInt16 {
        for _ in 0..<250 where door.status == .starting || door.status == .off { try await Task.sleep(for: .milliseconds(20)) }
        guard case .listening(let port) = door.status else { throw DoorDidNotOpen(status: "\(door.status)") }
        return port
    }

    /// The door takes the app's port when it is free; a second door asking for the same port gets another, and says which.
    /// Red under: the preferred port ignored (the first assertion), or a taken port ending in "Could not open" (the second).
    @MainActor func testTheAppsPortIsAskedForFirstAndATakenOneIsReplaced() async throws {
        // A port that is free now: the system's pick, released again.
        let probe = AgentDoor(appName: "TestApp", appVersion: "1.0", preferredPort: 0, defaults: Self.freshDefaults())
        probe.setEnabled(true)
        let free = try await waitUntilOpen(probe)
        probe.setEnabled(false)
        try await Task.sleep(for: .milliseconds(300))

        let first = AgentDoor(appName: "TestApp", appVersion: "1.0", preferredPort: free, defaults: Self.freshDefaults())
        first.setEnabled(true)
        defer { first.setEnabled(false) }
        let taken = try await waitUntilOpen(first)
        XCTAssertEqual(taken, free, "a free preferred port is the one taken")

        let second = AgentDoor(appName: "TestApp", appVersion: "1.0", preferredPort: free, defaults: Self.freshDefaults())
        second.setEnabled(true)
        defer { second.setEnabled(false) }
        let other = try await waitUntilOpen(second)
        XCTAssertNotEqual(other, free)
    }

    /// Another program on the app's port may have been sent the keys given out before: they are shut out and the pane says so. A second
    /// copy of the same app is no stranger, and a port nobody answers on was taken by nobody (EMSuite#202).
    /// Red under: the fallback to another port without `shutOutIfThePortIsTaken`, or that without `anotherCopyRuns`.
    @MainActor func testAStrangerOnTheAppsPortShutsOutTheKeysGivenOut() async throws {
        let stranger = AgentDoor(appName: "Other", appVersion: "1.0", preferredPort: 0, defaults: Self.freshDefaults())
        stranger.setEnabled(true)
        defer { stranger.setEnabled(false) }
        let port = try await waitUntilOpen(stranger)

        for copyRuns in [true, false] {
            let door = AgentDoor(appName: "TestApp", appVersion: "1.0", preferredPort: port, defaults: Self.freshDefaults())
            door.anotherCopyRuns = { copyRuns }
            door.noteTokenHandedOut()
            let token = door.token
            let access = door.createAccess(name: "Reader", scope: .look).access
            door.setEnabled(true)
            defer { door.setEnabled(false) }
            let other = try await waitUntilOpen(door)
            XCTAssertNotEqual(other, port)
            for _ in 0..<(copyRuns ? 25 : 250) where !door.portWasTaken { try await Task.sleep(for: .milliseconds(20)) }
            XCTAssertEqual(door.portWasTaken, !copyRuns)
            XCTAssertEqual(door.token == token, copyRuns)
            XCTAssertEqual(door.tokenHandedOut, copyRuns)
            XCTAssertEqual(door.accesses.first { $0.id == access.id }?.standing(at: Date()) == .active, copyRuns)
        }
        #if os(macOS)
        XCTAssertTrue(AgentDoorSettingsSection.portTakenText(appName: "TestApp", port: port).contains("port \(port)"))
        #endif
    }

    /// Off and on in quick succession, the door may find its own closing listener on the port. That is no stranger.
    /// Red under: the look at the port without the wait for the door's own socket, when the second opening loses the race.
    @MainActor func testTheDoorIsNoStrangerToItself() async throws {
        let first = AgentDoor(appName: "TestApp", appVersion: "1.0", preferredPort: 0, defaults: Self.freshDefaults())
        first.setEnabled(true)
        let free = try await waitUntilOpen(first)
        first.setEnabled(false)
        try await Task.sleep(for: .milliseconds(300))

        let door = AgentDoor(appName: "TestApp", appVersion: "1.0", preferredPort: free, defaults: Self.freshDefaults())
        door.anotherCopyRuns = { false }
        door.noteTokenHandedOut()
        let token = door.token
        defer { door.setEnabled(false) }
        for _ in 0..<5 {
            door.setEnabled(true)
            _ = try await waitUntilOpen(door)
            door.setEnabled(false)
        }
        door.setEnabled(true)
        _ = try await waitUntilOpen(door)
        try await Task.sleep(for: .milliseconds(1500))
        XCTAssertFalse(door.portWasTaken)
        XCTAssertEqual(door.token, token)
    }

    @MainActor func testAPortIsAnsweredOnlyWhileSomeoneListens() async throws {
        let door = AgentDoor(appName: "TestApp", appVersion: "1.0", preferredPort: 0, defaults: Self.freshDefaults())
        door.setEnabled(true)
        let port = try await waitUntilOpen(door)
        let open = await AgentPortProbe.isAnswered(port)
        XCTAssertTrue(open)
        door.setEnabled(false)
        try await Task.sleep(for: .milliseconds(300))
        let shut = await AgentPortProbe.isAnswered(port)
        XCTAssertFalse(shut)
    }

    /// A program that opens connections and says nothing does not keep an agent out (EMSuiteUI#128).
    /// Red under: the newcomer turned away at the cap, as before.
    @MainActor func testSilentConnectionsMakeRoomForAnAgent() async throws {
        let server = AgentDoorServer { _ in .json(["here": true]) }
        server.start()
        defer { server.stop() }
        for _ in 0..<250 where server.state == .starting { try await Task.sleep(for: .milliseconds(20)) }
        guard case .listening(let port) = server.state else { throw DoorDidNotOpen(status: "\(server.state)") }
        let silent = try (0..<AgentDoorServer.maximumConnections).map { _ in
            NWConnection(host: .ipv4(.loopback), port: try XCTUnwrap(NWEndpoint.Port(rawValue: port)), using: .tcp)
        }
        defer { silent.forEach { $0.cancel() } }
        silent.forEach { $0.start(queue: .main) }
        for _ in 0..<250 where server.connectionCount < silent.count { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(server.connectionCount, silent.count)

        let url = try XCTUnwrap(URL(string: "http://127.0.0.1:\(port)/v1"))
        let (_, response) = try await URLSession(configuration: .ephemeral).data(from: url)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertLessThanOrEqual(server.connectionCount, AgentDoorServer.maximumConnections)
    }

    /// The command registers the app itself as an HTTP MCP server: its address on the port in use and the token; none while the
    /// door is shut.
    @MainActor func testTheConnectionCommandCarriesPortAndToken() async throws {
        let door = AgentDoor(appName: "macTEM", appVersion: "1.0", preferredPort: 0, defaults: Self.freshDefaults())
        XCTAssertNil(door.connectionCommand())
        door.setEnabled(true)
        defer { door.setEnabled(false) }
        let port = try await waitUntilOpen(door)
        XCTAssertEqual(door.connectionCommand(),
                       "claude mcp add --transport http mactem http://127.0.0.1:\(port)/mcp --header \"Authorization: Bearer \(door.token)\"")
    }

    /// An app name with a space or other punctuation still registers as one word (guideline 5.2.5's store names have spaces).
    func testTheServerNameIsOneLowerCaseWord() {
        XCTAssertEqual(AgentDoor.serverName("mac4DSTEM"), "mac4dstem")
        XCTAssertEqual(AgentDoor.serverName("macTEM"), "mactem")
        XCTAssertEqual(AgentDoor.serverName("4DSTEM Studio"), "4dstem-studio")
        XCTAssertEqual(AgentDoor.serverName("Electron Microscopy Studio"), "electron-microscopy-studio")
        XCTAssertEqual(AgentDoor.serverName("  A — B  "), "a-b")
    }

    // MARK: MCP

    private func mcp(_ message: [String: Any]) throws -> AgentHTTPRequest {
        var asked = request("/mcp", method: "POST")
        asked.body = try JSONSerialization.data(withJSONObject: message)
        return asked
    }

    private func result(_ response: AgentHTTPResponse) throws -> [String: Any] {
        XCTAssertEqual(response.status, 200)
        return try XCTUnwrap(try object(response)["result"] as? [String: Any], String(decoding: response.body, as: UTF8.self))
    }

    /// The handshake and the list: the client's revision when the door speaks it, the tools as `/v1/tools` lists them.
    @MainActor func testMCPStartsAndListsTheTools() throws {
        let door = door()
        let started = try result(door.route(try mcp(["jsonrpc": "2.0", "id": 1, "method": "initialize",
                                                     "params": ["protocolVersion": "2025-03-26", "capabilities": [String: Any]()]])))
        XCTAssertEqual(started["protocolVersion"] as? String, "2025-03-26")
        XCTAssertEqual((started["serverInfo"] as? [String: Any])?["name"] as? String, "testapp")
        XCTAssertNotNil((started["capabilities"] as? [String: Any])?["tools"])
        let newest = try result(door.route(try mcp(["jsonrpc": "2.0", "id": 2, "method": "initialize", "params": ["protocolVersion": "1999-01-01"]])))
        XCTAssertEqual(newest["protocolVersion"] as? String, AgentDoor.mcpProtocolVersions[0])
        let listed = try result(door.route(try mcp(["jsonrpc": "2.0", "id": "a", "method": "tools/list"])))
        XCTAssertEqual((listed["tools"] as? [[String: Any]])?.compactMap { $0["name"] as? String },
                       ["list_windows", "get_file", "get_scale", "get_nothing"])
        let pong = try object(door.route(try mcp(["jsonrpc": "2.0", "id": 7, "method": "ping"])))
        XCTAssertEqual(pong["id"] as? Int, 7, "the answer carries the request's id")
    }

    /// A call runs the tool with its window and scale; a refusal is a result the agent reads (`isError`), never a protocol error.
    @MainActor func testMCPCallsRunTheToolsAndRefusalsAreReadable() throws {
        let door = door([Probe("a.h5"), Probe("b.h5")])
        func call(_ name: String, _ arguments: [String: Any] = [:]) throws -> [String: Any] {
            try result(door.route(try mcp(["jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": ["name": name, "arguments": arguments]])))
        }
        func text(_ answer: [String: Any]) -> String { ((answer["content"] as? [[String: Any]])?.first?["text"] as? String) ?? "" }
        let file = try call("get_file", ["window": "w2"])
        XCTAssertEqual(file["isError"] as? Bool, false)
        XCTAssertTrue(text(file).contains("b.h5"))
        XCTAssertTrue(text(try call("get_scale", ["window": "w1", "scale": 2])).contains("\"scale\":2"))
        let several = try call("get_file")
        XCTAssertEqual(several["isError"] as? Bool, true)
        XCTAssertTrue(text(several).contains("w1"), "the refusal names the windows to choose from")
        XCTAssertEqual(text(try call("get_nothing")), "Nothing to show yet.")
        let unknown = try object(door.route(try mcp(["jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": ["name": "rm_rf"]])))
        XCTAssertEqual((unknown["error"] as? [String: Any])?["code"] as? Int, -32602)
    }

    /// The 2026-07-28 revision: no handshake, the revision and the client's capabilities on each request, the headers agreeing
    /// with the body, `resultType` on every result. Mutation: drop a header check, the version check, or `resultType` - red.
    @MainActor func testMCPSpeaksTheStatelessRevision() throws {
        let door = door([Probe("a.h5")])
        func modern(_ method: String, _ params: [String: Any] = [:], version: String = "2026-07-28",
                    capabilities: Bool = true, headers: [String: String]? = nil) throws -> AgentHTTPResponse {
            var meta: [String: Any] = [AgentDoor.metaVersionKey: version]
            if capabilities { meta[AgentDoor.metaCapabilitiesKey] = [String: Any]() }
            var body = params
            body["_meta"] = meta
            var asked = try mcp(["jsonrpc": "2.0", "id": 9, "method": method, "params": body])
            var sent = ["mcp-protocol-version": version, "mcp-method": method]
            if method == "tools/call" { sent["mcp-name"] = params["name"] as? String ?? "" }
            for (key, value) in headers ?? sent { asked.headers[key] = value }
            return door.route(asked)
        }
        func code(_ response: AgentHTTPResponse) throws -> Int? {
            XCTAssertEqual(response.status, 400, String(decoding: response.body, as: UTF8.self))
            return (try object(response)["error"] as? [String: Any])?["code"] as? Int
        }

        let discovered = try result(try modern("server/discover"))
        XCTAssertEqual(discovered["resultType"] as? String, "complete")
        XCTAssertEqual((discovered["supportedVersions"] as? [String])?.first, "2026-07-28")
        XCTAssertTrue((discovered["supportedVersions"] as? [String] ?? []).contains("2025-06-18"), "the older clients keep working")
        XCTAssertNotNil((discovered["capabilities"] as? [String: Any])?["tools"])
        XCTAssertNotNil(discovered["instructions"])

        let listed = try result(try modern("tools/list"))
        XCTAssertEqual(listed["resultType"] as? String, "complete")
        XCTAssertEqual((listed["tools"] as? [[String: Any]])?.count, 4)
        XCTAssertEqual(listed["cacheScope"] as? String, "private")

        let called = try result(try modern("tools/call", ["name": "get_file", "arguments": [String: Any]()]))
        XCTAssertEqual(called["resultType"] as? String, "complete")
        XCTAssertEqual((called["structuredContent"] as? [String: Any])?["file"] as? String, "a.h5", "typed beside the text")

        XCTAssertEqual(try code(try modern("tools/list", version: "2099-01-01")), -32022)
        let unsupported = try object(try modern("tools/list", version: "2099-01-01"))
        XCTAssertNotNil(((unsupported["error"] as? [String: Any])?["data"] as? [String: Any])?["supported"])
        let older = try object(try modern("tools/list", version: "2025-06-18"))
        let offered = ((older["error"] as? [String: Any])?["data"] as? [String: Any])?["supported"] as? [String]
        XCTAssertEqual(offered, ["2026-07-28", "2025-11-25", "2025-03-26"], "a revision just refused is not offered again")
        XCTAssertEqual(try code(try modern("tools/list", capabilities: false)), -32602)
        XCTAssertEqual(try code(try modern("tools/list", headers: ["mcp-method": "tools/list"])), -32020, "no revision header")
        XCTAssertEqual(try code(try modern("tools/list", headers: ["mcp-protocol-version": "2026-07-28", "mcp-method": "tools/call"])),
                       -32020, "the method header disagrees")
        XCTAssertEqual(try code(try modern("tools/call", ["name": "get_file"],
                                           headers: ["mcp-protocol-version": "2026-07-28", "mcp-method": "tools/call",
                                                     "mcp-name": "get_scale"])), -32020, "the tool header disagrees")
        XCTAssertEqual(try modern("resources/list").status, 404)

        let legacy = try result(door.route(try mcp(["jsonrpc": "2.0", "id": 1, "method": "initialize",
                                                    "params": ["protocolVersion": "2025-11-25"]])))
        XCTAssertEqual(legacy["protocolVersion"] as? String, "2025-11-25", "the handshake revisions still start with initialize")
    }

    @MainActor func testMCPAnswersWhatItIsNotSent() throws {
        let door = door()
        XCTAssertEqual(door.route(try mcp(["jsonrpc": "2.0", "method": "notifications/initialized"])).status, 202, "a notification")
        XCTAssertTrue(door.route(try mcp(["jsonrpc": "2.0", "method": "notifications/initialized"])).body.isEmpty)
        XCTAssertEqual(door.route(request("/mcp")).status, 405, "no event stream")
        var garbled = request("/mcp", method: "POST")
        garbled.body = Data("{nope".utf8)
        XCTAssertEqual(door.route(garbled).status, 400)
        let unknown = try object(door.route(try mcp(["jsonrpc": "2.0", "id": 5, "method": "resources/list"])))
        XCTAssertEqual((unknown["error"] as? [String: Any])?["code"] as? Int, -32601)
    }

    /// A tool that acts runs only through MCP, only while the person allows it, and only with inputs that pass its schema; it is
    /// listed as not read-only (never destructive) so the agent's client asks the person first.
    /// Mutation: `run` ignores `runsAllowed`, the GET route runs it, or a parameter is not checked - red.
    @MainActor func testAToolThatActsRunsOnlyThroughMCPWhileThePersonAllowsIt() throws {
        let door = door([Probe("a.h5")])
        final class Calls { var arguments: [[String: String]] = [] }
        let calls = Calls()
        door.register([
            AgentTool(name: "run_detection", title: "Run detection", summary: "Detects disks.", input: .window,
                      parameters: [AgentParameter("threshold", .number(0...1), summary: "Correlation threshold.", required: true),
                                   AgentParameter("method", .choice(["fast", "full"]), summary: "How."),
                                   AgentParameter("subpixel", .boolean, summary: "Refine."),
                                   AgentParameter("count", .integer(1...9), summary: "How many.")],
                      acts: true) { call in
                calls.arguments.append(call.arguments)
                return .json(["started": true])
            },
        ])
        func call(_ arguments: [String: Any]) throws -> [String: Any] {
            try result(door.route(try mcp(["jsonrpc": "2.0", "id": 9, "method": "tools/call",
                                           "params": ["name": "run_detection", "arguments": arguments]])))
        }
        func text(_ answer: [String: Any]) -> String { ((answer["content"] as? [[String: Any]])?.first?["text"] as? String) ?? "" }

        let listed = try XCTUnwrap(try object(door.route(request("/v1/tools")))["tools"] as? [[String: Any]])
        let tool = try XCTUnwrap(listed.first { $0["name"] as? String == "run_detection" })
        let annotations = try XCTUnwrap(tool["annotations"] as? [String: Any])
        XCTAssertEqual(annotations["readOnlyHint"] as? Bool, false)
        XCTAssertEqual(annotations["destructiveHint"] as? Bool, false)
        let schema = try XCTUnwrap(tool["inputSchema"] as? [String: Any])
        XCTAssertEqual(schema["required"] as? [String], ["threshold"])
        let threshold = try XCTUnwrap((schema["properties"] as? [String: Any])?["threshold"] as? [String: Any])
        XCTAssertEqual(threshold["type"] as? String, "number")
        XCTAssertEqual(threshold["maximum"] as? Double, 1)

        let refused = try call(["threshold": 0.5])
        XCTAssertEqual(refused["isError"] as? Bool, true)
        XCTAssertTrue(text(refused).contains("Let agents run analyses"), "the refusal says how to allow it")
        XCTAssertEqual(try object(door.route(request("/v1")))["access"] as? String, "read-only")
        door.runsAllowed = true
        XCTAssertEqual(try object(door.route(request("/v1")))["access"] as? String, "look and run")
        XCTAssertEqual(door.route(request("/v1/tools/run_detection")).status, 405, "never from a GET")
        XCTAssertTrue(calls.arguments.isEmpty)

        XCTAssertTrue(text(try call([:])).contains("threshold is required"))
        XCTAssertTrue(text(try call(["threshold": 2])).contains("between 0.0 and 1.0"))
        XCTAssertTrue(text(try call(["threshold": "high"])).contains("must be a number"))
        XCTAssertTrue(text(try call(["threshold": 0.5, "method": "slow"])).contains("one of fast, full"))
        XCTAssertTrue(text(try call(["threshold": 0.5, "count": 2.5])).contains("whole number"))
        // EMS#1195: a list or an object used to be dropped silently, so the call ran as if the argument were not given.
        let asList = try call(["threshold": 0.5, "method": ["fast", "full"]])
        XCTAssertEqual(asList["isError"] as? Bool, true)
        XCTAssertTrue(text(asList).contains("method must be text, a number or true/false, not a list"), text(asList))
        XCTAssertTrue(text(try call(["threshold": ["value": 0.5]])).contains("threshold must be text, a number or true/false, not an object"))
        XCTAssertTrue(calls.arguments.isEmpty, "nothing ran on a refused input")

        let started = try call(["threshold": 0.25, "method": "full", "subpixel": true, "count": 3])
        XCTAssertEqual(started["isError"] as? Bool, false)
        XCTAssertEqual(calls.arguments, [["threshold": "0.25", "method": "full", "subpixel": "true", "count": "3"]])
    }

    /// A picture comes back as MCP image content, base64 PNG.
    @MainActor func testMCPPicturesAreImages() throws {
        let answer = AgentDoor.toolResult(.png(Data([0x89, 0x50, 0x4E, 0x47])))
        let content = try XCTUnwrap((answer["content"] as? [[String: Any]])?.first)
        XCTAssertEqual(content["type"] as? String, "image")
        XCTAssertEqual(content["mimeType"] as? String, "image/png")
        XCTAssertEqual(content["data"] as? String, Data([0x89, 0x50, 0x4E, 0x47]).base64EncodedString())
        XCTAssertEqual(AgentDoor.query(["window": "w3", "scale": 2.0]), ["window": "w3", "scale": "2"])
        XCTAssertEqual(AgentDoor.query(["window": "w3", "scale": NSNull()]), ["window": "w3"], "null is left out")
        XCTAssertNil(AgentDoor.wronglyTyped(["window": "w3", "scale": 2.0, "on": true, "none": NSNull()]))
        XCTAssertEqual(AgentDoor.wronglyTyped(["b": ["x": 1], "a": ["Fe", "Ni"]]),
                       "a must be text, a number or true/false, not a list. Give several values as one text, e.g. \"Fe, Ni\".")
    }

    /// The door opens on the loopback address, answers the token holder and refuses a request without the token.
    @MainActor func testTheOpenDoorAnswersOverTheLoopbackAddress() async throws {
        let door = AgentDoor(appName: "TestApp", appVersion: "1.0", preferredPort: 0, defaults: Self.freshDefaults())
        let probe = Probe("a.h5")
        door.enroll(probe) { ["file_name": probe.file] }
        door.setEnabled(true)
        defer { door.setEnabled(false) }
        let port = try await waitUntilOpen(door)
        let token = door.token

        let session = URLSession(configuration: .ephemeral)
        var asked = URLRequest(url: try XCTUnwrap(URL(string: "http://127.0.0.1:\(port)/v1/tools/list_windows")))
        asked.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: asked)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        let list = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual((list["windows"] as? [[String: Any]])?.first?["id"] as? String, "w1")
        XCTAssertEqual(door.requestCount, 1)

        let (_, refused) = try await session.data(for: URLRequest(url: try XCTUnwrap(URL(string: "http://127.0.0.1:\(port)/v1/tools"))))
        XCTAssertEqual((refused as? HTTPURLResponse)?.statusCode, 401)
        XCTAssertEqual(door.requestCount, 1, "a refused request is not counted as answered")

        var mcpCall = URLRequest(url: try XCTUnwrap(URL(string: "http://127.0.0.1:\(port)/mcp")))
        mcpCall.httpMethod = "POST"
        mcpCall.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        mcpCall.setValue("application/json", forHTTPHeaderField: "Content-Type")
        mcpCall.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        mcpCall.httpBody = Data(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list_windows","arguments":{}}}"#.utf8)
        let (mcpData, mcpResponse) = try await session.data(for: mcpCall)
        XCTAssertEqual((mcpResponse as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertTrue(String(decoding: mcpData, as: UTF8.self).contains("a.h5"), "MCP over the loopback address, as Claude Code asks")

        door.setEnabled(false)
        XCTAssertEqual(door.status, .off)
        XCTAssertEqual(door.token, token, "closing keeps the token")
    }
}
