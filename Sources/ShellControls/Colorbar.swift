import ShellMetal
import SwiftUI

// MARK: - Colorbar

/// Numeric scalar legend for the exact colormap and contrast window displayed
/// by a pane. Pre-colored scientific images use their own directional keys.
public struct Colorbar: View {
    let colormap: ColormapKind
    let low: Double
    let high: Double
    let unitLabel: String
    var gamma: Float = 1
    var marksZero = false
    /// True when the displayed image contains masked (no-data) pixels, which
    /// render as neutral gray; adds a swatch so the gray is self-explanatory.
    var showsMasked = false

    public init(colormap: ColormapKind, low: Double, high: Double, unitLabel: String,
                gamma: Float = 1, marksZero: Bool = false, showsMasked: Bool = false) {
        self.colormap = colormap
        self.low = low
        self.high = high
        self.unitLabel = unitLabel
        self.gamma = gamma
        self.marksZero = marksZero
        self.showsMasked = showsMasked
    }

    public var body: some View {
        let words = ColorbarWords(low: low, high: high, unit: unitLabel)
        let zero = marksZero && low < 0 && high > 0 ? CGFloat(-low / (high - low)) : nil
        VStack(alignment: .leading, spacing: 4) {
            ColorbarLayout(zero: zero, unitStandsAlone: words.sharesPower) {
                strip(zero: zero)
                Text(words.low).lineLimit(1)
                Text(words.high).lineLimit(1)
                Text(words.unit).lineLimit(1).foregroundStyle(.white.opacity(PictureLook.secondaryOpacity))
                // The layout gives it no size where there is no room for it; the frame then takes none and cuts the word away.
                Text(zero == nil ? "" : "0").lineLimit(1).frame(minWidth: 0, minHeight: 0).clipped()
            }
            if showsMasked {
                HStack(spacing: 6) {
                    // The exact neutral gray the renderer writes for a masked (no-fit) pixel on this map — a scientific key, not a tint.
                    PictureSwatch(noData)
                    Text("masked, no fit").lineLimit(1).fixedSize()
                        .foregroundStyle(.white.opacity(PictureLook.secondaryOpacity))
                }
            }
        }
        .picturePlate()
        // This view is the LABEL of `ColormapChip`'s button (R23):
        // `.allowsHitTesting(false)` here would make the button's whole area
        // transparent to real clicks, though AXPress would still open the
        // popover. Plain (non-button) uses opt out at their call site instead.
        .accessibilityElement(children: .ignore)
        // The numbers on screen, each end with its own power of ten: said once under the bar, it is for the eye.
        .accessibilityLabel("Color scale from \(words.spokenRange)" + (unitLabel.isEmpty ? "" : " \(unitLabel)")
                            + (showsMasked ? ", gray marks masked pixels with no fit" : ""))
    }

    private var noData: Color {
        let rgb = colormap.noDataRGB
        return Color(red: Double(rgb.x), green: Double(rgb.y), blue: Double(rgb.z))
    }

    /// The colours, with a tick under zero where the scale diverges: a line inside the strip was white on RdBu's white.
    private func strip(zero: CGFloat?) -> some View {
        // Read here, on the main actor, so the Canvas closure captures plain values; built once per colormap (`Colormaps.lut256`), not per body.
        // The image's own LUT (`MetalImageView` uploads 256 entries), sampled as its shader samples it.
        let lut = Colormaps.lutRGBA(colormap, count: 256)
        let barGamma = gamma
        return Canvas { context, size in
            let bar = CGRect(x: 0, y: 0, width: size.width, height: ColorbarLayout.stripHeight)
            let shape = Path(roundedRect: bar, cornerRadius: 2)
            context.drawLayer { layer in
                layer.clip(to: shape)
                // One column per point, at least the old 128, so no step is wider than a point.
                let columns = max(128, Int(size.width.rounded(.up)))
                let columnWidth = size.width / CGFloat(columns)
                for index in 0..<columns {
                    let fraction = Float(index) / Float(columns - 1)
                    let mapped = pow(fraction, 1 / max(barGamma, 0.05))
                    let rgb = Self.stripRGB(lut, at: mapped)
                    layer.fill(Path(CGRect(x: CGFloat(index) * columnWidth, y: 0, width: columnWidth + 0.5, height: bar.height)),
                               with: .color(Color(red: rgb.x, green: rgb.y, blue: rgb.z)))
                }
            }
            // A black end would run into the plate without it.
            context.stroke(Path(roundedRect: bar.insetBy(dx: 0.25, dy: 0.25), cornerRadius: 2), with: .color(.white.opacity(0.45)), lineWidth: 0.5)
            if let zero {
                let x = min(max(zero * size.width, 0.5), size.width - 0.5)
                context.fill(Path(CGRect(x: x - 0.5, y: bar.maxY, width: 1, height: ColorbarLayout.tickHeight)), with: .color(.white))
            }
        }
    }

