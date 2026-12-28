// What the app gives back when memory runs short: pictures of files in the background, tiles that can be read again. Everything
// registered here can be made again from the file. A kept scan belongs here too: the reader goes on from the file.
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
    public func giveBack() -> Int {
        var total = 0
        var remaining: [@MainActor () -> Int?] = []
        for owner in owners {
            guard let bytes = owner() else { continue }
            total += bytes
            remaining.append(owner)
        }
        owners = remaining
        return total
    }

    /// Runs `attempt`; if memory refuses it, takes the caches back and tries once more. For an open the person asked for.
    public func retrying<Value>(_ attempt: () throws(MemoryRefusal) -> Value) throws(MemoryRefusal) -> Value {
        do {
            return try attempt()
        } catch {
            guard giveBack() > 0 else { throw error }
            return try attempt()
        }
    }
}
