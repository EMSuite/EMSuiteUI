//
//  PadControls.swift
//  Role: the controls that float on the picture: the tool strip, the zoom buttons, and the button that changes the places of two pictures.
//

import ShellControls
import SwiftUI

/// The step's tools: a column on the left edge, or a row above the bottom line in a narrow window. One is always in hand.
struct PadToolStrip<ToolID: Hashable>: View {
    let tools: [PictureTool<ToolID>]
    @Binding var tool: ToolID
    let answersShortcuts: Bool
    let axis: PadToolAxis
    let size: CGSize
    let identifierPrefix: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PadLook.stripRadius, style: .continuous)
        let stack = axis == .column ? AnyLayout(VStackLayout(spacing: PadMetrics.toolSpacing)) : AnyLayout(HStackLayout(spacing: PadMetrics.toolSpacing))
        ScrollViewReader { proxy in
            ScrollView(axis == .column ? .vertical : .horizontal) {
                stack {
                    ForEach(tools) { item in
                        PadToolButton(tool: item, isInHand: item.id == tool, shortcut: answersShortcuts ? item.shortcut : nil, axis: axis, identifier: identifierPrefix) { tool = item.id }
                    }
                }
                .padding(PadMetrics.stripPadding)
                // A row shares the strip's width among its tools, and scrolls when they need more.
                .frame(minWidth: axis == .row ? size.width : nil)
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize, axes: axis == .column ? .vertical : .horizontal)
            // A tool picked by its key comes into view.
            .onChange(of: tool, initial: true) { proxy.scrollTo(tool) }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .padSurface(shape)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tools")
    }
}

