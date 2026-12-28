// Memory for a scan, its tiles or a cache of them that stops counting the moment it is let go.
//
// A large Swift array, and anything else from `malloc`, goes on counting after it is freed: the allocator keeps the block for the next
// request. Measured on macOS 27.2 with 500 MB: the footprint stayed 500 MB for the 3 s that were watched, and `malloc_zone_pressure_relief`
// returned 0 and changed nothing. On an iPad the app would then be told that nothing is free, and be ended at its limit with memory it no
// longer uses. Pages asked of the system itself leave the footprint at once.
import Darwin

/// `count` bytes from the system, all 0, given back when the last reference goes. They start on a page and fill whole pages, so Metal can use
/// them in place (`makeBuffer(bytesNoCopy:)` with `mappedCount`; keep this object alive as long as the buffer).
///
/// Whoever holds it sees to it that nobody reads a byte while another writes it, as with any buffer.
public final class ScanMemory: @unchecked Sendable {
    /// The bytes asked for.
    public let bytes: UnsafeMutableRawBufferPointer
    /// The bytes taken: `bytes.count` rounded up to whole pages.
    public let mappedCount: Int

    /// Nil when `count` is not above 0, or the system has no such stretch of addresses. The memory counts from the first writing, page by
    /// page, so claim it first (`MemoryLedger.claim`).
    public init?(count: Int) {
        let page = Int(getpagesize())
        let (sum, overflow) = count.addingReportingOverflow(page - 1)
        guard count > 0, !overflow else { return nil }
        mappedCount = sum / page * page
        guard let start = mmap(nil, mappedCount, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0), start != MAP_FAILED else { return nil }
        bytes = UnsafeMutableRawBufferPointer(start: start, count: count)
    }

    deinit { munmap(bytes.baseAddress, mappedCount) }
}
