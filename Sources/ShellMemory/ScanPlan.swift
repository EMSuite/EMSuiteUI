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
    /// Tiles in memory at once: the one in work, the next, and a copy.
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
        let all = tile.partialValue.multipliedReportingOverflow(by: max(1, tilesAtOnce))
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
public enum NotKept: Equatable, Sendable {
    /// More than the `share` that is kept by default, of which other scans take `held`. It would fit with Keep in memory on.
    case aboveDefault(bytes: Int, share: Int, held: Int, device: MemoryBudget.Device)
    /// More than this device can keep. `now`: because little memory is free at the moment.
    case aboveLimit(bytes: Int, limit: Int, now: Bool, device: MemoryBudget.Device)

    public func message(in locale: Locale = .autoupdatingCurrent) -> String {
        switch self {
        case .aboveDefault(let bytes, let share, let held, let device):
            let others = held > 0 ? ", and other scans take \(MemorySize.text(held, rounding: .up, in: locale)) of it" : ""
            return "Read from the file as needed: it takes \(MemorySize.text(bytes, rounding: .up, in: locale)). By default this \(device.rawValue) keeps "
                + "\(MemorySize.text(share, rounding: .down, in: locale)) of scans in memory\(others). Turn on Keep in memory to hold it anyway."
        case .aboveLimit(let bytes, let limit, let now, let device):
            return "Read from the file as needed: \(MemorySize.text(bytes, rounding: .up, in: locale)) is more than the "
                + "\(MemorySize.text(limit, rounding: .down, in: locale)) this \(device.rawValue) can keep\(now ? " now" : "")."
        }
    }
}

extension MemoryBudget {
    /// Rows of the scan read at a time. The same on every run on this device, also with little memory free, because the sums over a scan
    /// differ in their last digits with it. `gpuLimit`: the most the GPU takes for one tile (4DSTEM Studio: an eighth of its working set).
    public func tileRows(rows: Int, bytesPerRow: Int, gpuLimit: Int = .max) -> Int {
        max(1, min(rows, max(1, min(limit(for: .tile), gpuLimit) / max(1, bytesPerRow))))
    }

    /// How `scan` is read. `held`: the scans already kept, in other windows too. `gpuLimit`: the most the GPU holds for one kept scan, the
    /// smaller of its working set and its largest buffer. `gpuTileLimit`: as `gpuLimit` of `tileRows`.
    public func plan(_ scan: ScanDemand, keeping: ScanKeeping = .byDefault, beside held: Int = 0,
                     gpuLimit: Int = .max, gpuTileLimit: Int = .max) -> ScanPlan {
        let tileRows = tileRows(rows: scan.rows, bytesPerRow: scan.bytesPerRow, gpuLimit: gpuTileLimit)
        let tiles = scan.tileBytes(rows: tileRows)
        if let refusal = refusal(ofTiles: tiles, for: scan) { return .refused(refusal) }
        guard keeping != .never, scan.keptBytes > 0 else { return .streamed(tileRows: tileRows, why: nil) }

        // On a Mac the person may keep whatever the GPU holds. On an iPad half is the most for them too, and the tiles the analyses work in
        // must fit beside the scan.
        let fixed = min(gpuLimit, device == .mac ? .max : max(0, capacity / 2 - max(0, min(held, capacity))))
        let most = min(fixed, spendable.map { max(0, $0 - tiles) } ?? .max)
        guard scan.keptBytes <= most else {
            return .streamed(tileRows: tileRows, why: .aboveLimit(bytes: scan.keptBytes, limit: most, now: most < fixed, device: device))
        }
        if keeping == .byDefault, scan.keptBytes > limit(for: .keptByDefault, beside: held) {
            return .streamed(tileRows: tileRows, why: .aboveDefault(bytes: scan.keptBytes, share: capacity / 4, held: max(0, held), device: device))
        }
        return .kept(tileRows: tileRows, tight: scan.keptBytes > capacity / 2)
    }

    /// Nil when `bytes` of tiles of `scan` fit now. A Mac refuses none; the one named to the person holds the tiles in half its memory.
    func refusal(ofTiles bytes: Int, for scan: ScanDemand) -> MemoryRefusal? {
        guard let spendable, bytes > spendable else { return nil }
        return MemoryRefusal(name: scan.name, needed: bytes, available: spendable, device: device, fitsAlone: bytes <= empty.spendable ?? .max,
                             mac: Self.macMemories.first { bytes <= ($0 << 30) / 2 }, instead: "Open a copy with a binned or cropped detector")
    }
}
