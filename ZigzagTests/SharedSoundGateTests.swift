import Testing
import WebKit
import AVFoundation
import os
@testable import Zigzag

/// A streamed tab's capture hears WebKit's shared sound, which plays every page's: it may hand anything over only
/// while the captured tab is the one page in Zigzag with sound (#45). These are the rules that keep other tabs,
/// private windows, Zigzag Mini and Picture in Picture out of it.
@MainActor
struct SharedSoundGateTests {
    private let captured = SoundSource(isPlaying: true, isCaptured: true)
    private let quietTab = SoundSource(isPlaying: false)
    /// Another page with sound: a tab in this or another window, a private window's, Zigzag Mini's, a pop-up's.
    private let otherPlaying = SoundSource(isPlaying: true)

    // MARK: Which pages count

    @Test func theCapturedTabAloneHasNoCompany() {
        #expect(!SharedSoundGate.othersHaveSound([captured]))
        #expect(!SharedSoundGate.othersHaveSound([captured, quietTab, quietTab]))
        // Even when the captured tab itself is silent.
        #expect(!SharedSoundGate.othersHaveSound([SoundSource(isPlaying: false, isCaptured: true), quietTab]))
    }

    @Test func anyOtherPageWithSoundCounts() {
        // Every web view is one source, whatever window it's in: a tab elsewhere, a private window's, Zigzag Mini's.
        #expect(SharedSoundGate.othersHaveSound([captured, quietTab, otherPlaying]))
        #expect(SharedSoundGate.othersHaveSound([otherPlaying]))
        // Another extension's page (its popup, its background) is no different.
        #expect(SharedSoundGate.othersHaveSound([captured, SoundSource(isPlaying: true, isCapturingExtension: false)]))
    }

    @Test func pictureInPictureCountsEvenBeforeItSaysItPlays() {
        #expect(SharedSoundGate.othersHaveSound([captured, SoundSource(isPlaying: false, isPictureInPicture: true)]))
        // The captured tab floating in Picture in Picture is still just the captured tab.
        #expect(!SharedSoundGate.othersHaveSound([SoundSource(isPlaying: true, isPictureInPicture: true, isCaptured: true)]))
    }

    @Test func theCapturingExtensionsOwnPagesDontCount() {
        // Its offscreen page plays the capture back through Zigzag, and is never another tab.
        let ownPage = SoundSource(isPlaying: true, isCapturingExtension: true)
        #expect(!SharedSoundGate.othersHaveSound([captured, ownPage]))
        #expect(SharedSoundGate.othersHaveSound([captured, ownPage, otherPlaying]))
    }

    /// Every web view Zigzag has is counted where it's made, whoever made it: tabs, private ones, pop-ups, extension
    /// pages, and web views WebKit makes itself, which go through the same `init`.
    @Test func everyWebViewIsCounted() {
        let plain = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        let privateConfiguration = WKWebViewConfiguration()
        privateConfiguration.websiteDataStore = .nonPersistent()
        let privateView = WKWebView(frame: .zero, configuration: privateConfiguration)
        let tabView = BrowserWebView(frame: .zero, configuration: WKWebViewConfiguration())
        let live = WebViews.live
        #expect(live.contains { $0 === plain })
        #expect(live.contains { $0 === privateView })
        #expect(live.contains { $0 === tabView })
        let sources = SoundSource.all(capturing: tabView, extensionHost: "abcdefghijklmnopabcdefghijklmnop")
        #expect(sources.count == live.count)
        #expect(sources.filter(\.isCaptured).count == 1)
        // None of these is an extension's page.
        #expect(!sources.contains { $0.isCapturingExtension })
    }

    // MARK: Pausing and carrying on

    @Test func startsOnlyAfterTheTabHasBeenAloneAMoment() {
        var gate = SharedSoundGate([captured], now: 10)
        #expect(gate.aloneSince == 10)
        #expect(!gate.isLive)
        #expect(gate.update([captured], now: 10.2) == nil)
        #expect(!gate.isLive)
        #expect(gate.update([captured], now: 10 + SharedSoundGate.resumeAfter) == .resumed)
        #expect(gate.isLive)
        #expect(gate.update([captured], now: 11) == nil)
    }

    @Test func pausesTheMomentAnotherPageHasSound() {
        var gate = SharedSoundGate([captured], now: 0)
        _ = gate.update([captured], now: 1)
        #expect(gate.isLive)
        #expect(gate.update([captured, otherPlaying], now: 2) == .paused)
        #expect(!gate.isLive)
        #expect(gate.aloneSince == nil)
        // Said once, however long the other page plays.
        #expect(gate.update([captured, otherPlaying], now: 3) == nil)
    }

    @Test func resumesOnlyAfterTheMarginOnceAloneAgain() {
        var gate = SharedSoundGate([captured], now: 0)
        _ = gate.update([captured], now: 1)
        _ = gate.update([captured, otherPlaying], now: 2)
        #expect(gate.update([captured, quietTab], now: 3) == nil)
        #expect(gate.aloneSince == 3)
        #expect(gate.update([captured, quietTab], now: 3.49) == nil)
        #expect(!gate.isLive)
        #expect(gate.update([captured, quietTab], now: 3.5) == .resumed)
        #expect(gate.isLive)
    }

