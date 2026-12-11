import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// Muting a tab changes only its sound, never its camera, microphone or screen capture, and what the tab says is
/// what WebKit says.
struct TabMuteTests {
    // WebKit's _WKMediaMutedState: sound, capture devices, screen capture.
    private let sound = 1, devices = 2, screen = 4

    @Test func mutingKeepsTheCaptureFlags() {
        #expect(WKWebView.mutedFlags(0, audioMuted: true) == sound)
        #expect(WKWebView.mutedFlags(devices, audioMuted: true) == sound | devices)
        #expect(WKWebView.mutedFlags(devices | screen, audioMuted: true) == sound | devices | screen)
    }

    @Test func unmutingLeavesAMutedMicrophoneMuted() {
        #expect(WKWebView.mutedFlags(sound | devices, audioMuted: false) == devices)
        #expect(WKWebView.mutedFlags(sound, audioMuted: false) == 0)
        #expect(WKWebView.mutedFlags(screen, audioMuted: false) == screen)
    }

    @Test func onlyTheSoundFlagCountsAsMuted() {
        #expect(WKWebView.isAudioMuted(sound))
        #expect(WKWebView.isAudioMuted(sound | devices))
        #expect(!WKWebView.isAudioMuted(devices | screen))
        #expect(!WKWebView.isAudioMuted(0))
    }

    @MainActor @Test func aPageMutesAndUnmutesInWebKit() throws {
        let webView = WKWebView(frame: .zero)
        try #require(webView.pageMutedState != nil)
        #expect(webView.setPageAudioMuted(true) == true)
        #expect(webView.pageMutedState.map(WKWebView.isAudioMuted) == true)
        #expect(webView.setPageAudioMuted(false) == false)
        #expect(webView.pageMutedState.map(WKWebView.isAudioMuted) == false)
    }

    /// Tests never play a sound on the owner's Mac: WebKit keeps every page muted, whatever Zigzag asks.
    @MainActor @Test func theTestHostKeepsEveryPageMutedInWebKit() throws {
        try #require(TestHostSound.isInstalled)
        let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        #expect(TestHostSound.webKitMutedState(of: webView).map(WKWebView.isAudioMuted) == true)
        #expect(webView.pageMutedState.map(WKWebView.isAudioMuted) == false)
        #expect(webView.setPageAudioMuted(true) == true)
        #expect(webView.setPageAudioMuted(false) == false)
        #expect(TestHostSound.webKitMutedState(of: webView).map(WKWebView.isAudioMuted) == true)
    }
}

/// The speaker after a page's title in its sidebar row: shown while it plays or is muted, and a click on it mutes or
/// unmutes that page, in a split the page whose speaker it is.
@MainActor struct RowSpeakerTests {
    private func click(_ button: IconButton) throws {
        let event = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        button.onClick?(event)
    }

    private func row(_ tab: Tab, partner: Tab? = nil) -> TabRowView {
        let row = TabRowView(frame: NSRect(x: 0, y: 0, width: 240, height: Tokens.Sidebar.rowHeight))
        row.configure(tab: tab)
        row.configure(parts: [partner].compactMap { $0.map { TabRowView.Part(page: $0) } })
        row.layoutSubtreeIfNeeded()
        return row
    }

    @Test func theSpeakerMutesAndUnmutesItsPage() throws {
        let tab = Tab(url: nil, title: "Playing", spaceID: UUID())
        let row = row(tab)
        #expect(row.audioButton.isHidden)
        tab.debugShowSound(playing: true, muted: false)
        row.layoutSubtreeIfNeeded()
        #expect(!row.audioButton.isHidden)
        #expect(row.audioButton.frame.minX > row.title.frame.minX)
        try click(row.audioButton)
        #expect(tab.isMuted)
        #expect(!row.audioButton.isHidden)
        try click(row.audioButton)
        #expect(!tab.isMuted)
    }

