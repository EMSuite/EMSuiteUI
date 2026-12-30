//
//  CrystalDrawnWords.swift
//  Role: what VoiceOver and the legend say of a crystal drawn in a style, counted on the balls, sticks and solids drawn, not on the
//        atoms and bonds behind them: a shared site is one ball and is spoken of as one. Made once per drawing, off the main actor.
//

/// The words for one drawing. The lens is not in them: it changes without a new drawing.
nonisolated struct CrystalDrawnWords: Equatable, Sendable {
    /// "15 atoms: 8 strontium, 6 oxygen, 1 titanium, 30 bonds, unit cell shown", or with shared sites
    /// "27 sites: 14 of 80 % magnesium and 20 % iron, 13 oxygen, 54 bonds, unit cell shown".
    let value: String
    /// A ball has a grey wedge, which the legend then explains.
    let showsVacancy: Bool

    init(_ layout: CrystalLayout, sticks: Int) {
        showsVacancy = layout.balls.contains { $0.shares.contains { $0.atomicNumber == nil } }
        guard !layout.balls.isEmpty else { value = "No atoms"; return }
        var kinds: [String: (count: Int, first: Int)] = [:]
        for ball in layout.balls {
            kinds[ball.spoken, default: (0, ball.shares[0].atomicNumber ?? .max)].count += 1
        }
        // The most frequent first, as the plain view counts its elements.
        let sorted = kinds.sorted { ($1.value.count, $0.value.first, $0.key) < ($0.value.count, $1.value.first, $1.key) }
        let sites = layout.balls.allSatisfy { $0.shares.count == 1 } ? ("atom", "atoms") : ("site", "sites")
        var parts = [Self.counted(layout.balls.count, sites.0, sites.1) + ": " + sorted.map { "\($0.value.count) \($0.key)" }.joined(separator: ", ")]
        if !layout.polyhedra.isEmpty { parts.append(Self.counted(layout.polyhedra.count, "polyhedron", "polyhedra")) }
        if sticks > 0 { parts.append(Self.counted(sticks, "bond", "bonds")) }
        if layout.showsUnitCell, layout.scene.outline != nil { parts.append("slab box shown") }
        else if layout.showsUnitCell, layout.scene.cell != nil { parts.append("unit cell shown") }
        if layout.appearance.style == .spaceFilling { parts.append("space filling") }
        value = parts.joined(separator: ", ")
    }

    private static func counted(_ count: Int, _ one: String, _ many: String) -> String { "\(count) \(count == 1 ? one : many)" }
}

extension CrystalBall {
    /// "oxygen", or for a shared site "of 80 % magnesium and 20 % iron".
    nonisolated var spoken: String {
        func name(_ share: Share) -> String { share.atomicNumber.map { CrystalElements.name(z: $0).lowercased() } ?? "vacant" }
        return shares.count == 1 ? name(shares[0]) : "of " + shares.map { "\($0.percent) % \(name($0))" }.joined(separator: " and ")
    }
}

/// What the styled pane shows, for the view around it, which is the one VoiceOver element and draws the legend.
nonisolated enum CrystalPaneReport: Equatable, Sendable {
    case drawing, drawn(CrystalDrawnWords), failed

    static let failure = "The crystal could not be drawn."

    /// The VoiceOver value: what is drawn and the lens, or that nothing could be. Until the first drawing is there, the atoms to come.
    func spoken(before scene: CrystalScene, showsUnitCell: Bool, perspective: Bool) -> String {
        let value: String
        switch self {
        case .failed: return Self.failure
        case .drawing: value = CrystalDescription.value(scene, showsUnitCell: showsUnitCell)
        case .drawn(let words): value = words.value
        }
        return perspective ? value + ", perspective" : value
    }
}
