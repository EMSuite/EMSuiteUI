//
//  LibraryPlaceTests.swift
//  Paths as the library keeps and says them, and its sentences.
//

import Foundation
import Testing
@testable import ShellLibrary

@Suite struct LibraryPathTests {
    /// An update gives an iPad app's folder a new number; a path that kept the old one leads nowhere.
    @Test func aPathInTheAppsOwnFolderSurvivesAnUpdate() {
        let before = "/private/var/mobile/Containers/Data/Application/AAAA", after = "/var/mobile/Containers/Data/Application/BBBB"
        let stored = LibraryPath.stored(before + "/Documents/scan.dm4", home: "/var/mobile/Containers/Data/Application/AAAA")
        #expect(stored == "~/Documents/scan.dm4")
        #expect(LibraryPath.full(stored, home: after) == after + "/Documents/scan.dm4")
    }

    @Test func aPathElsewhereIsKeptAsItIs() {
        #expect(LibraryPath.stored("/Users/ab/x.dm4", home: "/Users/a") == "/Users/ab/x.dm4", "a neighbour of the home folder is not in it")
        #expect(LibraryPath.stored("/Volumes/Lab/x.dm4", home: "/Users/a") == "/Volumes/Lab/x.dm4")
        #expect(LibraryPath.stored("/Users/a/", home: "/Users/a") == "~")
        #expect(LibraryPath.full("/Volumes/Lab/x.dm4", home: "/Users/a") == "/Volumes/Lab/x.dm4")
    }

    @Test func insideMeansTheFolderAndWhatIsUnderIt() {
        #expect(LibraryPath.isInside("/a/b/c.dm4", folder: "/a/b"))
        #expect(LibraryPath.isInside("/a/b", folder: "/a/b"))
        #expect(!LibraryPath.isInside("/a/bc/c.dm4", folder: "/a/b"))
        #expect(LibraryPath.isInside("/a", folder: "/"))
        #expect(LibraryPath.folder(of: "/scan.dm4") == "/")
        #expect(LibraryPath.folder(of: "/a/scan.dm4") == "/a")
    }

    @Test func theTrashAndADiskAreRecognised() {
        #expect(LibraryPath.isInTrash("/Users/a/.Trash/x.dm4"))
        #expect(LibraryPath.isInTrash("/Volumes/Lab/.Trashes/501/x.dm4"))
        #expect(!LibraryPath.isInTrash("/Users/a/Trash/x.dm4"))
        #expect(LibraryPath.volume(of: "/Volumes/Lab/x.dm4") == "Lab")
        #expect(LibraryPath.volume(of: "/Users/a/x.dm4") == nil)
    }
}

@Suite struct LibraryPlaceTests {
    @Test(arguments: [
        ("/var/mobile/Library/Mobile Documents/com~apple~CloudDocs/2026/Scans/a.dm4", "iCloud Drive › 2026 › Scans"),
        ("/var/mobile/Library/Mobile Documents/com~apple~CloudDocs/a.dm4", "iCloud Drive"),
        ("/var/mobile/Library/Mobile Documents/iCloud~com~savysoda~Notes/Documents/a.dm4", "iCloud Drive › Notes"),
        ("/var/mobile/Containers/Shared/AppGroup/5F0B9B9E-6E54-4C5C-8E0E-0F6B4C9D2C11/File Provider Storage/Scans/a.dm4", "On My iPad › Scans"),
        ("/var/mobile/Library/LiveFiles/com.apple.filesystems.userfsd/LAB SSD/2026/a.dm4", "LAB SSD › 2026"),
        ("~/Documents/a.dm4", "On My iPad"),
        ("~/Documents/Scans/a.dm4", "On My iPad › Scans"),
    ])
    func anIPadsPathsInWords(path: String, words: String) {
        #expect(LibraryPlace.words(for: path, device: .iPad) == words)
    }

    @Test(arguments: [
        ("~/data/2026/run 3/a.dm4", "This Mac › 2026 › run 3"),
        ("/Volumes/Lab SSD/2026/a.dm4", "Lab SSD › 2026"),
        ("~/Library/CloudStorage/OneDrive-UniSiegen/Scans/a.dm4", "OneDrive › Scans"),
        ("~/Library/Mobile Documents/com~apple~CloudDocs/Scans/a.dm4", "iCloud Drive › Scans"),
        ("/Users/other/a.dm4", "This Mac"),
    ])
    func aMacsPathsInWords(path: String, words: String) {
        #expect(LibraryPlace.words(for: path, device: .mac) == words)
    }

    /// Another app's storage has a number for a name; it is never shown.
    @Test func aNumberIsNotAPlace() {
        let path = "/var/mobile/Containers/Data/Other/5F0B9B9E-6E54-4C5C-8E0E-0F6B4C9D2C11/a.dm4"
        #expect(!LibraryPlace.words(for: path, device: .iPad).contains("5F0B9B9E"))
    }

    @Test func onlyNamesThatAreThereTwiceGetAPlace() {
        let labels = LibraryPlace.labels(for: ["/Volumes/Lab/in/scan.dm4", "~/in/scan.dm4", "~/other.dm4"], device: .mac)
        #expect(labels == ["/Volumes/Lab/in/scan.dm4": "Lab", "~/in/scan.dm4": "This Mac"])
    }

