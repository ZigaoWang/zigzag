import AppKit
import Foundation
import Network
import Testing
import WebKit
@testable import Zigzag

/// The strip on a page an AI app is using (#631): what it says for each tool, where it sits on the card, Done and
/// gone, Stop and Take Back from it, the card's edge and the sidebar row, with pictures to build/test-logs/shots.
@MainActor
@Suite(.serialized, .animationsOn)
struct AIUseStripShots {
    private let app = MCPClient(key: "ai-strip-test", name: "Test App")

    private static var shots: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
    }

    private static let html = """
    <title>Wikipedia</title>
    <body style="margin:0;font:16px -apple-system;background:#fff">
    <div style="padding:12px 16px;border-bottom:1px solid #ddd"><input id="q" aria-label="Search Wikipedia" placeholder="Search Wikipedia" style="font:inherit;width:240px"> <button id="go">Search</button></div>
    <p style="margin:16px">The free encyclopedia.</p>
    """

    /// A window the tools see, AI apps on with `use`, one page from a local server in front; all put back after.
    private func withWindow(_ use: AIAppsUse, dark: Bool = false,
                            _ body: (BrowserWindowController, TabManager, Tab) async throws -> Void) async throws {
        let defaults = UserDefaults.standard
        let saved = [AIAppsUse.accessKey, AIAppsUse.backgroundKey, AIAppsUse.key].map { ($0, defaults.object(forKey: $0)) }
        let control = AgentControl.shared
        let timing = (control.idleAfter, control.doneFor)
        defer {
            for (key, value) in saved { defaults.set(value, forKey: key) }
            MCPBrowser.testWindows = nil
            control.idleAfter = timing.0
            control.doneFor = timing.1
            control.reset()
        }
        defaults.set(true, forKey: AIAppsUse.accessKey)
        AIAppsUse.write(use)
        control.reset()
        let server = try PageServer(Self.html)
        defer { server.listener.cancel() }
        let address = try await server.start()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let front = manager.newTab(url: address, spaceID: space, select: true)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 960, height: 560))
        defer { controller.window?.close() }
        controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        controller.window?.orderBack(nil)
        MCPBrowser.testWindows = [controller]
        try await waitUntil { front.webView?.isLoading == false && front.webView?.url != nil }
        try await body(controller, manager, front)
    }

    private func waitUntil(_ seconds: Double = 10, _ done: () -> Bool) async throws {
        let start = Date()
        while !done() {
            if Date().timeIntervalSince(start) > seconds { Issue.record("timed out"); return }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    private func strip(_ controller: BrowserWindowController, card index: Int = 0) -> AIUseStripView? {
        let strip = controller.root.paneCards[index].aiStrip
        return strip?.isLeaving == true ? nil : strip
    }

    private func click(_ button: PillButton) {
        let event = NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                       context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
        button.onClick?(event)
    }

    private func save(_ view: NSView, _ name: String, dark: Bool) throws {
        view.layoutSubtreeIfNeeded()
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: Self.shots, withIntermediateDirectories: true)
        try png.write(to: Self.shots.appendingPathComponent("631-\(name)-\(dark ? "dark" : "light").png"))
    }

    /// Strip, card and page measured against each other: inside the card at its top, the page under it, caps
    /// centered, the same insets at both ends and the card's own corners.
    private func checkGeometry(_ controller: BrowserWindowController, card index: Int = 0) throws {
        let card = controller.root.paneCards[index]
        card.layoutSubtreeIfNeeded()
        let strip = try #require(strip(controller, card: index))
        let frame = strip.convert(strip.bounds, to: card)
        #expect(frame.minX == 0 && frame.width == card.bounds.width)
        // The bar's ink reads on what the card paints behind it, which the pictures leave out.
        let bar = controller.root.topBar
        if index == 0, bar.pageColor != nil, let painted = card.debugSurface.layer?.backgroundColor.flatMap(NSColor.init(cgColor:)) {
            #expect(PageBar.isDark(painted) == (bar.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua), "\(painted)")
        }
        #expect(abs(frame.minY - (card.pageTop - card.aiStripRoom)) < 0.01)
        #expect(frame.height == AIUseStripView.height && card.aiStripRoom == AIUseStripView.height)
        #expect(card.bounds.contains(frame))
        let page = try #require(card.webView)
        let pageFrame = page.convert(page.bounds, to: card)
        #expect(pageFrame.minY >= frame.maxY - 0.01, "page \(pageFrame) under strip \(frame)")
        let h = strip.bounds.height
        for label in strip.debugLabels {
            let font = try #require(label.font)
            let caps = label.frame.minY + label.frame.height / 2 + Label.capsBelowMiddle(of: font, lineHeight: label.frame.height)
            #expect(abs(caps - h / 2) <= 0.5, "caps of \(label.stringValue) at \(caps) in \(h)")
        }
        let buttons = [strip.stopButton, strip.takeBackButton].filter { !$0.isHidden }
        for button in buttons {
            #expect(abs(button.frame.minY - (h - button.frame.maxY)) < 0.01)
        }
        if let last = buttons.first {
            #expect(abs(strip.debugGlyphFrame.minX - (strip.bounds.width - last.frame.maxX)) < 0.01)
        }
        // No corners of its own: the card's rounded surface cuts it, so its top corners are the card's.
        #expect((strip.layer?.cornerRadius ?? 0) == 0)
        let surface = try #require(card.debugSurface.layer)
        #expect(surface.masksToBounds && strip.isDescendant(of: card.debugSurface))
        // The pills keep clear of the card's corner: their ends start inside where its curve ends.
        if let last = buttons.first { #expect(strip.bounds.width - last.frame.maxX + last.frame.height / 2 >= surface.cornerRadius / 2) }
    }

    // MARK: Words

    @Test func actionTextPerTool() throws {
        let key = try MCPKeyPress.parse("Enter", modifiers: []).get()
        let url = URL(string: "https://example.com/")!
        let cases: [(MCPCommand, AIUseDoing)] = [
            (.navigate(nil, url), .opening), (.goBack(nil), .opening), (.reload(nil), .opening),
            (.read(nil, maxChars: 100), .reading), (.snapshot(nil, filter: .all, depth: nil, ref: nil, maxChars: 100), .reading),
            (.links(nil, max: 5), .reading), (.type(nil, .selector("#q"), text: "x", clear: true, submit: false), .typing(nil)),
            (.click(nil, .selector("#go")), .clicking(nil)), (.click(nil, .text("Search")), .clicking("Search")),
            (.scroll(nil, dy: 100, nil), .scrolling), (.waitFor(nil, .load, timeoutMs: 100), .waiting),
            (.screenshot(nil), .picturing), (.pressKey(nil, key, nil), .pressing),
        ]
        for (command, doing) in cases { #expect(AIUseDoing(command) == doing, "\(command)") }
        #expect(AIUseDoing(.listTabs) == nil && AIUseDoing(.close(1)) == nil)
        // One sentence, the app's name first.
        #expect(AIUseDoing.opening.sentence("Test App") == "Test App is opening a page")
        #expect(AIUseDoing.reading.sentence("Test App") == "Test App is reading the page")
        #expect(AIUseDoing.typing("Search Wikipedia").sentence("Test App") == "Test App is typing in “Search Wikipedia”")
        #expect(AIUseDoing.typing(nil).sentence("Test App") == "Test App is typing")
        #expect(AIUseDoing.clicking("Search").sentence("Test App") == "Test App is clicking “Search”")
        #expect(AIUseDoing.scrolling.sentence("Test App") == "Test App is scrolling")
        #expect(AIUseDoing.waiting.sentence("Test App") == "Test App is waiting for the page")
        #expect(AIUseDoing.picturing.sentence("Test App") == "Test App is taking a picture of the page")
        #expect(AIUseDoing.pressing.sentence("Test App") == "Test App is pressing a key")
        #expect(AIUseWords.done("Test App") == "Test App is done")
        // A page's words for an element: one line, cut short, never empty.
        #expect(AIUseDoing.name("  Sign\n\tin  ") == "Sign in")
        #expect(AIUseDoing.name(String(repeating: "word ", count: 30))!.count <= 32)
        #expect(AIUseDoing.name("   ") == nil && AIUseDoing.name(nil) == nil)
        #expect(AgentControl.shownName(String(repeating: "a", count: 90)).count == 41)
        #expect(AgentControl.shownName(" ") == AIUseWords.unnamedApp)
    }

    // MARK: On the card

    /// Each tool says what it does on the strip, named by the page; the page moves down under it, and the card's
    /// edge takes the accent.
    @Test func theStripSaysWhatTheToolDoes() async throws {
        for dark in [false, true] {
            try await withWindow(.allTabs, dark: dark) { controller, _, front in
                AgentControl.shared.idleAfter = 30
                let card = controller.root.card
                let topBefore = card.webView.map { $0.convert($0.bounds, to: card).minY } ?? -1
                _ = await MCPBrowser.run(.type(nil, .selector("#q"), text: "Zigzag", clear: true, submit: false), client: app)
                #expect(strip(controller)?.debugText == "Test App is typing in “Search Wikipedia”")
                try checkGeometry(controller)
                #expect(card.isUsedByApp)
                let top = card.webView.map { $0.convert($0.bounds, to: card).minY } ?? -1
                #expect(abs(top - topBefore - AIUseStripView.height) < 0.01)
                try save(controller.root, "typing", dark: dark)
                _ = await MCPBrowser.run(.click(nil, .selector("#go")), client: app)
                #expect(strip(controller)?.debugText == "Test App is clicking “Search”")
                _ = await MCPBrowser.run(.read(nil, maxChars: 200), client: app)
                #expect(strip(controller)?.debugText == "Test App is reading the page")
                // A selector is never shown, only the page's name for the element.
                #expect(strip(controller)?.debugText.contains("#") == false)
                #expect(AgentControl.shared.isWorking(front.id))
                #expect(strip(controller)?.stopButton.isHidden == false && strip(controller)?.takeBackButton.isHidden == true)
                #expect(strip(controller)?.accessibilityRole() == .toolbar)
                #expect(strip(controller)?.accessibilityLabel() == AgentControl.line(for: "Test App"))
                #expect((strip(controller)?.accessibilityChildren() as? [NSView])?.contains { $0 === strip(controller)?.stopButton } == true)
                // A toast and the find bar sit under it.
                #expect(AgentControl.shared.reservedHeight(in: controller) == AIUseStripView.height)
                #expect(controller.findBarHeaderHeight >= AIUseStripView.height)
            }
        }
    }

    /// Idle a moment: Done, then the strip goes, the page takes the room back and the edge its own color.
    @Test func doneThenGone() async throws {
        for dark in [false, true] {
            try await withWindow(.allTabs, dark: dark) { controller, _, front in
                AgentControl.shared.idleAfter = 0.3
                AgentControl.shared.doneFor = 0.6
                let card = controller.root.card
                _ = await MCPBrowser.run(.scroll(nil, dy: 200, nil), client: app)
                #expect(strip(controller)?.debugText == "Test App is scrolling")
                try await waitUntil(3) { strip(controller)?.debugText == AIUseWords.done("Test App") }
                #expect(!card.isUsedByApp && !AgentControl.shared.isWorking(front.id))
                // Stop stays while it says Done.
                #expect(strip(controller)?.stopButton.isHidden == false)
                try checkGeometry(controller)
                try save(controller.root, "done", dark: dark)
                try await waitUntil(3) { card.aiStrip == nil }
                #expect(card.aiStripRoom == 0)
                let top = card.webView.map { $0.convert($0.bounds, to: card).minY } ?? -1
                #expect(abs(top - card.pageTop) < 0.01)
                // Still in use, so nothing puts the tab away under the app.
                #expect(AgentControl.shared.isUsing(front.id))
                // The app's session ending says Done at once, without the idle wait.
                AgentControl.shared.idleAfter = 30
                _ = await MCPBrowser.run(.read(nil, maxChars: 100), client: app)
                #expect(strip(controller)?.debugText == "Test App is reading the page")
                AgentControl.shared.release(app)
                #expect(strip(controller)?.debugText == AIUseWords.done("Test App") && !card.isUsedByApp)
                #expect(strip(controller)?.stopButton.isHidden == false)
                try await waitUntil(3) { card.aiStrip == nil }
            }
        }
    }

    /// Stop turns the setting off, which resets everything: the strip still says the app is done for a moment, without
    /// Stop, then goes. Pressed as an app's session has just ended, Stop still cuts the apps off.
    @Test(arguments: [false, true]) func stopSaysDoneThenGoes(sessionEnded: Bool) async throws {
        try await withWindow(.allTabs) { controller, _, front in
            AgentControl.shared.idleAfter = 30
            AgentControl.shared.doneFor = 0.8
            let onStop = AgentControl.shared.onStop
            defer { AgentControl.shared.onStop = onStop }
            var stopped: [MCPClient] = []
            AgentControl.shared.onStop = {
                stopped.append($0)
                AgentControl.shared.reset()
            }
            _ = await MCPBrowser.run(.read(nil, maxChars: 100), client: app)
            if sessionEnded { AgentControl.shared.release(app) }
            click(try #require(strip(controller)?.stopButton))
            #expect(stopped == [app])
            #expect(strip(controller)?.debugText == AIUseWords.done("Test App"))
            #expect(strip(controller)?.stopButton.isHidden == true && !controller.root.card.isUsedByApp)
            try await waitUntil(3) { strip(controller) == nil }
        }
    }

    /// Stop on the strip cuts every app off; Take Back gives the tab back. Both at any moment, Done included.
    @Test func stopAndTakeBackFromTheStrip() async throws {
        try await withWindow(.allTabs) { controller, _, front in
            AgentControl.shared.idleAfter = 30
            let onStop = AgentControl.shared.onStop
            defer { AgentControl.shared.onStop = onStop }
            var stopped: [MCPClient] = []
            AgentControl.shared.onStop = { stopped.append($0) }
            _ = await MCPBrowser.run(.screenshot(nil), client: app)
            #expect(strip(controller)?.debugText == "Test App is taking a picture of the page")
            click(try #require(strip(controller)?.stopButton))
            #expect(stopped == [app] && AgentControl.shared.isStopped(front.id))
            // Done at once, then gone.
            #expect(strip(controller)?.debugText == AIUseWords.done("Test App") && !controller.root.card.isUsedByApp)
            AgentControl.shared.finishActivity(front.id)
            #expect(strip(controller) == nil)
        }
        for dark in [false, true] {
            try await withWindow(.givenTabs, dark: dark) { controller, _, front in
                AgentControl.shared.idleAfter = 30
                AgentControl.shared.give(front, isPrivate: false)
                AgentControl.shared.refresh(controller)
                #expect(strip(controller)?.debugText == AgentControl.givenLine)
                try checkGeometry(controller)
                try save(controller.root, "given", dark: dark)
                _ = await MCPBrowser.run(.waitFor(nil, .load, timeoutMs: 200), client: app)
                AgentControl.shared.refresh(controller)
                #expect(strip(controller)?.debugText == "Test App is waiting for the page")
                #expect(strip(controller)?.takeBackButton.isHidden == false && strip(controller)?.stopButton.isHidden == false)
                try checkGeometry(controller)
                try save(controller.root, "given-working", dark: dark)
                AgentControl.shared.finishActivity(front.id)
                AgentControl.shared.refresh(controller)
                #expect(strip(controller)?.debugText == AIUseWords.done("Test App"))
                click(try #require(strip(controller)?.takeBackButton))
                #expect(!AgentControl.shared.isGiven(front.id))
                #expect(strip(controller) == nil)
            }
        }
    }

    /// Sidebar on the right, hidden, and a split, where the strip is on the pane being used.
    @Test func sidebarSidesAndSplit() async throws {
        for dark in [false, true] {
            try await withWindow(.allTabs, dark: dark) { controller, manager, front in
                AgentControl.shared.idleAfter = 30
                _ = await MCPBrowser.run(.read(nil, maxChars: 100), client: app)
                controller.root.setSidebarOnRight(true, animated: false)
                controller.root.layoutSubtreeIfNeeded()
                try checkGeometry(controller)
                try save(controller.root, "sidebar-right", dark: dark)
                controller.root.setSidebarOnRight(false, animated: false)
                controller.root.setSidebarVisible(false, animated: false)
                controller.root.layoutSubtreeIfNeeded()
                try checkGeometry(controller)
                try save(controller.root, "sidebar-hidden", dark: dark)
                controller.root.setSidebarVisible(true, animated: false)

                let other = manager.newTab(url: front.url, select: false)
                manager.makeSplit(front, with: other)
                manager.select(front)
                try await waitUntil { other.webView?.isLoading == false && other.webView?.url != nil }
                AgentControl.shared.reset()
                _ = await MCPBrowser.run(.read(Scripting.id(for: other.id), maxChars: 100), client: app)
                AgentControl.shared.refresh(controller)
                let index = try #require(controller.root.paneCards.firstIndex { ($0.webView as? BrowserWebView)?.owner === other })
                #expect(index != 0)
                #expect(strip(controller, card: 0) == nil && !controller.root.card.isUsedByApp)
                #expect(strip(controller, card: index)?.debugText == "Test App is reading the page")
                #expect(controller.root.paneCards[index].isUsedByApp)
                try checkGeometry(controller, card: index)
                try await waitUntil(3) { controller.root.card.aiStrip == nil }
                try save(controller.root, "split", dark: dark)
            }
        }
    }

    /// Never in a private window, nor on Zigzag's own pages or files.
    @Test func neverPrivateOrOwnPages() {
        let control = AgentControl()
        let space = Library.shared.spaces[0].id
        let page = Tab(url: URL(string: "https://example.com/"), spaceID: space)
        let own = Tab(url: URL(string: "zigzag://settings"), spaceID: space)
        let file = Tab(url: URL(fileURLWithPath: "/tmp/a.pdf"), spaceID: space)
        for tab in [page, own, file] { control.touch(tab, by: app) }
        #expect(control.strip(for: page, isPrivate: false) != nil)
        #expect(control.strip(for: page, isPrivate: true) == nil)
        #expect(control.strip(for: own, isPrivate: false) == nil)
        #expect(control.strip(for: file, isPrivate: false) == nil)
        control.reset()
    }

    /// Switching tabs: the strip comes and goes with its page at once; it slides only when an app starts or
    /// finishes on the tab in front.
    @Test func instantOnTabSwitches() async throws {
        try await withWindow(.allTabs) { controller, manager, front in
            AgentControl.shared.idleAfter = 30
            let card = controller.root.card
            _ = await MCPBrowser.run(.read(nil, maxChars: 100), client: app)
            #expect(card.aiStrip?.layer?.animation(forKey: "aiStrip") != nil)
            let other = manager.newTab(url: front.url, select: true)
            _ = other
            #expect(card.aiStrip == nil && card.aiStripRoom == 0)
            manager.select(front)
            let strip = try #require(strip(controller))
            #expect(strip.layer?.animation(forKey: "aiStrip") == nil)
            #expect(card.webView?.superview?.layer?.animation(forKey: "aiStrip") == nil)
            #expect(card.aiStripRoom == AIUseStripView.height)
        }
    }

    /// A toast already showing moves under the strip as it comes, and back up as it goes.
    @Test func toastsMoveWithTheStrip() async throws {
        try await withWindow(.allTabs) { controller, _, front in
            AgentControl.shared.idleAfter = 30
            Toast.show("Copied", duration: 30, in: controller)
            func toast() -> ToastView? { controller.root.overlay.subviews.compactMap { $0 as? ToastView }.last { !$0.dismissing } }
            let before = try #require(toast()).frame.minY
            _ = await MCPBrowser.run(.read(nil, maxChars: 100), client: app)
            #expect(abs(try #require(toast()).frame.minY - before - AIUseStripView.height) < 0.5)
            #expect(controller.promptTopRoom(for: front) == AIUseStripView.height)
            AgentControl.shared.reset()
            #expect(abs(try #require(toast()).frame.minY - before) < 0.5)
            Toast.hide(in: controller)
        }
    }

    /// Reduce Motion: the strip fades, nothing slides.
    @Test func reduceMotionFades() async throws {
        try await withWindow(.allTabs) { controller, _, _ in
            AgentControl.shared.idleAfter = 30
            Tokens.Motion.debugReduceMotion = true
            defer { Tokens.Motion.debugReduceMotion = false }
            _ = await MCPBrowser.run(.read(nil, maxChars: 100), client: app)
            let strip = try #require(strip(controller))
            #expect(strip.layer?.animation(forKey: "aiStrip") == nil)
            #expect(controller.root.card.webView?.superview?.layer?.animation(forKey: "aiStrip") == nil)
            #expect(controller.root.card.aiStripRoom == AIUseStripView.height)
        }
    }

    /// VoiceOver hears the strip once as it comes, not again for each step.
    @Test func announcedOnce() async throws {
        try await withWindow(.allTabs) { controller, _, _ in
            AgentControl.shared.idleAfter = 30
            PageCardView.debugAnnouncements = []
            _ = await MCPBrowser.run(.read(nil, maxChars: 100), client: app)
            _ = await MCPBrowser.run(.scroll(nil, dy: 100, nil), client: app)
            #expect(PageCardView.debugAnnouncements == [AgentControl.line(for: "Test App")])
        }
    }

    /// The tab's sidebar row: the app's pointer after the title while it works, gone when it's done.
    @Test func theRowShowsItWhileItWorks() throws {
        let control = AgentControl.shared
        control.reset()
        defer { control.reset() }
        let space = Library.shared.spaces[0].id
        let tab = Tab(url: URL(string: "https://en.wikipedia.org/"), title: "Wikipedia, the free encyclopedia", spaceID: space)
        for dark in [false, true] {
            let row = TabRowView(frame: NSRect(x: 0, y: 0, width: 260, height: Tokens.Sidebar.rowHeight))
            let holder = NSView(frame: NSRect(x: 0, y: 0, width: 276, height: Tokens.Sidebar.rowHeight + 16))
            let window = NSWindow(contentRect: holder.frame, styleMask: [.borderless], backing: .buffered, defer: true)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = holder
            row.frame.origin = NSPoint(x: 8, y: 8)
            holder.addSubview(row)
            row.configure(tab: tab)
            #expect(row.givenButton.isHidden)
            control.began(.reading, on: tab, by: app)
            #expect(!row.givenButton.isHidden)
            #expect(row.givenButton.accessibilityLabel() == AIUseWords.glyphLabel)
            #expect((row.accessibilityValue() as? String)?.contains(AIUseWords.rowState) == true)
            row.layoutSubtreeIfNeeded()
            #expect(row.givenButton.frame.minX >= row.title.frame.minX)
            try save(holder, "row", dark: dark)
            control.ended(on: tab.id)
            control.finishActivity(tab.id)
            #expect(row.givenButton.isHidden)
            control.finishActivity(tab.id)
            #expect(row.givenButton.isHidden)
        }
    }

    /// A split's row: the pointer after the title of the page the app is in, clear of that page's × and still as the ×
    /// comes; in a tight part it's in the ×'s place, stepping aside for it and the ⌘ number, and the speaker never
    /// moves for it. A click on a page you gave takes that one back. None on a part that shows its icon alone.
    @Test(arguments: [false, true]) func eachPageOfASplitHasItsOwnPointer(partnerLeads: Bool) throws {
        let control = AgentControl.shared
        control.reset()
        defer { control.reset() }
        let space = Library.shared.spaces[0].id
        let tabs = ["Wikipedia", "Hacker News", "GitHub", "Documents"].map { Tab(url: URL(string: "https://example.com/"), title: $0, spaceID: space) }
        func row(_ count: Int, width: CGFloat) -> TabRowView {
            let row = TabRowView(frame: NSRect(x: 0, y: 0, width: width, height: Tokens.Sidebar.rowHeight))
            row.partnerLeads = partnerLeads
            row.configure(tab: tabs[0])
            row.configure(parts: tabs[1..<count].map { TabRowView.Part(page: $0) })
            row.layoutSubtreeIfNeeded()
            return row
        }
        func pointers(_ row: TabRowView) -> [IconButton] {
            row.layoutSubtreeIfNeeded()
            return row.subviews.compactMap { $0 as? IconButton }.filter { !$0.isHidden && $0.accessibilityLabel() == AIUseWords.glyphLabel }
        }
        func title(_ page: Tab, in row: TabRowView) throws -> Label {
            try #require(row.subviews.compactMap { $0 as? Label }.first { !$0.isHidden && $0.stringValue == page.displayTitle })
        }
        // 228 at the sidebar's usual width, 388 at its widest.
        let pair = row(2, width: 228), trio = row(3, width: 228), group = row(4, width: 388), tight = row(4, width: 300), narrow = row(4, width: 228)
        #expect(pointers(pair).isEmpty)
        tabs[1].debugShowSound(playing: true, muted: false)
        pair.layoutSubtreeIfNeeded()
        let speaker = pair.partnerAudioButton.frame
        tabs[1].debugShowSound(playing: false, muted: false)
        control.began(.reading, on: tabs[1], by: app)
        let pointer = try #require(pointers(pair).first), rest = pointer.frame
        #expect(pointers(pair).count == 1 && pair.givenButton.isHidden)
        #expect((pair.accessibilityValue() as? String)?.contains("Hacker News in use by an AI app") == true)
        // After its own title, which keeps a few letters, and before its part's ×.
        let end = TabRowView.splitParts(count: 2, end: pair.bounds.width)[partnerLeads ? 0 : 1].end
        let name = try title(tabs[1], in: pair)
        #expect(name.frame.width - Label.inset * 2 >= Tokens.Sidebar.splitTitleMin() && name.frame.maxX - Label.inset < rest.midX, "\(name.frame) \(rest)")
        #expect(rest.maxX <= end - TabRowView.buttonEdge - Tokens.Sidebar.rowButton, "\(rest) \(end)")
        pair.isHovered = true
        pair.debugPoint(atPart: 1)
        #expect(pointers(pair).first?.frame == rest && !pair.closeButton.isHidden && !pair.closeButton.frame.intersects(rest))
        pair.isHovered = false
        pair.debugPoint(atPart: nil)
        // Its page playing: the speaker where it is without the pointer, which is clear of it.
        tabs[1].debugShowSound(playing: true, muted: false)
        #expect(pointers(pair).count == 1 && !pair.partnerAudioButton.isHidden && pair.partnerAudioButton.frame == speaker)
        #expect(pointer.frame.minX >= speaker.maxX && pointer.frame.maxX <= end, "\(pointer.frame) \(speaker) \(end)")
        #expect(name.frame.width - Label.inset * 2 >= Tokens.Sidebar.splitTitleMin())
        tabs[1].debugShowSound(playing: false, muted: false)
        // Three pages, each part too tight for both: in the ×'s place, until the × is on that page.
        let middle = TabRowView.splitParts(count: 3, end: trio.bounds.width)[1]
        let tail = try #require(pointers(trio).first).frame, short = try title(tabs[1], in: trio)
        #expect(pointers(trio).count == 1 && tail.maxX <= middle.end && tail.minX > middle.end - TabRowView.buttonEdge - Tokens.Sidebar.rowButton)
        #expect(short.frame.width - Label.inset * 2 >= Tokens.Sidebar.splitTitleMin() && short.frame.maxX - Label.inset < tail.midX, "\(short.frame) \(tail)")
        trio.isHovered = true
        trio.debugPoint(atPart: 1)
        #expect(pointers(trio).isEmpty && !trio.closeButton.isHidden)
        trio.debugPoint(atPart: 0)
        #expect(pointers(trio).first?.frame == tail)
        trio.isHovered = false
        trio.debugPoint(atPart: nil)
        // A group of four, the last page's too, which gives way to the ⌘ number at the row's end.
        control.began(.reading, on: tabs[3], by: app)
        #expect(pointers(group).count == 2 && pointers(tight).count == 2 && pointers(pair).count == 1)
        tight.number = 1
        #expect(pointers(tight).count == 1)
        tight.number = nil
        #expect(pointers(tight).count == 2)
        // Its icons alone have none, and VoiceOver still says it.
        #expect(pointers(narrow).isEmpty)
        #expect((narrow.accessibilityValue() as? String)?.contains("Documents in use by an AI app") == true)
        // Stacked in the folded sidebar: on its page's line while the names show.
        pair.setFrameSize(NSSize(width: 228, height: TabRowView.iconOnlyHeight(side: Tokens.Sidebar.foldedTile, pages: 2)))
        pair.iconOnly = true
        #expect(pointers(pair).isEmpty)
        pair.stacksTitles = true
        #expect(pointers(pair).count == 1 && pointer.frame.midY > name.frame.minY && pointer.frame.midY < name.frame.maxY)
        // Given: a click takes back that page alone.
        #expect(control.give(tabs[0], isPrivate: false) && control.give(tabs[1], isPrivate: false))
        #expect(pointers(pair).count == 1 && !pair.givenButton.isHidden)
        let click = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                    context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
        pointer.onClick?(click)
        #expect(!control.isGiven(tabs[1].id) && control.isGiven(tabs[0].id))
        #expect(pointers(pair).isEmpty && pointer.isHidden && !pair.givenButton.isHidden)
    }

    /// Pressed with VoiceOver or the keyboard, which have no place in the row, each page's pointer picks its own page.
    /// With pictures of rows of two, three and four pages.
    @Test func aPressOnAPointerPicksItsPage() throws {
        let control = AgentControl.shared
        control.reset()
        defer { control.reset() }
        let space = Library.shared.spaces[0].id
        let tabs = ["Wikipedia", "Hacker News", "GitHub", "Documents"].map { Tab(url: URL(string: "https://example.com/"), title: $0, spaceID: space) }
        for tab in tabs { control.began(.reading, on: tab, by: app) }
        let height = Tokens.Sidebar.rowHeight, edge = Tokens.Space.x2
        for dark in [false, true] {
            let rows: [(count: Int, width: CGFloat)] = [(2, 228), (3, 228), (4, 388)]
            let holder = NSView(frame: NSRect(x: 0, y: 0, width: 388 + edge * 2, height: edge + (height + edge) * CGFloat(rows.count)))
            let window = NSWindow(contentRect: holder.frame, styleMask: [.borderless], backing: .buffered, defer: true)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = holder
            for (i, (count, width)) in rows.enumerated() {
                let row = TabRowView(frame: NSRect(x: edge, y: edge + (height + edge) * CGFloat(i), width: width, height: height))
                holder.addSubview(row)
                row.configure(tab: tabs[0])
                row.configure(parts: tabs[1..<count].map { TabRowView.Part(page: $0) })
                row.layoutSubtreeIfNeeded()
                var picked: [Int] = []
                row.onClick = { [weak row] event in
                    guard let row else { return }
                    picked.append(row.half(at: row.convert(event.locationInWindow, from: nil)))
                }
                let pointers = row.subviews.compactMap { $0 as? IconButton }.filter { !$0.isHidden && $0.accessibilityLabel() == AIUseWords.glyphLabel }
                for pointer in pointers.sorted(by: { $0.frame.minX < $1.frame.minX }) { #expect(pointer.accessibilityPerformPress()) }
                #expect(picked == Array(0..<count))
            }
            try save(holder, "row-splits", dark: dark)
        }
    }
}

/// Serves one page to every request.
nonisolated private final class PageServer: @unchecked Sendable {
    let listener: NWListener
    private let queue = DispatchQueue(label: "zigzag.tests.page-server")

    init(_ html: String) throws {
        listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { [queue] connection in
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { _, _, _, _ in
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
