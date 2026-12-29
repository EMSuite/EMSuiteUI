// Pinned regions of the EDX room: a region kept under a name, and the CSV that lists them. The numbers in a row are the kit's: the
// region's summed spectrum, `ElementWindows.netCounts` on it, and (when the maps' factors are complete) `EDXQuantification.quantify`
// on those net counts; this file chooses the inputs and writes the text. The CSV also reads back (`parse`), so a pin set survives a
// round trip through a file.
import Foundation
import SpectroCore
import SpectroEDX

/// A colour a person picked for a region or line, as sRGB numbers 0...1. nil on the pin means "the palette's colour for its number" (the app's).
public nonisolated struct EDXPinColor: Codable, Equatable, Sendable {
    public var red: Double, green: Double, blue: Double
    public init(red: Double, green: Double, blue: Double) { self.red = red; self.green = green; self.blue = blue }
}

public nonisolated struct EDXPin: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var region: EDXRegion
    /// The running count of pins made in this image (1 for the first); the palette colour and the default name follow it. 0 for a pin read from a CSV.
    public var number: Int
    public var color: EDXPinColor?
    /// Hidden pins keep their place in the list and the table but are not drawn on the maps or the spectrum.
    public var isVisible: Bool
    public init(id: UUID = UUID(), name: String, region: EDXRegion, number: Int = 0, color: EDXPinColor? = nil, isVisible: Bool = true) {
        self.id = id; self.name = name; self.region = region; self.number = number; self.color = color; self.isVisible = isVisible
    }
}

