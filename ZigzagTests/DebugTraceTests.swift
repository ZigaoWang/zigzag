import AppKit
import Foundation
import os
import Testing
@testable import Zigzag

/// A fake clock shared by the debug-recording tests.
nonisolated final class DebugTestClock: @unchecked Sendable {
    private struct State: Sendable {
        var monotonic: TimeInterval
        var wall: Date
        let startWall: Date
    }

    private let state: OSAllocatedUnfairLock<State>

    init(monotonic: TimeInterval = 1000, wall: Date = Date(timeIntervalSince1970: 1_700_000_000)) {
        state = OSAllocatedUnfairLock(initialState: State(monotonic: monotonic, wall: wall, startWall: wall))
    }

    var monotonicNow: TimeInterval { state.withLock { $0.monotonic } }
    var wallNow: Date { state.withLock { $0.wall } }
    var startWall: Date { state.withLock { $0.startWall } }

    func advance(_ seconds: TimeInterval) {
        state.withLock { state in
            state.monotonic += seconds
            state.wall.addTimeInterval(seconds)
        }
    }
}

private nonisolated struct DeadlineFired: Sendable {
    var ran = false
    var onMain = true
}

/// The trace's allowlist, sanitizers and bounded in-memory buffer.
struct DebugTraceTests {
    @Test func sitesKeepOnlySchemeAndHost() {
        #expect(DebugTrace.sanitizeURL(URL(string: "HTTPS://user:pass@Example.COM:8443/private/path?token=secret#frag")) == "https://example.com")
        #expect(DebugTrace.sanitizeURL(URL(string: "file:///Users/sam/secret.txt")) == "file:")
        #expect(DebugTrace.sanitizeURL(nil) == nil)
        #expect(DebugTrace.sanitizeSite("https://www.Example.COM/private?q=1") == "example.com")
        #expect(DebugTrace.sanitizeSite("example.com.") == "example.com")
        #expect(DebugTrace.sanitizeSite("https://example.com:8443/path") == "example.com")
        #expect(DebugTrace.sanitizeSite("bad host name") == nil)
        #expect(DebugTrace.sanitizeSite(String(repeating: "a", count: 254)) == nil)
        #expect(DebugTrace.sanitizeSite("sam@example.com") == nil)
    }

    @Test func textDropsLinksEmailsTokensAndControlCharacters() {
        let dirty = "Failed https://user:secret@Login.Example.com/oauth?token=abc#frag for sam@example.com\n\u{202E}Authorization: Bearer abc.def-ghi password=hunter2"
        let cleaned = DebugTrace.cleanText(dirty)
        #expect(cleaned == "Failed https://login.example.com for (email) (redacted) (redacted)")
        #expect(!cleaned.contains("secret"))
        #expect(!cleaned.contains("Login.Example"))
        #expect(!cleaned.contains("sam@"))
        #expect(!cleaned.contains("abc.def-ghi"))
        #expect(!cleaned.contains("hunter2"))
        #expect(!cleaned.contains("\n"))

        let jwt = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.signature"
        #expect(DebugTrace.cleanText("token \(jwt)") == "token (token)")
        #expect(DebugTrace.cleanText("ghp_1234567890abcdefghijklmnop") == "(token)")
        #expect(DebugTrace.cleanText("api_key=abc123") == "(redacted)")
        #expect(DebugTrace.cleanText("see https://example.com/secret?q=1.") == "see https://example.com.")
    }

    @Test func textIsCappedWithAnEllipsis() {
        let text = DebugTrace.cleanText(String(repeating: "ab ", count: 20), limit: 12)
        #expect(text == "ab ab ab ab…")
        #expect(text.count == 12)
    }

    @Test func actionNamesMIMECategoriesAndStatusesAreAllowlisted() {
        #expect(DebugTrace.sanitizeActionName("toggleSidebar:") == "toggleSidebar")
        #expect(DebugTrace.sanitizeActionName("action-123e4567-e89b-12d3-a456-426614174000:") == "action-<id>")
        #expect(DebugTrace.sanitizeActionName("bad name!%") == "badname")
        #expect(DebugTrace.sanitizeActionName("()") == nil)
        #expect(DebugTrace.sanitizeActionName(String(repeating: "a", count: 100))?.count == 80)

        #expect(DebugTrace.mimeCategory("Text/HTML; charset=utf-8") == "html")
        #expect(DebugTrace.mimeCategory("application/pdf") == "pdf")
        #expect(DebugTrace.mimeCategory("image/svg+xml") == "image")
        #expect(DebugTrace.mimeCategory("application/ld+json") == "json")
        #expect(DebugTrace.mimeCategory("audio/mpeg") == "media")
        #expect(DebugTrace.mimeCategory("text/plain") == "text")
        #expect(DebugTrace.mimeCategory("application/octet-stream") == "other")
        #expect(DebugTrace.mimeCategory(nil) == "none")

        #expect(DebugTrace.statusText(nil) == "none")
        #expect(DebugTrace.statusText(99) == "none")
        #expect(DebugTrace.statusText(200) == "200 (2xx)")
        #expect(DebugTrace.statusText(404) == "404 (4xx)")
        #expect(DebugTrace.statusText(600) == "none")
        #expect(DebugTrace.Kind.slowStep.category == .runtime)
    }

