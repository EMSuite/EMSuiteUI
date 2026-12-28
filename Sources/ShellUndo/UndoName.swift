import Foundation

// The words after "Undo" and "Redo" in the Edit menu, on the buttons and in the iPad's own undo messages. One window has one undo for
// all its rooms, so a name says which thing it was ("Move FFT Box"), not only what was done ("Move").

/// Something a person changes by hand. An app adds its own beside these.
public nonisolated struct UndoThing: Hashable, Sendable {
    /// In title case, as the menu writes it.
    public let one: String
    public let many: String

    public init(_ one: String, many: String? = nil) {
        self.one = one
        self.many = many ?? one + "s"
    }

    public static let mark = UndoThing("Mark")
    public static let distance = UndoThing("Distance")
    public static let angle = UndoThing("Angle")
    public static let profile = UndoThing("Profile")
    public static let spot = UndoThing("Spot")
    public static let ring = UndoThing("Ring")
    public static let fftBox = UndoThing("FFT Box", many: "FFT Boxes")
    public static let detector = UndoThing("Detector")
    public static let calibrationRing = UndoThing("Calibration Ring")
}

/// The name of a step, without "Undo" or "Redo": the system puts that before it.
public nonisolated struct UndoName: Hashable, Sendable {
    public let text: String

    /// A name of the app's own, in title case ("Set Scale").
    public init(_ text: String) { self.text = text }

    public static func add(_ thing: UndoThing) -> UndoName { UndoName("Add " + thing.one) }
    public static func move(_ thing: UndoThing) -> UndoName { UndoName("Move " + thing.one) }
    public static func change(_ thing: UndoThing) -> UndoName { UndoName("Change " + thing.one) }
    public static func clear(_ thing: UndoThing) -> UndoName { UndoName("Clear " + thing.one) }

    /// "Remove Spot", "Remove Spots", or "Remove All Spots" when more than one went and none is left.
    public static func remove(_ thing: UndoThing, count: Int = 1, of total: Int? = nil) -> UndoName {
        guard count > 1 else { return UndoName("Remove " + thing.one) }
        return UndoName((count == total ? "Remove All " : "Remove ") + thing.many)
    }

    /// What a drag did, told from the outline before and after it: "Resize FFT Box" when its size changed (a corner moves the middle too),
    /// "Rotate" when only its angle did, "Move" when it is the same shape elsewhere.
    public static func drag(_ thing: UndoThing, from: UndoOutline, to: UndoOutline) -> UndoName {
        if !UndoOutline.same(from.size, to.size) { return UndoName((from.isDrawn ? "Change " : "Resize ") + thing.one) }
        return !UndoOutline.same([from.angle], [to.angle]) ? UndoName("Rotate " + thing.one) : move(thing)
    }
}

/// Where a thing is and how large, in pixels of its picture: enough to tell a move from a resize.
public nonisolated struct UndoOutline: Equatable, Sendable {
    let position: [Double]
    let size: [Double]
    let angle: Double
    /// Made of points (a distance, an angle, a profile): one of them dragged is a change, not a resize.
    let isDrawn: Bool

    private init(position: [Double], size: [Double], angle: Double, isDrawn: Bool) {
        self.position = position
        self.size = size
        self.angle = angle
        self.isDrawn = isDrawn
    }

    /// A box by its corner and sides, turned by `angle` (radians).
    public static func box(x: Double, y: Double, width: Double, height: Double, angle: Double = 0) -> UndoOutline {
        UndoOutline(position: [x, y], size: [width, height], angle: angle, isDrawn: false)
    }

    /// A disk, or a ring with an inner and an outer radius.
    public static func circle(x: Double, y: Double, radii: Double...) -> UndoOutline {
        UndoOutline(position: [x, y], size: radii, angle: 0, isDrawn: false)
    }

    /// A mark by its points.
    public static func points(_ points: [(x: Double, y: Double)]) -> UndoOutline {
        guard let first = points.first else { return UndoOutline(position: [], size: [], angle: 0, isDrawn: true) }
        return UndoOutline(position: [first.x, first.y], size: points.dropFirst().flatMap { [$0.x - first.x, $0.y - first.y] },
                           angle: 0, isDrawn: true)
    }

    /// Equal to a millionth of a pixel or a radian: a mark moved as a whole keeps its shape but for the last bits of its sums.
    static func same(_ a: [Double], _ b: [Double]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) <= 1e-6 }
    }
}
