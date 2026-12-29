//
//  PadFrameState.swift
//  Role: what a person has opened, closed or picked in the iPad frame, and what each press does to it. The rooms' own state (results,
//        settings, marks) is the app's; this is the frame's alone. No SwiftUI.
//

import CoreGraphics
import Foundation
import Observation

/// The two sides of the tray where the settings have no panel.
public nonisolated enum PadTrayTab: String, CaseIterable, Identifiable, Sendable {
    case results, settings

    public var id: String { rawValue }
    public var title: String { self == .results ? "Results" : "Settings" }
}

/// What the tray shows for a step.
public nonisolated enum PadResults: Equatable, Sendable {
    /// Nothing: the bottom line has only its sentence and its verb.
    case none
    /// Numbers or a table: the tray is as high as they are, up to its limit, and scrolls then.
    case fitting
    /// A plot: it gets the whole height the tray may have, and scrolls only under the sentence's words at the accessibility sizes.
    case filling
}

/// What a press on the line or on Settings depends on: the window, and whether the step has results and settings to show.
public nonisolated struct PadSituation: Equatable, Sendable {
    public var window: CGSize
    public var hasResults: Bool
    /// Whether the step has settings. Before a file is open there is nothing to set, and nothing on screen promises it.
    public var hasSettings: Bool
    public var text: PadTextClass

    public init(window: CGSize, hasResults: Bool, hasSettings: Bool = true, text: PadTextClass = .standard) {
        self.window = window
        self.hasResults = hasResults
        self.hasSettings = hasSettings
        self.text = text
    }

    var placement: PadSettingsPlacement { PadSettingsPlacement(window: window, text: text) }
    /// Without results the tray has only the settings to show, and nothing where those have a panel or are none.
    public var canOpenTray: Bool { hasResults || hasSettings && placement == .tray }
    /// Whether the tray has both sides, and so its Results and Settings tabs.
    var hasTabs: Bool { hasResults && hasSettings && placement == .tray }
}

/// One window's frame. The window owns it as `@State`.
@MainActor
@Observable
public final class PadFrameState {
    /// What the person wants; what is on screen depends on the step and the window too (`showsTray(in:)`, `showsSettings(in:)`).
    private var isTrayOpen = false
    private var trayTab = PadTrayTab.results
    private var isSettingsPanelOpen = true
    /// Set by the Library button. The app binds the library's panel to it.
    public var isLibraryOpen = false
    /// The picture last touched, which the zoom buttons act on.
    private var touchedPicture: String?
    /// The main pictures that have changed places with their second one, so a step keeps the person's choice.
    private var swapped: Set<String> = []

    public init() {}

    // MARK: The tray

    /// Whether the tray is open on screen. A tray that was opened for the results shows only its line in a step without any, and the next step
    /// has it again: settings never come up unasked.
    public func showsTray(in situation: PadSituation) -> Bool {
        isTrayOpen && situation.canOpenTray && (situation.hasResults || trayTab == .settings)
    }

    /// The side of the tray on screen.
    public func tab(in situation: PadSituation) -> PadTrayTab {
        guard situation.placement == .tray, situation.hasSettings else { return .results }
        return situation.hasResults ? trayTab : .settings
    }

    /// A press on the bottom line, or a drag on it that ended here.
    public func setTray(open: Bool, in situation: PadSituation) {
        if open {
            guard situation.canOpenTray else { return }
            show(situation.hasResults ? .results : .settings)
        } else {
            closeTray()
        }
    }

    public func toggleTray(in situation: PadSituation) { setTray(open: !showsTray(in: situation), in: situation) }

    /// Opens the tray on one of its sides.
    public func show(_ tab: PadTrayTab) {
        if trayTab != tab { trayTab = tab }
        if !isTrayOpen { isTrayOpen = true }
    }

    /// Closing goes back to the results: the line then opens what it speaks of.
    private func closeTray() {
        if isTrayOpen { isTrayOpen = false }
        if trayTab != .results { trayTab = .results }
    }

    // MARK: The settings

