//
//  LibraryView.swift
//  Role: the library both apps open with, on the Mac and on the iPad: Open, the recent files with their pictures, folders, examples. One view in two
//        forms, chosen by the width it gets: rows in a panel, cards on a page. With nothing opened yet the examples come first and large, so
//        the first launch shows pictures and not an empty screen.
//

import Accessibility
import ShellControls
import SwiftUI
import UniformTypeIdentifiers

public struct LibraryView: View {
    private let model: LibraryModel
    private let contentTypes: [UTType]
    private let close: (() -> Void)?
    @State private var cache: LibraryPictureCache

    /// From this width on the files are cards.
    static let pageWidth: CGFloat = 560
    /// The panel over a picture: names like "Nanofibre, high resolution" stay on one line.
    public nonisolated static let panelWidth: CGFloat = 348

    /// `contentTypes`: what the file picker lets a person choose. `close` puts a close button beside the title; in `.libraryPanel` there is one anyway.
    public init(model: LibraryModel, contentTypes: [UTType] = [.item], close: (() -> Void)? = nil) {
        self.init(model: model, contentTypes: contentTypes, close: close, cache: LibraryPictureCache())
    }

    /// With pictures decoded already (the picture tests).
    init(model: LibraryModel, contentTypes: [UTType] = [.item], close: (() -> Void)? = nil, cache: LibraryPictureCache) {
        self.model = model
        self.contentTypes = contentTypes
        self.close = close
        _cache = State(initialValue: cache)
    }

    public var body: some View {
        // The library fills what it is given, and its form is right in the first frame.
        GeometryReader { space in
            LibraryContent(model: model, contentTypes: contentTypes, close: close, isPage: space.size.width >= Self.pageWidth)
        }
        .environment(\.libraryPictures, model.pictures)
        .environment(\.libraryPictureCache, cache)
    }
}

private struct LibraryContent: View {
    let model: LibraryModel
    let contentTypes: [UTType]
    let close: (() -> Void)?
    let isPage: Bool

