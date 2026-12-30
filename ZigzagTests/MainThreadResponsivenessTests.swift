import AppKit
import Network
import Testing
import WebKit
import os
@testable import Zigzag

/// Everyday flows stay quick on the main thread with several extensions on: ⌘T and Return, switching tabs and going
/// to another page never stall it, and what a tab asks of each extension's records touches no disk.
@MainActor
@Suite(.serialized)
struct MainThreadResponsivenessTests {
    static let extensionCount = 8
    /// The longest the main thread may be held once the first page is up.
    static let longestStall = 0.1

    /// What a tab asks about each extension (on, site access, exclusions, its package), and where its pictures are
    /// read from, is answered without making a folder on the main thread, however many extensions and tabs (#651).
    @Test func askingAboutExtensionsForATabTouchesNoDisk() throws {
        let library = Library.shared
        let info = library.addProfile(name: "Responsiveness test")
        let installs = Profiles.shared.profile(info.id).installs
        let ids = (0..<Self.extensionCount).map { String(repeating: Character(UnicodeScalar(UInt8(97 + $0))), count: 32) }
        defer {
            for id in ids { installs.remove(id) }
            library.removeProfile(info.id)
            library.finishedRemovingProfile(info.id)
        }
        for id in ids { installs.save(ExtensionInstalls.State(enabled: true, siteAccess: .all), for: id) }
        func askForATab() {
            for id in ids {
                _ = installs.isEnabled(id)
                _ = installs.siteAccess(id)
                _ = installs.excludedSites(id)
                _ = installs.offSites(id)
                _ = installs.allowsPrivate(id)
                _ = ExtensionStore.package(id)
                _ = ExtensionStore.isUnpacked(id)
            }
            // What a sidebar row or a space's page reads its pictures from.
            _ = SpaceBackground.isKept("none.jpg")
            _ = PageImageIcon.image(PageImageIcon.prefix + "none.png", points: 16)
        }
        askForATab()
        let made = Paths.directoriesMade.withLock { $0 }
        let reads = ExtensionStore.reads
        for _ in 0..<50 { askForATab() }
        #expect(Paths.directoriesMade.withLock { $0 } == made)
        #expect(ExtensionStore.reads == reads)
    }

