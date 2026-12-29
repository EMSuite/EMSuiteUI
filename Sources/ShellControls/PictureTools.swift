import SwiftUI

// MARK: - A tool

/// One tool of a picture: what the strip draws and says about it (EMSuiteUI#304). The app names its tools, their pictures and their
/// keys; the strip knows nothing about rooms.
public nonisolated struct PictureTool<ID: Hashable>: Identifiable {
    public let id: ID
    /// The word under the icon, short ("Spot").
    public let title: String
    /// The SF Symbol above it.
    public let systemImage: String
    /// The tool's name in the line above the picture and in VoiceOver ("Spot tool").
    public let name: String
    /// What to do with the tool in hand, in one line ("Click a spot to measure it.").
    public let instruction: String
    /// The key that picks the tool. The strip shows it in the tooltip, and answers it unless the app's menu already does
    /// (`pictureTools(_:selection:answersShortcuts:)`).
    public let shortcut: KeyboardShortcut?
    /// Why the tool cannot be picked now; nil when it can.
    public let disabledReason: String?
    public let accessibilityIdentifier: String?

    /// - Parameters:
    ///   - name: The tool's full name; "\(title) tool" when nil.
    public init(id: ID, title: String, systemImage: String, name: String? = nil, instruction: String,
                shortcut: KeyboardShortcut? = nil, disabledReason: String? = nil, accessibilityIdentifier: String? = nil) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.name = name ?? "\(title) tool"
        self.instruction = instruction
        self.shortcut = shortcut
        self.disabledReason = disabledReason
        self.accessibilityIdentifier = accessibilityIdentifier
    }

    /// The tooltip: the name with its key, the instruction, and why the tool is off.
    var help: String {
        let head = shortcut.map { "\(name) (\(PictureToolShortcut.text($0)))" } ?? name
        return [head + ".", instruction, disabledReason.map { "Off: \($0)" }].compactMap { $0 }.joined(separator: " ")
    }
}

/// A shortcut as the menus write it: the modifiers in the system's order, then the key ("⌃⌘2").
nonisolated enum PictureToolShortcut {
    static func text(_ shortcut: KeyboardShortcut) -> String {
        let modifiers: [(EventModifiers, String)] = [(.control, "\u{2303}"), (.option, "\u{2325}"), (.shift, "\u{21E7}"), (.command, "\u{2318}")]
        return modifiers.filter { shortcut.modifiers.contains($0.0) }.map { $0.1 }.joined() + key(shortcut.key.character)
    }

    private static func key(_ character: Character) -> String {
        switch character {
        case KeyEquivalent.space.character: "Space"
        case KeyEquivalent.return.character: "\u{21A9}"
        case KeyEquivalent.escape.character: "Esc"
        case KeyEquivalent.tab.character: "\u{21E5}"
        case KeyEquivalent.leftArrow.character: "\u{2190}"
        case KeyEquivalent.rightArrow.character: "\u{2192}"
        case KeyEquivalent.upArrow.character: "\u{2191}"
        case KeyEquivalent.downArrow.character: "\u{2193}"
        default: String(character).uppercased()
        }
    }
}

// MARK: - The strip

/// The sizes of the picture's own controls.
public nonisolated enum PictureControlMetrics {
    /// The least width and height of a target, for a finger.
    public static let target: CGFloat = 44
    /// The gap between the strip and the picture, and between the zoom control and the pane's corner.
    public static let gap: CGFloat = 8
    /// What the zoom buttons of `pictureZoomControl` take of the pane's lower trailing corner, the gap round them included: for a room that
    /// lays its picture out beside or above them.
    public static let zoomCorner = CGSize(width: gap + 3 * target, height: target)
    static let cornerRadius: CGFloat = 12
    static let padding: CGFloat = 4
    /// The largest type of the strip and the zoom buttons: beyond it they would take the picture's room. A long press shows the tool large
    /// at the accessibility text sizes (`accessibilityShowsLargeContentViewer`).
    static let largestType: DynamicTypeSize = .xxxLarge
}

/// The picture's tools in a column: an icon over its word each, at least 44 pt, one in hand. A pane hosts it with
/// `pictureTools(_:selection:)`, which puts it beside the picture, so it never covers data, the scale bar or the colour key.
///
/// A pane too low for all of them scrolls the column; no tool is hidden behind a menu.
public struct PictureToolStrip<ID: Hashable>: View {
    private let tools: [PictureTool<ID>]
    @Binding private var selection: ID
    private let answersShortcuts: Bool

