//
//  PadFrameState.swift
//  Role: what a person has opened, closed or picked in the iPad frame, and what each press does to it. The rooms' own state (results,
//        settings, marks) is the app's; this is the frame's alone. No SwiftUI.
//

import Foundation
import Observation

/// The two sides of the tray where the settings have no panel.
public nonisolated enum PadTrayTab: String, CaseIterable, Identifiable, Sendable {
    case results, settings

    public var id: String { rawValue }
    public var title: String { self == .results ? "Results" : "Settings" }
}

/// One window's frame. The window owns it as `@State`.
@MainActor
@Observable
public final class PadFrameState {
    public private(set) var isTrayOpen = false
    public private(set) var trayTab = PadTrayTab.results
    /// Whether the person wants the settings panel, where the window has one.
    public private(set) var isSettingsPanelOpen = true
    public var isLibraryOpen = false
    /// The picture last touched, which the zoom buttons act on.
    private var touchedPicture: String?
    /// The main pictures that have changed places with their second one, so a step keeps the person's choice.
    private var swapped: Set<String> = []

    public init() {}

    // MARK: The tray

    /// A press on the bottom line or its chevron.
    public func toggleTray() { setTray(open: !isTrayOpen) }

    /// Closing it goes back to the results: the line then opens what it speaks of.
    public func setTray(open: Bool) {
        if isTrayOpen != open { isTrayOpen = open }
        if !open, trayTab != .results { trayTab = .results }
    }

    public func showTray(_ tab: PadTrayTab) {
        trayTab = tab
        isTrayOpen = true
    }

    // MARK: The settings

    /// Whether the step's settings are on screen: the button in the top row is lit then.
    public func showsSettings(in window: CGSize) -> Bool {
        switch PadSettingsPlacement(window: window) {
        case .panel: PadFrameLayout.isSettingsPanelShown(window: window, isWanted: isSettingsPanelOpen, isTrayOpen: isTrayOpen)
        case .tray: isTrayOpen && trayTab == .settings
        }
    }

    /// A press on the Settings button: it always changes what is on screen. A panel that made room for the tray comes back, and the
    /// tray closes.
    public func pressSettings(in window: CGSize) {
        let isShown = showsSettings(in: window)
        switch PadSettingsPlacement(window: window) {
        case .panel:
            isSettingsPanelOpen = !isShown
            if !isShown, isTrayOpen, window.height < PadMetrics.panelBesideTrayLeastHeight { setTray(open: false) }
        case .tray:
            if isShown { setTray(open: false) } else { showTray(.settings) }
        }
    }

    /// The window turned or was resized. Settings open in the tray move to the panel; a panel does not open the tray by itself, which
    /// would cover the picture unasked.
    public func windowChanged(from old: CGSize, to new: CGSize) {
        guard PadSettingsPlacement(window: old) == .tray, PadSettingsPlacement(window: new) == .panel, trayTab == .settings else { return }
        if isTrayOpen { isSettingsPanelOpen = true }
        setTray(open: false)
    }

    // MARK: The pictures

    /// The step's pictures as the person has them: the main one first, unless they have changed places.
    public func ordered(_ pictures: [PadPicture]) -> [PadPicture] {
        guard pictures.count == 2, swapped.contains(pictures[0].id) else { return pictures }
        return [pictures[1], pictures[0]]
    }

    /// Changes the places of a step's two pictures. `pictures` is the step's own list, not `ordered(_:)`.
    public func swap(_ pictures: [PadPicture]) {
        guard pictures.count == 2 else { return }
        swapped.formSymmetricDifference([pictures[0].id])
    }

    /// The picture the zoom buttons act on: the one last touched, else the step's main one.
    public func activePicture(of pictures: [PadPicture]) -> PadPicture? {
        pictures.first { $0.id == touchedPicture } ?? pictures.first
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
