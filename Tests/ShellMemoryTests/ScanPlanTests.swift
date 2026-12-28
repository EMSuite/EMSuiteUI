//
//  ScanPlanTests.swift
//  Plan 2.16: scans of every size on an iPad that gives the app 1, 3 or 6 GB are kept, streamed or refused, and never pass the limit.
//

import Foundation
import Synchronization
import Testing
@testable import ShellMemory

/// An iPad of the test's own: it counts what is taken and remembers the most.
final class PretendIPad: Sendable {
    let capacity: Int
    private let taken: Mutex<(now: Int, peak: Int)>

    init(capacity: Int, app: Int) {
        self.capacity = capacity
        taken = Mutex((app, app))
    }

    var peak: Int { taken.withLock { $0.peak } }
    var ledger: MemoryLedger {
        MemoryLedger { [self] in .iPad(capacity: capacity, free: capacity - taken.withLock { $0.now }, largestMapping: 8 * gib) }
    }

    func take(_ bytes: Int) {
        taken.withLock {
            $0.now += bytes
            $0.peak = max($0.peak, $0.now)
        }
    }

    func giveBack(_ bytes: Int) { taken.withLock { $0.now -= bytes } }
}

/// A square scan of square uint16 patterns, read as Float32, as 4DSTEM Studio reads it.
func scan(_ positions: Int, _ detector: Int) -> ScanDemand {
    ScanDemand(name: "scan.dm4", keptBytes: positions * positions * detector * detector * 2, rows: positions,
               bytesPerRow: positions * detector * detector * 4)
}

@Suite struct ScanPlanTests {
    static let scans = [scan(12, 64), scan(64, 128), scan(128, 128), scan(128, 256), scan(256, 256), scan(512, 256), scan(1024, 256),
                        scan(256, 512), scan(256, 1024), scan(512, 2048), scan(256, 4096)]

    /// Reads `scan` as the plan says: fills it if it is kept, then makes two passes with its tiles.
    static func read(_ scan: ScanDemand, keeping: ScanKeeping, on iPad: PretendIPad, ledger: MemoryLedger) async throws(MemoryRefusal) {
        let (plan, claim) = try ledger.open(scan, keeping: keeping)
        var kept = 0
        defer { iPad.giveBack(kept) }
        let rows: Int
        switch plan {
        case .kept(let tileRows, _):
            rows = tileRows
            while kept < scan.keptBytes {
                let piece = min(64 << 20, scan.keptBytes - kept)
                iPad.take(piece)
                kept += piece
                claim.filled(piece)
                await Task.yield()
            }
        case .streamed(let tileRows, _): rows = tileRows
        case .refused(let refusal): throw refusal
        }
        for _ in 0..<2 {
            let tiles = try ledger.claimTiles(of: scan, rows: rows)
            let tile = scan.tileBytes(rows: rows) / scan.tilesAtOnce
            for _ in 0..<scan.tilesAtOnce { iPad.take(tile) }
            for _ in 0..<4 {   // one tile goes, the next comes
                iPad.giveBack(tile)
                await Task.yield()
                iPad.take(tile)
            }
            iPad.giveBack(tile * scan.tilesAtOnce)
            tiles.end()
        }
    }

    @Test(arguments: [1, 3, 6], [ScanKeeping.byDefault, .asked, .never])
    func noScanPassesTheLimit(gigabytes: Int, keeping: ScanKeeping) async {
        for scan in Self.scans {
            let app = 200 << 20
            let iPad = PretendIPad(capacity: gigabytes * gib, app: app)
            let ledger = iPad.ledger
            let tiles = scan.tileBytes(rows: ledger.budget.tileRows(rows: scan.rows, bytesPerRow: scan.bytesPerRow))
            let fits = tiles <= iPad.capacity - iPad.capacity / 8 - app
            do {
                try await Self.read(scan, keeping: keeping, on: iPad, ledger: ledger)
                #expect(fits, "\(scan) was read")
            } catch {
                #expect(!fits, "refused although three tiles fit: \(error.message())")
            }
            #expect(iPad.peak <= iPad.capacity - iPad.capacity / 8, "\(scan) went into the reserve")
            #expect(ledger.budget.free == iPad.capacity - app, "everything is given back")
        }
    }

