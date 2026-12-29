//
//  AgentDoorSettingsSection.swift
//  Role: The agent door's place in an app's Settings: one switch (and a second, for an app whose tools act), what the door is
//        doing, how to connect an agent, and what an agent can and cannot do, because the switch opens a listener and the person should know its reach.
//        The app keeps the preference (its own Settings store and its Reset) and opens the door when it changes.
//
//  Copy Connection Command puts the line that registers the app with Claude Code as an MCP server, address and token included,
//  on the clipboard (`AgentDoor.connectionCommand`): the person pastes it into Terminal once. New Token shuts out whoever had the old.
//  An app that passes `accessList: true` also shows who has access, one row each, and makes named ones (`AgentAccessSection`).
//
//  Mac only: on iPad the door serves tests, which open it with a key of their own (`AgentDoor.openForTest`).
//

#if os(macOS)
import SwiftUI

public struct AgentDoorSettingsSection: View {
    private let door: AgentDoor
    @Binding private var isOn: Bool
    private let canSee: String
    private let runs: Binding<Bool>?
    private let canRun: String?
    private let accessList: Bool
    @State private var copied = false

    /// `canSee` finishes "an agent you run on this Mac can read what <app>'s windows show: ...", in the app's words. An app with
    /// tools that act passes `runs` (its preference for `AgentDoor.runsAllowed`) and `canRun`, which finishes "it can also ...".
    /// `accessList` adds the list of who has access, with New Access…; without it the section is the switches and the one token.
    public init(door: AgentDoor, isOn: Binding<Bool>, canSee: String, runs: Binding<Bool>? = nil, canRun: String? = nil,
                accessList: Bool = false) {
        self.door = door
        _isOn = isOn
        self.canSee = canSee
        self.runs = runs
        self.canRun = canRun
        self.accessList = accessList
    }

    public var body: some View {
        Section("Agent access") {
            Toggle("Let agents on this Mac look at open windows", isOn: $isOn)
                .accessibilityLabel("Let agents on this Mac look at open windows")   // a grouped Form's switch was announced bare (Electron-Microscopy-Studio#1023)
                .accessibilityIdentifier("settings.agents.enabled")
            if let runs {
                Toggle("Let agents run analyses", isOn: runs)
                    .disabled(!isOn)
                    .accessibilityLabel("Let agents run analyses")   // a grouped Form's switch was announced bare (Electron-Microscopy-Studio#1023)
                    .accessibilityIdentifier("settings.agents.runs")
            }
            LabeledContent("Status", value: Self.statusText(door.status, requests: door.requestCount))
                .accessibilityIdentifier("settings.agents.status")
            if door.portWasTaken {
                Label(Self.portTakenText(appName: door.appName, port: door.preferredPort), systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("settings.agents.portTaken")
            }
            LabeledContent("Connect Claude Code") {
                HStack {
                    Button(copied ? "Copied" : "Copy Connection Command") {
                        door.reloadToken()
                        guard let command = door.connectionCommand() else { return }
                        AgentClipboard.copy(command)
                        door.noteTokenHandedOut()
                        copied = true
                    }
                    .disabled(door.connectionCommand() == nil)
                    .accessibilityIdentifier("settings.agents.copyCommand")
                    Button("New Token") {
                        door.makeNewToken()
                        copied = false
                    }
                    .accessibilityIdentifier("settings.agents.newToken")
                }
            }
            Text(Self.explanation(appName: door.appName, canSee: canSee, canRun: runs == nil ? nil : canRun, lists: door.jobHost != nil,
                                  accessList: accessList))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .onChange(of: door.status) { copied = false }
        .onChange(of: door.token) { copied = false }   // the list's Revoke makes a new token too
        if accessList { AgentAccessSection(door: door) }
    }

    /// The status row's words. Pure, so it is tested.
    static func statusText(_ status: AgentDoor.Status, requests: Int) -> String {
        switch status {
        case .off: return "Off"
        case .starting: return "Opening\u{2026}"
        case .listening(let port):
            if requests == 0 { return "On (port \(port)), no agent has asked yet" }
            return "On (port \(port)), \(requests) \(requests == 1 ? "request" : "requests") answered"
        case .failed(let why): return "Could not open: \(why)"
        }
    }

    static func portTakenText(appName: String, port: UInt16) -> String {
        "Another program on this Mac, or \(appName) in another person's login, uses port \(port), \(appName)'s own. It may have been sent the key of an agent you connected, so "
            + "earlier connection commands and accesses no longer work. Quit that program, turn agent access off and on, and connect your agent again."
    }

    static func explanation(appName: String, canSee: String, canRun: String? = nil, lists: Bool = false,
                            accessList: Bool = false) -> String {
        // The door marks which tools act; whether the agent then asks is its client's choice, so nothing is promised here.
        let asks = lists ? "step, or once for a whole list of steps, " : "step "
        let reach = canRun.map {
            "With \"Let agents run analyses\" on, it can also \($0), as the window's own controls do. Whether your agent asks you before each "
                + asks + "is the agent's own setting, not \(appName)'s; one runs at a time, Stop in the window cancels it, and no file is deleted or overwritten. "
        } ?? "It cannot change anything. "
        // With the list, New Token shuts out the connection command only.
        let shutOut = accessList ? "press Revoke in the list below to shut out an agent you gave access. "
            : "press New Token to shut out a command you gave away. "
        return "While this is on, an agent you run on this Mac (Claude, Codex) can read what \(appName)'s windows show through MCP: "
            + "\(canSee). " + reach + "Copy the connection command and paste it into Terminal once; "
            + "it holds the door's token, so keep it to yourself, and " + shutOut
            + "Nothing leaves this Mac, and other computers cannot reach the app. On a shared Mac, leave this off "
            + "while someone else is signed in: their programs can reach the same port."
    }
}
#endif
