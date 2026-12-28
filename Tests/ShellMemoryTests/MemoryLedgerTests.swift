//
//  MemoryLedgerTests.swift
//  Plan 2.16: a promise counts until the memory is in use, and ends with its claim.
//

import Foundation
import Synchronization
import Testing
@testable import ShellMemory
#if os(iOS)
import UIKit
#endif

@Suite struct MemoryLedgerTests {
    @Test func aPromiseCountsUntilTheMemoryIsInUse() throws {
        let iPad = PretendIPad(capacity: 6 * gib, app: 0)
        let ledger = iPad.ledger
        let claim = try ledger.claim(2 * gib, for: .kept, name: "a", instead: "Open a binned copy")
        #expect(ledger.budget.free == 4 * gib)
        iPad.take(gib)
        claim.filled(gib)
        #expect(ledger.budget.free == 4 * gib, "one half in memory, the other still promised")
        iPad.take(gib)
        claim.end()
        claim.end()
        claim.filled(gib)
        claim.freeing(gib)
        #expect(ledger.budget.free == 4 * gib, "after its end a claim changes nothing")
    }

    /// The tiles of the first pass were freed, but the allocator keeps them and they go on counting.
    @Test func aSecondPassGetsTheMemoryOfTheFirst() throws {
        let kept = Mutex(0)
        let ledger = MemoryLedger {
            .iPad(capacity: gib, free: gib - (200 << 20) - kept.withLock { $0 }, largestMapping: gib)
        } releaseFreed: {
            kept.withLock { kept in
                defer { kept = 0 }
                return kept
            }
        }
        let scan = ScanDemand(name: "scan.dm4", keptBytes: 100 * gib, rows: 100, bytesPerRow: 128 << 20)
        try ledger.claimTiles(of: scan, rows: 1).end()
        kept.withLock { $0 = 384 << 20 }
        try ledger.claimTiles(of: scan, rows: 1).end()
        #expect(kept.withLock { $0 } == 0)
        #expect(throws: MemoryRefusal.self, "twice the size never fits") { try ledger.claimTiles(of: scan, rows: 2) }
    }

    @Test func aClaimNeverPromisesMoreThanItsSize() throws {
        let ledger = PretendIPad(capacity: 6 * gib, app: 0).ledger
        let claim = try ledger.claim(gib, for: .kept, name: "a", instead: "Bin")
        claim.freeing(.max)
        #expect(ledger.budget.free == 5 * gib)
        claim.filled(.max)
        #expect(ledger.budget.free == 6 * gib)
        claim.freeing(gib / 2)
        #expect(ledger.budget.free == 6 * gib - gib / 2)
    }

    @Test func aClaimLetGoIsGivenBack() throws {
        let ledger = PretendIPad(capacity: 6 * gib, app: 0).ledger
        do {
            let claim = try ledger.claim(gib, for: .working, name: "a", instead: "Bin")
            #expect(ledger.budget.free == 5 * gib)
            withExtendedLifetime(claim) {}
        }
        #expect(ledger.budget.free == 6 * gib)
    }

    @Test func aRefusedClaimPromisesNothing() {
        let ledger = PretendIPad(capacity: gib, app: 0).ledger
        #expect(throws: MemoryRefusal.self) { try ledger.claim(gib, for: .kept, name: "a", instead: "Bin") }
        #expect(ledger.budget.free == gib)
    }
}

@MainActor @Suite struct MemoryReliefTests {
    final class Cache {
        var bytes: Int
        let iPad: PretendIPad
        init(_ bytes: Int, on iPad: PretendIPad) {
            self.bytes = bytes
            self.iPad = iPad
            iPad.take(bytes)
        }

        func empty() -> Int {
            defer { bytes = 0 }
            iPad.giveBack(bytes)
            return bytes
        }
    }

