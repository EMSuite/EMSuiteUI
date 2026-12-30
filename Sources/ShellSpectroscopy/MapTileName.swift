//
//  MapTileName.swift
//  Role: the words on a map's plate: a dot in the map's colour, full while the map is in the colour mix and a ring while it is not (as on the
//        chips over an iPad's maps), the element and its line. The colour mix names the maps in it instead, each behind its dot, so that the
//        picture is its own key. No word is cut: where the tile is small the unit goes first, then the line; a detail that is no
//        unit stands under the name.
//

import ShellControls
import SwiftUI

/// A map's colour before its name.
struct MapColourDot: View {
    let color: Color
    let isFull: Bool

    var body: some View {
        Circle()
            .strokeBorder(color, lineWidth: 1.5)
            .background { if isFull { Circle().fill(color) } }
            // A dark colour (blue) would be lost on the dark plate.
            .overlay { Circle().stroke(.white.opacity(0.45), lineWidth: 0.5) }
            .frame(width: 8, height: 8)
            .accessibilityHidden(true)
    }
}

struct MapTileName: View {
    let title: String
    let detail: String?
    /// Whether the map is in the colour mix; nil on a tile that cannot be.
    let inMix: Bool?
    let key: MapTileKey
    /// The map's value while a pixel is read, in the place of its name.
    var reading: String?
    /// Shows the arrow of something that opens.
    var opens = false

    var body: some View {
        Group {
            if let reading {
                ViewThatFits(in: .horizontal) {
                    line { Text(reading).fontWeight(.semibold) }
                    line { Text(Self.shortReading(reading)).fontWeight(.semibold) }
                }
            } else if key.members.isEmpty {
                ViewThatFits(in: .horizontal) {
                    line { name(detail) }
                    line { name(Self.shortDetail(detail)) }
                    VStack(alignment: .leading, spacing: 0) {
                        line { name(nil) }
                        if let words = Self.wholeDetail(detail) { Text(words).foregroundStyle(.white.opacity(PictureLook.secondaryOpacity)) }
                    }
                    line { name(nil) }
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        Text(title).fontWeight(.semibold)
                        members
                        arrow
                    }
                    HStack(spacing: 8) { members; arrow }
                    ChipFlow(spacing: 6) { members; arrow }
                }
            }
        }
        .lineLimit(1)
    }

    /// The first part of a detail, without its unit ("Kα" of "Kα · net counts"): the settings beside the maps name the unit too.
    nonisolated static func shortDetail(_ detail: String?) -> String? { detail?.components(separatedBy: " \u{00B7} ").first }

    /// A detail of one part ("−1.2 to 8.1 eV", "every pixel 0 eV"), which nothing else in the room says: under the name where it does not fit beside it.
    nonisolated static func wholeDetail(_ detail: String?) -> String? { shortDetail(detail) == detail ? detail : nil }

    /// A reading without its unit ("Mg 57"); one that has no number keeps what is missing ("Mg no at%").
    nonisolated static func shortReading(_ reading: String) -> String {
        let words = reading.split(separator: " ")
        guard words.count > 2 else { return reading }
        return words.prefix(words[1].contains(where: \.isNumber) ? 2 : 3).joined(separator: " ")
    }

    private func line(@ViewBuilder _ words: () -> some View) -> some View {
        HStack(spacing: 5) {
            if let inMix { MapColourDot(color: key.color?.color ?? .white, isFull: inMix) }
            words()
            arrow
        }
    }

    @ViewBuilder private func name(_ detail: String?) -> some View {
        Text(title).fontWeight(.semibold)
        if let detail { Text(detail).foregroundStyle(.white.opacity(PictureLook.secondaryOpacity)) }
    }

    private var members: some View {
        ForEach(key.members, id: \.name) { member in
            HStack(spacing: 4) {
                MapColourDot(color: member.color.color, isFull: true)
                Text(member.name)
            }
        }
    }

    @ViewBuilder private var arrow: some View {
        if opens {
            Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
                .foregroundStyle(.white.opacity(PictureLook.secondaryOpacity))
                .accessibilityHidden(true)
        }
    }
}
