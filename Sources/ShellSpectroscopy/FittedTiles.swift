//
//  FittedTiles.swift
//  Role: the maps block of a spectroscopy room that scales with its panes (design 2026-10-22, corrected EDS room): the tiles are laid out in the space they are given, as large as
//        they can be, with no size to choose; drag a divider and they follow. `FittedTileLayout` is the pure arithmetic (a test holds it), `FittedMapGrid` the view, `HorizontalPaneSplit` the
//        divider between an anchor tile and the grid.
//

import SwiftUI
import ShellControls
import ShellLayout

public nonisolated enum FittedTileLayout {
    /// The grid that gives `count` tiles of one aspect ratio (width / height of the picture) the largest size inside `container`: the number of columns, and each tile's size. `spacing`
    /// is the gap between tiles. Ties keep the fewer columns (a taller grid reads top to bottom). Zero tiles or an empty container give a zero layout.
    public static func best(count: Int, aspect: CGFloat, in container: CGSize, spacing: CGFloat = 8) -> (columns: Int, tile: CGSize) {
        guard count > 0, aspect > 0, container.width > 0, container.height > 0 else { return (1, .zero) }
        var best: (columns: Int, tile: CGSize) = (1, .zero)
        for columns in 1...count {
            let rows = (count + columns - 1) / columns
            let widthLimit = (container.width - CGFloat(columns - 1) * spacing) / CGFloat(columns)
            let heightLimit = (container.height - CGFloat(rows - 1) * spacing) / CGFloat(rows) * aspect
            let width = min(widthLimit, heightLimit)
            guard width > 0 else { continue }
            if width > best.tile.width + 0.5 { best = (columns, CGSize(width: width.rounded(.down), height: (width / aspect).rounded(.down))) }
        }
        return best
    }

    /// Where the block of tiles begins: `spacing` under the top edge where it hangs, in the middle otherwise.
    static func origin(of block: CGSize, in bounds: CGRect, isHung: Bool, spacing: CGFloat) -> CGPoint {
        let middle = (bounds.height - block.height) / 2
        return CGPoint(x: bounds.minX + (bounds.width - block.width) / 2, y: bounds.minY + (isHung ? min(spacing, middle) : middle))
    }
}

/// The tiles in the space given, as large as they fit; a double click shows one alone, another returns the grid. Every tile has the same picture aspect (a scan grid).
public struct FittedMapGrid<Item: Identifiable, Tile: View>: View {
    private let items: [Item]
    private let aspect: CGFloat
    private let spacing: CGFloat
    private let soloEnabled: Bool
    @Binding private var solo: Item.ID?
    private let tile: (Item, CGSize) -> Tile

    /// `tile` receives the item and the size its picture should have; it draws its own chrome (title, scale bar) inside that size.
    public init(items: [Item], aspect: CGFloat, solo: Binding<Item.ID?>, soloEnabled: Bool = true, spacing: CGFloat = 8,
                @ViewBuilder tile: @escaping (Item, CGSize) -> Tile) {
        self.items = items; self.aspect = aspect; self._solo = solo; self.soloEnabled = soloEnabled; self.spacing = spacing; self.tile = tile
    }