    /// The strip colour at `v` (0...1, after gamma), as the Metal view samples its LUT texture: a linear filter
    /// between texel centres at (i + 0.5) / count, clamped to the edge entries (`Colormaps.metal`, `lutSampler`).
    /// The strip is then the same colour function as the image beside it, smooth at any width (MacEMUI#44).
    nonisolated static func stripRGB(_ lut: [UInt8], at v: Float) -> SIMD3<Double> {
        let count = lut.count / 4
        let position = Double(min(max(v, 0), 1)) * Double(count) - 0.5
        let below = Int(position.rounded(.down))
        let weight = position - Double(below)
        let lower = min(max(below, 0), count - 1), upper = min(max(below + 1, 0), count - 1)
        func entry(_ index: Int) -> SIMD3<Double> {
            SIMD3(Double(lut[index * 4]), Double(lut[index * 4 + 1]), Double(lut[index * 4 + 2]))
        }
        return (entry(lower) * (1 - weight) + entry(upper) * weight) / 255
    }

    /// A value of a map in the bar's spelling, in the reader's locale: "11600", "−0,02908", "1.25 × 10⁶". The bar's own ends are
    /// `ColorbarWords`, which gives them the digits their range needs.
    public nonisolated static func format(_ value: Double, locale: Locale = .autoupdatingCurrent) -> String {
        ReadingNumber.text(value, locale: locale)
    }
}

// MARK: - Its layout

/// The strip over its words. The two ends stand under the strip's two ends and "0" under its own tick; the unit goes between the ends
/// where there is room, else on a line of its own, so the usual key is two lines high and covers little of the picture. A unit with a power
/// of ten both ends share always has its own line. The bar grows where the words need it (a wide range never wraps, MacEMUI#160).
///
/// Subviews, in this order: the strip, the low end, the high end, the unit, "0" (the last two empty where there is none).
struct ColorbarLayout: Layout {
    static let minimumWidth: CGFloat = 140
    nonisolated static let stripHeight: CGFloat = 10
    nonisolated static let tickHeight: CGFloat = 3
    static let gap: CGFloat = 8

    /// Where zero lies along the strip (0...1); nil without a zero mark.
    var zero: CGFloat?
    /// The unit never goes between the ends (`ColorbarWords.sharesPower`).
    var unitStandsAlone = false

    /// Where each word goes, from the bar's top-left corner. Pure, so a test holds it.
    struct Placement: Equatable {
        var size: CGSize
        var low: CGPoint
        var high: CGPoint
        var unit: CGPoint
        /// Nil where "0" is not written; its tick is drawn all the same.
        var zero: CGPoint?
    }

    /// The width at which "0" stands under its tick, clear of both ends; nil where the bar would have to grow by more than a tenth for it.
    /// A zero in the middle always has its word; one near an end would make the bar twice as wide and cover the picture for a single digit.
    static func widthWithZero(at zero: CGFloat?, low: CGFloat, high: CGFloat, word: CGFloat) -> CGFloat? {
        guard let zero, zero > 0, zero < 1 else { return nil }
        let needed = max((low + gap + word / 2) / zero, (high + gap + word / 2) / (1 - zero))
        let sideBySide = max(minimumWidth, low + gap + word + gap + high)
        return needed <= 1.1 * sideBySide ? max(needed, minimumWidth) : nil
    }

