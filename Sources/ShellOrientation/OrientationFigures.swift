//
//  OrientationFigures.swift
//  Role: pole figures or inverse pole figures side by side, as many across as the width allows, on one colour scale that stands on the
//        ground under them. Under each its line: the strongest place, or what the probe reads. A room that links them to its map holds the
//        probe and the radius of the circle round it, asks the figure which map points lie inside, and hands in the poles of a touched point.
//

import Foundation
import ShellMetal
import SwiftUI

public struct OrientationFigures: View {
    private let figures: [OrientationFigure]
    private let colormap: ColormapKind
    private let showsContours: Bool

    private let radius: Binding<Double>?
    private let marks: [OrientationFigure.ID: [SIMD3<Double>]]
    private let held: Binding<OrientationProbe?>?

    /// The probe where no caller holds it.
    @State private var own: OrientationProbe?

    /// - Parameters:
    ///   - probe: The probe, on one figure at a time, so there is one reading to look for; nil where the view keeps it to itself.
    ///   - radius: The radius in degrees (`OrientationFigure.ringRange`) of a circle round the probe, which the person can widen; the points of
    ///     the map in it are `OrientationFigure.mapPoints(within:of:)`. Nil for a probe that only reads.
    ///   - marks: Directions to mark on the figures, by figure: `OrientationFigure.poles(ofMapPoint:)` of a touched point.
    public init(_ figures: [OrientationFigure], colormap: ColormapKind = .inferno, showsContours: Bool = true, probe: Binding<OrientationProbe?>? = nil,
                radius: Binding<Double>? = nil, marks: [OrientationFigure.ID: [SIMD3<Double>]] = [:]) {
        self.figures = figures
        self.colormap = colormap
        self.showsContours = showsContours
        held = probe
        self.radius = radius
        self.marks = marks
    }

    public var body: some View {
        let top = OrientationFigure.sharedPeak(figures)
        VStack(alignment: .leading, spacing: 20) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 460), spacing: 28, alignment: .top)], alignment: .leading, spacing: 28) {
                ForEach(figures) { figure in
                    OrientationFigurePanel(figure: figure, top: top, colormap: colormap, showsContours: showsContours, probe: probe(of: figure), radius: radius,
                                           marks: (marks[figure.id] ?? []).compactMap(figure.place(of:)))
                }
            }
            if top > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    DensityBar(top: top, colormap: colormap)
                    if let line = OrientationFigure.caption(figures, contours: showsContours) {
                        Text(line).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func probe(of figure: OrientationFigure) -> Binding<SIMD2<Double>?> {
        let probe = held ?? $own
        return Binding {
            probe.wrappedValue.flatMap { $0.figure == figure.id ? figure.place(of: $0.direction) : nil }
        } set: { place in
            if let direction = place.flatMap(figure.direction(at:)) {
                probe.wrappedValue = OrientationProbe(figure: figure.id, direction: direction)
            } else if probe.wrappedValue?.figure == figure.id {
                probe.wrappedValue = nil
            }
        }
    }
}

// MARK: - One figure

struct OrientationFigurePanel: View {
    let figure: OrientationFigure
    let top: Double
    let colormap: ColormapKind
    let showsContours: Bool
    @Binding var probe: SIMD2<Double>?
    let radius: Binding<Double>?
    let marks: [SIMD2<Double>]

    @State private var drawing: SphereDrawing
    /// The region the drawing fills: after a change of phase the old picture is not stretched into the new outline.
    @State private var drawn: SphereRegion
    @State private var pointer: SIMD2<Double>?

    /// `drawing` is what stands there until the figure is drawn; a snapshot test hands in the finished one.
    init(figure: OrientationFigure, top: Double, colormap: ColormapKind, showsContours: Bool, probe: Binding<SIMD2<Double>?>,
         radius: Binding<Double>? = nil, marks: [SIMD2<Double>] = [], drawing: SphereDrawing = SphereDrawing()) {
        self.figure = figure
        self.top = top
        self.colormap = colormap
        self.showsContours = showsContours
        _probe = probe
        self.radius = radius
        self.marks = marks
        _drawing = State(initialValue: drawing)
        _drawn = State(initialValue: figure.region)
    }