    @State private var isEditing = false
    @State private var isAskingToClear = false
    /// What the file picker was opened for. Kept apart from `isPicking`: the picker sets that to false before it answers.
    @State private var ask = Ask.files
    @State private var isPicking = false
    /// Without a panel around it, the library is a window's page and its choices are no panel's business.
    @State private var page = UUID()
    @Environment(\.libraryWindow) private var panel
    @Environment(\.libraryIsPicking) private var panelIsPicking
    @Environment(\.libraryIsPresented) private var isPresented
    @Environment(\.accessibilityVoiceOverEnabled) private var hasVoiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.libraryNaming) private var panelNaming
    @State private var ownNaming = LibraryNaming()
    /// A copy that was just made: the list goes to it.
    @State private var shownCopy: UUID?

    private var naming: LibraryNaming { panelNaming ?? ownNaming }

    private var leave: (() -> Void)? { close ?? isPresented.map { panel in { panel.wrappedValue = false } } }

    /// The model, told which window is asking.
    private func chosen() -> LibraryModel { model.chosen(in: panel ?? page) }

    private enum Ask {
        case files, folder
        case find(LibraryFile)
        case folderOf(LibraryFile)

        var wantsFolder: Bool {
            switch self {
            case .files, .find: false
            case .folder, .folderOf: true
            }
        }
    }

    var body: some View {
        Group {
            if model.path.isEmpty { files } else { LibraryFolderView(model: model, isPage: isPage, open: { chosen().open($0) }, helpFor: help, chooseFolder: { pick(.folder) }, close: leave) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(.rect)
        // A tap anywhere but in the field keeps the name, beside what else the tap does.
        .simultaneousGesture(SpatialTapGesture(coordinateSpace: .global).onEnded { naming.tapped(at: $0.location) }, including: naming.id == nil ? .subviews : .all)
        .background {
            // In a panel its own Escape does this.
            if panelNaming == nil, ownNaming.id != nil {
                Button("Cancel") { ownNaming.end(keeping: false) }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true)
            }
        }
        .environment(\.libraryNaming, naming)
        .fileImporter(isPresented: $isPicking, allowedContentTypes: ask.wantsFolder ? [.folder] : contentTypes, allowsMultipleSelection: picksSeveral) { answer in
            // Cancelled, or the picker could not open: the library stays as it is.
            if case .success(let urls) = answer { picked(urls) }
        }
        .onChange(of: isPicking) { panelIsPicking?.wrappedValue = isPicking }
    }

    // MARK: The files

    private var files: some View {
        let rows = model.recent, canEdit = !rows.isEmpty || !model.recents.folders.isEmpty
        return ScrollViewReader { list in
            fileList(rows, canEdit: canEdit)
                .onChange(of: shownCopy) { _, copy in
                    guard let copy else { return }
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { list.scrollTo(copy) }
                    shownCopy = nil
                }
        }
    }

    private func fileList(_ rows: [LibraryRecent], canEdit: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: isPage ? 28 : 18) {
                VStack(alignment: .leading, spacing: 12) {
                    header(canEdit: canEdit)
                    openButtons
                }
                if rows.isEmpty {
                    exampleSection(LibraryWords.firstExamples, isLarge: true)
                    Text(LibraryWords.nothingYet).font(.subheadline).foregroundStyle(LibraryMetrics.second).padding(.horizontal, isPage ? 0 : 8)
                } else {
                    section(LibraryWords.recent) { recentFiles(rows) }
                }
                if !model.recents.folders.isEmpty || model.ownFolder != nil { section(LibraryWords.folders) { folders } }
                if isEditing, !model.rows.isEmpty || !model.recents.folders.isEmpty { removeAll }
                if !rows.isEmpty { exampleSection(LibraryWords.examples, isLarge: false) }
            }
            .padding(isPage ? 28 : 14)
            .frame(maxWidth: 1200, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        // VoiceOver presses Edit without a tap.
        .onChange(of: isEditing) { naming.end(keeping: true) }
        .onChange(of: canEdit) { _, canEdit in if !canEdit { isEditing = false } }
    }

    private func header(canEdit: Bool) -> some View {
        // The largest text gives the title a line of its own.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                title.lineLimit(1)
                Spacer(minLength: 8)
                headerButtons(canEdit: canEdit)
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) { headerButtons(canEdit: canEdit) }.frame(maxWidth: .infinity, alignment: .trailing)
                title
            }
        }
        .padding(.leading, isPage ? 0 : 8)
    }

    private var title: some View {
        Text(LibraryWords.title)
            .font(isPage ? .largeTitle.bold() : .title2.bold())
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func headerButtons(canEdit: Bool) -> some View {
        if canEdit { textButton(isEditing ? "Done" : "Edit") { isEditing.toggle() } }
        if let leave { LibraryIconButton(title: "Close Library", symbol: "xmark", action: leave) }
    }

    /// The question stands at its button.
    private var removeAll: some View {
        textButton("Remove All…") { isAskingToClear = true }
            .confirmationDialog(model.shelf == nil ? LibraryWords.clearQuestion : LibraryWords.clearQuestionWithOwn, isPresented: $isAskingToClear, titleVisibility: .visible) {
                Button("Remove All", role: .destructive) {
                    model.clear()
                    isEditing = false
                }
            }
    }

    private func textButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).padding(.horizontal, 8).frame(minHeight: LibraryMetrics.target).contentShape(.rect) }
            .buttonStyle(.borderless)
    }

    private var openButtons: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    openFile
                    openFolder(fills: isPage)
                    if isPage { newOne }
                }
                .lineLimit(1)
                // The largest text needs two lines.
                VStack(spacing: 8) {
                    openFile
                    openFolder(fills: true)
                    if isPage { newOne }
                }
            }
            if !isPage { newOne }
            if let problem = model.problems[model.newOne] {
                LibraryProblemView(problem: problem, actions: LibraryEntryActions(remedy: { _ in chosen().beginNew() })).padding(.horizontal, 8)
            }
        }
        .frame(maxWidth: isPage ? (model.shelf == nil ? 420 : 640) : .infinity)
    }

    /// For what the app keeps itself: New Simulation.
    @ViewBuilder private var newOne: some View {
        if let shelf = model.shelf {
            Button { chosen().beginNew() } label: {
                Label(shelf.newTitle, systemImage: "plus").frame(maxWidth: .infinity, minHeight: LibraryMetrics.target - 14)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .disabled(model.stage(of: model.newOne) != nil)
        }
    }

    private var openFile: some View {
        Button { pick(.files) } label: {
            Label(LibraryWords.open(), systemImage: "doc").frame(maxWidth: .infinity, minHeight: LibraryMetrics.target - 14)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
    }

    private func openFolder(fills: Bool) -> some View {
        Button { pick(.folder) } label: {
            Label(LibraryWords.openFolder(), systemImage: "folder").frame(maxWidth: fills ? .infinity : nil, minHeight: LibraryMetrics.target - 14)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .fixedSize(horizontal: !fills, vertical: false)
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: isPage ? 12 : 4) {
            Text(title)
                .font(isPage ? .title3.weight(.semibold) : .subheadline.weight(.semibold))
                .foregroundStyle(isPage ? Color.primary : LibraryMetrics.second)
                .padding(.leading, isPage ? 0 : 8)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    @ViewBuilder private func recentFiles(_ rows: [LibraryRecent]) -> some View {
        if isPage {
            LazyVGrid(columns: Self.columns(LibraryMetrics.cardWidth), alignment: .leading, spacing: 20) { ForEach(rows) { row in recent(row) } }
        } else {
            LazyVStack(spacing: 2) { ForEach(rows) { row in recent(row) } }
        }
    }

    @ViewBuilder private func recent(_ row: LibraryRecent) -> some View {
        switch row {
        case .file(let file): entry(model.entry(for: file), actions(for: file))
        case .kept(let item): entry(model.entry(for: item), actions(for: item))
        case .removed(let removed): LibraryRemovedView(name: removed.item.name, isCard: isPage) { model.undo(removed) }
        }
    }

    @ViewBuilder private func entry(_ entry: LibraryEntry, _ actions: LibraryEntryActions) -> some View {
        if isPage { LibraryCard(entry: entry, isEditing: isEditing, actions: actions) } else { LibraryRow(entry: entry, isEditing: isEditing, actions: actions) }
    }

    @ViewBuilder private func exampleSection(_ title: String, isLarge: Bool) -> some View {
        if !model.examples.isEmpty {
            section(title) {
                if isPage || isLarge {
                    LazyVGrid(columns: Self.columns(isPage && isLarge ? 260 : LibraryMetrics.cardWidth), alignment: .leading, spacing: 20) {
                        ForEach(model.examples) { example in LibraryCard(entry: model.entry(for: example), actions: actions(for: example)) }
                    }
                } else {
                    LazyVStack(spacing: 2) {
                        ForEach(model.examples) { example in LibraryRow(entry: model.entry(for: example), actions: actions(for: example)) }
                    }
                }
            }
        }
    }

    private static func columns(_ least: CGFloat) -> [GridItem] { [GridItem(.adaptive(minimum: least, maximum: least * 1.7), spacing: 20, alignment: .top)] }

    private var folders: some View {
        VStack(spacing: 0) {
            if model.ownFolder != nil {
                LibraryFolderRow(name: LibraryWords.ownFolder(), place: nil, isEditing: isEditing, open: { chosen().browseOwnFolder() }, remove: nil)
            }
            ForEach(model.recents.folders) { folder in
                LibraryFolderRow(name: folder.name, place: LibraryPlace.words(for: folder.path), isEditing: isEditing,
                                 open: { chosen().browse(folder) }, remove: { model.recents.removeFolder(folder.id) })
            }
        }
        .frame(maxWidth: isPage ? 560 : .infinity)
    }

    // MARK: What they do

    private func actions(for file: LibraryFile) -> LibraryEntryActions {
        LibraryEntryActions(open: { chosen().open(file) }, stop: model.stop, remedy: { help(file, $0) }, remove: { model.remove(file.id) })
    }

    private func actions(for item: LibraryKept) -> LibraryEntryActions {
        // While it opens it can be stopped, not removed.
        LibraryEntryActions(open: { chosen().open(item) }, stop: model.stop, remedy: { _ in chosen().open(item) },
                            remove: model.stage(of: item.id) == nil ? { remove(item) } : nil, rename: { model.rename(item, to: $0) }, duplicate: { duplicate(item) })
    }

    private func duplicate(_ item: LibraryKept) {
        guard let copy = model.duplicate(item) else { return }
        shownCopy = copy.id
        AccessibilityNotification.Announcement(LibraryWords.isCopied(copy.name)).post()
    }

    /// With VoiceOver the way to Undo is longer, and it is said that it is there.
    private func remove(_ item: LibraryKept) {
        model.remove(item, undoFor: .seconds(hasVoiceOver ? 40 : 10))
        if model.removed.contains(where: { $0.id == item.id }) { AccessibilityNotification.Announcement(LibraryWords.wasRemoved(item.name)).post() }
    }

    private func actions(for example: LibraryExample) -> LibraryEntryActions {
        LibraryEntryActions(open: { chosen().open(example) }, stop: model.stop, remedy: { _ in chosen().open(example) })
    }

    private func help(_ file: LibraryFile, _ remedy: LibraryProblem.Remedy) {
        switch remedy {
        case .find: pick(.find(file))
        case .chooseFolder: pick(.folderOf(file))
        case .tryAgain: chosen().open(file)
        }
    }

    private var picksSeveral: Bool { if case .files = ask { true } else { false } }

    private func pick(_ ask: Ask) {
        self.ask = ask
        isPicking = true
    }

    private func picked(_ urls: [URL]) {
        guard let first = urls.first else { return }
        switch ask {
        case .files: model.open(urls, from: panel ?? page)
        case .folder: chosen().browse(first)
        case .find(let file): chosen().find(file, at: first)
        case .folderOf(let file): chosen().open(file, in: first)
        }
    }
}

struct LibraryIconButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: LibraryMetrics.target, height: LibraryMetrics.target)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(title)
        .help(title)
    }
}

/// A folder the library remembers.
struct LibraryFolderRow: View {
    let name: String
    let place: String?
    let isEditing: Bool
    let open: () -> Void
    let remove: (() -> Void)?

    var body: some View {
        HStack(spacing: 4) {
            if isEditing, let remove {
                LibraryRemoveButton(name: name, remove: remove)
            }
            Button(action: open) {
                HStack(spacing: 13) {
                    Image(systemName: "folder").font(.title3).foregroundStyle(.tint).frame(width: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        FileNameText(name, longestPart: LibraryMetrics.longestNamePart).foregroundStyle(.primary).lineLimit(2)
                        if let place { Text(place).font(.subheadline).foregroundStyle(LibraryMetrics.second).lineLimit(1).truncationMode(.head) }
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 8)
                .frame(minHeight: 52)
                .contentShape(.rect(cornerRadius: 12))
            }
            .buttonStyle(LibraryPressStyle(radius: 12))
            .disabled(isEditing)
            .accessibilityLabel([name, place].compactMap(\.self).joined(separator: ", "))
        }
        .contextMenu {
            if let remove { Button("Remove from Library", systemImage: "minus.circle", role: .destructive, action: remove) }
        }
    }
}
