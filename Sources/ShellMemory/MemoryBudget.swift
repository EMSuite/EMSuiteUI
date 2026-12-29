// The memory budget (plan 2.16): how much a scan, a spectrum image or a calculation may take on this device, by one rule for both
// apps. The kits take what it answers as a plain byte limit; none of them knows this type.
//
// Two devices, two situations:
//   Mac: the system swaps, so nothing ends the app. The limits are shares of the Mac's memory, the numbers both apps used
//     before (each case of `MemoryUse` names its source).
//   iPad: the system ends an app that passes its limit, without asking. The same shares, of what the system gives the app, and never
//     more than what is free now less a reserve. Free memory only refuses. It never resizes a tile: a tile's size groups the
//     sums of the scan, so it may depend on the device but not on the moment (4DSTEM Studio's rule of 28 August 2026).
//
// On an iPad the shares fill the whole: a quarter kept, a half for the calculation, an eighth for three tiles, an eighth in reserve.
import Foundation

/// What the memory is for.
public enum MemoryUse: CaseIterable, Sendable {
    /// Kept without being asked, to be fast: a scan kept in memory by default, the pictures of open files. A quarter
    /// (4DSTEM Studio's `KeepInMemoryDecision.defaultShareOfRAM`, Electron Microscopy Studio's `OpenItems`).
    case keptByDefault
    /// One thing the person asked for, held whole: an EELS cube once read, a processed EBSD scan, a scan kept in CuboKit. A half
    /// (`EELSOpening.memoryShare`, `PatternPipeline.processAdmission`, `ResidentCube`). A scan with Keep in memory on: ask `plan`.
    case kept
    /// What one calculation needs beside its input: parallax, ptychography. A half; on a Mac never below 1 GiB
    /// (4DSTEM Studio's `PhaseContrastMemoryBudget`). Not for the simulations: SimulatoKit has its own rule, a quarter of the memory or
    /// half of what the GPU holds (`SimulationLimits.thisMac`).
    case working
    /// The highest point while a file is read whole. On a Mac everything but 4 GiB (Electron Microscopy Studio's `RoomSizeRule`).
    case opening
}

/// What this device can give the app, as one value: read it, ask it, drop it. On an iPad it is true only for the moment it was read.
public struct MemoryBudget: Equatable, Sendable {
    public enum Device: String, Sendable {
        case mac = "Mac", iPad
    }

    public let device: Device
    /// The Mac's memory, or what the iPad gives this app in all, in bytes. The shares are of this. On an iPad it is the value at launch:
    /// the system may change the limit later, which `free` follows, but a tile must keep its size.
    public let capacity: Int
    /// What the app can still take before the system ends it; nil on a Mac, where nothing does.
    public let free: Int?
    /// The largest file that may be mapped whole; nil on a Mac. An iPad app has far less address space than a Mac app, and a
    /// mapping uses it up although it takes no memory: a larger file is read in pieces.
    public let largestMapping: Int?

    /// A Mac with `memory` bytes.
    public static func mac(memory: UInt64) -> MemoryBudget {
        MemoryBudget(device: .mac, capacity: Int(clamping: memory), free: nil, largestMapping: nil)
    }

    /// An iPad that gives the app `capacity` bytes in all and `free` bytes more now.
    public static func iPad(capacity: Int, free: Int, largestMapping: Int) -> MemoryBudget {
        MemoryBudget(device: .iPad, capacity: max(0, capacity), free: max(0, free), largestMapping: max(0, largestMapping))
    }

    private init(device: Device, capacity: Int, free: Int?, largestMapping: Int?) {
        self.device = device
        self.capacity = capacity
        self.free = free
        self.largestMapping = largestMapping
    }

    /// The same budget once `bytes` that are promised but not yet taken are counted as gone.
    func promising(_ bytes: Int) -> MemoryBudget {
        MemoryBudget(device: device, capacity: capacity, free: free.map { max(0, $0 - max(0, bytes)) }, largestMapping: largestMapping)
    }

    // MARK: The limits

    /// What stays free on an iPad for the app's own windows, pictures and Metal, an eighth. Our choice, to be measured on a real iPad.
    public var reserve: Int { device == .iPad ? capacity / 8 : 0 }

    /// What may be taken now, whatever it is for: what is free less the reserve. Nil on a Mac.
    public var spendable: Int? { free.map { max(0, $0 - reserve) } }

    /// The size of one tile of a scan read piece by piece, of which three are in memory at once: a 24th (4DSTEM Studio's
    /// `FourDArray.scanTileRows`). It does not follow the free memory.
    public var tileLimit: Int { max(1, capacity / 24) }

    /// The bytes `use` may take, with `held` bytes of the same share already taken (the scans other windows keep, what an
    /// earlier stage of a calculation still holds). The number to give a kit, once it was claimed in the ledger: two kits that only
    /// ask would each be given the same free memory.
    public func limit(for use: MemoryUse, beside held: Int = 0) -> Int {
        let held = min(max(0, held), capacity)
        let share: Int
        switch use {
        case .keptByDefault: share = capacity / 4 - held
        case .kept: share = capacity / 2 - held
        case .working: share = max(device == .mac ? 1 << 30 : 0, capacity / 2 - held)
        case .opening: share = capacity - (device == .mac ? 4 << 30 : reserve) - held
        }
        return max(0, min(share, spendable ?? .max))
    }

    /// Whether a file of `bytes` may be mapped whole. If not, it is read in pieces.
    public func mayMap(_ bytes: Int) -> Bool { bytes <= largestMapping ?? .max }

    /// Nil when `name` may take `bytes` for `use`, else the refusal to show. `instead` is what the person can do, as an order
    /// without a full stop ("Open a binned copy").
    public func refusal(of name: String, taking bytes: Int, for use: MemoryUse, beside held: Int = 0, instead: String) -> MemoryRefusal? {
        let limit = limit(for: use, beside: held)
        guard bytes > limit else { return nil }
        return MemoryRefusal(name: name, needed: bytes, available: limit, device: device,
                             fitsAlone: bytes <= empty.limit(for: use),
                             freeingHelps: bytes <= empty.limit(for: use, beside: held), mac: Self.smallestMac(holding: bytes, for: use), instead: instead)
    }

    /// Memory sizes Macs are sold with, in GB.
    static let macMemories = [8, 16, 24, 32, 36, 48, 64, 96, 128, 192, 256, 512]

    /// The smallest Mac, in GB, that gives `bytes` to `use`; nil when none does.
    static func smallestMac(holding bytes: Int, for use: MemoryUse) -> Int? {
        macMemories.first { mac(memory: UInt64($0) << 30).limit(for: use) >= bytes }
    }

    /// This device if the app took nothing at all: the best that closing files can bring.
    var empty: MemoryBudget {
        MemoryBudget(device: device, capacity: capacity, free: free.map { _ in capacity }, largestMapping: largestMapping)
    }
}