    /// - Parameters:
    ///   - answersShortcuts: Whether the strip answers the tools' keys. False where a menu of the app has the same keys, or where
    ///     two panes on screen show the same tools: a key has one owner.
    public init(tools: [PictureTool<ID>], selection: Binding<ID>, answersShortcuts: Bool = true) {
        self.tools = tools
        self._selection = selection
        self.answersShortcuts = answersShortcuts
    }

    public var body: some View {
        ViewThatFits(in: .vertical) {
            column
            // No indicator: one that is always shown (a mouse, or the System Settings choice) would widen the strip. The tool cut at
            // the edge says there is more.
            ScrollViewReader { proxy in
                ScrollView(.vertical) { column }
                    .scrollIndicators(.never)
                    // A tool picked by its key or from a menu comes into view.
                    .onChange(of: selection, initial: true) { proxy.scrollTo(selection) }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .dynamicTypeSize(...PictureControlMetrics.largestType)
        .modifier(PictureControlGround())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Picture tools")
    }

    private var column: some View {
        VStack(spacing: 2) {
            ForEach(tools) { tool in
                Button { selection = tool.id } label: {
                    PictureToolLabel(title: tool.title, systemImage: tool.systemImage)
                }
                .buttonStyle(PictureControlButtonStyle(isSelected: tool.id == selection, minWidth: 56, minHeight: 52))
                .keyboardShortcut(answersShortcuts ? tool.shortcut : nil)
                .disabled(tool.disabledReason != nil)
                .accessibilityShowsLargeContentViewer { Label(tool.title, systemImage: tool.systemImage) }
                .help(tool.help)
                .accessibilityLabel(tool.name)
                .accessibilityHint(tool.disabledReason ?? tool.instruction)
                .accessibilityAddTraits(tool.id == selection ? .isSelected : [])
                .accessibilityIdentifier(tool.accessibilityIdentifier ?? "")
            }
        }
        .padding(PictureControlMetrics.padding)
    }
}

/// The icon over its word. A view of its own, so that the icon's height follows the strip's capped type and not the window's.
private struct PictureToolLabel: View {
    let title: String
    let systemImage: String
    @ScaledMetric(relativeTo: .title3) private var iconHeight: CGFloat = 20

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: systemImage)
                .font(.title3)
                .frame(height: iconHeight)
            Text(title)
                .font(.caption)
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
    }
}

/// The ground of the strip and of the zoom buttons under it: material, for they stand beside the picture.
private struct PictureControlGround: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: PictureControlMetrics.cornerRadius)
        content
            .background(.regularMaterial, in: shape)
            .overlay { shape.strokeBorder(.separator) }
    }
}

/// A button of the picture's controls: the whole target takes the click, the one in hand is filled with the accent colour.
private struct PictureControlButtonStyle: ButtonStyle {
    var isSelected = false
    let minWidth: CGFloat
    let minHeight: CGFloat
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: PictureControlMetrics.cornerRadius - PictureControlMetrics.padding)
        configuration.label
            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .frame(minWidth: minWidth, maxWidth: .infinity, minHeight: minHeight)
            .background(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.clear), in: shape)
            .overlay { shape.fill(Color.primary.opacity(configuration.isPressed ? 0.12 : 0)) }
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.4)
    }
}

// MARK: - The line above the picture

/// The tool in hand and what to do with it, on one line for the pane's header ("**Spot tool** Click a spot to measure it."). It
/// shortens from its end, so it never pushes the pane wider. A `CentrePanel` takes one as `toolLine` and shows the whole line, the tool's
/// name alone (`nameOnly`) or nothing.
public struct PictureToolLine: View {
    private let name: String
    private let instruction: String
    private let lines: Int?
    private var showsInstruction = true

    public init(name: String, instruction: String) {
        self.init(name: name, instruction: instruction, lines: 1)
    }

    private init(name: String, instruction: String, lines: Int?) {
        self.name = name
        self.instruction = instruction
        self.lines = lines
    }

    /// The tool's name without the instruction, which stays its help: for a header with no room for both.
    public var nameOnly: PictureToolLine {
        var line = self
        line.showsInstruction = false
        return line
    }

    /// The line of `tool`; while the tool is off, why.
    public init<ID>(_ tool: PictureTool<ID>) {
        self.init(tool, lines: 1)
    }

    /// The same on up to `lines` lines, nil for as many as it needs, for a place that gives it the height.
    package init<ID>(_ tool: PictureTool<ID>, lines: Int?) {
        self.init(name: tool.name, instruction: tool.disabledReason ?? tool.instruction, lines: lines)
    }

