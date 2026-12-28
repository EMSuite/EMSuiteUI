//
//  PadPanels.swift
//  Role: the settings panel on the right, the settings' scrolling content for the panel and the tray, and the library over the window.
//

import ShellInspector
import SwiftUI

/// The step's settings in touch-sized rows, scrolling, for the panel and the tray's second tab.
struct PadSettingsContent<Settings: View>: View {
    let settings: Settings
    var measured: ((CGFloat) -> Void)?

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 0) { settings }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured?($0) }
                .padding(.bottom, PadTrayHeights.bottomPadding)
        }
        .scrollBounceBehavior(.basedOnSize)
        .environment(\.inspectorDensity, .roomy)
    }
}

/// The settings beside the picture, in a window with room for them.
struct PadSettingsPanel<Settings: View>: View {
    let settings: Settings
    let identifier: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PadLook.settingsRadius, style: .continuous)
        PadSettingsContent(settings: settings)
            .contentMargins(.top, 16, for: .scrollContent)
            .clipShape(shape)
            .padSurface(shape, isDense: true)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Settings")
            .accessibilityIdentifier(identifier)
    }
}

/// The library over the window from its left edge, the top row included. A press beside it closes it.
struct PadLibraryPanel<Library: View>: View {
    let state: PadFrameState
    let identifiers: PadIdentifiers
    /// How far down from the safe area the window's own buttons reach.
    let topClearance: CGFloat
    let library: Library
    private static var width: CGFloat { 348 }
    private static var margin: CGFloat { 12 }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PadLook.libraryRadius, style: .continuous)
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.22)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: close)
                .accessibilityHidden(true)
                .transition(.opacity)
            VStack(spacing: 0) {
                HStack {
                    Text("Library")
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    Button("Close", systemImage: "xmark", action: close)
                        .labelStyle(.iconOnly)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: PadMetrics.target, height: PadMetrics.target)
                        .contentShape(Circle())
                        .buttonStyle(.plain)
                        .keyboardShortcut(.cancelAction)
                        .padPointer()
                        .accessibilityIdentifier(identifiers.closeLibrary)
                }
                .padding(.leading, 22)
                .padding(.trailing, 12)
                .padding(.top, 12)
                library
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .clipShape(shape)
            .padSurface(shape, isDense: true)
            .frame(maxWidth: Self.width)
            .padding(Self.margin)
            .padding(.top, topClearance)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Library")
            .accessibilityIdentifier(identifiers.libraryPanel)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape, close)
            .transition(.move(edge: .leading))
        }
    }

    private func close() { state.isLibraryOpen = false }
}
