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

    @Test func idleSpeakerSitsInCloseColumnAndFadesTitleBeforeIt() throws {
        let shortTab = Tab(url: nil, title: "Music", spaceID: UUID())
        shortTab.debugShowSound(playing: true, muted: false)
        let shortRow = row(shortTab)
        let closeSlot = expectedCloseFrame(in: shortRow)
        #expect(shortRow.closeButton.isHidden)
        #expect(!shortRow.audioButton.isHidden)
        #expect(shortRow.audioButton.frame == closeSlot)
        #expect(shortRow.title.layer?.mask == nil)
        #expect(hit(shortRow.audioButton, in: shortRow) === shortRow.audioButton)

        let longTab = Tab(url: nil, title: "A very long playing tab title that overflows past the trailing button", spaceID: UUID())
        longTab.debugShowSound(playing: true, muted: false)
        let longRow = row(longTab)
        #expect(longRow.closeButton.isHidden)
        #expect(longRow.audioButton.frame == closeSlot)
        let end = try #require(fadeEndX(of: longRow.title))
        #expect(abs(end - (longRow.audioButton.frame.minX - 2)) <= 0.5)
    }

    @Test func hoveredAndSelectedPutCloseInColumnAndSpeakerJustLeftOfIt() throws {
        let tab = Tab(url: nil, title: "A very long playing tab title that overflows past the trailing buttons", spaceID: UUID())
        tab.debugShowSound(playing: true, muted: false)
        let row = row(tab)
        let closeSlot = expectedCloseFrame(in: row)
        let restTitleFrame = row.title.frame

        // Hover: × takes its column, speaker sits just left of it, title doesn't shift and fades before speaker.
        row.isHovered = true
        row.layoutSubtreeIfNeeded()
        #expect(!row.closeButton.isHidden && !row.audioButton.isHidden)
        #expect(row.closeButton.frame == closeSlot)
        #expect(row.audioButton.frame.size == row.closeButton.frame.size)
        #expect(row.audioButton.frame.minY == row.closeButton.frame.minY)
        #expect(row.audioButton.frame.maxX == row.closeButton.frame.minX - 2)
        #expect(row.title.frame == restTitleFrame)
        let hoverFadeEnd = try #require(fadeEndX(of: row.title))
        #expect(abs(hoverFadeEnd - (row.audioButton.frame.minX - 2)) <= 0.5)
        #expect(hit(row.closeButton, in: row) === row.closeButton)
        #expect(hit(row.audioButton, in: row) === row.audioButton)

        var closed = 0
        row.onClose = { closed += 1 }
        try click(row.audioButton)
        #expect(tab.isMuted && closed == 0)
        try click(row.closeButton)
        #expect(closed == 1)

        // Touch on the speaker beside × never fires closeTouch.
        let speakerCenter = NSPoint(x: row.audioButton.frame.midX, y: row.audioButton.frame.midY)
        row.touchDown(at: speakerCenter)
        row.touchTapped(at: speakerCenter)
        #expect(closed == 1)

        // Selected (unhovered): × stays in its column, speaker sits just left of it, both clickable.
        row.isHovered = false
        row.isSelected = true
        row.layoutSubtreeIfNeeded()
        #expect(!row.closeButton.isHidden && !row.audioButton.isHidden)
        #expect(row.closeButton.frame == closeSlot)
        #expect(row.audioButton.frame.maxX == row.closeButton.frame.minX - 2)
        #expect(row.title.frame.maxX <= row.audioButton.frame.minX)
        let selectedFadeEnd = try #require(fadeEndX(of: row.title))
        #expect(abs(selectedFadeEnd - (row.audioButton.frame.minX - 2)) <= 0.5)
        #expect(hit(row.closeButton, in: row) === row.closeButton)
        #expect(hit(row.audioButton, in: row) === row.audioButton)
    }

    @Test(arguments: [false, true]) func pinnedTabSpeakerFollowsCloseColumnAndHover(away: Bool) throws {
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
        let closeSlot = expectedCloseFrame(in: row)

        // Idle (unselected and selected without hover): pinned tab keeps × hidden, speaker sits in ×'s place.
        for selected in [false, true] {
            row.isSelected = selected
            row.layoutSubtreeIfNeeded()
            #expect(row.closeButton.isHidden)
            #expect(row.audioButton.frame == closeSlot)
            let end = try #require(fadeEndX(of: row.title))
            #expect(abs(end - (row.audioButton.frame.minX - 2)) <= 0.5)
        }

        // Hover: × (Unload / Back to Pinned) takes the column, speaker sits just left of it, title stays put.
        let restTitle = row.title.frame
        row.isHovered = true
        row.layoutSubtreeIfNeeded()
        #expect(!row.closeButton.isHidden && !row.audioButton.isHidden)
        #expect(row.closeButton.frame == closeSlot)
        #expect(row.audioButton.frame.maxX == row.closeButton.frame.minX - 2)
        #expect(row.audioButton.frame.size == row.closeButton.frame.size)
        #expect(row.title.frame == restTitle)
        let hoverEnd = try #require(fadeEndX(of: row.title))
        #expect(abs(hoverEnd - (row.audioButton.frame.minX - 2)) <= 0.5)
        #expect(hit(row.closeButton, in: row) === row.closeButton)
        #expect(hit(row.audioButton, in: row) === row.audioButton)
    }

    @Test(arguments: [false, true]) func splitRowEachPagesSpeakerFollowsItsPartsCloseColumn(partnerLeads: Bool) throws {
        let a = Tab(url: nil, title: "A very long first page title that overflows", spaceID: UUID())
        let b = Tab(url: nil, title: "A very long second page title that overflows", spaceID: UUID())
        a.debugShowSound(playing: true, muted: false)
        b.debugShowSound(playing: true, muted: false)
        let row = TabRowView(frame: NSRect(x: 0, y: 0, width: 240, height: Tokens.Sidebar.rowHeight))
        row.partnerLeads = partnerLeads
        row.configure(tab: a)
        row.configure(parts: [TabRowView.Part(page: b)])
        row.layoutSubtreeIfNeeded()

        let side = Tokens.Sidebar.rowButton
        let edge = TabRowView.buttonEdge
        let y = (row.bounds.height - side) / 2
        let parts = TabRowView.splitParts(count: 2, end: row.bounds.width)
        let slot0 = NSRect(x: parts[0].end - edge - side, y: y, width: side, height: side)
        let slot1 = NSRect(x: parts[1].end - edge - side, y: y, width: side, height: side)
        let spatialSpeakers = partnerLeads ? [row.partnerAudioButton, row.audioButton] : [row.audioButton, row.partnerAudioButton]
        let spatialTitles: [Label] = partnerLeads ? [row.subviews.compactMap { $0 as? Label }.first { $0 !== row.title }!, row.title]
            : [row.title, row.subviews.compactMap { $0 as? Label }.first { $0 !== row.title }!]

        // Idle: each page's speaker sits in its own part's × place, and each title fades right before it.
        #expect(row.closeButton.isHidden)
        #expect(spatialSpeakers[0].frame == slot0)
        #expect(spatialSpeakers[1].frame == slot1)
        #expect(abs((try #require(fadeEndX(of: spatialTitles[0]))) - (slot0.minX - 2)) <= 0.5)
        #expect(abs((try #require(fadeEndX(of: spatialTitles[1]))) - (slot1.minX - 2)) <= 0.5)

        // Hover over spatial part 0: × takes slot0, part 0's speaker sits just left of ×; part 1's speaker stays at slot1.
        let logical0 = partnerLeads ? 1 : 0
        row.isHovered = true
        row.debugPoint(atPart: logical0)
        row.layoutSubtreeIfNeeded()
        #expect(!row.closeButton.isHidden)
        #expect(row.closeButton.frame == slot0)
        #expect(spatialSpeakers[0].frame == NSRect(x: slot0.minX - 2 - side, y: y, width: side, height: side))
        #expect(spatialSpeakers[1].frame == slot1)
        #expect(abs((try #require(fadeEndX(of: spatialTitles[0]))) - (spatialSpeakers[0].frame.minX - 2)) <= 0.5)
        #expect(hit(row.closeButton, in: row) === row.closeButton)
        #expect(hit(spatialSpeakers[0], in: row) === spatialSpeakers[0])
        #expect(hit(spatialSpeakers[1], in: row) === spatialSpeakers[1])

        // Selected and focused on logical part 1 (unhovered): × takes that part's column, its speaker sits just left of it.
        row.isHovered = false
        row.debugPoint(atPart: nil)
        row.isSelected = true
        row.focusedHalf = 1
        row.layoutSubtreeIfNeeded()
        let focusedSpatial = partnerLeads ? 0 : 1
        let otherSpatial = 1 - focusedSpatial
        let focusedSlot = focusedSpatial == 0 ? slot0 : slot1
        let otherSlot = otherSpatial == 0 ? slot0 : slot1
        #expect(!row.closeButton.isHidden)
        #expect(row.closeButton.frame == focusedSlot)
        #expect(spatialSpeakers[focusedSpatial].frame == NSRect(x: focusedSlot.minX - 2 - side, y: y, width: side, height: side))
        #expect(spatialSpeakers[otherSpatial].frame == otherSlot)
        #expect(hit(row.closeButton, in: row) === row.closeButton)
        #expect(hit(spatialSpeakers[focusedSpatial], in: row) === spatialSpeakers[focusedSpatial])
    }

    @Test func everySidebarSizeKeepsSpeakerSameSizeAndColumnAsClose() throws {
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
            let closeSlot = expectedCloseFrame(in: row)
            #expect(row.audioButton.frame == closeSlot, "idle mismatch at \(size) \(custom ?? 0)")
            row.isSelected = true
            row.layoutSubtreeIfNeeded()
            #expect(row.closeButton.frame == closeSlot, "selected close mismatch at \(size) \(custom ?? 0)")
            #expect(row.audioButton.frame == NSRect(x: closeSlot.minX - 2 - closeSlot.width, y: closeSlot.minY, width: closeSlot.width, height: closeSlot.height),
                    "selected speaker mismatch at \(size) \(custom ?? 0)")
        }
    }

    @Test func folderRowsAndSidebarOnRightAlignSpeakerWithCloseColumn() throws {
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
            topRow.layoutSubtreeIfNeeded()
            groupTabRow.layoutSubtreeIfNeeded()
            folderPinRow.layoutSubtreeIfNeeded()

            // Top tab is selected so its × defines the sidebar's × column in list coordinates.
            let closeColumn = topRow.convert(topRow.closeButton.frame, to: list)
            let groupSpeaker = groupTabRow.convert(groupTabRow.audioButton.frame, to: list)
            let folderSpeaker = folderPinRow.convert(folderPinRow.audioButton.frame, to: list)

            // Indented rows inside a tab group and inside a pinned folder put their idle speaker on the exact same × column.
            #expect(groupTabRow.frame.minX > topRow.frame.minX)
            #expect(folderPinRow.frame.minX > topRow.frame.minX)
            #expect(groupSpeaker.minX == closeColumn.minX)
            #expect(groupSpeaker.size == closeColumn.size)
            #expect(folderSpeaker.minX == closeColumn.minX)
            #expect(folderSpeaker.size == closeColumn.size)

            // Hovering the folder's pinned tab puts × on the column and shifts its speaker just left of ×.
            folderPinRow.isHovered = true
            folderPinRow.layoutSubtreeIfNeeded()
            let folderClose = folderPinRow.convert(folderPinRow.closeButton.frame, to: list)
            let folderSpeakerHover = folderPinRow.convert(folderPinRow.audioButton.frame, to: list)
            #expect(folderClose.minX == closeColumn.minX)
            #expect(folderSpeakerHover.maxX == folderClose.minX - 2)
            #expect(hit(folderPinRow.closeButton, in: folderPinRow) === folderPinRow.closeButton)
            #expect(hit(folderPinRow.audioButton, in: folderPinRow) === folderPinRow.audioButton)
        }
    }

    @Test func speakerLeavesRoomForCaptureDotWithoutOverlap() {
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
        #expect(row.audioButton.frame.maxX == row.closeButton.frame.minX - 2)
    }

    @Test func speakerWorksWithNestedChevronAndPinnedSplit() throws {
        // Parent tab with nested tabs playing sound: speaker takes ×'s place at rest, shifts left of × on hover/selection,
        // and the nested-tabs chevron stays clear to its left without overlap.
        let tab = Tab(url: nil, title: "Parent tab with a long title", spaceID: UUID())
        tab.debugShowSound(playing: true, muted: false)
        let row = row(tab)
        row.nestedTabs = .expanded
        row.layoutSubtreeIfNeeded()
        let closeSlot = expectedCloseFrame(in: row)
        let chevron = try #require(row.debugNestedButton)
        #expect(row.closeButton.isHidden)
        #expect(row.audioButton.frame == closeSlot)
        #expect(chevron.frame.maxX == row.audioButton.frame.minX - 2)
        #expect(row.title.frame.maxX <= chevron.frame.minX)

        row.isSelected = true
        row.layoutSubtreeIfNeeded()
        #expect(row.closeButton.frame == closeSlot)
        #expect(row.audioButton.frame.maxX == row.closeButton.frame.minX - 2)
        #expect(chevron.frame.maxX == row.audioButton.frame.minX - 2)
        #expect(hit(row.closeButton, in: row) === row.closeButton)
        #expect(hit(row.audioButton, in: row) === row.audioButton)
        #expect(hit(chevron, in: row) === chevron)

        // Pinned split row: unhovered keeps × hidden with each speaker in its part's × column; hover on a loaded part
        // puts × in that part's column and shifts only that part's speaker left of ×.
        let p0 = Tab(url: URL(string: "https://example.com/p0"), title: "Pinned Left Long Title", spaceID: UUID())
        let p1 = Tab(url: URL(string: "https://example.com/p1"), title: "Pinned Right Long Title", spaceID: UUID())
        p0.bookmarkID = UUID()
        p1.bookmarkID = UUID()
        _ = p0.ensureWebView()
        _ = p1.ensureWebView()
        p0.debugShowSound(playing: true, muted: false)
        p1.debugShowSound(playing: true, muted: false)
        let pinnedSplit = TabRowView(frame: NSRect(x: 0, y: 0, width: 240, height: Tokens.Sidebar.rowHeight))
        pinnedSplit.isBookmark = true
        pinnedSplit.configure(tab: p0)
        pinnedSplit.configure(parts: [TabRowView.Part(page: p1, name: "Pinned Right Long Title")])
        pinnedSplit.isSelected = true
        pinnedSplit.layoutSubtreeIfNeeded()

        let side = Tokens.Sidebar.rowButton, edge = TabRowView.buttonEdge, y = (pinnedSplit.bounds.height - side) / 2
        let parts = TabRowView.splitParts(count: 2, end: pinnedSplit.bounds.width)
        let slot0 = NSRect(x: parts[0].end - edge - side, y: y, width: side, height: side)
        let slot1 = NSRect(x: parts[1].end - edge - side, y: y, width: side, height: side)
        #expect(pinnedSplit.closeButton.isHidden)
        #expect(pinnedSplit.audioButton.frame == slot0)
        #expect(pinnedSplit.partnerAudioButton.frame == slot1)

        pinnedSplit.isHovered = true
        pinnedSplit.debugPoint(atPart: 1)
        pinnedSplit.layoutSubtreeIfNeeded()
        #expect(!pinnedSplit.closeButton.isHidden)
        #expect(pinnedSplit.closeButton.frame == slot1)
        #expect(pinnedSplit.partnerAudioButton.frame == NSRect(x: slot1.minX - 2 - side, y: y, width: side, height: side))
        #expect(pinnedSplit.audioButton.frame == slot0)
    }
}