    static func placement(low l: CGSize, high h: CGSize, unit u: CGSize, zeroWord z: CGSize, zero: CGFloat?, unitStandsAlone: Bool = false) -> Placement {
        let withZero = widthWithZero(at: zero, low: l.width, high: h.width, word: z.width)
        var width = withZero ?? max(minimumWidth, l.width + gap + h.width)
        // A tick takes the place of the space under the strip.
        let row = stripHeight + tickHeight + (zero == nil ? 0 : 1)
        let line = max(l.height, h.height)
        let sitsBetween = !unitStandsAlone && withZero == nil && u.width > 0 && l.width + gap + u.width + gap + h.width <= width
        if !sitsBetween { width = max(width, u.width) }
        // Between the ends the unit stays in the middle of the bar, or as near to it as a long end lets it.
        let middle = min(max((width - u.width) / 2, l.width + gap), width - h.width - gap - u.width)
        let unit = sitsBetween ? CGPoint(x: middle, y: row) : CGPoint(x: (width - u.width) / 2, y: row + line)
        let height = row + line + (sitsBetween || u.width == 0 ? 0 : u.height)
        return Placement(size: CGSize(width: width, height: height), low: CGPoint(x: 0, y: row), high: CGPoint(x: width - h.width, y: row),
                         unit: unit, zero: withZero == nil ? nil : zero.map { CGPoint(x: $0 * width - z.width / 2, y: row) })
    }

    private func ideal(_ subviews: Subviews, _ index: Int) -> CGSize {
        subviews.indices.contains(index) ? subviews[index].sizeThatFits(.unspecified) : .zero
    }

    private func placement(of subviews: Subviews) -> Placement {
        Self.placement(low: ideal(subviews, 1), high: ideal(subviews, 2), unit: ideal(subviews, 3), zeroWord: ideal(subviews, 4), zero: zero,
                       unitStandsAlone: unitStandsAlone)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        placement(of: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let p = placement(of: subviews)
        func place(_ index: Int, _ point: CGPoint, _ size: CGSize) {
            guard subviews.indices.contains(index) else { return }
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: ProposedViewSize(size))
        }
        place(0, .zero, CGSize(width: p.size.width, height: Self.stripHeight + Self.tickHeight))
        place(1, p.low, ideal(subviews, 1))
        place(2, p.high, ideal(subviews, 2))
        place(3, p.unit, ideal(subviews, 3))
        place(4, p.zero ?? .zero, p.zero == nil ? .zero : ideal(subviews, 4))
    }
}

// MARK: - Colormap chip

/// Colormap choice lives ON the colorbar chip in each pane — click the
/// gradient you are already looking at, pick from real swatches (owner
/// decision D3). The chip exists wherever its pane exists, so there is no
/// separate scoping concern like the old sidebar Display row had.
///
/// **Popover, not Menu — R23.** AppKit hosts a menu-button's label itself and
/// does not render a SwiftUI `Canvas` there, so a `Menu`-based chip loses its
/// gradient. A `.popover` is presented SwiftUI-side, so the chip and the
/// swatches render exactly as authored.
///
/// The popover's content is the caller's: this type owns the button, its help and VoiceOver text and the popover's shell
/// (grouped Form look, fixed width, content height).
public struct ColormapChip<Chip: View, PopoverContent: View>: View {
    @State private var isPresented = false

    private let help: String
    private let accessibilityText: String
    private let identifier: String
    private let popoverWidth: CGFloat
    private let chip: Chip
    private let popoverContent: PopoverContent

    /// - `help`: the tooltip. `accessibilityText`: what VoiceOver says. `identifier`: the UI-test identifier
    ///   ("pane.colormap.diffraction"). `popoverWidth`: 280 is the apps' control-popover width.
    public init(help: String, accessibilityText: String, identifier: String, popoverWidth: CGFloat = 280,
                @ViewBuilder chip: () -> Chip, @ViewBuilder popover: () -> PopoverContent) {
        self.help = help
        self.accessibilityText = accessibilityText
        self.identifier = identifier
        self.popoverWidth = popoverWidth
        self.chip = chip()
        self.popoverContent = popover()
    }

    public var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            chip
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(accessibilityText)
        .accessibilityIdentifier(identifier)
        .popover(isPresented: $isPresented, arrowEdge: .top) {
            popoverContent
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
                .frame(width: popoverWidth)
                // Content height, not a scroller's default: with the
                // histogram and gamma moved in, the grouped Form stopped at
                // ~300 pt and hid its last rows behind a scroll.
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
