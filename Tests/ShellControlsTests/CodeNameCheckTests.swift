import XCTest
@testable import ShellControls

nonisolated final class CodeNameCheckTests: XCTestCase {
    private let de = Locale(identifier: "de_DE"), en = Locale(identifier: "en_US_POSIX")

    private func found(_ text: String, names: [String] = []) -> [String] {
        CodeNameCheck.findings(in: text, names: names, locale: en).map(\.found)
    }

    // MARK: Words for stored names

    func testAStoredKeyBecomesARowTitle() {
        for (key, title) in [("fit_rms_px", "Fit RMS (px)"), ("minimum_object_area_px", "Minimum object area (px)"), ("origin_x_px", "Origin x (px)"), ("a_px", "a (px)"),
                             ("theta_deg", "Theta (°)"), ("q_highpass_inv_a", "q highpass (Å⁻¹)"), ("matching_backend", "Matching processor"), ("idpc_phase", "iDPC phase"), ("exposure_ms", "Exposure (ms)"), ("saed_camera_length_mm", "SAED camera length (mm)"), ("phaseMap", "Phase map"),
                             ("imported_file", "From the file"), ("measured_in_app", "Measured here"), ("acom_Phi", "ACOM Phi"), ("Threshold", "Threshold"),
                             ("connectivity", "Connectivity"), ("nm", "nm"), ("detector_px", "Detector pixels"), ("q_inv_nm", "q (nm⁻¹)"),
                             ("scan_step_nm_per_px", "Scan step (nm/px)"), ("estimated_tolerance_counts_per_eV", "Estimated tolerance (counts/eV)"),
                             ("counts_per_frame", "Counts per frame"), ("q_per_angstrom", "q per angstrom"), ("counts_per_eV", "Counts per eV"),
                             ("delta_q_per_px", "Delta q per px"), ("composition_counts", "Composition counts"), ("rms", "RMS")] {
            XCTAssertEqual(CodeNames.words(key), title, key)
            XCTAssertEqual(found(title), [], "a title passes the check itself")
        }
    }

    // MARK: The check

    /// What the walk of 28 December read on screen in both apps.
    func testItFindsWhatTheWalkFound() {
        XCTAssertEqual(found("scan · detector_px"), ["detector_px"])
        XCTAssertEqual(found("256 × 256 · detector_px_scan_px"), ["detector_px_scan_px"])
        XCTAssertEqual(found("0 log_intensity 12.5"), ["log_intensity"])
        XCTAssertEqual(found("Accelerate CPU · Physical · imported file"), ["Accelerate CPU"])
        XCTAssertEqual(found("the kit refused the composition: Y has no fitted edge"), ["the kit"])
        XCTAssertEqual(found("Acceptance funnel"), ["Acceptance funnel"])
        XCTAssertEqual(found("12 of 160 positions excluded by the origin fit’s robust trim"), ["robust trim"])
        XCTAssertEqual(found("Save to Results"), ["Save to Results"])
    }

    func testItSaysWhatToWriteInstead() {
        XCTAssertEqual(CodeNameCheck.findings(in: "detector_px").map(\.instead), ["detector pixels"])
        XCTAssertEqual(CodeNameCheck.findings(in: "session_sidecar").map(\.instead), ["From the session file"])
        XCTAssertEqual(CodeNameCheck.findings(in: "num_std").map(\.instead), [nil], "only the room knows")
        XCTAssertEqual(CodeNameCheck.findings(in: "the marks are not saved to 2 sidecars").map(\.instead), ["session file"])
    }

    func testItFindsNamesOfCasesAndPrintedOptionals() {
        XCTAssertEqual(found("fitFailed(edge: 3)"), ["fitFailed"])
        XCTAssertEqual(found("CompositionError.noPower"), ["CompositionError.noPower"])
        XCTAssertEqual(found("Radius Optional(3.5) px"), ["Optional(3.5)"])
        XCTAssertEqual(found("Colour by acom_Phi."), ["acom_Phi"])
        XCTAssertEqual(found("Failed: DatasetError(code: 3)"), ["DatasetError(code:"])
        XCTAssertEqual(found("NSCocoaErrorDomain 260"), ["NSCocoaErrorDomain"])
    }

    /// Help texts cite the reference's own settings on purpose.
    func testAPackagesNamesMayBeCited() {
        XCTAssertEqual(found("Width of the filter (kikuchipy’s cutoff_width)"), [])
        XCTAssertEqual(found("Grains (DefDAP’s find_grains)"), [])
        XCTAssertEqual(found("As py4DSTEM's fit_lattice_vectors. Shown in detector_px"), ["detector_px"])
    }

    /// Symbols, units, space groups and products look like code and are not.
    func testItLeavesTheLanguageOfTheFieldAlone() {
        for text in ["P6_3mc (186)", "0.00251 nm, 200 keV, 25 mrad", "k_x and L_D, σ_k 0.05, d_hkl up to q_max", "focus at infinity", "Error in the fit", "[0,1] and (0,5)", "iDPC (qualitative)", "as in py4DSTEM, abTEM, exSpy and HyperSpy", "macOS and iPadOS",
                     "Fm-3m [011]", "Cu Kα 8.05 keV", "1.25 × 10⁶ counts", "The toolkit reads it", "Info", "2.7.0", "3,812 points", "1e⁻/Å²", "C-K 284 eV", "—"] {
            XCTAssertEqual(found(text), [], text)
        }
    }

    func testThePersonsOwnNamesAreNotTheAppsWords() {
        XCTAssertEqual(found("Opened al_cube_scan.dm4"), [])
        XCTAssertEqual(found("/Volumes/data/al_cube_scan is missing"), [])
        XCTAssertEqual(found("Opened al_cube_scan · detector_px", names: ["al_cube", "al_cube_scan"]), ["detector_px"])
        XCTAssertEqual(found("scan · detector_px_scan_px", names: ["scan"]), ["detector_px_scan_px"], "a file's name hides no code name")
    }

    func testACitationHidesNoNameOfOurOwn() {
        XCTAssertEqual(found("Matches py4DSTEM defaults · num_std"), ["num_std"])
        XCTAssertEqual(found("Matches py4DSTEM\nnum_std"), ["num_std"])
        XCTAssertEqual(found("Matches py4DSTEM in detector_px"), ["detector_px"])
    }

    func testItFindsNumbersAsAProgramWritesThem() {
        XCTAssertEqual(found("RMS 8.75e-05 px"), ["8.75e-05"])
        XCTAssertEqual(found("mean nan, max inf"), ["nan", "inf"])
        XCTAssertEqual(found(UnitReading(8.75e-5, unit: "detector_px", locale: en).text), [])
        XCTAssertEqual(found("NaN% at 8.75e-05px, \u{2212}1e-5, x=1e3"), ["NaN", "8.75e-05", "\u{2212}1e-5", "1e3"])
    }

    func testItFindsTheDecimalMarkOfAnotherRegion() {
        func marks(_ text: String, _ locale: Locale) -> [String] {
            CodeNameCheck.findings(in: text, locale: locale).filter { $0.kind == .decimalMark }.map(\.found)
        }
        XCTAssertEqual(marks("Threshold 0.25, radius 2,5 nm (0.4215; 0,2)", de), ["0.25", "0.4215"])
        XCTAssertEqual(marks("Pixel size 0.135 nm, x=0.25mm on macOS 15.2", de), ["0.135", "0.25"])
        XCTAssertEqual(marks("29.964 Punkte, Version 2.7.0, v2.7 on iOS 26.1", de), [])
        XCTAssertEqual(marks("Fe L2,3 intensity, L_2,3 and M4,5", en), [])
        XCTAssertEqual(marks("radius 2,5 nm, 3,812 points", en), ["2,5"])
        XCTAssertEqual(CodeNameCheck.findings(in: "0.25", locale: de).map(\.instead), ["0,25"])
    }

    // MARK: This package's own texts

    /// The texts this package writes on screen as literals.
    func testThisPackagesOwnTextsHaveNoCodeNames() throws {
        let sources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Sources")
        var seen = 0
        var findings: [String] = []
        // The agent door speaks to programs, and names its fields.
        for case let file as URL in try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        where file.pathExtension == "swift" && !file.path.contains("Agent") {
            for text in ScreenTexts.literals(in: try String(contentsOf: file, encoding: .utf8)) {
                seen += 1
                findings += CodeNameCheck.findings(in: text, locale: en).map { "\(file.lastPathComponent): \($0.found)" }
            }
        }
        XCTAssertGreaterThan(seen, 200, "the texts are found at all")
        XCTAssertEqual(findings.sorted(), [])
    }

    func testTheScanReadsLiteralsWithInterpolations() {
        XCTAssertEqual(ScreenTexts.literals(in: #"Text("a \(x("b")) c"); .help("say \"hi\""); Text(verbatim: "d"); print("no"); Text(name)"#), ["a   c", #"say "hi""#, "d"])
        XCTAssertEqual(ScreenTexts.literals(in: #"InspectorRow("k", help: "the kit's k") { x }; row(title, help: "two")"#), ["k", "the kit's k", "two"])
        XCTAssertEqual(ScreenTexts.literals(in: "Label(\"one\", systemImage: \"square.fill\")\nInspectorNote(\n    \"two\")"), ["one", "two"])
    }
}

/// The first string literal of every call that shows or speaks a text, and every one passed as `help:`, its interpolations as a space.
nonisolated enum ScreenTexts {
    private static let calls = try! NSRegularExpression(
        pattern: #"(\b(Text|Label|Button|Toggle|Picker|Section|DisclosureGroup|Menu|LabeledContent|Inspector[A-Za-z]+|[A-Za-z]*NumericField)|\.(help|accessibilityLabel|accessibilityValue|accessibilityHint|navigationTitle|alert|confirmationDialog))\(\s*([a-zA-Z]+: )?"|\bhelp: ""#)

    static func literals(in source: String) -> [String] {
        let whole = source as NSString
        return calls.matches(in: source, range: NSRange(location: 0, length: whole.length)).map { match in
            literal(Array(whole.substring(from: match.range.upperBound).prefix(2000)))
        }
    }

    /// The literal whose opening quote has been read.
    private static func literal(_ letters: [Character]) -> String {
        var out = "", index = 0
        while index < letters.count, letters[index] != "\"" {
            guard letters[index] == "\\", index + 1 < letters.count else { out.append(letters[index]); index += 1; continue }
            if letters[index + 1] == "(" {
                var depth = 0
                index += 1
                repeat {
                    if letters[index] == "(" { depth += 1 }
                    if letters[index] == ")" { depth -= 1 }
                    index += 1
                } while depth > 0 && index < letters.count
                out.append(" ")
            } else {
                out.append(letters[index + 1])
                index += 2
            }
        }
        return out
    }
}
