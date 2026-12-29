// A refusal for want of memory, in words: what was wanted, what this device has for it, what to do instead.
import Foundation

public struct MemoryRefusal: Error, Equatable, Sendable, LocalizedError {
    /// What was to be read or calculated: a file's name, "The ptychography".
    public let name: String
    public let needed: Int
    public let available: Int
    public let device: MemoryBudget.Device
    /// It could fit once other files are closed and other calculations are over. Whether there are any, the app knows.
    public let fitsAlone: Bool
    /// Only free memory was missing, so giving caches back may be enough. Never on a Mac, whose limits do not follow its free memory.
    public let freeingHelps: Bool
    /// The smallest Mac that holds it, by its memory in GB; nil when none does.
    public let mac: Int?
    /// What the person can do, as an order without a full stop.
    public let instead: String

    public var errorDescription: String? { message() }

    public func message(in locale: Locale = .autoupdatingCurrent) -> String {
        let advice: String
        if fitsAlone {
            advice = "If other files are open or a calculation is running, close them or wait for it. Otherwise \(instead.prefix(1).lowercased() + instead.dropFirst())."
        } else if let mac {
            advice = "\(instead), or use a Mac with \(mac) GB."
        } else {
            advice = "\(instead): no Mac holds it whole."
        }
        return "\(name) needs about \(MemorySize.text(needed, rounding: .up, in: locale)) of memory, and this \(device.rawValue) has "
            + "\(MemorySize.text(available, rounding: .down, in: locale)) for it. \(advice)"
    }
}

/// Memory sizes in units of 2^30 and 2^20 bytes, as a device's memory is sold: "512 MB", "9.6 GB" ("9,6 GB" in German), "19 GB".
public enum MemorySize {
    /// A need is rounded up and what there is is rounded down, so that a refusal never says that 1.2 GB do not fit into 1.2 GB.
    public static func text(_ bytes: Int, rounding: FloatingPointRoundingRule = .toNearestOrAwayFromZero,
                            in locale: Locale = .autoupdatingCurrent) -> String {
        let megabytes = (Double(max(0, bytes)) / 1_048_576).rounded(rounding)
        if megabytes < 1024 { return "\(Int(megabytes)) MB" }
        let gigabytes = Double(bytes) / 1_073_741_824
        let tenths = Int((gigabytes * 10).rounded(rounding))
        if tenths >= 100 { return "\(Int(gigabytes.rounded(rounding))) GB" }
        return tenths % 10 == 0 ? "\(tenths / 10) GB" : "\(tenths / 10)\(locale.decimalSeparator ?? ".")\(tenths % 10) GB"
    }
}
