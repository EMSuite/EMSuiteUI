import XCTest
@testable import ShellControls

nonisolated final class UnitWordsTests: XCTestCase {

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
                                   (["px", "[pix]", "pixels"], "px"), (["1/px"], "px⁻¹"), (["1/Å/px", "Å^-1/px"], "Å⁻¹/px"), (["nm/px"], "nm/px"), (["deg", "°", "degrees"], "°"), (["m"], "m")] {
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
    }

    /// The scale bar speaks its own table; the two must not disagree.
    func testTheScaleBarSpeaksTheSameWords() {
        for unit in ["nm", "µm", "um", "mm", "pm", "Å", "A", "1/nm", "nm⁻¹", "nm^-1", "1/Å", "Å⁻¹", "A^-1", "mrad", "px"] {
            XCTAssertEqual(UnitWords(unit).spoken, ScaleBar.spokenUnit(unit), unit)
        }
    }
}