    @Test func aBriefSoundElsewhereStartsTheMarginAgain() {
        var gate = SharedSoundGate([captured], now: 0)
        _ = gate.update([captured], now: 1)
        _ = gate.update([captured, otherPlaying], now: 2)
        _ = gate.update([captured], now: 2.1)
        // Another blip just before it would carry on: the wait starts over.
        #expect(gate.update([captured, otherPlaying], now: 2.55) == .paused)
        #expect(gate.update([captured], now: 2.6) == nil)
        #expect(gate.update([captured], now: 3.0) == nil)
        #expect(gate.update([captured], now: 3.1) == .resumed)
    }

    @Test func beginsPausedWhenAnotherPageAlreadyHasSound() {
        var gate = SharedSoundGate([captured, otherPlaying], now: 0)
        #expect(gate.aloneSince == nil)
        #expect(gate.update([captured, otherPlaying], now: 5) == nil)
        #expect(!gate.isLive)
        #expect(gate.delivery(capturedFrom: 5, to: 5.02, now: 6) == .drop)
        _ = gate.update([captured], now: 6)
        #expect(gate.update([captured], now: 6.5) == .resumed)
    }

    @Test func aPrivateWindowOrMiniPlayingPausesIt() {
        // They're web views like any other: one with sound pauses the capture, wherever it is.
        var gate = SharedSoundGate([captured], now: 0)
        _ = gate.update([captured], now: 1)
        let privateTab = SoundSource(isPlaying: true)
        #expect(gate.update([captured, quietTab, privateTab], now: 2) == .paused)
        _ = gate.update([captured], now: 3)
        _ = gate.update([captured], now: 3.5)
        let miniInPictureInPicture = SoundSource(isPlaying: false, isPictureInPicture: true)
        #expect(gate.update([captured, miniInPictureInPicture], now: 4) == .paused)
    }

    // MARK: Each buffer

    @Test func eachBufferWaitsThenGoesOnlyIfStillAlone() {
        var gate = SharedSoundGate([captured], now: 0)
        _ = gate.update([captured], now: 0.5)
        // Captured after the margin, not yet waited: held.
        #expect(gate.delivery(capturedFrom: 0.6, to: 0.62, now: 0.65) == .wait)
        #expect(gate.delivery(capturedFrom: 0.6, to: 0.62, now: 0.62 + SharedSoundGate.hold - 0.005) == .wait)
        #expect(gate.delivery(capturedFrom: 0.6, to: 0.62, now: 0.62 + SharedSoundGate.hold + 0.001) == .deliver)
        // Captured before the tab had been alone long enough: never.
        #expect(gate.delivery(capturedFrom: 0.4, to: 0.42, now: 1) == .drop)
        // Part of it before the margin ended: never.
        #expect(gate.delivery(capturedFrom: 0.49, to: 0.51, now: 1) == .drop)
    }

    @Test func aBufferHeardAsAnotherPageStartedNeverGoes() {
        var gate = SharedSoundGate([captured], now: 0)
        _ = gate.update([captured], now: 0.5)
        // Heard at 1.00 to 1.02; WebKit says another page plays at 1.05, before the buffer has waited out its hold.
        _ = gate.update([captured, otherPlaying], now: 1.05)
        #expect(gate.delivery(capturedFrom: 1.0, to: 1.02, now: 1.2) == .drop)
        // Alone again, it stays dropped: it was heard before the tab was alone again.
        _ = gate.update([captured], now: 1.3)
        _ = gate.update([captured], now: 1.8)
        #expect(gate.isLive)
        #expect(gate.delivery(capturedFrom: 1.0, to: 1.02, now: 1.9) == .drop)
        #expect(gate.delivery(capturedFrom: 1.79, to: 1.81, now: 1.9) == .drop)
        #expect(gate.delivery(capturedFrom: 1.81, to: 1.83, now: 1.95) == .deliver)
    }

    @Test func theMarginsAreSmallButReal() {
        #expect(SharedSoundGate.hold >= 0.05 && SharedSoundGate.hold <= 0.15)
        #expect(SharedSoundGate.resumeAfter >= 0.5)
    }

    // MARK: The tap

    nonisolated private final class FakeTap: SharedSoundCapture.Tap, @unchecked Sendable {
        private let state = OSAllocatedUnfairLock(initialState: (stops: 0, offMain: true))
        var stops: Int { state.withLock { $0.stops } }
        var stoppedOffMain: Bool { state.withLock { $0.offMain } }
        func stop() { state.withLock { $0.stops += 1; $0.offMain = $0.offMain && !Thread.isMainThread } }
    }

    private func chunk(_ from: TimeInterval) -> SharedSoundCapture.Chunk {
        SharedSoundCapture.Chunk(rate: 48000, pcm: "", from: from, until: from + 0.02)
    }

    /// The audio queue's work done so far, and what it sent back to the main thread.
    private func settle(_ queue: DispatchQueue) async {
        await withCheckedContinuation { done in queue.async { DispatchQueue.main.async { done.resume() } } }
    }

    private func newQueue() -> DispatchQueue { DispatchQueue(label: "zigzag.tests.audio-work") }

