// The stand-in for an iPad's memory limit, for tests: the Simulator has the Mac's memory and stops nothing. Debug builds only; the
// arguments do nothing in a release build.
//
//   --memory-limit-gb 3         the app gets 3 GB: the budget is that iPad's, a warning comes when the app enters the reserve, and the app
//                               is ended when it passes the limit, as iPadOS does
//   --address-limit-gb 8        no file larger than 8 GB is mapped whole (8 when only the first is given). For each file, not in all:
//                               a real iPad has less left after each mapping
//
// A Mac build started with them plays the iPad too. We test with 1, 3 and 6 GB, a cautious choice of our own: Apple publishes no limits.
import Foundation

/// The two limits.
struct MemoryStandIn: Equatable, Sendable {
    var memory: Int
    var addresses: Int

    /// What the Simulator gets without arguments: a budget, but nothing that ends the app.
    static let simulator = MemoryStandIn(memory: 3 << 30, addresses: 8 << 30)

    struct BadArgument: Error, Equatable {
        var text: String
    }

    /// The limits `arguments` ask for, nil when they ask for none. A value that is not a size is an error: a test that runs without the limit
    /// it asked for would prove nothing.
    init?(arguments: [String]) throws(BadArgument) {
        let memory = try Self.bytes(after: "--memory-limit-gb", in: arguments)
        let addresses = try Self.bytes(after: "--address-limit-gb", in: arguments)
        guard let memory else {
            guard addresses == nil else { throw BadArgument(text: "--address-limit-gb needs --memory-limit-gb") }
            return nil
        }
        self.init(memory: memory, addresses: addresses ?? Self.simulator.addresses)
    }

    init(memory: Int, addresses: Int) {
        self.memory = memory
        self.addresses = addresses
    }

    private static func bytes(after name: String, in arguments: [String]) throws(BadArgument) -> Int? {
        guard let index = arguments.firstIndex(of: name) else { return nil }
        guard index + 1 < arguments.count, let gigabytes = Double(arguments[index + 1]), gigabytes > 0, gigabytes <= 1024 else {
            throw BadArgument(text: "\(name) needs a size in GB, for example \(name) 3")
        }
        return Int(gigabytes * 1_073_741_824)
    }

    /// The budget of this iPad for an app that takes `footprint` bytes now.
    func budget(footprint: Int) -> MemoryBudget {
        .iPad(capacity: memory, free: memory - footprint, largestMapping: addresses)
    }
}

/// Watches the app's footprint against the limit.
struct MemoryWatch {
    enum Verdict: Equatable {
        case fine, warn, end
    }

    let limit: Int
    private var warned = false

    init(limit: Int) {
        self.limit = limit
    }

    /// `peak`: the highest footprint so far, so that a peak between two looks counts too. One warning each time the app enters the reserve.
    mutating func look(footprint: Int, peak: Int) -> Verdict {
        if max(footprint, peak) > limit { return .end }
        guard footprint > limit - limit / 8 else {
            warned = false
            return .fine
        }
        defer { warned = true }
        return warned ? .fine : .warn
    }
}
