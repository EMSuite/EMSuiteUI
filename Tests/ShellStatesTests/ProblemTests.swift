//
//  ProblemTests.swift
//  Plan 2.22: an error is told by what it means for the file, with a way out; the technical words are kept for "Copy Details"; what the
//  person stopped is no error.
//

import Foundation
import XCTest
@testable import ShellStates

private nonisolated enum ReaderError: LocalizedError {
    case refused
    var errorDescription: String? { "scan.dm4 ends before its data does." }
}

/// Named as FormatoKit's own.
private nonisolated struct FormatoCancelled: Error {}

private nonisolated enum PlainError: Error {
    case cancelled
    case truncated(Int)
    case notFound(String)
}

private nonisolated enum DescribedError: Error, CustomStringConvertible {
    case stopped
    /// As DiffractoKit says it.
    case cancelled
    var description: String { self == .stopped ? "The template library is empty." : "The template generation was cancelled." }
}

nonisolated final class ProblemTests: XCTestCase {
    private func cocoa(_ code: Int, from underlying: NSError? = nil) -> NSError {
        NSError(domain: NSCocoaErrorDomain, code: code, userInfo: underlying.map { [NSUnderlyingErrorKey: $0] } ?? [:])
    }

    private func posix(_ code: POSIXErrorCode) -> NSError { NSError(domain: NSPOSIXErrorDomain, code: Int(code.rawValue)) }

    func testAReadersOwnSentenceStandsAsItIs() throws {
        let problem = try XCTUnwrap(Problem(.open("scan.dm4"), error: ReaderError.refused))
        XCTAssertEqual(problem.title, "Can't open scan.dm4")
        XCTAssertEqual(problem.reason, "scan.dm4 ends before its data does.")
        XCTAssertNil(problem.details, "the sentence is all there is")
        XCTAssertEqual(problem.waysOut, [.chooseFile, .showInFiles, .close])
        XCTAssertEqual(problem.copyText, "Can't open scan.dm4\nscan.dm4 ends before its data does.")
    }

    func testASystemErrorIsToldByWhatItMeans() throws {
        let cases: [(NSError, String, WayOut)] = [
            (cocoa(260), "no longer where it was", .chooseFile), (cocoa(257), "may not read it yet", .chooseFile),
            (cocoa(4353), "in iCloud", .tryAgain), (cocoa(263), "not enough free memory", .tryAgain), (cocoa(259), "damaged", .chooseFile),
            (posix(.ENOENT), "no longer where it was", .chooseFile), (posix(.EACCES), "may not read it yet", .chooseFile),
            (posix(.EIO), "stopped answering", .tryAgain), (posix(.ETIMEDOUT), "stopped answering", .tryAgain),
        ]
        for (error, words, first) in cases {
            let problem = try XCTUnwrap(Problem(.open("a.emd"), error: error))
            XCTAssertTrue(problem.reason.contains(words), "\(error.domain) \(error.code): \(problem.reason)")
            XCTAssertEqual(problem.waysOut.first, first, "\(error.domain) \(error.code)")
            XCTAssertTrue(try XCTUnwrap(problem.details).contains("\(error.domain) \(error.code)"))
        }
    }

    func testTheInnermostErrorKnowsMost() throws {
        // Cocoa calls it "no permission"; the drive says it went away.
        let problem = try XCTUnwrap(Problem(.open("a.emd"), error: cocoa(257, from: posix(.ENXIO))))
        XCTAssertTrue(problem.reason.contains("stopped answering"))
        XCTAssertTrue(try XCTUnwrap(problem.details).hasSuffix("(NSCocoaErrorDomain 257, from NSPOSIXErrorDomain \(POSIXErrorCode.ENXIO.rawValue))"))
        // An underlying error without a plain meaning leaves the outer one's.
        let odd = NSError(domain: "com.example", code: 7)
        XCTAssertTrue(try XCTUnwrap(Problem(.open("a.emd"), error: cocoa(260, from: odd))).reason.contains("no longer where it was"))
    }

    func testSavingHasItsOwnWords() throws {
        XCTAssertEqual(Problem(.save("map.png"), error: cocoa(640))?.reason, "There is no space left on the drive.")
        XCTAssertEqual(Problem(.save("map.png"), error: cocoa(642))?.reason, "The drive can only be read, not written to.")
        XCTAssertEqual(Problem(.save("map.png"), error: cocoa(513))?.waysOut, [.choosePlace, .close])
        XCTAssertEqual(Problem(.save("map.png"), error: cocoa(4))?.reason, "The folder is no longer there.")
        XCTAssertEqual(Problem(.run("Index"), error: ReaderError.refused)?.title, "Index did not finish")
    }

    func testAnUnknownSystemErrorKeepsItsSentence() throws {
        let error = NSError(domain: "NSOSStatusErrorDomain", code: -36, userInfo: [NSLocalizedDescriptionKey: "I/O error."])
        let problem = try XCTUnwrap(Problem(.open("a.emd"), error: error))
        XCTAssertEqual(problem.reason, "I/O error.")
        XCTAssertEqual(problem.details, "I/O error. (NSOSStatusErrorDomain -36)")
    }

    func testWhatThePersonStoppedIsNoProblem() {
        XCTAssertNil(Problem(.open("a.emd"), error: CancellationError()))
        XCTAssertNil(Problem(.open("a.emd"), error: cocoa(3072)))
        XCTAssertNil(Problem(.open("a.emd"), error: posix(.ECANCELED)))
        XCTAssertNil(Problem(.open("a.emd"), error: NSError(domain: NSURLErrorDomain, code: -999)))
        XCTAssertNil(Problem(files: [("a.emd", CancellationError())]))
        XCTAssertNil(Problem(files: []))
    }

    func testSeveralFilesAreOneProblem() throws {
        let one = try XCTUnwrap(Problem(files: [("a.emd", cocoa(260)), ("b.emd", CancellationError())], opened: 3))
        XCTAssertEqual(one.title, "Can't open a.emd")
        XCTAssertTrue(one.files.isEmpty)

        let two = try XCTUnwrap(Problem(files: [("a.emd", cocoa(260)), ("scan.dm4", ReaderError.refused)], opened: 3))
        XCTAssertEqual(two.title, "2 of 5 files can't be opened")
        XCTAssertEqual(two.reason, "The others are open.")
        XCTAssertEqual(two.files.map(\.name), ["a.emd", "scan.dm4"])
        XCTAssertEqual(two.files.last?.reason, "scan.dm4 ends before its data does.")
        XCTAssertTrue(two.copyText.contains("NSCocoaErrorDomain 260"))
        XCTAssertEqual(Problem(files: [("a.emd", cocoa(260)), ("scan.dm4", ReaderError.refused)])?.title, "2 files can't be opened")
    }

    func testAnErrorThatHoldsALongChainEnds() {
        var error = posix(.EIO)
        for _ in 0..<50 { error = cocoa(256, from: error) }
        XCTAssertEqual(Problem.chain(error).count, 8)
    }

    func testEveryWayOutEndsTheMessageButALookAtTheFile() {
        let ways: [WayOut] = [.tryAgain, .chooseFile, .choosePlace, .showInFiles, .openIn("4DSTEM Studio"), .other("Read Without Calibration"), .close]
        XCTAssertEqual(ways.filter { !$0.endsProblem }, [.showInFiles])
    }

    func testAKitsOwnWordForStoppedIsNoProblem() {
        XCTAssertNil(Problem(.open("a.mib"), error: FormatoCancelled()))
        XCTAssertNil(Problem(.run("Auto ID"), error: PlainError.cancelled))
        XCTAssertNil(Problem(.run("Index"), error: DescribedError.cancelled))
        XCTAssertNil(Problem(.run("Index"), error: DescribedError.stopped, wasStopped: true))
    }

    func testARealErrorThatOnlyMentionsCancelledIsShown() {
        XCTAssertNotNil(Problem(.save("a.h5"), error: PlainError.notFound("/runs/cancelled")))
        XCTAssertNotNil(Problem(.save("a.h5"), error: PlainError.notFound("the writer was already published or cancelled.")))
    }

    func testAnErrorWithoutWordsGetsAPlainSentenceAndKeepsItsName() throws {
        let problem = try XCTUnwrap(Problem(.open("a.mib"), error: PlainError.truncated(3)))
        XCTAssertEqual(problem.reason, "The file could not be read.")
        XCTAssertTrue(try XCTUnwrap(problem.details).contains("truncated(3)"))
        let described = try XCTUnwrap(Problem(.run("Index"), error: DescribedError.stopped))
        XCTAssertEqual(described.reason, "The template library is empty.")
        XCTAssertNil(described.details)
    }

    func testACalculationNamesTheFileItReadFrom() throws {
        let gone = try XCTUnwrap(Problem(.run("Index"), error: cocoa(260)))
        XCTAssertTrue(gone.reason.hasPrefix("The file is no longer where it was."))
        XCTAssertEqual(gone.waysOut, [.chooseFile, .tryAgain, .close])
        let closed = try XCTUnwrap(Problem(.run("Index"), error: cocoa(257)))
        XCTAssertEqual(closed.reason, "The app may not read the file yet. Choosing the file once gives it access.")
        XCTAssertEqual(closed.waysOut.first, .chooseFile)
        XCTAssertTrue(try XCTUnwrap(Problem(.save("a.png"), error: cocoa(4353))).reason.hasPrefix("The folder is in iCloud"))
    }
}
