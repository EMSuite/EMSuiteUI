//
//  OrientationKey.swift
//  Role: the colour key of an orientation map: which colour stands for which crystal direction, for each of the eleven Laue groups. The
//        colours are orix's TSL key (`DirectionColorKeyTSL`, as in MTEX and EDAX OIM), the ones the maps of both apps are painted with;
//        this file gives them a picture, named corners, the place of a direction and the direction at a place.
//
//  Directions go in and come out in the frame of the map they belong to (`CrystalFrame`).
//

import DiffractoCore
import DiffractoGeometry
import DiffractoOrientation
import Foundation

public nonisolated struct OrientationKey: Sendable, Identifiable {
    /// The Laue group's symbol: "m-3m".
    public let laueSymbol: String
    /// The symbol as it is printed, with a bar over the number: "m3̅m".
    public var laueText: String { laueSymbol.replacing(/-(\d)/) { "\($0.output.1)\u{0305}" } }
    /// The symbol for VoiceOver, which does not speak the bar: "m bar 3 m".
    public var spokenLaueSymbol: String {
        laueSymbol.map { $0 == "-" ? "bar" : $0 == "/" ? "over" : String($0) }.joined(separator: " ")
    }
    public let region: SphereRegion
    private let sector: FundamentalSector
    private let colouring: DirectionColorKeyTSL
    private let crystal: CrystalFrame
    /// The lattice that gives a direction its indices; nil where it is not known and the angles alone do not fix them.
    private let lattice: CrystalLattice?

    public var id: String { laueSymbol + region.corners.map(\.text).joined() }

    /// The key of a map in the crystal frame `crystal`. `lattice` gives a touched direction its indices; without one only a cubic phase has
    /// them, since every other cell's depend on its axes.
    public init(_ crystal: CrystalFrame, lattice: CrystalLattice? = nil) {
        self.crystal = crystal
        let laue = crystal.laue
        laueSymbol = laue.name ?? "-1"
        region = SphereRegion.sector(crystal)
        sector = laue.fundamentalSector
        colouring = DirectionColorKeyTSL(laue)
        self.lattice = lattice ?? (laue.system == "cubic" ? CrystalLattice.defaultLattice(system: "cubic") : nil)
    }

    /// The key of a map whose phase has `group` as orix names it.
    public init(_ group: PointGroup, lattice: CrystalLattice? = nil) {
        self.init(CrystalFrame(group), lattice: lattice)
    }

    /// The key of a map in DiffractoKit's standard setting of `laueClass`.
    public init(laueClass: LaueClass, setting: ThreeBarMSetting = .threeBarOneM, lattice: CrystalLattice? = nil) {
        self.init(CrystalFrame(laueClass: laueClass, setting: setting), lattice: lattice)
    }

    // MARK: Colours

    /// The colour of a crystal direction, each component in 0...1, equal to the map's own.
    public func colour(of direction: SIMD3<Double>) -> SIMD3<Double> {
        colouring.color(of: [crystal.turn.inverse * direction])[0]
    }

    /// The key's picture, `side` pixels along its longer edge.
    public func raster(side: Int = 512) -> SphereRaster {
        SphereRaster(region, side: side) { colouring.color(of: $0) }
    }

    // MARK: Places

    /// Where a crystal direction lies on the key, moved into the sector by the crystal's symmetry; nil for a vector that is none, and where the
    /// symmetry does not bring it into the sector (`SphereRegion.settled`).
    public func place(of direction: SIMD3<Double>) -> SIMD2<Double>? {
        let length = Vector3.dot(direction, direction)
        guard length.isFinite, length > 0 else { return nil }
        let folded = crystal.laue.projectToFundamentalSector([crystal.turn.inverse * Vector3.unit(direction)], sector: sector)[0]
        return region.settled(folded).map(SphereRegion.place(of:))
    }

    /// The crystal direction at a place of the key, in the map's frame; nil outside the sector.
    public func direction(at place: SIMD2<Double>) -> SIMD3<Double>? {
        region.direction(at: place).map { crystal.turn * $0 }
    }

    /// The indices of the simplest crystal direction close to `direction`, "[213]"; nil where the lattice is not known.
    public func indices(near direction: SIMD3<Double>) -> [Int]? {
        lattice.map { MillerText.indices(of: direction, lattice: $0, fourIndices: crystal.takesFourIndices) }
    }

    // MARK: Words

    /// "[001] red, [101] green, [111] blue": the key for VoiceOver.
    public var spokenColours: String {
        region.corners.compactMap { corner in
            guard let direction = direction(at: corner.place) else { return nil }
            return corner.spoken + " " + Self.word(for: colour(of: direction))
        }.joined(separator: ", ")
    }

    /// The picked direction with its colour, "picked point 2 1 3 orange", then the key; the key alone where nothing is picked.
    public func spoken(selected: SIMD3<Double>?) -> String {
        guard let selected, place(of: selected) != nil else { return spokenColours }
        return "picked point \(spokenReading(selected)); \(spokenColours)"
    }

    /// "2 1 3 orange", or the colour alone where the lattice is not known.
    func spokenReading(_ direction: SIMD3<Double>) -> String {
        [indices(near: direction).map { MillerText.spoken($0) }, Self.word(for: colour(of: direction))].compactMap(\.self).joined(separator: " ")
    }

    /// The nearest plain colour word to `rgb`.
    static func word(for rgb: SIMD3<Double>) -> String {
        let words: [(String, SIMD3<Double>)] = [
            ("red", [1, 0, 0]), ("orange", [1, 0.5, 0]), ("yellow", [1, 1, 0]), ("green", [0, 1, 0]), ("cyan", [0, 1, 1]), ("blue", [0, 0, 1]),
            ("purple", [0.5, 0, 1]), ("magenta", [1, 0, 1]), ("white", [1, 1, 1]), ("pink", [1, 0.6, 0.8]), ("pale green", [0.6, 1, 0.6]),
            ("pale blue", [0.6, 0.8, 1]), ("pale yellow", [1, 1, 0.6]),
        ]
        func distance(_ word: SIMD3<Double>) -> Double { ((word - rgb) * (word - rgb)).sum() }
        return words.min { distance($0.1) < distance($1.1) }?.0 ?? ""
    }
}
