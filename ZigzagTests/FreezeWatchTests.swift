import Darwin
import Foundation
import Testing
@testable import Zigzag

/// The freeze watch writes every freeze over a second with the main thread's stack (#651): one that ends, and one
/// still going, while it lasts, so a hang Zigzag is force quit out of is in Freezes.log too. Both block the main thread
/// in the kernel waiting for a message, as a wait for a reply does.
@MainActor
@Suite(.serialized)
struct FreezeWatchTests {
    private func watching(_ body: (URL) async throws -> Void) async throws {
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-freezes-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: log) }
        MainThreadStack.prepare()
        let watch = Freezes(log: log)
        watch.start()
        defer { watch.stop() }
        // Its ticks start on the main thread.
        try await Task.sleep(for: .milliseconds(600))
        try await body(log)
    }

    private func text(_ log: URL) -> String { (try? String(contentsOf: log, encoding: .utf8)) ?? "" }

    /// Holds the main thread in mach_msg, up to `seconds`, or until `done` says so (checked every 0.2 s).
    @inline(never) private func blockInTheKernel(for seconds: Double, until done: () -> Bool = { false }) {
        var port = mach_port_t()
        guard mach_port_allocate(mach_task_self_, mach_port_right_t(MACH_PORT_RIGHT_RECEIVE), &port) == KERN_SUCCESS else { return }
        defer { mach_port_mod_refs(mach_task_self_, port, mach_port_right_t(MACH_PORT_RIGHT_RECEIVE), -1) }
        let end = Date().addingTimeInterval(seconds)
        while Date() < end, !done() {
            let size = 256
            let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 8)
            defer { buffer.deallocate() }
            _ = mach_msg(buffer.bindMemory(to: mach_msg_header_t.self, capacity: 1), MACH_RCV_MSG | MACH_RCV_TIMEOUT, 0,
                         mach_msg_size_t(size), port, 200, mach_port_t(MACH_PORT_NULL))
        }
    }

    @Test func aFreezeThatEndsIsWrittenWithItsStack() async throws {
        try await watching { log in
            blockInTheKernel(for: 1.5)
            try await Task.sleep(for: .milliseconds(800))
            let written = text(log)
            #expect(written.contains(" froze for "), "nothing written: \(written)")
            #expect(written.contains("mach_msg"))
            #expect(written.contains("blockInTheKernel"))
        }
    }

    @Test func aFreezeThatNeverEndsIsWrittenWhileItLasts() async throws {
        try await watching { log in
            // "Forever": held until the entry is there, or 20 seconds.
            var seenWhileFrozen = false
            blockInTheKernel(for: 20) {
                seenWhileFrozen = text(log).contains(", still frozen after ")
                return seenWhileFrozen
            }
            #expect(seenWhileFrozen)
            #expect(text(log).contains("blockInTheKernel"))
            // Once it ends, its entry says how long it lasted, in place of the one written while it lasted.
            try await Task.sleep(for: .milliseconds(800))
            let written = text(log)
            #expect(written.contains(" froze for "))
            #expect(!written.contains(", still frozen after "))
        }
    }

    /// You click another app during a freeze: it's written all the same once the main thread is free again.
    @Test func aFreezeYouLeaveDuringIsWritten() async throws {
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-freezes-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: log) }
        MainThreadStack.prepare()
        let watch = Freezes(log: log)
        watch.debugStartByHand()
        defer { watch.stop() }
        watch.debugTurned(busy: true)
        blockInTheKernel(for: 1.6)
        watch.debugRest()
        try await Task.sleep(for: .milliseconds(800))
        #expect(text(log).contains(" froze for "))
        #expect(text(log).contains("blockInTheKernel"))
    }

    /// While the main thread waits for work, the watcher waits too, instead of waking four times a second.
    @Test func anIdleMainThreadIsNotWatched() async throws {
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-freezes-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: log) }
        let watch = Freezes(log: log)
        watch.debugStartByHand()
        defer { watch.stop() }
        watch.debugTurned(busy: false)
        try await Task.sleep(for: .milliseconds(400))
        let idle = watch.debugLooks
        // A watcher on a 0.25 s clock would look about six times in this second and a half.
        try await Task.sleep(for: .milliseconds(1500))
        #expect(watch.debugLooks == idle)
        // And it still looks while the main thread works.
        watch.debugTurned(busy: true)
        try await Task.sleep(for: .milliseconds(700))
        watch.debugTurned(busy: false)
        #expect(watch.debugLooks > idle)
    }
}
