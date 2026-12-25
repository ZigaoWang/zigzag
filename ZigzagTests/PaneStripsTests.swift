import AppKit
import Testing
@testable import Zigzag

/// Show bars above split pages (#659): off, each split page's strip stays away until the pointer comes to its top.
@MainActor
@Suite(.serialized)
struct PaneStripsTests {
    private static let key = "ShowsPaneStrips"

    /// A split of two in a window off screen, so the real pointer is never at a page's top.
    private func inSplit(_ body: (BrowserWindowController, [PageCardView]) throws -> Void) throws {
        let saved = UserDefaults.standard.object(forKey: Self.key)
        defer {
            UserDefaults.standard.set(saved, forKey: Self.key)
            NotificationCenter.default.post(name: PaneStrips.changed, object: nil)
        }
        UserDefaults.standard.removeObject(forKey: Self.key)
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = ["A", "B"].enumerated().map { i, title in Tab(url: URL(string: "https://example.com/strips/\(i)")!, title: title, spaceID: space) }
        manager.adopt(tabs, in: space)
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        manager.makeSplit(tabs[0], with: tabs[1])
        manager.select(tabs[0])
        controller.root.layoutSubtreeIfNeeded()
        let cards = controller.root.paneCards.filter { $0.showsHeader && !$0.liftsHeader && !$0.isHidden }
        try #require(cards.count == 2)
        try body(controller, cards)
    }

