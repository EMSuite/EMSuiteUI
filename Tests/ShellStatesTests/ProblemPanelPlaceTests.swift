//
//  ProblemPanelPlaceTests.swift
//  The message over a picture stands at the edge the window asks for, clear of what is already there: at the head it leaves the lower half of
//  the pane alone, where a picture has its scale bar, zoom buttons and colour key.
//

import CoreGraphics
import Foundation
import ImageIO
import ShellSnapshotTesting
import SwiftUI
import XCTest
@testable import ShellStates

nonisolated final class ProblemPanelPlaceTests: XCTestCase {
    private static let size = CGSize(width: 568, height: 560)

    /// The rows of a white pane, from its head, that `panel` drew on.
    @MainActor private func rowsDrawn(_ panel: some View) throws -> ClosedRange<Int> {
        let width = Int(Self.size.width), height = Int(Self.size.height)
        // A test cannot draw a material: the panel's ground is the one of Reduce Transparency.
        let png = try XCTUnwrap(Snapshot.render(panel.environment(\.stateIsOpaque, true), size: Self.size, appearance: .light), "the pane renders")
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let isDrawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(origin: .zero, size: Self.size))
            return true
        }
        XCTAssertTrue(isDrawn, "no context for the pane's pixels")
        // Down the middle, where the panel is whichever width it takes. The shadow is fainter than the threshold a few points out.
        let drawn = (0..<height).filter { row in pixels[(row * width + width / 2) * 4] < 250 }
        return try XCTUnwrap(drawn.first, "no panel was drawn")...XCTUnwrap(drawn.last)
    }

    @MainActor func testThePanelStandsAtTheEdgeItIsGivenClearOfWhatIsThere() throws {
        let problem = Problem(title: "Can't open grid.dm4", reason: "The file is damaged.", waysOut: [.chooseFile, .close])
        let pane = Color.white
        let head = try rowsDrawn(pane.problemPanel(.constant(problem), topInset: 60, actions: [.chooseFile: {}]))
        XCTAssertGreaterThan(head.lowerBound, 45, "it covers the header")
        XCTAssertLessThan(head.upperBound, 280, "it reaches into the lower half")

        let foot = try rowsDrawn(pane.problemPanel(.constant(problem), bottomInset: 60, actions: [.chooseFile: {}]))
        XCTAssertGreaterThan(foot.lowerBound, 280, "it reaches into the upper half")
        XCTAssertLessThan(foot.upperBound, 525, "it covers what stands at the foot")
    }
}
