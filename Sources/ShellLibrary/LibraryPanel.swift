//
//  LibraryPanel.swift
//  Role: the library as a panel over the picture on screen (iPad, and a Mac window that shows a file). It leaves when a file has opened, when the
//        person taps the picture beside it, with its close button and with Escape. It comes when a file can't be opened, and says why; also
//        when a file has to be downloaded, or a folder was dropped on the picture.
//

import SwiftUI

extension View {
    /// Shows `library` over this view, at its leading edge, while `isPresented`.
    public func libraryPanel(isPresented: Binding<Bool>, model: LibraryModel, library: @escaping () -> LibraryView) -> some View {
        modifier(LibraryPanel(isPresented: isPresented, model: model, library: library))
    }

    /// At the root of each window: the library as the empty window's page and as the panel over the picture that follows it are then one, and
    /// what the page could not open is said by the panel.
    public func libraryWindow() -> some View { modifier(LibraryWindow()) }
}

private struct LibraryWindow: ViewModifier {
    @State private var window = UUID()
    func body(content: Content) -> some View { content.environment(\.libraryWindow, window) }
}

private struct LibraryPanel: ViewModifier {
    @Binding var isPresented: Bool
    let model: LibraryModel
    let library: () -> LibraryView

    @State private var own = UUID()
    @Environment(\.libraryWindow) private var root
    /// The file picker is over the panel and would go with it.
    @State private var isPicking = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var window: UUID { root ?? own }

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(isPresented)
            .overlay {
                if isPresented {
                    // A tap beside the panel closes it and does nothing to the picture.
                    Color.black.opacity(0.12)
                        .ignoresSafeArea()
                        .contentShape(.rect)
                        .onTapGesture { isPresented = false }
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .leading) {
                if isPresented {
                    library()
                        .frame(maxWidth: LibraryView.panelWidth)
                        .glassEffect(.regular, in: .rect(cornerRadius: 32))
                        .clipShape(.rect(cornerRadius: 32))
                        .padding(12)
                        .accessibilityAddTraits(.isModal)
                        .accessibilityAction(.escape) { isPresented = false }
                        // Escape as a button's key: a panel nobody has clicked in has no focus, and gets no exit command.
                        .background {
                            Button("Close Library") { isPresented = false }
                                .keyboardShortcut(.cancelAction)
                                .opacity(0)
                                .accessibilityHidden(true)
                        }
                        .transition(reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? .easeOut(duration: 0.15) : .smooth(duration: 0.28), value: isPresented)
            .environment(\.libraryWindow, window)
            .environment(\.libraryIsPicking, $isPicking)
            // The page that was here before the picture may have left something to say.
            .onAppear { if model.hasMoreToSay(in: window) { isPresented = true } }
            .onChange(of: model.panelWish(for: window)) { _, wish in
                guard let wish else { return }
                if wish.isShown { isPresented = true } else if !isPicking { isPresented = false }
            }
    }
}
