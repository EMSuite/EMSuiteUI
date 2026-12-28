//
//  SegmentedControl.swift
//  Role: the inspector's one segmented control, always the full inspector width (control placement standard). AppKit because SwiftUI's
//        segmented `Picker` on macOS keeps its intrinsic width whatever frame it is given; `NSSegmentedControl` with
//        `.fillEqually` fills the width it is offered. Titles or SF symbols per segment, a tooltip and an accessibility label each.
//        On iPad it is `UISegmentedControl`, which shares any width equally too, dims a segment that is off and shows none selected.
//

import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The app framework's segmented control, `NSSegmentedControl` or `UISegmentedControl`: `selection` is the segment's index, -1 for none.
public struct SegmentedControl: Equatable {
    /// One segment. A segment with a `disabledReason` is drawn dimmed, cannot be picked, and has its reason as its tooltip (after its
    /// `help`, when it has one); the control's accessibility help names the segments that are off and why.
    public nonisolated enum Segment: Equatable, Sendable {
        case title(String, help: String? = nil, disabledReason: String? = nil)
        /// An SF symbol; `label` is what VoiceOver says.
        case symbol(name: String, label: String, help: String? = nil, disabledReason: String? = nil)

        /// Why the segment cannot be picked; nil when it can.
        public var disabledReason: String? {
            switch self {
            case .title(_, _, let reason), .symbol(_, _, _, let reason): reason
            }
        }

        public var isEnabled: Bool { disabledReason == nil }

        /// The tooltip: the help, then the reason the segment is off ("Off: …").
        var toolTip: String? {
            let help: String? = switch self {
            case .title(_, let help, _), .symbol(_, _, let help, _): help
            }
            let parts = [help, disabledReason.map { "Off: \($0)" }].compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: "\n")
        }
    }

    private let label: String
    private let segments: [Segment]
    private let selection: Binding<Int>

    public init(label: String, segments: [Segment], selection: Binding<Int>) {
        self.label = label; self.segments = segments; self.selection = selection
    }

    public static func == (a: SegmentedControl, b: SegmentedControl) -> Bool {
        a.label == b.label && a.segments == b.segments && a.selection.wrappedValue == b.selection.wrappedValue
    }
}

#if os(macOS)
extension SegmentedControl: NSViewRepresentable {
    public func makeCoordinator() -> Coordinator { Coordinator(selection: selection) }