    /// ⌘T then Return, switching back and forth and going to another page, in a window whose space has several
    /// extensions running that listen to every tab event: the main thread is never held past `longestStall`, and
    /// makes no folders.
    @Test func everydayFlowsWithExtensionsNeverStall() async throws {
        guard #available(macOS 15.4, *) else { return }
        let server = try FlowPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()

        // The test host's own extensions folder, not an override, so lookups go the way they do in the app.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-responsive-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var loaded: [String] = []
        let before = Library.shared.snapshot
        let info = Library.shared.addProfile(name: "Responsiveness flows")
        let profile = Profiles.shared.profile(info.id)
        defer {
            for id in profile.installs.installedIDs { profile.extensions.unload(id) }
            for id in loaded { try? FileManager.default.removeItem(at: ExtensionStore.folder(for: id)) }
            ExtensionStore.forgetWhatWasRead()
            Library.shared.removeProfile(info.id)
            Library.shared.finishedRemovingProfile(info.id)
            Library.shared.restore(before)
            try? FileManager.default.removeItem(at: folder)
        }
        while !profile.extensions.finishedLoading { await Task.yield() }
        for index in 0..<Self.extensionCount {
            let package = folder.appendingPathComponent("Extension \(index)", isDirectory: true)
            try Self.writeExtension(index, to: package)
            #expect(await ExtensionStore.loadUnpacked(package, in: profile) != nil)
            loaded.append(ExtensionStore.unpackedID(for: package))
        }
        #expect(profile.extensions.contexts.count == Self.extensionCount)

        let space = Library.shared.addSpace(name: "Responsiveness flows", profile: info.id).id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let first = manager.newTab(url: address.appendingPathComponent("first"), spaceID: space, select: true)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 960, height: 560))
        defer { controller.window?.close() }
        controller.window?.orderBack(nil)
        try await waitUntilLoaded(first)

        let watch = MainThreadWatch()
        watch.start()
        let made = Paths.directoriesMade.withLock { $0 }
        for round in 0..<3 {
            // ⌘T, type an address, Return.
            controller.newTab(nil)
            #expect(controller.commandBar.isVisible)
            controller.commandBar.debugType(address.appendingPathComponent("typed-\(round)").absoluteString)
            controller.commandBar.debugEnter()
            let typed = try #require(manager.selectedTab)
            #expect(typed !== first)
            try await waitUntilLoaded(typed)
            // Back to the first tab and to the new one again.
            manager.select(first)
            try await Task.sleep(for: .milliseconds(150))
            manager.select(typed)
            try await Task.sleep(for: .milliseconds(150))
            // Another page in the same tab.
            typed.load(address.appendingPathComponent("next-\(round)"))
            try await waitUntilLoaded(typed)
        }
        // The extensions' answers to the last events come in too.
        try await Task.sleep(for: .milliseconds(500))
        let longest = await watch.stop()
        #expect(longest < Self.longestStall, "the main thread was held \(Int(longest * 1000)) ms")
        #expect(Paths.directoriesMade.withLock { $0 } == made)
    }

    private func waitUntilLoaded(_ tab: Tab, seconds: Double = 15) async throws {
        let start = Date()
        try await Task.sleep(for: .milliseconds(50))
        while tab.webView == nil || tab.webView?.isLoading == true || tab.webView?.url == nil {
            if Date().timeIntervalSince(start) > seconds { Issue.record("page didn't load"); return }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// A Chrome extension whose background hears every tab event and asks about the tabs, as password managers
    /// and user script managers do, with a content script that writes to its storage on each page.
    private static func writeExtension(_ index: Int, to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let manifest: [String: Any] = [
            "manifest_version": 3, "name": "Responsiveness \(index)", "version": "1.0",
            "permissions": ["tabs", "storage"], "host_permissions": ["<all_urls>"],
            "background": ["service_worker": "background.js"],
            "content_scripts": [["matches": ["<all_urls>"], "js": ["content.js"], "all_frames": true, "run_at": "document_start"]],
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"))
        let background = """
        const note = async () => { const tabs = await chrome.tabs.query({}); await chrome.storage.local.set({ tabs: tabs.map(t => t.url) }); };
        chrome.tabs.onCreated.addListener(note);
        chrome.tabs.onUpdated.addListener(note);
        chrome.tabs.onActivated.addListener(note);
        chrome.runtime.onMessage.addListener((message, sender, reply) => { reply({ seen: message.page }); });
        """
        try Data(background.utf8).write(to: folder.appendingPathComponent("background.js"))
        let content = "chrome.runtime.sendMessage({ page: location.href, padding: 'x'.repeat(20000) }).catch(() => {});"
        try Data(content.utf8).write(to: folder.appendingPathComponent("content.js"))
    }
}

/// How long the main thread kept work waiting, at worst, while it watched: another thread asks it to run a block
/// every few milliseconds and times how long each took to start. Only the main thread's own share of a wait counts:
/// its CPU time and the time it was blocked (on a lock, a reply, the disk). Time it was ready to run but had no CPU,
/// as when other test processes fill the Mac, is the machine's, not ours.
nonisolated final class MainThreadWatch: @unchecked Sendable {
    private let state = OSAllocatedUnfairLock(initialState: (running: false, longest: 0.0, stack: [UInt]()))

    /// The main thread's CPU time so far, and whether it's blocked now.
    static func sample(_ thread: thread_act_t) -> (cpu: Double, blocked: Bool) {
        var info = thread_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { thread_info(thread, thread_flavor_t(THREAD_BASIC_INFO), $0, &count) }
        }
        guard result == KERN_SUCCESS else { return (0, false) }
        let cpu = Double(info.user_time.seconds + info.system_time.seconds) + Double(info.user_time.microseconds + info.system_time.microseconds) / 1e6
        return (cpu, info.run_state == TH_STATE_WAITING || info.run_state == TH_STATE_UNINTERRUPTIBLE)
    }

    /// Called on the main thread.
    func start(diagnoseAfter limit: Double = .infinity) {
        dispatchPrecondition(condition: .onQueue(.main))
        if limit.isFinite { MainThreadStack.prepare() }
        state.withLock { $0 = (true, 0, []) }
        let main = pthread_mach_thread_np(pthread_self())
        let thread = Thread { [self] in
            func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }
            while state.withLock({ $0.running }) {
                let asked = now()
                let cpuBefore = Self.sample(main).cpu
                let ran = DispatchSemaphore(value: 0)
                DispatchQueue.main.async { ran.signal() }
                // Every millisecond until it runs: the time the main thread spent blocked. A gap counts only when it
                // was blocked at both ends: this thread, kept off the CPU on a busy Mac, can't tell what came between.
                var blocked = 0.0, last = asked, wasBlocked = Self.sample(main).blocked
                var stack: [UInt]?
                while ran.wait(timeout: .now() + .milliseconds(1)) == .timedOut {
                    let at = now(), isBlocked = Self.sample(main).blocked
                    if isBlocked, wasBlocked { blocked += at - last }
                    last = at
                    wasBlocked = isBlocked
                    // Sample only after this wait already exceeds the allowed main-thread time.
                    if stack == nil, at - asked >= limit, Self.sample(main).cpu - cpuBefore + blocked >= limit {
                        stack = MainThreadStack.capture()
                    }
                }
                let waited = now() - asked
                let held = min(waited, Self.sample(main).cpu - cpuBefore + blocked)
                state.withLock { [stack] in
                    if held > $0.longest {
                        $0.longest = held
                        $0.stack = stack ?? []
                    }
                }
                Thread.sleep(forTimeInterval: 0.005)
            }
        }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// Resolve the frames after timing, so symbol lookup cannot affect the result.
    var longestWaitStack: String {
        MainThreadStack.frames(state.withLock { $0.stack }).prefix(32).map(\.text).joined(separator: "\n")
    }

    /// Stops watching and gives the longest wait, in seconds.
    @MainActor func stop() async -> Double {
        state.withLock { $0.running = false }
        // Its last block needs the main thread, given back while this waits.
        try? await Task.sleep(for: .milliseconds(50))
        return state.withLock { $0.longest }
    }
}

/// The main thread's own time, in seconds: its CPU time and the time it was blocked (a lock, a reply, the disk),
/// sampled from another thread every half millisecond. Time it was ready to run but had no CPU, as on a Mac full of
/// test processes, isn't in it.
nonisolated final class MainThreadTime: @unchecked Sendable {
    private let state = OSAllocatedUnfairLock(initialState: (running: true, blocked: 0.0))
    private let main: thread_act_t

    /// Made on the main thread.
    init() {
        dispatchPrecondition(condition: .onQueue(.main))
        main = pthread_mach_thread_np(pthread_self())
        let thread = Thread { [self] in
            var last = DispatchTime.now().uptimeNanoseconds, wasBlocked = MainThreadWatch.sample(main).blocked
            while state.withLock({ $0.running }) {
                Thread.sleep(forTimeInterval: 0.0005)
                let at = DispatchTime.now().uptimeNanoseconds
                let step = Double(at - last) / 1e9
                last = at
                // Blocked at both ends of the step: a step this thread was kept off the CPU for isn't a guess.
                let isBlocked = MainThreadWatch.sample(main).blocked
                if isBlocked, wasBlocked { state.withLock { $0.blocked += step } }
                wasBlocked = isBlocked
            }
        }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    var now: Double { MainThreadWatch.sample(main).cpu + state.withLock { $0.blocked } }

    func stop() { state.withLock { $0.running = false } }
}

/// The first tab after launch, in a process that hasn't made a web view yet: opening it never holds the main thread
/// past `longestStall` (#651). Run on its own (`--only FirstPageTests`); after another suite's pages, it has nothing to
/// time.
@MainActor
@Suite(.serialized)
struct FirstPageTests {
    @Test func theFirstTabAfterLaunchDoesNotStall() async throws {
        let server = try FlowPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let space = Library.shared.addSpace(name: "First page").id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 960, height: 560))
        defer { controller.window?.close() }
        controller.window?.orderBack(nil)
        // The window up and idle, as after launch.
        try await Task.sleep(for: .seconds(2))
        // Read at launch, off the main thread.
        #expect(DarkReaderFixes.isRead)

        MainThreadStack.prepare()
        let looks = StackLooks()
        looks.start()
        let watch = MainThreadWatch()
        watch.start()
        let time = MainThreadTime()
        let before = time.now
        let tab = manager.newTab(url: address.appendingPathComponent("first"), spaceID: space, select: true)
        let start = Date()
        while tab.webView == nil || tab.webView?.isLoading == true || tab.webView?.url == nil {
            if Date().timeIntervalSince(start) > 15 { Issue.record("page didn't load"); break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let spent = time.now - before
        time.stop()
        let longest = await watch.stop()
        let seen = looks.stop()
        print("first tab: longest hold \(Int(longest * 1000)) ms, main thread \(Int(spent * 1000)) ms; looks \(seen.summary)")
        // The fixes aren't read on the main thread.
        #expect(seen.counts["DarkReaderFixes"] == 0)
        #expect(longest < MainThreadResponsivenessTests.longestStall, "the main thread was held \(Int(longest * 1000)) ms")
    }
}

/// The main thread's stack every 2 ms, counting looks that were in each of the first web view's known costs.
nonisolated private final class StackLooks: @unchecked Sendable {
    private let state = OSAllocatedUnfairLock(initialState: (running: true, stacks: [[UInt]]()))
    func start() {
        Thread.detachNewThread { [self] in
            while state.withLock({ $0.running }) {
                let stack = MainThreadStack.capture()
                state.withLock { $0.stacks.append(stack) }
                Thread.sleep(forTimeInterval: 0.002)
            }
        }
    }
    func stop() -> (summary: String, counts: [String: Int]) {
        let stacks = state.withLock { $0.running = false; return $0.stacks }
        let names = ["DarkReaderFixes", "ensureGPUProcess", "registerUserInstalledFonts", "launchProcess", "WKWebView initWithFrame"]
        var counts = Dictionary(uniqueKeysWithValues: names.map { ($0, 0) })
        for stack in stacks {
            let symbols = MainThreadStack.frames(stack).compactMap(\.symbol)
            for name in names where symbols.contains(where: { $0.contains(name) }) { counts[name, default: 0] += 1 }
        }
        return ("\(stacks.count) total, " + names.map { "\($0) \(counts[$0] ?? 0)" }.joined(separator: ", "), counts)
    }
}

/// Every path answers with the same small page.
nonisolated final class FlowPageServer: @unchecked Sendable {
    let listener: NWListener
    private let queue = DispatchQueue(label: "zigzag.tests.responsiveness-server")
    private static let html = "<!doctype html><title>Flow</title><p>Flow page</p><iframe srcdoc='<p>frame</p>'></iframe>"

    init() throws {
        listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { [queue] connection in
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { _, _, _, _ in
                let html = Self.html
                let reply = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n\(html)"
                connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
    }

    func start() async throws -> URL {
        try await withCheckedThrowingContinuation { done in
            listener.stateUpdateHandler = { [listener] state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    done.resume(returning: URL(string: "http://127.0.0.1:\(listener.port!.rawValue)/")!)
                case .failed(let error):
                    listener.stateUpdateHandler = nil
                    done.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }
}

/// Tab switches among long pages, each in its own color: Zigzag's own share of a switch stays small beside WebKit's
/// (moving the same pages in and out of a plain window), the bar above the page takes the new page's color in the
/// switch's first frame, and the page left gets its picture. A page with work to do when shown holds the main thread
/// in WebKit until it has drawn; the stall report says so.
@MainActor
@Suite(.serialized)
struct TabSwitchStallTests {
    /// Median ms of main-thread time per switch, the first frame drawn (today about 13, of which WebKit's 4).
    static let switchBudget = 80.0
    /// Median ms a switch may take beyond WebKit's own move of the same pages (today about 9).
    static let ownShareBudget = 30.0

    @Test func switchingTabsStaysQuickAndShowsTheNewPagesColor() async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let place = BrowserRootView.addressBarPlace
        defer { BrowserRootView.addressBarPlace = place }
        BrowserRootView.addressBarPlace = .always
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let colors = ["d0e8ff", "ffe0c0", "e0ffd0", "f0d0ff"]
        let tabs = colors.map { Tab(url: address.appendingPathComponent($0), title: $0, spaceID: space) }
        manager.adopt(tabs, in: space)
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1200, height: 800))
        defer { controller.window?.close() }
        controller.window?.orderBack(nil)
        for tab in tabs {
            manager.select(tab)
            try await waitUntilLoaded(tab)
            try await Task.sleep(for: .milliseconds(300))
        }
        try await Task.sleep(for: .milliseconds(500))

        let time = MainThreadTime()
        defer { time.stop() }
        var costs: [Double] = []
        for round in 0..<16 {
            let tab = tabs[round % tabs.count], left = manager.selectedTab
            let start = time.now
            manager.select(tab)
            controller.window?.contentView?.layoutSubtreeIfNeeded()
            controller.window?.displayIfNeeded()
            CATransaction.flush()
            costs.append((time.now - start) * 1000)
            // The first frame's bar is in the new page's own color.
            #expect(controller.root.card.webView === tab.webView)
            #expect(Self.hex(controller.root.topBar.pageColor) == colors[round % tabs.count], "the bar's color after switching to \(colors[round % tabs.count])")
            try await Task.sleep(for: .milliseconds(300))
            // The page left was pictured.
            if let left, left !== tab { #expect(left.snapshot != nil) }
        }

        // The same pages moved in and out of a plain window: WebKit's own share.
        let plain = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 1200, height: 800), styleMask: [.titled], backing: .buffered, defer: false)
        plain.isReleasedWhenClosed = false
        defer { plain.close() }
        plain.orderBack(nil)
        controller.window?.orderOut(nil)
        let pages = tabs.compactMap(\.webView)
        for page in pages { page.removeFromSuperview() }
        try await Task.sleep(for: .milliseconds(300))
        var bare: [Double] = []
        var shown: WKWebView?
        for round in 0..<16 {
            let page = pages[round % pages.count]
            let start = time.now
            page.frame = plain.contentView?.bounds ?? .zero
            plain.contentView?.addSubview(page)
            shown?.removeFromSuperview()
            shown = page
            plain.displayIfNeeded()
            CATransaction.flush()
            bare.append((time.now - start) * 1000)
            try await Task.sleep(for: .milliseconds(300))
        }
        shown?.removeFromSuperview()

        // The first of each is a page's first time back.
        let median = PerformanceBudgetTests.median(Array(costs.dropFirst(tabs.count)))
        let webKit = PerformanceBudgetTests.median(Array(bare.dropFirst(tabs.count)))
        print(String(format: "PERF BUDGET tab switch: median %.1f ms, WebKit alone %.1f ms; runs %@; WebKit %@", median, webKit,
                     costs.map { String(format: "%.0f", $0) }.joined(separator: " "), bare.map { String(format: "%.0f", $0) }.joined(separator: " ")))
        #expect(median < Self.switchBudget, "a tab switch took \(Int(median)) ms of the main thread")
        #expect(median - webKit < Self.ownShareBudget, "a tab switch took \(Int(median - webKit)) ms beyond WebKit's own")
    }

    /// Most main-thread ms a switch to a pictured page may take, the first frame drawn (about 12 on its own, 25 beside other suites).
    static let pictureSwitchBudget = 30.0
    /// Most ms WebKit may hold a pictured page's move into the window (about 75 when it waits for the page to draw).
    static let pictureMoveBudget = 8.0

    /// Busy pages WebKit would hold the main thread for until drawn (about 75 ms): their pictures stand in and the switch doesn't wait.
    @Test func heavyTabsSwitchWithoutWaitingForThePage() async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let colors = ["d0e8ff", "ffe0c0", "e0ffd0", "f0d0ff"]
        let tabs = colors.map { Tab(url: address.appendingPathComponent("\($0)/busy"), title: $0, spaceID: space) }
        manager.adopt(tabs, in: space)
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1200, height: 800))
        defer { controller.window?.close() }
        controller.window?.orderBack(nil)
        for tab in tabs + [tabs[0]] {
            manager.select(tab)
            try await waitUntilLoaded(tab)
            // Scrolled down, so the picture has to be of where the page is.
            _ = try? await tab.webView?.evaluateJavaScript("window.scrollTo(0, 3000)")
            try await Task.sleep(for: .milliseconds(400))
        }

        let time = MainThreadTime()
        defer { time.stop() }
        var costs: [Double] = [], moves: [Double] = []
        for round in 1...12 {
            let tab = tabs[round % tabs.count]
            #expect(tab.readySnapshot != nil && tab.pictured != nil, "\(colors[round % tabs.count]) has a picture")
            BrowserWebView.debugLastMoveIn = .seconds(1)
            let start = time.now
            manager.select(tab)
            controller.window?.contentView?.layoutSubtreeIfNeeded()
            controller.window?.displayIfNeeded()
            CATransaction.flush()
            costs.append((time.now - start) * 1000)
            let moved = BrowserWebView.debugLastMoveIn.components
            moves.append(Double(moved.seconds) * 1000 + Double(moved.attoseconds) / 1e15)
            let holder = try #require(tab.pageHolder), webView = try #require(tab.webView)
            #expect(controller.root.card.webView === webView)
            // The picture is exactly over the page, and a click there goes to the page.
            let picture = try #require(holder.picture, "a picture covers \(colors[round % tabs.count])")
            #expect(picture.frame == webView.frame)
            let image = try #require(tab.readySnapshot)
            let hit = holder.hitTest(NSPoint(x: holder.frame.midX, y: holder.frame.midY))
            #expect(hit === webView || hit?.isDescendant(of: webView) == true)
            // The live page takes over once WebKit has drawn it.
            let shown = Date()
            while holder.picture != nil, Date().timeIntervalSince(shown) < 2 { try await Task.sleep(for: .milliseconds(10)) }
            #expect(holder.picture == nil, "the live page took over")
            #expect(Date().timeIntervalSince(shown) < PageHolder.pictureLimit)
            // The picture has the live page's pixels.
            if round <= tabs.count {
                let config = WKSnapshotConfiguration()
                config.snapshotWidth = NSNumber(value: Double(webView.bounds.width))
                let live = try await webView.takeSnapshot(configuration: config)
                let liveImage = try #require(live.cgImage(forProposedRect: nil, context: nil, hints: nil))
                let differ = Self.differingShare(image, liveImage)
                #expect(differ < 0.01, "\(Int(differ * 100))% of the picture of \(colors[round % tabs.count]) differs from the page")
            }
            try await Task.sleep(for: .milliseconds(300))
        }
        let median = PerformanceBudgetTests.median(costs), move = PerformanceBudgetTests.median(moves)
        print(String(format: "PERF BUDGET heavy tab switch with a picture: median %.1f ms, WebKit's move %.1f ms; runs %@; moves %@", median, move,
                     costs.map { String(format: "%.0f", $0) }.joined(separator: " "), moves.map { String(format: "%.1f", $0) }.joined(separator: " ")))
        #expect(move <= Self.pictureMoveBudget, "WebKit held a pictured page's move \(Int(move)) ms")
        #expect(median <= Self.pictureSwitchBudget, "a switch to a pictured page took \(Int(median)) ms of the main thread")
    }

    /// The share of pixels that differ between two pictures of one size; 1 for pictures of other sizes.
    static func differingShare(_ a: CGImage, _ b: CGImage) -> Double {
        guard a.width == b.width, a.height == b.height else { return 1 }
        func rgba(_ image: CGImage) -> [UInt8] {
            var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
            bytes.withUnsafeMutableBytes { buffer in
                let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            }
            return bytes
        }
        let one = rgba(a), two = rgba(b)
        var differ = 0
        for i in stride(from: 0, to: one.count, by: 4) where (0..<3).contains(where: { abs(Int(one[i + $0]) - Int(two[i + $0])) > 8 }) { differ += 1 }
        return Double(differ) / Double(a.width * a.height)
    }

    /// A picture stands in only at the page's exact size and address, and only while recent.
    @Test func aPictureStandsInOnlyForThePageAsItShows() {
        let url = URL(string: "https://example.com/a")
        let page = CGSize(width: 900, height: 700)
        #expect(PageHolder.pictureFits(pixels: CGSize(width: 1800, height: 1400), scale: 2, page: page, takenAt: url, shownAt: url, age: 5))
        #expect(!PageHolder.pictureFits(pixels: CGSize(width: 1800, height: 1400), scale: 2, page: CGSize(width: 901, height: 700), takenAt: url, shownAt: url, age: 5))
        #expect(!PageHolder.pictureFits(pixels: CGSize(width: 900, height: 700), scale: 2, page: page, takenAt: url, shownAt: url, age: 5))
        #expect(!PageHolder.pictureFits(pixels: CGSize(width: 1800, height: 1400), scale: 2, page: page, takenAt: url, shownAt: URL(string: "https://example.com/b"), age: 5))
        #expect(!PageHolder.pictureFits(pixels: CGSize(width: 1800, height: 1400), scale: 2, page: page, takenAt: nil, shownAt: nil, age: 5))
        #expect(!PageHolder.pictureFits(pixels: CGSize(width: 1800, height: 1400), scale: 2, page: page, takenAt: url, shownAt: url, age: PageHolder.pictureAge + 1))
    }

    /// Back to a tab before the picture taken as it was left is done: no picture stands in, since the one before may
    /// not show the page as it was left. Once the new one is done, it does.
    @Test func backBeforeItsPictureIsDoneShowsNoOlderPicture() async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let one = Tab(url: address.appendingPathComponent("d0e8ff"), title: "One", spaceID: space)
        let two = Tab(url: address.appendingPathComponent("ffe0c0"), title: "Two", spaceID: space)
        manager.adopt([one, two], in: space)
        manager.select(two)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 700))
        defer { controller.window?.close() }
        controller.window?.orderBack(nil)
        try await waitUntilLoaded(two)
        manager.select(one)
        try await waitUntilLoaded(one)
        try await Task.sleep(for: .milliseconds(400))
        func away(andBack wait: Bool) async throws -> Bool {
            manager.select(two)
            if wait { try await Task.sleep(for: .milliseconds(400)) }
            manager.select(one)
            controller.window?.contentView?.layoutSubtreeIfNeeded()
            let holder = try #require(one.pageHolder)
            let covered = holder.picture != nil
            if covered { #expect(holder.dockedRoom == .zero) }
            try await Task.sleep(for: .milliseconds(1200))
            return covered
        }
        let first = try await away(andBack: true), quick = try await away(andBack: false), again = try await away(andBack: true)
        #expect(first, "a finished picture stands in")
        #expect(!quick, "an older picture stood in before the new one was done")
        #expect(again, "a finished picture stands in again")
    }

    @Test func aPageWaitIsNamedFromTenMilliseconds() {
        let threshold = Duration.milliseconds(10)
        let below = Stalls.shared.debugMarks { BrowserWebView.markPageWait(threshold - .nanoseconds(1)) }
        #expect(below.isEmpty)
        let at = Stalls.shared.debugMarks { BrowserWebView.markPageWait(threshold) }
        #expect(at == ["waiting on page"])
    }

    /// Sound keeps the page uncovered. WebKit may have drawn it already, so check each switch against its own wait.
    @Test func aWaitForAPageToDrawIsNamed() async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let quick = Tab(url: address.appendingPathComponent("ffffff"), title: "Quick", spaceID: space)
        let busy = Tab(url: address.appendingPathComponent("d0e8ff/busy"), title: "Busy", spaceID: space)
        manager.adopt([quick, busy], in: space)
        manager.select(busy)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 700))
        defer { controller.window?.close() }
        controller.window?.orderBack(nil)
        try await waitUntilLoaded(busy)
        for _ in 0..<200 where !busy.pageShows { try await Task.sleep(for: .milliseconds(20)) }
        try #require(busy.pageShows)
        manager.select(quick)
        try await waitUntilLoaded(quick)
        let holder = try #require(busy.pageHolder)
        for _ in 0..<3 {
            try await Task.sleep(for: .milliseconds(400))
            busy.debugShowSound(playing: true, muted: false)
            BrowserWebView.debugLastMoveIn = .seconds(-1)
            let marks = Stalls.shared.debugMarks { manager.select(busy) }
            let elapsed = BrowserWebView.debugLastMoveIn
            try #require(elapsed >= .zero, "the page never moved into the window")
            #expect(busy.pageShows && holder.window === controller.window && holder.covering == nil)
            #expect(marks.contains("waiting on page") == (elapsed >= .milliseconds(10)), "move took \(elapsed), marks \(marks)")
            try await Task.sleep(for: .milliseconds(400))
            manager.select(quick)
        }
    }

    /// A window of pages from `address`, one per path, each shown once and left pictured; the last is showing.
    private func window(of paths: [String], from address: URL, width: CGFloat = 1200, isPrivate: Bool = false, dark: Bool? = nil) async throws
        -> (manager: TabManager, controller: BrowserWindowController, tabs: [Tab], close: () -> Void) {
        let before = Library.shared.snapshot
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space, isPrivate: isPrivate)
        let tabs = paths.map { manager.newTab(url: address.appendingPathComponent($0), select: false) }
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: width, height: 800))
        if let dark { controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua) }
        controller.window?.orderBack(nil)
        // AppKit can shrink the window to a small display when ordering it. Restore the requested
        // width before taking any snapshots, so wide-page tests actually cross the picture limit.
        if width > PageHolder.pictureWidth, let window = controller.window as? BrowserWindow, window.frame.width < width {
            var frame = window.frame
            frame.size.width = width
            let wasParked = window.isParked
            window.isParked = true
            window.setFrame(frame, display: true)
            window.isParked = wasParked
        }
        for tab in tabs + [tabs[0], tabs[tabs.count - 1]] {
            manager.select(tab)
            try await waitUntilLoaded(tab)
            try await Task.sleep(for: .milliseconds(400))
        }
        return (manager, controller, tabs, {
            controller.window?.close()
            manager.invalidate()
            Library.shared.restore(before)
        })
    }

    /// One switch to `tab`, its first frame drawn: the main thread's ms in all and in WebKit's move of the page into the window.
    private func timedSwitch(to tab: Tab, _ manager: TabManager, _ controller: BrowserWindowController, _ time: MainThreadTime) -> (all: Double, move: Double) {
        BrowserWebView.debugLastMoveIn = .seconds(1)
        PageHolder.debugLastDecline = nil
        let start = time.now
        manager.select(tab)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        controller.window?.displayIfNeeded()
        CATransaction.flush()
        let all = (time.now - start) * 1000
        let moved = BrowserWebView.debugLastMoveIn.components
        return (all, Double(moved.seconds) * 1000 + Double(moved.attoseconds) / 1e15)
    }

    /// Waits for the cover over `tab`'s page to go, and says it went within the limit.
    private func coverGoes(from tab: Tab, _ what: String) async throws {
        let holder = try #require(tab.pageHolder)
        let shown = Date()
        while holder.coverView != nil, Date().timeIntervalSince(shown) < 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(holder.coverView == nil, "the live page took over (\(what))")
        #expect(Date().timeIntervalSince(shown) < PageHolder.pictureLimit + 0.1, "the cover stayed past its limit (\(what))")
    }

    /// Most main-thread ms of Zigzag's own a switch may take beyond WebKit's move, the first frame drawn: a frame at 60 Hz.
    static let ownWorkBudget = 16.7

    /// Busy pages with no picture that fits (none yet, one still being taken, an older one, one of another address,
    /// size or appearance, one from before the page was last shown, a page never drawn): the page's own color stands
    /// in, the switch doesn't wait for the page, and the page takes over once drawn.
    @Test func aPageWithNoFittingPictureComesUnderItsColorWithoutAWait() async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let colors = ["d0e8ff", "ffe0c0", "e0ffd0"]
        let (manager, controller, tabs, close) = try await window(of: colors.map { "\($0)/busy" }, from: address)
        defer { close() }
        let window = try #require(controller.window)
        let time = MainThreadTime()
        defer { time.stop() }
        let frame = window.frame
        let counted = PageHolder.debugDeclines
        var own: [Double] = [], seen: [PageHolder.Decline] = []
        let reasons: [PageHolder.Decline] = [.noPicture, .pictureInFlight, .tooOld, .addressChanged, .otherSize, .otherAppearance, .shownSince, .neverDrawn]
        for (round, reason) in reasons.enumerated() {
            let index = round % 2, color = colors[index]
            var tab = tabs[index]
            let other = tabs[2]
            // On the page, then away with its picture taken, as any switch leaves it.
            manager.select(tab)
            try await Task.sleep(for: .milliseconds(1200))
            manager.select(other)
            if reason != .pictureInFlight {
                try await Task.sleep(for: .milliseconds(500))
                #expect(tab.readySnapshot != nil && tab.pictured != nil, "\(color) was pictured as it was left")
            }
            switch reason {
            case .noPicture: tab.debugUseSnapshot(nil)
            case .tooOld: tab.debugAgePicture(by: PageHolder.pictureAge + 1)
            case .addressChanged:
                _ = try? await tab.webView?.evaluateJavaScript("history.replaceState(null, '', location.pathname + '?later')")
                let asked = Date()
                while tab.webView?.url?.query == nil, Date().timeIntervalSince(asked) < 3 { try await Task.sleep(for: .milliseconds(20)) }
            case .otherSize: window.setFrame(NSRect(x: frame.minX, y: frame.minY, width: frame.width - 60, height: frame.height), display: true)
            case .otherAppearance:
                let page = try #require(tab.webView)
                page.appearance = NSAppearance(named: page.effectiveAppearance.isDark ? .aqua : .darkAqua)
            case .shownSince:
                let host = try #require(window.contentView)
                let letGo = try #require(tab.holdOutOfSight(in: host, size: NSSize(width: 600, height: 400)))
                try await Task.sleep(for: .milliseconds(300))
                letGo()
                try await Task.sleep(for: .milliseconds(300))
            case .neverDrawn:
                // Opened behind the others, as a ⌘-clicked link is, its site slow to answer.
                tab = manager.newTab(url: address.appendingPathComponent("f0d0ff/slow"), select: false)
                tab.ensureWebView()
                try await Task.sleep(for: .milliseconds(1000))
            default: break
            }
            let cost = timedSwitch(to: tab, manager, controller, time)
            own.append(cost.all - cost.move)
            let holder = try #require(tab.pageHolder), webView = try #require(tab.webView)
            #expect(controller.root.card.webView === webView)
            if reason == .neverDrawn {
                // Nothing of it here yet: nothing covers it, its card is in its place (#1029).
                #expect(holder.covering == .surface && holder.coverView == nil, "never drawn: covered as \(holder.covering.map { "\($0)" } ?? "nothing")")
                #expect(!tab.pageShows && webView.alphaValue == 0 && tab.showsSpaceSurface && PageSurfaceTests.isSolid(controller.root.card, for: tab))
                #expect(cost.move <= Self.pictureMoveBudget, "never drawn: WebKit held the page's move \(Int(cost.move)) ms")
                manager.select(other)
                manager.close(tab)
                // Opened and loaded behind the others: its color stands in.
                let loaded = manager.newTab(url: address.appendingPathComponent("f0d0ff/busy"), select: false)
                loaded.ensureWebView()
                try await waitUntilLoaded(loaded)
                try await Task.sleep(for: .milliseconds(300))
                let cost = timedSwitch(to: loaded, manager, controller, time)
                #expect(PageHolder.debugLastDecline == .noPicture)
                #expect(loaded.pageHolder?.covering == .plain)
                #expect(Self.hex(loaded.pageHolder?.debugCoverColor.flatMap { NSColor(cgColor: $0) }) == "f0d0ff")
                #expect(cost.move <= Self.pictureMoveBudget, "WebKit held a page loaded out of sight \(Int(cost.move)) ms")
                try await coverGoes(from: loaded, "loaded out of sight")
                manager.select(other)
                manager.close(loaded)
                try await Task.sleep(for: .milliseconds(300))
                continue
            }
            #expect(PageHolder.debugLastDecline == reason, "\(reason.rawValue): declined as \(PageHolder.debugLastDecline?.rawValue ?? "nothing")")
            if let declined = PageHolder.debugLastDecline { seen.append(declined) }
            #expect(cost.move <= Self.pictureMoveBudget, "\(reason.rawValue): WebKit held the page's move \(Int(cost.move)) ms")
            // No picture: the page's own color, exactly over the page, and a click there goes to the page.
            #expect(holder.picture == nil, "\(reason.rawValue): a picture that doesn't fit stood in")
            #expect(holder.covering == .plain, "\(reason.rawValue): nothing covered the page")
            #expect(holder.coverView?.frame == webView.frame)
            #expect(Self.hex(holder.debugCoverColor.flatMap { NSColor(cgColor: $0) }) == color, "\(reason.rawValue): the cover's color")
            let hit = holder.hitTest(NSPoint(x: holder.frame.midX, y: holder.frame.midY))
            #expect(hit === webView || hit?.isDescendant(of: webView) == true)
            try await coverGoes(from: tab, reason.rawValue)
            if reason == .otherSize { window.setFrame(frame, display: true) }
            if reason == .otherAppearance { webView.appearance = nil }
            try await Task.sleep(for: .milliseconds(300))
        }
        for reason in reasons where reason != .neverDrawn { #expect(PageHolder.debugDeclines[reason, default: 0] > counted[reason, default: 0], "\(reason.rawValue) was counted") }
        let median = PerformanceBudgetTests.median(own)
        print(String(format: "PERF BUDGET tab switch under the page's color: own work median %.1f ms; runs %@; reasons %@", median,
                     own.map { String(format: "%.0f", $0) }.joined(separator: " "), seen.map(\.rawValue).joined(separator: " ")))
        // Alone, about 12; beside other suites the quicker runs still fit a frame.
        let quick = own.sorted()[own.count / 4]
        #expect(quick <= Self.ownWorkBudget, "a switch under the page's color took \(Int(quick)) ms of Zigzag's own")
        #expect(median <= Self.pictureSwitchBudget, "a switch under the page's color took \(Int(median)) ms of Zigzag's own")
    }

    /// A page playing sound, in the mini player or under Settings comes as before: no cover, its picture left alone.
    @Test func pagesThatComeAsBeforeGetNoCover() async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let (manager, controller, tabs, close) = try await window(of: ["d0e8ff", "ffe0c0"], from: address)
        defer { close() }
        let tab = tabs[0], other = tabs[1]
        let holder = try #require(tab.pageHolder)
        func back(_ reason: PageHolder.Decline, _ set: () -> Void, _ unset: () -> Void) async throws {
            manager.select(tab)
            try await Task.sleep(for: .milliseconds(400))
            manager.select(other)
            try await Task.sleep(for: .milliseconds(500))
            #expect(tab.readySnapshot != nil && tab.pictured != nil)
            set()
            PageHolder.debugLastDecline = nil
            manager.select(tab)
            controller.window?.contentView?.layoutSubtreeIfNeeded()
            #expect(PageHolder.debugLastDecline == reason, "\(reason.rawValue): declined as \(PageHolder.debugLastDecline?.rawValue ?? "nothing")")
            #expect(reason.waits)
            #expect(holder.coverView == nil, "\(reason.rawValue): something covered the page")
            unset()
            try await Task.sleep(for: .milliseconds(300))
        }
        try await back(.sound) { tab.debugShowSound(playing: true, muted: false) } _: { tab.debugShowSound(playing: false, muted: false) }
        try await back(.miniPlayer) { tab.isInMiniPlayer = true } _: { tab.isInMiniPlayer = false }
        // Settings draws itself over its page.
        let settings = manager.newTab(url: SettingsPage.url(for: .general), select: true)
        try await Task.sleep(for: .milliseconds(800))
        manager.select(other)
        try await Task.sleep(for: .milliseconds(500))
        PageHolder.debugLastDecline = nil
        manager.select(settings)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        #expect(PageHolder.debugLastDecline?.waits == true, "Settings: declined as \(PageHolder.debugLastDecline?.rawValue ?? "nothing")")
        #expect(settings.pageHolder?.coverView == nil)
    }

    /// A page that arrived or finished loading out of sight isn't the one pictured as it was left: its picture never
    /// stands in, though the address is the same.
    @Test func aPictureFromBeforeANavigationNeverStandsIn() async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let (manager, controller, tabs, close) = try await window(of: ["d0e8ff/busy", "ffe0c0/busy"], from: address)
        defer { close() }
        let tab = tabs[0], other = tabs[1]
        let time = MainThreadTime()
        defer { time.stop() }
        manager.select(tab)
        try await Task.sleep(for: .milliseconds(500))
        manager.select(other)
        try await Task.sleep(for: .milliseconds(500))
        #expect(tab.pictured != nil)
        // The same address loads again behind the others.
        let shownAt = tab.webView?.url
        tab.webView?.reload()
        try await Task.sleep(for: .milliseconds(100))
        try await waitUntilLoaded(tab)
        #expect(tab.webView?.url == shownAt)
        #expect(tab.pictured == nil, "the picture of the page before still counts as this one's")
        let cost = timedSwitch(to: tab, manager, controller, time)
        let holder = try #require(tab.pageHolder)
        #expect(holder.picture == nil, "a picture from before the page loaded again stood in")
        #expect(holder.covering == .plain)
        #expect(cost.move <= Self.pictureMoveBudget, "WebKit held the page's move \(Int(cost.move)) ms")
        try await coverGoes(from: tab, "loaded again out of sight")
        // Left while a new address is on its way: the picture is of the page before, so it isn't this address's.
        manager.select(tab)
        try await Task.sleep(for: .milliseconds(500))
        tab.webView?.load(URLRequest(url: address.appendingPathComponent("e0ffd0/busy")))
        manager.select(other)
        try await Task.sleep(for: .milliseconds(100))
        try await waitUntilLoaded(tab)
        try await Task.sleep(for: .milliseconds(400))
        #expect(tab.pictured == nil, "the picture of the page left counts as the new page's")
        _ = timedSwitch(to: tab, manager, controller, time)
        #expect(holder.picture == nil, "the page before stood in for the new one")
        try await coverGoes(from: tab, "a new page arrived out of sight")
        // Darkened out of sight: the picture is of the page while it was light.
        try await Task.sleep(for: .milliseconds(500))
        manager.select(other)
        try await Task.sleep(for: .milliseconds(500))
        #expect(tab.pictured != nil)
        let dark = NSColor(srgbRed: 0.1, green: 0.1, blue: 0.12, alpha: 1)
        tab.darkPageChanged(DarkPages.State(darkened: true, native: false, color: dark, site: "127.0.0.1"))
        #expect(tab.pictured == nil, "the picture of the light page counts as the darkened page's")
        _ = timedSwitch(to: tab, manager, controller, time)
        #expect(holder.picture == nil, "the light page stood in for the darkened one")
        #expect(Self.hex(holder.debugCoverColor.flatMap { NSColor(cgColor: $0) }) == Self.hex(dark))
        try await coverGoes(from: tab, "darkened out of sight")
    }

    /// A page wider than a picture is taken: its picture stands in brought up to the page's size.
    @Test func aWidePagesPictureStandsInAtThePagesSize() async throws {
        let url = URL(string: "https://example.com/a")
        let wide = CGSize(width: 1600, height: 900)
        #expect(PageHolder.pictureFits(pixels: CGSize(width: 2560, height: 1440), scale: 2, page: wide, takenAt: url, shownAt: url, age: 5))
        #expect(!PageHolder.pictureFits(pixels: CGSize(width: 2560, height: 1500), scale: 2, page: wide, takenAt: url, shownAt: url, age: 5))
        #expect(!PageHolder.pictureFits(pixels: CGSize(width: 2400, height: 1350), scale: 2, page: wide, takenAt: url, shownAt: url, age: 5))
        #expect(!PageHolder.pictureFits(pixels: CGSize(width: 2560, height: 1440), scale: 2, page: CGSize(width: 1280, height: 720.5), takenAt: url, shownAt: url, age: 5))

        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let (manager, controller, tabs, close) = try await window(of: ["d0e8ff/busy", "ffe0c0/busy"], from: address, width: 1900)
        defer { close() }
        let time = MainThreadTime()
        defer { time.stop() }
        for round in 0..<4 {
            let tab = tabs[round % 2]
            let webView = try #require(tab.webView), holder = try #require(tab.pageHolder)
            #expect(webView.frame.width > PageHolder.pictureWidth)
            let cost = timedSwitch(to: tab, manager, controller, time)
            #expect(PageHolder.debugLastDecline == nil, "declined as \(PageHolder.debugLastDecline?.rawValue ?? "")")
            #expect(holder.picture?.frame == webView.frame)
            #expect(cost.move <= Self.pictureMoveBudget, "WebKit held the page's move \(Int(cost.move)) ms")
            try await coverGoes(from: tab, "a wide page")
            try await Task.sleep(for: .milliseconds(400))
        }
    }

    /// A private window's pages get their pictures in their own window, and none is kept on disk.
    @Test func aPrivatePagesPictureStandsInOnlyInItsWindow() async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let (manager, controller, tabs, close) = try await window(of: ["d0e8ff/busy", "ffe0c0/busy"], from: address, isPrivate: true)
        defer { close() }
        let time = MainThreadTime()
        defer { time.stop() }
        for round in 0..<4 {
            let tab = tabs[round % 2]
            #expect(tab.isPrivate)
            let cost = timedSwitch(to: tab, manager, controller, time)
            let holder = try #require(tab.pageHolder), webView = try #require(tab.webView)
            #expect(PageHolder.debugLastDecline == nil, "declined as \(PageHolder.debugLastDecline?.rawValue ?? "")")
            let picture = try #require(holder.picture)
            #expect(picture.window === controller.window && picture.superview === holder && picture.frame == webView.frame)
            #expect(cost.move <= Self.pictureMoveBudget, "WebKit held the page's move \(Int(cost.move)) ms")
            #expect(!FileManager.default.fileExists(atPath: SnapshotStore.file(tab.id).path))
            try await coverGoes(from: tab, "a private page")
            try await Task.sleep(for: .milliseconds(400))
        }
    }

    /// Memory short, or Zigzag long in the background: the pictures the store keeps go, each open tab keeps its own,
    /// and it still stands in.
    @Test func aTabsPictureStandsInAfterThePicturesInMemoryAreTrimmed() async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let (manager, controller, tabs, close) = try await window(of: ["d0e8ff/busy", "ffe0c0/busy"], from: address)
        defer { close() }
        let time = MainThreadTime()
        defer { time.stop() }
        MemoryPressure.trimPictures()
        #expect(SnapshotStore.debugMemoryCount == 0)
        let tab = tabs[0]
        #expect(tab.readySnapshot != nil && tab.pictured != nil)
        let cost = timedSwitch(to: tab, manager, controller, time)
        #expect(PageHolder.debugLastDecline == nil, "declined as \(PageHolder.debugLastDecline?.rawValue ?? "")")
        #expect(tab.pageHolder?.picture != nil)
        #expect(cost.move <= Self.pictureMoveBudget, "WebKit held the page's move \(Int(cost.move)) ms")
        try await coverGoes(from: tab, "after a trim")
    }

    /// Most main-thread ms any one step of a switch between open pages may take, of 35 tabs (the largest is about 3).
    static let stepBudget = 8.0

    /// 35 tabs, six of them open busy pages and the rest not loaded, in a window 1288 points wide with its sidebar:
    /// no one step of a switch between open pages takes `stepBudget`, and waking a tab or opening one is timed too.
    @Test func noStepOfASwitchAmongManyTabsIsSlow() async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let colors = ["d0e8ff", "ffe0c0", "e0ffd0", "f0d0ff", "fff0b0", "c0f0f0"]
        let (manager, controller, tabs, close) = try await window(of: colors.map { "\($0)/busy" }, from: address, width: 1288)
        defer { close() }
        let space = manager.currentSpaceID
        let asleep = (0..<29).map { Tab(url: address.appendingPathComponent(String(format: "%06x", 0xa0a0a0 + $0 * 0x020304)), title: "Asleep \($0)", spaceID: space) }
        manager.adopt(asleep, in: space)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(500))
        #expect(manager.currentTabs.count == 35)
        #expect(controller.root.chromeSidebarShown)

        let time = MainThreadTime()
        defer { time.stop() }
        /// One switch, its steps' main-thread CPU ms; "all" is the whole of it with any wait, "page into window" WebKit's move.
        func steps(_ go: () -> Void) -> [String: Double] {
            SwitchSteps.debugTimes = [:]
            let start = time.now
            go()
            let selected = time.now
            controller.window?.contentView?.layoutSubtreeIfNeeded()
            let laidOut = time.now
            controller.window?.displayIfNeeded()
            CATransaction.flush()
            let drawn = time.now
            var steps = SwitchSteps.debugTimes.mapValues(\.cpu)
            steps["layout"] = (laidOut - selected) * 1000
            steps["first frame"] = (drawn - laidOut) * 1000
            steps["all"] = (drawn - start) * 1000
            return steps
        }
        func report(_ name: String, _ runs: [[String: Double]]) -> [String: Double] {
            let names = Set(runs.flatMap(\.keys))
            let medians = Dictionary(uniqueKeysWithValues: names.map { step in (step, PerformanceBudgetTests.median(runs.map { $0[step] ?? 0 })) })
            let listed = medians.sorted { $0.value > $1.value }.map { String(format: "%@ %.1f", $0.key, $0.value) }.joined(separator: ", ")
            print("PERF BUDGET tab switch steps, \(name): \(listed)")
            return medians
        }
        var live: [[String: Double]] = []
        for round in 0..<18 {
            let tab = tabs[round % tabs.count]
            live.append(steps { manager.select(tab) })
            #expect(tab.pageHolder?.coverView != nil, "\(colors[round % tabs.count]) came covered")
            try await Task.sleep(for: .milliseconds(350))
        }
        let medians = report("between open pages", live)
        // "shown tab" holds the steps inside it; laying out and drawing the whole window get a frame each.
        for (step, ms) in medians where !["all", "shown tab"].contains(step) {
            let budget = ["layout", "first frame"].contains(step) ? Self.ownWorkBudget : Self.stepBudget
            #expect(ms < budget, "\(step) took \(String(format: "%.1f", ms)) ms of a switch")
        }
        var woken: [[String: Double]] = []
        for tab in asleep.prefix(5) {
            woken.append(steps { manager.select(tab) })
            try await waitUntilLoaded(tab)
            try await Task.sleep(for: .milliseconds(350))
        }
        _ = report("waking a tab", woken)
        var opened: [[String: Double]] = []
        for i in 0..<5 {
            var tab: Tab?
            opened.append(steps { tab = manager.newTab(url: address.appendingPathComponent(String(format: "%06x", 0x405060 + i)), select: true) })
            if let tab { try await waitUntilLoaded(tab) }
            try await Task.sleep(for: .milliseconds(350))
        }
        _ = report("a new tab", opened)
    }

    // MARK: A switch, frame by frame

    /// What is in the page's place on one screen frame after a switch.
    struct SwitchFrame {
        var ms: Double
        var cover: PageHolder.Cover?
        /// A plain cover's color, sRGB.
        var color: [CGFloat]?
        /// The cover lies exactly over the page.
        var fits: Bool
        /// The card holds the chosen tab's page, and no page left is still in the window.
        var showsChosen: Bool
        var drawn: Bool
    }

    final class FrameWatch: NSObject {
        var look: () -> Void = {}
        @objc func tick(_ link: CADisplayLink) { look() }
    }

    static func srgb(_ color: CGColor?) -> [CGFloat]? {
        guard let parts = color?.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)?.components, parts.count >= 3 else { return nil }
        return Array(parts.prefix(3))
    }

    /// The largest difference in any of red, green and blue, 0 to 1.
    static func apart(_ a: [CGFloat], _ b: [CGFloat]) -> CGFloat {
        a.count == 3 && b.count == 3 ? zip(a, b).map { abs($0 - $1) }.max() ?? 1 : 1
    }

    static func hexOf(_ parts: [CGFloat]?) -> String {
        parts.map { $0.map { String(format: "%02x", Int(($0 * 255).rounded())) }.joined() } ?? "none"
    }

    /// Every screen frame of the page's place from `go` (a switch to `tab`) for `seconds`; the first is the switch's own.
    private func frames(to tab: Tab, leaving left: [Tab], _ controller: BrowserWindowController, seconds: Double = 0.6, _ go: () -> Void,
                        watching: @escaping () -> Void = {}) async throws -> [SwitchFrame] {
        let window = try #require(controller.window), content = try #require(window.contentView)
        var frames: [SwitchFrame] = []
        var start: CFTimeInterval = 0
        func look() {
            guard start > 0, let holder = tab.pageHolder, let page = tab.webView else { return }
            let chosen = controller.root.card.webView === page && holder.window === window
                && !left.contains { $0 !== tab && $0.pageHolder?.window === window }
            let fits = holder.coverView.map { cover in
                cover.frame == page.frame && cover.superview === holder
                    && (holder.subviews.firstIndex(of: cover) ?? 0) > (holder.subviews.firstIndex(of: page) ?? .max)
            } ?? true
            frames.append(SwitchFrame(ms: (CACurrentMediaTime() - start) * 1000, cover: holder.covering, color: Self.srgb(holder.debugCoverColor),
                                      fits: fits, showsChosen: chosen, drawn: tab.hasDrawnPage))
            watching()
        }
        let watch = FrameWatch()
        watch.look = look
        let link = content.displayLink(target: watch, selector: #selector(FrameWatch.tick(_:)))
        link.add(to: .main, forMode: .common)
        defer { link.invalidate() }
        try await Task.sleep(for: .milliseconds(60))
        start = CACurrentMediaTime()
        go()
        content.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        CATransaction.flush()
        look()
        try await Task.sleep(for: .seconds(seconds))
        return frames
    }

    /// The page as WebKit draws it now: its color at its top left and at its middle, sRGB.
    private func drawnColors(of tab: Tab) async throws -> (corner: [CGFloat], middle: [CGFloat]) {
        let page = try #require(tab.webView)
        let picture = try await page.takeSnapshot(configuration: WKSnapshotConfiguration())
        let image = try #require(picture.cgImage(forProposedRect: nil, context: nil, hints: nil))
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        func at(_ x: Int, _ y: Int) -> [CGFloat] { (0..<3).map { CGFloat(bytes[(y * image.width + x) * 4 + $0]) / 255 } }
        return (at(4, 4), at(image.width / 2, image.height / 2))
    }

    /// Most a plain cover's color may differ from the page's own drawn ground, in any of red, green and blue (measured 0).
    static let coverColorSlack: CGFloat = 0.02
    /// Longest, in ms, a plain cover may stay over a page that has loaded (measured 12 to 106 at 120 frames a second).
    static let plainCoverBudget = 400.0
    /// The lightest any of red, green and blue may be in a cover over a page in a dark window whose color isn't known.
    static let darkCoverLimit: CGFloat = 0.25

    /// One switch's frames, read: "a: 43 frames, picture 3 (25 ms), plain 0, ...".
    private func read(_ frames: [SwitchFrame], page: (corner: [CGFloat], middle: [CGFloat]), _ label: String) -> (picture: Int, plain: Int, apart: CGFloat, line: String) {
        let picture = frames.filter { $0.cover == .picture }, plain = frames.filter { $0.cover == .plain }
        let colors = plain.compactMap(\.color)
        let apart = colors.map { Self.apart($0, page.corner) }.max() ?? 0
        let gone = frames.first { $0.cover == nil }?.ms
        let line = String(format: "SWITCH FRAMES %@: %d frames at %.1f ms; picture %d, plain %d, cover gone at %@ ms; cover %@, page corner %@ middle %@, apart %.3f; first frame %@; drawn when it went %@",
                          label, frames.count, frames.count > 1 ? (frames.last!.ms - frames[0].ms) / Double(frames.count - 1) : 0, picture.count, plain.count,
                          gone.map { String(format: "%.0f", $0) } ?? "never", Self.hexOf(colors.first), Self.hexOf(page.corner), Self.hexOf(page.middle), apart,
                          frames.first?.cover.map { "\($0)" } ?? "the page", frames.first { $0.cover == nil }.map { "\($0.drawn)" } ?? "-")
        return (picture.count, plain.count, apart, line)
    }

    /// Light and dark pages, busy and plain, in a light and a dark window: on every screen frame after a switch the
    /// page's place holds the chosen tab's page under its picture or its own color, never another page or color.
    @Test(arguments: [false, true], [false, true])
    func noFrameOfASwitchShowsAnotherColor(darkWindow: Bool, darkPages: Bool) async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        // Busy pages where the window and its pages match, plain ones where they don't.
        let kind = darkWindow == darkPages ? "/busy" : ""
        let colors = darkPages ? ["16181d", "0d1117", "1b1f27", "22180f"] : ["f4f1ea", "e8eef7", "fdf6e3", "eaf4ea"]
        let label = "\(darkWindow ? "dark" : "light") window, \(darkPages ? "dark" : "light") \(kind.isEmpty ? "plain" : "busy") pages"
        let (manager, controller, tabs, close) = try await window(of: [colors[0] + kind, colors[1] + kind], from: address, dark: darkWindow)
        defer { close() }
        let a = tabs[0], b = tabs[1]
        let root = controller.root
        var lines: [String] = []
        func check(_ frames: [SwitchFrame], _ what: String) {
            #expect(frames.count > 10, "\(label), \(what): only \(frames.count) frames")
            #expect(frames.allSatisfy { $0.showsChosen }, "\(label), \(what): another tab's page was in the window after the switch")
            #expect(frames.allSatisfy { $0.fits }, "\(label), \(what): a cover lay off its page")
            #expect(frames.last?.cover == nil, "\(label), \(what): the cover stayed")
            #expect((frames.first { $0.cover == nil }?.ms ?? .infinity) < PageHolder.pictureLimit * 1000, "\(label), \(what): the cover stayed past its limit")
        }
        /// A switch whose page comes under its own color: every frame of it is that color, then the page.
        func plain(_ frames: [SwitchFrame], _ tab: Tab, _ what: String, reason: PageHolder.Decline) async throws {
            #expect(PageHolder.debugLastDecline == reason, "\(label), \(what): declined as \(PageHolder.debugLastDecline?.rawValue ?? "nothing")")
            let page = try await drawnColors(of: tab)
            let seen = read(frames, page: page, "\(label), \(what)")
            lines.append(seen.line)
            check(frames, what)
            #expect(frames.first?.cover == .plain, "\(label), \(what): the first frame had no cover")
            #expect(seen.picture == 0)
            #expect(seen.apart <= Self.coverColorSlack, "\(label), \(what): the cover was \(seen.apart) from the page's own color")
            #expect(Self.apart(page.corner, page.middle) < 0.08)
            let gone = frames.first { $0.cover == nil }?.ms ?? .infinity
            #expect(gone <= Self.plainCoverBudget, "\(label), \(what): the plain color stayed \(Int(gone)) ms")
        }
        /// A switch whose page comes under its picture: no frame of plain color.
        func pictured(_ frames: [SwitchFrame], _ tab: Tab, _ what: String) async throws {
            #expect(PageHolder.debugLastDecline == nil, "\(label), \(what): declined as \(PageHolder.debugLastDecline?.rawValue ?? "")")
            let seen = read(frames, page: try await drawnColors(of: tab), "\(label), \(what)")
            lines.append(seen.line)
            check(frames, what)
            #expect(frames.first?.cover == .picture, "\(label), \(what): the first frame had no picture")
            #expect(seen.plain == 0, "\(label), \(what): \(seen.plain) frames of plain color")
        }

        // (a) The common case: back to a page pictured as it was left.
        try await Task.sleep(for: .milliseconds(500))
        try await pictured(try await frames(to: a, leaving: [b], controller) { manager.select(a) }, a, "a picture fits")

        // (b) A tab opened and loaded behind the others.
        let behind = manager.newTab(url: address.appendingPathComponent(colors[2] + kind), select: false)
        behind.ensureWebView()
        try await waitUntilLoaded(behind)
        try await Task.sleep(for: .milliseconds(400))
        try await plain(try await frames(to: behind, leaving: [a, b], controller) { manager.select(behind) }, behind, "b opened behind", reason: .noPicture)
        manager.select(b)
        manager.close(behind)
        try await Task.sleep(for: .milliseconds(500))

        // (c) The sidebar hidden since the page was left: its picture is of another size.
        root.setSidebarVisible(false, animated: false)
        root.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        try await plain(try await frames(to: a, leaving: [b], controller) { manager.select(a) }, a, "c sidebar toggled", reason: .otherSize)
        manager.select(b)
        try await Task.sleep(for: .milliseconds(300))
        root.setSidebarVisible(true, animated: false)
        root.layoutSubtreeIfNeeded()
        manager.select(a)
        try await Task.sleep(for: .milliseconds(600))

        // (d) Away and straight back, before the picture taken on leaving is done.
        let quick = try await frames(to: a, leaving: [b], controller) {
            manager.select(b)
            controller.window?.contentView?.layoutSubtreeIfNeeded()
            manager.select(a)
        }
        try await plain(quick, a, "d away and straight back", reason: .pictureInFlight)
        try await Task.sleep(for: .milliseconds(500))
        manager.select(b)
        try await Task.sleep(for: .milliseconds(500))

        // (e) Opened behind the others and gone to before anything of it has arrived: nothing covers it, the page is
        // unseen and its card is in its place until it has drawn (#1029).
        let fresh = try #require(URL(string: "http://localhost:\(address.port ?? 0)/"))
        for (site, what) in [(address, "e nothing arrived, site seen"), (fresh, "e nothing arrived, site never seen")] {
            let late = manager.newTab(url: site.appendingPathComponent(colors[3] + "/late"), select: false)
            late.ensureWebView()
            try await Task.sleep(for: .milliseconds(100))
            var hidden = 0, onCard = 0
            let frames = try await frames(to: late, leaving: [a, b], controller, seconds: 1.6) {
                manager.select(late)
            } watching: {
                guard !late.pageShows else { return }
                if late.webView?.alphaValue == 0 { hidden += 1 }
                if PageSurfaceTests.isSolid(root.card, for: late) { onCard += 1 }
            }
            #expect(frames.first?.cover == .surface, "\(label), \(what): the first frame was \(frames.first?.cover.map { "\($0)" } ?? "the page")")
            #expect(frames.allSatisfy { $0.cover != .plain && $0.cover != .picture }, "\(label), \(what): something covered a page not shown yet")
            let unshown = frames.filter { !$0.drawn }.count
            #expect(unshown > 0 && hidden >= unshown && onCard >= unshown, "\(label), \(what): \(unshown) frames before it drew, \(hidden) unseen, \(onCard) on its card")
            try await waitUntilLoaded(late)
            try await Task.sleep(for: .milliseconds(300))
            #expect(late.pageShows && late.webView?.alphaValue == 1 && !root.card.showsSurface, "\(label), \(what): the page didn't take over")
            manager.select(b)
            manager.close(late)
            try await Task.sleep(for: .milliseconds(400))
        }
        for line in lines { print(line) }
    }

    /// A window wider than a picture is taken: the picture stands in at the page's size on every frame, with no plain color.
    @Test(arguments: [false, true])
    func noFrameOfASwitchInAWideWindowShowsAPlainColor(dark: Bool) async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let colors = dark ? ["16181d", "0d1117"] : ["f4f1ea", "e8eef7"]
        let (manager, controller, tabs, close) = try await window(of: colors.map { $0 + "/busy" }, from: address, width: 1900, dark: dark)
        defer { close() }
        try await Task.sleep(for: .milliseconds(500))
        let seen = try await frames(to: tabs[0], leaving: [tabs[1]], controller) { manager.select(tabs[0]) }
        #expect(PageHolder.debugLastDecline == nil, "declined as \(PageHolder.debugLastDecline?.rawValue ?? "")")
        #expect((tabs[0].webView?.frame.width ?? 0) > PageHolder.pictureWidth)
        let line = read(seen, page: try await drawnColors(of: tabs[0]), "\(dark ? "dark" : "light") wide window, f a picture fits")
        print(line.line)
        #expect(seen.first?.cover == .picture && line.plain == 0)
        #expect(seen.allSatisfy { $0.showsChosen && $0.fits })
        #expect(seen.last?.cover == nil)
    }

    private func waitUntilLoaded(_ tab: Tab, seconds: Double = 15) async throws {
        let start = Date()
        try await Task.sleep(for: .milliseconds(50))
        while tab.webView == nil || tab.webView?.isLoading == true || tab.webView?.url == nil {
            if Date().timeIntervalSince(start) > seconds { Issue.record("page didn't load"); return }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// "d0e8ff" for a color, nil for none.
    static func hex(_ color: NSColor?) -> String? {
        guard let color = color?.usingColorSpace(.sRGB) else { return nil }
        let parts = [color.redComponent, color.greenComponent, color.blueComponent].map { Int(($0 * 255).rounded()) }
        return parts.map { String(format: "%02x", $0) }.joined()
    }
}

/// "/d0e8ff": a long page in that color. "/d0e8ff/busy": the same, busy for a moment whenever it's shown.
/// "/d0e8ff/slow": the same, answered 3 seconds late; "/d0e8ff/late": 0.3 seconds late.
nonisolated final class ColorPageServer: @unchecked Sendable {
    let listener: NWListener
    private let queue = DispatchQueue(label: "zigzag.tests.color-page-server")

    static func html(color: String, busy: Bool) -> String {
        let onShow = busy ? """
        document.addEventListener('visibilitychange', () => {
          if (document.visibilityState !== 'visible') return;
          const end = performance.now() + 60; let n = 0; while (performance.now() < end) n++;
          doc.firstChild.textContent = 'Shown ' + n;
        });
        """ : ""
        return """
        <!doctype html><html><head><title>Page \(color)</title>
        <style>body{margin:0;background:#\(color);font:14px system-ui} .r{padding:4px 12px;border-bottom:1px solid #0001}</style></head>
        <body><div id="doc"></div><script>
        const doc = document.getElementById('doc');
        for (let i = 0; i < 2000; i++) { const d = document.createElement('div'); d.className = 'r';
          d.textContent = 'Line ' + i + ' of a long document.'; doc.appendChild(d); }
        \(onShow)
        </script></body></html>
        """
    }

    init() throws {
        listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { [queue] connection in
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
                let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                let path = request.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
                let color = String(path.dropFirst().prefix(6))
                let html = Self.html(color: color.count == 6 ? color : "ffffff", busy: path.hasSuffix("/busy"))
                // A page that says a few words and never ends.
                if path.hasSuffix("/open") {
                    let words = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\n\r\n<!doctype html><title>Open</title><body style='background:#\(color)'><p>Working, please wait</p>"
                    connection.send(content: Data(words.utf8), completion: .contentProcessed { _ in })
                    return
                }
                // `/held` is slow each time: never kept in the cache.
                let kept = path.hasSuffix("/held") ? "Cache-Control: no-store\r\n" : ""
                let reply = "HTTP/1.1 200 OK\r\n\(kept)Content-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n\(html)"
                queue.asyncAfter(deadline: .now() + (path.hasSuffix("/slow") || path.hasSuffix("/held") ? 3 : path.hasSuffix("/late") ? 0.3 : path.hasSuffix("/never") ? 600 : 0)) {
                    connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in connection.cancel() })
                }
            }
        }
    }

    func start() async throws -> URL {
        try await withCheckedThrowingContinuation { done in
            listener.stateUpdateHandler = { [listener] state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    done.resume(returning: URL(string: "http://127.0.0.1:\(listener.port!.rawValue)/")!)
                case .failed(let error):
                    listener.stateUpdateHandler = nil
                    done.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }
}

/// A long forum topic, read by scrolling, as on a Discourse forum (#716): posts come twenty at a time as you near the
/// bottom, each with pictures and code, the header follows the post you're on, the address changes with it
/// (`history.replaceState`) and the title counts new posts. Zigzag's share of the main thread stays small however
/// long the page grows, with and without an extension that listens to every tab change and watches the page.
@MainActor
@Suite(.serialized)
struct ForumScrollTests {
    static var seconds: Double { Double(ProcessInfo.processInfo.environment["ZIGZAG_FORUM_SECONDS"] ?? "") ?? 20 }

    @Test func scrollingALongForumTopicNeverStalls() async throws {
        try await scroll(extensions: 0)
    }

    @Test func scrollingALongForumTopicWithAnExtensionNeverStalls() async throws {
        guard #available(macOS 15.4, *) else { return }
        try await scroll(extensions: 2)
    }

    private func scroll(extensions: Int) async throws {
        let server = try ForumPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-forum-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var loaded: [String] = []
        let before = Library.shared.snapshot
        let info = Library.shared.addProfile(name: "Forum scroll")
        let profile = Profiles.shared.profile(info.id)
        defer {
            for id in profile.installs.installedIDs { profile.extensions.unload(id) }
            for id in loaded { try? FileManager.default.removeItem(at: ExtensionStore.folder(for: id)) }
            ExtensionStore.forgetWhatWasRead()
            Library.shared.removeProfile(info.id)
            Library.shared.finishedRemovingProfile(info.id)
            Library.shared.restore(before)
            try? FileManager.default.removeItem(at: folder)
        }
        if extensions > 0 {
            while !profile.extensions.finishedLoading { await Task.yield() }
            for index in 0..<extensions {
                let package = folder.appendingPathComponent("Forum \(index)", isDirectory: true)
                try Self.writeExtension(index, to: package)
                #expect(await ExtensionStore.loadUnpacked(package, in: profile) != nil)
                loaded.append(ExtensionStore.unpackedID(for: package))
            }
        }
        let space = Library.shared.addSpace(name: "Forum scroll", profile: info.id).id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = manager.newTab(url: address.appendingPathComponent("t/long-topic/716"), spaceID: space, select: true)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 760))
        defer { controller.window?.close() }
        controller.window?.orderBack(nil)
        let start = Date()
        while tab.webView == nil || tab.webView?.isLoading == true || tab.webView?.url == nil {
            if Date().timeIntervalSince(start) > 15 { Issue.record("page didn't load"); return }
            try await Task.sleep(for: .milliseconds(20))
        }
        let webView = try #require(tab.webView)
        Self.runTimersAsSeen(webView, true)
        defer { Self.runTimersAsSeen(webView, false) }
        try await Task.sleep(for: .milliseconds(500))

        var addresses = 0, titles = 0
        let token = tab.changed.observe { change in
            if change == .url { addresses += 1 }
            if change == .title { titles += 1 }
        }
        MainThreadStack.prepare()
        let holds = HoldWatch()
        holds.start()
        // The page scrolls itself, as a wheel's steady turning would, and loads more posts near the bottom.
        _ = try? await webView.evaluateJavaScript("startScrolling()")
        let began = Date()
        // A wheel's turns too, through Zigzag's own handling of them (the page's picture after a scroll).
        let center = webView.window!.convertPoint(toScreen: webView.convert(NSPoint(x: webView.bounds.midX, y: webView.bounds.midY), to: nil))
        let screenHeight = NSScreen.screens.first?.frame.height ?? 0
        while Date().timeIntervalSince(began) < Self.seconds {
            if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -20, wheel2: 0, wheel3: 0) {
                cg.location = CGPoint(x: center.x, y: screenHeight - center.y)
                if let event = NSEvent(cgEvent: cg) { webView.scrollWheel(with: event) }
            }
            try await Task.sleep(for: .milliseconds(33))
        }
        _ = try? await webView.evaluateJavaScript("stopScrolling()")
        let found = await holds.stop()
        withExtendedLifetime(token) {}
        let posts = (try? await webView.evaluateJavaScript("document.querySelectorAll('.post').length")) as? Int ?? 0
        let y = (try? await webView.evaluateJavaScript("scrollY")) as? Double ?? 0
        print("forum (\(extensions) extensions): \(posts) posts, scrolled \(Int(y)) pt, \(addresses) address changes, \(titles) titles, "
              + "\(Int(Self.seconds)) s, longest hold \(Int(found.longest * 1000)) ms, "
              + "\(found.holds.count) holds over 30 ms")
        print(found.summary)
        #expect(posts > 20, "the page didn't load more posts")
        #expect(found.longest < MainThreadResponsivenessTests.longestStall, "the main thread was held \(Int(found.longest * 1000)) ms")
    }

    /// The test host's windows are clear and off screen, so a minute into a run WebKit slows every page's timers to
    /// about once a second; a page being scrolled is seen, so its timers run. Undone after: other pages may share them.
    private static func runTimersAsSeen(_ webView: WKWebView, _ on: Bool) {
        let throttles = NSSelectorFromString("_setHiddenPageDOMTimerThrottlingEnabled:")
        let preferences = webView.configuration.preferences
        guard preferences.responds(to: throttles) else { return }
        typealias SetBool = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(preferences.method(for: throttles), to: SetBool.self)(preferences, throttles, !on)
    }

    /// Listens to every tab change and asks about the tabs, as password managers and bookmarking extensions do; its
    /// content script watches the page for changes and tells the background of each.
    private static func writeExtension(_ index: Int, to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let manifest: [String: Any] = [
            "manifest_version": 3, "name": "Forum \(index)", "version": "1.0",
            "permissions": ["tabs", "storage"], "host_permissions": ["<all_urls>"],
            "background": ["service_worker": "background.js"],
            "content_scripts": [["matches": ["<all_urls>"], "js": ["content.js"], "all_frames": true, "run_at": "document_idle"]],
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"))
        let background = """
        chrome.tabs.onUpdated.addListener(async (id, change, tab) => { const tabs = await chrome.tabs.query({}); await chrome.storage.local.set({ seen: tabs.map(t => t.url + t.title) }); });
        chrome.runtime.onMessage.addListener((message, sender, reply) => { reply({ seen: message.count }); });
        """
        try Data(background.utf8).write(to: folder.appendingPathComponent("background.js"))
        let content = """
        let count = 0;
        new MutationObserver((records) => { count += records.length; chrome.runtime.sendMessage({ count, forms: document.forms.length }).catch(() => {}); })
          .observe(document.documentElement, { childList: true, subtree: true, characterData: true, attributes: true });
        """
        try Data(content.utf8).write(to: folder.appendingPathComponent("content.js"))
    }
}

