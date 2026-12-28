// What the system says about this app's memory: the one file here that asks it.
import Darwin
import Dispatch
import Foundation
import os
#if os(iOS)
import UIKit
#endif

public enum SystemMemory {
    /// The budget now. Ask again before each large read; in the apps `MemoryLedger.app` does.
    public static func budget() -> MemoryBudget { budget(standIn: standIn) }

    static func budget(standIn: MemoryStandIn?) -> MemoryBudget {
        if let standIn { return standIn.budget(footprint: reading().footprint) }
        #if targetEnvironment(simulator)
        return MemoryStandIn.simulator.budget(footprint: reading().footprint)
        #elseif os(iOS)
        // 0 once the app is over its limit, and in a process that is not an app: nothing may be read whole there.
        let now = reading()
        return .iPad(capacity: capacity, free: os_proc_available_memory(), largestMapping: now.freeAddresses / 2)
        #else
        return .mac(memory: ProcessInfo.processInfo.physicalMemory)
        #endif
    }

    /// Gives caches back when the system warns, and starts the stand-in if the launch arguments ask for one. Once, at launch.
    @MainActor public static func start(relief: MemoryRelief = .app) { start(relief: relief, standIn: standIn) }

    @MainActor static func start(relief: MemoryRelief, standIn: MemoryStandIn?) {
        guard !started else { return }
        started = true
        _ = budget()   // fixes `capacity` at launch, always at the same moment
        warning = listen(relief)
        if let standIn { watch(limit: standIn.memory, relief: relief) }
    }

    /// Calls `relief` when the system warns, as long as the result is kept. On a Mac only when memory is critical: a Mac with 8 GB is often at
    /// the first level for hours (4DSTEM Studio, `AppState+Training`).
    @MainActor static func listen(_ relief: MemoryRelief) -> any NSObjectProtocol {
        #if os(iOS)
        return NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { _ = relief.giveBack() }
        }
        #else
        let source = DispatchSource.makeMemoryPressureSource(eventMask: .critical, queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { _ = relief.giveBack() } }
        source.activate()
        return source
        #endif
    }

    @MainActor private static var started = false
    /// Keeps the observer or the source alive as long as the app.
    @MainActor private static var warning: (any NSObjectProtocol)?

    /// The limits the launch arguments ask for. Never in a release build.
    private static let standIn: MemoryStandIn? = {
        #if DEBUG
        do throws(MemoryStandIn.BadArgument) {
            return try MemoryStandIn(arguments: ProcessInfo.processInfo.arguments)
        } catch {
            fatalError(error.text)
        }
        #else
        return nil
        #endif
    }()

    #if os(iOS)
    /// What the system gives the app in all when first asked, to the nearest 256 MB: the footprint and the free memory are read one after the other, and
    /// the size of a tile must not change with the difference.
    private static let capacity: Int = {
        let step = 256 << 20
        return max(step, (reading().footprint + os_proc_available_memory() + step / 2) / step * step)
    }()
    #endif

    // MARK: The footprint

    struct Reading {
        /// What counts against the limit: written memory and Metal's, not the pages of a mapped file.
        var footprint = 0
        /// Its highest value since the app started.
        var peak = 0
        /// Addresses not in use, in all; the largest gap is smaller, so half of them is taken as the largest mapping. Unproven until a
        /// real iPad was asked.
        var freeAddresses = 0
    }

    static func reading() -> Reading {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return Reading() }
        let addresses = Int(clamping: info.max_address) - Int(clamping: info.min_address)
        return Reading(footprint: Int(clamping: info.phys_footprint), peak: Int(clamping: info.ledger_phys_footprint_peak),
                       freeAddresses: max(0, addresses - Int(clamping: info.virtual_size)))
    }

    /// Hands freed memory back to the system and returns its bytes. The allocator keeps large freed blocks for the next request, and they go
    /// on counting: measured on a Mac, a freed array of 500 MB kept a footprint of 501 MB (4DSTEM Studio, `MemoryGivenBackTests`).
    static func releaseFreed() -> Int { Int(malloc_zone_pressure_relief(nil, 0)) }

    // MARK: The stand-in's end

    /// Looks at the footprint every 20 ms from a thread of its own, warns `relief` when the app enters the reserve and ends the app past
    /// `limit`, with the signal iPadOS uses: nothing is saved and no handler runs.
    static func watch(limit: Int, relief: MemoryRelief) {
        Thread.detachNewThread {
            var watch = MemoryWatch(limit: limit)
            while true {
                let now = reading()
                switch watch.look(footprint: now.footprint, peak: now.peak) {
                case .fine: break
                case .warn: Task { @MainActor in relief.giveBack() }
                case .end: end(at: max(now.footprint, now.peak), limit: limit)
                }
                Thread.sleep(forTimeInterval: 0.02)
            }
        }
    }

    private static func end(at bytes: Int, limit: Int) {
        let text = "The app took \(MemorySize.text(bytes, rounding: .up)), more than the \(MemorySize.text(limit)) of this test. iPadOS would end it here."
        Logger(subsystem: "EMSuite", category: "memory").fault("\(text, privacy: .public)")
        FileHandle.standardError.write(Data((text + "\n").utf8))
        kill(getpid(), SIGKILL)
    }
}
