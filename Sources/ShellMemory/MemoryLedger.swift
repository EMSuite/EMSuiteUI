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
    private let promised = Mutex(0)

    /// `read` is asked at every claim and may be called from any thread.
    public init(reading read: @escaping @Sendable () -> MemoryBudget) {
        self.read = read
    }

    /// The budget now, less everything promised.
    public var budget: MemoryBudget {
        promised.withLock { read().promising($0) }
    }

    /// Promises `bytes` for `use`, or refuses in words. Memory that stays taken: call `filled` or `end` once it is written, from then on the
    /// system counts it. A calculation or a read that frees memory and takes it again: hold the claim until it is over, without `filled`,
    /// or somebody else is given the space in between.
    public func claim(_ bytes: Int, for use: MemoryUse, name: String, beside held: Int = 0, instead: String) throws(MemoryRefusal) -> MemoryClaim {
        try promise(bytes) { $0.refusal(of: name, taking: bytes, for: use, beside: held, instead: instead) }
    }

    /// Promises the tiles for one pass over `scan`. Claim them when the pass starts, not when the scan is opened, and hold the claim until
    /// the pass is over, without calling `filled`: a pass frees one tile before it takes the next, and nobody else may take that space.
    /// While it runs its tiles count twice, as promised and as taken, which can only refuse more.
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

    /// Checks and promises in one step. A Mac has no free memory to count down, so nothing is promised there. On an iPad what passes the
    /// check is at most what is free, so the sum cannot overflow.
    private func promise(_ bytes: Int, unless refused: (MemoryBudget) -> MemoryRefusal?) throws(MemoryRefusal) -> MemoryClaim {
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

    fileprivate func settle(_ bytes: Int) {
        promised.withLock { $0 = max(0, $0 - bytes) }
    }
}

/// Memory promised to one reader. Ends with its last reference.
public final class MemoryClaim: Sendable {
    private let ledger: MemoryLedger
    private let open: Mutex<Int>

    fileprivate init(_ bytes: Int, in ledger: MemoryLedger) {
        self.ledger = ledger
        open = Mutex(max(0, bytes))
    }

    /// `bytes` of the promise are now in memory to stay: written, not only allocated, because the system counts a page when it is first written.
    public func filled(_ bytes: Int) {
        let settled = open.withLock { open in
            let settled = min(open, max(0, bytes))
            open -= settled
            return settled
        }
        ledger.settle(settled)
    }

    /// Ends the promise: everything is in memory, or nothing more will be.
    public func end() { filled(.max) }

    deinit { end() }
}