    @Test func theTapRunsOnlyWhileLive() async {
        let queue = newQueue()
        var started: [FakeTap] = []
        let capture = SharedSoundCapture([captured], now: 0, queue: queue) { _ in
            let tap = FakeTap()
            started.append(tap)
            return { tap }
        }
        // Waiting out the margin: nothing recorded yet.
        #expect(!capture.isHearing)
        capture.update([captured], now: 0.2)
        #expect(started.isEmpty)
        #expect(capture.update([captured], now: 0.5) == .resumed)
        await settle(queue)
        #expect(started.count == 1)
        #expect(capture.isHearing)
        // Another page has sound: the tap goes at once.
        #expect(capture.update([captured, otherPlaying], now: 1) == .paused)
        #expect(!capture.isHearing)
        await settle(queue)
        #expect(started[0].stops == 1)
        capture.update([captured, otherPlaying], now: 2)
        #expect(started.count == 1)
        // Alone a moment again: a new tap.
        capture.update([captured], now: 3)
        capture.update([captured], now: 3.5)
        await settle(queue)
        #expect(started.count == 2)
        // Ended: it goes, and stays gone.
        capture.end()
        #expect(!capture.isHearing)
        await settle(queue)
        #expect(started[1].stops == 1)
        #expect(started.allSatisfy { $0.stoppedOffMain })
    }

    @Test func neverStartsWhileAnotherPageHasSound() {
        var starts = 0
        let capture = SharedSoundCapture([captured, otherPlaying], now: 0, queue: newQueue()) { _ in starts += 1; return { FakeTap() } }
        for step in 1...20 { capture.update([captured, otherPlaying], now: Double(step) * 0.1) }
        #expect(starts == 0)
        #expect(capture.take(now: 3).isEmpty)
    }

    @Test func pausingDropsEverythingStillWaiting() async {
        let queue = newQueue()
        let capture = SharedSoundCapture([captured], now: 0, queue: queue) { _ in { FakeTap() } }
        capture.update([captured], now: 0.5)
        await settle(queue)
        capture.receive(chunk(0.6), generation: capture.generation)
        capture.receive(chunk(0.62), generation: capture.generation)
        capture.update([captured], now: 0.65)
        #expect(capture.take(now: 0.65).isEmpty)
        // Another page starts before they've waited out their hold: they never go.
        capture.update([captured, otherPlaying], now: 0.67)
        #expect(capture.take(now: 0.8).isEmpty)
        capture.update([captured], now: 1)
        capture.update([captured], now: 1.5)
        await settle(queue)
        #expect(capture.take(now: 2).isEmpty)
    }

    @Test func handsOverWhatWaitedWhileAlone() async {
        let queue = newQueue()
        let capture = SharedSoundCapture([captured], now: 0, queue: queue) { _ in { FakeTap() } }
        capture.update([captured], now: 0.5)
        await settle(queue)
        capture.receive(chunk(0.6), generation: capture.generation)
        capture.receive(chunk(0.62), generation: capture.generation)
        capture.update([captured], now: 0.71)
        #expect(capture.take(now: 0.71) == [chunk(0.6)])
        capture.update([captured], now: 0.75)
        #expect(capture.take(now: 0.75) == [chunk(0.62)])
    }

    @Test func whatAnEarlierTapStillSendsIsPassedOver() async {
        let queue = newQueue()
        let capture = SharedSoundCapture([captured], now: 0, queue: queue) { _ in { FakeTap() } }
        capture.update([captured], now: 0.5)
        await settle(queue)
        let first = capture.generation
        capture.update([captured, otherPlaying], now: 1)
        // Arriving late, from the tap that's been taken down.
        capture.receive(chunk(0.95), generation: first)
        capture.update([captured], now: 2)
        capture.update([captured], now: 2.5)
        await settle(queue)
        #expect(capture.generation != first)
        capture.receive(chunk(0.97), generation: first)
        capture.update([captured], now: 3)
        #expect(capture.take(now: 3).isEmpty)
    }

    @Test func nothingIsKeptOnceEnded() async {
        let queue = newQueue()
        let capture = SharedSoundCapture([captured], now: 0, queue: queue) { _ in { FakeTap() } }
        capture.update([captured], now: 0.5)
        await settle(queue)
        capture.receive(chunk(0.6), generation: capture.generation)
        capture.end()
        #expect(!capture.isHearing)
        capture.receive(chunk(0.7), generation: capture.generation)
        #expect(capture.take(now: 5).isEmpty)
    }

    @Test func aTapThatCantStartIsReported() async {
        struct Refused: Error {}
        let queue = newQueue()
        let capture = SharedSoundCapture([captured], now: 0, queue: queue) { _ in { throw Refused() } }
        capture.update([captured], now: 0.5)
        await settle(queue)
        #expect(capture.failure is Refused)
        #expect(!capture.isHearing)
    }

    // MARK: coreaudiod not answering (#664)

    /// Stands in for Core Audio's calls to coreaudiod: each start waits until `release` (at most 10 s, so a regression
    /// fails rather than hangs), or `delay`, then gives a tap.
    nonisolated private final class Daemon: @unchecked Sendable {
        let gate = DispatchSemaphore(value: 0)
        let delay: TimeInterval?
        private let state = OSAllocatedUnfairLock(initialState: (taps: [FakeTap](), calls: 0, offMain: true))
        init(delay: TimeInterval? = nil) { self.delay = delay }
        var taps: [FakeTap] { state.withLock { $0.taps } }
        var calls: Int { state.withLock { $0.calls } }
        var startedOffMain: Bool { state.withLock { $0.offMain } }

        func start() -> FakeTap {
            state.withLock { $0.calls += 1; $0.offMain = $0.offMain && !Thread.isMainThread }
            if let delay { Thread.sleep(forTimeInterval: delay) } else { _ = gate.wait(timeout: .now() + 10) }
            let tap = FakeTap()
            state.withLock { $0.taps.append(tap) }
            return tap
        }

        func release(_ count: Int = 8) { for _ in 0..<count { gate.signal() } }
    }

