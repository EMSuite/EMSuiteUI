//
//  OrientationKey.swift
//  Role: the colour key of an orientation map: which colour stands for which crystal direction, for each of the eleven Laue groups. The
//        colours are orix's TSL key (`DirectionColorKeyTSL`, as in MTEX and EDAX OIM), the ones the maps of both apps are painted with;
//        this file gives them a picture, named corners, the place of a direction and the direction at a place.
//
//  THE CRYSTAL FRAME. Electron Microscopy Studio's EBSD maps carry orix's point groups (x along a, z along c*). 4DSTEM Studio's maps
//  carry a Laue class in DiffractoKit's standard setting, which differs for 2/m (b, not c, is the unique axis) and for one of the two
//  settings of -3m. Each has its initialiser; directions go in and come out in the frame of the map they belong to.
//

import DiffractoCore
import DiffractoGeometry
import DiffractoOrientation
import Foundation

public nonisolated struct OrientationKey: Sendable, Identifiable {
    /// The Laue group's symbol: "m-3m".
    public let laueSymbol: String
    public let region: SphereRegion
    private let laue: PointGroup
    private let sector: FundamentalSector
    private let colouring: DirectionColorKeyTSL
    /// From orix's crystal frame into the map's own.
    private let frame: Rotation
    private let fourIndices: Bool
    /// The lattice that gives a direction its indices; nil where it is not known and the angles alone do not fix them.
    private let lattice: CrystalLattice?

    public var id: String { laueSymbol + region.corners.map(\.text).joined() }

    /// The key of a map whose phase has `group` as orix names it. `lattice` gives a touched direction its indices; without one only a
    /// cubic phase has them, since every other cell's depend on its axes.
    public init(_ group: PointGroup, lattice: CrystalLattice? = nil) {
        self.init(laue: group.laue, frame: .identity, uniqueB: false, lattice: lattice)
    }

    /// The key of a map in DiffractoKit's standard setting of `laueClass`.
    public init(laueClass: LaueClass, setting: ThreeBarMSetting = .threeBarOneM, lattice: CrystalLattice? = nil) {
        let frame: Rotation = switch laueClass {
        // orix's unique axis z is the kit's y, its x the kit's z: a third of a turn about [111].
        case .twoOverM: Rotation.fromAxisAngle(SIMD3(1, 1, 1), -120, degrees: true)
        case .threeBarM where setting == .threeBarOneM: Rotation.fromAxisAngle(Vector3.z, -30, degrees: true)
        default: .identity
        }
        let laue = PointGroup.named(laueClass.symbol) ?? .ci
        self.init(laue: laue, frame: frame, uniqueB: laueClass == .twoOverM, lattice: lattice)
    }

    private init(laue: PointGroup, frame: Rotation, uniqueB: Bool, lattice: CrystalLattice?) {
        self.laue = laue
        self.frame = frame
        laueSymbol = laue.name ?? "-1"
        region = SphereRegion.sector(laue, frame: frame, uniqueB: uniqueB)
        sector = laue.fundamentalSector
        colouring = DirectionColorKeyTSL(laue)
        fourIndices = laue.system == "trigonal" || laue.system == "hexagonal"
        self.lattice = lattice ?? (laue.system == "cubic" ? CrystalLattice.defaultLattice(system: "cubic") : nil)
    }

    // MARK: Colours

    /// The colour of a crystal direction, each component in 0...1, equal to the map's own.
    public func colour(of direction: SIMD3<Double>) -> SIMD3<Double> {
        colouring.color(of: [frame.inverse * direction])[0]
    }

    /// The key's picture, `side` pixels along its longer edge.
    public func raster(side: Int = 512) -> SphereRaster {
        SphereRaster(region, side: side) { colouring.color(of: $0) }
    }

    // MARK: Places

    /// Where a crystal direction lies on the key, moved into the sector by the crystal's symmetry; nil for a vector that is none.
    public func place(of direction: SIMD3<Double>) -> SIMD2<Double>? {
        let length = Vector3.dot(direction, direction)
        guard length.isFinite, length > 0 else { return nil }
        let folded = laue.projectToFundamentalSector([frame.inverse * Vector3.unit(direction)], sector: sector)[0]
        return SphereRegion.place(of: folded)
    }

    /// The crystal direction at a place of the key, in the map's frame; nil outside the sector.
    public func direction(at place: SIMD2<Double>) -> SIMD3<Double>? {
        region.direction(at: place).map { frame * $0 }
    }

    /// The indices of the simplest crystal direction close to `direction`, "[213]"; nil where the lattice is not known.
    public func indices(near direction: SIMD3<Double>) -> [Int]? {
        lattice.map { MillerText.indices(of: direction, lattice: $0, fourIndices: fourIndices) }
    }

    // MARK: Words

    /// "[001] red, [101] green, [111] blue": the key for VoiceOver.
    public var spokenColours: String {
        region.corners.compactMap { corner in
            guard let direction = direction(at: corner.place) else { return nil }
            return corner.spoken + " " + Self.word(for: colour(of: direction))
        }.joined(separator: ", ")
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
