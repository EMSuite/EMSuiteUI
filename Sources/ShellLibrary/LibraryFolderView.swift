//
//  LibraryFolderView.swift
//  Role: a folder looked through inside the library: its folders and the measurements the app opens, a pair of files as one row.
//

import SwiftUI

struct LibraryFolderView: View {
    let model: LibraryModel
    let isPage: Bool
    let open: (LibraryListing.Item) -> Void
    let helpFor: (LibraryFile, LibraryProblem.Remedy) -> Void
    let chooseFolder: () -> Void
    let close: (() -> Void)?

    var body: some View {
        if let browsing = model.path.last {
            VStack(alignment: .leading, spacing: 0) {
                header(browsing)
                content(browsing).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: isPage ? 760 : .infinity)
        }
    }

    private func header(_ browsing: LibraryModel.Browsing) -> some View {
        HStack(spacing: 0) {
            LibraryIconButton(title: model.path.count > 1 ? "Back" : "Back to Library", symbol: "chevron.backward", action: model.back)
            Text(browsing.name).font(.title3.bold()).lineLimit(1).truncationMode(.middle).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            LibraryIconButton(title: "Refresh", symbol: "arrow.clockwise") { model.refresh() }
                .disabled(browsing.url == nil)
            if let close { LibraryIconButton(title: "Close Library", symbol: "xmark", action: close) }
        }
        .padding(.horizontal, isPage ? 16 : 6)
        .padding(.vertical, 10)
    }

    @ViewBuilder private func content(_ browsing: LibraryModel.Browsing) -> some View {
        switch browsing.content {
        case .loading:
            ProgressView().controlSize(.large)
        case .failed(let problem):
            ContentUnavailableView {
                Label("Can’t Show This Folder", systemImage: "folder.badge.questionmark")
            } description: {
                Text(LibraryWords.folder(browsing.name, problem))
            } actions: {
                Button(LibraryWords.chooseFolder, action: chooseFolder).buttonStyle(.bordered).controlSize(.large)
            }
        case .listed(let listing) where listing.items.isEmpty:
            ContentUnavailableView("Nothing to Open", systemImage: "folder", description: Text(LibraryWords.emptyFolder(browsing.name)))
        case .listed(let listing):
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(listing.items) { item in LibraryFolderItem(model: model, item: item, open: open, helpFor: helpFor) }
                    if listing.isCut {
                        Text(LibraryWords.tooManyFiles(shown: listing.items.count)).font(.subheadline).foregroundStyle(LibraryMetrics.second).padding()
                    }
                }
                .padding(isPage ? 16 : 8)
            }
        }
    }
}

/// A row of its own, so a file that opens redraws its row and not the folder.
private struct LibraryFolderItem: View {
    let model: LibraryModel
    let item: LibraryListing.Item
    let open: (LibraryListing.Item) -> Void
    let helpFor: (LibraryFile, LibraryProblem.Remedy) -> Void

    var body: some View {
        LibraryRow(entry: model.entry(for: item), actions: LibraryEntryActions(
            open: { open(item) }, stop: model.stop,
            remedy: { remedy in if let file = model.row(for: item) { helpFor(file, remedy) } }))
    }
}