/// Each hold of the main thread over 30 ms, with what the main thread's stack showed meanwhile.
nonisolated final class HoldWatch: @unchecked Sendable {
    private let state = OSAllocatedUnfairLock(initialState: (running: false, longest: 0.0, holds: [(Double, Double, Double)](), stacks: [(Double, [UInt])]()))

    func start() {
        dispatchPrecondition(condition: .onQueue(.main))
        state.withLock { $0.running = true }
        let main = pthread_mach_thread_np(pthread_self())
        func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }
        let watch = Thread { [self] in
            while state.withLock({ $0.running }) {
                let asked = now()
                let cpuBefore = MainThreadWatch.sample(main).cpu
                let ran = DispatchSemaphore(value: 0)
                DispatchQueue.main.async { ran.signal() }
                // Blocked at both ends of a gap, as `MainThreadWatch` counts it.
                var blocked = 0.0, last = asked, wasBlocked = MainThreadWatch.sample(main).blocked
                while ran.wait(timeout: .now() + .milliseconds(1)) == .timedOut {
                    let at = now(), isBlocked = MainThreadWatch.sample(main).blocked
                    if isBlocked, wasBlocked { blocked += at - last }
                    last = at
                    wasBlocked = isBlocked
                }
                let ended = now()
                let held = min(ended - asked, MainThreadWatch.sample(main).cpu - cpuBefore + blocked)
                state.withLock {
                    $0.longest = max($0.longest, held)
                    if held > 0.03 { $0.holds.append((asked, ended, held)) }
                }
                Thread.sleep(forTimeInterval: 0.005)
            }
        }
        watch.qualityOfService = .userInteractive
        watch.start()
        let looks = Thread { [self] in
            while state.withLock({ $0.running }) {
                let stack = MainThreadStack.capture()
                let at = now()
                state.withLock { $0.stacks.append((at, stack)) }
                Thread.sleep(forTimeInterval: 0.003)
            }
        }
        looks.start()
    }

    /// The longest hold, every hold, and where the main thread was: overall and during holds, by Zigzag function.
    @MainActor func stop() async -> (longest: Double, holds: [(Double, Double, Double)], summary: String) {
        state.withLock { $0.running = false }
        try? await Task.sleep(for: .milliseconds(50))
        let (longest, holds, stacks) = state.withLock { ($0.longest, $0.holds, $0.stacks) }
        var names: [UInt: MainThreadStack.Frame] = [:]
        func frames(_ stack: [UInt]) -> [MainThreadStack.Frame] {
            stack.map { address in
                if let known = names[address] { return known }
                let frame = MainThreadStack.frames([address])[0]
                names[address] = frame
                return frame
            }
        }
        var all: [String: Int] = [:], inHolds: [String: Int] = [:], top: [String: Int] = [:]
        var idle = 0, shown: [String] = []
        for (at, stack) in stacks {
            let named = frames(stack)
            let inside = holds.contains { at >= $0.0 && at <= $0.1 }
            if named.first?.symbol?.contains("mach_msg") == true, !inside { idle += 1; continue }
            // Every Zigzag function on the stack, once each.
            for name in Set(named.filter(\.isApp).compactMap(\.symbol)) {
                all[name, default: 0] += 1
                if inside { inHolds[name, default: 0] += 1 }
            }
            if inside, let first = named.first { top[first.text, default: 0] += 1 }
            // A few whole stacks from inside holds, each different.
            let text = named.prefix(40).map { "    \($0.text)" }.joined(separator: "\n")
            if inside, shown.count < 3, !shown.contains(text) { shown.append(text) }
        }
        func list(_ counts: [String: Int]) -> String {
            counts.sorted { $0.value > $1.value }.prefix(25).map { "  \($0.value) \($0.key)" }.joined(separator: "\n")
        }
        let holdList = holds.prefix(40).map { "\(Int($0.2 * 1000))" }.joined(separator: " ")
        return (longest, holds, "\(stacks.count) looks, \(idle) idle\nholds ms: \(holdList)\nZigzag functions, all looks:\n\(list(all))\n"
                + "Zigzag functions, during holds:\n\(list(inHolds))\ninnermost frames during holds:\n\(list(top))\nstacks in holds:\n"
                + shown.joined(separator: "\n  --\n"))
    }
}

