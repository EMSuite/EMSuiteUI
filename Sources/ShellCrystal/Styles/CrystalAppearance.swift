//
//  CrystalAppearance.swift
//  Role: how the crystal is drawn, chosen by the reader and kept by the app: the style (ball and stick, space filling, polyhedra)
//        and the lens (parallel, or perspective). Plain data with its words; no view. The lens starts parallel, because only then do
//        atom columns line up the way the pattern is indexed (EMSuiteUI #202).
//

/// What stands for an atom and its neighbours.
public nonisolated enum CrystalStyle: String, CaseIterable, Codable, Sendable, Identifiable {
    /// Small balls, a stick for every bond.
    case ballAndStick
    /// Balls as large as the closest neighbours allow: they touch. Only split sites and places that nearly coincide overlap.
    case spaceFilling
    /// The solid spanned by the neighbours of each cation, as in the drawings of oxides.
    case polyhedra

    public var id: String { rawValue }

    /// The words of the Style control.
    public var title: String {
        switch self {
        case .ballAndStick: "Ball and Stick"
        case .spaceFilling: "Space Filling"
        case .polyhedra: "Polyhedra"
        }
    }

    /// The SF Symbol beside the words in a menu.
    public var symbol: String {
        switch self {
        case .ballAndStick: "point.3.connected.trianglepath.dotted"
        case .spaceFilling: "circle.hexagongrid.fill"
        case .polyhedra: "pyramid"
        }
    }

    /// What the style shows, for the help text and VoiceOver's hint.
    public var help: String {
        switch self {
        case .ballAndStick: "Small balls joined by bonds."
        case .spaceFilling: "Balls grown until the closest neighbours touch. Their relative sizes are covalent radii."
        case .polyhedra: "Each cation in the solid its neighbours span."
        }
    }

    /// The line under the Style control for a structure without polyhedra. It speaks of the bonds, because the table of cut-offs has none
    /// for some compounds with full shells (GaAs, PbTe). `chosen`: the style is on, from a phase before.
    public static func noPolyhedra(chosen: Bool) -> String {
        chosen ? "Drawn as ball and stick: the bonds drawn here enclose no cation."
            : "No polyhedra: the bonds drawn here enclose no cation."
    }
}

/// The reader's choices for one crystal view. The unit cell stays the view's own switch.
public nonisolated struct CrystalAppearance: Equatable, Hashable, Codable, Sendable {
    public var style: CrystalStyle
    /// Nearer atoms are drawn larger. Off, the projection is parallel and atom columns stay columns.
    public var perspective: Bool

    public init(style: CrystalStyle = .ballAndStick, perspective: Bool = false) {
        self.style = style; self.perspective = perspective
    }

    /// What the Perspective switch does, for the help text and VoiceOver's hint.
    static let perspectiveHelp = "Nearer atoms are drawn larger. Off, atom columns line up along the beam."

    /// "space filling, perspective": what VoiceOver adds to the view's value. Empty for ball and stick in parallel projection.
    /// - Parameter hasPolyhedra: without any, the style polyhedra is drawn, and spoken of, as ball and stick.
    func spoken(hasPolyhedra: Bool) -> String {
        var parts: [String] = []
        if style == .spaceFilling || (style == .polyhedra && hasPolyhedra) { parts.append(style.title.lowercased()) }
        if perspective { parts.append("perspective") }
        return parts.joined(separator: ", ")
    }
}