    /// Eight windows open at once. Without the promises each would see the same free memory.
    @Test(arguments: [1, 3, 6])
    func scansOpenedTogetherDoNotPassTheLimit(gigabytes: Int) async {
        let iPad = PretendIPad(capacity: gigabytes * gib, app: 100 << 20)
        let ledger = iPad.ledger
        let one = scan(64, gigabytes == 1 ? 128 : 256)
        let read = await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<8 {
                group.addTask { (try? await Self.read(one, keeping: .asked, on: iPad, ledger: ledger)) != nil }
            }
            return await group.reduce(0) { $0 + ($1 ? 1 : 0) }
        }
        #expect(read > 0)
        #expect(iPad.peak <= iPad.capacity - iPad.capacity / 8)
    }

    @Test func twoScansSeeEachOthersPromise() throws {
        let iPad = PretendIPad(capacity: 6 * gib, app: 0)
        let ledger = iPad.ledger
        let half = ScanDemand(name: "a", keptBytes: 3 * gib, rows: 256, bytesPerRow: 1 << 20)
        let first = try ledger.open(half, keeping: .asked)
        guard case .kept = first.plan else { Issue.record("the first is kept"); return }
        let second = try ledger.open(half, keeping: .asked)
        guard case .streamed(_, let why?) = second.plan else { Issue.record("the second is streamed"); return }
        #expect(why.message(in: english) == "Read from the file as needed: 3 GB is more than the 1.5 GB this iPad can keep now.")
    }

    /// What a Mac does today: the tile of `FourDArray.scanTileRows`, a quarter by default, whatever the GPU holds when asked.
    @Test func aMacReadsAsBefore() {
        let mac = MemoryBudget.mac(memory: UInt64(64 * gib))
        let large = scan(512, 256)   // 32 GB kept, 128 MB a row
        #expect(mac.tileRows(rows: 512, bytesPerRow: large.bytesPerRow) == 21)
        #expect(mac.tileRows(rows: 512, bytesPerRow: large.bytesPerRow, gpuLimit: gib) == 8)
        #expect(mac.tileRows(rows: 512, bytesPerRow: .max) == 1)
        #expect(mac.plan(scan(256, 256)) == .kept(tileRows: 42, tight: false), "8 GB on 64 GB")
        #expect(mac.plan(scan(256, 256), beside: 9 * gib) != .kept(tileRows: 42, tight: false))
        #expect(mac.plan(large, keeping: .asked, gpuLimit: 48 * gib) == .kept(tileRows: 21, tight: false))
        #expect(MemoryBudget.mac(memory: UInt64(48 * gib)).plan(large, keeping: .asked) == .kept(tileRows: 16, tight: true))
        #expect(mac.plan(large, keeping: .never) == .streamed(tileRows: 21, why: nil))
        #expect(mac.plan(large, keeping: .asked, gpuTileLimit: gib) == .kept(tileRows: 8, tight: false))
        guard case .streamed(_, .some) = mac.plan(large, keeping: .asked, gpuLimit: 30 * gib) else { Issue.record("above the GPU's limit"); return }
        guard case .streamed(1, _) = MemoryBudget.mac(memory: UInt64(8 * gib)).plan(scan(512, 2048)) else { Issue.record("a Mac refuses no scan"); return }
    }

    @Test func aScanReadFromTheFileSaysWhy() {
        let iPad = MemoryBudget.iPad(capacity: 6 * gib, free: 6 * gib, largestMapping: 8 * gib)
        func why(_ plan: ScanPlan) -> String? {
            guard case .streamed(_, let why) = plan else { return nil }
            return why?.message(in: english)
        }
        #expect(why(iPad.plan(scan(128, 256))) == "Read from the file as needed: it takes 2 GB. "
            + "By default this iPad keeps 1.5 GB of scans in memory. Turn on Keep in memory to hold it anyway.")
        #expect(iPad.plan(scan(128, 256), keeping: .asked) == .kept(tileRows: 8, tight: false))
        for keeping in [ScanKeeping.byDefault, .asked] {
            #expect(why(iPad.plan(scan(256, 256), keeping: keeping)) == "Read from the file as needed: 8 GB is more than the 3 GB this iPad can keep.")
        }
        #expect(why(iPad.plan(scan(128, 256), keeping: .asked, beside: 5 * gib / 2)) == "Read from the file as needed: it takes 2 GB. "
            + "This iPad keeps up to 3 GB of scans in memory, and other scans take 2.5 GB. Close other scans to make room.")
        #expect(why(iPad.plan(scan(128, 256), beside: 5 * gib / 2))?.hasSuffix("Close other scans to make room and turn on Keep in memory.") == true)
        let busy = MemoryBudget.iPad(capacity: 6 * gib, free: 3 * gib, largestMapping: 8 * gib)
        #expect(why(busy.plan(scan(256, 256), keeping: .asked)) == "Read from the file as needed: 8 GB is more than the 3 GB this iPad can keep.",
                "closing files would not help, so not now")
        #expect(why(MemoryBudget.mac(memory: UInt64(64 * gib)).plan(scan(256, 256), beside: 16 * gib)) == "Read from the file as needed: it takes 8 GB. "
            + "By default this Mac keeps 16 GB of scans in memory, and other scans take 16 GB. Turn on Keep in memory to hold it anyway.")
    }

    @Test func aFullIPadAsksToCloseFiles() {
        let large = scan(256, 1024)   // a row of 1 GB
        let full = MemoryBudget.iPad(capacity: 6 * gib, free: 2 * gib, largestMapping: 8 * gib)
        guard case .refused(let refusal) = full.plan(large) else { Issue.record("three rows of 1 GB do not fit into 1.25 GB"); return }
        #expect(refusal.message(in: english) == "scan.dm4 needs about 3 GB of memory, and this iPad has 1.2 GB for it. "
            + "If other files are open, close them. Otherwise open a copy with a binned or cropped detector.")
    }

    @Test func aTileKeepsItsSizeWhenMemoryRunsLow() {
        for free in [6 * gib, gib, 0] {
            let iPad = MemoryBudget.iPad(capacity: 6 * gib, free: free, largestMapping: 8 * gib)
            #expect(iPad.tileRows(rows: 256, bytesPerRow: 64 << 20) == 4)
        }
    }

    /// 2 GB would fit into what is free, but not with three tiles of 256 MB beside them.
    @Test func aKeptScanLeavesRoomForTheTiles() {
        func plan(free: Int) -> ScanPlan {
            MemoryBudget.iPad(capacity: 6 * gib, free: free, largestMapping: 8 * gib).plan(scan(128, 256), keeping: .asked)
        }
        let needed = 2 * gib + 3 * (256 << 20) + 6 * gib / 8
        #expect(plan(free: needed) == .kept(tileRows: 8, tight: false))
        #expect(plan(free: needed - 1) == .streamed(tileRows: 8, why: NotKept(reason: .noneFree(now: 2 * gib - 1), bytes: 2 * gib, held: 0, device: .iPad)))
    }

    /// A calculation that frees memory between two stages keeps its claim, and the space stays its own.
    @Test func aCalculationKeepsItsPlaceUntilItIsOver() throws {
        let iPad = PretendIPad(capacity: 6 * gib, app: 200 << 20)
        let ledger = iPad.ledger
        let calculation = try ledger.claim(2 * gib, for: .working, name: "The ptychography", instead: "Bin")
        iPad.take(2 * gib)
        iPad.giveBack(3 * gib / 2)
        let rest = ledger.budget.limit(for: .kept)
        try ledger.claim(rest, for: .kept, name: "a", instead: "Bin").end()
        iPad.take(rest)
        iPad.take(3 * gib / 2)
        #expect(iPad.peak <= iPad.capacity - iPad.capacity / 8)
        calculation.end()
    }

    /// Two passes of three tiles each are down to one tile for a moment: that space stays theirs.
    @Test func aPassKeepsThePlaceOfATileItFrees() throws {
        let iPad = PretendIPad(capacity: 6 * gib, app: 200 << 20)
        let ledger = iPad.ledger
        let one = scan(256, 256)
        let passes = try (0..<2).map { _ in try ledger.claimTiles(of: one, rows: 4) }
        iPad.take(2 * one.tileBytes(rows: 1))
        var others: [MemoryClaim] = []
        for use in [MemoryUse.kept, .working] {
            let bytes = ledger.budget.limit(for: use)
            others.append(try ledger.claim(bytes, for: use, name: "a", instead: "Bin"))
            iPad.take(bytes)
            others.last?.end()
        }
        iPad.take(2 * one.tileBytes(rows: 4) - 2 * one.tileBytes(rows: 1))
        #expect(iPad.peak <= iPad.capacity - iPad.capacity / 8)
        withExtendedLifetime(passes) {}
    }

    @Test func aScanTooLargeForAnyIPadDoesNotAskToCloseFiles() {
        guard case .refused(let refusal) = MemoryBudget.iPad(capacity: gib, free: gib / 2, largestMapping: gib).plan(scan(256, 1024)) else {
            Issue.record("three rows of 1 GB do not fit into 1 GB")
            return
        }
        #expect(refusal.message(in: english).hasSuffix("Open a copy with a binned or cropped detector, or use a Mac with 8 GB."))
    }

    @Test func scansReadFromTheFileTakeNothingWhileTheyRest() throws {
        let ledger = PretendIPad(capacity: 6 * gib, app: 200 << 20).ledger
        let before = ledger.budget
        let open = try (0..<10).map { _ in try ledger.open(scan(256, 256), keeping: .never) }
        #expect(ledger.budget == before)
        withExtendedLifetime(open) {}
        let pass = try ledger.claimTiles(of: scan(256, 256), rows: 4)
        #expect(ledger.budget.free == before.free! - (768 << 20))
        pass.end()
    }

    /// A size from a broken header must not stop the ledger of a Mac, which refuses no scan.
    @Test func aBrokenSizeDoesNotStopTheNextClaimOnAMac() throws {
        let ledger = MemoryLedger { .mac(memory: UInt64(64 * gib)) }
        let broken = try ledger.open(ScanDemand(name: "broken.h5", keptBytes: .max, rows: 4, bytesPerRow: .max), keeping: .asked)
        let next = try ledger.claim(1, for: .kept, name: "a", instead: "Bin")
        withExtendedLifetime((broken, next)) {}
    }

    @Test func aSizeBeyondCountingIsRefused() {
        let absurd = ScanDemand(name: "broken.h5", keptBytes: .max, rows: .max, bytesPerRow: .max)
        guard case .refused = MemoryBudget.iPad(capacity: gib, free: gib, largestMapping: gib).plan(absurd) else { Issue.record("not refused"); return }
        #expect(throws: MemoryRefusal.self) { try PretendIPad(capacity: gib, app: 0).ledger.open(absurd) }
    }
}
