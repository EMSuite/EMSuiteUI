import CoreGraphics
import Foundation

extension CGRect {
    /// Whether `other` lies in this rectangle, but for rounding. (`contains(_:)` compares a union bit by bit and fails on the last one.)
    nonisolated func holds(_ other: CGRect, within slack: CGFloat = 1e-6) -> Bool {
        other.minX >= minX - slack && other.minY >= minY - slack && other.maxX <= maxX + slack && other.maxY <= maxY + slack
    }
}
