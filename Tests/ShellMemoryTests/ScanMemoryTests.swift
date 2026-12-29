//
//  ScanMemoryTests.swift
//  Plan 2.16: memory for a scan that Metal can use in place. That it is counted and given back is measured here on an iPad, on
//  a Mac in MemoryStandInTests.
//

import Foundation
import Testing
@testable import ShellMemory
#if canImport(Metal)
import Metal
#endif

/// One at a time, and 32 MB at most: another test of this process reads the footprint too.
@Suite(.serialized) struct ScanMemoryTests {
    @Test func itHoldsWhatWasAskedForInWholePages() throws {
        let page = Int(getpagesize())
        for (count, pages) in [(1, 1), (page, 1), (page + 1, 2)] {
            let memory = try #require(ScanMemory(count: count))
            #expect(memory.bytes.count == count && memory.mappedCount == pages * page)
            #expect(Int(bitPattern: memory.bytes.baseAddress) % page == 0)
            #expect(memory.bytes.allSatisfy { $0 == 0 })
            memory.bytes[count - 1] = 7
            #expect(memory.bytes[count - 1] == 7)
        }
    }

    @Test func aSizeThatCannotBeIsNil() {
        for count in [0, -1, .min, .max, .max / 2] { #expect(ScanMemory(count: count) == nil, "\(count)") }
    }

    #if os(iOS)
    // In the test's own process, because iPadOS allows no other. Not on a Mac: there `swift test` draws the library's pictures in the same
    // process, and their memory would disturb the measurement.
    @Test func itCountsFromTheStartAndStopsWhenItIsLetGo() throws {
        let before = SystemMemory.reading().footprint
        var memory = ScanMemory(count: 32 << 20)
        try #require(memory?.bytes.count == 32 << 20)
        let with = withExtendedLifetime(memory) { SystemMemory.reading().footprint }
        memory = nil
        let after = SystemMemory.reading().footprint
        let numbers = "\(before) bytes before, \(with) with 32 MB, \(after) after"
        #expect(with - before > 24 << 20, "\(numbers)")
        #expect(with - after > 24 << 20, "\(numbers)")
    }

    /// Metal uses the memory in place, on an iPad too. (Over a Swift array the same call ends the program in the iPad Simulator, CuboKit issue 128.)
    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func theGraphicsChipFillsItInPlaceAndLetsItGo() async throws {
        let filled = try autoreleasepool { try footprintWithMemoryTheGraphicsChipFilled(32 << 20) }
        let (last, time) = try await footprintOnceBelow(filled - (24 << 20))
        #expect(filled - last > 24 << 20, "\(filled) bytes with 32 MB filled, \(last) after \(time)")
    }
    #endif
}

#if canImport(Metal)
/// The footprint while `size` bytes of `ScanMemory`, filled by the GPU through a buffer over them, are held. Nothing holds them afterwards.
func footprintWithMemoryTheGraphicsChipFilled(_ size: Int) throws -> Int {
    let memory = try #require(ScanMemory(count: size))
    let device = try #require(MTLCreateSystemDefaultDevice())
    let made = device.makeBuffer(bytesNoCopy: memory.bytes.baseAddress!, length: memory.mappedCount, options: .storageModeShared,
                                 deallocator: { _, _ in withExtendedLifetime(memory) {} })
    let buffer = try #require(made)
    let commands = try #require(device.makeCommandQueue()?.makeCommandBuffer())
    let blit = try #require(commands.makeBlitCommandEncoder())
    blit.fill(buffer: buffer, range: 0..<size, value: 1)
    blit.endEncoding()
    commands.commit()
    commands.waitUntilCompleted()
    return withExtendedLifetime(buffer) {
        #expect(memory.bytes[0] == 1 && memory.bytes[size - 1] == 1)
        return SystemMemory.reading().footprint
    }
}

/// The first footprint at or below `limit`, or the last one after 10 s, and the time it took.
func footprintOnceBelow(_ limit: Int) async throws -> (footprint: Int, time: Duration) {
    let start = ContinuousClock.now
    while true {
        let footprint = SystemMemory.reading().footprint, time = start.duration(to: .now)
        if footprint <= limit || time > .seconds(10) { return (footprint, time) }
        try await Task.sleep(for: .milliseconds(20))
    }
}
#endif