public nonisolated enum EDXPins {

    /// One pin's row: its pixels, the counts in its spectrum, the net counts of the picked elements' windows and, when the factors
    /// allow it, their composition.
    public struct Row: Equatable, Sendable {
        public var pin: EDXPin
        public var pixels: Int
        public var counts: UInt64
        public var elements: [String]
        public var net: [Double?]
        public var weightPercent: [Double]?
        public var atomicPercent: [Double]?
        /// What the room's own fit gives for this region, as the results show it for the selected one; nil until it has run, and before Quantify.
        package var fitted: Fitted?
        public init(pin: EDXPin, pixels: Int, counts: UInt64, elements: [String], net: [Double?], weightPercent: [Double]?, atomicPercent: [Double]?) {
            self.pin = pin; self.pixels = pixels; self.counts = counts; self.elements = elements; self.net = net
            self.weightPercent = weightPercent; self.atomicPercent = atomicPercent
        }
    }

    /// A region's fitted numbers, one per element of its row; nil where the fit gave none.
    package struct Fitted: Equatable, Sendable {
        package var net: [Double?]
        package var atomicPercent: [Double?]
        package var weightPercent: [Double?]
        package init(net: [Double?], atomicPercent: [Double?], weightPercent: [Double?]? = nil) {
            self.net = net; self.atomicPercent = atomicPercent; self.weightPercent = weightPercent ?? net.map { _ in nil }
        }

        package init(_ fit: PooledQuantification, elements: [String]) {
            let rows = elements.map { symbol in fit.rows.first { $0.element == symbol && $0.failure == nil } }
            net = rows.map { $0?.net }
            atomicPercent = rows.map { $0?.atomicPercent }
            weightPercent = rows.map { $0?.weightPercent }
        }
    }

    /// The rows for `pins`: spectra summed (cached by region), windows of the quantified `symbols` read in each, and the composition
    /// from `setup` where it applies. `setup.elements` must be `symbols` in order, or nil. `beamEnergyKeV`: the one the method uses (the typed
    /// value); nil, the file's.
    public static func rows(pins: [EDXPin], source: any SpectrumImageSource, symbols: [String], setup: EDXQuantificationSetup?,
                             cache: EDXComputeCache, beamEnergyKeV: Double? = nil) -> [Row] {
        let windows = ElementWindows.build(picks: symbols.map { ElementWindows.Pick(symbol: $0) }, axis: source.energyAxis,
                                           beamEnergyKeV: beamEnergyKeV ?? source.metadata.beamEnergyKeV)
        return pins.map { pin in
            let spectrum = EDXCompute.spectrum(source: source, region: pin.region, cache: cache)
            let counts = ElementWindows.netCounts(spectrum: spectrum, windows: windows)
            let net: [Double?] = symbols.map { s in
                let parts = windows.indices.filter { windows[$0].element == s }.compactMap { counts[$0]?.net }
                return parts.isEmpty ? nil : parts.reduce(0, +)
            }
            var wt: [Double]?, at: [Double]?
            if let setup, net.allSatisfy({ $0 != nil }), let q = try? EDXQuantification.quantify(intensities: net.map { $0! }, setup: setup) {
                wt = q.weightPercent; at = q.atomicPercent
            }
            return Row(pin: pin, pixels: pin.region.pixelCount(nx: source.nx, ny: source.ny), counts: spectrum.reduce(0, &+),
                       elements: symbols, net: net, weightPercent: wt, atomicPercent: at)
        }
    }

    // MARK: CSV

    public static func geometry(_ r: EDXRegion) -> String {
        switch r {
        case .wholeMap: ""
        case .rectangle(let p), .ellipse(let p): "\(p.x0) \(p.y0) \(p.x1) \(p.y1)"
        case .polygon(let v): v.map { "\(g($0.x)) \(g($0.y))" }.joined(separator: ";")
        case .pool(let p): p.kind
        }
    }

    private static func g(_ v: Double) -> String { String(format: "%.10g", v) }

    public static func csv(rows: [Row], fileName: String, title: String) -> String {
        let elements = rows.first?.elements ?? []
        let isFitted = rows.contains { $0.fitted != nil }
        var out = ["# \(title), file: \(fileName)",
                   "# net_<El>: net counts of the element's line window in the pin's summed spectrum; wt_ and at_: Cliff-Lorimer / zeta / cross-section composition of those nets with the maps' factors; empty when the factors are not complete"]
        if isFitted {
            out.append("# fit_net_, fit_wt_ and fit_at_<El>: the numbers of the region's own fit, which the room shows (its k-factors and absorption correction are in the results' export); empty where that fit gave none")
        }
        var header = ["name", "shape", "geometry", "pixels", "counts"]
        for kind in ["net", "wt", "at"] + (isFitted ? ["fit_net", "fit_wt", "fit_at"] : []) { header += elements.map { "\(kind)_\($0)" } }
        out.append(header.joined(separator: ","))
        for r in rows {
            var cells = [quote(r.pin.name), r.pin.region.shapeName, quote(geometry(r.pin.region)), "\(r.pixels)", "\(r.counts)"]
            cells += r.net.map { $0.map { String(format: "%.6g", $0) } ?? "" }
            cells += elements.indices.map { i in r.weightPercent.map { String(format: "%.6g", $0[i]) } ?? "" }
            cells += elements.indices.map { i in r.atomicPercent.map { String(format: "%.6g", $0[i]) } ?? "" }
            if isFitted {
                for column in [r.fitted?.net, r.fitted?.weightPercent, r.fitted?.atomicPercent] {
                    cells += elements.indices.map { i in (column?[i]).map { String(format: "%.6g", $0) } ?? "" }
                }
            }
            out.append(cells.joined(separator: ","))
        }
        return out.joined(separator: "\n") + "\n"
    }

    private static func quote(_ s: String) -> String {
        s.unicodeScalars.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }

    /// The pins a `csv` file lists: name, shape and geometry (the numbers are recomputed from the image, not read back). nil for a file
    /// that is not this CSV; a row whose shape or geometry does not parse is skipped. Records end at LF, CRLF or CR outside quotes (a file
    /// saved on Windows), and a quoted name keeps a line break inside it (#96).
    package static func parse(_ text: String) -> [EDXPin]? {
        let rows = records(text).filter { !($0.raw.hasPrefix("#")) && !$0.cells.allSatisfy(\.isEmpty) }
        guard let header = rows.first, header.cells.prefix(5) == ["name", "shape", "geometry", "pixels", "counts"] else { return nil }
        return rows.dropFirst().compactMap { row in
            let cells = row.cells
            guard cells.count >= 3, let region = region(shape: cells[1], geometry: cells[2]) else { return nil }
            return EDXPin(name: cells[0], region: region)
        }
    }

    private static func region(shape: String, geometry: String) -> EDXRegion? {
        switch shape {
        case "whole": return .wholeMap
        case "rectangle", "ellipse":
            let n = geometry.split(separator: " ").compactMap { Int($0) }
            guard n.count == 4 else { return nil }
            let r = PixelRect(x0: n[0], y0: n[1], x1: n[2], y1: n[3])
            return shape == "rectangle" ? .rectangle(r) : .ellipse(r)
        case "polygon":
            let pts = geometry.split(separator: ";").compactMap { pair -> PixelPoint? in
                let v = pair.split(separator: " ").compactMap { Double($0) }
                return v.count == 2 ? PixelPoint(x: v[0], y: v[1]) : nil
            }
            return pts.isEmpty ? nil : .polygon(pts)
        default: return nil
        }
    }

    /// The CSV's records, each as its cells and the text it started with (a comment starts with "#"), honouring double quotes. Read by
    /// Unicode scalar: as `Character`s, CRLF is one character that equals neither "\r" nor "\n". Only LF, CRLF and CR end a record, as
    /// a text file's lines end; a line break inside quotes is the cell's, written as LF.
    package static func records(_ text: String) -> [(cells: [String], raw: String)] {
        var out: [(cells: [String], raw: String)] = []
        var cells: [String] = [], cell = String.UnicodeScalarView(), raw = String.UnicodeScalarView()
        var quoted = false, afterCR = false
        var it = text.unicodeScalars.makeIterator()
        var pending: Unicode.Scalar?
        func endRecord() {
            cells.append(String(cell))
            out.append((cells, String(raw)))
            cells = []; cell = .init(); raw = .init()
        }
        while let c = pending ?? it.next() {
            pending = nil
            if afterCR { afterCR = false; if c == "\n" { continue } }
            if quoted {
                raw.append(c)
                if c == "\"" {
                    if let n = it.next() {
                        if n == "\"" { cell.append("\""); raw.append(n) } else { quoted = false; pending = n }
                    } else { quoted = false }
                } else if c == "\r" {
                    cell.append("\n"); afterCR = true
                } else { cell.append(c) }
            } else if c == "\n" || c == "\r" {
                endRecord()
                afterCR = c == "\r"
            } else {
                raw.append(c)
                if c == "\"" { quoted = true } else if c == "," { cells.append(String(cell)); cell = .init() } else { cell.append(c) }
            }
        }
        if !cell.isEmpty || !cells.isEmpty || !raw.isEmpty { endRecord() }
        return out
    }
}