    private func until(_ seconds: Double, _ condition: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !condition(), Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// A tap whose start never returns: the main thread is never held, and after the deadline the capture gives up
    /// and says so. When the call does come back, its tap is taken down at once.
    @Test func aTapThatNeverStartsNeverHoldsTheMainThreadAndIsGivenUp() async {
        let daemon = Daemon()
        defer { daemon.release() }
        let queue = newQueue()
        let capture = SharedSoundCapture([captured], now: 0, queue: queue, deadline: 0.5) { _ in { daemon.start() } }
        let watch = MainThreadWatch()
        watch.start()
        let asked = Date()
        capture.update([captured], now: 0.5)
        #expect(Date().timeIntervalSince(asked) < 0.1)
        #expect(!capture.isHearing)
        await until(2) { capture.failure != nil }
        let longest = await watch.stop()
        #expect(longest < MainThreadResponsivenessTests.longestStall, "the main thread was held \(Int(longest * 1000)) ms")
        #expect(capture.failure is SharedSoundCapture.TimedOut)
        #expect(!capture.isHearing)
        #expect(!capture.isStarting)
        #expect(daemon.startedOffMain)
        // Given up on: looks after this one start nothing new.
        capture.update([captured], now: 1)
        capture.update([captured], now: 2)
        daemon.release()
        await until(2) { daemon.taps.first?.stops == 1 }
        #expect(daemon.taps.count == 1)
        #expect(daemon.taps.first?.stops == 1)
        #expect(!capture.isHearing)
    }

    /// A start that takes 3 s: given up on after the deadline, and its tap taken down when it lands, never heard.
    @Test func aTapThatStartsAfterTheDeadlineIsTakenDown() async {
        let daemon = Daemon(delay: 3)
        let queue = newQueue()
        let capture = SharedSoundCapture([captured], now: 0, queue: queue, deadline: 1) { _ in { daemon.start() } }
        capture.update([captured], now: 0.5)
        await until(2) { capture.failure != nil }
        #expect(capture.failure is SharedSoundCapture.TimedOut)
        await until(4) { daemon.taps.first?.stops == 1 }
        #expect(daemon.taps.first?.stops == 1)
        #expect(daemon.taps.first?.stoppedOffMain == true)
        #expect(!capture.isHearing)
    }

    /// The capture ends (tab closed, extension removed) while its tap is starting: the tap goes when it lands, and
    /// nothing is said to have failed.
    @Test func endingWhileTheTapStartsTakesItDownWhenItLands() async {
        let daemon = Daemon()
        let queue = newQueue()
        var capture: SharedSoundCapture? = SharedSoundCapture([captured], now: 0, queue: queue) { _ in { daemon.start() } }
        capture?.update([captured], now: 0.5)
        #expect(capture?.isStarting == true)
        await until(2) { daemon.calls == 1 }
        capture?.end()
        #expect(capture?.isStarting == false)
        // The capture itself gone too, as when its tab closes.
        capture = nil
        daemon.release()
        await until(2) { daemon.taps.first?.stops == 1 }
        #expect(daemon.taps.first?.stops == 1)
    }

    /// Pausing and resuming quickly while a start is slow: only the latest start may hear; the earlier one's tap
    /// goes when it lands.
    @Test func onlyTheLatestStartIsKept() async {
        let daemon = Daemon()
        let queue = newQueue()
        let capture = SharedSoundCapture([captured], now: 0, queue: queue) { _ in { daemon.start() } }
        capture.update([captured], now: 0.5)
        await until(2) { daemon.calls == 1 }
        capture.update([captured, otherPlaying], now: 0.6)
        capture.update([captured], now: 0.7)
        capture.update([captured], now: 1.2)
        #expect(capture.isStarting)
        daemon.release()
        await until(2) { capture.isHearing }
        await settle(queue)
        #expect(daemon.taps.count == 2)
        #expect(daemon.taps.filter { $0.stops == 1 }.count == 1)
        #expect(capture.isHearing)
        #expect(capture.failure == nil)
        capture.end()
    }

    /// Two tabs captured while coreaudiod is stuck: both give up, neither holds the main thread.
    @Test func twoCapturesBehindAStuckDaemonBothGiveUp() async {
        let daemon = Daemon()
        defer { daemon.release() }
        let queue = newQueue()
        let first = SharedSoundCapture([captured], now: 0, queue: queue, deadline: 0.5) { _ in { daemon.start() } }
        let second = SharedSoundCapture([captured], now: 0, queue: queue, deadline: 0.5) { _ in { daemon.start() } }
        let watch = MainThreadWatch()
        watch.start()
        first.update([captured], now: 0.5)
        second.update([captured], now: 0.5)
        await until(2) { first.failure != nil && second.failure != nil }
        let longest = await watch.stop()
        #expect(longest < MainThreadResponsivenessTests.longestStall)
        #expect(first.failure is SharedSoundCapture.TimedOut)
        #expect(second.failure is SharedSoundCapture.TimedOut)
        daemon.release()
        await until(2) { daemon.taps.first?.stops == 1 }
        await settle(queue)
        // The second start was given up on before it ran: it never asks the daemon at all.
        #expect(daemon.taps.count == 1)
    }

    /// A tap whose stop waits on coreaudiod, as when the daemon went quiet: up to 10 s, so a regression fails.
    nonisolated private final class WedgedTap: SharedSoundCapture.Tap, @unchecked Sendable {
        let gate = DispatchSemaphore(value: 0)
        private let state = OSAllocatedUnfairLock(initialState: (stops: 0, done: 0, offMain: true))
        var stops: Int { state.withLock { $0.stops } }
        var done: Int { state.withLock { $0.done } }
        var stoppedOffMain: Bool { state.withLock { $0.offMain } }
        func stop() {
            state.withLock { $0.stops += 1; $0.offMain = $0.offMain && !Thread.isMainThread }
            _ = gate.wait(timeout: .now() + 10)
            state.withLock { $0.done += 1 }
        }
    }

    /// coreaudiod goes quiet after the tap started, while the tab plays: no sound comes for the stall limit, so the
    /// tap is taken down off the main thread, even while that waits on the daemon, and the capture fails.
    @Test func aTapThatGoesQuietWhileTheTabPlaysIsTakenDown() async {
        let tap = WedgedTap()
        defer { tap.gate.signal() }
        let queue = newQueue()
        let capture = SharedSoundCapture([captured], now: 0, queue: queue, stallAfter: 1) { _ in { tap } }
        capture.update([captured], now: 0.5)
        await until(2) { capture.isHearing }
        #expect(capture.isHearing)
        capture.update([captured], now: 1)
        capture.receive(chunk(1.5), generation: capture.generation)
        capture.update([captured], now: 2.4)
        #expect(capture.isHearing)
        #expect(capture.failure == nil)
        let watch = MainThreadWatch()
        watch.start()
        capture.update([captured], now: 2.6)
        #expect(capture.failure is SharedSoundCapture.Stalled)
        #expect(!capture.isHearing)
        await until(2) { tap.stops == 1 }
        // Its stop still waits on the daemon; the main thread doesn't.
        try? await Task.sleep(for: .milliseconds(300))
        let longest = await watch.stop()
        #expect(longest < MainThreadResponsivenessTests.longestStall, "the main thread was held \(Int(longest * 1000)) ms")
        #expect(tap.stops == 1)
        #expect(tap.done == 0)
        #expect(tap.stoppedOffMain)
        // Failed: never started again.
        capture.update([captured], now: 3)
        capture.update([captured], now: 4)
        #expect(!capture.isStarting)
        #expect(!capture.isHearing)
        tap.gate.signal()
        await until(2) { tap.done == 1 }
        #expect(tap.stops == 1)
    }

    /// A paused tab sends nothing worth waiting for: a quiet tap is only a stall while the tab plays.
    @Test func aQuietTapIsNoStallWhileTheTabIsSilent() async {
        let queue = newQueue()
        let tap = FakeTap()
        let silent = SoundSource(isPlaying: false, isCaptured: true)
        let capture = SharedSoundCapture([silent], now: 0, queue: queue, stallAfter: 1) { _ in { tap } }
        capture.update([silent], now: 0.5)
        await settle(queue)
        for step in 1...20 { capture.update([silent], now: 0.5 + Double(step) * 0.5) }
        #expect(capture.isHearing)
        #expect(capture.failure == nil)
        // It plays again: the wait starts then.
        capture.update([captured], now: 11)
        capture.update([captured], now: 11.9)
        #expect(capture.isHearing)
        capture.update([captured], now: 12)
        #expect(capture.failure is SharedSoundCapture.Stalled)
        await settle(queue)
        #expect(tap.stops == 1)
    }

    // MARK: The deadline and macOS's permission

    private func freshDefaults() -> UserDefaults {
        let name = "zigzag.tests.audio-work.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    /// Until a tap has started on this Mac, a start may wait a minute, for macOS's question whether Zigzag may record
    /// sound; once one has, 3 s.
    @Test func theFirstTapWaitsForMacOSsQuestionThenThreeSeconds() {
        let defaults = freshDefaults()
        #expect(AudioWork.tapDeadline(defaults) == 60)
        AudioWork.noteTapStarted(defaults)
        #expect(AudioWork.tapDeadline(defaults) == 3)
        #expect(AudioWork.deadline == 3)
    }

    /// The first tap, waiting 3 s on macOS's question: still started, and heard, with the first tap's deadline.
    @Test func aFirstTapThatWaitsOnTheQuestionStillStarts() async {
        let daemon = Daemon(delay: 3)
        let queue = newQueue()
        let capture = SharedSoundCapture([captured], now: 0, queue: queue, deadline: AudioWork.tapDeadline(freshDefaults())) { _ in { daemon.start() } }
        let watch = MainThreadWatch()
        watch.start()
        capture.update([captured], now: 0.5)
        await until(5) { capture.isHearing }
        let longest = await watch.stop()
        #expect(longest < MainThreadResponsivenessTests.longestStall)
        #expect(capture.isHearing)
        #expect(capture.failure == nil)
        #expect(daemon.taps.first?.stops == 0)
        capture.end()
    }

    /// macOS doesn't let Zigzag record sound: the tap isn't made, the capture fails saying so, and the note says
    /// where to turn it on.
    @Test func aDeniedPermissionFailsAndSaysWhereToChangeIt() async throws {
        var asked = false
        #expect(throws: SystemAudioTap.Failure.self) {
            try SystemAudioTap().start(pids: [getpid()], muting: true, permission: { asked = true; return .denied }) { _, _, _ in }
        }
        #expect(asked)
        let queue = newQueue()
        let capture = SharedSoundCapture([captured], now: 0, queue: queue) { _ in { throw SystemAudioTap.Failure.denied } }
        capture.update([captured], now: 0.5)
        await settle(queue)
        let failure = try #require(capture.failure as? SystemAudioTap.Failure)
        guard case .denied = failure else { Issue.record("not denied: \(failure)"); return }
        guard #available(macOS 15.4, *) else { return }
        let text = BridgeTabCapture.unreachableText("Shazam", failure: failure)
        #expect(text.contains("Shazam"))
        #expect(text.contains("Privacy & Security › Screen & System Audio Recording"))
        #expect(text != BridgeTabCapture.unreachableText("Shazam"))
        #expect(BridgeTabCapture.unreachableText("Shazam", failure: SharedSoundCapture.TimedOut(seconds: 3)) == BridgeTabCapture.unreachableText("Shazam"))
    }
}

/// What extensions play back from a capture, through Zigzag's own player, while coreaudiod may not answer (#664).
@MainActor
struct NativeAudioOutTests {
    nonisolated private final class FakeOutput: NativeAudioOut.Output, @unchecked Sendable {
        private let state = OSAllocatedUnfairLock(initialState: (stops: 0, offMain: true))
        var stops: Int { state.withLock { $0.stops } }
        var stoppedOffMain: Bool { state.withLock { $0.offMain } }
        func stop() { state.withLock { $0.stops += 1; $0.offMain = $0.offMain && !Thread.isMainThread } }
    }

