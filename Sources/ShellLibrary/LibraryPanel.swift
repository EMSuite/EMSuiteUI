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
}

private struct LibraryPanel: ViewModifier {
    @Binding var isPresented: Bool
    let model: LibraryModel
    let library: () -> LibraryView

    @State private var window = UUID()
    /// The file picker is over the panel and would go with it.
    @State private var isPicking = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
            .onChange(of: model.panelWish(for: window)) { _, wish in
                guard let wish else { return }
                if wish.isShown { isPresented = true } else if !isPicking { isPresented = false }
            }
    }
}
