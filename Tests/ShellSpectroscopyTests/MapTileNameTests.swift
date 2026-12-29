//
//  MapTileNameTests.swift
//  The words on a map's plate where the tile is too small for all of them, and the dot before them.
//

@testable import ShellSpectroscopy
import SwiftUI
import XCTest

nonisolated final class MapTileNameTests: XCTestCase {
    /// The unit goes first, what a map lacks never does. Red under: a word cut in the middle ("Mg 57 net co…"), or "Mg no".
    func testANameAndAReadingAreShortenedByWholeWords() {
        XCTAssertEqual(MapTileName.shortDetail("Kα \u{00B7} net counts"), "Kα")
        XCTAssertEqual(MapTileName.shortDetail("Kα"), "Kα")
        XCTAssertNil(MapTileName.shortDetail(nil))
        XCTAssertEqual(MapTileName.wholeDetail("\u{2212}1.2 to 8.1 eV"), "\u{2212}1.2 to 8.1 eV", "the map's range stands under its name rather than nowhere")
        XCTAssertNil(MapTileName.wholeDetail("Kα \u{00B7} net counts"), "the settings beside the maps say it")
        XCTAssertNil(MapTileName.wholeDetail(nil))
        XCTAssertEqual(MapTileName.shortReading("Mg 57 net counts"), "Mg 57")
        XCTAssertEqual(MapTileName.shortReading("HAADF 1234 intensity"), "HAADF 1234")
        XCTAssertEqual(MapTileName.shortReading("Mg \u{2212}0,3 wt%"), "Mg \u{2212}0,3")
        XCTAssertEqual(MapTileName.shortReading("Mg no at% in this pixel alone"), "Mg no at%")
        XCTAssertEqual(MapTileName.shortReading("Mg 57"), "Mg 57")
    }

    /// Full: the map is in the colour mix; a ring: it is not. Red under: one dot for both.
    @MainActor func testTheDotIsFullInTheMixAndARingOutsideIt() throws {
        func middle(isFull: Bool) throws -> [UInt8] {
            let renderer = ImageRenderer(content: MapColourDot(color: Color(.sRGB, red: 1, green: 0, blue: 0), isFull: isFull))
            renderer.scale = 4
            let image = try XCTUnwrap(renderer.cgImage)
            var pixel = [UInt8](repeating: 0, count: 4)
            let context = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: -image.width / 2, y: -image.height / 2, width: image.width, height: image.height))
            return pixel
        }
        let full = try middle(isFull: true)
        XCTAssertGreaterThan(full[0], 240); XCTAssertLessThan(full[1], 15); XCTAssertEqual(full[3], 255)
        XCTAssertEqual(try middle(isFull: false)[3], 0, "the plate shows through")
    }
}
