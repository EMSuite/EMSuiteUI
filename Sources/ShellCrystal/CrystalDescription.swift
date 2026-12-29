//
//  CrystalDescription.swift
//  Role: the words of the crystal view: the one VoiceOver element's value (atoms per element), the legend's rows and the hover
//        chip. The label (phase, zone axis, tilt) is the app's, because only the document knows them; the view appends what it draws.
//

/// Words the crystal view speaks and shows.
public nonisolated enum CrystalDescription {
    /// "18 atoms: 18 silicon" or "5 atoms: 1 strontium, 1 titanium, 3 oxygen"; "No atoms" for an empty scene.
    public static func value(_ scene: CrystalScene, showsUnitCell: Bool) -> String {
        value(scene, joined: counted(scene.bonds.count, "bond", "bonds"), showsUnitCell: showsUnitCell)
    }

    /// The same for a crystal drawn in a style: bonds only where sticks stand for them, polyhedra where solids do, then the style and the
    /// lens where nothing said so far tells them ("space filling", "perspective").
    static func value(_ coordination: CrystalCoordination, appearance: CrystalAppearance, showsUnitCell: Bool) -> String {
        let scene = coordination.scene(for: appearance.style)
        let joined: String? = switch appearance.style {
        case .spaceFilling: nil
        case .polyhedra where !coordination.polyhedra.isEmpty: counted(coordination.polyhedra.count, "polyhedron", "polyhedra")
        case .polyhedra, .ballAndStick: counted(scene.bonds.count, "bond", "bonds")
        }
        return ([value(scene, joined: joined, showsUnitCell: showsUnitCell)] + (appearance.style == .spaceFilling ? ["space filling"] : [])
            + (appearance.perspective ? ["perspective"] : [])).joined(separator: ", ")
    }

    private static func counted(_ count: Int, _ one: String, _ many: String) -> String? {
        count == 0 ? nil : "\(count) \(count == 1 ? one : many)"
    }

    private static func value(_ scene: CrystalScene, joined: String?, showsUnitCell: Bool) -> String {
        let counts = scene.elementCounts
        guard !counts.isEmpty else { return "No atoms" }
        let total = scene.atoms.count
        let parts = counts.map { "\($0.count) \(CrystalElements.name(z: $0.atomicNumber).lowercased())" }
        var text = "\(total) \(total == 1 ? "atom" : "atoms"): " + parts.joined(separator: ", ")
        if let joined { text += ", " + joined }
        if showsUnitCell, scene.outline != nil { text += ", slab box shown" }
        else if showsUnitCell, scene.cell != nil { text += ", unit cell shown" }
        return text
    }

    /// The legend's rows: symbol and name, in the order of `CrystalScene.elementCounts`.
    public static func legend(_ scene: CrystalScene) -> [(atomicNumber: Int, symbol: String, name: String)] {
        scene.elementCounts.map { (atomicNumber: $0.atomicNumber, symbol: CrystalElements.symbol(z: $0.atomicNumber),
                                   name: CrystalElements.name(z: $0.atomicNumber)) }
    }
}