    /// The tab overview's card of a split in a private window is dark, as the window is, on a Mac in light mode too.
    @Test func aPrivateSplitsCardInTheOverviewIsDark() throws {
        let manager = TabManager(spaceID: Library.shared.spaces[0].id, isPrivate: true)
        defer { manager.invalidate() }
        let first = manager.newTab(url: URL(string: "about:blank"), select: true)
        let second = manager.newTab(url: URL(string: "about:blank"), select: false)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        manager.makeSplit(first, with: second)
        controller.root.layoutSubtreeIfNeeded()
        let shape = try #require(manager.split(for: first)?.shape)
        let card = try #require(controller.root.restingPicture(of: first, split: ([first, second], shape), focused: first, order: [first, second]))
        let dark = SwipePageView.ground(nil, in: try #require(NSAppearance(named: .darkAqua)))
        #expect(card.panes.count == 2)
        for pane in card.panes { #expect(CALayer.sameColor(pane.ground, dark), "\(String(describing: pane.ground))") }
    }

    private func settle(_ controller: BrowserWindowController) {
        controller.root.layoutSubtreeIfNeeded()
        controller.root.paneCards.forEach { $0.layoutSubtreeIfNeeded() }
    }

    @Test func theBarsShowUntilTurnedOff() throws {
        try inSplit { controller, cards in
            #expect(PaneStrips.shown)
            for card in cards {
                #expect(!card.stripFloats)
                // The page starts under its strip, which is at full strength.
                #expect(abs(card.pageTop - card.band - PaneHeaderView.height) < 0.5)
                #expect(card.debugStripAlpha > 0.3)
            }

            PaneStrips.shown = false
            settle(controller)
            for card in cards {
                #expect(card.stripFloats)
                // The page takes the strip's room, and the strip is out of the card, unseen.
                #expect(abs(card.pageTop - card.band) < 0.5)
                #expect(card.debugStripAlpha == 0)
                #expect(card.debugStripFrame.minY >= card.bounds.height - card.band - 0.5)
                #expect(card.debugStripBacking.isHidden)
            }

            PaneStrips.shown = true
            settle(controller)
            for card in cards {
                #expect(!card.stripFloats)
                #expect(abs(card.pageTop - card.band - PaneHeaderView.height) < 0.5)
                #expect(card.debugStripAlpha > 0.3)
            }
        }
    }

    /// A site's question, a notice, the find bar and a toast all start under the strip.
    @Test func whatFloatsOverAPageStartsUnderItsStrip() throws {
        try inSplit { controller, cards in
            #expect(controller.promptTopRoom(for: nil) == PaneHeaderView.height)
            #expect(controller.findBarHeaderHeight == PaneHeaderView.height)
            let page = controller.root.cardFrame
            #expect(Toast.area(in: controller).minY - page.minY == PaneHeaderView.height)
            // Lifted into the bar above the page, it leaves the page's top free.
            cards.forEach { $0.liftsHeader = true }
            defer { cards.forEach { $0.liftsHeader = false } }
            #expect(controller.promptTopRoom(for: nil) == 0)
            #expect(controller.findBarHeaderHeight == 0)
        }
    }

    /// Pointed at, the strip comes over the page on a backing of its own; the page doesn't move.
    @Test func thePointerAtAPagesTopBringsItsBarOverThePage() throws {
        try inSplit { controller, cards in
            PaneStrips.shown = false
            settle(controller)
            let card = cards[0], other = cards[1]
            let pageTop = card.pageTop
            card.revealStrip(true, animated: false)
            settle(controller)
            #expect(card.debugStripRevealed)
            #expect(card.debugStripAlpha > 0.3)
            #expect(abs(card.debugStripFrame.maxY - (card.bounds.height - card.band)) < 0.5)
            #expect(!card.debugStripBacking.isHidden)
            #expect(card.debugStripBacking.frame == card.debugStripFrame)
            // Over the page, not pushing it down.
            #expect(card.pageTop == pageTop)
            // The other page's strip stays away.
            #expect(!other.debugStripRevealed && other.debugStripAlpha == 0)
            // The pointer gone and the strip not in use: it goes.
            #expect(card.debugHideStripIfIdle())
            settle(controller)
            #expect(!card.debugStripRevealed && card.debugStripAlpha == 0)
        }
    }

    /// Editing its address keeps the strip there; done, it can go.
    @Test func aBarInUseStays() throws {
        try inSplit { controller, cards in
            PaneStrips.shown = false
            settle(controller)
            let card = cards[1]
            let tab = try #require(card.header.tab)
            card.revealStrip(true, animated: false)
            controller.editAddress(of: tab, from: card.header.address)
            #expect(controller.commandBar.isVisible)
            #expect(!card.debugHideStripIfIdle())
            #expect(card.debugStripRevealed)
            controller.commandBar.dismiss(restoringFocus: false)
            #expect(card.debugHideStripIfIdle())
        }
    }

    /// ⌘L still edits the address in a split with the bars away.
    @Test func openLocationStillEditsTheAddress() throws {
        try inSplit { controller, _ in
            PaneStrips.shown = false
            settle(controller)
            controller.openLocation(nil)
            #expect(controller.commandBar.isVisible)
            #expect(controller.commandBar.mode == .editCurrent)
            controller.commandBar.dismiss(restoringFocus: false)
        }
    }

    /// With no bar and the sidebar hidden, or folded to its icons, ⌘L edits the address in the strip of the pane you're
    /// in, which comes out for it and goes once the bar closes (#733).
    @Test(arguments: [false, true]) func openLocationWithNoOtherAddressEditsThePanesStrip(folded: Bool) throws {
        let place = BrowserRootView.addressBarPlace
        defer { BrowserRootView.addressBarPlace = place }
        try inSplit { controller, cards in
            BrowserRootView.addressBarPlace = .off
            controller.placeAddress()
            PaneStrips.shown = false
            if folded { controller.root.setSidebarForm(.folded, animated: false) } else { controller.root.setSidebarVisible(false, animated: false) }
            settle(controller)
            let card = try #require(cards.first { $0.isFocusedPane })
            controller.openLocation(nil)
            #expect(controller.commandBar.mode == .editCurrent)
            #expect(controller.commandBar.editingAnchor === card.header.address)
            #expect(card.debugStripRevealed)
            controller.commandBar.dismiss(restoringFocus: false)
            #expect(card.debugHideStripIfIdle())
        }
    }

    /// Unsplit, a page has no strip to keep away.
    /// The strip that comes over the page comes over all of it: Reader and Settings too, on its own backing.
    @Test func theBarComesOverReaderAndSettings() throws {
        try inSplit { controller, cards in
            func order(_ view: NSView, in card: PageCardView) -> Int? { card.header.superview?.subviews.firstIndex(of: view) }
            let shown = try #require(controller.tabManager.selectedTab)
            let settings = try #require(controller.tabManager.panes(of: shown).last)
            settings.ensureWebView()
            settings.debugShow(SettingsPage.url)
            controller.root.layoutSubtreeIfNeeded()
            let view = try #require(settings.settingsView), pane = try #require(cards.first { $0.webView === settings.webView })
            #expect(view.isDescendant(of: pane) && view.superview !== pane.header.superview)

            let article = NSView(), reader = try #require(cards.first { $0 !== pane })
            PaneStrips.shown = false
            settle(controller)
            reader.setOverlay(article)
            #expect(view.superview === pane.header.superview && abs(view.frame.height - pane.bounds.height + pane.band) < 0.5)
            for (card, page) in [(pane, view as NSView), (reader, article)] {
                let at = try #require(order(page, in: card))
                #expect(at < (order(card.debugStripBacking, in: card) ?? -1) && at < (order(card.header, in: card) ?? -1))
            }
            PaneStrips.shown = true
            settle(controller)
            #expect(view.superview !== pane.header.superview && view.isDescendant(of: pane))
            reader.setOverlay(nil)
        }
    }

    @Test func aSinglePageHasNothingFloating() throws {
        try inSplit { controller, cards in
            PaneStrips.shown = false
            settle(controller)
            let tabs = cards.compactMap(\.header.tab)
            controller.tabManager.unsplit(tabs[0])
            settle(controller)
            #expect(!controller.root.card.stripFloats)
        }
    }

    /// Pictured light and dark, away and pointed at: away, the page's top row is the page's alone; pointed at, the
    /// strip's buttons are on a backing of the page's color, the strip's full height.
    @Test func picturedAwayAndPointedAt() throws {
        let shots = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
        try FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        for dark in [false, true] {
            try inSplit { controller, cards in
                controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                PaneStrips.shown = false
                settle(controller)
                let card = cards[0]
                @MainActor func picture(_ name: String) throws -> NSBitmapImageRep {
                    settle(controller)
                    let rep = try #require(card.bitmapImageRepForCachingDisplay(in: card.bounds))
                    card.cacheDisplay(in: card.bounds, to: rep)
                    let png = try #require(rep.representation(using: .png, properties: [:]))
                    try png.write(to: shots.appendingPathComponent("pane-strip-\(name)-\(dark ? "dark" : "light").png"))
                    return rep
                }
                /// Distinct colors along the strip's middle row (the card's own coordinates are bottom-up; the bitmap's top-down).
                @MainActor func colors(_ rep: NSBitmapImageRep) -> Int {
                    let scale = CGFloat(rep.pixelsHigh) / card.bounds.height
                    let y = Int((card.band + PaneHeaderView.height / 2) * scale)
                    var seen = Set<String>()
                    for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
                        guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                        seen.insert("\(Int(c.redComponent * 32))-\(Int(c.greenComponent * 32))-\(Int(c.blueComponent * 32))")
                    }
                    return seen.count
                }
                let away = try picture("away")
                card.revealStrip(true, animated: false)
                let shown = try picture("shown")
                // Away: one ground across; pointed at: the buttons' and address's ink on it.
                #expect(colors(away) <= 2, "away row has \(colors(away)) colors")
                #expect(colors(shown) > colors(away) + 2, "shown row has \(colors(shown)) colors")
                // The strip's full height on the card's top, from the band.
                #expect(abs(card.debugStripFrame.height - PaneHeaderView.height) < 0.5)
                #expect(abs(card.debugStripFrame.maxY - (card.bounds.height - card.band)) < 0.5)
            }
        }
    }
}