/// A Discourse-like topic at every path: posts twenty at a time, pictures and code in each, a sticky header, the
/// address following the post you're on and a title counting new posts.
nonisolated final class ForumPageServer: @unchecked Sendable {
    let listener: NWListener
    private let queue = DispatchQueue(label: "zigzag.tests.forum-server")
    static let html = """
    <!doctype html><html><head><meta charset=utf-8><title>Long topic - Forum</title>
    <style>
    body { margin: 0; font: 15px -apple-system, sans-serif; }
    header { position: sticky; top: 0; height: 56px; background: #fff; border-bottom: 1px solid #ddd; z-index: 2; display: flex; align-items: center; padding: 0 16px; }
    .post { display: grid; grid-template-columns: 60px 1fr; gap: 12px; padding: 16px; border-bottom: 1px solid #eee; max-width: 760px; margin: 0 auto; }
    .avatar { width: 48px; height: 48px; border-radius: 24px; }
    pre { background: #f6f6f6; padding: 8px; overflow: auto; }
    .shot { width: 100%; max-width: 600px; height: auto; display: block; }
    .timeline { position: fixed; right: 20px; top: 120px; width: 120px; }
    </style></head>
    <body><header><b>Forum</b>&nbsp;<span id=topic>Long topic</span>&nbsp;<span id=at></span></header>
    <div class=timeline><div id=progress></div><div id=ago></div></div>
    <main id=posts></main>
    <script>
    history.scrollRestoration = 'manual';
    const canvas = document.createElement('canvas');
    function picture(n, w, h) {
      canvas.width = w; canvas.height = h;
      const g = canvas.getContext('2d');
      for (let i = 0; i < 12; i++) { g.fillStyle = `hsl(${(n * 37 + i * 29) % 360} 60% 60%)`; g.fillRect((i * 53 + n * 7) % w, (i * 31 + n) % h, w / 3, h / 4); }
      g.fillStyle = '#222'; g.fillText('post ' + n, 10, 20);
      return canvas.toDataURL('image/png');
    }
    const words = 'the borrow checker rejects this because the lifetime of the reference outlives the value it points to and so you need to clone or restructure'.split(' ');
    let made = 0, unread = 0, loading = false;
    function post(n) {
      const div = document.createElement('article');
      div.className = 'post'; div.id = 'post_' + n; div.dataset.n = n;
      let text = '';
      for (let p = 0; p < 4; p++) { text += '<p>' + Array.from({ length: 60 }, (_, i) => words[(i * 7 + n + p) % words.length]).join(' ') + '</p>'; }
      let code = '';
      for (let l = 0; l < 24; l++) code += `fn step_${n}_${l}(x: &mut Vec<u8>) -> Result<(), Error> { x.push(${l}); Ok(()) }\\n`;
      div.innerHTML = `<img class=avatar src="${picture(n, 48, 48)}"><div><div><b>user${n % 97}</b> <span class=age data-t="${Date.now()}">now</span></div>${text}<pre><code>${code.replace(/</g, '&lt;')}</code></pre><img class=shot src="${picture(n + 1000, 600, 300)}"><div class=likes>${n % 13} likes</div></div>`;
      return div;
    }
    function more() {
      if (loading) return;
      loading = true;
      // As a forum's next page arrives from its server.
      setTimeout(() => {
        const list = document.getElementById('posts');
        for (let i = 0; i < 20; i++) list.appendChild(post(++made));
        unread += 3;
        document.title = `(${unread}) Long topic - Forum`;
        loading = false;
      }, 30);
    }
    for (let i = 0; i < 20; i++) document.getElementById('posts').appendChild(post(++made));
    let current = 0;
    addEventListener('scroll', () => {
      if (innerHeight + scrollY > document.body.scrollHeight - 3000) more();
      // The post at the top of the window: the header and the address follow it.
      const at = document.elementFromPoint(innerWidth / 2, 80)?.closest('.post');
      const n = at ? Number(at.dataset.n) : current;
      document.getElementById('progress').textContent = n + ' / ' + made;
      if (n !== current) {
        current = n;
        document.getElementById('at').textContent = '#' + n;
        history.replaceState({ post: n }, '', '/t/long-topic/716/' + n);
      }
    }, { passive: true });
    // Relative times tick, as on a forum.
    setInterval(() => {
      for (const age of document.querySelectorAll('.age')) age.textContent = Math.round((Date.now() - age.dataset.t) / 1000) + 's';
      document.getElementById('ago').textContent = new Date().toLocaleTimeString();
    }, 500);
    let timer = null;
    function startScrolling() { timer = setInterval(() => scrollBy(0, 150), 16); }
    function stopScrolling() { clearInterval(timer); }
    </script></body></html>
    """

    init() throws {
        listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { [queue] connection in
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { _, _, _, _ in
                let body = Data(Self.html.utf8)
                let head = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
            }
        }
    }

    func start() async throws -> URL {
        try await withCheckedThrowingContinuation { done in
            listener.stateUpdateHandler = { [listener] state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    done.resume(returning: URL(string: "http://127.0.0.1:\(listener.port!.rawValue)/")!)
                case .failed(let error):
                    listener.stateUpdateHandler = nil
                    done.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }
}