    private struct Request: Equatable {
        var revision: UUID
        var top: Double
        var colormap: ColormapKind
        var showsContours: Bool
    }

    var body: some View {
        let reading = (pointer ?? probe).flatMap { figure.reading(at: $0) }
        let circle = radius.flatMap { radius in probe.map { figure.ring(round: $0, radius: radius.wrappedValue) } } ?? OrientationFigure.Ring()
        // Said while the pointer reads another place too: the hand that widens the circle has it over the figure.
        let size = probe == nil ? "" : radius.map { "  ·  circle \(OrientationFigure.ringRadius($0.wrappedValue).formatted())°" } ?? ""
        VStack(alignment: .leading, spacing: 8) {
            Text(figure.heading).font(.headline)
            SphereFigure(region: figure.region, drawing: drawn == figure.region ? drawing : SphereDrawing(), probe: $probe, pointer: $pointer, radius: radius,
                         circle: circle, marks: marks)
            Text(reading.map { $0.text + size } ?? figure.summary)
                .font(.callout.monospacedDigit())
                .foregroundStyle(reading == nil ? .secondary : .primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(figure.spokenTitle)
        .accessibilityValue(spoken)
        .accessibilityActions {
            if let peak = figure.density?.peakDirection {
                Button("Go to the strongest place") { probe = SphereRegion.place(of: peak) }
            }
        }
        .modifier(SphereSteps(region: figure.region, probe: $probe, canClear: probe != nil, radius: radius))
        .task(id: Request(revision: figure.revision, top: top, colormap: colormap, showsContours: showsContours)) {
            let made = await OrientationFigurePanel.draw(figure, lut: Colormaps.lutRGBA(colormap, count: 256), top: top, contours: showsContours)
            guard !Task.isCancelled else { return }
            drawing = SphereDrawing(raster: made.raster, lines: made.lines, points: figure.points)
            drawn = figure.region
        }
    }

    /// The probe's reading and its circle, or the summary; then the marks.
    private var spoken: String {
        let reading = probe.flatMap { figure.reading(at: $0) }.map { reading in
            reading.spoken + (radius.map { ", circle of \(OrientationFigure.ringRadius($0.wrappedValue).formatted()) degrees" } ?? "")
        }
        let marked = switch marks.count {
        case 0: ""
        case 1: figure.reading(at: marks[0]).map { ", the map point lies at \($0.spokenPlace)" } ?? ""
        default: ", \(marks.count) poles of the map point are marked"
        }
        return (reading ?? figure.spokenSummary) + marked
    }

    @concurrent private nonisolated static func draw(_ figure: OrientationFigure, lut: [UInt8], top: Double, contours: Bool) async
        -> (raster: SphereRaster?, lines: [OrientationFigure.ContourLine]) {
        figure.drawn(lut: lut, top: top, contours: contours)
    }
}

// MARK: - The scale

/// 0 to the strongest density, in multiples of a random distribution.
struct DensityBar: View {
    let top: Double
    let colormap: ColormapKind

    var body: some View {
        let lut = Colormaps.lutRGBA(colormap, count: 33)
        let colours = (0..<33).map { Color(.sRGB, red: Double(lut[4 * $0]) / 255, green: Double(lut[4 * $0 + 1]) / 255, blue: Double(lut[4 * $0 + 2]) / 255) }
        let end = top.formatted(.number.precision(.fractionLength(1)))
        HStack(spacing: 8) {
            Text("0")
            LinearGradient(colors: colours, startPoint: .leading, endPoint: .trailing)
                .frame(minWidth: 80, maxWidth: 220)
                .frame(height: 12)
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(.primary.opacity(0.35), lineWidth: 0.5) }
            Text("\(end) × random").lineLimit(1).fixedSize()
        }
        .font(.callout.monospacedDigit())
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Colour scale from 0 to \(end) times random")
    }
}
