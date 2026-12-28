// What a person did in the EDS room, as a value an app keeps with the file: the choices, not their results, which are fitted again
// (EMSuiteUI#325). Everything is stored as plain words and numbers, so a value read back is checked against the file it is given
// (`EDXSession.bind(_:restoring:)`): an element or a region that does not fit is left out.
import Foundation
import SpectroEDX

/// The work done in an EDS room (`EDXSession.work`), to encode with the file it belongs to and to give back when that file opens again.
///
/// Files hold this. The names of the stored properties, and the words for roles, families, shapes, map modes and methods, stay as they are; a
/// property added later is optional; `currentVersion` rises when one changes its meaning.
public nonisolated struct EDXWork: Codable, Equatable, Sendable {

    /// Raised when a field's meaning changes; the room does not read a newer one.
    package static let currentVersion = 1

    package struct Pick: Codable, Equatable, Sendable {
        package var symbol: String
        package var role: String
        package var manual: Bool
        package var family: String?
        package var lines: [String]
    }

    /// A region's shape with its numbers: x0, y0, x1, y1 of a rectangle or an ellipse, x and y in turn of a polygon's vertices.
    package struct Shape: Codable, Equatable, Sendable {
        package var kind: String
        package var numbers: [Double]
    }

    package struct Region: Codable, Equatable, Sendable {
        package var name: String
        package var number: Int
        package var color: EDXPinColor?
        package var isVisible: Bool
        package var shape: Shape
    }

    package struct Line: Codable, Equatable, Sendable {
        package var name: String
        package var number: Int
        package var color: EDXPinColor?
        package var isVisible: Bool
        /// x and y of the start, then of the end, in scan pixels.
        package var ends: [Double]
    }

    package var version = EDXWork.currentVersion
    package var picks: [Pick]
    package var dismissed: [String]
    package var regions: [Region]
    package var lines: [Line]
    /// The selected region, kept under a name or not.
    package var selectedRegion: Shape
    /// The selected line's place in `lines`.
    package var selectedLine: Int?
    /// `QuantificationMethod.canonicalJSON`, whose reader refuses a method newer than it knows.
    package var method: String
    /// The net counts where the composition maps were slow (`isQuantified`): the person asks for them again.
    package var mapMode: String
    package var mapMethod: String
    package var dose: EDXDoseInputs
    /// Quantify had run, and quickly enough to run by itself when the file opens again (`EDXSession.quickLimit`).
    package var isQuantified: Bool
    /// Auto ID had not answered yet: it runs when the file opens again, over these elements.
    package var isAutoIDDue: Bool
    /// `EDXSession.intensitiesOnly`, so that the first fit of the reopened file already gives no composition.
    package var intensitiesOnly: String?
    /// How many colours (regions and lines) and lines were ever given out, so that a deleted one's number is not used again.
    package var colorsIssued: Int
    package var linesIssued: Int
}

nonisolated extension EDXWork.Shape {
    /// nil for a pool: its mask is the app's, made from another product, and is not the file's.
    package init?(_ region: EDXRegion) {
        switch region {
        case .wholeMap: self.init(kind: region.shapeName, numbers: [])
        case .rectangle(let r), .ellipse(let r):
            self.init(kind: region.shapeName, numbers: [Double(r.x0), Double(r.y0), Double(r.x1), Double(r.y1)])
        case .polygon(let v): self.init(kind: region.shapeName, numbers: v.flatMap { [$0.x, $0.y] })
        case .pool: return nil
        }
    }

    /// The region on a grid of `nx` by `ny` pixels; nil for an unknown shape, a rectangle that reaches outside the grid (it was drawn
    /// on another one) and a polygon that holds no pixel.
    package func region(nx: Int, ny: Int) -> EDXRegion? {
        switch kind {
        case EDXRegion.wholeMap.shapeName:
            return .wholeMap
        case "rectangle", "ellipse":
            let n = numbers.compactMap { Int(exactly: $0) }
            guard n.count == 4, numbers.count == 4, 0 <= n[0], n[0] < n[2], n[2] <= nx, 0 <= n[1], n[1] < n[3], n[3] <= ny else { return nil }
            let r = PixelRect(x0: n[0], y0: n[1], x1: n[2], y1: n[3])
            return kind == "ellipse" ? .ellipse(r) : .rectangle(r)
        case "polygon":
            // A vertex may lie outside the grid, but not where a pixel index no longer fits a number.
            guard numbers.count >= 6, numbers.count.isMultiple(of: 2), numbers.allSatisfy({ abs($0) < 1e6 }) else { return nil }
            let region = EDXRegion.polygon(stride(from: 0, to: numbers.count, by: 2).map { PixelPoint(x: numbers[$0], y: numbers[$0 + 1]) })
            return region.pixelCount(nx: nx, ny: ny) > 0 ? region : nil
        default:
            return nil
        }
    }
}

nonisolated extension EDXWork.Pick {
    package init(_ pick: EDXPick) {
        self.init(symbol: pick.symbol, role: pick.role.rawValue, manual: pick.manual, family: pick.family?.rawValue, lines: pick.lines)
    }

    /// nil for an element the room cannot pick; a line that is not the element's is left out.
    package var pick: EDXPick? {
        guard EDXElements.unavailableReason(symbol: symbol) == nil, let role = EDXRole(rawValue: role) else { return nil }
        let own = Set(XRayLines.lines(of: symbol).map(\.id))
        return EDXPick(symbol: symbol, role: role, manual: manual, family: family.flatMap { XRayFamily(rawValue: $0) },
                       lines: lines.filter { own.contains($0) })
    }
}
