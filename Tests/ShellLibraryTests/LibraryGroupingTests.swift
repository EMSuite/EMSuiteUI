//
//  LibraryGroupingTests.swift
//  Which picked files are one measurement.
//

import Foundation
import Testing
@testable import ShellLibrary

@Suite struct LibraryGroupingTests {
    private func picks(_ names: [String], _ sets: [LibraryFileSet], folder: String = "/d", inFolder: Bool = false) -> [[String]] {
        LibraryGrouping.picks(from: names.map { URL(fileURLWithPath: $0.hasPrefix("/") ? $0 : folder + "/" + $0) }, sets: sets, inFolder: inFolder)
            .map { $0.all.map(\.lastPathComponent) }
    }

    private func missing(_ name: String, _ sets: [LibraryFileSet]) -> [String] {
        LibraryGrouping.picks(from: [URL(fileURLWithPath: "/d/" + name)], sets: sets)[0].missing
    }

    @Test func aPairIsOneFileWhicheverComesFirst() {
        #expect(picks(["scan.hdr", "scan.mib"], LibraryFileSet.fourDSTEMStudio) == [["scan.mib", "scan.hdr"]])
        #expect(picks(["map.ctf", "map.ebsp"], LibraryFileSet.electronMicroscopyStudio) == [["map.ebsp", "map.ctf"]])
        #expect(picks(["SCAN.HDR", "scan.MIB"], LibraryFileSet.fourDSTEMStudio) == [["scan.MIB", "SCAN.HDR"]])
    }

