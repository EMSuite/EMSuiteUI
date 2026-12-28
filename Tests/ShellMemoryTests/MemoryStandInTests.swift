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
    /// Memory that is really taken. Not from Swift's own allocation: a release build knows that nobody else sees that memory and leaves the
    /// writing out (Swift 6.3: 0 MB taken instead of 256).
    nonisolated static func taken(_ bytes: Int) throws -> ScanMemory { try #require(ScanMemory(count: bytes)) }

    /// For the messages of a failure: "512 MB".
    nonisolated static func megabytes(_ bytes: Int) -> String { "\(bytes / 1_000_000) MB" }

    @Test func theFootprintFollowsMemoryThatIsWritten() async {
        await #expect(processExitsWith: .success) {
            let before = SystemMemory.reading()
            var memory: ScanMemory? = try Self.taken(256 << 20)
            let after = withExtendedLifetime(memory) { SystemMemory.reading() }
            memory = nil
            let last = SystemMemory.reading()
            let numbers = "before \(before), with 256 MB written \(after), given back \(last)"
            #expect(before.footprint > 0 && before.freeAddresses > 0, "\(numbers)")
            #expect(after.footprint - before.footprint > 240 << 20, "\(numbers)")
            #expect(after.peak >= after.footprint, "\(numbers)")
            #expect(after.footprint - last.footprint > 240 << 20, "\(numbers)")
        }
    }

    /// The footprint must fall, or the second try after giving caches back sees no more memory than the first.
    @Test func whatIsGivenBackLeavesTheFootprint() async {
        await #expect(processExitsWith: .success) { @MainActor in
            final class Cache {
                var memory: ScanMemory?
            }
            let cache = Cache(), relief = MemoryRelief()
            relief.add(cache) { cache in
                defer { cache.memory = nil }
                return cache.memory?.bytes.count ?? 0
            }
            cache.memory = try Self.taken(500_000_000)
            let full = SystemMemory.reading().footprint
            #expect(full > 450_000_000, "\(Self.megabytes(full))")
            let given = relief.giveBack(), after = SystemMemory.reading().footprint
            #expect(given == 500_000_000)
            #expect(after < full - 400_000_000, "\(Self.megabytes(full)) before, \(Self.megabytes(after)) after")
            withExtendedLifetime(cache) {}   // `relief` holds it weakly
        }
    }

    /// Started as an app starts it. That the launch argument reaches `start` in a debug build is seen in a run on the Simulator.
    @Test func aProcessThatTakesTooMuchIsEnded() async {
        await #expect(processExitsWith: .signal(SIGKILL)) {
            let standIn = MemoryStandIn(memory: SystemMemory.reading().footprint + (128 << 20), addresses: gib)
            await SystemMemory.start(relief: MemoryRelief(), standIn: standIn)
            let memory = try Self.taken(512 << 20)
            try await Task.sleep(for: .seconds(20))
            Issue.record("alive after 20 s with \(SystemMemory.reading()) and a limit of \(Self.megabytes(standIn.memory))")
            withExtendedLifetime(memory) {}
        }
    }

    /// The warning reaches the caches before the end does, and the process lives on.
    @Test func aProcessThatGivesItsCacheBackLives() async {
        await #expect(processExitsWith: .success) { @MainActor in
            final class Pieces {
                var all: [ScanMemory] = []
            }
            let relief = MemoryRelief(), cache = Pieces()
            relief.add(cache) { cache in
                defer { cache.all = [] }
                return cache.all.count * (8 << 20)
            }
            let limit = SystemMemory.reading().footprint + (800 << 20)
            SystemMemory.watch(limit: limit, relief: relief)
            for _ in 0..<70 { cache.all.append(try Self.taken(8 << 20)) }
            var most = 0
            for _ in 0..<60 where !cache.all.isEmpty {
                cache.all.append(try Self.taken(8 << 20))
                most = cache.all.count
                try await Task.sleep(for: .milliseconds(50))
            }
            #expect(cache.all.isEmpty, "\(most) pieces of 8 MB and no warning, \(SystemMemory.reading()) of \(Self.megabytes(limit))")
        }
    }

    #if canImport(Metal)
    /// Pages that only the GPU writes are not in the footprint (macOS 27.2: 500 MB filled, none counted). `ScanMemory` must count all the same.
    @Test(.enabled(if: MTLCreateSystemDefaultDevice().map { $0.maxBufferLength >= 512 << 20 } ?? false))
    func memoryTheGraphicsChipFillsCounts() async {
        await #expect(processExitsWith: .success) {
            let size = 256 << 20, before = SystemMemory.reading().footprint
            var filled = 0
            try autoreleasepool {
                let memory = try Self.taken(size)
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
                withExtendedLifetime(buffer) {
                    filled = SystemMemory.reading().footprint
                    #expect(memory.bytes[0] == 1 && memory.bytes[size - 1] == 1)
                }
            }
            var last = SystemMemory.reading().footprint
            let start = ContinuousClock.now
            while last > filled - (240 << 20), start.duration(to: .now) < .seconds(10) {
                try await Task.sleep(for: .milliseconds(20))
                last = SystemMemory.reading().footprint
            }
            let numbers = "\(Self.megabytes(before)), filled \(Self.megabytes(filled)), let go \(Self.megabytes(last)) after \(start.duration(to: .now))"
            print("Memory the graphics chip fills: \(numbers)")
            #expect(filled - before > 240 << 20, "\(numbers)")
            #expect(filled - last > 240 << 20, "\(numbers)")
        }
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice().map { $0.maxBufferLength >= 512 << 20 } ?? false))
    func aProcessThatTakesTooMuchGraphicsMemoryIsEnded() async {
        await #expect(processExitsWith: .signal(SIGKILL)) {
            let relief = await MemoryRelief()
            let limit = SystemMemory.reading().footprint + (128 << 20)
            SystemMemory.watch(limit: limit, relief: relief)
            let buffer = MTLCreateSystemDefaultDevice()?.makeBuffer(length: 512 << 20, options: .storageModeShared)
            if let buffer { memset(buffer.contents(), 1, buffer.length) }
            try await Task.sleep(for: .seconds(20))
            Issue.record("alive after 20 s with a buffer of \(Self.megabytes(buffer?.length ?? 0)), \(SystemMemory.reading()) and a limit of \(Self.megabytes(limit))")
        }
    }
    #endif
    #endif
}