    nonisolated private final class Daemon: @unchecked Sendable {
        let gate = DispatchSemaphore(value: 0)
        let delay: TimeInterval?
        let fails: Bool
        private let state = OSAllocatedUnfairLock(initialState: (outputs: [FakeOutput](), calls: 0, offMain: true))
        init(delay: TimeInterval? = nil, fails: Bool = false) { self.delay = delay; self.fails = fails }
        var outputs: [FakeOutput] { state.withLock { $0.outputs } }
        var calls: Int { state.withLock { $0.calls } }
        var startedOffMain: Bool { state.withLock { $0.offMain } }
        struct Refused: Error {}

        func start() throws -> FakeOutput {
            state.withLock { $0.calls += 1; $0.offMain = $0.offMain && !Thread.isMainThread }
            if fails { throw Refused() }
            if let delay { if delay > 0 { Thread.sleep(forTimeInterval: delay) } } else { _ = gate.wait(timeout: .now() + 10) }
            let output = FakeOutput()
            state.withLock { $0.outputs.append(output) }
            return output
        }

        func release(_ count: Int = 8) { for _ in 0..<count { gate.signal() } }
    }

    private let samples = [Float](repeating: 0.1, count: 960)

    private func until(_ seconds: Double, _ condition: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !condition(), Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
    }

