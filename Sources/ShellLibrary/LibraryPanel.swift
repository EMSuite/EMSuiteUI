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
    @State private var naming = LibraryNaming()
    /// How far down from the window's top its own buttons reach, on an iPad in a window that does not fill the screen; and the safe area there.
    @State private var windowButtons: CGFloat = 0
    @State private var safeTop: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var window: UUID { root ?? own }

    /// On a whole iPad screen the panel lies on the picture's top row, which begins right under the status bar: it covers the capsule with the
    /// file's name, whose upper edge would else look out. In a window it stays under the window's own buttons, on a Mac under the toolbar.
    private var isOverTopRow: Bool {
        #if os(iOS)
        safeTop > 0 && windowButtons <= safeTop
        #else
        false
        #endif
    }

    /// While a name is changed it brings the old one back and leaves the panel.
    private func escape() {
        if naming.id == nil { isPresented = false } else { naming.end(keeping: false) }
    }

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(isPresented)
            .overlay {
                if isPresented {
                    // A tap beside the panel closes it and does nothing to the picture.
                    Color.black.opacity(0.22)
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
                        .environment(\.libraryIsPresented, $isPresented)
                        // As wide as the window in a narrow one.
                        .frame(maxWidth: LibraryView.panelWidth)
                        .modifier(LibraryPanelGround())
                        .padding(.leading, isOverTopRow ? 8 : 12)
                        .padding([.trailing, .bottom], 12)
                        .padding(.top, isOverTopRow ? -4 : 12 + max(0, windowButtons - safeTop))
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel(LibraryWords.title)
                        .accessibilityIdentifier("library.panel")
                        .accessibilityAddTraits(.isModal)
                        .accessibilityAction(.escape) { escape() }
                        // Escape as a button's key: a panel nobody has clicked in has no focus, and gets no exit command.
                        .background {
                            Button("Close Library") { escape() }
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
            .environment(\.libraryNaming, naming)
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { safeTop = $0 }
            .background {
                // Measured from the window's edge, under its buttons.
                Color.clear
                    .onGeometryChange(for: CGFloat.self) { $0.containerCornerInsets.topLeading.height } action: { windowButtons = $0 }
                    .ignoresSafeArea()
            }
            // The page that was here before the picture may have left something to say.
            .onAppear { if model.hasMoreToSay(in: window) { isPresented = true } }
            .onChange(of: model.panelWish(for: window)) { _, wish in
                guard let wish else { return }
                if wish.isShown { isPresented = true } else if !isPicking { isPresented = false }
            }
    }
}

/// Glass, dense enough to read on over any picture, as the iPad frame's settings; no glass with Reduce Transparency. The glass lies behind the
/// library and not around it: glass changes the colours of what it holds, for a ground that shows through, and only the window server draws that, so
/// that a picture test would show other words than the screen.
private struct LibraryPanelGround: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 32, style: .continuous)
        let ground = scheme == .dark ? Color(red: 0.114, green: 0.114, blue: 0.125) : Color(red: 0.976, green: 0.976, blue: 0.984)
        content
            .clipShape(shape)
            .background(ground.opacity(reduceTransparency ? 1 : 0.86), in: shape)
            .background { Color.clear.glassEffect(reduceTransparency ? .identity : .regular, in: shape) }
            .overlay { shape.strokeBorder(Color.primary.opacity(contrast == .increased ? 0.5 : 0), lineWidth: 1).allowsHitTesting(false) }
    }
}
