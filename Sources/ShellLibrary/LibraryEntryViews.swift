//
//  LibraryEntryViews.swift
//  Role: one entry of the library as a row (the panel, a folder) and as a card (the page). What is the matter with a file, and what helps, is said
//        under it, in place: nothing covers the picture the person is working on.
//

import SwiftUI

/// What a row can do; the view that lists it fills this in.
struct LibraryEntryActions {
    var open: () -> Void = {}
    var stop: () -> Void = {}
    var remedy: (LibraryProblem.Remedy) -> Void = { _ in }
    /// nil for what can't be removed (an example, a file of a folder).
    var remove: (() -> Void)?
}

enum LibraryMetrics {
    static let target: CGFloat = 44
    static let rowPicture: CGFloat = 56
    static let rowRadius: CGFloat = 18
    static let rowPictureRadius: CGFloat = 12
    static let cardRadius: CGFloat = 10
    static let cardWidth: CGFloat = 200
    /// The second colour of words, above 4.5 to 1 in light and dark, as in the iPad frame; the system's is about 3.5 to 1 on a panel.
    static let second = Color.primary.opacity(0.68)
}

struct LibraryRow: View {
    let entry: LibraryEntry
    var isEditing = false
    let actions: LibraryEntryActions

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                if isEditing, let remove = actions.remove { LibraryRemoveButton(name: entry.name, remove: remove) }
                Button(action: actions.open) { content }
                    .buttonStyle(LibraryPressStyle(radius: LibraryMetrics.rowRadius))
                    .disabled(isEditing || entry.isWorking)
                    .accessibilityLabel(entry.spoken)
                    .accessibilityAddTraits(entry.isOpen ? .isSelected : [])
                if entry.isWorking { LibraryStopButton(name: entry.name, stop: actions.stop).padding(.trailing, 8) }
            }
            if let problem = entry.problem {
                LibraryProblemView(problem: problem, actions: actions)
                    .padding(.leading, typeSize.isAccessibilitySize ? 8 : LibraryMetrics.rowPicture + 21)
                    .padding([.trailing, .bottom], 8)
            }
        }
        .background(Color.primary.opacity(entry.isOpen ? 0.1 : 0), in: .rect(cornerRadius: LibraryMetrics.rowRadius))
        .contextMenu { LibraryEntryMenu(entry: entry, actions: actions) }
    }

    private var content: some View {
        // The largest text sizes leave no room beside the picture.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 13))
        return layout {
            LibraryPictureView(entry: entry, radius: LibraryMetrics.rowPictureRadius, symbol: .title3)
                .frame(width: LibraryMetrics.rowPicture, height: LibraryMetrics.rowPicture)
                .opacity(entry.problem == nil ? 1 : 0.5)
            LibraryEntryText(entry: entry, nameLines: typeSize.isAccessibilitySize ? 3 : 1)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: actions.open) {
                VStack(alignment: .leading, spacing: 8) {
                    LibraryPictureView(entry: entry, radius: LibraryMetrics.cardRadius, symbol: .largeTitle)
                        .aspectRatio(4 / 3, contentMode: .fit)
                        .opacity(entry.problem == nil ? 1 : 0.5)
                        .overlay {
                            if entry.isOpen { RoundedRectangle(cornerRadius: LibraryMetrics.cardRadius).strokeBorder(.tint, lineWidth: 3) }
                        }
                    LibraryEntryText(entry: entry, nameLines: 2)
                }
                .contentShape(.rect(cornerRadius: LibraryMetrics.cardRadius))
            }
            .buttonStyle(LibraryPressStyle(radius: LibraryMetrics.cardRadius))
            .disabled(isEditing || entry.isWorking)
            .accessibilityLabel(entry.spoken)
            .accessibilityAddTraits(entry.isOpen ? .isSelected : [])
            if let problem = entry.problem { LibraryProblemView(problem: problem, actions: actions) }
        }
        .overlay(alignment: .topTrailing) {
            if entry.isWorking { LibraryStopButton(name: entry.name, stop: actions.stop).padding(4) }
        }
        .overlay(alignment: .topLeading) {
            if isEditing, let remove = actions.remove { LibraryRemoveButton(name: entry.name, remove: remove) }
        }
        .contextMenu { LibraryEntryMenu(entry: entry, actions: actions) }
    }
}

/// Name, place where another file has the same name, and what it is.
private struct LibraryEntryText: View {
    let entry: LibraryEntry
    let nameLines: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(LibraryWords.breakable(entry.name))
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
            Label(LibraryWords.breakable(problem.sentence), systemImage: "exclamationmark.triangle")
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
    let stop: () -> Void

    var body: some View {
        Button(action: stop) { LibrarySymbolLabel(symbol: "stop.circle.fill", ground: Color(white: 0.42)) }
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

    var body: some View {
        Image(systemName: symbol)
            .font(.title2)
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, ground)
            .frame(width: LibraryMetrics.target, height: LibraryMetrics.target)
            .contentShape(.rect)
    }
}

private struct LibraryEntryMenu: View {
    let entry: LibraryEntry
    let actions: LibraryEntryActions

    var body: some View {
        // The name in full: a row may shorten it.
        Text(entry.name)
        if let remove = actions.remove {
            Button("Remove from Library", systemImage: "minus.circle", role: .destructive, action: remove)
        }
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
