//
//  MyPhasesView.swift
//  Role: My Phases, the library's own page in the Add Phase sheet (EMSuiteUI#191, plan sections 3 and 9): the phases on
//        this Mac or iPad and the chosen one's details, side by side or in a narrow iPad window one at a time: its name and
//        notes to edit, where it came from with its credit, its lattice (edited in the room's inspector, not here), Reset to
//        Source and Delete. Records the library could not read are listed with their reason, never dropped in silence.
//

import DiffractoCore
import ShellPhaseLibrary
import SwiftUI

public struct MyPhasesView: View {
    let library: PhaseLibrary
    @State private var selection: String?

    public init(library: PhaseLibrary, selection: String? = nil) {
        self.library = library
        _selection = State(initialValue: selection)
    }

    public var body: some View {
        ListAndDetail(listColumn: .init(least: 240, ideal: 280), detailColumn: .init(least: 280, ideal: 340),
                      hasChoice: chosen != nil, listName: "My Phases", clearChoice: { selection = nil }) {
            VStack(spacing: 0) {
                if library.phases.isEmpty {
                    ContentUnavailableView("No Phases Yet", systemImage: "cube.transparent",
                                           description: Text("Search the Materials Project or open a CIF to add one."))
                        .scrollsAtLargestText()
                } else {
                    List(library.phases, selection: $selection) { phase in
                        MyPhasesRow(phase: phase)
                    }
                    .accessibilityLabel("My phases")
                    .accessibilityIdentifier("myPhases.list")
                }
                if !library.unreadable.isEmpty {
                    SheetWarning("Could not be read: " + library.unreadable.joined(separator: "; "))
                        .lineLimit(3)
                        .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("myPhases.unreadable")
                }
            }
        } detail: {
            if let chosen {
                PhaseDetails(library: library, phaseID: chosen) { selection = nil }
                    .id(chosen)
            } else {
                ContentUnavailableView("No Phase Chosen", systemImage: "list.bullet.rectangle",
                                       description: Text("Choose a phase to rename it, add notes or reset it to its source."))
                    .scrollsAtLargestText()
            }
        }
    }

    /// The selection while the library still has it.
    private var chosen: String? { selection.flatMap { id in library.phases.contains { $0.id == id } ? id : nil } }
}

/// One phase: name, source and whether its lattice was edited.
struct MyPhasesRow: View {
    let phase: Phase

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(phase.name).font(.body.weight(.medium))
            HStack(spacing: 6) {
                Text(Self.source(phase.source)).font(.caption).foregroundStyle(.secondary)
                if phase.isEdited { Text("Edited").font(.caption).foregroundStyle(.secondary) }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("myPhases.row.\(phase.id)")
    }

    /// "mp-134" for a Materials Project entry, the file name for a CIF.
    static func source(_ source: PhaseSource) -> String {
        switch source {
        case .materialsProject(let id, _): id
        case .cif(let fileName): fileName
        }
    }
}

/// A text field in a Form with its name beside it. The Mac's Form writes the field's title there by itself; iPad's shows it only as the
/// prompt of an empty field.
private struct LabelledField<Field: View>: View {
    let title: String
    @ViewBuilder let field: Field

    init(_ title: String, @ViewBuilder field: () -> Field) { self.title = title; self.field = field() }

    #if !os(macOS)
    @Environment(\.dynamicTypeSize) private var textSize
    #endif

    var body: some View {
        #if os(macOS)
        field
        #else
        // Not LabeledContent, which sets the title beside the middle of a field of several lines, below the row's edge.
        // The accessibility text sizes leave no room beside the name.
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            Text(title).accessibilityHidden(true)   // the field says it
            field
        }
        #endif
    }
}

/// The chosen phase: name and notes, source and credit, lattice, Reset to Source and Delete.
struct PhaseDetails: View {
    let library: PhaseLibrary
    let phaseID: String
    let onDeleted: () -> Void
    @State private var name = ""
    @State private var notes = ""
    @State private var problem: String?
    @State private var confirmDelete = false
    @State private var resetting = false

