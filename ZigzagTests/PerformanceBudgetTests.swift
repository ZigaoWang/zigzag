import AppKit
import Darwin
import Testing
import WebKit
@testable import Zigzag

/// The everyday interactions that make Zigzag feel fast, each held to a budget of main-thread time (#651). A cost is
/// the main thread's own time (its CPU and the time it was blocked) for the action, its layout and first frame, plus
/// its CPU in the moment after, where deferred work lands; time it waited for a CPU other test processes had isn't
/// in it. Each budget is about twice today's median of several runs, so a real regression fails and load doesn't.
/// Raising one is a decision noted in its commit (docs/performance.md). The swipe's per-move budget is in
/// `SpaceSwipeShots.aSwipeKeepsUpWithTheFingers`.
@MainActor
@Suite(.serialized)
struct PerformanceBudgetTests {
    /// Budgets in milliseconds of main-thread time. Beside each, today's median in the full suite (`scripts/test.sh`,
    /// eight test processes at once) and alone (`--only`); the budget is about twice the full suite's.
    enum Budget {
        /// ⌘T, an address typed, Return, and the new tab shown, with its page's first moments after (today 80 ms, alone 53).
        static let newTab = 160.0
        /// The same until the new tab's first frame is drawn (today 33 ms, alone 24).
        static let newTabFrame = 75.0
        /// Ten tab switches between pages already made (today 84 ms, alone 59).
        static let tenSwitches = 200.0
        /// Thirty letters typed in the command bar, results for each (today 175 ms, alone 88).
        static let thirtyLetters = 450.0
        /// A space switch from the sidebar or a shortcut, landing included (today 40 ms, alone 26).
        static let spaceSwitch = 80.0
        /// The downloads panel opened and closed (today 22 ms, alone 20).
        static let downloadsPanel = 45.0
        /// ⌘, until Settings is drawn, and what it reads after (today 126 ms, alone 82).
        static let settings = 250.0
        /// The same until its first frame is drawn (today 88 ms, alone 59).
        static let settingsFrame = 180.0
        /// A sidebar of 300 tabs reloaded (today 10 ms, alone 7).
        static let reload300 = 20.0
        /// One step of scrolling through that sidebar, its frame drawn (today 12 ms, alone 3).
        static let scrollStep = 24.0
        /// A window of 50 restored tabs made, shown and drawn, until its main queue is idle (today 229 ms, alone 193).
        static let launch50 = 480.0
        /// How much the app's own memory (MB) may grow over 50 tabs opened and closed once it's warm. Flat today:
        /// 0 to +4 MB, alone or under load, once closed pages are freed; it was 60 to 85 MB before closed pages' scripts
        /// were let go (#651).
        static let memoryGrowth = 25.0
        /// The longest single hold of the main thread while a core animation runs: half a 60 Hz frame.
        static let frame = 8.0
    }

    // MARK: Measuring

    /// The main thread's own time for a body and its first frame, then its CPU over `settle` seconds after.
    final class Meter {
        private let clock = MainThreadTime()
        private let main = pthread_mach_thread_np(pthread_self())
        /// The last cost's part until its first frame was drawn, without what came after.
        private(set) var frame = 0.0
        func stop() { clock.stop() }

        func cost(settle: Double = 0.25, _ window: NSWindow?, _ body: () throws -> Void) async rethrows -> Double {
            let start = clock.now
            try body()
            window?.contentView?.layoutSubtreeIfNeeded()
            window?.displayIfNeeded()
            CATransaction.flush()
            let sync = clock.now - start
            frame = sync * 1000
            let cpu = MainThreadWatch.sample(main).cpu
            try? await Task.sleep(for: .seconds(settle))
            let after = MainThreadWatch.sample(main).cpu - cpu
            return (sync + after) * 1000
        }
    }