    @Test func pageAndExtensionErrorsKeepNoMessageText() {
        let recorder = DebugTrace.Recorder()
        let kinds: [DebugTrace.Kind] = [
            .diagnostic, .pageError, .pageRejection, .failedRequest, .loadFailed, .loadCancelled,
            .extensionReport, .extensionPageError, .extensionLoadFailed, .backgroundStartFailed,
            .extensionCallFailed, .extensionCallRefused, .extensionReconnects, .socketRefused, .socketDropped, .socketFailed,
        ]
        for kind in kinds { recorder.record(kind, "Unsent draft for Pat") }
        #expect(recorder.entries.count == kinds.count)
        #expect(recorder.entries.allSatisfy { $0.detail == nil })
        recorder.record(.failedRequest, "503")
        recorder.record(.loadFailed, "-1009")
        recorder.record(.extensionReconnects, "50")
        #expect(recorder.entries.compactMap(\.detail) == ["503", "-1009", "50"])
    }

    @Test func recorderRendersTimestampedSanitizedLines() {
        let clock = DebugTestClock(monotonic: 1000, wall: Date(timeIntervalSince1970: 0))
        let recorder = DebugTrace.Recorder(monotonic: { clock.monotonicNow }, wall: { clock.wallNow })
        #expect(recorder.started == Date(timeIntervalSince1970: 0))
        clock.advance(0.25)
        #expect(recorder.record(.loadStarted, "loading https://example.com/path?q=1 for a@b.com",
                               site: "https://user:secret@Example.com/private?q=1"))
        let expected = """
        Zigzag debug recording
        Format: 1
        Started: 1970-01-01T00:00:00.000Z
        Duration: 1.2 s
        Stop: manual
        Build: test build
        Privacy: local only; never uploaded automatically. URLs show scheme and host; private windows omit site and page data.

        +000250 ms  1970-01-01T00:00:00.250Z  navigation  load started  site=example.com  loading https://example.com for (email)
        """
        #expect(recorder.render(duration: 1.2, stopReason: .manual, build: "test build") == expected + "\n")
        #expect(recorder.entries.first?.offsetMS == 250)
        #expect(recorder.entries.first?.site == "example.com")
        #expect(recorder.entries.first?.detail == "loading https://example.com for (email)")
    }

    @Test func repeatedEventsWithinTheWindowCoalesceIntoOneLine() {
        let clock = DebugTestClock(monotonic: 0, wall: Date(timeIntervalSince1970: 0))
        let recorder = DebugTrace.Recorder(monotonic: { clock.monotonicNow }, wall: { clock.wallNow })
        #expect(recorder.record(.input, "keyDown page"))
        clock.advance(0.4)
        #expect(recorder.record(.input, "keyDown page"))
        clock.advance(0.7)
        #expect(recorder.record(.input, "keyDown page"))
        clock.advance(1.1)
        #expect(recorder.record(.input, "keyDown page"))
        clock.advance(0.1)
        #expect(recorder.record(.input, "leftMouseDown page"))

        let entries = recorder.entries
        #expect(entries.count == 3)
        #expect(entries.first?.offsetMS == 0)
        #expect(entries.first?.lastMS == 1100)
        #expect(entries.first?.count == 3)
        #expect(entries.dropFirst().first?.offsetMS == 2200)
        #expect(entries.dropFirst().first?.count == 1)
        #expect(entries.last?.offsetMS == 2300)
        #expect(entries.last?.detail == "leftMouseDown page")
        #expect(entries.last?.count == 1)
        let text = recorder.render(duration: 2.3, stopReason: .manual, build: "test build")
        #expect(text.contains("keyDown page (×3)"))
        #expect(text.contains("leftMouseDown page"))
    }

    @Test func categoryQuotasOmitNewerEventsWithAVisibleMarker() {
        let clock = DebugTestClock(monotonic: 0, wall: Date(timeIntervalSince1970: 0))
        var limits = DebugTrace.Limits()
        limits.perCategory[.navigation] = 2
        let recorder = DebugTrace.Recorder(limits: limits, monotonic: { clock.monotonicNow }, wall: { clock.wallNow })
        for (index, detail) in ["first", "second", "third"].enumerated() {
            clock.advance(2)
            let accepted = recorder.record(.loadStarted, detail)
            #expect(accepted == (index < 2))
        }
        #expect(recorder.entries.count == 2)
        #expect(recorder.truncated)
        let snapshot = recorder.snapshot()
        #expect(snapshot.omittedNew[.navigation] == 1)
        #expect(snapshot.counts[.navigation] == 2)
        #expect(recorder.record(.action, "toggleSidebar"))
        let text = recorder.render(duration: 1, stopReason: .manual, build: "test build")
        #expect(text.contains("Truncated: omitted newer: navigation 1"))
        #expect(text.contains("-- truncated: omitted newer: navigation 1 --"))
    }

    @Test func byteCapDropsOldestLinesAndStaysUnderTheLimit() {
        let clock = DebugTestClock(monotonic: 0, wall: Date(timeIntervalSince1970: 0))
        var limits = DebugTrace.Limits()
        limits.maxBytes = 700
        limits.perCategory[.action] = 100
        limits.coalesceWindow = 0
        let recorder = DebugTrace.Recorder(limits: limits, monotonic: { clock.monotonicNow }, wall: { clock.wallNow })
        for index in 0..<20 {
            clock.advance(0.1)
            #expect(recorder.record(.action, "item-\(index) " + String(repeating: "ab ", count: 20)))
        }
        let text = recorder.render(duration: 2, stopReason: .manual, build: "test build")
        #expect(Data(text.utf8).count <= 700)
        #expect(text.contains("-- truncated:"))
        #expect(text.contains("item-19"))
        #expect(!text.contains("item-0 "))
        #expect(recorder.entries.count < 20)
    }

    @Test func tinyCapStillReturnsValidUTF8WithinTheLimit() {
        let clock = DebugTestClock(monotonic: 0, wall: Date(timeIntervalSince1970: 0))
        var limits = DebugTrace.Limits()
        limits.maxBytes = 64
        let recorder = DebugTrace.Recorder(limits: limits, monotonic: { clock.monotonicNow }, wall: { clock.wallNow })
        #expect(recorder.record(.action, "something"))
        let text = recorder.render(duration: 1, stopReason: .manual, build: "test build")
        let data = Data(text.utf8)
        #expect(data.count <= 64)
        #expect(String(data: data, encoding: .utf8) != nil)
    }

    @Test func longDetailsAreCappedAndPrivateWindowsOmitSiteAndPageData() throws {
        let clock = DebugTestClock(monotonic: 0, wall: Date(timeIntervalSince1970: 0))
        var limits = DebugTrace.Limits()
        limits.maxDetailLength = 20
        let recorder = DebugTrace.Recorder(limits: limits, monotonic: { clock.monotonicNow }, wall: { clock.wallNow })
        #expect(recorder.record(.action, String(repeating: "ab ", count: 20)))
        let detail = try #require(recorder.entries.first?.detail)
        #expect(detail.count == 20)
        #expect(detail.hasSuffix("…"))

        #expect(recorder.record(.loadFailed, "password=hunter2 at https://bank.example/private",
                               site: "https://bank.example/private", isPrivate: true))
        let privateEntry = try #require(recorder.entries.last)
        #expect(privateEntry.isPrivate)
        #expect(privateEntry.site == nil)
        #expect(privateEntry.detail == nil)
        let text = recorder.render(duration: 1, stopReason: .manual, build: "test build")
        #expect(text.contains("private=yes"))
        #expect(!text.contains("bank.example"))
        #expect(!text.contains("hunter2"))
    }

    /// The deadline fires on a background queue even while the main thread is blocked, and cancelling stops it.
    @Test func deadlineSchedulerRunsOffMainAndCancelledWorkNeverFires() {
        let scheduler = DispatchDeadlineScheduler()
        let fired = OSAllocatedUnfairLock(initialState: DeadlineFired())
        let gate = DispatchSemaphore(value: 0)
        _ = scheduler.schedule(after: 0.05) {
            let onMain = Thread.isMainThread
            fired.withLock { $0 = DeadlineFired(ran: true, onMain: onMain) }
            gate.signal()
        }
        #expect(gate.wait(timeout: .now() + 1) == .success)
        let result = fired.withLock { $0 }
        #expect(result.ran)
        #expect(!result.onMain)

        let cancelled = OSAllocatedUnfairLock(initialState: 0)
        let cancel = scheduler.schedule(after: 0.05) {
            cancelled.withLock { $0 += 1 }
        }
        cancel()
        Thread.sleep(forTimeInterval: 0.15)
        #expect(cancelled.withLock { $0 } == 0)
    }
}
