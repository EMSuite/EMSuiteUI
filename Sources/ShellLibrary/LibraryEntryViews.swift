//
//  LibraryEntryViews.swift
//  Role: one entry of the library as a row (the panel, a folder) and as a card (the page). What is the matter with a file, and what helps, is said
//        under it, in place: nothing covers the picture the person is working on.
//

import ShellControls
import SwiftUI

/// What a row can do; the view that lists it fills this in.
struct LibraryEntryActions {
    var open: () -> Void = {}
    var stop: () -> Void = {}
    var remedy: (LibraryProblem.Remedy) -> Void = { _ in }
    /// nil for what can't be removed (an example, a file of a folder).
    var remove: (() -> Void)?
    /// Only for what the app keeps itself: with these the entry has three dots.
    var rename: ((String) -> Void)?
    var duplicate: (() -> Void)?

    var hasMore: Bool { rename != nil || duplicate != nil }
}

enum LibraryMetrics {
    static let target: CGFloat = 44
    static let rowPicture: CGFloat = 56
    static let rowRadius: CGFloat = 18
    static let rowPictureRadius: CGFloat = 12
    static let cardRadius: CGFloat = 10
    static let cardWidth: CGFloat = 200
    /// Characters of a name that stay together: rows, cards and the messages in them are narrow.
    static let longestNamePart = 16
    /// The second colour of words, above 4.5 to 1 in light and dark, as in the iPad frame; the system's is about 3.5 to 1 on a panel.
    static let second = Color.primary.opacity(0.68)
}

struct LibraryRow: View {
    let entry: LibraryEntry
    var isEditing = false
    let actions: LibraryEntryActions

    @Environment(\.libraryNaming) private var naming
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                if isEditing, let remove = actions.remove { LibraryRemoveButton(name: entry.name, remove: remove) }
                if let naming, naming.id == entry.id {
                    content { LibraryNameField(entry: entry, naming: naming) }
                } else {
                    Button(action: actions.open) {
                        content { LibraryEntryText(entry: entry, nameLines: typeSize.isAccessibilitySize ? 3 : 1) }
                    }
                    .buttonStyle(LibraryPressStyle(radius: LibraryMetrics.rowRadius))
                    .disabled(isEditing || entry.isWorking)
                    .accessibilityLabel(entry.spoken)
                    .accessibilityAddTraits(entry.isOpen ? .isSelected : [])
                    if entry.isWorking {
                        LibraryStopButton(name: entry.name, stop: actions.stop).padding(.trailing, 8)
                    } else if actions.hasMore, !isEditing {
                        LibraryMoreButton(entry: entry, actions: actions) {
                            Image(systemName: "ellipsis")
                                .font(.body.weight(.semibold))
                                .frame(width: LibraryMetrics.target, height: LibraryMetrics.target)
                                .contentShape(.rect)
                        }
                        .padding(.trailing, 4)
                    }
                }
            }
            if let problem = entry.problem {
                LibraryProblemView(problem: problem, actions: actions)
                    .padding(.leading, typeSize.isAccessibilitySize ? 8 : LibraryMetrics.rowPicture + 21)
                    .padding(.bottom, 8)
            }
        }
        .background(Color.primary.opacity(entry.isOpen ? 0.1 : 0), in: .rect(cornerRadius: LibraryMetrics.rowRadius))
        .contextMenu { LibraryEntryMenu(entry: entry, actions: actions) }
    }

    private func content(@ViewBuilder words: () -> some View) -> some View {
        // The largest text sizes leave no room beside the picture.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 13))
        return layout {
            LibraryPictureView(entry: entry, radius: LibraryMetrics.rowPictureRadius, symbol: .title3)
                .frame(width: LibraryMetrics.rowPicture, height: LibraryMetrics.rowPicture)
                .opacity(entry.problem == nil ? 1 : 0.5)
            words()
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: LibraryMetrics.rowPicture + 16, alignment: .leading)
        .contentShape(.rect(cornerRadius: LibraryMetrics.rowRadius))
    }
}

struct LibraryCard: View {
    let entry: LibraryEntry
    var isEditing = false
    let actions: LibraryEntryActions

