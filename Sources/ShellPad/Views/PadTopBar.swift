//
//  PadTopBar.swift
//  Role: the top row as the system's toolbar: the library and the file's name, the steps, Undo and Redo, Export and Settings. The system
//        draws its glass and keeps it clear of the window's own buttons.
//

import ShellControls
import SwiftUI

struct PadTopBar<StepID: Hashable, ToolID: Hashable, Export: View>: ViewModifier {
    let content: PadFrameContent<StepID, ToolID>
    let state: PadFrameState
    let situation: PadSituation
    let windowControls: CGFloat
    let export: Export
    /// The words' widths in the text size of the moment.
    @State private var nameWidth: CGFloat = 0
    @State private var widestStep: CGFloat = 0

    /// Every segment is as wide as the widest word with its margins.
    private var stepsWidth: CGFloat { widestStep > 0 ? CGFloat(content.steps.count) * (widestStep + 28) : 0 }
    private var showsSteps: Bool {
        PadTopRow.showsSteps(window: situation.window.width, steps: stepsWidth, name: nameWidth, windowControls: windowControls)
    }

    func body(content view: Content) -> some View {
        view
            .background { rulers }
            #if os(iOS)
            .navigationTitle(content.document?.name ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(removing: .title)
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .toolbar { items }
            #endif
    }

    /// The words of the row, never drawn, to know how wide they are.
    private var rulers: some View {
        ZStack {
            PadDocumentName(name: content.document?.name ?? "", detail: content.document?.detail ?? "")
                .fixedSize()
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { nameWidth = $0 }
            ZStack {
                ForEach(content.steps) { Text(verbatim: $0.title).font(.body.weight(.semibold)) }
            }
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { widestStep = $0 }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .hidden()
        .accessibilityHidden(true)
    }

    #if os(iOS)
    @ToolbarContentBuilder private var items: some ToolbarContent {
        let identifiers = content.identifiers
        ToolbarItemGroup(placement: .topBarLeading) {
            Button("Library", systemImage: "sidebar.leading") { state.isLibraryOpen = true }
                .accessibilityIdentifier(identifiers.library)
            if showsSteps || content.steps.isEmpty {
                if let document = content.document {
                    PadDocumentName(name: document.name, detail: document.detail)
                        .frame(maxWidth: PadTopRow.nameWidth, alignment: .leading)
                        .padding(.trailing, 10)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier(identifiers.name)
                }
            } else {
                stepsMenu
            }
        }
        if showsSteps {
            ToolbarItem(placement: .principal) {
                SegmentedPicker(label: "Steps", items: content.steps.map { ($0.id, .title($0.title, disabledReason: $0.disabledReason)) },
                                selection: content.step)
                    .environment(\.roomyControls, true)
                    .frame(width: stepsWidth)
                    .accessibilityIdentifier(identifiers.steps)
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            PadUndoButtons(undo: content.undo, showsRedo: PadTopRow.showsRedo(window: situation.window.width), identifiers: identifiers)
        }
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItemGroup(placement: .topBarTrailing) {
            Menu("Export", systemImage: "square.and.arrow.up") { export }
                .disabled(content.document == nil)
                .accessibilityIdentifier(identifiers.export)
            Button("Settings", systemImage: "slider.horizontal.3") { state.pressSettings(in: situation) }
                .tint(state.showsSettings(in: situation) ? PadLook.accentLine : nil)
                .accessibilityAddTraits(state.showsSettings(in: situation) ? .isSelected : [])
                .accessibilityIdentifier(identifiers.settings)
        }
    }

    /// The steps where they do not fit the row: the step's name with a chevron, and the file's name on top of the menu.
    private var stepsMenu: some View {
        let current = content.steps.first { $0.id == content.step.wrappedValue }
        return Menu {
            Section(content.document?.name ?? "") {
                ForEach(content.steps) { step in
                    Toggle(isOn: Binding(get: { content.step.wrappedValue == step.id }, set: { if $0 { content.step.wrappedValue = step.id } })) {
                        Text(verbatim: step.title)
                        if let reason = step.disabledReason { Text(verbatim: reason) }
                    }
                    .disabled(step.disabledReason != nil)
                }
            }
        } label: {
            HStack(spacing: 6) {
                PadDocumentName(name: current?.title ?? "", detail: content.document?.name ?? "")
                Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(.secondary)
            }
            .frame(maxWidth: situation.window.width * 0.4, alignment: .leading)
            .padding(.trailing, 10)
        }
        .accessibilityLabel("Step, \(current?.title ?? "")")
        .accessibilityIdentifier(content.identifiers.stepsMenu)
    }
    #endif
}

/// The file's name over its size and scale.
private struct PadDocumentName: View {
    let name: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: name).font(.subheadline.weight(.semibold)).truncationMode(.middle)
            if !detail.isEmpty {
                Text(verbatim: detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
    }
}

#if os(iOS)
/// Undo and Redo. A narrow window has Redo in a menu a long press on Undo opens, beside the keyboard and the three-finger swipe.
private struct PadUndoButtons: View {
    let undo: () -> PadUndo
    let showsRedo: Bool
    let identifiers: PadIdentifiers

    var body: some View {
        let action = undo()
        if showsRedo {
            Button("Undo", systemImage: "arrow.uturn.backward", action: action.undo)
                .disabled(!action.canUndo)
                .accessibilityLabel(action.undoTitle)
                .accessibilityIdentifier(identifiers.undo)
            Button("Redo", systemImage: "arrow.uturn.forward", action: action.redo)
                .disabled(!action.canRedo)
                .accessibilityLabel(action.redoTitle)
                .accessibilityIdentifier(identifiers.redo)
        } else {
            Menu {
                Button(action.undoTitle, systemImage: "arrow.uturn.backward", action: action.undo).disabled(!action.canUndo)
                Button(action.redoTitle, systemImage: "arrow.uturn.forward", action: action.redo)
                    .disabled(!action.canRedo)
                    .accessibilityIdentifier(identifiers.redo)
            } label: {
                Label("Undo", systemImage: "arrow.uturn.backward")
            } primaryAction: {
                if action.canUndo { action.undo() }
            }
            .disabled(!action.canUndo && !action.canRedo)
            .accessibilityLabel(action.undoTitle)
            .accessibilityIdentifier(identifiers.undo)
        }
    }
}
#endif