    @Test func inASplitEachSpeakerIsItsOwnPages() throws {
        let left = Tab(url: nil, title: "Left", spaceID: UUID()), right = Tab(url: nil, title: "Right", spaceID: UUID())
        let row = row(left, partner: right)
        right.debugShowSound(playing: true, muted: false)
        row.layoutSubtreeIfNeeded()
        #expect(row.audioButton.isHidden)
        #expect(!row.partnerAudioButton.isHidden)
        #expect(row.partnerAudioButton.frame.minX > row.bounds.midX)
        try click(row.partnerAudioButton)
        #expect(right.isMuted && !left.isMuted)
        try click(row.partnerAudioButton)
        #expect(!right.isMuted)
    }

    /// Where a faded label's tail finishes fading to clear, in its superview's coordinates; nil when no fade mask is set.
    private func fadeEndX(of label: Label) -> CGFloat? {
        guard let mask = label.layer?.mask as? CAGradientLayer,
              let locations = mask.locations, locations.count >= 3 else { return nil }
        return label.frame.minX + CGFloat(locations[2].doubleValue) * label.bounds.width
    }

    private func hit(_ view: NSView, in row: TabRowView) -> NSView? {
        let point = NSPoint(x: view.frame.midX, y: view.frame.midY)
        return row.hitTest(row.convert(point, to: row.superview))
    }

    private func expectedCloseFrame(in row: TabRowView) -> NSRect {
        let side = Tokens.Sidebar.rowButton
        return NSRect(x: row.bounds.width - TabRowView.buttonEdge - side, y: (row.bounds.height - side) / 2, width: side, height: side)
    }

    /// The speaker's fixed place: one button gap before the × column.
    private func speakerSlot(before close: NSRect) -> NSRect {
        close.offsetBy(dx: -(close.width + 2), dy: 0)
    }

