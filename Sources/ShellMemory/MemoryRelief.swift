// What the app gives back when memory runs short: pictures of files in the background, tiles that can be read again. Everything
// registered here can be made again from the file. On an iPad a kept scan belongs here too, since the reader can go on from the file; not on a
// Mac, where the system only gets slower and the person asked for the scan to stay.
import Foundation

@MainActor
public final class MemoryRelief {
    /// The app's list, called when the system warns (`SystemMemory.start`).
    public static let app = MemoryRelief()

    /// One owner's answer: the bytes it gave back, nil once it is gone.
    private var owners: [@MainActor () -> Int?] = []

    public init() {}

    /// `giveBack` drops what `owner` can make again and returns its bytes. Called in the order added. It must not look through the data
    /// it drops: that brings pages back that the system had put away. The owner is held weakly.
    public func add<Owner: AnyObject>(_ owner: Owner, giveBack: @escaping @MainActor (Owner) -> Int) {
        owners.append { [weak owner] in owner.map(giveBack) }
    }

    /// Asks everyone, forgets those that are gone, and returns the bytes given back.
    @discardableResult
    public func giveBack() -> Int { emptyCaches().given }

    /// `given` by the owners, and what the system took back at once, `released`: also memory freed earlier that still counted.
    private func emptyCaches() -> (given: Int, released: Int) {
        var total = 0
        let asked = owners
        owners = []   // an owner may add another while it is asked
        var living: [@MainActor () -> Int?] = []
        for owner in asked {
            guard let bytes = owner() else { continue }
            total += bytes
            living.append(owner)
        }
        owners = living + owners
        return (total, SystemMemory.releaseFreed())
    }

    private func makesRoom() -> Bool { emptyCaches() != (0, 0) }

    /// Runs `attempt`; if an iPad refuses it for want of free memory, takes the caches back and tries once more. For what the person asked for.
    /// Nothing is given back where it cannot help: when a share is used up, when a file fits on no iPad, on a Mac.
    public func retrying<Value>(_ attempt: () throws(MemoryRefusal) -> Value) throws(MemoryRefusal) -> Value {
        do {
            return try attempt()
        } catch {
            guard error.freeingHelps, makesRoom() else { throw error }
            return try attempt()
        }
    }

    /// `ledger.open` for a scan the person opens: caches are given back before it is refused, and before a scan with Keep in memory
    /// on is read from the file for want of free memory.
    public func open(_ scan: ScanDemand, in ledger: MemoryLedger = .app, keeping: ScanKeeping = .byDefault, beside held: Int = 0,
                     gpuLimit: Int = .max, gpuTileLimit: Int = .max) throws(MemoryRefusal) -> (plan: ScanPlan, claim: MemoryClaim) {
        func attempt() throws(MemoryRefusal) -> (plan: ScanPlan, claim: MemoryClaim) {
            try ledger.open(scan, keeping: keeping, beside: held, gpuLimit: gpuLimit, gpuTileLimit: gpuTileLimit)
        }
        let first = try retrying(attempt)
        guard keeping == .asked, case .streamed(_, let why?) = first.plan, case .noneFree = why.reason, makesRoom() else { return first }
        return try attempt()
    }
}