    @Test func thePlaceIsAsLongAsItTakes() {
        let labels = LibraryPlace.labels(for: ["~/a/in/scan.dm4", "~/b/in/scan.dm4"], device: .mac)
        #expect(labels["~/a/in/scan.dm4"] == "This Mac › a › in")
        #expect(labels["~/b/in/scan.dm4"] == "This Mac › b › in")
        #expect(LibraryPlace.labels(for: ["~/scan.dm4", "~/scan.dm4"], device: .mac).isEmpty, "one path twice is one file")
    }

    @Test func placesThatStillLookAlikeShowTheirFolder() {
        let a = "/var/x/5F0B9B9E-6E54-4C5C-8E0E-0F6B4C9D2C11/scan.dm4", b = "/var/x/6F0B9B9E-6E54-4C5C-8E0E-0F6B4C9D2C11/scan.dm4"
        let labels = LibraryPlace.labels(for: [a, b], device: .iPad)
        #expect(labels[a] != labels[b])
    }
}

@Suite struct LibraryWordsTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }
    private let locale = Locale(identifier: "en_GB")

    private func date(_ text: String) -> Date { try! Date(text + "+01:00", strategy: .iso8601) }

    @Test(arguments: [
        ("2026-12-28T14:02:00", "Today 14:02"), ("2026-12-28T00:01:00", "Today 00:01"), ("2026-12-27T23:59:00", "Yesterday"),
        ("2026-12-23T12:00:00", "Wednesday"), ("2026-12-21T12:00:00", "21 Dec"), ("2025-12-28T12:00:00", "28 Dec 2025"),
        ("2027-03-01T12:00:00", "1 Mar 2027"),
    ])
    func aDayAsAPersonSaysIt(day: String, words: String) {
        #expect(LibraryWords.day(date(day), now: date("2026-12-28T16:30:00"), calendar: calendar, locale: locale) == words)
    }

    @Test func theLineSaysWhatItIsAndWhen() {
        var file = LibraryFile(path: "~/a/scan.dm4", bookmark: nil)
        let now = date("2026-12-28T16:30:00")
        #expect(LibraryWords.line(for: file, now: now, calendar: calendar, locale: locale) == "DM4 file · not opened yet")
        file.kind = "TEM image"
        file.opened = date("2026-12-27T10:00:00")
        #expect(LibraryWords.line(for: file, now: now, calendar: calendar, locale: locale) == "TEM image · Yesterday")
        #expect(LibraryWords.kind(ofName: "README") == "File")
    }

    @Test func thePartnersAreNamed() {
        #expect(LibraryWords.needsPartners(of: "scan.mib", missing: ["scan.hdr"])
            == "scan.mib is read together with scan.hdr. Choose the folder that holds both, or pick both files together.")
        #expect(LibraryWords.list(["a", "b", "c"]) == "a, b and c")
        #expect(LibraryWords.list([]) == "")
    }

    @Test func aRowIsSaidInOneBreath() {
        #expect(LibraryWords.spoken(name: "scan.dm4", line: "TEM image · Yesterday", place: "Lab › 2026", problem: nil)
            == "scan.dm4, TEM image, Yesterday, Lab, 2026")
    }

    @Test func sizesHaveAUnit() {
        #expect(LibraryWords.size(2_400_000_000, locale: locale) == "2.4 GB")
        #expect(LibraryWords.downloading(bytes: nil) == "Downloading")
        #expect(LibraryWords.noSpace(needs: 12_000_000_000, free: 3_000_000_000, device: .iPad, locale: locale)
            == "The download needs 12 GB, and 3 GB are free on this iPad.")
    }

    /// No hyphen where a name breaks: "nick-el_600C.h5oina" is another file.
    @Test(arguments: [("gold_standard_200kV.dm4", "gold_|standard_|200kV|.dm4"), ("Map 2-a.h5oina", "Map 2-|a|.h5oina"),
                      ("s.mib is not there.", "s|.mib is not there."), ("superconductor", "superconductor"), ("needs 2.4 GB at -0.25 nm, 1.5e-3", "needs 2.4 GB at -0.25 nm, 1.5e-3"),
                      ("nick-el_600C.h5oina", "nick-|el_|600C|.h5oina")])
    func aNameBreaksAtItsSigns(_ name: String, _ places: String) {
        #expect(LibraryWords.breakable(name).replacingOccurrences(of: "\u{200B}", with: "|") == places)
        #expect(LibraryWords.breakable(name).replacingOccurrences(of: "\u{200B}", with: "") == name)
    }

    @Test func aLongPartOfANameBreaksAnywhere() {
        #expect(LibraryWords.breakable(String(repeating: "x", count: 17)).count == 33)
    }

    @Test func datesAreEnglishInEveryRegion() {
        let german = LibraryWords.dates(for: Locale(identifier: "de_DE")), american = LibraryWords.dates(for: Locale(identifier: "en_US"))
        let now = date("2026-12-28T16:30:00")
        for locale in [german, american] {
            #expect(LibraryWords.day(date("2024-03-01T12:00:00"), now: now, calendar: calendar, locale: locale) == "1 Mar 2024")
            #expect(LibraryWords.day(date("2026-12-23T12:00:00"), now: now, calendar: calendar, locale: locale) == "Wednesday")
        }
        #expect(LibraryWords.day(date("2026-12-28T14:02:00"), now: now, calendar: calendar, locale: german) == "Today 14:02")
        #expect(LibraryWords.day(date("2026-12-28T14:02:00"), now: now, calendar: calendar, locale: american).lowercased().hasSuffix("pm"))
        #expect(LibraryWords.calendar.identifier == .gregorian)
    }
}
