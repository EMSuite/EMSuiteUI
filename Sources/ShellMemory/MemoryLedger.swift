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

    /// Promises `bytes` for `use`, or refuses in words. Hold the claim as long as the memory: letting go of it ends the promise.
    public func claim(_ bytes: Int, for use: MemoryUse, name: String, beside held: Int = 0, instead: String) throws(MemoryRefusal) -> MemoryClaim {
        let refusal: MemoryRefusal? = promised.withLock { promised in
            if let refusal = read().promising(promised).refusal(of: name, taking: bytes, for: use, beside: held, instead: instead) { return refusal }
            promised += max(0, bytes)
            return nil
        }
        if let refusal { throw refusal }
        return MemoryClaim(bytes, in: self)
    }

    /// Plans `scan` and promises what the plan takes in the same step. Once a kept scan is in memory, call `filled(scan.keptBytes)`
    /// on the claim; the tiles stay promised as long as the claim lives. A refused plan is thrown.
    public func open(_ scan: ScanDemand, keeping: ScanKeeping = .byDefault, beside held: Int = 0, gpuLimit: Int = .max,
                     gpuTileLimit: Int = .max) throws(MemoryRefusal) -> (plan: ScanPlan, claim: MemoryClaim) {
        let (plan, bytes) = promised.withLock { promised -> (ScanPlan, Int) in
            let plan = read().promising(promised).plan(scan, keeping: keeping, beside: held, gpuLimit: gpuLimit, gpuTileLimit: gpuTileLimit)
            let bytes: Int
            switch plan {
            case .kept(let rows, _): bytes = scan.keptBytes.addingClamped(scan.tileBytes(rows: rows))
            case .streamed(let rows, _): bytes = scan.tileBytes(rows: rows)
            case .refused: bytes = 0
            }
            promised = promised.addingClamped(bytes)
            return (plan, bytes)
        }
        if case .refused(let refusal) = plan { throw refusal }
        return (plan, MemoryClaim(bytes, in: self))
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

    /// `bytes` of the promise are now in memory: written, not only allocated, because the system counts a page when it is first written.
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

private extension Int {
    func addingClamped(_ other: Int) -> Int {
        let sum = addingReportingOverflow(other)
        return sum.overflow ? .max : sum.partialValue
    }
}