    @Environment(\.libraryNaming) private var naming

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let naming, naming.id == entry.id {
                content { LibraryNameField(entry: entry, naming: naming) }
            } else {
                Button(action: actions.open) {
                    content { LibraryEntryText(entry: entry, nameLines: 2) }.contentShape(.rect(cornerRadius: LibraryMetrics.cardRadius))
                }
                .buttonStyle(LibraryPressStyle(radius: LibraryMetrics.cardRadius))
                .disabled(isEditing || entry.isWorking)
                .accessibilityLabel(entry.spoken)
                .accessibilityAddTraits(entry.isOpen ? .isSelected : [])
            }
            if let problem = entry.problem { LibraryProblemView(problem: problem, actions: actions) }
        }
        .overlay(alignment: .topTrailing) {
            if entry.isWorking {
                LibraryStopButton(name: entry.name, isOnPicture: true, stop: actions.stop).padding(4)
            } else if actions.hasMore, !isEditing, naming?.id != entry.id {
                LibraryMoreButton(entry: entry, actions: actions) {
                    LibrarySymbolLabel(symbol: "ellipsis.circle.fill", ground: Color(white: 0.42), isOnPicture: true)
                }
                .padding(4)
            }
        }
        .overlay(alignment: .topLeading) {
            if isEditing, let remove = actions.remove { LibraryRemoveButton(name: entry.name, remove: remove) }
        }
        .contextMenu { LibraryEntryMenu(entry: entry, actions: actions) }
    }

    private func content(@ViewBuilder words: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            LibraryPictureView(entry: entry, radius: LibraryMetrics.cardRadius, symbol: .largeTitle)
                .aspectRatio(4 / 3, contentMode: .fit)
                .opacity(entry.problem == nil ? 1 : 0.5)
                .overlay {
                    if entry.isOpen { RoundedRectangle(cornerRadius: LibraryMetrics.cardRadius).strokeBorder(.tint, lineWidth: 3) }
                }
            words()
        }
    }
}

/// Name, place where another file has the same name, and what it is.
private struct LibraryEntryText: View {
    let entry: LibraryEntry
    let nameLines: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            FileNameText(entry.name, longestPart: LibraryMetrics.longestNamePart)
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(nameLines)
                // Names differ at the end: scan_0041.dm4 and scan_0042.dm4. The whole name is in the menu.
                .truncationMode(.middle)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if entry.isElsewhere, !entry.isWorking { Image(systemName: "icloud.and.arrow.down") }
                Text(entry.line).lineLimit(2)
            }
            .font(.subheadline)
            .foregroundStyle(LibraryMetrics.second)
            if let place = entry.place {
                Text(place).font(.subheadline).foregroundStyle(LibraryMetrics.second).lineLimit(1).truncationMode(.head)
            }
        }
        .multilineTextAlignment(.leading)
    }
}

/// The sentence and the buttons that help.
struct LibraryProblemView: View {
    let problem: LibraryProblem
    let actions: LibraryEntryActions

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                FileNameText(problem.sentence, longestPart: LibraryMetrics.longestNamePart)
            } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
            .font(.subheadline)
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(problem.sentence)
            // Beside each other where they fit, one under the other where the text is large.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { buttons }
                VStack(alignment: .leading, spacing: 8) { buttons }
            }
        }
    }

    @ViewBuilder private var buttons: some View {
        Button { actions.remedy(problem.remedy) } label: { Text(LibraryWords.title(of: problem.remedy)).frame(minHeight: LibraryMetrics.target - 14) }
            .buttonStyle(.bordered)
        if let remove = actions.remove {
            Button(action: remove) { Text(LibraryWords.remove).frame(minHeight: LibraryMetrics.target - 14) }
                .buttonStyle(.bordered)
        }
    }
}

/// On its own grey: it stands on pictures, most of them black, and on both grounds of the panel.
private struct LibraryStopButton: View {
    let name: String
    var isOnPicture = false
    let stop: () -> Void

    var body: some View {
        Button(action: stop) { LibrarySymbolLabel(symbol: "stop.circle.fill", ground: Color(white: 0.42), isOnPicture: isOnPicture) }
            .buttonStyle(.plain)
            .accessibilityLabel("\(LibraryWords.stop) \(name)")
    }
}

struct LibraryRemoveButton: View {
    let name: String
    let remove: () -> Void

    var body: some View {
        Button(role: .destructive, action: remove) { LibrarySymbolLabel(symbol: "minus.circle.fill", ground: .red) }
            .buttonStyle(.plain)
            .accessibilityLabel("\(LibraryWords.remove) \(name)")
    }
}

/// A round sign in a target a finger hits. The frame is inside the button's label: around the button it would not take the tap.
private struct LibrarySymbolLabel: View {
    let symbol: String
    let ground: Color
    /// A white ring round it: without one the sign's grey is lost in a picture as grey, and its dots among atoms.
    var isOnPicture = false

    var body: some View {
        Image(systemName: symbol)
            .font(.title2)
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, ground)
            .background { if isOnPicture { Circle().fill(.white).padding(-1.5) } }
            .frame(width: LibraryMetrics.target, height: LibraryMetrics.target)
            .contentShape(.rect)
    }
}

private struct LibraryEntryMenu: View {
    let entry: LibraryEntry
    let actions: LibraryEntryActions
    @Environment(\.libraryNaming) private var naming

