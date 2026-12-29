import XCTest
@testable import ShellControls

nonisolated final class UnitWordsTests: XCTestCase {
    private let en = Locale(identifier: "en_US"), de = Locale(identifier: "de_DE")

    /// Every unit 4DSTEM Studio stores with a result, as it stands behind a number and in the row "Values".
    func testTheStoredUnitsOfAResultAreWords() {
        for (stored, label, name) in [
            ("detector_px", "detector px", "detector pixels"), ("detector_px_scan_px", "detector px × scan px", "detector pixels × scan pixels"),
            ("log_intensity", "log intensity", "logarithm of the intensity"), ("normalized_intensity", "relative intensity", "relative intensity"),
            ("arbitrary_phase", "arb. units", "phase in arbitrary units"), ("dimensionless", "", "no unit"), ("boolean", "", "yes or no"),
            ("flag", "", "yes or no"), ("rgba", "", "colour"), ("group", "", "group number"), ("phase", "", "phase number"),
            ("cosine", "similarity", "similarity (cosine)"), ("inv_angstrom", "Å⁻¹", "Å⁻¹"), ("intensity", "intensity", "intensity"),
            ("strain", "strain", "strain"), ("rad", "rad", "rad"), ("mrad", "mrad", "mrad"), ("peaks", "peaks", "peaks"),
            ("reliability", "reliability", "reliability"), ("orientation", "orientation", "orientation"),
        ] {
            XCTAssertEqual(UnitWords(stored).label, label, stored)
            XCTAssertEqual(UnitWords(stored).name, name, stored)
            XCTAssertEqual(CodeNameCheck.findings(in: "\(UnitWords(stored).label) \(UnitWords(stored).name) \(UnitWords(stored).spoken)"), [], stored)
        }
    }

    func testOneLabelForEverySpellingInAFile() {
        for (spellings, label) in [(["1/nm", "nm^-1", "nm⁻¹", " 1/nm "], "nm⁻¹"), (["1/A", "A^-1", "Å⁻¹", "1/Å", "1/A\u{30A}"], "Å⁻¹"), (["1/um", "µm^-1"], "µm⁻¹"),
                                   (["um", "\u{B5}m", "\u{3BC}m", "micron"], "µm"), (["A", "Å", "angstrom", "Ångström"], "Å"), (["nm", "nanometers"], "nm"),
                                   (["px", "[pix]", "pixels"], "px"), (["1/px"], "px⁻¹"), (["1/nm²", "1/nm^2", "nm^-2", "nm⁻²"], "nm⁻²"), (["um^2", "µm²"], "µm²"), (["px²"], "px²"), (["1/Å/px", "Å^-1/px"], "Å⁻¹/px"), (["nm/px"], "nm/px"), (["deg", "°", "degrees"], "°"), (["m"], "m")] {
            for spelling in spellings { XCTAssertEqual(UnitWords(spelling).label, label, spelling) }
        }
    }

    func testAnUnknownUnitStaysAndAnUnknownCodeNameLosesItsUnderscores() {
        XCTAssertEqual(UnitWords("counts/s").label, "counts/s")
        XCTAssertEqual(UnitWords("keV").label, "keV")
        XCTAssertEqual(UnitWords("1/s").label, "1/s")
        XCTAssertEqual(UnitWords("some_new_unit").label, "some new unit")
        XCTAssertEqual(UnitWords(nil).label, "")
    }

    func testVoiceOverSaysTheUnit() {
        XCTAssertEqual(UnitWords("nm").spoken, "nanometres")
        XCTAssertEqual(UnitWords("group").spoken, "", "no word behind the number, as on screen")
        XCTAssertEqual(UnitWords("A^-1").spoken, "inverse ångströms")
        XCTAssertEqual(UnitWords("1/nm²").spoken, "inverse square nanometres")
        XCTAssertEqual(UnitWords("px²").spoken, "square pixels")
        XCTAssertEqual(UnitReading(1, unit: "nm", locale: en).spoken, "1 nanometre")
        XCTAssertEqual(UnitReading(0.9996, unit: "nm/px", digits: 3, locale: en).spoken, "1 nanometre per pixel")
        XCTAssertEqual(UnitReading(1, unit: "1/Å/px", locale: en).spoken, "1 inverse ångström per pixel")
        XCTAssertEqual(UnitReading(1, unit: "detector_px_scan_px", locale: en).spoken, "1 detector pixel times scan pixel")
        XCTAssertEqual(UnitReading(1, unit: "counts", locale: en).spoken, "1 counts", "a file's own word stays")
        XCTAssertEqual(UnitReading(2.5, unit: "px", locale: de).spoken, "2,5 pixels")
        XCTAssertEqual(UnitReading(0.88, unit: "dimensionless", locale: en).spoken, "0.88")
    }

    /// The scale bar speaks its own table; the two must not disagree.
    func testTheScaleBarSpeaksTheSameWords() {
        for unit in ["nm", "µm", "um", "mm", "pm", "Å", "A", "1/nm", "nm⁻¹", "nm^-1", "1/Å", "Å⁻¹", "A^-1", "mrad", "px"] {
            XCTAssertEqual(UnitWords(unit).spoken, ScaleBar.spokenUnit(unit), unit)
        }
    }

    // MARK: Numbers with their unit

    func testANumberStandsWithItsUnitInTheReadersRegion() {
        XCTAssertEqual(UnitReading(0.25, unit: "1/nm", locale: de).text, "0,25 nm⁻¹")
        XCTAssertEqual(UnitReading(-12.5, unit: "deg", locale: en).text, "\u{2212}12.5°")
        XCTAssertEqual(UnitReading(0.88, unit: "dimensionless", locale: de).text, "0,88")
        XCTAssertEqual(UnitReading(5.681e-5, unit: "detector_px", locale: en).text, "5.681 × 10⁻⁵ detector px")
        XCTAssertEqual(UnitReading(.nan, unit: "nm", locale: en).text, "—")
        XCTAssertEqual(UnitReading(length: .infinity, unit: "nm", locale: en).spoken, "no value")
        XCTAssertEqual(UnitReading(3, unit: "group", locale: en).text, "3")
    }

    /// The walk of 28 December: particles of a few nm stood as 0.00257 µm.
    func testALengthStandsInTheUnitThatSuitsIt() {
        for (value, unit, text) in [(0.00257, "µm", "2.57 nm"), (1500, "nm", "1.5 µm"), (999.96, "nm", "1 µm"), (999.4, "nm", "999 nm"), (0.135, "nm", "0.135 nm"),
                                    (2.5e-9, "m", "2.5 nm"), (3.2e6, "um", "3200 mm"), (-0.004, "um", "\u{2212}4 nm"), (-1500, "nm", "\u{2212}1.5 µm"),
                                    (5.653, "Å", "5.65 Å"), (0.25, "1/nm", "0.25 nm⁻¹"), (1200, "px", "1200 px"), (0, "µm", "0 µm")] {
            XCTAssertEqual(UnitReading(length: value, unit: unit, locale: en).text, text, "\(value) \(unit)")
        }
    }

    /// Electron Microscopy Studio issue 1314, its table and its rounding edge.
    func testAPixelSizeFollowsItsOwnRule() {
        for (value, unit, text) in [(134.896, "nm", "0,135 µm"), (1.64483, "nm", "1,64 nm"), (0.0446179, "nm", "44,6 pm"), (0.00620703, "µm", "6,21 nm"),
                                    (99.96, "nm", "0,1 µm"), (0.5, "Å", "50 pm")] {
            XCTAssertEqual(UnitReading(length: value, unit: unit, steps: .pixelSize, locale: de).text, text, "\(value) \(unit)")
        }
    }

    /// A table's column has one unit: its largest value chooses it.
    func testATableAsksOnceForItsUnit() throws {
        let sizes = [0.00257, 0.0119, 0.0008]
        let step = try XCTUnwrap(LengthSteps.size.step(for: 0.0119, unit: "µm"))
        XCTAssertEqual(step.unit, "nm")
        XCTAssertEqual(sizes.map { UnitReading($0 * step.factor, unit: step.unit, digits: 3, locale: en).number }, ["2.57", "11.9", "0.8"])
        XCTAssertNil(LengthSteps.size.step(for: 3, unit: "px"))
        XCTAssertNil(LengthSteps.size.step(for: .infinity, unit: "nm"))
    }
}
