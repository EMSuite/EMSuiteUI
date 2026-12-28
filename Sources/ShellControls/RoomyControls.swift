//
//  RoomyControls.swift
//  Role: whether the shared controls take a touch-sized target (EMSuiteUI#295). ShellInspector's `inspectorDensity` sets it, so a host
//        asks once; the default on the Mac is off, and a control then looks and measures as it always did. On iPad it is on (EMSuiteUI#293).
//

import SwiftUI

private struct RoomyControlsKey: EnvironmentKey {
    #if os(macOS)
    static let defaultValue = false
    #else
    static let defaultValue = true
    #endif
}

extension EnvironmentValues {
    /// Shared controls take a 44-pt target and body-sized readouts; on the Mac off unless a host asks for the roomy inspector, on iPad on.
    public var roomyControls: Bool {
        get { self[RoomyControlsKey.self] }
        set { self[RoomyControlsKey.self] = newValue }
    }
}

/// The least side of a touch target (HIG, Layout: 44 by 44 pt).
nonisolated enum RoomyMetrics {
    static let target: CGFloat = 44
}
