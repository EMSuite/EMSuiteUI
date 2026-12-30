import Foundation

/// The shared colour maps, in the order the pickers show them: gray for a picture of intensities, viridis to cividis for a map of a
/// quantity, RdBu for a signed quantity with zero in the middle, twilight for an angle or a phase.
/// The raw values are saved (4DSTEM Studio's preferences, the metadata of an exported picture), so none is ever renamed.
public nonisolated enum ColormapKind: String, CaseIterable, Identifiable, Sendable, Codable {
    case gray
    case viridis
    case magma
    case inferno
    /// Close to the same picture for a reader with and without red-green colour blindness (Nuñez, Anderton and Renslow 2018,
    /// doi:10.1371/journal.pone.0199239).
    case cividis
    case rdbu
    /// matplotlib's `twilight_shifted`, not its `twilight`: over −π to π zero is light, negative blue and positive red, as RdBu shows a
    /// phase, and the two ends meet in the same dark. The raw value is matplotlib's name, so a saved picture says which map it used.
    case twilight = "twilight_shifted"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gray: return "Gray"
        case .viridis: return "Viridis"
        case .magma: return "Magma"
        case .inferno: return "Inferno"
        case .cividis: return "Cividis"
        case .rdbu: return "RdBu (diverging)"
        case .twilight: return "Twilight (cyclic)"
        }
    }

    public var isDiverging: Bool { self == .rdbu }

    /// Whether the map ends in the colour it starts with, for a quantity that comes back to its start (a phase, an angle). Draw one over
    /// exactly one period, −π to π, at gamma 1 and with `MetalImageView.Sampling.nearest`: a contrast window or a gamma takes the ends
    /// apart, and a linear read blends −π and +π into a false zero.
    public var isCyclic: Bool { self == .twilight }

    /// The colour of a point with no data (masked, no fit) on this map: a neutral gray no value of the map has. `MetalImageView` draws it and
    /// `Colorbar`'s key shows it; a picture written on the CPU takes it from here too.
    ///
    /// Cividis passes through the dark gray of the others in its lower half (entry 88 of 256, a CIEDE2000 difference of 6.7), so its gray is
    /// light: 21 from its nearest entry, for a reader with red-green colour blindness as well. The gray map holds every gray there is: no data
    /// looks like a value a third of the way up, so give a picture with missing points another map.
    public var noDataRGB: SIMD3<Float> { SIMD3(noDataGray, noDataGray, noDataGray + 0.02) }

    /// `noDataRGB` as the shader takes it: one level, its blue a touch over it.
    var noDataGray: Float { self == .cividis ? 0.78 : 0.32 }

    /// What a picker offers for a value that does not come back to its start: every map but the cyclic ones, which would draw the smallest
    /// and the largest value alike.
    public static let nonCyclic = allCases.filter { !$0.isCyclic }
}
