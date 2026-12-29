//
//  PadNumberPadTests.swift
//  The small number pad beside a field: its keys, its place at every window, and what a key makes of the text.
//

import CoreGraphics
import XCTest
@testable import ShellPad

nonisolated final class PadNumberPadTests: XCTestCase {
    private static let everyKeys = [PadNumberKeys(hasSeparator: false), PadNumberKeys(), PadNumberKeys(hasMinus: true), PadNumberKeys(hasSeparator: false, hasMinus: true)]

    // MARK: The keys

    func testEveryKeyIsAFingersTargetAndCoversNoOther() {
        let pad = CGRect(origin: .zero, size: PadNumberKeys.size)
        for keys in Self.everyKeys {
            let places = keys.places
            XCTAssertEqual(places.contains { $0.key == .separator }, keys.hasSeparator)
            XCTAssertEqual(places.contains { $0.key == .minus }, keys.hasMinus)
            XCTAssertEqual(Set(places.map(\.key)).count, places.count)
            for digit in 0...9 { XCTAssertTrue(places.contains { $0.key == .digit(digit) }) }
            for (index, place) in places.enumerated() {
                XCTAssertTrue(pad.holds(place.rect), "\(place)")
                XCTAssertGreaterThanOrEqual(min(place.rect.width, place.rect.height), 44)
                for other in places[(index + 1)...] { XCTAssertFalse(place.rect.intersects(other.rect), "\(place) \(other)") }
            }
        }
    }

    // MARK: The place

    /// Set Scale upright on a 13 inch iPad: the length and its units stay free over the pad, and so does the picture.
    func testInTheTrayThePadStandsUnderTheFieldAndOffThePicture() {
        var input = PadFrameLayout.Input(window: CGSize(width: 1032, height: 1376))
        input.safeArea = PadInsets(top: 78, bottom: 20)
        input.isTrayOpen = true; input.trayShowsSettings = true; input.hasVerb = true; input.toolCount = 5
        let layout = PadFrameLayout(input), row = CGRect(x: 30, y: layout.tray.minY + 157, width: 970, height: 40)
        let pad = PadNumberPadPlace.rect(field: CGRect(x: 160, y: row.minY, width: 110, height: 40), glass: layout.tray, area: CGRect(x: 0, y: 78, width: 1032, height: 1298))
        XCTAssertTrue(layout.tray.holds(pad))
        XCTAssertFalse(pad.intersects(row))
        XCTAssertFalse(pad.intersects(layout.free))
    }

    func testInThePanelThePadStandsAtItsFootOrClearOfALowField() {
        for window in [CGSize(width: 1376, height: 1032), CGSize(width: 1210, height: 834), CGSize(width: 1000, height: 700)] {
            var input = PadFrameLayout.Input(window: window)
            input.safeArea = PadInsets(top: 78, bottom: 20)
            guard let panel = PadFrameLayout(input).settings else { return XCTFail("no panel") }
            let area = CGRect(x: 0, y: 78, width: window.width, height: window.height - 78)
            for y in stride(from: panel.minY + 4, through: panel.maxY - 40, by: 7) {
                let field = CGRect(x: panel.maxX - 140, y: y, width: 110, height: 36)
                let pad = PadNumberPadPlace.rect(field: field, glass: panel, area: area)
                XCTAssertTrue(panel.holds(pad), "\(window) \(y)")
                XCTAssertFalse(pad.intersects(field), "\(window) \(y)")
            }
            let high = PadNumberPadPlace.rect(field: CGRect(x: panel.maxX - 140, y: panel.minY + 60, width: 110, height: 36), glass: panel, area: area)
            XCTAssertEqual(high.maxY, panel.maxY - 8)
            XCTAssertEqual(high.midX, panel.midX)
        }
    }

    /// Anywhere at all: on screen, and off its field. Only in the lowest window it may cover less than half of a field in the middle.
    func testThePadIsAlwaysOnScreenAndOffItsField() {
        for window in PadFrameLayoutTests.windows {
            for text in [PadTextClass.standard, .accessibility] {
                var input = PadFrameLayout.Input(window: window)
                input.safeArea = PadInsets(top: 78, bottom: 20)
                input.text = text; input.isTrayOpen = true; input.trayShowsSettings = true
                let layout = PadFrameLayout(input), area = CGRect(x: 0, y: 78, width: window.width, height: window.height - 78)
                for glass in [layout.tray, layout.settings, nil] {
                    let ground = glass ?? area
                    for x in stride(from: ground.minX, through: ground.maxX - 110, by: 40) {
                        for y in stride(from: ground.minY, through: ground.maxY - 44, by: 30) {
                            let field = CGRect(x: x, y: y, width: 110, height: 44)
                            let pad = PadNumberPadPlace.rect(field: field, glass: glass, area: area)
                            XCTAssertTrue(area.holds(pad), "\(window) \(field) \(pad)")
                            let covered = pad.part(in: field)
                            XCTAssertLessThan(min(covered.width, covered.height), window.height <= 500 ? 22 : 0.01, "\(window) \(field) \(pad)")
                        }
                    }
                }
            }
        }
    }

    func testAWindowWithoutRoomKeepsThePadFinite() {
        let pad = PadNumberPadPlace.rect(field: .zero, glass: .zero, area: .zero)
        XCTAssertEqual(pad, CGRect(origin: .zero, size: PadNumberKeys.size))
    }

    // MARK: The text

    /// The text a field shows after the keys, with the selection a text field would have.
    private func typed(_ keys: [PadNumberKey], into text: String, selected: Range<Int>, separator: String = ",") -> (text: String, selection: Range<Int>) {
        var units = Array(text.utf16), selection = selected
        for key in keys {
            for edit in PadNumberEdit.edits(for: key, text: String(decoding: units, as: UTF16.self), selection: selection, separator: separator) {
                switch edit {
                case .select(let range): selection = range
                case .insert(let text):
                    units.replaceSubrange(selection, with: Array(text.utf16))
                    selection = selection.lowerBound + text.utf16.count..<selection.lowerBound + text.utf16.count
                case .delete:
                    let range = selection.isEmpty ? max(0, selection.lowerBound - 1)..<selection.lowerBound : selection
                    units.removeSubrange(range)
                    selection = range.lowerBound..<range.lowerBound
                }
            }
        }
        return (String(decoding: units, as: UTF16.self), selection)
    }

    func testTheFirstDigitReplacesASelectedNumber() {
        XCTAssertEqual(typed([.digit(1), .digit(0), .digit(0)], into: "254,7", selected: 0..<5).text, "100")
        XCTAssertEqual(typed([.delete], into: "254,7", selected: 0..<5).text, "")
        XCTAssertEqual(typed([.delete], into: "254,7", selected: 5..<5).text, "254,")
        XCTAssertEqual(typed([.done], into: "254,7", selected: 5..<5).text, "254,7")
    }

    func testTheSeparatorIsTheRegionsAndComesOnce() {
        XCTAssertEqual(typed([.separator, .digit(5)], into: "", selected: 0..<0).text, "0,5")
        XCTAssertEqual(typed([.digit(1), .separator, .separator, .digit(5), .separator], into: "", selected: 0..<0).text, "1,5")
        XCTAssertEqual(typed([.separator, .digit(5)], into: "254,7", selected: 0..<5).text, "0,5", "the old one is replaced")
        XCTAssertEqual(typed([.separator, .digit(2)], into: "1", selected: 1..<1, separator: ".").text, "1.2")
        XCTAssertEqual(typed([.separator], into: "1.5", selected: 3..<3).text, "1.5")
        XCTAssertEqual(typed([.minus, .separator, .digit(5)], into: "", selected: 0..<0).text, "-0,5")
    }

    func testMinusChangesTheSignWhereverTheCursorIs() {
        XCTAssertEqual(typed([.minus], into: "12", selected: 2..<2).text, "-12")
        XCTAssertEqual(typed([.minus, .digit(3)], into: "12", selected: 1..<1).text, "-132")
        XCTAssertEqual(typed([.minus, .minus], into: "12", selected: 1..<1).selection, 1..<1)
        XCTAssertEqual(typed([.minus], into: "\u{2212}12", selected: 0..<3).text, "12")
        // A selected number changes its sign, and the next digit still replaces it.
        XCTAssertEqual(typed([.minus], into: "12", selected: 0..<2).text, "-12")
        XCTAssertEqual(typed([.minus, .digit(7)], into: "12", selected: 0..<2).text, "-7")
        XCTAssertEqual(typed([.digit(7), .minus], into: "12", selected: 0..<2).text, "-7")
    }
}
