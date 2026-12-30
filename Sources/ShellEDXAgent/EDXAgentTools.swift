//
//  EDXAgentTools.swift
//  Role: The agent door's tools for the shared EDS room (mac4DSTEM#254), written once here and registered by both apps: read the
//        room (file, picked elements, region, kept regions, window counts, the quantification table), pick elements, choose the
//        region (a rectangle, an ellipse or a polygon, as drawn on a map), keep it as a pin, draw a line, run Auto ID and Quantify,
//        and stop. Each app says how a window reaches its `EDXSession` (`session`).
//
//  The tools only call what the room's own controls call (`toggle`, `setRole`, `drawRectangle`, `drawEllipse` and `drawPolygon` as a
//  drawing on a map does, `pinRegion` as Pin Region does, `drawLine` as the Line tool does, so a drawn region is kept as the next numbered region as the person's is, `selectPin`, `runAutoID`, `quantify`, `stop`), so an
//  agent's run is the person's run. The numbers are SpectroKit's; the table is the room's results CSV.
//

import Foundation
import ShellAgentDoor
import ShellEDXModel
import SpectroEDX

public enum EDXAgentTools {

    /// The room's tools. `session` finds a window's EDS session (nil: the window has none).
    public static func tools(session: @escaping (AnyObject) -> EDXSession?) -> [AgentTool] {
        func room(_ call: AgentToolCall) -> Result<EDXSession, Refusal> {
            guard let state = call.window?.state, let found = session(state) else {
                return .failure(Refusal(status: 404, message: "This window has no EDS room."))
            }
            guard found.hasImage else {
                return .failure(Refusal(status: 404, message: "No spectrum image is open in the EDS room; open one first."))
            }
            return .success(found)
        }
        return [
            AgentTool(name: "get_eds", title: "EDS room",
                      summary: "What the EDS room holds: the file, the picked elements and their roles, the selected region, the kept "
                          + "regions with their pixels, counts, net counts, at% and wt% (numbers_from: line_windows, or once Quantify has run each region's own fit), the fit's settings (method), each line window's net counts with σ, Auto ID's suggestions, and once Quantify has run the "
                          + "results table (the room's CSV: k-factors, wt% and at% with their uncertainties), the picked elements it has no row for with "
                          + "the reason (not_quantified), or why the fit failed.",
                      input: .window) { call in
                switch room(call) {
                case .failure(let refusal): return refusal.output
                case .success(let s): return .json(summary(of: s))
                }
            },
            AgentTool(name: "set_eds", title: "EDS room settings",
                      summary: "Picks elements and the region, as the periodic table and the map do; only what is given changes. add and "
                          + "remove take element symbols (comma-separated); fit_only and quantify set an element's role. region: whole "
                          + "(the whole map), rectangle or ellipse (x0, y0, x1, y1 in scan pixels, ends exclusive), polygon (vertices), "
                          + "or pin (a kept region, by name). keep keeps the selected region as Pin Region does (named by name, or "
                          + "the next \"Region n\"); line draws a line profile as the Line tool does. The rest are the Quantification and Fitting settings; "
                          + "get_eds states them under method. Every argument is checked before anything changes: a refused call changes nothing. Once Quantify has run, the fit follows every change. Wait until get_eds says not busy.",
                      input: .window,
                      parameters: [
                          AgentParameter("add", .text, summary: "Elements to pick, e.g. \"Fe, Ni\" (role quantify)."),
                          AgentParameter("remove", .text, summary: "Elements to take out."),
                          AgentParameter("fit_only", .text, summary: "Picked elements to fit but not quantify."),
                          AgentParameter("quantify", .text, summary: "Picked elements to quantify."),
                          AgentParameter("region", .choice(["whole", "rectangle", "ellipse", "polygon", "pin"]),
                                         summary: "The region the spectrum sums. A rectangle, ellipse or polygon is drawn as on the map, so it is also kept as a numbered region."),
                          AgentParameter("x0", .integer(0...1_000_000), summary: "Region: first column."),
                          AgentParameter("y0", .integer(0...1_000_000), summary: "Region: first row."),
                          AgentParameter("x1", .integer(1...1_000_000), summary: "Region: column after the last."),
                          AgentParameter("y1", .integer(1...1_000_000), summary: "Region: row after the last."),
                          AgentParameter("pin", .text, summary: "Region pin: the kept region's name."),
                          AgentParameter("vertices", .text,
                                         summary: "Region polygon: three or more x,y points in scan pixels (continuous, pixel i covers [i, i+1)), separated by ;, e.g. \"0,0; 4,0; 2,3\"."),
                          AgentParameter("keep", .boolean, summary: "Keeps the selected region (after any region change) as Pin Region does."),
                          AgentParameter("name", .text, summary: "Keep: the kept region's name (default the next \"Region n\")."),
                          AgentParameter("line", .text,
                                         summary: "Draws a line profile from x0,y0 to x1,y1 in scan pixels (continuous), e.g. \"0,0, 10,4\"; it is kept as the next \"Line n\" and selected."),
                      ] + methodParameters,
                      acts: true) { call in
                let s: EDXSession
                switch room(call) {
                case .failure(let refusal): return refusal.output
                case .success(let found): s = found
                }
                let a = call.arguments
                func symbols(_ key: String) -> [String] {
                    (a[key] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                }
                // Every check runs before the first change (#230): a refused call leaves the picks, roles, region, kept regions and lines as they were.
                let unknown = (symbols("add") + symbols("remove") + symbols("fit_only") + symbols("quantify"))
                    .filter { EDXElements.z(of: $0) == nil }
                guard unknown.isEmpty else {
                    return .refusal(status: 400, message: "Not element symbols: \(unknown.joined(separator: ", ")).")
                }
                for symbol in symbols("add") {
                    if let reason = EDXElements.unavailableReason(symbol: symbol) {
                        return .refusal(status: 409, message: "\(symbol): \(reason)")
                    }
                }
                // The picks as they will be: taken out first, so "remove all, add these" in one call ends with these.
                let removed = Set(symbols("remove"))
                let willBePicked = Set(s.picks.map(\.symbol)).subtracting(removed).union(symbols("add"))
                for symbol in symbols("fit_only") + symbols("quantify") where !willBePicked.contains(symbol) {
                    return .refusal(status: 409, message: "\(symbol) is not picked; add it first.")
                }
                enum RegionChange { case whole, pin(EDXPin), polygon([PixelPoint]), rectangle(PixelRect), ellipse(PixelRect) }
                var regionChange: RegionChange?
                if let region = a["region"] {
                    if region != "whole", region != "pin", s.isSingleSpectrum {
                        return .refusal(status: 409, message: "This file is one spectrum: it has no map to draw a region on.")
                    }
                    switch region {
                    case "whole": regionChange = .whole
                    case "pin":
                        guard let name = a["pin"], let pin = s.pins.first(where: { $0.name == name }) else {
                            return .refusal(status: 404, message: "No kept region \(a["pin"] ?? ""); the room keeps "
                                + (s.pins.isEmpty ? "none." : s.pins.map(\.name).joined(separator: ", ") + "."))
                        }
                        regionChange = .pin(pin)
                    case "polygon":
                        guard let vertices = points(a["vertices"]), vertices.count >= 3 else {
                            return .refusal(status: 400, message: "A polygon needs three or more x,y vertices, separated by ;.")
                        }
                        // The mask is worked out on the main actor, vertices × pixels: a drawn outline has tens of vertices.
                        guard vertices.count <= maximumPolygonVertices else {
                            return .refusal(status: 400, message: "A polygon takes at most \(maximumPolygonVertices) vertices; "
                                + "this one has \(vertices.count).")
                        }
                        guard s.holdsPixels(.polygon(vertices)) else {
                            return .refusal(status: 409, message: "That polygon holds no pixel of the scan.")
                        }
                        regionChange = .polygon(vertices)
                    default:
                        guard let x0 = a["x0"].flatMap(Int.init), let y0 = a["y0"].flatMap(Int.init),
                              let x1 = a["x1"].flatMap(Int.init), let y1 = a["y1"].flatMap(Int.init), x1 > x0, y1 > y0 else {
                            return .refusal(status: 400, message: "A rectangle or ellipse needs x0 < x1 and y0 < y1.")
                        }
                        let rect = PixelRect(x0: x0, y0: y0, x1: x1, y1: y1)
                        guard s.holdsPixels(.rectangle(rect)) else {
                            return .refusal(status: 409, message: "That \(region) holds no pixel of the scan.")
                        }
                        regionChange = region == "rectangle" ? .rectangle(rect) : .ellipse(rect)
                    }
                }
                var lineEnds: [PixelPoint]?
                if let text = a["line"] {
                    guard !s.isSingleSpectrum else {
                        return .refusal(status: 409, message: "This file is one spectrum: it has no map to draw a line on.")
                    }
                    guard let ends = points(text.replacingOccurrences(of: ";", with: ",")), ends.count == 2 else {
                        return .refusal(status: 400, message: "A line needs its two ends, x0,y0, x1,y1.")
                    }
                    guard s.lineIsLongEnough(from: ends[0], to: ends[1]) else {
                        return .refusal(status: 409, message: "That line is shorter than a pixel inside the scan.")
                    }
                    lineEnds = ends
                }
                let methodChange: MethodChange
                switch MethodChange.read(a, in: s) {
                case .failure(let refusal): return refusal.output
                case .success(let read): methodChange = read
                }

                // Every check passed: the changes, in the order the room's controls make them.
                for symbol in symbols("remove") where s.picks.contains(where: { $0.symbol == symbol }) { s.toggle(symbol) }
                for symbol in symbols("add") where !s.picks.contains(where: { $0.symbol == symbol }) { s.toggle(symbol) }
                for (key, role) in [("fit_only", EDXRole.fitOnly), ("quantify", .quantify)] {
                    for symbol in symbols(key) { s.setRole(role, of: symbol) }
                }
                s.changeMethod(background: methodChange.background, methodChange.apply)
                switch regionChange {
                case .whole: s.selectWholeMap()
                case .pin(let pin): s.selectPin(pin.id)
                case .polygon(let vertices): s.drawPolygon(vertices)
                case .rectangle(let rect): s.drawRectangle(rect)
                case .ellipse(let rect): s.drawEllipse(rect)
                case nil: break
                }
                if a["keep"] == "true" {
                    // A region drawn above is kept already, as "Region n" (a drawing on the map is): keep's name names that pin (#230).
                    if let pin = s.selectedPin, let name = a["name"] {
                        s.renamePin(pin.id, to: name)
                    } else {
                        s.pinRegion(named: a["name"])
                    }
                }
                if let ends = lineEnds { s.drawLine(from: ends[0], to: ends[1]) }
                return .json(summary(of: s))
            },
            AgentTool(name: "run_eds", title: "EDS room action",
                      summary: "auto_id finds the elements in the region's spectrum (as Auto ID does), quantify fits and quantifies the "
                          + "picked elements (as Quantify does; from then on the fit follows every change), stop ends what runs. It "
                          + "answers at once; get_eds says busy until done, then holds the table.",
                      input: .window,
                      parameters: [AgentParameter("action", .choice(["auto_id", "quantify", "stop"]), summary: "What to run.",
                                                  required: true)],
                      acts: true) { call in
                let s: EDXSession
                switch room(call) {
                case .failure(let refusal): return refusal.output
                case .success(let found): s = found
                }
                switch call.arguments["action"] {
                case "auto_id":
                    guard s.runAutoID(explicit: true) != nil else {
                        if case .failed(let reason) = s.autoID { return .refusal(status: 409, message: reason) }
                        return .refusal(status: 409, message: "Auto ID cannot run now; wait until get_eds says not busy.")
                    }
                case "quantify":
                    if let blocker = s.quantifyBlocker { return .refusal(status: 409, message: blocker) }
                    guard s.quantify() != nil else { return .refusal(status: 409, message: "Quantify cannot run now.") }
                default:
                    s.stop()
                }
                return .json(["started": call.arguments["action"] ?? "", "busy": s.isBusy])
            },
        ]
    }

    /// "x,y; x,y; …" (or "x,y, x,y" when every number is a comma apart): the points, or nil when a number does not read or one is odd.
    static let maximumPolygonVertices = 1000

    static func points(_ text: String?) -> [PixelPoint]? {
        guard let text else { return nil }
        let numbers = text.split(whereSeparator: { $0 == "," || $0 == ";" }).map { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard !numbers.isEmpty, numbers.count.isMultiple(of: 2), numbers.allSatisfy({ $0?.isFinite == true }) else { return nil }
        let values = numbers.compactMap { $0 }
        return stride(from: 0, to: values.count, by: 2).map { PixelPoint(x: values[$0], y: values[$0 + 1]) }
    }

    struct Refusal: Error {
        let status: Int
        let message: String
        var output: AgentToolOutput { .refusal(status: status, message: message) }
    }

    /// The room as an agent reads it.
    static func summary(of s: EDXSession) -> [String: Any] {
        var out: [String: Any] = [
            "file": s.fileName,
            "single_spectrum": s.isSingleSpectrum,
            "busy": s.isBusy,
            "picks": s.picks.map { ["symbol": $0.symbol, "role": $0.role == .quantify ? "quantify" : "fit_only"] },
            "region": s.regionName,
            "region_pixels": s.regionPixels,
            "total_counts": Int(clamping: s.totalCounts),
            "kept_regions": s.pins.map(\.name),
            "region_rows": s.pinRows.map { regionRow($0, hasFit: s.fit != nil) },
            "lines": s.lines.map(\.name),
            "windows": s.windowRows.map { row -> [String: Any] in
                var line: [String: Any] = ["symbol": row.symbol, "line": row.line, "net": finite(row.net), "sigma": finite(row.sigma)]
                if let note = row.note { line["note"] = note }
                if let failure = row.failure { line["failure"] = failure }
                return line
            },
        ]
        // A new selection is summed a moment later, or not at all after a Stop: the numbers are then still those of the region before.
        if s.resultsName != s.regionName { out["numbers_are_of_region"] = s.resultsName }
        if let beam = s.beamEnergy { out["beam_energy_kev"] = beam }
        out["method"] = methodSummary(s)
        if let blocker = s.quantifyBlocker { out["quantify_blocker"] = blocker }
        switch s.autoID {
        case .done(let outcome):
            out["auto_id"] = ["region": outcome.region,
                              "suggestions": outcome.suggestions.map { ["symbol": $0.symbol, "reason": $0.reason] },
                              "uncorroborated": outcome.uncorroborated,
                              "also_possible": s.alsoPossible.map { ["symbol": $0.symbol, "reason": $0.reason] }] as [String: Any]
        case .failed(let reason): out["auto_id"] = ["failed": reason]
        case .running: out["auto_id"] = "running"
        case .idle: break
        }
        if let csv = s.resultsCSV { out["results_csv"] = csv }
        // The picked elements the table has no row for, each with the reason, as the line under the room's table.
        let left = s.notQuantified
        if !left.isEmpty { out["not_quantified"] = left.map { ["symbol": $0.symbol, "reason": $0.reason] } }
        if let why = s.intensitiesOnly { out["intensities_only"] = why }
        if let failure = s.fitFailure { out["fit_failure"] = failure }
        return out
    }

    /// A kept region as the room's table shows it; "fitting" while its fit is still to come.
    private static func regionRow(_ row: EDXPins.Row, hasFit: Bool) -> [String: Any] {
        var out: [String: Any] = ["name": row.pin.name, "pixels": row.pixels, "counts": Int(clamping: row.counts)]
        func byElement(_ values: [Double?]) -> [String: Any] {
            var out: [String: Any] = [:]
            for (symbol, value) in zip(row.elements, values) { out[symbol] = finite(value ?? .nan) }
            return out
        }
        if let fitted = row.fitted, hasFit {
            out["numbers_from"] = "fit"
            out["net"] = byElement(fitted.net); out["at_percent"] = byElement(fitted.atomicPercent); out["wt_percent"] = byElement(fitted.weightPercent)
        } else if hasFit {
            out["fitting"] = true
        } else {
            out["numbers_from"] = "line_windows"
            out["net"] = byElement(row.net)
            if let at = row.atomicPercent { out["at_percent"] = byElement(at) }
            if let wt = row.weightPercent { out["wt_percent"] = byElement(wt) }
        }
        return out
    }

    private static func finite(_ x: Double) -> Any { x.isFinite ? x : NSNull() }
}
