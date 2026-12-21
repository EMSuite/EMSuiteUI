//
//  RoomyControls.swift
//  Role: whether the shared controls take a touch-sized target (EMSuiteUI#295). ShellInspector's `inspectorDensity` sets it, so a host
//        asks once; the default is off, and a control then looks and measures as it always did.
//

import SwiftUI

private struct RoomyControlsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Shared controls take a 44-pt target and body-sized readouts; off unless a host asks for the roomy inspector.
    public var roomyControls: Bool {
        get { self[RoomyControlsKey.self] }
        set { self[RoomyControlsKey.self] = newValue }
    }
}

/// The least side of a touch target (HIG, Layout: 44 by 44 pt).
nonisolated enum RoomyMetrics {
    static let target: CGFloat = 44
}
