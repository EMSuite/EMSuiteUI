//
//  RegionTools.swift
//  Role: the region tools as a strip beside a room's maps (EMSuiteUI#314): the mapping from `RegionTool` to the picture tools of
//        `ShellControls`, and the maps with the strip at their leading edge and the tool in hand named above them. The EDS room hosts
//        it when the app sets `EDXRoomState.toolsBesideMaps`; an app's own map room (EELS) hosts it with `regionTools`.
//

import ShellControls
import ShellLayout
import SwiftUI

extension RegionTool {
    /// The tool as a picture's strip draws it: its word, symbol and hint, on ⌃⌘0 (Select) to ⌃⌘4 (Line).
    ///
    /// - Parameters:
    ///   - room: The room's prefix in the accessibility identifier: "edx" gives "edx.tool.rectangle".
    public func pictureTool(room: String) -> PictureTool<RegionTool> {
        let key: KeyEquivalent = switch self {
        case .pointer: "0"
        case .rectangle: "1"
        case .ellipse: "2"
        case .polygon: "3"
        case .line: "4"
        }
        return PictureTool(id: self, title: title, systemImage: symbolName, instruction: hint,
                           shortcut: KeyboardShortcut(key, modifiers: [.command, .control]), accessibilityIdentifier: "\(room).tool.\(rawValue)")
    }
}

extension View {
    /// Puts the region tools beside these maps, and the tool in hand with its instruction in a line above them.
    ///
    /// - Parameters:
    ///   - selection: The tool in hand.
    ///   - room: See `RegionTool.pictureTool(room:)`.
    ///   - answersShortcuts: See `PictureToolStrip`: false where a menu has the same keys.
    ///   - zoom: The maps' shared transform, for Zoom In, Fit and Zoom Out under the tools, all maps at once; nil for no buttons.
    public func regionTools(_ selection: Binding<RegionTool>, room: String, answersShortcuts: Bool = true,
                            zoom: Binding<MapViewTransform>? = nil) -> some View {
        VStack(spacing: 0) {
            RegionToolLine(tool: selection.wrappedValue, room: room)
            self.pictureTools(RegionTool.allCases.map { $0.pictureTool(room: room) }, selection: selection, answersShortcuts: answersShortcuts) {
                if let zoom { MapZoomButtons(transform: zoom) }
            }
        }
        // The line and the strip keep a panel's distance from the pane's edge (`CentrePanel`); the maps keep their own at the other sides.
        .padding(.leading, LayoutPolicy.centrePanelPadding)
    }
}

/// The tool in hand over the maps. Under a finger there is no tooltip to read the rest of the sentence in, so it takes a second line where
/// the window is narrow or the type is large, and the height the longest tool needs: a change of tool must not move the maps.
private struct RegionToolLine: View {
    let tool: RegionTool
    let room: String
    @Environment(\.roomyControls) private var isRoomy

    var body: some View {
        if isRoomy {
            ZStack(alignment: .leading) {
                ForEach(RegionTool.allCases, id: \.self) { line($0).hidden() }
                line(tool)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: LayoutPolicy.paneHeaderHeight, alignment: .leading)
            .padding(.trailing, LayoutPolicy.centrePanelPadding)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        } else {
            PictureToolLine(tool.pictureTool(room: room))
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: LayoutPolicy.paneHeaderHeight)
        }
    }

    private func line(_ tool: RegionTool) -> some View {
        PictureToolLine(tool.pictureTool(room: room), lines: 3)
    }
}