    public func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl()
        control.segmentStyle = .automatic
        control.trackingMode = .selectOne
        control.segmentDistribution = .fillEqually
        control.target = context.coordinator
        control.action = #selector(Coordinator.changed(_:))
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return control
    }

    public func updateNSView(_ control: NSSegmentedControl, context: Context) {
        let coordinator = context.coordinator
        coordinator.selection = selection
        let size = Self.controlSize(context.environment.controlSize)
        let state = Coordinator.Applied(label: label, segments: segments, selected: selection.wrappedValue, size: size)
        guard state != coordinator.applied else { return }
        if coordinator.applied?.segments != segments || coordinator.applied?.size != size || coordinator.applied?.label != label {
            control.controlSize = size
            control.setAccessibilityLabel(label)
            control.segmentCount = segments.count
            for (i, segment) in segments.enumerated() {
                switch segment {
                case .title(let title, _, _):
                    control.setLabel(title, forSegment: i); control.setImage(nil, forSegment: i)
                case .symbol(let name, let label, _, _):
                    // The image's description is the segment's accessibility label.
                    control.setLabel("", forSegment: i)
                    control.setImage(NSImage(systemSymbolName: name, accessibilityDescription: label), forSegment: i)
                }
                control.setToolTip(segment.toolTip, forSegment: i)
                // A disabled segment is dimmed and takes no click (AppKit reports it as not enabled).
                control.setEnabled(segment.isEnabled, forSegment: i)
            }
            // AppKit has no per-segment help for a title segment, so the control's own help names the segments that are off and why.
            control.setAccessibilityHelp(SegmentedMapping.offHelp(segments))
        }
        // -1 clears every segment: a selection not among the items shows none.
        if control.selectedSegment != state.selected {
            if state.selected < 0 { control.selectedSegment = -1 } else { control.selectedSegment = state.selected }
        }
        coordinator.applied = state
    }

    public func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSSegmentedControl, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? nsView.intrinsicContentSize.width, height: nsView.intrinsicContentSize.height)
    }

    nonisolated static func controlSize(_ size: ControlSize) -> NSControl.ControlSize {
        switch size {
        case .mini: .mini
        case .small: .small
        case .regular: .regular
        case .large: .large
        case .extraLarge: .extraLarge
        @unknown default: .regular
        }
    }

    public final class Coordinator: NSObject {
        struct Applied: Equatable { var label: String; var segments: [Segment]; var selected: Int; var size: NSControl.ControlSize }
        var selection: Binding<Int>
        var applied: Applied?

        init(selection: Binding<Int>) { self.selection = selection }

        /// A pick of a disabled segment (the keyboard can still reach one) puts the control back where it was and leaves the selection alone.
        @objc func changed(_ sender: NSSegmentedControl) {
            let current = selection.wrappedValue
            let next = SegmentedMapping.pick(sender.selectedSegment, among: applied?.segments ?? [], current: current)
            if next != current { selection.wrappedValue = next }
            // Show what the binding now holds: a disabled pick, or a setter that refused the value, leaves the control where it was.
            let shown = selection.wrappedValue
            if sender.selectedSegment != shown { sender.selectedSegment = shown }
        }
    }
}
#else
extension SegmentedControl: UIViewRepresentable {
    public func makeCoordinator() -> Coordinator { Coordinator(selection: selection) }

    public func makeUIView(context: Context) -> UISegmentedControl {
        let control = UISegmentedControl()
        control.apportionsSegmentWidthsByContent = false
        control.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return control
    }

    public func updateUIView(_ control: UISegmentedControl, context: Context) {
        let coordinator = context.coordinator
        coordinator.selection = selection
        if coordinator.segments != segments {
            coordinator.segments = segments
            control.removeAllSegments()
            for (i, segment) in segments.enumerated() {
                switch segment {
                case .title(let title, _, _):
                    control.insertSegment(withTitle: title, at: i, animated: false)
                case .symbol(let name, let label, _, _):
                    let image = UIImage(systemName: name)
                    image?.accessibilityLabel = label
                    control.insertSegment(with: image, at: i, animated: false)
                }
                control.setEnabled(segment.isEnabled, forSegmentAt: i)
            }
            // The Mac's tooltips say why a segment is off; here the control's hint does.
            control.accessibilityHint = SegmentedMapping.offHelp(segments)
        }
        control.accessibilityLabel = label
        let enabled = context.environment.isEnabled
        if control.isEnabled != enabled { control.isEnabled = enabled }
        // -1 is UISegmentedControl.noSegment: a selection not among the items shows none.
        let selected = segments.indices.contains(selection.wrappedValue) ? selection.wrappedValue : UISegmentedControl.noSegment
        if control.selectedSegmentIndex != selected { control.selectedSegmentIndex = selected }
    }

    public func sizeThatFits(_ proposal: ProposedViewSize, uiView: UISegmentedControl, context: Context) -> CGSize? {
        let own = uiView.intrinsicContentSize
        return CGSize(width: proposal.width ?? own.width, height: max(own.height, Self.minimumHeight(context.environment.controlSize)))
    }

    /// The largest size is a full touch target (44 points); the others keep the system's own height.
    nonisolated static func minimumHeight(_ size: ControlSize) -> CGFloat { size == .extraLarge ? 44 : 0 }

    public final class Coordinator: NSObject {
        var selection: Binding<Int>
        var segments: [Segment] = []

        init(selection: Binding<Int>) { self.selection = selection }