    static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        return sorted.isEmpty ? 0 : sorted[sorted.count / 2]
    }

    private static func report(_ name: String, _ runs: [Double], budget: Double) -> Double {
        let median = median(runs)
        print(String(format: "PERF BUDGET %@: median %.1f ms, budget %.0f ms, runs %@", name, median, budget,
                     runs.map { String(format: "%.1f", $0) }.joined(separator: " ")))
        return median
    }

    /// This process's memory as Activity Monitor counts it, in MB; WebKit's page processes are their own.
    static func footprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }

    /// A window over its own manager, out of sight behind the others, with `count` tabs of `address` in `space`.
    private func inWindow(_ count: Int, address: URL?, _ body: (BrowserWindowController, [Tab]) async throws -> Void) async rethrows {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = (0..<count).map { Tab(url: address?.appendingPathComponent("tab-\($0)"), title: "Page \($0)", spaceID: space) }
        manager.adopt(tabs, in: space)
        if let first = tabs.first { manager.select(first) }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 700))
        defer { controller.window?.close() }
        controller.window?.orderBack(nil)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(300))
        try await body(controller, tabs)
    }

    /// A page held without keeping it, to see when it's freed.
    final class Weak<Object: AnyObject> {
        weak var value: Object?
        init(_ value: Object) { self.value = value }
    }

    private func server() async throws -> (FlowPageServer, URL) {
        let server = try FlowPageServer()
        return (server, try await server.start())
    }

    private static func waitUntilLoaded(_ tab: Tab, seconds: Double = 10) async {
        let start = Date()
        while tab.webView == nil || tab.webView?.isLoading == true || tab.webView?.url == nil {
            if Date().timeIntervalSince(start) > seconds { Issue.record("page didn't load"); return }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    // MARK: Budgets

    /// ⌘T, an address, Return: the bar comes up, the tab is made and shown.
    @Test func openingANewTab() async throws {
        let (server, address) = try await server()
        defer { server.listener.cancel() }
        try await inWindow(1, address: address) { controller, _ in
            let manager = controller.tabManager
            let meter = Meter()
            defer { meter.stop() }
            var runs: [Double] = [], frames: [Double] = []
            for round in 0..<8 {
                let ms = await meter.cost(controller.window) {
                    controller.newTab(nil)
                    controller.commandBar.debugType(address.appendingPathComponent("new-\(round)").absoluteString)
                    controller.commandBar.debugEnter()
                }
                let tab = try #require(manager.selectedTab)
                await Self.waitUntilLoaded(tab)
                manager.close(tab)
                try? await Task.sleep(for: .milliseconds(100))
                // The first is the process's first bar; the rest are what a day of ⌘T costs.
                if round > 0 { runs.append(ms); frames.append(meter.frame) }
            }
            let median = Self.report("new tab", runs, budget: Budget.newTab)
            let frame = Self.report("new tab, first frame", frames, budget: Budget.newTabFrame)
            #expect(median < Budget.newTab, "a new tab took \(median) ms of the main thread")
            #expect(frame < Budget.newTabFrame, "a new tab took \(frame) ms of the main thread to show")
        }
    }

    /// Ten switches among five tabs whose pages are made.
    @Test func switchingTenTabs() async throws {
        let (server, address) = try await server()
        defer { server.listener.cancel() }
        await inWindow(5, address: address) { controller, tabs in
            let manager = controller.tabManager
            for tab in tabs {
                manager.select(tab)
                await Self.waitUntilLoaded(tab)
            }
            try? await Task.sleep(for: .milliseconds(300))
            let meter = Meter()
            defer { meter.stop() }
            var runs: [Double] = []
            for _ in 0..<5 {
                runs.append(await meter.cost(settle: 0.3, controller.window) {
                    for i in 1...10 {
                        manager.select(tabs[i % tabs.count])
                        controller.window?.contentView?.layoutSubtreeIfNeeded()
                        controller.window?.displayIfNeeded()
                    }
                })
            }
            let median = Self.report("ten tab switches", runs, budget: Budget.tenSwitches)
            #expect(median < Budget.tenSwitches, "ten switches took \(median) ms of the main thread")
        }
    }

    /// Thirty letters typed one by one, the results kept up for each.
    @Test func typingThirtyLetters() async {
        await inWindow(3, address: nil) { controller, _ in
            let bar = controller.commandBar
            let text = "zigzag budget typing test abcd"
            #expect(text.count == 30)
            let meter = Meter()
            defer { meter.stop() }
            var runs: [Double] = []
            for round in 0..<6 {
                bar.show(mode: .newTab)
                let ms = await meter.cost(settle: 0.4, controller.window) {
                    for i in 1...text.count {
                        bar.debugType(String(text.prefix(i)))
                        CATransaction.flush()
                    }
                }
                #expect((bar.debugState["rows"] as? [[String: Any]])?.isEmpty == false)
                bar.dismiss()
                try? await Task.sleep(for: .milliseconds(150))
                if round > 0 { runs.append(ms) }
            }
            let median = Self.report("thirty letters", runs, budget: Budget.thirtyLetters)
            #expect(median < Budget.thirtyLetters, "30 letters took \(median) ms of the main thread")
        }
    }

    /// A space switch, not a swipe: from one space with a page to another and back.
    @Test func switchingSpaces() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let here = Library.shared.addSpace(name: "Budget A", color: .sky).id
        let there = Library.shared.addSpace(name: "Budget B", color: .sage).id
        let manager = TabManager(spaceID: here)
        defer { manager.invalidate() }
        for space in [here, there] {
            let tabs = (0..<6).map { Tab(url: nil, title: "Page \($0)", spaceID: space) }
            manager.adopt(tabs, in: space)
            manager.select(tabs[0])
        }
        manager.switchToSpace(here)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 700))
        defer { controller.window?.close() }
        controller.window?.orderBack(nil)
        try await Task.sleep(for: .milliseconds(500))
        let meter = Meter()
        defer { meter.stop() }
        var runs: [Double] = []
        for round in 0..<9 {
            let ms = await meter.cost(settle: 0.5, controller.window) { manager.switchToSpace(round % 2 == 0 ? there : here) }
            if round > 0 { runs.append(ms) }
        }
        #expect(manager.currentSpaceID == there)
        let median = Self.report("space switch", runs, budget: Budget.spaceSwitch)
        #expect(median < Budget.spaceSwitch, "a space switch took \(median) ms of the main thread")
    }

    /// The downloads panel opened from the sidebar and closed again.
    @Test func openingAndClosingDownloads() async {
        let item = DownloadItem(filename: "budget.zip", sourceURL: nil, isPrivate: false)
        DownloadManager.shared.debugAdd(item)
        defer { DownloadManager.shared.remove(item) }
        await inWindow(2, address: nil) { controller, _ in
            let meter = Meter()
            defer { meter.stop() }
            var runs: [Double] = []
            for round in 0..<8 {
                let opened = await meter.cost(settle: 0.35, controller.window) { DownloadsPanel.show(from: controller.sidebar.downloadsAnchor, in: controller) }
                #expect(DownloadsPanel.isOpen)
                let closed = await meter.cost(settle: 0.35, controller.window) { DownloadsPanel.closeCurrent() }
                for _ in 0..<20 where DownloadsPanel.isOpen { try? await Task.sleep(for: .milliseconds(50)) }
                if round > 0 { runs.append(opened + closed) }
            }
            let median = Self.report("downloads panel", runs, budget: Budget.downloadsPanel)
            #expect(median < Budget.downloadsPanel, "the downloads panel took \(median) ms of the main thread")
        }
    }

    /// ⌘, until Settings is up and drawn, from a window without a Settings tab.
    @Test func openingSettings() async {
        await inWindow(2, address: nil) { controller, _ in
            let manager = controller.tabManager
            let meter = Meter()
            defer { meter.stop() }
            var runs: [Double] = [], frames: [Double] = []
            for round in 0..<6 {
                let ms = await meter.cost(settle: 0.4, controller.window) { SettingsPage.open(in: controller) }
                let tab = manager.selectedTab
                #expect(tab.map { SettingsPage.isSettings($0.url) } == true)
                #expect(tab?.settingsView?.window != nil)
                if let tab { manager.close(tab) }
                try? await Task.sleep(for: .milliseconds(150))
                if round > 0 { runs.append(ms); frames.append(meter.frame) }
            }
            let median = Self.report("settings", runs, budget: Budget.settings)
            let frame = Self.report("settings, first frame", frames, budget: Budget.settingsFrame)
            #expect(median < Budget.settings, "Settings took \(median) ms of the main thread")
            #expect(frame < Budget.settingsFrame, "Settings took \(frame) ms of the main thread to show")
        }
    }

    /// A sidebar of 300 tabs reloaded, and scrolled down and back up a trackpad frame's move at a time, each step's
    /// frame drawn and the rows it comes to made.
    @Test func aSidebarOfThreeHundredTabs() async throws {
        try await inWindow(300, address: URL(string: "http://127.0.0.1:9/")) { controller, _ in
            let list = controller.sidebar.list
            let scroll = try #require(list.enclosingScrollView)
            let meter = Meter()
            defer { meter.stop() }
            var reloads: [Double] = []
            for round in 0..<6 {
                let reload = await meter.cost(settle: 0.1, controller.window) { list.reload(animated: false) }
                if round > 0 { reloads.append(reload) }
            }
            let bottom = max(0, list.frame.height - scroll.contentView.bounds.height)
            #expect(bottom > 5000)
            var steps: [Double] = []
            for y in Array(stride(from: CGFloat(48), through: bottom, by: 48)) + Array(stride(from: bottom - 48, through: 0, by: -96)) {
                steps.append(await meter.cost(settle: 1.0 / 120, controller.window) {
                    scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
                    scroll.reflectScrolledClipView(scroll.contentView)
                })
            }
            #expect(list.debugRowViews < 80)
            let reload = Self.report("300 rows reloaded", reloads, budget: Budget.reload300)
            let step = Self.report("300 rows, a scroll step", steps, budget: Budget.scrollStep)
            #expect(reload < Budget.reload300, "reloading 300 rows took \(reload) ms of the main thread")
            #expect(step < Budget.scrollStep, "a scroll step through 300 rows took \(step) ms of the main thread")
        }
    }

    /// A saved window of 50 tabs comes back as at launch: its tabs restored, the window made and shown, drawn, and
    /// its main queue idle again.
    @Test func launchingWithFiftyRestoredTabs() async throws {
        let (server, address) = try await server()
        defer { server.listener.cancel() }
        let space = Library.shared.spaces[0].id
        let meter = Meter()
        defer { meter.stop() }
        var runs: [Double] = []
        for round in 0..<6 {
            let ids = (0..<50).map { _ in UUID() }
            let states = ids.enumerated().map { i, id in
                SessionState.TabState(id: id, url: address.appendingPathComponent("restored-\(i)"), title: "Restored \(i)",
                                      lastActivated: Date(timeIntervalSince1970: 100), createdAt: Date(timeIntervalSince1970: 50))
            }
            let saved = SessionState.WindowState(frame: [-6000, 200, 1000, 700], sidebarVisible: true, sidebarWidth: 240, currentSpaceID: space,
                                                 spaces: [SessionState.SpaceTabs(spaceID: space, tabs: states, selectedTabID: ids[20])], bookmarkTabs: [])
            var made: (TabManager, BrowserWindowController)?
            let ms = await meter.cost(settle: 0.5, nil) {
                let (manager, _) = WindowManager.shared.restoredTabs(saved)
                let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 700))
                controller.window?.orderBack(nil)
                controller.window?.contentView?.layoutSubtreeIfNeeded()
                controller.window?.displayIfNeeded()
                made = (manager, controller)
            }
            let (manager, controller) = try #require(made)
            #expect(manager.tabs(in: space).count >= 50)
            #expect(manager.selectedTab?.id == ids[20])
            if let tab = manager.selectedTab { await Self.waitUntilLoaded(tab) }
            controller.window?.close()
            manager.invalidate()
            for id in ids { try? FileManager.default.removeItem(at: Paths.tabState.appendingPathComponent(id.uuidString)) }
            try? await Task.sleep(for: .milliseconds(200))
            if round > 0 { runs.append(ms) }
        }
        let median = Self.report("launch with 50 tabs", runs, budget: Budget.launch50)
        #expect(median < Budget.launch50, "restoring 50 tabs took \(median) ms of the main thread")
    }

    /// Fifty tabs opened and closed, five at a time, again and again once the first hundred are warm: each fifty
    /// leaves the app's own memory where the last did, give or take `memoryGrowth`. Each footprint is read once every
    /// closed page is freed and the pictures being written are on disk, after dropping what the app drops when memory
    /// is short, so it isn't read in the middle of a teardown a busy Mac has slowed. The least of three rounds'
    /// growth counts: a leak grows every round, a footprint read at a bad moment only one.
    @Test func openingAndClosingFiftyTabsKeepsMemoryFlat() async throws {
        let (server, address) = try await server()
        defer { server.listener.cancel() }
        try await inWindow(1, address: address) { controller, _ in
            let manager = controller.tabManager
            var closed: [Weak<WKWebView>] = []
            @MainActor func fifty(_ round: Int) async {
                for batch in 0..<10 {
                    let tabs = (0..<5).map { manager.newTab(url: address.appendingPathComponent("memory-\(round)-\(batch)-\($0)"), select: $0 == 4) }
                    for tab in tabs {
                        manager.select(tab)
                        await Self.waitUntilLoaded(tab)
                    }
                    closed += tabs.compactMap { $0.webView }.map { Weak($0) }
                    for tab in tabs { manager.close(tab) }
                }
            }
            @MainActor func settled() async -> Double {
                let start = Date()
                while closed.contains(where: { $0.value != nil }) {
                    if Date().timeIntervalSince(start) > 30 {
                        Issue.record("\(closed.filter { $0.value != nil }.count) closed pages were never freed")
                        break
                    }
                    try? await Task.sleep(for: .milliseconds(50))
                }
                closed = []
                SnapshotStore.finishWriting()
                MemoryPressure.trimPictures()
                malloc_zone_pressure_relief(nil, 0)
                return Self.footprint()
            }
            // The first hundred fill what's kept on purpose (closed tabs for ⇧⌘T, WebKit's caches); the next fifties
            // find them full.
            await fifty(0)
            await fifty(1)
            var footprints = [await settled()]
            for round in 2..<5 {
                await fifty(round)
                footprints.append(await settled())
            }
            let growths = zip(footprints.dropFirst(), footprints).map { $0 - $1 }
            let growth = growths.min() ?? 0
            print(String(format: "PERF BUDGET memory: %@ MB after each fifty, growth %@ MB, least %.1f MB, budget %.0f MB",
                         footprints.map { String(format: "%.1f", $0) }.joined(separator: " "),
                         growths.map { String(format: "%.1f", $0) }.joined(separator: " "), growth, Budget.memoryGrowth))
            #expect(growth < Budget.memoryGrowth, "the app grew \(growths) MB a round over 50 tabs opened and closed")
            _ = try #require(manager.selectedTab)
        }
    }

    // MARK: Animations

    /// The longest the main thread is held while an animation set off by `trigger` runs, in milliseconds.
    private func longestHold(during seconds: Double = 0.45, _ window: NSWindow?, _ trigger: () -> Void) async -> Double {
        trigger()
        window?.displayIfNeeded()
        CATransaction.flush()
        let watch = MainThreadWatch()
        watch.start()
        try? await Task.sleep(for: .seconds(seconds))
        return await watch.stop() * 1000
    }

    /// While the sidebar slides, a panel opens, a space switch lands or a closed tab's row goes, the main thread is
    /// never held past half a frame, so the animation never misses one.
    @Test func coreAnimationsNeverHoldTheMainThread() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let here = Library.shared.addSpace(name: "Motion A", color: .sky).id
        let there = Library.shared.addSpace(name: "Motion B", color: .sage).id
        let manager = TabManager(spaceID: here)
        defer { manager.invalidate() }
        for space in [here, there] {
            let tabs = (0..<8).map { Tab(url: nil, title: "Page \($0)", spaceID: space) }
            manager.adopt(tabs, in: space)
            manager.select(tabs[0])
        }
        manager.switchToSpace(here)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 700))
        defer { controller.window?.close() }
        let window = controller.window
        window?.orderBack(nil)
        try await Task.sleep(for: .milliseconds(500))
        var holds: [String: [Double]] = [:]
        for _ in 0..<3 {
            holds["sidebar hide", default: []].append(await longestHold(window) { controller.toggleBrowserSidebar(nil) })
            holds["sidebar show", default: []].append(await longestHold(window) { controller.toggleBrowserSidebar(nil) })
            holds["downloads panel", default: []].append(await longestHold(window) { DownloadsPanel.show(from: controller.sidebar.downloadsAnchor, in: controller) })
            DownloadsPanel.closeCurrent()
            try await Task.sleep(for: .milliseconds(300))
            holds["space switch", default: []].append(await longestHold(window) { manager.switchToSpace(there) })
            holds["space switch back", default: []].append(await longestHold(window) { manager.switchToSpace(here) })
            let tab = try #require(manager.selectedTab)
            holds["tab close", default: []].append(await longestHold(window) { controller.closeTab(nil) })
            #expect(!manager.tabs(in: here).contains { $0 === tab })
        }
        for (name, values) in holds.sorted(by: { $0.key < $1.key }) {
            let budget = Budget.frame
            print(String(format: "PERF BUDGET animation %@: longest hold %.1f ms (%@), budget %.0f ms", name, values.max() ?? 0,
                         values.map { String(format: "%.1f", $0) }.joined(separator: " "), budget))
            // The middle of three, so one hiccup of the Mac's own doesn't fail it; a hold every time does.
            #expect(Self.median(values) < budget, "\(name): the main thread was held \(values) ms")
        }
    }
}
