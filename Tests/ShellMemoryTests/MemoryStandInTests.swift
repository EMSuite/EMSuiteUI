//
//  MemoryStandInTests.swift
//  Plan 2.16 and 1.13: the stand-in for an iPad's limit warns, and ends a process that takes too much, with memory really taken.
//

import Foundation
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

    /// The Simulator and a Mac that plays the iPad: the budget is the stand-in's, and its free memory is measured.
    @Test func theStandInIsAskedFirst() {
        let budget = SystemMemory.budget(standIn: MemoryStandIn(memory: 64 * gib, addresses: 4 * gib))
        #expect(budget.device == .iPad && budget.capacity == 64 * gib && budget.largestMapping == 4 * gib)
        #expect(abs(64 * gib - budget.free! - SystemMemory.reading().footprint) < 64 << 20, "free is the limit less what the app takes")
        #expect(SystemMemory.reading().footprint > 1 << 20)
        #expect(SystemMemory.budget(standIn: nil) != budget)
    }

    #if !os(iOS)   // each in a process of its own, which iPadOS does not allow
    /// Memory that is written, and read once at the end: a release build leaves out writing that nobody reads.
    nonisolated static func written(_ bytes: Int) -> UnsafeMutableRawPointer {
        let memory = UnsafeMutableRawPointer.allocate(byteCount: bytes, alignment: 16384)
        memset(memory, 1, bytes)
        return memory
    }

    @Test func theFootprintFollowsMemoryThatIsWritten() async {
        await #expect(processExitsWith: .success) {
            let before = SystemMemory.reading()
            let memory = Self.written(256 << 20)
            let after = SystemMemory.reading()
            let one = memory.load(fromByteOffset: 1 << 20, as: UInt8.self)
            #expect(before.footprint > 0 && before.freeAddresses > 0)
            #expect(after.footprint - before.footprint > (240 + Int(one)) << 20)
            #expect(after.peak >= after.footprint)
        }
    }

    /// The footprint must fall, or the second try after giving caches back sees no more memory than the first.
    @Test func whatIsGivenBackLeavesTheFootprint() async {
        await #expect(processExitsWith: .success) { @MainActor in
            final class Cache {
                var numbers = [Float](repeating: 1, count: 125_000_000)
            }
            let cache = Cache(), relief = MemoryRelief()
            relief.add(cache) { cache in
                defer { cache.numbers = [] }
                return cache.numbers.count * 4
            }
            let full = SystemMemory.reading().footprint
            #expect(full > 450_000_000)
            #expect(relief.giveBack() == 500_000_000)
            #expect(SystemMemory.reading().footprint < full - 400_000_000)
        }
    }

    /// Started as an app starts it. That the launch argument reaches `start` in a debug build is seen in a run on the Simulator.
    @Test func aProcessThatTakesTooMuchIsEnded() async {
        await #expect(processExitsWith: .signal(SIGKILL)) {
            let standIn = MemoryStandIn(memory: SystemMemory.reading().footprint + (128 << 20), addresses: gib)
            await SystemMemory.start(relief: MemoryRelief(), standIn: standIn)
            let memory = Self.written(512 << 20)
            try await Task.sleep(for: .seconds(20))
            print(memory.load(fromByteOffset: 1 << 20, as: UInt8.self))
        }
    }

    /// The warning reaches the caches before the end does, and the process lives on.
    @Test func aProcessThatGivesItsCacheBackLives() async {
        await #expect(processExitsWith: .success) { @MainActor in
            final class Pieces {
                var all: [UnsafeMutableRawPointer] = []
            }
            let relief = MemoryRelief(), cache = Pieces()
            relief.add(cache) { cache in
                defer { cache.all = [] }
                cache.all.forEach { $0.deallocate() }
                return cache.all.count * (8 << 20)
            }
            let limit = SystemMemory.reading().footprint + (800 << 20)
            SystemMemory.watch(limit: limit, relief: relief)
            for _ in 0..<70 { cache.all.append(Self.written(8 << 20)) }
            var most = 0
            for _ in 0..<60 where !cache.all.isEmpty {
                cache.all.append(Self.written(8 << 20))
                most = cache.all.count
                try await Task.sleep(for: .milliseconds(50))
            }
            #expect(cache.all.isEmpty, "\(most) pieces of 8 MB and no warning")
        }
    }

    #if canImport(Metal)
    @Test(.enabled(if: MTLCreateSystemDefaultDevice().map { $0.maxBufferLength >= 512 << 20 } ?? false))
    func aProcessThatTakesTooMuchGraphicsMemoryIsEnded() async {
        await #expect(processExitsWith: .signal(SIGKILL)) {
            let relief = await MemoryRelief()
            SystemMemory.watch(limit: SystemMemory.reading().footprint + (128 << 20), relief: relief)
            let buffer = MTLCreateSystemDefaultDevice()?.makeBuffer(length: 512 << 20, options: .storageModeShared)
            if let buffer { memset(buffer.contents(), 1, buffer.length) }
            try await Task.sleep(for: .seconds(20))
            print(buffer?.length ?? 0)
        }
    }
    #endif
    #endif
}
