//
//  CrystalStyleControls.swift
//  Role: the reader's two choices as controls, for the Crystal section of an inspector and for the View menu, on the Mac and on iPad:
//        the style and the lens. Both apps use these, so the words and the reason for a style that is not offered are the same.
//

import SwiftUI

/// The Style row: Ball and Stick, Space Filling, Polyhedra. A menu: on the Mac, Tab reaches it with keyboard navigation on.
public struct CrystalStylePicker: View {
    @Binding private var style: CrystalStyle
    private let hasPolyhedra: Bool
    /// Why there are no polyhedra, for the help text and VoiceOver's hint; the row below is left to the app.
    private let reason: String?

    /// A row of a form; without polyhedra a second row says why.
    /// - Parameter hasPolyhedra: whether the coordination on screen has any (`CrystalCoordination.polyhedra`).
    public init(selection: Binding<CrystalStyle>, hasPolyhedra: Bool) {
        _style = selection
        self.hasPolyhedra = hasPolyhedra; reason = nil
    }

    /// The menu alone, for a row of the app's own.
    /// - Parameter noPolyhedra: why polyhedra are off, such as `CrystalStyle.noPolyhedra(chosen:)`; nil where they can be drawn.
    public init(selection: Binding<CrystalStyle>, noPolyhedra: String?) {
        _style = selection
        hasPolyhedra = noPolyhedra == nil; reason = noPolyhedra
    }

    public var body: some View {
        picker
        // A row of its own, as every note in the inspectors: beside the menu it left too little room for the style's name.
        if reason == nil, !hasPolyhedra {
            Text(CrystalStyle.noPolyhedra(chosen: style == .polyhedra)).font(.footnote).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var help: String { reason.map { style.help + " " + $0 } ?? style.help }

    private var picker: some View {
        Picker("Style", selection: $style) {
            ForEach(CrystalStyle.allCases) { choice in
                Label(choice.title, systemImage: choice.symbol)
                    .tag(choice)
                    // The style that is on stays in the list: a phase without polyhedra may arrive while it is chosen.
                    .selectionDisabled(choice == .polyhedra && !hasPolyhedra && style != .polyhedra)
            }
        }
        .pickerStyle(.menu)
        .help(help)
        .accessibilityHint(help)
        .accessibilityIdentifier("crystal-style")
    }
}

/// The Perspective switch: a row in an inspector, a menu item with a tick in the View menu.
public struct CrystalPerspectiveToggle: View {
    @Binding private var isOn: Bool

    public init(isOn: Binding<Bool>) { _isOn = isOn }

    public var body: some View {
        Toggle("Perspective", isOn: $isOn)
            .help(CrystalAppearance.perspectiveHelp)
            .accessibilityHint(CrystalAppearance.perspectiveHelp)
            .accessibilityIdentifier("crystal-perspective")
    }
}
