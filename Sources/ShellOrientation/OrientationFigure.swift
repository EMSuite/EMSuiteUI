//
//  OrientationFigure.swift
//  Role: one pole figure or inverse pole figure, ready to draw: its name, its region, its density and its single orientations as
//        points. The poles, the densities and the symmetry are DiffractoKit's (as orix 0.15.0 computes them); a view only paints this.
//
//  CONVENTIONS, as orix and MTEX draw them: stereographic projection, upper hemisphere, sample X to the right and Y up. An orientation
//  turns sample directions into the crystal frame. Families are made whole by the Laue group, so both ends of every plane normal
//  count and the upper hemisphere shows them all.
//

import DiffractoCore
import DiffractoGeometry
import DiffractoOrientation
import Foundation

public nonisolated struct OrientationFigure: Sendable, Identifiable {
    public enum Kind: Sendable, Equatable {
        /// Where the normals of a family of planes point in the sample.
        case pole
        /// Which crystal directions lie along one direction of the sample.
        case inversePole
    }

    public var id: String
    public let kind: Kind
    /// New for each figure made, so a view draws again when the data behind the same title changed.
    let revision = UUID()
    /// "{101̅0}", "Z".
    public let title: String
    /// What stands over the figure: "Pole figure {101̅0}", "Inverse pole figure Z".
    public var heading: String { (kind == .pole ? "Pole figure " : "Inverse pole figure ") + title }
    /// The title for VoiceOver: "pole figure 1 0 minus 1 0".
    public let spokenTitle: String
    public let region: SphereRegion
    public let density: DensityField?
    /// Single orientations in the stereographic plane, at most `pointLimit` places of them.
    public let points: [SIMD2<Double>]
    /// How many orientations the points show, and how many there are.
    public let shownOrientations: Int
    public let totalOrientations: Int
    private let lattice: CrystalLattice?
    /// Degrees; nil for points.
    private let smoothing: Double?
    private let crystal: CrystalFrame

    /// More points than this cover each other and slow the drawing; a larger map shows an even sample and says so.
    public static let pointLimit = 6000

    public enum Content: Sendable {
        /// The density in multiples of random, smoothed by `sigma` degrees, counted in bins of `resolution` degrees.
        case density(sigma: Double = 5, resolution: Double = 1)
        case points
    }

    // MARK: Making one

    /// The pole figure of the planes `family`, (hkl) or (hkil), of `orientations`. `crystal` is the frame the orientations turn into, that
    /// of their own point group where it is nil.
    public static func pole(_ orientations: Orientations, family: [Int], lattice: CrystalLattice, crystal: CrystalFrame? = nil,
                            content: Content = .density(), right: String = "X", up: String = "Y") throws -> OrientationFigure {
        let crystal = crystal ?? CrystalFrame(orientations.symmetry)
        let poles = try crystal.poles(family: family, lattice: lattice), orientations = crystal.inOrixFrame(orientations)
        var field: DensityField?, points: [SIMD2<Double>] = [], shown = 0, smoothing: Double?
        switch content {
        case .density(let sigma, let resolution):
            field = DensityField(PoleFigures.poleFigure(orientations, poles: poles, resolution: resolution, sigma: sigma), sigma: sigma)
            smoothing = sigma
        case .points:
            let sample = sampled(orientations, limit: max(1, pointLimit * 2 / max(poles.count, 1)))
            shown = sample.count
            // A normal on the rim shows at both ends, as in orix.
            points = PoleFigures.sampleDirections(sample, poles: poles).filter { $0.z >= -1e-9 }.map(SphereRegion.place)
        }
        return OrientationFigure(kind: .pole, title: MillerText.text(family, .family), spokenTitle: "Pole figure " + MillerText.spoken(family),
                                 region: .hemisphere(right: right, up: up), density: field, points: points, shown: shown, total: orientations.count,
                                 smoothing: smoothing, lattice: nil, crystal: crystal)
    }

    /// The inverse pole figure of the sample direction `direction`, called `name` ("Z", "ND").
    public static func inversePole(_ orientations: Orientations, direction: SIMD3<Double>, name: String, lattice: CrystalLattice? = nil,
                                   crystal: CrystalFrame? = nil, content: Content = .density()) -> OrientationFigure {
        let crystal = crystal ?? CrystalFrame(orientations.symmetry), orientations = crystal.inOrixFrame(orientations), laue = crystal.laue
        var field: DensityField?, points: [SIMD2<Double>] = [], shown = 0, smoothing: Double?
        switch content {
        case .density(let sigma, let resolution):
            field = DensityField(PoleFigures.inversePoleFigure(orientations, sampleDirection: direction, laue: laue, resolution: resolution, sigma: sigma), sigma: sigma)
            smoothing = sigma
        case .points:
            let sample = sampled(orientations, limit: pointLimit)
            shown = sample.count
            points = laue.projectToFundamentalSector(PoleFigures.crystalDirections(sample, sampleDirection: Vector3.unit(direction)))
                .map(SphereRegion.place).filter { $0.x.isFinite && $0.y.isFinite }
        }
        let cubic = laue.system == "cubic" ? CrystalLattice.defaultLattice(system: "cubic") : nil
        return OrientationFigure(kind: .inversePole, title: name, spokenTitle: "Inverse pole figure along \(name)", region: .sector(crystal),
                                 density: field, points: points, shown: shown, total: orientations.count, smoothing: smoothing,
                                 lattice: lattice ?? cubic, crystal: crystal)
    }

    private init(kind: Kind, title: String, spokenTitle: String, region: SphereRegion, density: DensityField?, points: [SIMD2<Double>], shown: Int,
                 total: Int, smoothing: Double?, lattice: CrystalLattice?, crystal: CrystalFrame) {
        id = "\(kind) \(title)"
        self.kind = kind
        self.title = title
        self.spokenTitle = spokenTitle
        self.region = region
        self.density = density
        self.points = points
        shownOrientations = shown
        totalOrientations = total
        self.lattice = lattice
        self.smoothing = smoothing
        self.crystal = crystal
    }

    /// Every orientation up to `limit`, else `limit` of them picked by a fixed sequence, the same ones each time. Every nth would pick one
    /// column of a map whose width divides n.
    static func sampled(_ orientations: Orientations, limit: Int) -> Orientations {
        let count = orientations.count
        guard count > limit else { return orientations }
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        // One from each of `limit` equal stretches, at a place drawn by SplitMix64: even over the map and never twice the same.
        let picked = (0..<limit).map { n -> SIMD4<Double> in
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z ^= z >> 31
            let from = n * count / limit, to = (n + 1) * count / limit
            return orientations.quaternions[from + Int(z % UInt64(max(to - from, 1)))]
        }
        return Orientations(quaternions: picked, symmetry: orientations.symmetry)
    }

    // MARK: Drawing

    /// The density's picture, `side` pixels along the longer edge, `lut` (256 RGBA entries) from 0 to `top`; nil without a density.
    public func raster(lut: [UInt8], top: Double? = nil, side: Int = 512) -> SphereRaster? {
        guard let density, lut.count >= 8 else { return nil }
        let scale = max(top ?? density.peak, .leastNormalMagnitude)
        let last = lut.count / 4 - 1
        return SphereRaster(region, side: side) { directions in
            directions.map { direction in
                let place = min(max(density.value(at: direction) / scale, 0), 1) * Double(last)
                let low = Int(place), high = min(low + 1, last), share = place - Double(low)
                func entry(_ i: Int) -> SIMD3<Double> { SIMD3(Double(lut[4 * i]), Double(lut[4 * i + 1]), Double(lut[4 * i + 2])) }
                return (entry(low) * (1 - share) + entry(high) * share) / 255
            }
        }
    }

    /// A contour of the density, ready to stroke.
    struct ContourLine: Sendable {
        var path: [SIMD2<Double>]
        var isDark: Bool
        /// The line of 1 × random, between more and less than no texture.
        var isRandom: Bool
    }

    /// The picture and, where wanted, the contours of the density on a scale from 0 to `top`: the slow part of drawing, done off the main actor.
    func drawn(lut: [UInt8], top: Double, contours: Bool, side: Int = 720) -> (raster: SphereRaster?, lines: [ContourLine]) {
        guard let density, top > 0 else { return (nil, []) }
        let levels = contours ? DensityField.levels(peak: top) : []
        let lines = zip(levels, density.contours(levels, in: region)).flatMap { level, lines in
            lines.map { ContourLine(path: $0, isDark: DensityField.inkIsDark(at: level, top: top, lut: lut), isRandom: level == 1) }
        }
        return (raster(lut: lut, top: top, side: side), lines)
    }

    /// One top for the colour scale of several figures, so the same colour is the same density in all of them.
    public static func sharedPeak(_ figures: [OrientationFigure]) -> Double {
        figures.compactMap(\.density?.peak).max() ?? 0
    }

    // MARK: Words

    /// What lies at a place of the figure: "tilt 32° from Z, azimuth 118°" or "[213]", with the density; nil outside.
    public func reading(at place: SIMD2<Double>, locale: Locale = .autoupdatingCurrent) -> Reading? {
        guard let direction = region.direction(at: place) else { return nil }
        let value = density?.value(at: direction)
        func degrees(_ radians: Double) -> String { (radians * 180 / .pi).formatted(.number.precision(.fractionLength(0)).locale(locale)) + "°" }
        // -0.4° is read as 0°, 359.6° too.
        let turn = (Vector3.azimuth(direction) * 180 / .pi).rounded().truncatingRemainder(dividingBy: 360) * .pi / 180
        let angles = "tilt \(degrees(Vector3.polar(direction))), azimuth \(degrees(turn))"
        let density = value.map { $0.formatted(.number.precision(.fractionLength($0 < 10 ? 2 : 1)).locale(locale)) + " × random" }
        guard kind == .inversePole, let lattice else { return Reading(place: angles, spokenPlace: angles, density: density) }
        let indices = MillerText.indices(of: crystal.turn * direction, lattice: lattice, fourIndices: crystal.takesFourIndices)
        return Reading(place: MillerText.text(indices), spokenPlace: MillerText.spoken(indices), density: density)
    }

    /// The strongest place. It is known to a bin only, so in an inverse pole figure it is named by the simplest direction in that bin, not by
    /// the bin's middle, which for a cube texture would read [109].
    private var strongest: Reading? {
        guard let density, let direction = density.peakDirection, var reading = reading(at: SphereRegion.place(of: direction)) else { return nil }
        guard kind == .inversePole, let lattice else { return reading }
        let own = crystal.turn * direction
        for highest in 1...9 {
            let indices = MillerText.indices(of: own, lattice: lattice, fourIndices: crystal.takesFourIndices, maxIndex: highest)
            guard let named = MillerText.direction(of: indices, lattice: lattice) else { continue }
            if Vector3.angle(named, own) <= density.peakReach {
                reading.place = MillerText.text(indices)
                reading.spokenPlace = MillerText.spoken(indices)
                break
            }
        }
        return reading
    }

    public struct Reading: Sendable, Equatable {
        public var place: String
        public var spokenPlace: String
        /// "2.41 × random"; nil on a figure of points.
        public var density: String?

        /// "[213]  ·  2.41 × random".
        public var text: String { density.map { place + "  ·  " + $0 } ?? place }

        /// For VoiceOver: "2 1 3, 2.41 times random".
        public var spoken: String { density.map { spokenPlace + ", " + $0.replacingOccurrences(of: "×", with: "times") } ?? spokenPlace }
    }

    /// The figure in one line while nothing is probed: "strongest 4.2 × random at [111]", or how many orientations the points show.
    public var summary: String {
        guard let density else { return pointCaption }
        return strongest.map { "strongest \(density.peak.formatted(.number.precision(.fractionLength(1)))) × random at \($0.place)" } ?? "no orientations"
    }

    /// The same for VoiceOver.
    public var spokenSummary: String {
        guard let density else { return pointCaption }
        return strongest.map { "strongest \(density.peak.formatted(.number.precision(.fractionLength(1)))) times random at \($0.spokenPlace)" } ?? "no orientations"
    }

    /// What several density figures of one scale stand for: "300 orientations, smoothed by 5°, contours at 1, 2, 4, 8 × random"; nil without a
    /// density.
    public static func caption(_ figures: [OrientationFigure], contours: Bool) -> String? {
        guard let figure = figures.first(where: { $0.density != nil }), let smoothing = figure.smoothing else { return nil }
        var parts = ["\(figure.totalOrientations.formatted()) orientation\(figure.totalOrientations == 1 ? "" : "s")", "smoothed by \(smoothing.formatted())°"]
        let levels = DensityField.levels(peak: sharedPeak(figures))
        if contours, !levels.isEmpty { parts.append("contours at \(levels.map { $0.formatted() }.joined(separator: ", ")) × random") }
        return parts.joined(separator: ", ")
    }

    /// The warning that belongs under figures with much of their density in the middle, where orix's smoothing thins it out; nil without any.
    public static func centreNote(_ figures: [OrientationFigure]) -> String? {
        let middles = Set(figures.filter { $0.density?.isThinnedInTheMiddle == true }.map { figure in
            figure.kind == .pole ? "the centre of the pole figures" : figure.crystal.nameOfTheMiddle
        }).sorted()
        guard !middles.isEmpty else { return nil }
        return "Within about 10° of \(middles.joined(separator: " and ")) the densities read too low, for a sharp texture up to five times."
    }

    /// "1,200 orientations", or "1,000 of 262,144 orientations" when only a sample is drawn.
    public var pointCaption: String {
        shownOrientations < totalOrientations ? "\(shownOrientations.formatted()) of \(totalOrientations.formatted()) orientations"
            : "\(totalOrientations.formatted()) orientation\(totalOrientations == 1 ? "" : "s")"
    }
}
