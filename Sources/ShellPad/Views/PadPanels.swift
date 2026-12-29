//
//  PadPanels.swift
//  Role: the settings panel on the right, and the settings' scrolling content for the panel and the tray.
//

import ShellInspector
import SwiftUI

/// The step's settings in touch-sized rows, scrolling, for the panel and the tray's second tab.
struct PadSettingsContent<Settings: View>: View {
    let settings: Settings
    /// The sentence's second words, where the bottom line has no room for them and the tray no results.
    var detail: String?
    /// For the tray, which is as high as they are; nil in the panel.
    var moment: PadTrayHeights.Moment?
    var measured: ((PadMeasured) -> Void)?
    @Environment(\.padScrolling) private var scrolling

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 0) {
                if let detail { PadSentenceDetail(detail: detail).padding(.bottom, 8) }
                settings
            }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .onGeometryChange(for: PadMeasured?.self) { [moment] proxy in
                    moment.map { PadMeasured(height: proxy.size.height, moment: $0) }
                } action: { if let height = $0 { measured?(height) } }
                .padding(.bottom, PadTrayHeights.bottomPadding)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onScrollPhaseChange { _, phase in if phase == .idle { scrolling?.ended?() } }
        .environment(\.inspectorDensity, .roomy)
        .environment(\.inspectorLegibility, .high)
    }
}

/// The settings beside the picture, in a window with room for them.
struct PadSettingsPanel<Settings: View>: View {
    let settings: Settings
    let identifier: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PadLook.settingsRadius, style: .continuous)
        PadSettingsContent(settings: settings)
            // The first heading's row brings most of the room over its words.
            .contentMargins(.top, 4, for: .scrollContent)
            .clipShape(shape)
            .padSurface(shape, isDense: true)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Settings")
            .accessibilityIdentifier(identifier)
    }
}
