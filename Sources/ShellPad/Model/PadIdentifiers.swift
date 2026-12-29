//
//  PadIdentifiers.swift
//  Role: the accessibility identifiers of the frame's own controls, so a UI test finds them. An app keeps the defaults or sets its own.
//

/// The names a UI test finds the frame's controls by. Each has a default; an app sets the ones it wants different.
public nonisolated struct PadIdentifiers: Equatable, Sendable {
    public var library = "pad.library"
    public var name = "pad.name"
    /// The steps in the top row. A segment is found by its title.
    public var steps = "pad.steps"
    /// The steps as a menu on the name, in a window too narrow for them.
    public var stepsMenu = "pad.stepsMenu"
    public var undo = "pad.undo"
    public var redo = "pad.redo"
    public var export = "pad.export"
    public var settings = "pad.settings"
    /// The bottom line's sentence, which opens the tray.
    public var line = "pad.line"
    public var verb = "pad.verb"
    public var tray = "pad.tray"
    public var trayTabs = "pad.trayTabs"
    public var settingsPanel = "pad.settingsPanel"
    public var zoomOut = "pad.zoomOut"
    public var zoomFit = "pad.zoomFit"
    public var zoomIn = "pad.zoomIn"
    public var swap = "pad.swap"
    /// The number pad beside a field.
    public var numberPad = "pad.numberPad"
    /// Before a key's name: "pad.key.5", "pad.key.separator", "pad.key.minus", "pad.key.delete", "pad.key.done".
    public var keyPrefix = "pad.key."
    /// Before a tool's own id, for a tool without an `accessibilityIdentifier`: "pad.tool.pan".
    public var toolPrefix = "pad.tool."
    /// Before a picture's id: "pad.picture.pattern".
    public var picturePrefix = "pad.picture."

    public init() {}
}