    @Test(arguments: ["Music", "A very long playing tab title that overflows past the trailing button"])
    func theSpeakerStaysOneSlotBeforeTheCloseInEveryState(title: String) throws {
        let tab = Tab(url: nil, title: title, spaceID: UUID())
        tab.debugShowSound(playing: true, muted: false)
        let row = row(tab)
        let closeSlot = expectedCloseFrame(in: row), slot = speakerSlot(before: closeSlot)
        let restTitle = row.title.frame, restFade = fadeEndX(of: row.title)
        #expect(row.closeButton.isHidden && !row.audioButton.isHidden)
        #expect(row.audioButton.frame == slot)
        #expect(restTitle.maxX == slot.minX)
        // A long title fades right before the speaker, as one does before the × on the tab you're on.
        if title.count > 10 { #expect(abs(try #require(restFade) - (slot.minX - Label.inset)) <= 0.5) } else { #expect(restFade == nil) }

        for (hovered, selected) in [(true, false), (false, true)] {
            row.isHovered = hovered
            row.isSelected = selected
            row.layoutSubtreeIfNeeded()
            #expect(!row.closeButton.isHidden)
            #expect(row.closeButton.frame == closeSlot)
            #expect(row.audioButton.frame == slot)
            #expect(row.title.frame == restTitle)
            #expect(fadeEndX(of: row.title) == restFade)
            #expect(hit(row.closeButton, in: row) === row.closeButton)
            #expect(hit(row.audioButton, in: row) === row.audioButton)
        }

        var closed = 0
        row.onClose = { closed += 1 }
        try click(row.audioButton)
        #expect(tab.isMuted && closed == 0)
        #expect(row.audioButton.frame == slot)
        try click(row.closeButton)
        #expect(closed == 1)
        // A finger on the speaker beside the × never closes the tab.
        let speakerCenter = row.convert(NSPoint(x: row.audioButton.frame.midX, y: row.audioButton.frame.midY), to: nil)
        row.touchDown(at: speakerCenter)
        row.touchTapped(at: speakerCenter)
        #expect(closed == 1)
    }

    @Test func theSpeakerIsDrawnAsTheCloseIs() {
        let tab = Tab(url: nil, title: "Music", spaceID: UUID())
        tab.debugShowSound(playing: true, muted: false)
        let row = row(tab)
        #expect(row.audioButton.frame.size == row.closeButton.frame.size)
        #expect(row.audioButton.frame.midY == row.closeButton.frame.midY)
        #expect(row.audioButton.tint == row.closeButton.tint)
    }

    @Test(arguments: [false, true]) func aPinnedTabsSpeakerStaysPut(away: Bool) throws {
        let tab = Tab(url: URL(string: "https://example.com/watch"), title: "A very long pinned tab title that overflows past the speaker", spaceID: UUID())
        tab.debugShowSound(playing: true, muted: false)
        _ = tab.ensureWebView()
        let row = TabRowView(frame: NSRect(x: 0, y: 0, width: 240, height: Tokens.Sidebar.rowHeight))
        row.isBookmark = true
        if away {
            row.pinName = "Pinned"
            row.isAway = true
        }
        row.configure(tab: tab)
        row.layoutSubtreeIfNeeded()
        let closeSlot = expectedCloseFrame(in: row), slot = speakerSlot(before: closeSlot)
        let restTitle = row.title.frame
        for (hovered, selected) in [(false, false), (false, true), (true, false), (true, true)] {
            row.isHovered = hovered
            row.isSelected = selected
            row.layoutSubtreeIfNeeded()
            #expect(row.audioButton.frame == slot)
            #expect(row.title.frame == restTitle)
            #expect(abs(try #require(fadeEndX(of: row.title)) - (slot.minX - Label.inset)) <= 0.5)
            if !row.closeButton.isHidden { #expect(row.closeButton.frame == closeSlot) }
        }
    }

    @Test(arguments: [false, true]) func eachPartOfASplitKeepsItsSpeakerBeforeItsClose(partnerLeads: Bool) throws {
        let a = Tab(url: nil, title: "A very long first page title that overflows", spaceID: UUID())
        let b = Tab(url: nil, title: "A very long second page title that overflows", spaceID: UUID())
        a.debugShowSound(playing: true, muted: false)
        b.debugShowSound(playing: true, muted: false)
        let row = TabRowView(frame: NSRect(x: 0, y: 0, width: 240, height: Tokens.Sidebar.rowHeight))
        row.partnerLeads = partnerLeads
        row.configure(tab: a)
        row.configure(parts: [TabRowView.Part(page: b)])
        row.layoutSubtreeIfNeeded()

        let side = Tokens.Sidebar.rowButton, edge = TabRowView.buttonEdge, y = (row.bounds.height - side) / 2
        let parts = TabRowView.splitParts(count: 2, end: row.bounds.width)
        let closes = parts.map { NSRect(x: $0.end - edge - side, y: y, width: side, height: side) }
        let slots = closes.map { speakerSlot(before: $0) }
        let speakers = partnerLeads ? [row.partnerAudioButton, row.audioButton] : [row.audioButton, row.partnerAudioButton]
        let other = try #require(row.subviews.compactMap { $0 as? Label }.first { $0 !== row.title })
        let titles: [Label] = partnerLeads ? [other, row.title] : [row.title, other]
        let restTitles = titles.map(\.frame)

        func check() throws {
            for i in 0..<2 {
                #expect(speakers[i].frame == slots[i])
                #expect(titles[i].frame == restTitles[i])
                #expect(abs(try #require(fadeEndX(of: titles[i])) - (slots[i].minX - Label.inset)) <= 0.5)
            }
        }
        #expect(row.closeButton.isHidden)
        try check()

        row.isHovered = true
        row.debugPoint(atPart: partnerLeads ? 1 : 0)
        row.layoutSubtreeIfNeeded()
        #expect(row.closeButton.frame == closes[0])
        try check()
        #expect(hit(row.closeButton, in: row) === row.closeButton)
        #expect(hit(speakers[0], in: row) === speakers[0])

        row.isHovered = false
        row.debugPoint(atPart: nil)
        row.isSelected = true
        row.focusedHalf = 1
        row.layoutSubtreeIfNeeded()
        #expect(row.closeButton.frame == closes[partnerLeads ? 0 : 1])
        try check()
    }

    @Test func everySidebarSizeKeepsTheSpeakerOneSlotBeforeTheClose() throws {
        let wasSize = Tokens.Sidebar.size
        let wasScale = Tokens.Sidebar.customScale
        let wasKept = UserDefaults.standard.object(forKey: "SidebarSizePercent")
        defer {
            Tokens.Sidebar.size = wasSize
            Tokens.Sidebar.customScale = wasScale
            UserDefaults.standard.set(wasKept, forKey: "SidebarSizePercent")
        }
        let cases: [(Tokens.Sidebar.Size, CGFloat?)] = [(.small, nil), (.medium, nil), (.large, nil), (.custom, 0.8), (.custom, 1.5)]
        for (size, custom) in cases {
            Tokens.Sidebar.size = size
            if let custom { Tokens.Sidebar.customScale = custom }
            let tab = Tab(url: nil, title: "A very long playing tab title at this sidebar size", spaceID: UUID())
            tab.debugShowSound(playing: true, muted: false)
            let row = TabRowView(frame: NSRect(x: 0, y: 0, width: 240, height: Tokens.Sidebar.rowHeight))
            row.configure(tab: tab)
            row.layoutSubtreeIfNeeded()
            let closeSlot = expectedCloseFrame(in: row), slot = speakerSlot(before: closeSlot)
            #expect(row.audioButton.frame == slot, "rest at \(size) \(custom ?? 0)")
            row.isSelected = true
            row.layoutSubtreeIfNeeded()
            #expect(row.closeButton.frame == closeSlot, "selected × at \(size) \(custom ?? 0)")
            #expect(row.audioButton.frame == slot, "selected speaker at \(size) \(custom ?? 0)")
        }
    }

    @Test func folderRowsAndSidebarOnRightKeepTheSpeakerOnOneColumn() throws {
        let wasOnRight = BrowserRootView.sidebarOnRight
        let before = Library.shared.snapshot
        defer {
            BrowserRootView.sidebarOnRight = wasOnRight
            Library.shared.restore(before)
        }

        for onRight in [false, true] {
            Library.shared.restore(before)
            BrowserRootView.sidebarOnRight = onRight
            let space = Library.shared.spaces[0].id
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }

            let topTab = Tab(url: URL(string: "https://example.com/top")!, title: "Top Tab", spaceID: space)
            let playingTab = Tab(url: URL(string: "https://example.com/group")!, title: "Playing In Group With A Long Title", spaceID: space)
            playingTab.debugShowSound(playing: true, muted: false)
            manager.adopt([topTab, playingTab], in: space)
            _ = manager.makeGroup(with: [playingTab], name: "Audio Group")

            let bookmark = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/audio")!, title: "Playing In Folder With A Long Title", to: space))
            _ = try #require(Library.shared.addFolder(named: "Audio Folder", with: [bookmark.id], in: space))
            manager.openBookmark(bookmark)
            let pinnedTab = try #require(manager.bookmarkTab(for: bookmark.id))
            _ = pinnedTab.ensureWebView()
            pinnedTab.debugShowSound(playing: true, muted: false)
            manager.select(topTab)

            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
            defer { controller.window?.close() }
            let list = controller.sidebar.list
            controller.root.layoutSubtreeIfNeeded()
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()

            let topRow = try #require(list.row(for: topTab) as? TabRowView)
            let groupTabRow = try #require(list.row(for: playingTab) as? TabRowView)
            let folderPinRow = try #require(list.row(forBookmark: bookmark.id) as? TabRowView)
            for row in [topRow, groupTabRow, folderPinRow] { row.layoutSubtreeIfNeeded() }

            // The tab you're on shows its ×, which sets the column.
            let closeColumn = topRow.convert(topRow.closeButton.frame, to: list)
            let slot = speakerSlot(before: closeColumn)
            #expect(groupTabRow.frame.minX > topRow.frame.minX)
            #expect(folderPinRow.frame.minX > topRow.frame.minX)
            // Rows sit at different heights, so only x and size count.
            func same(_ a: NSRect, _ b: NSRect) -> Bool { a.minX == b.minX && a.size == b.size }
            #expect(same(groupTabRow.convert(groupTabRow.audioButton.frame, to: list), slot))
            #expect(same(folderPinRow.convert(folderPinRow.audioButton.frame, to: list), slot))

            folderPinRow.isHovered = true
            folderPinRow.layoutSubtreeIfNeeded()
            #expect(same(folderPinRow.convert(folderPinRow.closeButton.frame, to: list), closeColumn))
            #expect(same(folderPinRow.convert(folderPinRow.audioButton.frame, to: list), slot))
            #expect(hit(folderPinRow.closeButton, in: folderPinRow) === folderPinRow.closeButton)
            #expect(hit(folderPinRow.audioButton, in: folderPinRow) === folderPinRow.audioButton)
        }
    }

    @Test func theCaptureDotStaysClearOfTheSpeaker() {
        let tab = Tab(url: nil, title: "A very long call tab title that runs all the way across the row", spaceID: UUID())
        tab.debugShowSound(playing: true, muted: false)
        tab.debugShowCapture(camera: .active)
        let row = row(tab)
        let dot = row.subviews.compactMap { $0 as? ColorView }.first { !$0.isHidden && $0.frame.size == NSSize(width: TabRowView.captureSide, height: TabRowView.captureSide) }
        #expect(dot != nil)
        #expect((dot?.frame.maxX ?? .infinity) < row.audioButton.frame.minX)
        row.isSelected = true
        row.layoutSubtreeIfNeeded()
        #expect((dot?.frame.maxX ?? .infinity) < row.audioButton.frame.minX)
    }

    @Test func anUnreadPlayingTabKeepsItsDotInTheClosesPlace() {
        let tab = Tab(url: nil, title: "Unread and playing", spaceID: UUID())
        tab.debugShowSound(playing: true, muted: false)
        let row = row(tab)
        row.isUnread = true
        row.layoutSubtreeIfNeeded()
        let closeSlot = expectedCloseFrame(in: row)
        let dot = row.subviews.compactMap { $0 as? ColorView }.first { !$0.isHidden && abs($0.frame.midX - closeSlot.midX) <= 0.5 }
        #expect(dot != nil)
        #expect(row.audioButton.frame == speakerSlot(before: closeSlot))
    }

    @Test func theNestedChevronSitsBeforeTheSpeaker() throws {
        let tab = Tab(url: nil, title: "Parent tab with a long title", spaceID: UUID())
        tab.debugShowSound(playing: true, muted: false)
        let row = row(tab)
        row.nestedTabs = .expanded
        row.layoutSubtreeIfNeeded()
        let closeSlot = expectedCloseFrame(in: row), slot = speakerSlot(before: closeSlot)
        let chevron = try #require(row.debugNestedButton)
        #expect(row.audioButton.frame == slot)
        #expect(chevron.frame.maxX == slot.minX - 2)
        #expect(row.title.frame.maxX <= chevron.frame.minX)
        row.isSelected = true
        row.layoutSubtreeIfNeeded()
        #expect(row.closeButton.frame == closeSlot)
        #expect(row.audioButton.frame == slot)
        #expect(chevron.frame.maxX == slot.minX - 2)
        #expect(hit(chevron, in: row) === chevron)
    }
}