        @objc func changed(_ sender: UISegmentedControl) {
            let current = selection.wrappedValue
            let next = SegmentedMapping.pick(sender.selectedSegmentIndex, among: segments, current: current)
            if next != current { selection.wrappedValue = next }
            // Show what the binding now holds: a setter that refused the value leaves the control where it was.
            let shown = selection.wrappedValue
            if sender.selectedSegmentIndex != shown { sender.selectedSegmentIndex = shown }
        }
    }
}
#endif

/// A segmented control over any hashable value. A selection that is not among the items shows no segment selected.
public struct SegmentedPicker<T: Hashable>: View {
    private let label: String
    private let items: [(T, SegmentedControl.Segment)]
    private let selection: Binding<T>
    @Environment(\.roomyControls) private var isRoomy
    @Environment(\.isEnabled) private var isEnabled

    public init(label: String, items: [(T, SegmentedControl.Segment)], selection: Binding<T>) {
        self.label = label; self.items = items; self.selection = selection
    }

    /// Roomy (EMSuiteUI#295): the control at its largest size in a 44-pt row, and a tap above or below it picks the segment it is in line
    /// with, so the target is 44 pt high though AppKit draws the control lower.
    public var body: some View {
        if isRoomy {
            control
                .controlSize(.extraLarge)
                .frame(maxWidth: .infinity, minHeight: RoomyMetrics.target)
                .background {
                    GeometryReader { area in
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { location in tap(at: location.x, width: area.size.width) }
                            .allowsHitTesting(isEnabled)
                    }
                    .accessibilityHidden(true)
                }
        } else {
            control.frame(maxWidth: .infinity)
        }
    }

    private var control: SegmentedControl { SegmentedControl(label: label, segments: items.map(\.1), selection: index) }

    /// The selection as a segment's index.
    private var index: Binding<Int> {
        Binding(get: { SegmentedMapping.index(of: selection.wrappedValue, in: items.map(\.0)) },
                set: { if let value = SegmentedMapping.value(at: $0, in: items.map(\.0)) { selection.wrappedValue = value } })
    }

    private func tap(at x: CGFloat, width: CGFloat) {
        guard let segment = SegmentedMapping.segment(at: x, width: width, count: items.count) else { return }
        let picked = SegmentedMapping.pick(segment, among: items.map(\.1), current: index.wrappedValue)
        if picked != index.wrappedValue { index.wrappedValue = picked }
    }
}

/// The two directions between a value and its segment, pure.
nonisolated enum SegmentedMapping {
    /// The segment of `value`, -1 when it is not among `values`.
    static func index<T: Hashable>(of value: T, in values: [T]) -> Int { values.firstIndex(of: value) ?? -1 }
    /// The segment under `x` in a control `width` wide of `count` equal segments; nil outside it.
    static func segment(at x: CGFloat, width: CGFloat, count: Int) -> Int? {
        guard count > 0, width > 0, x >= 0, x < width else { return nil }
        return min(Int(x / width * CGFloat(count)), count - 1)
    }
    /// The value of segment `index`; nil for none or out of range.
    static func value<T>(at index: Int, in values: [T]) -> T? { values.indices.contains(index) ? values[index] : nil }
    /// The control's spoken help: each segment that is off, with its reason ("MLLS off: the fit arrives later."); nil when all are on.
    static func offHelp(_ segments: [SegmentedControl.Segment]) -> String? {
        let lines = segments.compactMap { segment -> String? in
            guard let reason = segment.disabledReason else { return nil }
            let name = switch segment {
            case .title(let title, _, _): title
            case .symbol(_, let label, _, _): label
            }
            return "\(name) off: \(reason)"
        }
        return lines.isEmpty ? nil : lines.joined(separator: ". ")
    }
    /// The selection after the person picks segment `index`: that segment, or `current` when the segment is disabled.
    static func pick(_ index: Int, among segments: [SegmentedControl.Segment], current: Int) -> Int {
        guard segments.indices.contains(index) else { return index }
        return segments[index].isEnabled ? index : current
    }
}
