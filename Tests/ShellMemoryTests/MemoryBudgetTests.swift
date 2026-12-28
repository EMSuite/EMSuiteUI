//
//  MemoryBudgetTests.swift
//  Plan 2.16: the Mac's limits are the numbers both apps used before; an iPad's follow what the system gives the app.
//

import Foundation
import Testing
@testable import ShellMemory

let gib = 1 << 30
let english = Locale(identifier: "en_US")

@Suite struct MemoryBudgetTests {
    @Test(arguments: [8, 16, 64, 128])
    func aMacKeepsTheLimitsOfBothApps(gigabytes: Int) {
        let mac = MemoryBudget.mac(memory: UInt64(gigabytes * gib))
        #expect(mac.limit(for: .keptByDefault) == gigabytes * gib / 4)
        #expect(mac.limit(for: .kept) == gigabytes * gib / 2)
        #expect(mac.limit(for: .working) == gigabytes * gib / 2)
        #expect(mac.limit(for: .tile) == gigabytes * gib / 24)
        #expect(mac.limit(for: .opening) == (gigabytes - 4) * gib)
        #expect(mac.spendable == nil)
        #expect(mac.mayMap(.max), "a Mac maps any file")
    }

    /// The cases of 4DSTEM Studio's KeepInMemoryTests and PhaseContrastResidentBudgetTests on 64 GB, and its floor.
    @Test func whatIsHeldComesOffTheShare() {
        let mac = MemoryBudget.mac(memory: UInt64(64 * gib))
        #expect(mac.limit(for: .keptByDefault, beside: 6 * gib) == 10 * gib)
        #expect(mac.limit(for: .working, beside: 20 * gib) == 12 * gib)
        #expect(mac.limit(for: .working, beside: 50 * gib) == gib, "never below 1 GiB on a Mac")
        #expect(mac.limit(for: .working, beside: .max) == gib)
        #expect(mac.limit(for: .kept, beside: -5) == 32 * gib)
        #expect(mac.limit(for: .kept, beside: 6 * gib) == 26 * gib)
        #expect(mac.limit(for: .opening, beside: 6 * gib) == 54 * gib)
        #expect(MemoryBudget.mac(memory: 0).limit(for: .working) == gib)
    }

    @Test(arguments: [1, 3, 6])
    func anIPadNeverPlansIntoItsReserve(gigabytes: Int) {
        let capacity = gigabytes * gib
        for eighths in 0...8 {
            let iPad = MemoryBudget.iPad(capacity: capacity, free: capacity / 8 * eighths, largestMapping: 8 * gib)
            for use in MemoryUse.allCases where use != .tile {
                #expect(iPad.limit(for: use) <= max(0, capacity / 8 * (eighths - 1)), "\(use) with \(eighths) eighths free")
            }
            #expect(iPad.limit(for: .tile) == capacity / 24, "a tile's size does not follow the moment")
        }
    }

    @Test func theSharesOfAnIPadFillIt() {
        let iPad = MemoryBudget.iPad(capacity: 6 * gib, free: 6 * gib, largestMapping: 8 * gib)
        let all = iPad.limit(for: .keptByDefault) + iPad.limit(for: .working) + 3 * iPad.limit(for: .tile) + iPad.reserve
        #expect(all == 6 * gib)
    }

    @Test func aFileLargerThanTheAddressesIsNotMapped() {
        let iPad = MemoryBudget.iPad(capacity: 6 * gib, free: 5 * gib, largestMapping: 8 * gib)
        #expect(iPad.mayMap(8 * gib))
        #expect(!iPad.mayMap(8 * gib + 1))
        #expect(!iPad.mayMap(32 * gib))
    }

    @Test func aRefusalSaysWhatToDo() throws {
        let iPad = MemoryBudget.iPad(capacity: 3 * gib, free: gib, largestMapping: 8 * gib)
        #expect(iPad.refusal(of: "map.emd", taking: 600 << 20, for: .kept, instead: "Open a binned copy") == nil)
        let busy = try #require(iPad.refusal(of: "map.emd", taking: 1200 << 20, for: .kept, instead: "Open a binned copy"))
        #expect(busy.message(in: english) == "map.emd needs about 1.2 GB of memory, and this iPad has 640 MB for it. If other files are open, close them. Otherwise open a binned copy.")
        #expect(busy.message(in: Locale(identifier: "de_DE")).contains("1,2 GB"))
        #expect(busy.localizedDescription == busy.message())
        let large = try #require(iPad.refusal(of: "map.emd", taking: 9 * gib, for: .kept, instead: "Open a binned copy"))
        #expect(large.message(in: english) == "map.emd needs about 9 GB of memory, and this iPad has 640 MB for it. Open a binned copy, or use a Mac with 24 GB.")
        let mac = try #require(MemoryBudget.mac(memory: UInt64(16 * gib)).refusal(of: "map.emd", taking: 20 * gib, for: .opening, instead: "Open a binned copy"))
        #expect(mac.message(in: english) == "map.emd needs about 20 GB of memory, and this Mac has 12 GB for it. Open a binned copy, or use a Mac with 24 GB.")
        let vast = try #require(MemoryBudget.mac(memory: UInt64(16 * gib)).refusal(of: "map.emd", taking: 3000 * gib, for: .opening, instead: "Open a binned copy"))
        #expect(vast.message(in: english).hasSuffix("Open a binned copy: no Mac holds it whole."))
    }

    /// "Needs 1.2 GB, has 1.2 GB" would be no reason.
    @Test func theTwoSizesOfARefusalAlwaysDiffer() {
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<20_000 {
            let available = Int(pow(2, Double.random(in: 0...36, using: &generator)))
            let needed = available + Int.random(in: 1...(1 << 24), using: &generator)
            #expect(MemorySize.text(needed, rounding: .up) != MemorySize.text(available, rounding: .down), "\(needed) and \(available)")
        }
    }

    @Test func sizesAreWrittenAsMemoryIsSold() {
        #expect(MemorySize.text(0) == "0 MB")
        #expect(MemorySize.text(512 << 20) == "512 MB")
        #expect(MemorySize.text((1 << 30) - 1, rounding: .up) == "1 GB")
        #expect(MemorySize.text(gib * 96 / 10, in: english) == "9.6 GB")
        #expect(MemorySize.text(10 * gib - 1, rounding: .up) == "10 GB")
        #expect(MemorySize.text(19 * gib) == "19 GB")
    }
}
