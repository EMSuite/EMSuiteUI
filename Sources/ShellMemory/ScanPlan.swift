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
    case streamed(tileRows: Int, why: String?)
    /// Not even three tiles fit.
    case refused(MemoryRefusal)
}

extension MemoryBudget {
    /// Rows of the scan read at a time. The same on every run on this device, also with little memory free, because the sums over a scan
    /// differ in their last digits with it. `gpuLimit`: the most the GPU takes for one tile.
    public func tileRows(rows: Int, bytesPerRow: Int, gpuLimit: Int = .max) -> Int {
        max(1, min(rows, max(1, min(limit(for: .tile), gpuLimit) / max(1, bytesPerRow))))
    }

    /// How `scan` is read. `held`: the scans already kept, in other windows too. `gpuLimit`: the most the GPU holds for one kept scan, the
    /// smaller of its working set and its largest buffer. `gpuTileLimit`: the same for one tile.
    public func plan(_ scan: ScanDemand, keeping: ScanKeeping = .byDefault, beside held: Int = 0,
                     gpuLimit: Int = .max, gpuTileLimit: Int = .max) -> ScanPlan {
        let tileRows = tileRows(rows: scan.rows, bytesPerRow: scan.bytesPerRow, gpuLimit: gpuTileLimit)
        let tiles = scan.tileBytes(rows: tileRows)
        if let spendable, tiles > spendable {
            return .refused(MemoryRefusal(name: scan.name, needed: tiles, available: spendable, device: device,
                                          fitsAlone: tiles <= empty.spendable ?? .max,
                                          instead: "Open a copy with a binned or cropped detector"))
        }
        guard keeping != .never, scan.keptBytes > 0 else { return .streamed(tileRows: tileRows, why: nil) }
        let room = keepingLimit(keeping, beside: held, gpuLimit: gpuLimit, besideTiles: tiles)
        guard scan.keptBytes <= room else {
            let most = keepingLimit(.asked, beside: held, gpuLimit: gpuLimit, besideTiles: tiles)
            let size = MemorySize.text(scan.keptBytes, rounding: .up)
            let why = scan.keptBytes <= most
                ? "\(size) is more than the \(MemorySize.text(room, rounding: .down)) kept by default. Turn on Keep in memory to hold it anyway."
                : "\(size) is more than the \(MemorySize.text(most, rounding: .down)) this \(device.rawValue) can keep now."
            return .streamed(tileRows: tileRows, why: "Read from the file as needed: " + why)
        }
        return .kept(tileRows: tileRows, tight: scan.keptBytes > capacity / 2)
    }

    /// The largest scan that is kept. On a Mac the person may keep whatever the GPU holds; on an iPad the limit holds for them too, and
    /// the tiles the analyses work in must still fit beside the scan.
    private func keepingLimit(_ keeping: ScanKeeping, beside held: Int, gpuLimit: Int, besideTiles tiles: Int) -> Int {
        var room = gpuLimit
        if keeping == .byDefault { room = min(room, limit(for: .keptByDefault, beside: held)) }
        if let spendable { room = min(room, limit(for: .kept, beside: held), spendable - tiles) }
        return max(0, room)
    }
}
