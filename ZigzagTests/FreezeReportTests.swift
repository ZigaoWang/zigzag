import AppKit
import Foundation
import Testing
@testable import Zigzag

/// A freeze note says what the main thread was running (#89): its stack read from another thread, named and cut
/// down to a line a report can carry.
struct FreezeReportTests {
    typealias Frame = MainThreadStack.Frame
    private let app = MainThreadStack.appImage

    @Test func swiftNamesComeOutShort() {
        #expect(MainThreadStack.shortName("Zigzag.BrowserWindowController.showPages(animated: Swift.Bool) -> ()") == "BrowserWindowController.showPages")
        #expect(MainThreadStack.shortName("static Zigzag.DarkPages.attach(to: __C.WKWebView) -> ()") == "DarkPages.attach")
        #expect(MainThreadStack.shortName("partial apply for closure #26 (Zigzag.TabManager.Change) -> () in Zigzag.BrowserWindowController.init(tabManager: Zigzag.TabManager) -> Zigzag.BrowserWindowController")
                == "BrowserWindowController.init")
        #expect(MainThreadStack.shortName("function signature specialization <Arg[1] = Dead> of static Zigzag.DarkPages.(isOurs in _3C1A2B)(__C.WKUserScript) -> Swift.Bool")
                == "DarkPages.isOurs")
        #expect(MainThreadStack.shortName("generic specialization <Swift.Array<Swift.Int>> of Zigzag.TabTree.levels(Swift.Array<Zigzag.TabTree.Node>) -> Swift.Dictionary<Foundation.UUID, Swift.Int>") == "TabTree.levels")
    }

    @Test func otherNamesKeepWhatTheySay() {
        #expect(MainThreadStack.shortName("-[NSApplication run]") == "-[NSApplication run]")
        #expect(MainThreadStack.shortName("WebKit::WebViewImpl::viewDidMoveToWindow()") == "WebKit::WebViewImpl::viewDidMoveToWindow")
        #expect(MainThreadStack.demangle("_ZN6WebKit11WebViewImpl19viewDidMoveToWindowEv") == "WebKit::WebViewImpl::viewDidMoveToWindow()")
        #expect(MainThreadStack.shortName("mach_msg2_trap") == "mach_msg2_trap")
    }

    @Test func theSummaryNamesZigzagsFramesAndWhatTheyWaitedIn() {
        let frames = [
            Frame(image: "libsystem_kernel.dylib", symbol: "__psynch_cvwait", offset: 1),
            Frame(image: "WebKit", symbol: "IPC::Connection::waitForMessage", offset: 2),
            Frame(image: "WebKit", symbol: "WebKit::WebViewImpl::viewDidMoveToWindow", offset: 3),
            Frame(image: app, symbol: "BrowserWebView.viewDidMoveToWindow", offset: 4),
            Frame(image: app, symbol: "PageCardView.show", offset: 5),
            Frame(image: "libswift_Concurrency.dylib", symbol: "Swift.MainActor.assumeIsolated<A>", offset: 6),
            Frame(image: app, symbol: "BrowserWindowController.showPages", offset: 7),
            Frame(image: app, symbol: "BrowserWindowController.showSelectedTab", offset: 8),
            Frame(image: app, symbol: "TabManager.select", offset: 9),
            Frame(image: app, symbol: "main", offset: 10),
        ]
        #expect(MainThreadStack.summary(frames) ==
                "BrowserWebView.viewDidMoveToWindow ← PageCardView.show ← BrowserWindowController.showPages ← BrowserWindowController.showSelectedTab | in WebKit::WebViewImpl::viewDidMoveToWindow (WebKit) → __psynch_cvwait (libsystem_kernel.dylib)")
    }

    /// A release build keeps no names of its own: the place in the app is given, to look up with the build's symbols.
    @Test func framesWithoutNamesGiveTheirPlace() {
        #expect(Frame(image: app, symbol: nil, offset: 0x1a2b).text == "\(app)+0x1a2b")
    }

    private func kernelWait(then callers: [Frame]) -> [Frame] {
        [Frame(image: "libsystem_kernel.dylib", symbol: "mach_msg2_trap", offset: 1),
         Frame(image: "libsystem_kernel.dylib", symbol: "mach_msg2_internal", offset: 2),
         Frame(image: "libsystem_kernel.dylib", symbol: "mach_msg_overwrite", offset: 3),
         Frame(image: "libsystem_kernel.dylib", symbol: "mach_msg", offset: 4)] + callers
    }

    private var eventLoop: [Frame] {
        [Frame(image: "CoreFoundation", symbol: "__CFRunLoopServiceMachPort", offset: 5),
         Frame(image: "CoreFoundation", symbol: "__CFRunLoopRun", offset: 6),
         Frame(image: "CoreFoundation", symbol: "_CFRunLoopRunSpecificWithOptions", offset: 7),
         Frame(image: "HIToolbox", symbol: "RunCurrentEventLoopInMode", offset: 8),
         Frame(image: "AppKit", symbol: "-[NSApplication run]", offset: 9),
         Frame(image: "AppKit", symbol: "NSApplicationMain", offset: 10), Frame(image: app, symbol: "main", offset: 11)]
    }

    @Test func waitingForWorkIsNotAFreeze() {
        #expect(MainThreadStack.isIdle(kernelWait(then: eventLoop)))
        #expect(!MainThreadStack.isIdle(kernelWait(then: [Frame(image: app, symbol: "Tab.load", offset: 2), Frame(image: app, symbol: "main", offset: 3)])))
    }

    /// Waiting for a reply is a freeze, also in a release build, where every one of Zigzag's frames reads as `main`
    /// (#651): such freezes were taken for waiting for work and never noted.
    @Test func waitingForAReplyIsAFreeze() {
        let xpc = [Frame(image: "libxpc.dylib", symbol: "xpc_connection_send_message_with_reply_sync", offset: 5),
                   Frame(image: app, symbol: "main", offset: 6), Frame(image: app, symbol: "main", offset: 7)] + eventLoop.dropFirst(1)
        #expect(!MainThreadStack.isIdle(kernelWait(then: xpc)))
        // A run loop of its own, started from Zigzag's code (a modal wait), is not the event loop waiting.
        let nested = Array(eventLoop.prefix(3)) + [Frame(image: app, symbol: "main", offset: 12)] + eventLoop.dropFirst(1)
        #expect(!MainThreadStack.isIdle(kernelWait(then: nested)))
    }

    @Test func mostLooksDecide() {
        let a = [Frame(image: app, symbol: "A.run", offset: 1)], b = [Frame(image: app, symbol: "B.run", offset: 2)]
        #expect(MainThreadStack.mostCommon([a, b, b, []]) == b)
        #expect(MainThreadStack.mostCommon([[], []]) == nil)
    }

    /// A slow step's own stack summary is short: a couple of Zigzag frames and at most one called into.
    @Test @MainActor func currentStackSummaryIsBounded() {
        let summary = MainThreadStack.currentSummary(appFrames: 2, systemFrames: 1)
        #expect(!summary.isEmpty)
        #expect(summary.components(separatedBy: " ← ").count <= 2)
        #expect(summary.count < 400)
    }

    /// The look itself, from another thread while the main thread is busy: it finds this test's own code there.
    @Test @MainActor func aLookFindsWhatTheMainThreadIsRunning() {
        MainThreadStack.prepare()
        let found = FramesBox()
        let looked = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            Thread.sleep(forTimeInterval: 0.05)
            found.set(MainThreadStack.frames(MainThreadStack.capture()))
            looked.signal()
        }
        // Busy on the main thread until the look is done.
        let deadline = Date().addingTimeInterval(3)
        while looked.wait(timeout: .now()) == .timedOut, Date() < deadline { busyWork() }
        let frames = found.get()
        #if arch(arm64)
        #expect(frames.count > 3)
        #expect(frames.contains { $0.symbol?.contains("aLookFindsWhatTheMainThreadIsRunning") == true || $0.symbol?.contains("busyWork") == true })
        #endif
    }

    @MainActor @Test func theReportSaysWhatChangesHowPagesScroll() {
        var held = FramePacing.HeldSites()
        held.insert("github.com", now: Date().addingTimeInterval(-60))
        held.insert("amazon.com")
        held.insert("old.example", now: Date().addingTimeInterval(-40 * 24 * 60 * 60))
        let opened = Date().addingTimeInterval(-30)
        let lines = ProblemReport.scrollSettings(dark: .system, bar: .autohide, swipes: true, held: held, since: opened)
        #expect(lines == ["Dark pages system", "Address bar above the page, Autohide", "Swipe between pages on",
                          "Held near 60 fps: 2 sites, since Zigzag opened amazon.com"])
        // Sites held before Zigzag opened are only counted.
        #expect(ProblemReport.scrollSettings(dark: .off, bar: .off, swipes: false, held: held, since: Date()).last == "Held near 60 fps: 2 sites")
        #expect(ProblemReport.scrollSettings(dark: .off, bar: .off, swipes: false, held: .init(), since: opened).last == "Held near 60 fps: none")
    }

    @MainActor @Test func theReportSaysWhyEachSiteIsHeld() {
        var held = FramePacing.HeldSites()
        held.insert("github.com", reason: .scrolling, now: Date().addingTimeInterval(-10))
        held.insert("youtube.com", reason: .input)
        let lines = ProblemReport.scrollSettings(dark: .off, bar: .off, swipes: false, held: held, since: Date().addingTimeInterval(-30))
        #expect(lines.last == "Held near 60 fps: 2 sites, since Zigzag opened youtube.com (after clicks and keys), github.com (scrolling)")
    }

    @MainActor @Test func theReportSaysASiteHeldForLateAnswers() {
        var held = FramePacing.HeldSites()
        held.insert("youtube.com", reason: .answers)
        let lines = ProblemReport.scrollSettings(dark: .off, bar: .off, swipes: false, held: held, since: Date().addingTimeInterval(-30))
        #expect(lines.last == "Held near 60 fps: 1 site, since Zigzag opened youtube.com (answering clicks late)")
    }

    /// A report says where each window's space swipe stands, so swipes that stopped can be told apart (#775).
    @MainActor @Test func theReportSaysWhereSpaceSwipesStand() {
        let fine = ProblemReport.SpaceSwipeStatus(state: "idle", lastScroll: 4.6, lastSwitch: 300, pageSwipe: "idle")
        var stuck = ProblemReport.SpaceSwipeStatus(state: "finished", lastScroll: nil, landing: true, handOff: true, listDragging: true, fingerSwipe: false)
        stuck.sidebarShown = false
        stuck.deskShown = true
        stuck.coveredBy = "FloatingPanelView"
        #expect(ProblemReport.swipeLines([fine, stuck]) == [
            "Window 1: sidebar shown, swipe idle, last sidebar scroll 4 s ago, last switch by swipe 5 min ago, page swipe idle",
            "Window 2: sidebar hidden, swipe finished, landing, handing off, list dragging, finger swipe off, desk shown, covered by FloatingPanelView, last sidebar scroll never, last switch by swipe never",
        ])
        #expect(ProblemReport.swipeLines([]) == ["No windows"])
    }

    /// A fresh window's swipe reads idle, never scrolled, nothing covering the sidebar.
    @MainActor @Test func aNewWindowsSpaceSwipeIsIdle() {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 680))
        defer { controller.window?.close() }
        controller.root.layoutSubtreeIfNeeded()
        let status = controller.spaceSwipeStatus
        #expect(status.state == "idle")
        #expect(status.lastScroll == nil && status.lastSwitch == nil)
        #expect(!status.landing && !status.handOff && !status.listDragging && !status.deskShown)
    }

    @MainActor @Test func theReportSaysHowFastEachDisplayDraws() {
        #expect(ProblemReport.displays([144, 60], everyPageNear60: false) == "Displays: 144 Hz, 60 Hz")
        #expect(ProblemReport.displays([120], everyPageNear60: true) == "Displays: 120 Hz, every page held near 60 fps by Feature Flags")
        #expect(ProblemReport.displays([], everyPageNear60: false) == "Displays: none")
    }

    @inline(never) private func busyWork() {
        var x = 0
        for i in 0..<10_000 { x &+= i &* 31 }
        if x == 42 { print(x) }
    }
}

