// Memory for a scan, its tiles or a cache of them that counts in full from the start and stops counting the moment it is let go.
//
// Measured on macOS 27.2, 500 MB each; an iPad was not measured:
// - A Swift array, or a block from `malloc`, goes on counting after it is freed, for the 3 s that were watched: the allocator keeps it for the
//   next request, and `malloc_zone_pressure_relief` returned 0 and changed nothing. An iPad app would be told that nothing is free.
// - Pages from the system leave the footprint at once. But pages that only the GPU has written are not in it at all, and the app would be
//   told that they are free. So every page is written once here.
// - A Metal buffer of Metal's own leaves the footprint between 0.1 s and 1.1 s after it is let go.
import Darwin

/// `count` bytes from the system, all 0. All of it counts as soon as it exists: claim it first (`MemoryLedger.claim`), then make it, then tell
/// the claim (`filled(mappedCount)`).
///
/// It starts on a page and fills whole pages, so Metal can use it in place. The GPU may need it longer than the app does, so let the buffer
/// hold it, in `makeBuffer(bytesNoCopy:length:options:deallocator:)`: `bytes.baseAddress!`, `mappedCount`, and
/// `{ _, _ in withExtendedLifetime(memory) {} }` as the deallocator.
///
/// Whoever holds it sees to it that nobody reads a byte while another writes it, as with any buffer.
public final class ScanMemory: @unchecked Sendable {
    /// The bytes asked for. Valid only as long as this object lives: keep it with `withExtendedLifetime` while they are used.
    public let bytes: UnsafeMutableRawBufferPointer
    /// The bytes taken: `bytes.count` rounded up to whole pages.
    public let mappedCount: Int

    /// Nil when `count` is not above 0, or the system has no such stretch of addresses. Not on the main thread for a scan: it writes to every
    /// page, 1.5 to 1.9 s for 4 GB in a measurement on Linux.
    public init?(count: Int) {
        let page = Int(getpagesize())
        let (sum, overflow) = count.addingReportingOverflow(page - 1)
        guard count > 0, !overflow else { return nil }
        mappedCount = sum / page * page
        guard let start = mmap(nil, mappedCount, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0), start != MAP_FAILED else { return nil }
        bytes = UnsafeMutableRawBufferPointer(start: start, count: count)
        for offset in stride(from: 0, to: mappedCount, by: page) { start.storeBytes(of: 0, toByteOffset: offset, as: UInt8.self) }
    }

    deinit { munmap(bytes.baseAddress, mappedCount) }
}
