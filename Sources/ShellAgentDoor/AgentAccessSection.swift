//
//  AgentAccessSection.swift
//  Role: The list of who may ask, in Settings > Agents (EMSuiteUI#306): each named access with its scope, its end and Revoke, the
//        connection command's token as the first entry, and the sheet that makes a new one and hands over its key. Shown only by an
//        app that asks for it (`AgentDoorSettingsSection(accessList:)`).
//
//  AppKit: `NSSavePanel`, because SwiftUI's `fileExporter` writes the file itself and cannot keep other accounts from reading it; and
//  `NSPasteboard`, which SwiftUI cannot write on macOS. On iPad, where the door serves tests only, the command is copied (UIKit's
//  `UIPasteboard`) and no file is saved.
//

#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI
import UniformTypeIdentifiers

struct AgentAccessSection: View {
    let door: AgentDoor
    @State private var isMakingOne = false

    var body: some View {
        Section("Who has access") {
            if !door.tokenHandedOut && door.accesses.isEmpty {
                Text("No agent has access yet.")
                    .foregroundStyle(.secondary)
            }
            if door.tokenHandedOut {
                AgentAccessRow(name: "Connection command", details: Self.tokenDetails(lastUsed: door.tokenLastUsed), action: "Revoke",
                               identifier: "settings.agents.access.revoke.connection") { door.makeNewToken() }
            }
            ForEach(door.accesses) { access in
                // An access expires while the pane is open, too.
                TimelineView(.everyMinute) { _ in
                    AgentAccessRow(name: access.name, details: access.details(at: door.now()),
                                   action: access.standing(at: door.now()) == .active ? "Revoke" : "Remove",
                                   identifier: "settings.agents.access.revoke.\(access.id)") { door.revokeAccess(access.id) }
                        .help("Made \(access.created.formatted(date: .abbreviated, time: .shortened))")
                }
            }
            Button("New Access\u{2026}") { isMakingOne = true }
                .controlSize(.large)
                .disabled(door.mcpURL == nil)
                .help("Works while agents may look at open windows: the configuration names the app's address.")
                .accessibilityIdentifier("settings.agents.access.new")
                .sheet(isPresented: $isMakingOne) { NewAgentAccessSheet(door: door) }
            Text(Self.explanation)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    static func tokenDetails(lastUsed: Date?) -> String {
        [AgentAccess.Scope.lookAndRun.words, "does not expire", AgentAccess.lastUsedWords(lastUsed)].joined(separator: " \u{00B7} ")
    }

    static let explanation = "Give each agent an access of its own, and revoke one without touching the others. Revoke shuts it out at once "
        + "and ends the list of steps it is running. An access that looks and runs still needs \"Let agents run analyses\" on."
}

private struct AgentAccessRow: View {
    let name: String
    let details: String
    let action: String
    let identifier: String
    let perform: () -> Void

    var body: some View {
        LabeledContent {
            Button(action, action: perform)
                .controlSize(.large)
                .accessibilityLabel("\(action) \(name)")
                .accessibilityIdentifier(identifier)
        } label: {
            Text(name)
            Text(details)
        }
    }
}

/// Makes one access: its name, scope and end; then its key, handed over once.
struct NewAgentAccessSheet: View {
    let door: AgentDoor
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var scope = AgentAccess.Scope.look
    @State private var lifetime = AgentAccess.Lifetime.month
    /// The new access's key, once it is made.
    @State private var secret: String?
    /// What became of the last Save or Copy.
    @State private var outcome: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let secret { handOver(secret) } else { request }
        }
        .controlSize(.large)
        .padding(20)
        .frame(width: 460)
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    @ViewBuilder private var request: some View {
        Text("New Access").font(.headline)
        Form {
            TextField("Name", text: $name, prompt: Text("Which agent it is for"))
                .accessibilityIdentifier("settings.agents.access.name")
            Picker("Scope", selection: $scope) {
                ForEach(AgentAccess.Scope.allCases, id: \.self) { Text($0.words).tag($0) }
            }
            .accessibilityIdentifier("settings.agents.access.scope")
            Picker("Expires after", selection: $lifetime) {
                ForEach(AgentAccess.Lifetime.allCases, id: \.self) { Text($0.words).tag($0) }
            }
            .accessibilityIdentifier("settings.agents.access.lifetime")
        }
        HStack {
            Spacer()
            Button("Cancel", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("settings.agents.access.cancel")
            Button("Create") { secret = door.createAccess(name: name, scope: scope, lifetime: lifetime).secret }
                .keyboardShortcut(.defaultAction)
                .disabled(trimmedName.isEmpty)
                .accessibilityIdentifier("settings.agents.access.create")
        }
    }

    @ViewBuilder private func handOver(_ secret: String) -> some View {
        Text("Hand Over \u{201C}\(trimmedName)\u{201D}").font(.headline)
        Text(Self.waysToConnect
            + "\(door.appName) does not show the key again: whoever reads it can use the access until it expires or you revoke it.")
            .fixedSize(horizontal: false, vertical: true)
        HStack {
            #if os(macOS)
            Button("Save Configuration\u{2026}") { save(secret) }
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("settings.agents.access.saveConfiguration")
            #endif
            Button("Copy Connection Command") {
                guard let command = door.connectionCommand(secret: secret) else { return }
                AgentClipboard.copy(command)
                outcome = "Copied. Paste it into Terminal once."
            }
            .accessibilityIdentifier("settings.agents.access.copyCommand")
        }
        .disabled(door.mcpURL == nil)
        if let outcome {
            Text(outcome)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("settings.agents.access.outcome")
        }
        HStack {
            Spacer()
            Button("Done") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("settings.agents.access.done")
        }
    }

    #if os(macOS)
    private static let waysToConnect = "Both connect Claude Code: the file with --mcp-config or as a project's .mcp.json, the command pasted "
        + "into Terminal. Both hold this access's key, so never commit the file, and "

    private func save(_ secret: String) {
        guard let configuration = door.mcpConfiguration(secret: secret) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\(door.serverName)-mcp.json"
        panel.message = "The file holds the access's key. Keep it where only you and your agent read it."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let isPrivate = try AgentKeyFile.write(configuration, to: url)
            outcome = "Saved as \(url.lastPathComponent). It holds the key; "
                + (isPrivate ? "it is set so that only your account opens it."
                    : "on this disk others may be able to read it, so better keep it on your Mac's own.")
        } catch {
            outcome = "The file could not be saved: \(error.localizedDescription)"
        }
    }
    #else
    private static let waysToConnect = "The command, pasted into Terminal on the Mac that runs this simulator, connects Claude Code. "
        + "It holds this access's key, and "
    #endif
}

enum AgentClipboard {
    /// The mark clipboard managers look for: a password or a key, not to be shown or kept.
    static let concealedType = "org.nspasteboard.ConcealedType"

    #if os(macOS)
    /// Copies a text that holds a key: marked as concealed, and kept off Universal Clipboard, since only this Mac reaches the door.
    static func copy(_ text: String, to pasteboard: NSPasteboard = .general) {
        pasteboard.prepareForNewContents(with: .currentHostOnly)
        pasteboard.setString(text, forType: .string)
        pasteboard.setString("", forType: NSPasteboard.PasteboardType(concealedType))
    }
    #else
    /// Copies a text that holds a key: marked as concealed, and kept off Universal Clipboard, since only this device reaches the door.
    static func copy(_ text: String, to pasteboard: UIPasteboard = .general) {
        pasteboard.setItems([[UTType.utf8PlainText.identifier: text, concealedType: ""]], options: [.localOnly: true])
    }
    #endif
}