    private func settle(_ queue: DispatchQueue) async {
        await withCheckedContinuation { done in queue.async { done.resume() } }
    }

    @Test func aPlayerThatStartsPlaysAndStopsOffTheMainThread() async {
        let daemon = Daemon(delay: 0)
        let queue = DispatchQueue(label: "zigzag.tests.audio-out")
        let out = NativeAudioOut(queue: queue) { _, _ in try daemon.start() }
        out.feed("a|1", samples: samples, rate: 48000)
        out.feed("a|1", samples: samples, rate: 48000)
        await settle(queue)
        #expect(out.isPlaying)
        #expect(daemon.calls == 1)
        #expect(daemon.startedOffMain)
        out.end(sourcesStartingWith: "a")
        #expect(!out.isPlaying)
        await settle(queue)
        #expect(daemon.outputs.first?.stops == 1)
        #expect(daemon.outputs.first?.stoppedOffMain == true)
    }

    /// A player whose start never returns: feeding it never holds the main thread, it's given up on after the
    /// deadline and not tried again behind the stuck call, and what comes back late is stopped.
    @Test func aPlayerThatNeverStartsDropsThePlaybackNotTheApp() async {
        let daemon = Daemon()
        defer { daemon.release() }
        let queue = DispatchQueue(label: "zigzag.tests.audio-out")
        let out = NativeAudioOut(queue: queue, deadline: 0.5) { _, _ in try daemon.start() }
        let watch = MainThreadWatch()
        watch.start()
        let end = Date().addingTimeInterval(1)
        while Date() < end {
            out.feed("a|1", samples: samples, rate: 48000)
            try? await Task.sleep(for: .milliseconds(20))
        }
        let longest = await watch.stop()
        #expect(longest < MainThreadResponsivenessTests.longestStall, "the main thread was held \(Int(longest * 1000)) ms")
        #expect(!out.isPlaying)
        #expect(out.startsTried == 1)
        // A new capture's sound while the call is still stuck: not tried behind it.
        out.end(sourcesStartingWith: "a")
        out.feed("b|1", samples: samples, rate: 48000)
        #expect(out.startsTried == 1)
        daemon.release()
        await until(2) { daemon.outputs.first?.stops == 1 }
        #expect(daemon.outputs.first?.stops == 1)
        #expect(!out.isPlaying)
    }

