// A refusal for want of memory, in words: what was wanted, what this device has for it, what to do instead.
import Foundation

public struct MemoryRefusal: Error, Equatable, Sendable, LocalizedError {
    /// What was to be read or calculated: a file's name, "The ptychography".
    public let name: String
    public let needed: Int
    public let available: Int
    public let device: MemoryBudget.Device
    /// It would fit if nothing else were open.
    public let fitsAlone: Bool
    /// What the person can do, as an order without a full stop.
    public let instead: String

    public var errorDescription: String? { message }

    public var message: String {
        let bigger = device == .mac ? "a Mac with more memory" : "a Mac"
        let advice = fitsAlone ? "Close other files first, or do this: \(instead.prefix(1).lowercased() + instead.dropFirst())."
            : "\(instead), or use \(bigger)."
        return "\(name) needs about \(MemorySize.text(needed, rounding: .up)) of memory, and this \(device.rawValue) has "
            + "\(MemorySize.text(available, rounding: .down)) for it. \(advice)"
    }
}

/// Memory sizes in units of 2^30 and 2^20 bytes, as a device's memory is sold: "512 MB", "9.6 GB", "19 GB".
public enum MemorySize {
    /// A need is rounded up and what there is is rounded down, so that a refusal never says that 1.2 GB do not fit into 1.2 GB.
    public static func text(_ bytes: Int, rounding: FloatingPointRoundingRule = .toNearestOrAwayFromZero) -> String {
        let megabytes = (Double(max(0, bytes)) / 1_048_576).rounded(rounding)
        if megabytes < 1024 { return "\(Int(megabytes)) MB" }
        let gigabytes = Double(bytes) / 1_073_741_824
        let tenths = Int((gigabytes * 10).rounded(rounding))
        if tenths >= 100 { return "\(Int(gigabytes.rounded(rounding))) GB" }
        return tenths % 10 == 0 ? "\(tenths / 10) GB" : "\(tenths / 10).\(tenths % 10) GB"
    }
}