    public var body: some View {
        let bold = Text(name).fontWeight(.semibold)
        let rest = Text(instruction).foregroundStyle(.secondary)
        (showsInstruction ? Text("\(bold)  \(rest)") : bold)
            .font(.callout)
            .lineLimit(lines)
            .truncationMode(.tail)
            .help(instruction)
    }
}

// MARK: - Zoom buttons

/// The plate of the zoom buttons in a picture's corner: slim, so it hides little of the data, while each button's target is 44 pt.
nonisolated enum PictureZoomPlate {
    /// Its height; larger text makes it higher.
    static let height: CGFloat = 28
    /// How far the targets reach past the plate: a little up into the picture, and down and to the trailing side over the gap to the pane's
    /// corner. Not to the leading side: a mark or a spot beside the plate takes its own clicks.
    static let reach = EdgeInsets(top: PictureControlMetrics.target - height - PictureControlMetrics.gap, leading: 0,
                                  bottom: PictureControlMetrics.gap, trailing: PictureControlMetrics.gap)

    /// The plate in the frame that the targets take together.
    static func plate(in targets: CGRect) -> CGRect {
        CGRect(x: targets.minX + reach.leading, y: targets.minY + reach.top,
               width: targets.width - reach.leading - reach.trailing, height: targets.height - reach.top - reach.bottom)
    }
}

/// A zoom button on the plate: white, a light ground while it is pressed, and the clear part of its target round it.
private struct PictureZoomButtonStyle: ButtonStyle {
    let reach: EdgeInsets
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white.opacity(isEnabled ? 1 : 0.4))
            .frame(minWidth: PictureControlMetrics.target - reach.leading - reach.trailing, minHeight: PictureZoomPlate.height)
            .background {
                RoundedRectangle(cornerRadius: PictureLook.labelRadius)
                    .fill(.white.opacity(configuration.isPressed ? 0.25 : 0))
                    .padding(2)
            }
            .padding(reach)
            .contentShape(Rectangle())
    }
}

/// Zoom out, Fit and Zoom in as buttons on the picture, so no gesture is the only way. They drive the pane's own zoom with the
/// View menu's steps (a factor of 2), about the pane's centre: the pointer is on the button, not on the picture.
///
/// The row lies on the picture, so it is a slim dark plate as the scale bar's; the column stands under a tool strip and looks like it.
public struct PictureZoomControl: View {
    private let model: PaneZoomModel
    private let axis: Axis
    private let minimumZoom: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - axis: A row, or a column with Zoom In on top that takes the width it is offered (under a tool strip).
    ///   - minimumZoom: Zoom Out is off from here down; 1 for a picture that never goes below the fit (the maps).
    public init(_ model: PaneZoomModel, axis: Axis = .horizontal, minimumZoom: CGFloat = ZoomPan.minimumZoom) {
        self.model = model
        self.axis = axis
        self.minimumZoom = minimumZoom
    }

    public var body: some View {
        Group {
            switch axis {
            case .horizontal: row
            case .vertical: column
            }
        }
        .dynamicTypeSize(...PictureControlMetrics.largestType)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Zoom")
    }

    private var row: some View {
        let reach = PictureZoomPlate.reach
        let inner = EdgeInsets(top: reach.top, leading: 0, bottom: reach.bottom, trailing: 0)
        return HStack(spacing: 0) {
            zoomOut.buttonStyle(PictureZoomButtonStyle(reach: inner))
            fit.buttonStyle(PictureZoomButtonStyle(reach: inner))
            zoomIn.buttonStyle(PictureZoomButtonStyle(reach: reach))
        }
        .font(PictureLook.scaleFont)
        .background {
            let plate = RoundedRectangle(cornerRadius: PictureLook.plateRadius)
            plate.fill(.black.opacity(PictureLook.plateOpacity))
                // A hairline says "a control" where the data are as black as the plate.
                .overlay { plate.strokeBorder(.white.opacity(0.25), lineWidth: PictureLook.hairline) }
                .padding(reach)
        }
        .fixedSize()
    }

    private var column: some View {
        VStack(spacing: 0) { zoomIn; fit; zoomOut }
            .buttonStyle(PictureControlButtonStyle(minWidth: PictureControlMetrics.target, minHeight: PictureControlMetrics.target))
            .padding(2)
            .fixedSize(horizontal: false, vertical: true)
            .modifier(PictureControlGround())
    }