    /// Whether the step's settings are on screen: the button in the top row is lit then.
    public func showsSettings(in situation: PadSituation) -> Bool {
        guard situation.hasSettings else { return false }
        let isTrayShown = showsTray(in: situation)
        return switch situation.placement {
        case .panel: PadFrameLayout.isSettingsPanelShown(window: situation.window, placement: .panel, isWanted: isSettingsPanelOpen, isTrayOpen: isTrayShown)
        case .tray: isTrayShown && tab(in: situation) == .settings
        }
    }

    /// A press on the Settings button: it always changes what is on screen. A panel that made room for the tray comes back, and the
    /// tray closes.
    public func pressSettings(in situation: PadSituation) {
        guard situation.hasSettings else { return }
        let isShown = showsSettings(in: situation)
        switch situation.placement {
        case .panel:
            isSettingsPanelOpen = !isShown
            if !isShown, !showsSettings(in: situation) { closeTray() }
        case .tray:
            if isShown { closeTray() } else { show(.settings) }
        }
    }

    /// The window turned or was resized, or the text size changed. Settings open in the tray move to the panel; a panel does not open the
    /// tray by itself, which would cover the picture unasked.
    func situationChanged(from before: PadSituation, to after: PadSituation) {
        guard before.placement == .tray, after.placement == .panel, showsSettings(in: before) else { return }
        isSettingsPanelOpen = true
        closeTray()
    }

    // MARK: The pictures

    /// The step's pictures as the person has them: the main one first, unless they have changed places.
    public func ordered(_ pictures: [PadPicture]) -> [PadPicture] {
        guard let main = pictures.first, swapped.contains(Self.step(of: pictures)), let second = Self.swappable(pictures) else { return pictures }
        return [second.at(main.place), main.at(second.place)] + pictures.dropFirst().filter { $0.id != second.id }
    }

    /// A step is known by its pictures: another step with the same main picture beside another second one keeps its own order.
    private static func step(of pictures: [PadPicture]) -> String { pictures.map(\.id).joined(separator: "\n") }

    /// The picture that can change places with the main one: not a strip, whose shape is its place, and nothing with a spectrum, which stands
    /// above or below its map either way.
    static func swappable(_ pictures: [PadPicture]) -> PadPicture? {
        guard let main = pictures.first, main.kind != .spectrum, let second = pictures.dropFirst().first(where: { $0.place != .strip }),
              second.kind != .spectrum else { return nil }
        return second
    }

    /// Changes the places of a step's main and second picture. `pictures` is the step's own list, not `ordered(_:)`.
    public func swap(_ pictures: [PadPicture]) {
        guard Self.swappable(pictures) != nil else { return }
        swapped.formSymmetricDifference([Self.step(of: pictures)])
        // The one that is large now is the one to look at.
        touchedPicture = nil
    }

    /// The picture the zoom buttons act on: the one last touched, else the large one; never one that does not zoom.
    public func activePicture(of pictures: [PadPicture]) -> PadPicture? {
        let zoomed = ordered(pictures).filter { !$0.isStill }
        return zoomed.first { $0.id == touchedPicture } ?? zoomed.first
    }

    /// Another step opened: its main picture is the active one, also where it shows the picture last touched.
    public func stepChanged() {
        if touchedPicture != nil { touchedPicture = nil }
    }

    public func touch(_ picture: PadPicture.ID) {
        if touchedPicture != picture { touchedPicture = picture }
    }
}

/// A finger dragging the bottom line up or down: the tray follows it, and opens or closes when it lifts.
public nonisolated enum PadTrayDrag {
    /// Slower than this (points a second), the distance decides; faster, the direction.
    static let flick: CGFloat = 300
    /// A drag shorter than this changes nothing.
    static let leastDistance: CGFloat = 24

    /// The tray's height under the finger, never past its two ends.
    public static func height(isOpen: Bool, translation: CGFloat, closed: CGFloat, open: CGFloat) -> CGFloat {
        min(max((isOpen ? open : closed) - translation, closed), max(closed, open))
    }

    /// Whether the tray is open after the finger lifts. `translation` and `velocity` grow downward.
    public static func endsOpen(isOpen: Bool, translation: CGFloat, velocity: CGFloat) -> Bool {
        if abs(velocity) > flick { return velocity < 0 }
        return abs(translation) > leastDistance ? translation < 0 : isOpen
    }
}
