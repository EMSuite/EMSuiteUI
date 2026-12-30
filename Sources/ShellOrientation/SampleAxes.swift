//
//  SampleAxes.swift
//  Role: how a pole figure lies: which way the sample's X axis points in it and what the axes are called, so the figure can lie as the
//        map beside it. Y is always a quarter turn counter-clockwise from X, as in a sample seen from above.
//

import DiffractoOrientation
import Foundation

public nonisolated struct SampleAxes: Sendable, Equatable, Codable {
    /// A side of the figure, counter-clockwise from the right.
    public enum Side: String, Sendable, Codable, CaseIterable {
        case right, up, left, down

        var quarterTurns: Int { Side.allCases.firstIndex(of: self) ?? 0 }

        /// Where the side meets the rim, in the stereographic plane.
        var place: SIMD2<Double> {
            switch self {
            case .right: SIMD2(1, 0)
            case .up: SIMD2(0, 1)
            case .left: SIMD2(-1, 0)
            case .down: SIMD2(0, -1)
            }
        }
    }

    /// Where sample X points: to the right as orix draws it; down for a map whose X runs down the rows.
    public var x: Side
    /// "X" and "Y", or "RD" and "TD".
    public var xName: String
    public var yName: String

    public init(x: Side = .right, xName: String = "X", yName: String = "Y") {
        self.x = x
        self.xName = xName
        self.yName = yName
    }

    /// Where sample Y points.
    public var y: Side { Side.allCases[(x.quarterTurns + 1) % 4] }

    /// From the sample's frame into the figure's, whose x points right and y up.
    var turn: Rotation {
        x == .right ? .identity : Rotation.fromAxisAngle(SIMD3(0, 0, 1), 90 * Double(x.quarterTurns), degrees: true)
    }
}
