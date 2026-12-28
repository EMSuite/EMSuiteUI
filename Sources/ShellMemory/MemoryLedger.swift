// The ledger of memory promised but not yet taken. The system knows what the app has taken, not what it is about to take: two scans
// opened at the same moment would each see the same free memory, and together pass the limit. So a large read asks here first, and what
// it was promised counts as gone until it is in memory, where the system counts it.
//
// The budget is read again for every claim. Apple: the free memory "changes when your app does any work that affects memory", "don't
// cache it" (os_proc_available_memory).
import Foundation
import Synchronization

public final class MemoryLedger: Sendable {
    /// The app's ledger, on what the system says.
    public static let app = MemoryLedger { SystemMemory.budget() }

    private let read: @Sendable () -> MemoryBudget
    private let releaseFreed: @Sendable () -> Int
    private let promised = Mutex(0)

    /// `read` is asked at every claim and may be called from any thread.
    public convenience init(reading read: @escaping @Sendable () -> MemoryBudget) {
        self.init(reading: read, releaseFreed: SystemMemory.releaseFreed)
    }

    /// `releaseFreed` hands freed memory that still counts back to the system and returns its bytes.
    init(reading read: @escaping @Sendable () -> MemoryBudget, releaseFreed: @escaping @Sendable () -> Int) {
        self.read = read
        self.releaseFreed = releaseFreed
    }

    /// The budget now, less everything promised.
    public var budget: MemoryBudget {
        promised.withLock { read().promising($0) }
    }

    /// Promises `bytes` for `use`, or refuses in words. How to use the claim: `MemoryClaim`.
    public func claim(_ bytes: Int, for use: MemoryUse, name: String, beside held: Int = 0, instead: String) throws(MemoryRefusal) -> MemoryClaim {
        try promise(bytes) { $0.refusal(of: name, taking: bytes, for: use, beside: held, instead: instead) }
    }

    /// Promises the tiles for one pass over `scan`. Claim them when the pass starts, not when the scan is opened: an open scan at rest
    /// holds no tiles.
    public func claimTiles(of scan: ScanDemand, rows: Int) throws(MemoryRefusal) -> MemoryClaim {
        let bytes = scan.tileBytes(rows: rows)
        return try promise(bytes) { $0.refusal(ofTiles: bytes, for: scan) }
    }

    /// Plans `scan` and, if it is to be kept, promises its memory in the same step: call `filled` on the claim as the scan is read. The
    /// claim of a streamed scan is empty; each pass claims its tiles (`claimTiles`), and so does whoever fills a kept scan in large
    /// pieces. A refused plan is thrown.
    public func open(_ scan: ScanDemand, keeping: ScanKeeping = .byDefault, beside held: Int = 0, gpuLimit: Int = .max,
                     gpuTileLimit: Int = .max) throws(MemoryRefusal) -> (plan: ScanPlan, claim: MemoryClaim) {
        // Read inside the lock, here and in `promise`: memory filled in between would be missing from both the reading and the promises.
        let (plan, bytes) = promised.withLock { promised -> (ScanPlan, Int) in
            let budget = read().promising(promised)
            let plan = budget.plan(scan, keeping: keeping, beside: held, gpuLimit: gpuLimit, gpuTileLimit: gpuTileLimit)
            guard case .kept = plan, budget.free != nil else { return (plan, 0) }
            promised += scan.keptBytes
            return (plan, scan.keptBytes)
        }
        if case .refused(let refusal) = plan { throw refusal }
        return (plan, MemoryClaim(bytes, in: self))
    }

    /// Before it refuses for want of free memory, freed memory that still counts goes back to the system: the tiles of the pass before.
    private func promise(_ bytes: Int, unless refused: (MemoryBudget) -> MemoryRefusal?) throws(MemoryRefusal) -> MemoryClaim {
        do {
            return try promiseNow(bytes, unless: refused)
        } catch {
            guard error.freeingHelps, releaseFreed() > 0 else { throw error }
            return try promiseNow(bytes, unless: refused)
        }
    }

    /// Checks and promises in one step. A Mac has no free memory to count down, so nothing is promised there. On an iPad what passes the
    /// check is at most what is free, so the sum cannot overflow.
    private func promiseNow(_ bytes: Int, unless refused: (MemoryBudget) -> MemoryRefusal?) throws(MemoryRefusal) -> MemoryClaim {
        let bytes = max(0, bytes)
        let (refusal, taken) = promised.withLock { promised -> (MemoryRefusal?, Int) in
            let budget = read().promising(promised)
            if let refusal = refused(budget) { return (refusal, 0) }
            guard budget.free != nil else { return (nil, 0) }
            promised += bytes
            return (nil, bytes)
        }
        if let refusal { throw refusal }
        return MemoryClaim(taken, in: self)
    }

    /// Changes the sum by what one claim changed.
    fileprivate func add(_ bytes: Int) {
        promised.withLock { $0 += bytes }
    }
}

/// Memory promised to one reader or calculation. A byte is counted once, by the ledger while it is promised and by the system while it is
/// taken, if the holder says when it changes hands:
///   `filled` after memory was written,
///   `freeing` before memory is freed that will be taken again, a tile or a buffer between two stages: its place stays reserved,
///   `end` when nothing more will be taken. The last reference to the claim ends it too.
/// Who forgets `filled` is counted twice, which only refuses others too early. Who forgets `freeing` may lose the place to somebody else.
public final class MemoryClaim: Sendable {
    private let ledger: MemoryLedger
    /// `size`: all that was claimed. `open`: the part of it that is not taken at the moment.
    private let state: Mutex<(size: Int, open: Int)>

    fileprivate init(_ bytes: Int, in ledger: MemoryLedger) {
        self.ledger = ledger
        state = Mutex((bytes, bytes))
    }

    /// `bytes` of the claim are now in memory: written, not only allocated, because the system counts a page when it is first written.
    public func filled(_ bytes: Int) {
        change { $0.open -= min($0.open, max(0, bytes)) }
    }

    /// `bytes` of the claim are about to be freed and will be taken again.
    public func freeing(_ bytes: Int) {
        change { $0.open += min($0.size - $0.open, max(0, bytes)) }
    }

    /// Nothing more will be taken.
    public func end() {
        change { $0 = (0, 0) }
    }

    deinit { end() }

    /// The claim's part and the ledger's sum change in one step.
    private func change(_ body: (inout (size: Int, open: Int)) -> Void) {
        state.withLock { state in
            let before = state.open
            body(&state)
            ledger.add(state.open - before)
        }
    }
}
