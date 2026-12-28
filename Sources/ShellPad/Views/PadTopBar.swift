//
//  PadTopBar.swift
//  Role: the top row as the system's toolbar: the library and the file's name, the steps, Undo and Redo, Export and Settings. The system
//        draws its glass and keeps it clear of the window's own buttons. UIKit only measures words (`PadWords`).
//

import ShellControls
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct PadTopBar<StepID: Hashable, ToolID: Hashable, Export: View>: ViewModifier {
    let content: PadFrameContent<StepID, ToolID>
    let state: PadFrameState
    let situation: PadSituation
    let windowControls: CGFloat
    let export: Export
    #if os(iOS)
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    #endif

    func body(content view: Content) -> some View {
        #if os(iOS)
        view
            .navigationTitle(content.document?.name ?? "")
            .navigationBarTitleDisplayMode(.inline)
            // The name stands beside the library button; the steps are the row's middle.
            .toolbar(removing: showsSteps ? nil : .title)
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .toolbar { items }
        #else
        view
        #endif
    }

    #if os(iOS)
    private var nameWidth: CGFloat {
        guard let document = content.document else { return 0 }
        return max(PadWords.width(document.name, .subheadline, .semibold, at: typeSize), PadWords.width(document.detail, .caption1, .regular, at: typeSize))
    }

    /// Every segment is as wide as the widest word with its margins; the control is given this width. The system's segments keep one text size.
    private var stepsWidth: CGFloat {
        let widest = content.steps.map { PadWords.width($0.title, .subheadline, .semibold, at: .large) }.max() ?? 0
        return CGFloat(content.steps.count) * (widest + 26)
    }

    private var showsSteps: Bool {
        PadTopRow.showsSteps(window: situation.window.width, steps: stepsWidth, name: nameWidth, windowControls: windowControls)
    }

    @ToolbarContentBuilder private var items: some ToolbarContent {
        let identifiers = content.identifiers
        ToolbarItemGroup(placement: .topBarLeading) {
            Button("Library", systemImage: "sidebar.leading") { state.isLibraryOpen = true }
                .accessibilityIdentifier(identifiers.library)
            if showsSteps || content.steps.isEmpty {
                if let document = content.document {
                    PadDocumentName(name: document.name, detail: document.detail)
                        // Its own width: the toolbar gives a flexible one the least.
                        .frame(width: min(nameWidth, PadTopRow.nameWidth), alignment: .leading)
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
            Button("Settings", systemImage: "slider.horizontal.3") {
                withAnimation(reducesMotion ? nil : .pad) { state.pressSettings(in: situation) }
            }
                .tint(state.showsSettings(in: situation) ? PadLook.accentLine : nil)
                .accessibilityAddTraits(state.showsSettings(in: situation) ? .isSelected : [])
                .accessibilityIdentifier(identifiers.settings)
        }
    }

    /// The steps where they do not fit the row: the step's name with a chevron, and the file's name on top of the menu.
    private var stepsMenu: some View {
        let isNarrow = situation.window.width < PadMetrics.verbBesideSentenceLeastWidth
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
                PadDocumentName(name: current?.title ?? "", detail: isNarrow ? "" : content.document?.name ?? "")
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

#if os(iOS)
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
        .dynamicTypeSize(...PadWords.largest)
    }
}

/// How wide words are, at once. SwiftUI measures a text only by laying it out, and the row would first be drawn with the steps folded and
/// then again with them: UIKit's text measuring knows it before. The row's text stops growing at `largest`, as the system's bars do.
private enum PadWords {
    static let largest = DynamicTypeSize.xxLarge

    static func width(_ words: String, _ style: UIFont.TextStyle, _ weight: UIFont.Weight, at size: DynamicTypeSize) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(min(size, largest)))
        let font = UIFont.systemFont(ofSize: UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).pointSize, weight: weight)
        return ceil((words as NSString).size(withAttributes: [.font: font]).width) + 2
    }
}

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
            Group {
                // With nothing to undo a tap opens the menu, where Redo is.
                if action.canUndo {
                    Menu { items(action) } label: { label } primaryAction: { action.undo() }
                } else {
                    Menu { items(action) } label: { label }
                }
            }
            .disabled(!action.canUndo && !action.canRedo)
            .accessibilityLabel(action.canUndo ? action.undoTitle : "Undo and Redo")
            .accessibilityIdentifier(identifiers.undo)
        }
    }

    private var label: some View { Label("Undo", systemImage: "arrow.uturn.backward") }

    @ViewBuilder private func items(_ action: PadUndo) -> some View {
        Button(action.undoTitle, systemImage: "arrow.uturn.backward", action: action.undo).disabled(!action.canUndo)
        Button(action.redoTitle, systemImage: "arrow.uturn.forward", action: action.redo)
            .disabled(!action.canRedo)
            .accessibilityIdentifier(identifiers.redo)
    }
}
#endif
