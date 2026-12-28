// How a 4D scan is read on this device: kept in memory, streamed from the file, or refused in words. Decided from sizes alone, before a
// pattern is read, so the sheet, the reader and the tests give one answer.
import Foundation

/// The sizes of a scan as it is to be read.
public struct ScanDemand: Equatable, Sendable {
    public var name: String
    /// What it takes when kept, in the type it is kept in.
    public var keptBytes: Int
    /// Rows of the scan.
    public var rows: Int
    /// What one row of the scan takes while it is read: before binning, in the type the tile is read into.
    public var bytesPerRow: Int
    /// Tiles in memory at once: the one in work, the next, and a copy of one. A scan of a single tile has no next.
    public var tilesAtOnce: Int

    public init(name: String, keptBytes: Int, rows: Int, bytesPerRow: Int, tilesAtOnce: Int = 3) {
        self.name = name
        self.keptBytes = keptBytes
        self.rows = rows
        self.bytesPerRow = bytesPerRow
        self.tilesAtOnce = tilesAtOnce
    }

    /// What reading in tiles of `rows` rows takes. A size too large for an Int is the largest Int, which fits nowhere.
    func tileBytes(rows: Int) -> Int {
        let tile = max(1, rows).multipliedReportingOverflow(by: max(0, bytesPerRow))
        guard !tile.overflow else { return .max }
        let tilesInScan = (max(1, self.rows) - 1) / max(1, rows) + 1
        let all = tile.partialValue.multipliedReportingOverflow(by: min(max(1, tilesAtOnce) - 1, tilesInScan) + 1)
        return all.overflow ? .max : all.partialValue
    }
}

/// What the person set for a scan.
public enum ScanKeeping: Sendable {
    /// Nothing: kept if it is small for this device.
    case byDefault
    /// Keep in memory is on.
    case asked
    /// Keep in memory is off.
    case never
}

public enum ScanPlan: Equatable, Sendable {
    /// Kept in memory and worked through in tiles of `tileRows` rows. `tight`: it takes more than half of a Mac's memory, so
    /// other apps get little; say so.
    case kept(tileRows: Int, tight: Bool)
    /// Read from the file in tiles of `tileRows` rows. `why` says why it is not kept, nil when nobody wanted that.
    case streamed(tileRows: Int, why: NotKept?)
    /// Not even its tiles fit.
    case refused(MemoryRefusal)
}

/// Why a scan is read from the file.
public struct NotKept: Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        /// More than is kept by default, `share` for all scans together. It would fit with Keep in memory on.
        case byDefault(share: Int)
        /// More than this device ever keeps, or its GPU holds.
        case tooLarge(most: Int)
        /// It would fit into `share` if other scans were closed; `onlyAsked`: and only with Keep in memory on.
        case besideOthers(share: Int, onlyAsked: Bool)
        /// Too little memory is free at the moment.
        case noneFree(now: Int)
    }

    public let reason: Reason
    /// What the scan would take.
    public let bytes: Int
    /// What the other scans take.
    public let held: Int
    public let device: MemoryBudget.Device

    public func message(in locale: Locale = .autoupdatingCurrent) -> String {
        func up(_ bytes: Int) -> String { MemorySize.text(bytes, rounding: .up, in: locale) }
        func down(_ bytes: Int) -> String { MemorySize.text(bytes, rounding: .down, in: locale) }
        let others = held > 0 ? ", and other scans take \(up(held))" : ""
        let why = switch reason {
        case .byDefault(let share):
            "it takes \(up(bytes)). By default this \(device.rawValue) keeps \(down(share)) of scans in memory\(others). Turn on Keep in memory to hold it anyway."
        case .tooLarge(let most):
            "\(up(bytes)) is more than the \(down(most)) this \(device.rawValue) can keep."
        case .besideOthers(let share, let onlyAsked):
            "it takes \(up(bytes)). This \(device.rawValue) keeps up to \(down(share)) of scans in memory\(others). Close other scans to make room\(onlyAsked ? " and turn on Keep in memory" : "")."
        case .noneFree(let now):
            "\(up(bytes)) is more than the \(down(now)) this \(device.rawValue) can keep now."
        }
        return "Read from the file as needed: " + why
    }
}

extension MemoryBudget {
    /// Rows of the scan read at a time. The same on every run on this device, also with little memory free, because the sums over a scan
    /// differ in their last digits with it. `gpuLimit`: the most the GPU takes for one tile (4DSTEM Studio: an eighth of its working set).
    public func tileRows(rows: Int, bytesPerRow: Int, gpuLimit: Int = .max) -> Int {
        max(1, min(rows, max(1, min(tileLimit, gpuLimit) / max(1, bytesPerRow))))
    }

    /// How `scan` is read. `held`: the scans already kept and those being opened to be kept, in other windows too. `gpuLimit`: the most the GPU holds for one kept scan, the
    /// smaller of its working set and its largest buffer. `gpuTileLimit`: as `gpuLimit` of `tileRows`.
    public func plan(_ scan: ScanDemand, keeping: ScanKeeping = .byDefault, beside held: Int = 0,
                     gpuLimit: Int = .max, gpuTileLimit: Int = .max) -> ScanPlan {
        let tileRows = tileRows(rows: scan.rows, bytesPerRow: scan.bytesPerRow, gpuLimit: gpuTileLimit)
        let tiles = scan.tileBytes(rows: tileRows)
        if let refusal = refusal(ofTiles: tiles, for: scan) { return .refused(refusal) }
        guard keeping != .never, scan.keptBytes > 0 else { return .streamed(tileRows: tileRows, why: nil) }

        // On a Mac the person may keep whatever the GPU holds. On an iPad all scans together get half, and the tiles the analyses work in
        // must fit beside them.
        let held = max(0, min(held, capacity))
        let share = device == .mac ? Int.max : capacity / 2
        let reason: NotKept.Reason? = if scan.keptBytes > min(gpuLimit, share) {
            .tooLarge(most: min(gpuLimit, share))
        } else if device == .iPad, scan.keptBytes > share - held {
            .besideOthers(share: share, onlyAsked: keeping == .byDefault && scan.keptBytes > capacity / 4)
        } else if let spendable, scan.keptBytes > spendable - tiles {
            .noneFree(now: spendable - tiles)
        } else if keeping == .byDefault, scan.keptBytes > limit(for: .keptByDefault, beside: held) {
            .byDefault(share: capacity / 4)
        } else {
            nil
        }
        if let reason { return .streamed(tileRows: tileRows, why: NotKept(reason: reason, bytes: scan.keptBytes, held: held, device: device)) }
        return .kept(tileRows: tileRows, tight: scan.keptBytes > capacity / 2)
    }

    /// Nil when `bytes` of tiles of `scan` fit now. A Mac refuses none; the one named to the person holds the tiles in half its memory.
    func refusal(ofTiles bytes: Int, for scan: ScanDemand) -> MemoryRefusal? {
        guard let spendable, bytes > spendable else { return nil }
        return MemoryRefusal(name: scan.name, needed: bytes, available: spendable, device: device, fitsAlone: bytes <= empty.spendable ?? .max,
                             freeingHelps: bytes <= empty.spendable ?? .max,
                             mac: Self.macMemories.first { bytes <= ($0 << 30) / 2 }, instead: "Open a copy with a binned or cropped detector")
    }
}
