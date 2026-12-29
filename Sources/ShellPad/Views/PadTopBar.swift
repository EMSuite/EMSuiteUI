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
    /// A picture of a test: the row keeps its height and is empty. The system colours what stands in it by the glass, which only a window on a
    /// screen has; without one a title comes out black on black.
    @Environment(\.padIsOpaque) private var isDrawnOpaque
    #endif

    func body(content view: Content) -> some View {
        #if os(iOS)
        view
            .navigationTitle(content.document?.name ?? "")
            .navigationBarTitleDisplayMode(.inline)
            // The name stands beside the library button; the steps are the row's middle.
            .toolbar(removing: showsSteps && !isDrawnOpaque ? nil : .title)
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .toolbar {
                if isDrawnOpaque {
                    ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: PadMetrics.target) }
                } else {
                    items
                }
            }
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

    private var stepsAreMenu: Bool { !showsSteps && !content.steps.isEmpty }
    private var menuHasCommands: Bool { PadTopRow.menuHasCommands(window: situation.window.width, stepsAreMenu: stepsAreMenu) }

    private var library: some View {
        Button("Library", systemImage: "sidebar.leading") { state.isLibraryOpen = true }
            .accessibilityIdentifier(content.identifiers.library)
    }

    @ToolbarContentBuilder private var items: some ToolbarContent {
        let identifiers = content.identifiers
        ToolbarItemGroup(placement: .topBarLeading) {
            if !menuHasCommands { library }
            if !stepsAreMenu {
                if let document = content.document {
                    PadDocumentName(name: document.name, detail: document.detail)
                        // Its own width: the toolbar gives a flexible one the least.
                        .frame(width: min(nameWidth, PadTopRow.nameWidth(window: situation.window.width, windowControls: windowControls)), alignment: .leading)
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
            PadUndoButtons(undo: content.undo, window: situation.window.width, stepsAreMenu: stepsAreMenu, identifiers: identifiers)
        }
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItemGroup(placement: .topBarTrailing) {
            Menu("Export", systemImage: "square.and.arrow.up") { export }
                .disabled(content.document == nil)
                .accessibilityIdentifier(identifiers.export)
            Button("Settings", systemImage: "slider.horizontal.3") {
                withAnimation(reducesMotion ? nil : .pad) { state.pressSettings(in: situation) }
            }
                .disabled(!situation.hasSettings)
                .tint(state.showsSettings(in: situation) ? PadLook.accentLine : nil)
                .accessibilityAddTraits(state.showsSettings(in: situation) ? .isSelected : [])
                .accessibilityIdentifier(identifiers.settings)
        }
    }

    /// The steps where they do not fit the row: the step's name with a chevron, and the file's name on top of the menu. In a very narrow
    /// window the menu ends with Library and Redo.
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
            if menuHasCommands {
                Section {
                    library
                    PadRedoButton(action: content.undo(), identifier: content.identifiers.redo)
                }
            }
        } label: {
            HStack(spacing: 6) {
                PadDocumentName(name: current?.title ?? "", detail: menuHasCommands ? "" : content.document?.name ?? "")
                Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(.padSecondary)
            }
            .frame(maxWidth: PadTopRow.menuWidth(window: situation.window.width, windowControls: windowControls), alignment: .leading)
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
                Text(verbatim: detail).font(.caption).foregroundStyle(.padSecondary)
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

/// Undo, and Redo beside it where the row has it. Its own view, so an undo step re-evaluates only this (in a window
/// under 440 pt also the steps menu, which has Redo in it).
private struct PadUndoButtons: View {
    let undo: () -> PadUndo
    let window: CGFloat
    let stepsAreMenu: Bool
    let identifiers: PadIdentifiers

    var body: some View {
        let action = undo(), isWide = window >= PadMetrics.toolColumnLeastWidth
        let showsRedo = PadTopRow.showsRedo(window: window, canRedo: action.canRedo, stepsAreMenu: stepsAreMenu)
        // The group stands against the row's right end. A Redo that comes with the first Undo goes to its left, or it would push Undo away and
        // take the second tap.
        if showsRedo, !isWide { PadRedoButton(action: action, identifier: identifiers.redo) }
        Button("Undo", systemImage: "arrow.uturn.backward", action: action.undo)
            .disabled(!action.canUndo)
            .accessibilityLabel(action.undoTitle)
            .accessibilityIdentifier(identifiers.undo)
        if showsRedo, isWide { PadRedoButton(action: action, identifier: identifiers.redo) }
    }
}

private struct PadRedoButton: View {
    let action: PadUndo
    let identifier: String

    var body: some View {
        Button("Redo", systemImage: "arrow.uturn.forward", action: action.redo)
            .disabled(!action.canRedo)
            .accessibilityLabel(action.redoTitle)
            .accessibilityIdentifier(identifier)
    }
}
#endif