/// Short stalls are noted with what was going on, at most one note every few seconds, the rest counted.
struct StallNoteTests {
    @Test func aStallSaysHowLongWhatItHandledAndWhatRan() {
        #expect(Stalls.detail(ms: 119.6, event: "a scroll", marks: ["session save", "sidebar reload", "session save"], more: 0, longest: 0)
                == "120 ms, handling a scroll, in session save, sidebar reload")
        #expect(Stalls.detail(ms: 64, event: nil, marks: [], more: 3, longest: 210.2) == "64 ms (3 more since, longest 210 ms)")
        #expect(Stalls.name(of: .scrollWheel) == "a scroll")
        #expect(Stalls.name(of: .leftMouseUp) == "a click")
    }

    /// A stall mostly spent waiting says how little of it was work, and whether Zigzag was in the background or the
    /// Mac short of memory (#716); one spent working doesn't say its CPU time.
    @Test func aStallSaysWhetherItWasWaitingInTheBackgroundOrShortOfMemory() {
        #expect(Stalls.detail(ms: 2326, working: 41.4, inBackground: true, lowMemory: true, event: nil, marks: [], more: 0, longest: 0)
                == "2326 ms, 41 ms of it working, Zigzag in the background, Mac low on memory")
        #expect(Stalls.detail(ms: 90, working: 85, event: "a scroll", marks: ["address change"], more: 0, longest: 0)
                == "90 ms, handling a scroll, in address change")
        #expect(Stalls.detail(ms: 300, working: 20, lowMemory: true, event: nil, marks: [], more: 2, longest: 900)
                == "300 ms, 20 ms of it working, Mac low on memory (2 more since, longest 900 ms)")
    }

    /// A step that took half a frame or more is named with its time; quick ones aren't timed into the note.
    @Test func aStallNamesItsSlowSteps() {
        #expect(Stalls.detail(ms: 80, event: "a click", marks: ["tab switch"], slow: ["pages 41 ms", "sidebar rows 12 ms"], more: 1, longest: 60)
                == "80 ms, handling a click, in tab switch, slow: pages 41 ms, sidebar rows 12 ms (1 more since, longest 60 ms)")

        // Slow steps bring along their bounded stacks, capped in count and length.
        #expect(Stalls.slowDetail(what: "pages", ms: 41.4, stack: "BrowserWindowController.showPages ← Main.run") == "pages 41 ms, stack: BrowserWindowController.showPages ← Main.run")
        #expect(Stalls.slowDetail(what: "pages", ms: 41.4, stack: nil) == "pages 41 ms")
        let long = String(repeating: "x", count: 400)
        let detail = Stalls.detail(ms: 80, event: nil, marks: [], slow: ["pages 41 ms", "rows 12 ms"], more: 0, longest: 0,
                                   slowStacks: ["old stack", "second stack", long])
        #expect(detail.contains(", slow stacks: second stack | \(String(repeating: "x", count: 160))"))
        #expect(!detail.contains("old stack"))
        #expect(Stalls.detail(ms: 80, event: nil, marks: [], more: 0, longest: 0).contains("slow stacks") == false)

        SwitchSteps.debugTimes = [:]
        #expect(SwitchSteps.time("a quick step") { 7 } == 7)
        SwitchSteps.time("a slow step") { Thread.sleep(forTimeInterval: Stalls.slowStep / 1000 + 0.004) }
        #expect(Stalls.shared.debugSlowSteps.contains { $0.hasPrefix("a slow step ") })
        #expect(!Stalls.shared.debugSlowSteps.contains { $0.hasPrefix("a quick step") })
        #expect((SwitchSteps.debugTimes["a slow step"]?.elapsed ?? 0) >= Stalls.slowStep)
    }

    @Test func stallsCloseTogetherWaitForTheNextNote() {
        var pacing = Stalls.Pacing()
        let first = pacing.add(60, at: 100)
        #expect(first?.more == 0)
        #expect(pacing.add(80, at: 101) == nil)
        #expect(pacing.add(200, at: 105) == nil)
        let next = pacing.add(55, at: 100 + Stalls.noteEvery)
        #expect(next?.more == 2 && next?.longest == 200)
        #expect(pacing.add(70, at: 100 + Stalls.noteEvery + 1) == nil)
    }
}

/// Hands the look's frames back from the thread that took it.
nonisolated private final class FramesBox: @unchecked Sendable {
    private let lock = NSLock()
    private var frames: [MainThreadStack.Frame] = []
    func set(_ value: [MainThreadStack.Frame]) { lock.lock(); frames = value; lock.unlock() }
    func get() -> [MainThreadStack.Frame] { lock.lock(); defer { lock.unlock() }; return frames }
}