    @Test func everyLivingCacheIsGivenBackOnce() {
        let iPad = PretendIPad(capacity: gib, app: 0)
        let relief = MemoryRelief()
        let cache = Cache(300 << 20, on: iPad)
        var gone: Cache? = Cache(0, on: iPad)
        relief.add(cache) { $0.empty() }
        relief.add(gone!) { _ in
            Issue.record("asked after it was gone")
            return 1
        }
        gone = nil
        #expect(relief.giveBack() == 300 << 20)
        #expect(cache.bytes == 0)
        #expect(relief.giveBack() == 0)
    }

    @Test func aCacheAddedWhileOthersAreAskedIsKept() {
        let iPad = PretendIPad(capacity: gib, app: 0)
        let relief = MemoryRelief()
        let first = Cache(1, on: iPad), second = Cache(1, on: iPad)
        relief.add(first) { cache in
            if cache.bytes > 0 { relief.add(second) { $0.empty() } }
            return cache.empty()
        }
        #expect(relief.giveBack() == 1)
        #expect(relief.giveBack() == 1)
        #expect(second.bytes == 0)
    }

    /// Nothing is given back for a file that would not fit anyway.
    @Test func cachesStayWhereGivingThemBackCannotHelp() throws {
        let iPad = PretendIPad(capacity: 6 * gib, app: 0)
        let relief = MemoryRelief()
        let cache = Cache(3 * gib, on: iPad)
        relief.add(cache) { $0.empty() }
        _ = try relief.open(scan(256, 256), in: iPad.ledger, keeping: .asked)
        #expect(throws: MemoryRefusal.self) {
            try relief.retrying { () throws(MemoryRefusal) in try iPad.ledger.claim(9 * gib, for: .kept, name: "a", instead: "Bin") }
        }
        #expect(throws: MemoryRefusal.self, "the share is used up") {
            try relief.retrying { () throws(MemoryRefusal) in try iPad.ledger.claim(5 * gib / 2, for: .kept, name: "a", beside: gib, instead: "Bin") }
        }
        let mac = MemoryLedger { .mac(memory: UInt64(16 * gib)) }
        #expect(throws: MemoryRefusal.self) {
            try relief.retrying { () throws(MemoryRefusal) in try mac.claim(8 * gib, for: .kept, name: "a", beside: gib, instead: "Bin") }
        }
        #expect(cache.bytes == 3 * gib)
    }

    /// Keep in memory is on, and only a cache is in the way.
    @Test func aCacheMakesRoomForAScanToKeep() throws {
        let iPad = PretendIPad(capacity: 6 * gib, app: 0)
        let relief = MemoryRelief()
        let cache = Cache(4 * gib, on: iPad)
        relief.add(cache) { $0.empty() }
        let small = scan(128, 256)
        guard case .streamed = try relief.open(small, in: iPad.ledger, keeping: .byDefault).plan else { Issue.record("not worth a cache"); return }
        #expect(cache.bytes > 0)
        guard case .kept = try relief.open(small, in: iPad.ledger, keeping: .asked).plan else { Issue.record("kept once the cache is gone"); return }
        #expect(cache.bytes == 0)
    }

    #if os(iOS)
    @Test func aWarningOfTheSystemBringsCachesBack() {
        let iPad = PretendIPad(capacity: gib, app: 0)
        let relief = MemoryRelief()
        let cache = Cache(300 << 20, on: iPad)
        relief.add(cache) { $0.empty() }
        SystemMemory.start(relief: relief, standIn: nil)
        NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        #expect(cache.bytes == 0)
    }
    #endif

    @Test func aRefusedOpenTakesTheCachesBackAndTriesAgain() throws {
        let iPad = PretendIPad(capacity: gib, app: 0)
        let ledger = iPad.ledger
        let relief = MemoryRelief()
        let cache = Cache(600 << 20, on: iPad)
        relief.add(cache) { $0.empty() }
        let claim = try relief.retrying { () throws(MemoryRefusal) in
            try ledger.claim(400 << 20, for: .kept, name: "a", instead: "Bin")
        }
        #expect(cache.bytes == 0)
        claim.end()
        #expect(throws: MemoryRefusal.self) {
            try relief.retrying { () throws(MemoryRefusal) in try ledger.claim(gib, for: .kept, name: "a", instead: "Bin") }
        }
    }
}
