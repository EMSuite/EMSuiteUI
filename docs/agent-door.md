# The agent door

A local API in mac4DSTEM and macTEM through which an agent on the same Mac (Claude, Codex, a script) looks at what the app's
windows show. The app is the MCP server itself (MCP's Streamable HTTP transport at `/mcp`), so nothing is installed beside it
and the App Store build has the whole door. Tools look; a tool that acts runs only behind a second switch.

## The pieces

- `ShellAgentDoor` (this package): the listener (Network.framework, 127.0.0.1 only), who may ask, the token and the connection command,
  named accesses, the list of
  open windows, the routes, and the Settings section. It knows no app: an app registers its tools (`AgentTool`) and enrols each
  window with a one-line summary.
- `ShellEDXAgent` (this package): the shared EDS room's tools (`get_eds`, `set_eds`, `run_eds`), written once; an app registers
  `EDXAgentTools.tools { window in ... }` with how a window reaches its `EDXSession`. The map display tools (`get_eds_display`,
  `set_eds_display`, `read_eds_point`, `get_eds_figure`) are `EDXDisplayAgentTools.tools { window in (session, roomState) }`: they read and set the
  room's own `MapAppearance`, so the person sees the agent's colours at once and changes them back in the same popover.
- The app: its tools (what a window holds, its pictures from the app's own export code), the preference that keeps the switch,
  and `com.apple.security.network.server` in its entitlements.
- The agent: any MCP client that speaks Streamable HTTP with a header (Claude Code, Cursor, VS Code). For Claude Code,
  Settings > Agents > Copy Connection Command copies
  `claude mcp add --transport http <app> http://127.0.0.1:<port>/mcp --header "Authorization: Bearer <token>"`, pasted into
  Terminal once.
- Claude desktop: its connectors are reached from Anthropic's servers, so they cannot see this Mac, and its local servers are
  programs it starts over stdio. `DesktopExtension/` is a Claude desktop extension per app (`macEM.mcpb`, `mac4DSTEM.mcpb`,
  the MCPB format): a double click installs it, Claude asks for the connection command (paste what Copy Connection Command
  copied), and a small Node script (Node's standard library only; Claude desktop brings Node) carries each message to the
  app's `/mcp` and back. It keeps nothing and talks to no other computer. `DesktopExtension/pack.sh` packs both;
  CI tests the script against a stand-in door and uploads the two files.

## Connecting Codex

Codex (the ChatGPT desktop app, the Codex CLI and the IDE extension) reads its MCP servers from one file,
`~/.codex/config.toml`, so one entry serves all three. The door is a Streamable HTTP server with a bearer token, which Codex
takes from the config file, not from `codex mcp add` (that documents OAuth only). Settings > Agents > Copy Connection Command
gives the URL and the token; put them in the file by hand:

```toml
[mcp_servers.mac4dstem]
url = "http://127.0.0.1:47811/mcp"
http_headers = { "Authorization" = "Bearer <token from Settings > Agents>" }

[mcp_servers.macem]
url = "http://127.0.0.1:47812/mcp"
http_headers = { "Authorization" = "Bearer <token from Settings > Agents>" }
```

- The token sits in a file only this user reads, like an API key. `bearer_token_env_var = "MAC4DSTEM_TOKEN"` keeps it out of
  the file, but a Mac app started from the Dock does not see variables set in a shell profile, so the desktop app may not find
  it; the CLI started from Terminal does. New Token in the app shuts out the old line; paste the new one.
- If the port in Settings > Agents is not the app's own (another program held it), use the one shown there.
- Acting tools are marked `readOnlyHint: false`; `default_tools_approval_mode = "prompt"` makes Codex ask the person before
  each call, whatever the client's default.
- Codex compacts a tool's input schema above `tool_input_schema_max_bytes` (5,000 bytes by default); the door's largest
  schemas (`set_disk_detection`, `set_phase_mapping`) are the ones to check if a parameter goes missing.
- Not checked yet (MacEMUI#104): whether Codex hands the door's picture answers (MCP image content) to the model, and that it
  takes the door's plain JSON answers without an event stream. If pictures do not reach the model, the agent judges by
  numbers: `get_pattern_values`, `get_detected_disks`, `get_window`.

## Named access

An app that passes `accessList: true` to `AgentDoorSettingsSection` shows "Who has access" under the switches: one row each with
name, scope, end, last use and Revoke. New Access… makes one:

- **Scope.** Look only, or look and run. Look only refuses every tool that acts, `run_steps` included, whatever "Let agents run
  analyses" says. That switch stays the limit for all.
- **End.** 1, 7, 30 (the default) or 90 days, or 1 year. There is none without an end.
- **Key.** 32 random bytes, handed over once, when the access is made: Save Configuration… or Copy Connection Command. The
  preferences keep its SHA-256 only. No Keychain: a hash is no secret, and there is no prompt to answer.
- **Refusals.** An expired or revoked key gets a 401 that says which. A wrong one gets the general 401 and learns nothing. The last 20
  revoked accesses are remembered for this. One seen expired stays shut when the clock is set back.
- **Jobs.** A job of `run_steps` is seen and cancelled only by the access that started it. Revoke ends its jobs at once and stops the
  step in progress; so does its end, which a job checks before each step and while one runs.

The connection command's token is the first row once it was copied or used. It looks and runs and has no end, as before named accesses,
and one from an earlier version stays good. Revoke there does what New Token does: the token is replaced, whoever had it is shut out,
its jobs end, and the row is gone until the new command is copied. Named accesses are not touched.
Two running copies of the app share all this: each reads the token and the list again at every request and every step of a job.

Save Configuration… writes a file for Claude Code, read with `--mcp-config` or as a project's `.mcp.json`. The file holds the key:
**never commit it** (put `.mcp.json` in `.gitignore`). It is also the way in where Terminal does not find `claude`: a sandboxed app cannot
see the person's PATH, so the copied command always says plain `claude`.

```json
{
  "mcpServers" : {
    "mac4dstem" : {
      "headers" : { "Authorization" : "Bearer <key>" },
      "type" : "http",
      "url" : "http://127.0.0.1:47811/mcp"
    }
  }
}
```

It is written with mode 600 (Settings says so when the disk does not keep that) and replaces the file the person picks, whole or not
at all: it is not merged into a configuration that has other servers. Other clients have formats of their own (VS Code a `servers`
object, Codex TOML, above): give them the address and the key by hand. It names the port in use, so save it while the app has its
own. A key also works wherever this page says token: in Codex's file, and in the Claude desktop extension.

## Security

- Off by default. The switch is in the app's Settings > Agents and says what an agent can and cannot do.
- Listens on 127.0.0.1 with `acceptLocalOnly`: no other computer reaches it. The iPad Simulator refuses every connection with that setting,
  so there the address alone does it.
- A bearer token, 32 random bytes, made once and kept in the app's preferences until the person presses New Token (which shuts
  out every copy of the old). Beside it, named accesses that expire, of which only hashes are kept (above). The person hands it to the agent with Settings > Agents > Copy Connection Command, as sandboxed
  Mac apps hand out an API key. Nothing is written for a helper to find: a sandboxed app's container is closed to other
  programs (macOS answers "Operation not permitted").
- The app's own port first (mac4DSTEM 47811, macTEM 47812), so the command stays good; another when it is taken, shown in the pane.
- An agent sends its key to that port whoever listens there. So when another program holds it (a connection is answered, and no other
  copy of the app runs), the token and every named access given out before are shut out and the pane says so. This closes the key for
  later; it cannot take back what was sent.
- The loopback address is the whole Mac's, not one account's: on a Mac where several people are signed in at once, another person's program
  can take the port or call it. The key keeps it from reading; Settings says to leave the door off there.
- A request with an `Origin` header (a web page) is refused, and so is one whose `Host` is not `127.0.0.1:<port>` or
  `localhost:<port>` in any case (DNS rebinding), and so is one that gives `Host`, `Origin`, `Authorization` or `Content-Length` twice. The token and the hashes of the named keys are compared in constant time.
- Tools that act (an app passes `acts: true`) change a window as its own controls do. They run only while the second switch
  ("Let agents run analyses", `AgentDoor.runsAllowed`, off by default) is on, only through `/mcp`, never from a GET, and only
  with inputs that pass their `AgentParameter` schema. MCP lists them with `readOnlyHint: false` and `destructiveHint: false`,
  so the agent's client can ask the person before each call; whether it does is the client's setting, not the door's. The app keeps one run at a time (it refuses while busy), lets Stop
  cancel it, and never deletes or overwrites a file.
- A copied command is marked concealed (`org.nspasteboard.ConcealedType`, which clipboard managers skip) and stays off Universal
  Clipboard. It is not cleared after a while.
- The `/v1` routes are GETs and `/mcp` takes one JSON-RPC message per POST. One request per connection, headers capped at 16 KB, bodies at 1 MB, chunked
  bodies refused, at most 16 connections, each closed after 20 s; one more takes the place of the oldest that has not sent its request.
- An input a tool does not have is refused by name, in a call as in a job's step; `window` and `scale` pass on every tool.
- Tools run on the main actor, one at a time, while the window waits: a tool that takes longer starts a run and answers at once.

## Routes

| Path | Answer |
|------|--------|
| `POST /mcp` | MCP, JSON-RPC 2.0, one message per request, one JSON answer. Revision 2026-07-28 (no handshake: `_meta` names the revision and the client's capabilities, the `MCP-Protocol-Version`, `Mcp-Method` and `Mcp-Name` headers must agree with the body): `server/discover`, `tools/list`, `tools/call`, each result with `resultType`. Revisions 2025-11-25, 2025-06-18 and 2025-03-26: `initialize`, `ping`, `tools/list`, `tools/call`. A picture comes back as image content, JSON as text plus `structuredContent`, a refusal as a result with `isError`; a notification gets 202; `GET` is 405 (no event stream) |
| `GET /v1` | the app, its version, the API version, the tools' names |
| `GET /v1/tools` | the tools in MCP's shape: name, title, description, input schema (with each tool's parameters), annotations (read-only, or acting and not destructive) |
| `GET /v1/tools/<name>?window=w1&scale=2` | one tool's answer: JSON, or a PNG; a refusal is `{"error": "..."}` with 404 (nothing yet), 409 (name a window) |

`list_windows` is the door's own tool. Windows are named `w1`, `w2`, ... in the order they opened; a name is never reused. A tool
that takes a window uses the only open one when none is named.

## Adding a tool (in an app)

```swift
door.register([
    AgentTool(name: "get_image", title: "Image", summary: "The displayed image as the app exports it.", input: .windowPicture) { call in
        guard let state = call.window?.state as? AppState else { return .refusal(status: 500, message: "Not a window.") }
        return AgentJSON.picture(state.exportImage(scale: call.scale))
    },
])
```

A picture comes from the code that exports it, never a second renderer, so what an agent judges is what the person sees.

## App Store

The store build needs `com.apple.security.network.server` beside the sandbox (an app's store-entitlement check lists it), and
its review notes say what the listener is: loopback only, off by default, for AI agents the person runs on the same Mac. It
collects no data, so the privacy answers do not change.

## A tool that acts (in an app)

```swift
AgentTool(name: "run_disk_detection", title: "Run disk detection", summary: "Detects the Bragg disks ...", input: .window,
          parameters: [AgentParameter("threshold", .number(0...1), summary: "Correlation threshold.", required: true)],
          acts: true) { call in
    // call.arguments["threshold"] is checked text ("0.25"); start the run as the button does, refuse while busy.
}
```

The app sets `door.runsAllowed` from its own preference and passes `runs:` and `canRun:` to `AgentDoorSettingsSection`
(and `accessList: true` for the list of named accesses).

## The door of the iPad app, for tests

A recipe replayed on the Mac and on the iPad has to give the same numbers, so an iPad app can have the door too, in debug builds only. This is
the package's part: no iPad app opens the door yet. Settings has no Agents pane there to turn it on (`AgentDoorSettingsSection` is in Mac builds only, so an app with an iPad target puts `#if os(macOS)`
around it), and a release build has no listener at all.

A test on the Mac launches the app in the Simulator, which shares the Mac's loopback address, with a key it made for this run:

```sh
key=$(openssl rand -hex 32)
SIMCTL_CHILD_EMSUITE_DOOR_KEY=$key SIMCTL_CHILD_EMSUITE_DOOR_RUNS=1 xcrun simctl launch <device> <bundle id>
```

For this an app calls the door once at launch, after it has registered its tools and before its first window appears:

```swift
#if DEBUG && os(iOS)
door.openForTest()
#endif
```

- Ports are set aside for the iPad apps, beside the Mac apps' 47811 and 47812: 47821 for 4DSTEM Studio and 47822 for Electron Microscopy
  Studio (`preferredPort`). `EMSUITE_DOOR_PORT` gives another, for two simulators at once.
- `EMSUITE_DOOR_RUNS=1` lets tools that act run; without it they are refused. The app's own preferences have no say in either.
- The key is not kept, and the door never moves to another port: when its port is taken it stays shut. The app's log says why.

## A list of steps as one job

An app that sets `door.jobHost` gets three more tools of the door's own. An agent hands over a list and is asked for once, instead
of calling each step and polling between them:

- `run_steps` (`window`, `steps`): `steps` is a list of `{"tool": ..., "arguments": {...}}`. Answers `job_id` at once.
- `get_job` (`job_id`): `running`, `finished`, `failed` or `cancelled`, the step in progress, each finished step's answer, why it
  stopped, the time it took.
- `cancel_job` (`job_id`): ends the job and stops the step in progress.

The rules:

- A step runs through the same code as a call of its own: the same input checks, the same "Let agents run analyses" switch, read again
  at each step.
- Every step is checked before the first runs, and an input a tool does not know is refused. The three job tools
  and the picture tools (`.windowPicture`) cannot be steps; a step whose answer turns out to be a picture fails the job.
- The job stops at the first step that is refused or fails, and says why. Stop in the window ends the step, and so the job.
- The steps name no window. They run in the job's window; when a step opens a new one and the app says so, the job goes on there.
- One job per window (a step that goes on in another job's window ends its job), at most 100 steps, the last 20 jobs remembered until the app quits. Closing the door ends the
  jobs; New Token, a revoke or an access's end ends those of that access.

```swift
door.jobHost = AgentJobHost(stepState: { window, answer in
    guard let state = window.state as? AppState else { return .failed("Not a window.") }
    // `answer` is the step's own answer: an app that numbers its runs waits for that number, never for an earlier run's end.
    return state.agentStepState(runID: answer["run_id"] as? Int)
}, stop: { window in (window.state as? AppState)?.stop() })
```