private struct PadToolButton<ToolID: Hashable>: View {
    let tool: PictureTool<ToolID>
    let isInHand: Bool
    let shortcut: KeyboardShortcut?
    let axis: PadToolAxis
    let identifier: String
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PadLook.toolRadius, style: .continuous)
        PadReasonButton(disabledReason: tool.disabledReason, hint: tool.instruction, action: action) {
            VStack(spacing: 4) {
                Image(systemName: tool.systemImage)
                    .font(typeSize.isAccessibilitySize ? .title : .title3)
                    .frame(height: 22)
                // The strip keeps its width at every text size: at the largest the icon stands alone, and a long press shows it with its word.
                if !typeSize.isAccessibilitySize {
                    Text(tool.title)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .padding(.horizontal, 4)
            .frame(minWidth: PadMetrics.toolSize.width, maxWidth: axis == .row ? .infinity : PadMetrics.toolSize.width)
            .frame(height: axis == .row ? PadMetrics.toolRowHeight : PadMetrics.toolSize.height)
            .foregroundStyle(isInHand ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .background(isInHand ? PadLook.accentFill : .clear, in: shape)
            .contentShape(shape)
        }
        .keyboardShortcut(shortcut)
        .padPointer()
        .id(tool.id)
        .accessibilityLabel(tool.name)
        .accessibilityAddTraits(isInHand ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { Label(tool.title, systemImage: tool.systemImage) }
        .accessibilityIdentifier(tool.accessibilityIdentifier ?? identifier + String(describing: tool.id))
    }
}

/// The tools' keys where a low window's open tray has taken the strip's place.
struct PadToolKeys<ToolID: Hashable>: View {
    let tools: [PictureTool<ToolID>]
    @Binding var tool: ToolID

    var body: some View {
        ZStack {
            ForEach(tools) { item in
                Button(item.name) { tool = item.id }
                    .keyboardShortcut(item.shortcut)
                    .disabled(item.disabledReason != nil)
            }
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A button that is off for a reason looks it, and a press says why: a finger has no hover to read it from.
struct PadReasonButton<Label: View>: View {
    let disabledReason: String?
    var hint = ""
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var isReasonShown = false

    var body: some View {
        let isOff = disabledReason != nil
        Button { if isOff { isReasonShown = true } else { action() } } label: { label.opacity(isOff ? 0.4 : 1) }
            .buttonStyle(PadPressStyle())
            .popover(isPresented: $isReasonShown) {
                Text(verbatim: disabledReason ?? "")
                    .font(.callout)
                    // As large as the verb: a popover that is higher than a low window would be cut.
                    .dynamicTypeSize(...PadLook.largestVerb)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(idealWidth: 280, maxWidth: 280, alignment: .leading)
                    .padding()
                    .presentationCompactAdaptation(.popover)
            }
            .onChange(of: isOff) { if !isOff { isReasonShown = false } }
            .accessibilityValue(isOff ? "Not available" : "")
            .accessibilityHint(disabledReason ?? hint)
    }
}

/// The label as it is, lighter while a finger is on it.
private struct PadPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(configuration.isPressed ? 0.6 : 1) }
}

/// Minus, Fit and plus for the active picture, about the middle of what is shown. Fit says how far the picture is zoomed.
struct PadZoomControl: View {
    let zoom: PaneZoomModel
    /// The fitted picture's size, which the zoom is held to.
    let box: CGSize
    /// The picture's name when there are two, for VoiceOver.
    let pictureName: String?
    /// The other pictures that zoom. VoiceOver has no touch that makes one of them the active one, so the buttons offer it.
    var others: [PadPicture] = []
    var activate: (PadPicture.ID) -> Void = { _ in }
    let identifiers: PadIdentifiers
    /// Told of every press, before it zooms.
    let pressed: () -> Void

    var body: some View {
        let state = zoom.state
        HStack(spacing: 0) {
            button("Zoom Out", systemImage: "minus", identifier: identifiers.zoomOut, isOff: state.zoom <= ZoomPan.minimumZoom) {
                pressed()
                zoom.update { $0.step(by: 1 / ZoomPan.accessibilityStepFactor, in: box) }
            }
            Button {
                pressed()
                zoom.fit()
            } label: {
                Text(verbatim: ZoomPan.badgeNumber(zoom: state.drawZoom).map { "\($0)×" } ?? "Fit")
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .frame(minWidth: 58, minHeight: PadMetrics.target)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padPointer()
            .accessibilityLabel(spoken("Zoom to Fit"))
            .accessibilityShowsLargeContentViewer { Text(verbatim: ZoomPan.badgeNumber(zoom: state.drawZoom).map { "\($0)×" } ?? "Fit") }
            .accessibilityValue(ZoomPan.badgeSpoken(zoom: state.drawZoom) ?? "Fitted")
            .accessibilityActions { offers }
            .accessibilityIdentifier(identifiers.zoomFit)
            button("Zoom In", systemImage: "plus", identifier: identifiers.zoomIn, isOff: state.zoom >= ZoomPan.maximumZoom) {
                pressed()
                zoom.update { $0.step(by: ZoomPan.accessibilityStepFactor, in: box) }
            }
        }
        // The control stays small on the picture; a long press shows it large.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padSurface(Capsule())
    }

    private func button(_ title: String, systemImage: String, identifier: String, isOff: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.medium))
                .frame(width: PadMetrics.target, height: PadMetrics.target)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .disabled(isOff)
        .padPointer()
        .accessibilityLabel(spoken(title))
        .accessibilityActions { offers }
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: systemImage) }
        .accessibilityIdentifier(identifier)
    }

    private var offers: some View {
        ForEach(others) { other in Button("Zoom \(other.name) Instead") { activate(other.id) } }
    }

    private func spoken(_ title: String) -> String { pictureName.map { "\(title), \($0)" } ?? title }
}

/// Changes the places of a step's two pictures: the second gets the larger one.
struct PadSwapButton: View {
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.left.arrow.right")
                .font(.body.weight(.medium))
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .frame(width: PadMetrics.target, height: PadMetrics.target)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .padSurface(Circle())
        .padPointer()
        .accessibilityLabel("Swap Pictures")
        .accessibilityShowsLargeContentViewer { Label("Swap Pictures", systemImage: "arrow.left.arrow.right") }
        .accessibilityIdentifier(identifier)
    }
}
