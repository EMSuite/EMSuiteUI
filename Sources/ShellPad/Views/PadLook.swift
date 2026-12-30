//
//  PadLook.swift
//  Role: the frame's colours and surfaces, once: the ground behind the pictures, glass for the controls that float, a denser ground for the
//        open tray and the settings.
//

import ShellControls
import SwiftUI

/// The frame's colours, by appearance.
nonisolated enum PadLook {
    static let trayRadius: CGFloat = 28
    static let settingsRadius: CGFloat = 30
    static let stripRadius: CGFloat = 26
    static let toolRadius: CGFloat = 21
    static let pictureRadius: CGFloat = 12

    /// The headline stops growing at 40 pt, the verb at 33 pt: words as large as those are not read better, and leave no picture.
    static let largestTitle = DynamicTypeSize.accessibility3
    static let largestVerb = DynamicTypeSize.accessibility2

    /// Under the open tray and the settings, where people read.
    static func panel(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.114, green: 0.114, blue: 0.125) : Color(red: 0.976, green: 0.976, blue: 0.984)
    }

    /// Under white words (the verb, the tool in hand). A step deeper than the system's blue, on which small white words miss the 4.5 to 1
    /// contrast; the same in light and dark.
    static let accentFill = Color(red: 0, green: 0.431, blue: 0.922)
    /// The active picture's outline and the lit Settings button.
    static let accentLine = Color.blue
}

extension ShapeStyle where Self == Color {
    /// The second colour of words in the frame. The system's secondary words come out at about 3.5 to 1 on dark glass and on the panels; this
    /// is above 4.5 to 1 in light and dark. For the app's results, notes and library too.
    public static var padSecondary: Color { .primary.opacity(0.68) }
}

/// Hears that the settings have been scrolled: the number pad looks again where its field stands.
final class PadScrolling {
    var ended: (() -> Void)?
}

private struct PadScrollingKey: EnvironmentKey {
    static let defaultValue: PadScrolling? = nil
}

extension EnvironmentValues {
    var padScrolling: PadScrolling? {
        get { self[PadScrollingKey.self] }
        set { self[PadScrollingKey.self] = newValue }
    }

    /// The look of Reduce Transparency, for a picture drawn without a screen: glass and what stands on it come out in wrong colours there.
    @Entry var padIsOpaque = false
}

extension Animation {
    /// The frame's one motion: the tray, the settings.
    static let pad = Animation.snappy(duration: 0.3)
}

/// Glass in `shape`, denser where people read, and an opaque ground with Reduce Transparency.
struct PadSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    var isDense = false
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency
    @Environment(\.padIsOpaque) private var isDrawnOpaque
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        // Two branches: the setting hardly ever changes, and content on glass is drawn differently even where the glass is off.
        Group {
            if reducesTransparency || isDrawnOpaque {
                content.background(PadLook.panel(scheme), in: shape)
            } else {
                content
                    .background(PadLook.panel(scheme).opacity(isDense ? 0.86 : 0), in: shape)
                    .glassEffect(.regular, in: shape)
            }
        }
        .overlay { shape.strokeBorder(.primary.opacity(contrast == .increased ? 0.5 : 0), lineWidth: 1).allowsHitTesting(false) }
    }
}

extension View {
    func padSurface(_ shape: some InsettableShape, isDense: Bool = false) -> some View {
        modifier(PadSurface(shape: shape, isDense: isDense))
    }

    /// The pointer's highlight on an iPad with a trackpad. Decoration only: nothing is only on hover.
    func padPointer() -> some View {
        #if os(iOS)
        hoverEffect(.highlight)
        #else
        self
        #endif
    }
}

/// The picture under the top row fades into the ground, so the name and the steps read on any data.
struct PadGround: View {
    let topFade: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ground = PictureStage.color(in: scheme)
        LinearGradient(stops: [.init(color: ground, location: 0), .init(color: ground.opacity(0.62), location: 0.3), .init(color: ground.opacity(0), location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .frame(height: topFade)
            .frame(maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
