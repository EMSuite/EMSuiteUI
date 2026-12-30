//
//  EDXPeakNamesTests.swift
//  The names a tap on the spectrum gives a peak: the element picked already first, the lines too near to tell apart said with it, and the
//  tap itself moved to the top of the peak it meant. Energies are SpectroKit's line table's.
//

import XCTest
import SpectroEDX
@testable import ShellEDXModel

nonisolated final class EDXPeakNamesTests: XCTestCase {

    private func names(_ energy: Double, picked: [String] = [], beam: Double? = 200) -> [String] {
        EDXPeakNames.names(at: energy, picked: picked, beam: beam).map(\.text)
    }

    func testAPeakIsNamedWithTheLinesTooNearToTellApart() throws {
        XCTAssertEqual(names(1.487).first, "Al Kα")
        let silicon = names(1.740)
        XCTAssertEqual(silicon.first, "Si Kα")
        XCTAssertTrue(silicon.contains("W Mα") || silicon.contains("Ta Mα"), "\(silicon)")
        XCTAssertLessThanOrEqual(silicon.count, 3)
        XCTAssertEqual(names(6.404).first, "Fe Kα")
        XCTAssertEqual(names(8.046).first, "Cu Kα")
        XCTAssertEqual(names(18.4), [], "between molybdenum and ruthenium there is no alpha line")
    }

    /// Mutation: the nearest line before the picked element's.
    func testAPickedElementComesFirst() throws {
        let tungsten = try XCTUnwrap(EDXPeakNames.names(at: 1.750, picked: ["W"], beam: 200).first)
        XCTAssertEqual(tungsten.symbol, "W")
        XCTAssertTrue(tungsten.isPicked)
        // Its weaker lines are named too; of an element nobody picked only the alpha line is.
        XCTAssertEqual(names(7.058, picked: ["Fe"]).first, "Fe Kβ")
        XCTAssertFalse(names(7.058).contains("Fe Kβ"))
    }

    func testLinesTheBeamCannotExciteAreLeftOut() {
        XCTAssertEqual(names(8.046, beam: 5), [])
        XCTAssertFalse(names(8.046, beam: 10).contains("Cu Kα"), "above half the beam's energy")
        XCTAssertEqual(names(8.046, picked: ["Cu"], beam: 10).first, "Cu Kα", "but a picked element's stay")
        XCTAssertEqual(names(0), [])
        XCTAssertEqual(names(.nan), [])
    }

    /// Two peaks as in the planted alloy, the larger beside the smaller: a tap near the smaller one stays with it.
    func testATapFindsThePeakItMeant() throws {
        func plot(_ noise: (Int) -> Double = { _ in 0 }) -> EDXPlot {
            EDXPlot(energyStart: 0, energyStep: 0.01, data: (0 ..< 400).map { i in
                func line(_ energy: Double, _ height: Double) -> Double { height * exp(-pow((Double(i) * 0.01 - energy) / 0.032, 2) / 2) }
                return (100 + line(1.25, 3000) + line(1.49, 40_000) + noise(i)).rounded()
            })
        }
        XCTAssertEqual(try XCTUnwrap(EDXPeakNames.peak(near: 1.30, reach: 0.4, in: plot())), 1.25, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(EDXPeakNames.peak(near: 1.55, reach: 0.4, in: plot())), 1.49, accuracy: 1e-9)
        XCTAssertNil(EDXPeakNames.peak(near: 2.8, reach: 0.4, in: plot()), "nothing but continuum")
        XCTAssertNil(EDXPeakNames.peak(near: 2.8, reach: 0.4, in: plot { $0.isMultiple(of: 7) ? 20 : 0 }), "two standard deviations are no peak")
        XCTAssertNil(EDXPeakNames.peak(near: 0.01, reach: 0.4, in: EDXPlot(energyStart: 0, energyStep: 0.01, data: [1, 2, 1])))
        XCTAssertNil(EDXPeakNames.peak(near: 9, reach: 0.1, in: plot()), "outside the spectrum")
        XCTAssertNil(EDXPeakNames.peak(near: 1, reach: 1, in: EDXPlot(energyStart: 0, energyStep: 0.01, data: [])))
    }
}