    public var body: some View {
        GeometryReader { geo in
            let shown = solo.flatMap { id in items.first { $0.id == id } }.map { [$0] } ?? items
            let area = CGSize(width: max(geo.size.width - 2 * spacing, 1), height: max(geo.size.height - 2 * spacing, 1))
            let layout = FittedTileLayout.best(count: shown.count, aspect: aspect, in: area, spacing: spacing)
            // One flat ForEach in a layout of its own: a tile keeps its identity (and its made picture) when a resize changes the number of columns; rows of nested stacks would rebuild it.
            FittedGridLayout(columns: layout.columns, tile: layout.tile, spacing: spacing) {
                ForEach(shown) { item in
                    tile(item, layout.tile)
                        .frame(width: layout.tile.width, height: layout.tile.height)
                        .simultaneousGesture(TapGesture(count: 2).onEnded {
                            if solo != nil { solo = nil } else if soloEnabled { solo = item.id }
                        })
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

/// Places its subviews in rows of `columns` tiles of one size, the block centred across; on the Mac it hangs from the top
/// (`LayoutPolicy.pictureAlignment`), so that the maps keep their place when the pane under them changes.
struct FittedGridLayout: Layout {
    var columns: Int
    var tile: CGSize
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard columns > 0, !subviews.isEmpty else { return }
        let rows = (subviews.count + columns - 1) / columns
        let width = CGFloat(columns) * tile.width + CGFloat(columns - 1) * spacing
        let height = CGFloat(rows) * tile.height + CGFloat(rows - 1) * spacing
        #if os(macOS)
        let isHung = LayoutPolicy.pictureAlignment == .top
        #else
        let isHung = false
        #endif
        let origin = FittedTileLayout.origin(of: CGSize(width: width, height: height), in: bounds, isHung: isHung, spacing: spacing)
        for (i, view) in subviews.enumerated() {
            view.place(at: CGPoint(x: origin.x + CGFloat(i % columns) * (tile.width + spacing), y: origin.y + CGFloat(i / columns) * (tile.height + spacing)),
                       anchor: .topLeading, proposal: ProposedViewSize(tile))
        }
    }
}

/// An anchor pane beside a main pane with a divider the person drags (the vertical twin of `VerticalPaneSplit`'s axis): the maps block's ColorMix beside the element maps.
public struct HorizontalPaneSplit<Leading: View, Trailing: View>: View {
    private let leading: Leading
    private let trailing: Trailing
    private let resizeLabel: String
    private let leadingName: String
    private let minimumLeading: CGFloat
    private let minimumTrailing: CGFloat
    /// The leading pane's width while nobody has moved the divider, for the space there is; nil: the default fraction.
    private let naturalLeading: ((CGSize) -> CGFloat)?
    /// Below zero: the divider has not been moved.
    @SceneStorage private var storedFraction: Double

    public init(storageKey: String, defaultFraction: Double = 0.3, resizeLabel: String = "Resize the panes", leadingName: String = "Leading pane",
                minimumLeading: CGFloat = 140, minimumTrailing: CGFloat = 240,
                @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.leading = leading(); self.trailing = trailing()
        self.resizeLabel = resizeLabel; self.leadingName = leadingName
        self.minimumLeading = minimumLeading; self.minimumTrailing = minimumTrailing
        self.naturalLeading = nil
        self._storedFraction = SceneStorage(wrappedValue: defaultFraction, storageKey)
    }

    /// The split starts at `naturalLeading` for the space there is, and follows it until the divider is moved.
    init(storageKey: String, naturalLeading: @escaping (CGSize) -> CGFloat, resizeLabel: String, leadingName: String,
         minimumLeading: CGFloat, minimumTrailing: CGFloat, @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.leading = leading(); self.trailing = trailing()
        self.resizeLabel = resizeLabel; self.leadingName = leadingName
        self.minimumLeading = minimumLeading; self.minimumTrailing = minimumTrailing
        self.naturalLeading = naturalLeading
        self._storedFraction = SceneStorage(wrappedValue: -1, storageKey)
    }

    private func fraction(usable: CGFloat, height: CGFloat) -> CGFloat {
        guard storedFraction < 0, let naturalLeading else { return CGFloat(storedFraction) }
        return naturalLeading(CGSize(width: usable, height: height)) / usable
    }

    /// The leading pane's smallest and largest share of `usable` points (each pane keeps its floor; below two floors the split halves).
    public nonisolated static func bounds(usable: CGFloat, minimumLeading: CGFloat, minimumTrailing: CGFloat) -> (smallest: CGFloat, largest: CGFloat) {
        guard usable > minimumLeading + minimumTrailing else { return (0.5, 0.5) }
        return (minimumLeading / usable, 1 - minimumTrailing / usable)
    }

    public var body: some View {
        GeometryReader { geometry in
            let usable = max(geometry.size.width - 1, 1)
            let limits = Self.bounds(usable: usable, minimumLeading: minimumLeading, minimumTrailing: minimumTrailing)
            let share = fraction(usable: usable, height: geometry.size.height)
            let leadingWidth = (usable * PaneShare.clamped(share, to: limits)).rounded()
            HStack(spacing: 0) {
                leading.frame(width: leadingWidth).clipped()
                PaneDivider(panes: .sideBySide, resizeLabel: resizeLabel, firstPane: leadingName, usable: usable, limits: limits,
                            share: Binding(get: { share }, set: { storedFraction = Double($0) }))
                trailing.frame(width: usable - leadingWidth).clipped()
            }
        }
    }
}

/// The maps block of the corrected room: an anchor tile (the ColorMix, where regions are drawn) on the leading side and the element maps fitted into the rest, a divider between them,
/// both scaling with the panes. A double click on any tile shows it alone; another returns. With no anchor the maps fill the block. The tile view is told whether it is the anchor.
public struct AnchoredMapsBlock<Item: Identifiable, Tile: View>: View {
    private let anchor: Item?
    private let items: [Item]
    private let aspect: CGFloat
    private let storageKey: String
    @Binding private var solo: Item.ID?
    private let soloEnabled: Bool
    private let tile: (Item, CGSize, Bool) -> Tile
    @Environment(\.roomyControls) private var isRoomy

    public init(anchor: Item?, items: [Item], aspect: CGFloat, storageKey: String, solo: Binding<Item.ID?>, soloEnabled: Bool = true,
                @ViewBuilder tile: @escaping (Item, CGSize, Bool) -> Tile) {
        self.anchor = anchor; self.items = items; self.aspect = aspect; self.storageKey = storageKey; self._solo = solo; self.soloEnabled = soloEnabled; self.tile = tile
    }

    public var body: some View {
        if let id = solo, let item = ([anchor].compactMap { $0 } + items).first(where: { $0.id == id }) {
            FittedMapGrid(items: [item], aspect: aspect, solo: $solo, soloEnabled: soloEnabled) { item, size in tile(item, size, item.id == anchor?.id) }
        } else if let anchor {
            if isRoomy, items.isEmpty {
                mix(anchor)
            } else if isRoomy {
                // An iPad's window is upright as often as wide: the mix stands above the maps where that shows more of them.
                GeometryReader { geo in
                    if MapsArrangement.isStacked(count: items.count, aspect: aspect, in: geo.size) { stacked(anchor) } else { sideBySide(anchor) }
                }
            } else {
                sideBySide(anchor)
            }
        } else {
            FittedMapGrid(items: items, aspect: aspect, solo: $solo, soloEnabled: soloEnabled) { item, size in tile(item, size, false) }
        }
    }

    private func mix(_ anchor: Item) -> some View {
        FittedMapGrid(items: [anchor], aspect: aspect, solo: $solo, soloEnabled: soloEnabled) { item, size in tile(item, size, true) }
    }

    private var maps: some View {
        FittedMapGrid(items: items, aspect: aspect, solo: $solo, soloEnabled: soloEnabled) { item, size in tile(item, size, false) }
    }

    private func sideBySide(_ anchor: Item) -> some View {
        let count = items.count, smallest = isRoomy ? MapsArrangement.touchTile : MapsArrangement.tile
        return HorizontalPaneSplit(storageKey: storageKey,
                                   naturalLeading: { MapsArrangement.mixWidth(count: count, aspect: aspect, in: $0, smallestTile: smallest) },
                                   resizeLabel: "Resize the colour mix and the maps", leadingName: "Colour mix",
                                   minimumLeading: 160, minimumTrailing: 160) { mix(anchor) } trailing: { maps }
    }

    private func stacked(_ anchor: Item) -> some View {
        VerticalPaneSplit(storageKey: storageKey + ".stacked", defaultFraction: MapsArrangement.topShare, resizeLabel: "Resize the colour mix and the maps",
                          topName: "Colour mix", minimumTop: 140, minimumBottom: 140) { mix(anchor) } bottom: { maps }
    }
}