    @Test func aPlayerThatStartsAfterTheDeadlineIsStopped() async {
        let daemon = Daemon(delay: 3)
        let queue = DispatchQueue(label: "zigzag.tests.audio-out")
        let out = NativeAudioOut(queue: queue, deadline: 1) { _, _ in try daemon.start() }
        out.feed("a|1", samples: samples, rate: 48000)
        await until(4) { daemon.outputs.first?.stops == 1 }
        #expect(daemon.outputs.first?.stops == 1)
        #expect(!out.isPlaying)
    }

    /// A player that refuses to start: dropped until the capture ends, not asked again for every chunk.
    @Test func aPlayerThatFailsIsNotAskedAgainUntilTheCaptureEnds() async {
        let daemon = Daemon(fails: true)
        let queue = DispatchQueue(label: "zigzag.tests.audio-out")
        let out = NativeAudioOut(queue: queue) { _, _ in try daemon.start() }
        out.feed("a|1", samples: samples, rate: 48000)
        await settle(queue)
        for _ in 0..<10 { out.feed("a|1", samples: samples, rate: 48000) }
        await settle(queue)
        #expect(daemon.calls == 1)
        out.end(sourcesStartingWith: "a")
        out.feed("b|1", samples: samples, rate: 48000)
        await settle(queue)
        #expect(daemon.calls == 2)
    }
}

/// Pages play protected video (Netflix, Apple TV+, Disney+): WebKit's FairPlay Streaming answers through EME, as in
/// Safari. Asked without playing anything.
@MainActor
struct ProtectedVideoTests {
    private final class Loading: NSObject, WKNavigationDelegate {
        var done: CheckedContinuation<Void, Never>?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?.resume(); done = nil }
    }

    @Test func fairPlayIsOfferedToPages() async throws {
        let configuration = WebKitSetup.makeConfiguration(for: Profiles.shared.profile(Profile.defaultID))
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: configuration)
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString("<html><body></body></html>", baseURL: URL(string: "https://example.com/"))
        }
        withExtendedLifetime(loading) {}
        let answer = try await webView.callAsyncJavaScript("""
        try {
          const access = await navigator.requestMediaKeySystemAccess('com.apple.fps', [{
            initDataTypes: ['sinf', 'skd'],
            videoCapabilities: [{ contentType: 'video/mp4; codecs="avc1.42E01E"' }]
          }]);
          return access.keySystem;
        } catch (e) { return 'error: ' + e.name; }
        """, contentWorld: .page) as? String
        #expect(answer == "com.apple.fps")
    }
}

/// `chrome.tts` while macOS's speech service doesn't answer (#664): every call to the voice is made off the main thread,
/// and one that doesn't come back is given up on.
@MainActor
struct ExtensionSpeechTests {
    /// Stands in for macOS's synthesizer: the first `stuck` voices made never answer a call until `release` (at most
    /// 10 s, so a regression fails rather than hangs). The rest say each utterance started. Nothing is heard.
    nonisolated private final class Voices: @unchecked Sendable {
        let gate = DispatchSemaphore(value: 0)
        private let state = OSAllocatedUnfairLock(initialState: (made: 0, spoken: 0, stopped: 0, offMain: true))
        private let stuck: Int
        init(stuck: Int) { self.stuck = stuck }
        var made: Int { state.withLock { $0.made } }
        var spoken: Int { state.withLock { $0.spoken } }
        var stopped: Int { state.withLock { $0.stopped } }
        var calledOffMain: Bool { state.withLock { $0.offMain } }

        func make(_ heard: @escaping @Sendable (SpeechHeard) -> Void) -> SpeechVoice {
            let number = state.withLock { $0.made += 1; return $0.made }
            return Voice(voices: self, stuck: number <= stuck, heard: heard)
        }

        func called() { state.withLock { $0.offMain = $0.offMain && !Thread.isMainThread } }
        func spoke() { state.withLock { $0.spoken += 1 } }
        func wasStopped() { state.withLock { $0.stopped += 1 } }
        func release() { for _ in 0..<8 { gate.signal() } }
    }

    nonisolated private final class Voice: SpeechVoice, @unchecked Sendable {
        let voices: Voices, stuck: Bool, heard: @Sendable (SpeechHeard) -> Void
        init(voices: Voices, stuck: Bool, heard: @escaping @Sendable (SpeechHeard) -> Void) {
            self.voices = voices; self.stuck = stuck; self.heard = heard
        }
        private func answer() {
            voices.called()
            if stuck { _ = voices.gate.wait(timeout: .now() + 10) }
        }
        func speak(_ utterance: AVSpeechUtterance) {
            answer()
            voices.spoke()
            heard(SpeechHeard(utterance: ObjectIdentifier(utterance), type: "start"))
        }
        func stop() { answer(); voices.wasStopped() }
        func pause() { answer() }
        func resume() { answer() }
        var isSpeaking: Bool { answer(); return false }
    }

