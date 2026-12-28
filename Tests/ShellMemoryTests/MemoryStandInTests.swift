//
//  MemoryStandInTests.swift
//  Plan 2.16 and 1.13: the stand-in for an iPad's limit warns, and ends a process that takes too much, with memory really taken.
//

import Foundation
import Synchronization
import Testing
@testable import ShellMemory
#if canImport(Metal)
import Metal
#endif

@Suite struct MemoryStandInTests {
    @Test func theArgumentsSetTheLimits() throws {
        #expect(try MemoryStandIn(arguments: ["App"]) == nil)
        #expect(try MemoryStandIn(arguments: ["App", "--memory-limit-gb", "3"]) == MemoryStandIn(memory: 3 * gib, addresses: 8 * gib))
        #expect(try MemoryStandIn(arguments: ["App", "--address-limit-gb", "4", "--memory-limit-gb", "1.5"])
            == MemoryStandIn(memory: 3 * gib / 2, addresses: 4 * gib))
        for wrong in [["--memory-limit-gb"], ["--memory-limit-gb", "three"], ["--memory-limit-gb", "0"], ["--memory-limit-gb", "nan"],
                      ["--address-limit-gb", "4"]] {
            #expect(throws: MemoryStandIn.BadArgument.self) { try MemoryStandIn(arguments: wrong) }
        }
    }

    @Test func theBudgetIsTheLimitLessTheFootprint() {
        let budget = MemoryStandIn(memory: 3 * gib, addresses: 4 * gib).budget(footprint: gib)
        #expect(budget == .iPad(capacity: 3 * gib, free: 2 * gib, largestMapping: 4 * gib))
        #expect(MemoryStandIn(memory: gib, addresses: gib).budget(footprint: 2 * gib).free == 0)
    }

    @Test func theWatchWarnsOnceAndThenEnds() {
        var watch = MemoryWatch(limit: 800)
        #expect(watch.look(footprint: 700, peak: 700) == .fine)
        #expect(watch.look(footprint: 701, peak: 701) == .warn)
        #expect(watch.look(footprint: 800, peak: 800) == .fine, "one warning each time it enters the reserve")
        #expect(watch.look(footprint: 300, peak: 800) == .fine)
        #expect(watch.look(footprint: 750, peak: 800) == .warn)
        #expect(watch.look(footprint: 300, peak: 801) == .end, "a peak between two looks counts")
    }

    @Test func theFootprintFollowsMemoryThatIsWritten() {
        let before = SystemMemory.reading()
        #expect(before.footprint > 0)
        #expect(before.freeAddresses > 0)
        let memory = UnsafeMutableRawPointer.allocate(byteCount: 256 << 20, alignment: 16384)
        memset(memory, 1, 256 << 20)
        let after = SystemMemory.reading()
        memory.deallocate()
        #expect(after.footprint - before.footprint > 200 << 20)
        #expect(after.peak >= after.footprint - (16 << 20))
    }

    #if !os(iOS)   // a process of its own: not on iPadOS
    @Test func aProcessThatTakesTooMuchIsEnded() async {
        await #expect(processExitsWith: .signal(SIGKILL)) {
            SystemMemory.watch(limit: SystemMemory.reading().footprint + (128 << 20)) {}
            let memory = UnsafeMutableRawPointer.allocate(byteCount: 512 << 20, alignment: 16384)
            memset(memory, 1, 512 << 20)
            try await Task.sleep(for: .seconds(20))
            print(memory.load(fromByteOffset: 1 << 20, as: UInt8.self))   // used, or a release build leaves the writing out
        }
    }

    /// The warning comes first, and a process that then gives its cache back lives on.
    @Test func aProcessThatGivesItsCacheBackLives() async {
        await #expect(processExitsWith: .success) {
            let limit = SystemMemory.reading().footprint + (800 << 20)
            let warned = Mutex(false)
            SystemMemory.watch(limit: limit) { warned.withLock { $0 = true } }
            var pieces: [UnsafeMutableRawPointer] = []
            for _ in 0..<60 {
                let piece = UnsafeMutableRawPointer.allocate(byteCount: 32 << 20, alignment: 16384)
                memset(piece, 1, 32 << 20)
                pieces.append(piece)
                try await Task.sleep(for: .milliseconds(60))
                if warned.withLock({ $0 }) {
                    pieces.forEach { $0.deallocate() }
                    exit(EXIT_SUCCESS)
                }
            }
            exit(EXIT_FAILURE)
        }
    }

    #if canImport(Metal)
    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func aProcessThatTakesTooMuchGraphicsMemoryIsEnded() async {
        await #expect(processExitsWith: .signal(SIGKILL)) {
            SystemMemory.watch(limit: SystemMemory.reading().footprint + (128 << 20)) {}
            let buffer = MTLCreateSystemDefaultDevice()?.makeBuffer(length: 512 << 20, options: .storageModeShared)
            if let buffer { memset(buffer.contents(), 1, buffer.length) }
            try await Task.sleep(for: .seconds(20))
        }
    }
    #endif
    #endif
}
