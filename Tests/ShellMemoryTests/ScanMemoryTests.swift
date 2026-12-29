//
//  ScanMemoryTests.swift
//  Plan 2.16: memory for a scan that Metal can use in place. That it leaves the footprint is in MemoryStandInTests.
//

import Foundation
import Testing
@testable import ShellMemory

@Suite struct ScanMemoryTests {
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
}