    private func until(_ seconds: Double, _ condition: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !condition(), Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// A voice whose calls never return: the main thread is never held, the utterance ends with an error after the
    /// deadline, and the next one speaks on a fresh voice. The stuck voice answering late is passed over.
    @Test func aVoiceThatNeverAnswersNeverHoldsTheMainThreadAndIsReplaced() async throws {
        let voices = Voices(stuck: 1)
        defer { voices.release() }
        let speech = BridgeSpeech(host: Profiles.shared.default.extensions, deadline: 0.5) { voices.make($0) }
        var events: [(id: String, event: [String: Any])] = []
        speech.sent = { _, id, event in events.append((id, event)) }
        let watch = MainThreadWatch()
        watch.start()
        let asked = Date()
        _ = try await speech.call("speak", args: ["Hello", ["__utterance": "u1"]], extensionID: "a")
        #expect(Date().timeIntervalSince(asked) < 2)
        let longest = await watch.stop()
        #expect(longest < 0.05, "the main thread was held \(Int(longest * 1000)) ms")
        #expect(events.count == 1)
        #expect(events.first?.id == "u1")
        #expect(events.first?.event["type"] as? String == "error")
        #expect(events.first?.event["errorMessage"] as? String == BridgeSpeech.notAnswering)
        #expect(voices.calledOffMain)

        _ = try await speech.call("speak", args: ["Again", ["__utterance": "u2"]], extensionID: "a")
        await until(2) { events.count == 2 }
        #expect(voices.made == 2)
        #expect(events.last?.id == "u2")
        #expect(events.last?.event["type"] as? String == "start")

        // The stuck voice comes back: what it says of the first utterance never reaches the extension.
        voices.release()
        await until(2) { voices.spoken == 2 }
        try await Task.sleep(for: .milliseconds(200))
        #expect(voices.spoken == 2)
        #expect(events.count == 2)
        #expect(voices.calledOffMain)
        speech.shutDown()
    }

    /// An extension that never asked how its speech goes is stopped too when it's turned off, removed or updated, and
    /// hears nothing of it.
    @Test func speechNobodyListensToStopsWithItsExtension() async throws {
        let voices = Voices(stuck: 0)
        let speech = BridgeSpeech(host: Profiles.shared.default.extensions, deadline: 2) { voices.make($0) }
        var events = 0
        speech.sent = { _, _, _ in events += 1 }
        _ = try await speech.call("speak", args: ["Hello", ["enqueue": true]], extensionID: "a")
        await until(2) { voices.spoken == 1 }
        #expect(voices.stopped == 0)
        speech.release("b")
        try await Task.sleep(for: .milliseconds(100))
        #expect(voices.stopped == 0)
        speech.release("a")
        await until(2) { voices.stopped == 1 }
        #expect(voices.stopped == 1)
        #expect(events == 0)
        speech.shutDown()
    }
}

/// The Mac's alert sound goes through coreaudiod, which may never answer: a beep never holds the main thread (#664).
@MainActor
@Suite(.serialized)
struct AlertSoundTests {
    nonisolated private final class Daemon: @unchecked Sendable {
        let gate = DispatchSemaphore(value: 0)
        private let state = OSAllocatedUnfairLock(initialState: (calls: 0, done: 0, offMain: true))
        var calls: Int { state.withLock { $0.calls } }
        var done: Int { state.withLock { $0.done } }
        var offMain: Bool { state.withLock { $0.offMain } }
        func play() {
            state.withLock { $0.calls += 1; $0.offMain = $0.offMain && !Thread.isMainThread }
            _ = gate.wait(timeout: .now() + 10)
            state.withLock { $0.done += 1 }
        }
    }

    private func until(_ seconds: Double, _ condition: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !condition(), Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// A beep that never comes back: the main thread goes on, beeps meanwhile are skipped rather than queued, and
    /// once it returns the next one plays.
    @Test func aStuckBeepNeverHoldsTheMainThread() async {
        let daemon = Daemon()
        AlertSound.use { daemon.play() }
        defer { AlertSound.use(nil) }
        let watch = MainThreadWatch()
        watch.start()
        #expect(AlertSound.beep())
        await until(2) { daemon.calls == 1 }
        for _ in 0..<5 { #expect(!AlertSound.beep()) }
        try? await Task.sleep(for: .milliseconds(300))
        let longest = await watch.stop()
        #expect(longest < MainThreadResponsivenessTests.longestStall, "the main thread was held \(Int(longest * 1000)) ms")
        #expect(daemon.calls == 1)
        #expect(daemon.offMain)
        daemon.gate.signal()
        await until(2) { daemon.done == 1 }
        await until(2) { AlertSound.beep() }
        await until(2) { daemon.calls == 2 }
        #expect(daemon.calls == 2)
        daemon.gate.signal()
        await until(2) { daemon.done == 2 }
    }

    /// A key nothing took: a ⌘ shortcut still beeps, through the alert sound off the main thread; any other key goes
    /// by quietly; other events are AppKit's.
    @Test func aKeyNothingTookBeepsOffTheMainThread() async throws {
        let daemon = Daemon()
        AlertSound.use { daemon.play() }
        defer { AlertSound.use(nil) }
        func key(_ flags: NSEvent.ModifierFlags) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                                          characters: "j", charactersIgnoringModifiers: "j", isARepeat: false, keyCode: 38))
        }
        let keyDown = #selector(NSResponder.keyDown(with:))
        #expect(QuietKeys.answer(keyDown, try key([])))
        #expect(!QuietKeys.answer(#selector(NSResponder.mouseDown(with:)), try key([.command])))
        try? await Task.sleep(for: .milliseconds(100))
        #expect(daemon.calls == 0)
        #expect(QuietKeys.answer(keyDown, try key([.command])))
        await until(2) { daemon.calls == 1 }
        #expect(daemon.calls == 1)
        #expect(daemon.offMain)
        daemon.gate.signal()
        await until(2) { daemon.done == 1 }
    }
}