    @Test func filesWithoutASetStayAloneAndInOrder() {
        #expect(picks(["b.dm4", "scan.mib", "a.dm4", "scan.hdr", "b.dm4"], LibraryFileSet.fourDSTEMStudio)
            == [["b.dm4"], ["scan.mib", "scan.hdr"], ["a.dm4"]])
    }

    @Test func theSameNameInAnotherFolderIsAnotherMeasurement() {
        #expect(picks(["/a/scan.mib", "/b/scan.hdr"], LibraryFileSet.fourDSTEMStudio) == [["scan.mib"], ["scan.hdr"]])
    }

    /// Merlin's "save to multiple files": default1.mib … beside one default.hdr.
    @Test func aNumberedSaveIsOneMeasurementInTheOrderOfItsNumbers() {
        let names = ["default.hdr"] + (1...10).reversed().map { "default\($0).mib" }
        #expect(picks(names, LibraryFileSet.fourDSTEMStudio) == [(1...10).map { "default\($0).mib" } + ["default.hdr"]])
    }

    /// Merlin counts without a gap, so run4.mib is another scan: opened as run1.mib's, it would show that one.
    @Test(arguments: [true, false]) func aSaveEndsAtItsFirstGap(_ inFolder: Bool) {
        #expect(picks(["run.hdr", "run1.mib", "run2.mib", "run4.mib"], LibraryFileSet.fourDSTEMStudio, inFolder: inFolder)
            == [["run1.mib", "run2.mib", "run.hdr"], ["run4.mib"]])
        #expect(picks(["run.hdr", "run.mib", "run1.mib", "run3.mib"], LibraryFileSet.fourDSTEMStudio, inFolder: inFolder)
            == [["run.mib", "run.hdr"], ["run1.mib", "run.hdr"], ["run3.mib"]])
        #expect(picks(["run.hdr", "run2.mib"], LibraryFileSet.fourDSTEMStudio, inFolder: inFolder) == [["run.hdr"], ["run2.mib"]])
    }

    @Test func numberedScansWithTheirOwnHeadersStayApart() {
        #expect(picks(["scan1.mib", "scan1.hdr", "scan2.mib", "scan2.hdr", "scan.hdr", "scan3.mib"], LibraryFileSet.fourDSTEMStudio)
            == [["scan1.mib", "scan1.hdr"], ["scan2.mib", "scan2.hdr"], ["scan.hdr"], ["scan3.mib"]])
    }

    /// scan_12 is the twelfth scan, not the second file of scan_1.
    @Test func aPairWithANumberTakesNoFurtherNumbers() {
        #expect(picks(["scan_1.mib", "scan_1.hdr", "scan_12.mib"], LibraryFileSet.fourDSTEMStudio) == [["scan_1.mib", "scan_1.hdr"], ["scan_12.mib"]])
        #expect(picks(["1.mib", "2.hdr"], LibraryFileSet.fourDSTEMStudio) == [["1.mib"], ["2.hdr"]])
    }

    /// The rules of FormatoKit's `MerlinSet`: what it does not read as one save must not stand in one row.
    @Test(arguments: [["run.mib", "run.hdr", "run2.mib"], ["scan.hdr", "scan_1.mib"], ["scan.hdr", "scan01.mib"], ["20261228.hdr", "202612281.mib"]])
    func whatTheReaderDoesNotJoinStaysApart(_ names: [String]) {
        let last = names.last!
        #expect(picks(names, LibraryFileSet.fourDSTEMStudio).contains([last]))
        #expect(picks(["scan_.hdr", "scan_1.mib", "scan_2.mib"], LibraryFileSet.fourDSTEMStudio) == [["scan_1.mib", "scan_2.mib", "scan_.hdr"]])
    }

    /// `MerlinSet` reads run1.mib with run.hdr also where a run.mib is; the two are two measurements with one header.
    @Test func aPairAndASaveShareTheirHeader() {
        #expect(picks(["run.mib", "run.hdr", "run1.mib", "run2.mib"], LibraryFileSet.fourDSTEMStudio, inFolder: true)
            == [["run.mib", "run.hdr"], ["run1.mib", "run2.mib", "run.hdr"]])
    }

    @Test func aTIAHeaderLeadsItsSeries() {
        #expect(picks(["map_2.ser", "map_1.ser", "map.emi", "other.ser"], LibraryFileSet.electronMicroscopyStudio)
            == [["map.emi", "map_1.ser", "map_2.ser"], ["other.ser"]])
    }

    /// As Electron Microscopy Studio reads them (`TIAImageReader.emiBeside`): an underscore and one digit.
    @Test func aTIASeriesBelongsToTheNameBeforeItsDigit() {
        let electron = LibraryFileSet.electronMicroscopyStudio
        #expect(picks(["scan.emi", "scan_1.ser", "scan_1.emi", "scan_1_1.ser"], electron) == [["scan.emi", "scan_1.ser"], ["scan_1.emi", "scan_1_1.ser"]])
        #expect(picks(["map.emi", "map_1.ser", "map_12.ser", "map1.ser"], electron) == [["map.emi", "map_1.ser"], ["map_12.ser"], ["map1.ser"]])
        #expect(LibraryWords.lacksPartners(of: "map.emi", missing: ["its .ser files"])
            == "map.emi is read together with its .ser files, which are not in its folder. Copy them there and try again.")
    }

    /// Its header is there: what the save lacks is the number before.
    @Test func theFirstMissingNumberIsNamed() {
        func lacks(_ names: [String]) -> [String] {
            LibraryGrouping.picks(from: names.map { URL(fileURLWithPath: "/lab/" + $0) }, sets: LibraryFileSet.fourDSTEMStudio, inFolder: true).last!.missing
        }
        #expect(lacks(["run.hdr", "run1.mib", "run3.mib"]) == ["run2.mib"])
        #expect(lacks(["RUN.HDR", "RUN12.MIB"]) == ["RUN1.MIB"])
        #expect(lacks(["run.hdr", "run1.mib", "run1.hdr", "run2.mib"]) == ["its .hdr file"])
        #expect(lacks(["run1.mib", "run3.mib"]) == ["its .hdr file"])
        #expect(lacks(["run.hdr", "run1.mib", "run1.hdr", "run3.mib"]) == ["its .hdr file"], "run2.mib would not help: run1.mib is a scan of its own")
        #expect(lacks(["run.hdr", "run1.mib", "run3.mib", "run3.hdr", "run4.mib"]) == ["its .hdr file"], "nor here, for run3.mib")
        #expect(lacks(["run.hdr", "run1.mib", "run4.mib", "run4.hdr", "run3.mib"]) == ["run2.mib"])
        #expect(lacks(["run.hdr", "run.mib", "run2.mib"]) == ["its .hdr file"], "the header may be run.mib's alone")
    }

    /// Picked with its header on an iPad, whose folder is not seen: which numbers are there is not known.
    @Test func noNumberIsNamedWithoutTheFolder() {
        let urls = ["run.hdr", "run3.mib"].map { URL(fileURLWithPath: "/lab/" + $0) }
        #expect(LibraryGrouping.picks(from: urls, sets: LibraryFileSet.fourDSTEMStudio).last?.missing == ["its .hdr file"])
    }

    @Test func aFileOfAFixedNameBelongsToTheScanBesideIt() {
        #expect(picks(["Pattern.dat", "setting.txt"], LibraryFileSet.electronMicroscopyStudio) == [["Pattern.dat", "setting.txt"]])
        #expect(missing("Pattern.dat", LibraryFileSet.electronMicroscopyStudio) == ["Setting.txt"])
    }

    /// Hitachi and JEOL: steel.bmp with its scale in steel.txt.
    @Test func aPictureTakesTheTextFileOfItsName() {
        let electron = LibraryFileSet.electronMicroscopyStudio
        #expect(picks(["steel.txt", "steel.bmp", "notes.txt", "b.tif"], electron) == [["steel.bmp", "steel.txt"], ["notes.txt"], ["b.tif"]])
        #expect(picks(["STEEL.TIF", "STEEL.TXT", "steel2.tiff", "steel2.txt"], electron, inFolder: true) == [["STEEL.TIF", "STEEL.TXT"], ["steel2.tiff", "steel2.txt"]])
        for name in ["steel.bmp", "b.tif", "c.tiff"] { #expect(missing(name, electron) == [], "a picture opens without its scale") }
    }

    @Test func aScansSettingsStayWithItBesidePictures() {
        let electron = LibraryFileSet.electronMicroscopyStudio
        let names = ["Area.bmp", "Area.txt", "Pattern.dat", "Setting.txt", "Overview.tif"]
        #expect(picks(names, electron, inFolder: true) == [["Area.bmp", "Area.txt"], ["Pattern.dat", "Setting.txt"], ["Overview.tif"]])
        #expect(picks(["Setting.bmp", "Setting.txt", "Pattern.dat"], electron) == [["Setting.bmp", "Setting.txt"], ["Pattern.dat", "Setting.txt"]])
    }

    @Test func whatIsMissingIsNamed() {
        let studio = LibraryFileSet.fourDSTEMStudio
        #expect(missing("scan.mib", studio) == ["scan.hdr"])
        #expect(missing("SCAN.MIB", studio) == ["SCAN.HDR"])
        #expect(missing("scan.xml", studio) == [], "an EMPAD header names its data itself, and the app reads the name")
        #expect(missing("scan.raw", studio) == [], "an EMPAD file opens without its header")
        #expect(missing("default17.mib", studio) == ["its .hdr file"], "default.hdr or default17.hdr: it can't be told from the name")
        #expect(missing("scan.dm4", studio) == [])
        #expect(missing("map.emi", LibraryFileSet.electronMicroscopyStudio) == ["its .ser files"])
        let electron = LibraryFileSet.electronMicroscopyStudio
        #expect(missing("map.ang", electron) == [], "a map opens without its patterns")
        #expect(missing("map.ctf", electron) == [])
        #expect(missing("map.ebsp", electron) == [], "patterns open without their map")
        #expect(missing("map.up2", electron) == [])
    }

    /// Zenodo 23890861: acquisition_1.xml with scan_x256_y256.raw.
    @Test func anEMPADHeaderTakesTheOnlyDataOfAnotherName() {
        let studio = LibraryFileSet.fourDSTEMStudio
        #expect(picks(["scan_x256_y256.raw", "acquisition_1.xml"], studio) == [["acquisition_1.xml", "scan_x256_y256.raw"]])
        #expect(picks(["a.xml", "a.raw", "acquisition_1.xml", "scan.raw"], studio) == [["a.xml", "a.raw"], ["acquisition_1.xml", "scan.raw"]])
        #expect(picks(["1.xml", "2.xml", "scan.raw"], studio) == [["1.xml"], ["2.xml"], ["scan.raw"]], "which one it is, only the header says")
        #expect(picks(["data.raw", "session.xml"], studio, inFolder: true) == [["data.raw"], ["session.xml"]], "nobody said they belong together")
    }

    @Test func aFileReadWithSeveralGoesWithEach() {
        let electron = LibraryFileSet.electronMicroscopyStudio
        #expect(picks(["A.dat", "Pattern.dat", "Setting.txt"], electron) == [["A.dat", "Setting.txt"], ["Pattern.dat", "Setting.txt"]])
        #expect(picks(["m.up1", "m.up2", "m.ang"], electron) == [["m.up1", "m.ang"], ["m.up2", "m.ang"]])
        #expect(picks(["m.spc", "m.spd", "m.lsd"], electron) == [["m.spd", "m.spc"], ["m.lsd", "m.spc"]])
        #expect(picks(["m.spc", "m.spd"], electron, inFolder: true) == [["m.spc"], ["m.spd", "m.spc"]], "a spectrum is there by itself too")
    }

    @Test func aSetWithoutAFileItNeedsSaysSo() {
        let pick = LibraryGrouping.picks(from: ["/d/map.spd", "/d/map.ipr"].map { URL(fileURLWithPath: $0) }, sets: LibraryFileSet.electronMicroscopyStudio)
        #expect(pick.count == 1)
        #expect(pick.first?.missing == ["map.spc"])
    }

    @Test func aLargeFolderIsQuick() {
        let names = (0..<5000).flatMap { ["f\($0).mib", "f\($0).hdr"] }   // it took 28 s while each header looked through the whole folder
        let clock = ContinuousClock()
        var count = 0
        let time = clock.measure { count = picks(names, LibraryFileSet.fourDSTEMStudio).count }
        #expect(count == 5000)
        #expect(time < .seconds(10), "\(time)")
    }
}