    #if os(macOS)
    private static let notesPrompt: Text? = nil
    #else
    private static let notesPrompt: Text? = Text("Optional")   // else the empty field repeats its name
    #endif

    var body: some View {
        if let phase = library.phases.first(where: { $0.id == phaseID }) {
            // The stored cell as it is: rebuilding the structure would run its symmetry search again on every pass.
            let cell = phase.snapshot.cell
            Form {
                Section {
                    LabelledField("Name") {
                        TextField("Name", text: $name)
                            .onSubmit { commitName() }
                            .accessibilityIdentifier("myPhases.name")
                    }
                    LabelledField("Notes") {
                        TextField("Notes", text: $notes, prompt: Self.notesPrompt, axis: .vertical)
                            #if os(macOS)
                            .lineLimit(3...6)
                            #else
                            .lineLimit(1...6)   // a row of iPad's Form does not make room for lines that are still empty
                            #endif
                            .onSubmit { commitNotes() }
                            .accessibilityIdentifier("myPhases.notes")
                    }
                }
                Section("Source") {
                    LabeledContent("From", value: Self.from(phase.source))
                    if let attribution = phase.source.attribution {
                        if let url = phase.source.pageURL {
                            Link(attribution, destination: url).font(.caption).accessibilityIdentifier("myPhases.attribution")
                        } else {
                            Text(attribution).font(.caption)
                        }
                    }
                    LabeledContent("Added", value: phase.added.formatted(date: .abbreviated, time: .omitted))
                }
                Section("Lattice") {
                    LabeledContent("a, b, c", value: LatticeText.lengths(cell.a, cell.b, cell.c))
                    LabeledContent("α, β, γ", value: LatticeText.angles(cell.alphaDeg, cell.betaDeg, cell.gammaDeg))
                    Text(phase.isEdited ? "Edited in a room's inspector." : "As its source gives it. Edit it in a room's inspector.")
                        .font(.caption).foregroundStyle(.secondary)
                    if phase.isEdited {
                        Button("Reset to Source") { reset() }
                            .disabled(resetting)
                            .accessibilityIdentifier("myPhases.reset")
                    }
                }
                Section {
                    Button("Delete Phase…", role: .destructive) { confirmDelete = true }
                        .accessibilityIdentifier("myPhases.delete")
                    if let problem { SheetWarning(problem) }
                }
            }
            .formStyle(.grouped)
            .onAppear { name = phase.name; notes = phase.notes }
            .onDisappear { commitName(); commitNotes() }
            .confirmationDialog("Delete \(phase.name)?", isPresented: $confirmDelete) {
                Button("Delete", role: .destructive) { delete() }
            } message: {
                Text("It is removed from this \(PhaseWords.device)'s library with its source file. A document that used it keeps its own copy.")
            }
        }
    }

    /// "Materials Project" or "CIF file beta.cif".
    static func from(_ source: PhaseSource) -> String {
        switch source {
        case .materialsProject: "Materials Project"
        case .cif(let fileName): "CIF file \(fileName)"
        }
    }

    private func commitName() {
        guard let phase = library.phases.first(where: { $0.id == phaseID }), name != phase.name else { return }
        do { _ = try library.rename(phaseID, to: name); problem = nil } catch {
            problem = String(describing: error); name = phase.name
        }
    }

    private func commitNotes() {
        guard let phase = library.phases.first(where: { $0.id == phaseID }), notes != phase.notes else { return }
        do { _ = try library.setNotes(notes, of: phaseID); problem = nil } catch { problem = String(describing: error) }
    }

    private func reset() {
        resetting = true
        Task {
            defer { resetting = false }
            do { _ = try await library.resetToSource(phaseID); problem = nil } catch { problem = String(describing: error) }
        }
    }

    private func delete() {
        do { try library.remove(id: phaseID); onDeleted() } catch {
            problem = "The phase could not be deleted: \(error.localizedDescription)"
        }
    }
}
