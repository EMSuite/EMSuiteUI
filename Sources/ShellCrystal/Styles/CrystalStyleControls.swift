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
    private let explains: Bool

    /// - Parameters:
    ///   - hasPolyhedra: whether the coordination on screen has any (`CrystalCoordination.polyhedra`).
    ///   - explains: writes why there are none in a row below. False for the menu alone, inside a row of the app's own; the app then
    ///     writes `CrystalStyle.noPolyhedra(chosen:)` under that row.
    public init(selection: Binding<CrystalStyle>, hasPolyhedra: Bool, explains: Bool = true) {
        _style = selection
        self.hasPolyhedra = hasPolyhedra; self.explains = explains
    }

    public var body: some View {
        picker
        // A row of its own, as every note in the inspectors: beside the menu it left too little room for the style's name.
        if explains, !hasPolyhedra {
            Text(CrystalStyle.noPolyhedra(chosen: style == .polyhedra)).font(.footnote).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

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
        .help(style.help)
        .accessibilityHint(style.help)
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