    private var zoomOut: some View {
        Button { model.stepAboutCentre(1 / ZoomPan.accessibilityStepFactor) } label: { Image(systemName: "minus") }
            .disabled(!model.canZoomOut(to: minimumZoom))
            .accessibilityShowsLargeContentViewer { Label("Zoom Out", systemImage: "minus") }
            .help("Zoom Out")
            .accessibilityLabel("Zoom Out")
            .accessibilityIdentifier("picture.zoomOut")
    }

    private var fit: some View {
        Button("Fit") { resetZoom(model: model, reduceMotion: reduceMotion) }
            .disabled(model.isFitted)
            .accessibilityShowsLargeContentViewer { Text("Fit") }
            .help("Zoom to Fit")
            .accessibilityLabel("Zoom to Fit")
            .accessibilityIdentifier("picture.zoomToFit")
    }

    private var zoomIn: some View {
        Button { model.stepAboutCentre(ZoomPan.accessibilityStepFactor) } label: { Image(systemName: "plus") }
            .disabled(!model.canZoomIn)
            .accessibilityShowsLargeContentViewer { Label("Zoom In", systemImage: "plus") }
            .help("Zoom In")
            .accessibilityLabel("Zoom In")
            .accessibilityIdentifier("picture.zoomIn")
    }
}

extension EnvironmentValues {
    /// The plate of the pane's zoom buttons, in `PictureZoomSpace`; nil in a pane without them. `PaneFooter` keeps clear of it. The plate as it
    /// is seen, not the targets: what must not take a press meant for a button (a `PictureCanvas`, in its `covered`) needs `PictureZoomPlate.reach`
    /// round it as well.
    @Entry var pictureZoomControlFrame: CGRect?
}

/// The coordinate space of the pane that holds the zoom buttons.
nonisolated enum PictureZoomSpace {
    static let name = "ShellControls.pictureZoom"
}

private struct PictureZoomControlModifier: ViewModifier {
    let model: PaneZoomModel
    @State private var controlFrame: CGRect?

    func body(content: Content) -> some View {
        content
            .environment(\.pictureZoomControlFrame, controlFrame)
            .overlay(alignment: .bottomTrailing) {
                // No padding: the targets reach over the gap to the corner.
                PictureZoomControl(model)
                    .onGeometryChange(for: CGRect.self) { PictureZoomPlate.plate(in: $0.frame(in: .named(PictureZoomSpace.name))) } action: { controlFrame = $0 }
            }
            .coordinateSpace(.named(PictureZoomSpace.name))
    }
}

// MARK: - Hosting them

extension View {
    /// Puts the tools' strip on this picture's leading edge, in a column of its own beside it. With no tools the picture is as it
    /// was, and keeps its state when tools come and go. Apply it to the picture under the pane's header, after `pictureZoomControl`.
    ///
    /// - Parameters:
    ///   - answersShortcuts: See `PictureToolStrip`: false where a menu has the same keys.
    public func pictureTools<ID: Hashable>(_ tools: [PictureTool<ID>], selection: Binding<ID>, answersShortcuts: Bool = true) -> some View {
        pictureTools(tools, selection: selection, answersShortcuts: answersShortcuts) { EmptyView() }
    }

    /// The same with `footer` under the strip, in its column and as wide. In a pane too low for both the footer stands beside the strip,
    /// so the tools keep the whole height to scroll in.
    package func pictureTools<ID: Hashable, Footer: View>(_ tools: [PictureTool<ID>], selection: Binding<ID>, answersShortcuts: Bool,
                                                          @ViewBuilder footer: () -> Footer) -> some View {
        HStack(spacing: 0) {
            if !tools.isEmpty {
                let strip = PictureToolStrip(tools: tools, selection: selection, answersShortcuts: answersShortcuts), foot = footer()
                ViewThatFits(in: .vertical) {
                    VStack(spacing: PictureControlMetrics.gap) { strip; foot }
                        .fixedSize(horizontal: true, vertical: false)
                    HStack(spacing: PictureControlMetrics.gap) { strip; foot }
                        .fixedSize(horizontal: true, vertical: false)
                }
                .padding(.trailing, PictureControlMetrics.gap)
            }
            self.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Puts the zoom buttons in this picture's trailing bottom corner. A `PaneFooter` inside moves its scale bar or its colour key
    /// above the buttons where they would meet. `model` is the one the picture's `zoomPan` uses. Apply it to the picture alone, not to a
    /// strip drawn under it (a databar), which the buttons would cover.
    public func pictureZoomControl(_ model: PaneZoomModel) -> some View {
        modifier(PictureZoomControlModifier(model: model))
    }
}