    var body: some View {
        // None over a name that is a field: a long press there is the field's.
        if naming?.id != entry.id {
            // The name in full: a row may shorten it.
            Text(entry.name)
            if actions.hasMore {
                LibraryOwnMenu(entry: entry, actions: actions)
            } else if let remove = actions.remove {
                Button("Remove from Library", systemImage: "minus.circle", role: .destructive, action: remove)
            }
        }
    }
}

/// What can be done with one the app keeps itself: under its three dots, and by a long press or a right click.
private struct LibraryOwnMenu: View {
    let entry: LibraryEntry
    let actions: LibraryEntryActions
    @Environment(\.libraryNaming) private var naming

    var body: some View {
        // While the app opens it, it can be stopped and nothing else.
        if !entry.isWorking {
            if let rename = actions.rename { Button(LibraryWords.rename, systemImage: "pencil") { naming?.begin(entry.id, name: entry.name, keep: rename) } }
            if let duplicate = actions.duplicate { Button(LibraryWords.duplicate, systemImage: "plus.square.on.square", action: duplicate) }
            // Not "from Library" as for a file: it is deleted.
            if let remove = actions.remove { Button(LibraryWords.remove, systemImage: "trash", role: .destructive, action: remove) }
        }
    }
}

private struct LibraryMoreButton<Sign: View>: View {
    let entry: LibraryEntry
    let actions: LibraryEntryActions
    @ViewBuilder let sign: () -> Sign

    var body: some View {
        Menu { LibraryOwnMenu(entry: entry, actions: actions) } label: { sign() }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(LibraryWords.more(entry.name))
    }
}

/// The name in its row as a field. Return, or a tap anywhere else, keeps it; Escape, or an empty field, brings the old one back.
private struct LibraryNameField: View {
    let entry: LibraryEntry
    @Bindable var naming: LibraryNaming

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            TextField("Name", text: $naming.text)
                .textFieldStyle(.plain)
                .font(.body.weight(.semibold))
                .padding(.horizontal, 10)
                .frame(minHeight: LibraryMetrics.target)
                .background(Color.primary.opacity(0.08), in: .rect(cornerRadius: LibraryMetrics.cardRadius))
                .overlay { RoundedRectangle(cornerRadius: LibraryMetrics.cardRadius).strokeBorder(.tint, lineWidth: 2) }
                .focused($isFocused)
                .submitLabel(.done)
                .onSubmit { end(keeping: true) }
                .onEscape { end(keeping: false) }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { naming.frame = $0 }
            Text(entry.line).font(.subheadline).foregroundStyle(LibraryMetrics.second)
        }
        // After the field is in the window: a focus set in the same pass is dropped (as `NumberEntryField`).
        .onAppear { DispatchQueue.main.async { isFocused = true } }
        // The Tab key, and the key that puts an iPad's keyboard away.
        .onChange(of: isFocused) { _, isFocused in if !isFocused { end(keeping: true) } }
        // Scrolled away, or the panel was closed.
        .onDisappear { end(keeping: true) }
    }

    private func end(keeping: Bool) { naming.end(keeping: keeping, only: entry.id) }
}

/// In the place of one that was removed, as large as it was, so that nothing under it moves until Undo is gone.
struct LibraryRemovedView: View {
    let name: String
    let isCard: Bool
    let undo: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if isCard {
            VStack(alignment: .leading, spacing: 8) {
                RoundedRectangle(cornerRadius: LibraryMetrics.cardRadius)
                    .strokeBorder(LibraryMetrics.second.opacity(0.4), lineWidth: 1)
                    .aspectRatio(4 / 3, contentMode: .fit)
                    .overlay { button }
                words
            }
        } else {
            // The largest text sizes leave no room for both on one line.
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                words.frame(maxWidth: .infinity, alignment: .leading)
                button
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: LibraryMetrics.rowPicture + 16, alignment: .leading)
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            FileNameText(name, longestPart: LibraryMetrics.longestNamePart).font(.body.weight(.semibold)).lineLimit(isCard ? 2 : 1).truncationMode(.middle)
            Text(LibraryWords.removed).font(.subheadline)
        }
        .foregroundStyle(LibraryMetrics.second)
        .accessibilityElement(children: .combine)
    }

    private var button: some View {
        Button(action: undo) { Text(LibraryWords.undo).padding(.horizontal, 6).frame(minHeight: LibraryMetrics.target - 14) }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .accessibilityLabel("\(LibraryWords.undo) \(LibraryWords.remove) \(name)")
    }
}

/// A pressed row or card answers at once; no change on hover is needed to use it.
struct LibraryPressStyle: ButtonStyle {
    let radius: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.primary.opacity(configuration.isPressed ? 0.08 : 0), in: .rect(cornerRadius: radius))
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}
