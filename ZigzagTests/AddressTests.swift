import AppKit
import Testing
@testable import Zigzag

/// What the address bar treats as a place to go, and what it searches for.
@MainActor
struct AddressTests {
    @Test func addresses() {
        #expect(CommandRanker.url(from: "example.com")?.absoluteString == "https://example.com")
        #expect(CommandRanker.url(from: "example.com?q=1")?.absoluteString == "https://example.com?q=1")
        #expect(CommandRanker.url(from: "example.com#top")?.absoluteString == "https://example.com#top")
        #expect(CommandRanker.url(from: "readme.md")?.absoluteString == "https://readme.md")
        #expect(CommandRanker.url(from: "localhost:3000")?.absoluteString == "http://localhost:3000")
        #expect(CommandRanker.url(from: "192.168.1.1/admin")?.absoluteString == "http://192.168.1.1/admin")
        #expect(CommandRanker.url(from: "printer.local")?.absoluteString == "http://printer.local")
        #expect(CommandRanker.url(from: "youtube.com/@mkbhd")?.absoluteString == "https://youtube.com/@mkbhd")
    }

    /// Selected text that's an address gets Open in the context menu (#234); surrounding punctuation is trimmed.
    @Test func selectedTextThatIsAnAddress() {
        #expect(CommandRanker.destination(fromSelection: " example.com ")?.url.absoluteString == "https://example.com")
        #expect(CommandRanker.destination(fromSelection: "(github.com/ZigaoWang/zigzag).")?.url.absoluteString == "https://github.com/ZigaoWang/zigzag")
        #expect(CommandRanker.destination(fromSelection: "“https://example.com/a?b=1”")?.url.absoluteString == "https://example.com/a?b=1")
        // Balanced parentheses stay in the address.
        let planet = "https://en.wikipedia.org/wiki/Mercury_(planet)"
        #expect(CommandRanker.destination(fromSelection: planet)?.url.absoluteString == planet)
        #expect(CommandRanker.destination(fromSelection: "(\(planet)).")?.url.absoluteString == planet)
        #expect(CommandRanker.destination(fromSelection: "\(planet),")?.url.absoluteString == planet)
        #expect(CommandRanker.destination(fromSelection: "example.com/a)")?.url.absoluteString == "https://example.com/a")
        #expect(CommandRanker.destination(fromSelection: "(example.com/a")?.url.absoluteString == "https://example.com/a")
        #expect(CommandRanker.destination(fromSelection: "localhost:3000")?.url.absoluteString == "http://localhost:3000")
        #expect(CommandRanker.destination(fromSelection: "node.js") == nil)
        #expect(CommandRanker.destination(fromSelection: "go to example.com") == nil)
        #expect(CommandRanker.destination(fromSelection: "example.com\nexample.org") == nil)
        #expect(CommandRanker.destination(fromSelection: "name@example.com") == nil)
        #expect(CommandRanker.destination(fromSelection: "file:///etc/hosts") == nil)
        #expect(CommandRanker.destination(fromSelection: "about:blank") == nil)
        #expect(CommandRanker.destination(fromSelection: "") == nil)
    }

    /// Schemeless addresses use https, then http once if https fails.
    @Test func anAddressWithoutASchemeFallsBackToHTTP() {
        let typed = CommandRanker.destination(from: "localtest.me:3600/x?y=1#z")
        #expect(typed?.url.absoluteString == "https://localtest.me:3600/x?y=1#z")
        #expect(typed?.httpFallback == true)
        #expect(CommandRanker.destination(from: " example.com ")?.httpFallback == true)
        #expect(CommandRanker.destination(fromSelection: "(example.com).")?.httpFallback == true)
        // An explicit scheme, or an address already on http, has no fallback.
        for text in ["https://example.com", "http://example.com", "localhost:3000", "192.168.1.1", "printer.local", "app.test",
                     "file:///etc/hosts", "about:blank"] {
            #expect(CommandRanker.destination(from: text)?.httpFallback == false, "\(text)")
        }
        #expect(CommandRanker.destination(from: "node.js") == nil)
        #expect(CommandRanker.destination(from: "go to example.com") == nil)
    }

    /// A full address may have spaces past its site: they're encoded and the search is one row down. Words after a site,
    /// several links and several lines are searched.
    @Test func aFullAddressMayHaveSpacesInIt() {
        let plan = "https://files.example.com/Shared Documents/Plan.pdf"
        for (text, address) in [
            (plan, "https://files.example.com/Shared%20Documents/Plan.pdf"),
            ("file:///Users/me/My File.pdf", "file:///Users/me/My%20File.pdf"),
            ("https://example.com?q=two words", "https://example.com?q=two%20words"),
            // Encoded in part already, or not at all.
            ("https://example.com/caf%C3%A9 menu.pdf", "https://example.com/caf%C3%A9%20menu.pdf"),
            ("https://example.com/Our Café.pdf", "https://example.com/Our%20Caf%C3%A9.pdf"),
            ("https://example.com/caf%C3%A9 menü.pdf", "https://example.com/caf%C3%A9%20men%C3%BC.pdf"),
            ("https://example.com/a%20b [1] 100%.pdf#b c#d", "https://example.com/a%20b%20%5B1%5D%20100%25.pdf#b%20c%23d")
        ] {
            let destination = CommandRanker.destination(from: text)
            #expect(destination?.url.absoluteString == address && destination?.mayBeWords == true, "\(text)")
            #expect(CommandRanker.destination(fromSelection: text) == nil, "\(text)")
        }
        for text in ["https://example.com is down", "https://example.com/ is down", "https://example.com/a https://example.com/b",
                     "https://example.com/a b\nc", "see https://example.com/a b", "example.com/a b", "about:blank b"] {
            #expect(CommandRanker.destination(from: text) == nil, "\(text)")
        }
        #expect(SuggestionFetcher.url(for: plan, engine: .duckDuckGo, isOn: true) == nil)
    }

    /// A server's short name opens over http with a port or a slash right after it, the search one row down; a word, a
    /// ratio or a time is searched.
    @Test func aServersShortNameTakesAPortOrASlash() {
        for text in ["nas:5000", "raspberrypi:3000/admin?tab=1", "my-nas2:80", "router/"] {
            #expect(CommandRanker.destination(from: text) == CommandRanker.Destination(url: URL(string: "http://" + text)!, mayBeWords: true), "\(text)")
            #expect(CommandRanker.destination(fromSelection: text) == nil, "\(text)")
        }
        for text in ["nas", "nas:", "nas:0", "nas:65536", "and/or", "tcp/ip", "router//", "16:9", "10:30", "john:3:16", "python:3.11", "std::vector",
                     "-v:3", "me@nas:5000"] {
            #expect(CommandRanker.destination(from: text) == nil, "\(text)")
        }
        func rows(_ text: String) -> [CommandResult.Kind] {
            CommandRanker.results(for: text, manager: nil, profile: Profiles.shared.default, suggestions: [], history: [],
                                  editingCurrent: false, historyOnly: false).map(\.kind)
        }
        #expect(Array(rows("nas:5000").prefix(2)) == [.open(URL(string: "http://nas:5000")!), .search("nas:5000")])
        #expect(!rows("localhost:3000").contains(.search("localhost:3000")))
        // It stays on this Mac while it's typed, as any address does.
        #expect(SuggestionFetcher.url(for: "nas:5000", engine: .duckDuckGo, isOn: true) == nil)
    }

    /// The selection counts only while WebKit's menu is for it; a click that selects a word has no Open (#234).
    @Test func theMenuIsForTheSelectionReadAsTheClickStarted() {
        #expect(BrowserWebView.lookUpTitle("Look Up “example.com”", names: "example.com"))
        #expect(BrowserWebView.lookUpTitle("Look Up “https://example.com/a-v…”", names: "https://example.com/a-very-long-path"))
        #expect(!BrowserWebView.lookUpTitle("Look Up “Visit”", names: "example.com"))
        #expect(!BrowserWebView.lookUpTitle("Look Up “exa…”", names: "example.org/x".replacingOccurrences(of: "exa", with: "ex")))
        #expect(!BrowserWebView.lookUpTitle("Look Up", names: "example.com"))
    }

    /// WebKit's Look Up item in each of the app's languages, French's non-breaking spaces included.
    @Test(arguments: ["Look Up “%@”", "„%@“ nachschlagen", "Consultar “%@”", "Chercher «\u{A0}%@\u{A0}»", "Cerca info su “%@”",
                      "“%@”を調べる", "찾아보기: ‘%@’", "Zoek '%@' op", "Sprawdź „%@”", "Pesquisar “%@”", "Найти «%@»",
                      "Araştır: “%@”", "查询“%@”", "查詢「%@」"])
    func theSelectionIsReadInEveryLanguagesLookUp(_ format: String) {
        func title(_ text: String) -> String { format.replacingOccurrences(of: "%@", with: text) }
        #expect(BrowserWebView.lookUpTitle(title("example.com"), names: "example.com"))
        #expect(BrowserWebView.lookUpTitle(title("https://example.com/a-v…"), names: "https://example.com/a-very-long-path"))
        #expect(BrowserWebView.lookUpTitle(title("example.com/it's"), names: "example.com/it's"))
        #expect(!BrowserWebView.lookUpTitle(title("example"), names: "example.com"))
    }

    /// Any number can be pinned (#596); the address bar shows three, and the rest are in Site Controls.
    @Test func anyNumberArePinnedAndThreeShow() {
        #expect(ExtensionPins.limit == 3)
        let loaded: Set<String> = ["a", "b", "c", "d", "e"]
        // Three already showing stay as they are.
        #expect(ExtensionPins(ids: ["a", "b", "c"]).shown(among: loaded) == ["a", "b", "c"])
        // A new pin takes the leftmost spot in the bar; the one there falls out, still pinned.
        let four = ExtensionPins(ids: ["a", "b", "c"]).pinning("d", loaded: loaded)
        #expect(four.shown(among: loaded) == ["d", "b", "c"])
        #expect(four.notShown(among: loaded) == ["a"])
        // The last to fall out is first among the rest.
        let five = four.pinning("e", loaded: loaded)
        #expect(five.shown(among: loaded) == ["e", "b", "c"])
        #expect(five.notShown(among: loaded) == ["d", "a"])
        #expect(Set(five.ids) == loaded)
        // An extension that's off takes no spot: with two showing, a new pin just joins them.
        #expect(ExtensionPins(ids: ["a", "b", "c"]).pinning("d", loaded: ["a", "b", "d"]).shown(among: ["a", "b", "d"]) == ["d", "a", "b"])
    }

    @Test func aNewPinGoesLeftAndPinningTwiceChangesNothing() {
        let pins = ExtensionPins(ids: ["a", "b"]).pinning("c")
        #expect(pins.ids == ["c", "a", "b"])
        #expect(pins.pinning("a") == pins)
        #expect(pins.unpinning("a").ids == ["c", "b"])
    }

    @Test func theRightmostLoadedPinsShow() {
        let pins = ExtensionPins(ids: ["a", "b", "c", "d"])
        #expect(pins.shown(among: ["a", "b", "c", "d"]) == ["b", "c", "d"])
        #expect(pins.shown(among: ["a", "b", "d"]) == ["a", "b", "d"])
        #expect(pins.shown(among: []).isEmpty)
    }

    @Test func reorderingFillsOnlyTheVisiblePlaces() {
        // "b" is hidden or off and stays where it is.
        let pins = ExtensionPins(ids: ["a", "b", "c", "d"])
        #expect(pins.reordered(visible: ["d", "a", "c"]).ids == ["d", "b", "a", "c"])
        // "x" went away during the drag.
        #expect(pins.reordered(visible: ["c", "x", "a"]).ids == ["c", "b", "a", "d"])
    }

    @Test func oldStateWithThePinnedFieldStillDecodes() throws {
        let json = Data(#"{"version":"1.0","enabled":true,"pinned":true}"#.utf8)
        #expect(try JSONDecoder().decode(ExtensionStore.Package.self, from: json).version == "1.0")
        #expect(try JSONDecoder().decode(ExtensionInstalls.State.self, from: json).enabled)
    }

    /// Text and button room is the field less the text's insets and, on http, the mark's 16pt.
    @Test(arguments: [(224.0, 0.0, 1, 3), (224.0, 16.0, 1, 3), (200.0, 0.0, 1, 2), (200.0, 16.0, 1, 2), (170.0, 0.0, 1, 1), (160.0, 16.0, 1, 0), (200.0, 0.0, 3, 0), (200.0, 16.0, 3, 0)])
    func pinsFitTheField(field: Double, http: Double, others: Int, fits: Int) {
        #expect(AddressView.pinsThatFit(count: 3, otherButtons: others, room: field - 18 - http) == fits)
    }

    /// The prompt on a new tab is about 150pt: in the usual 224pt field there's room for one pin beside it, and the
    /// rest give way rather than cut it short.
    @Test(arguments: [(224.0, 150.0, 1), (224.0, 60.0, 3), (224.0, 110.0, 2), (200.0, 150.0, 0), (224.0, 300.0, 0)])
    func pinsGiveWayBeforeTheNameIsCut(field: Double, text: Double, fits: Int) {
        #expect(AddressView.pinsThatFit(count: 3, otherButtons: 1, room: field - 18, text: text) == fits)
    }

    @Test func aPinsCountStaysInsideItsButton() {
        let address = field()
        address.setPins([pin("a", badge: "12"), pin("b", badge: "3")], animated: false)
        for id in ["a", "b"] {
            guard let button = address.pinButton(for: id), let badge = button.subviews.compactMap({ $0 as? BadgeView }).first else {
                Issue.record("no badge on \(id)"); continue
            }
            badge.layout()
            #expect(button.bounds.contains(badge.frame))
        }
    }

    @Test func pinsNeverFitANegativeCountOrMoreThanThereAre() {
        #expect(AddressView.pinsThatFit(count: 3, otherButtons: 5, room: 20) == 0)
        #expect(AddressView.pinsThatFit(count: 1, otherButtons: 1, room: 400) == 1)
    }

    private func pin(_ id: String, badge: String = "") -> AddressView.Pin {
        AddressView.Pin(id: id, image: nil, label: id, badge: badge, action: { _ in }, menu: { nil })
    }

    /// Room for three pins beside the star and Site Controls, on a page that can be pinned.
    private func field() -> AddressView {
        let address = AddressView(frame: NSRect(x: 0, y: 0, width: 224 + AddressView.buttonSide + 2, height: 30))
        address.setSaved(false, canSave: true)
        return address
    }

    @Test func topBarPinsKeepTheWindowStillWhileReordering() throws {
        let window = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500))
        window.alphaValue = 0
        let bar = TopBarView(frame: NSRect(x: 0, y: 500 - TopBarView.height, width: 800, height: TopBarView.height))
        let address = field()
        bar.hold(buttons: [], address: address)
        address.setPins([pin("a"), pin("b")], animated: false)
        window.contentView?.addSubview(bar)
        window.orderFrontRegardless()
        window.setFrameOrigin(NSPoint(x: -6000, y: 200))
        defer { window.orderOut(nil); window.close() }
        var order: [String] = []
        address.onPinsReordered = { order = $0 }
        for width: CGFloat in [800, 700] {
            bar.frame.size.width = width
            bar.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            for id in ["a", "b"] {
                let button = try #require(address.pinButton(for: id))
                let point = address.convert(NSPoint(x: button.frame.midX, y: button.frame.midY), to: nil)
                #expect(window.debugTitlebarTarget(at: point) === button)
                let guardView = try #require(button.subviews.first { $0 is TitleBandGuard })
                #expect(guardView.frame == button.bounds && !guardView.mouseDownCanMoveWindow)
                if let moves = DebugBridge.windowServerMoves(window, at: point) {
                    #expect(!moves)
                    #expect(DebugBridge.windowServerMoves(window, at: NSPoint(x: 150, y: point.y)) == true)
                }
            }
        }
        let first = try #require(address.pinButton(for: "a"))
        let last = try #require(address.pinButton(for: "b"))
        let start = address.convert(NSPoint(x: first.frame.midX, y: first.frame.midY), to: nil)
        let end = address.convert(NSPoint(x: last.frame.midX + 5, y: last.frame.midY), to: nil)
        try #require(address.beginPinDrag("a", at: start))
        address.movePinDrag(to: end)
        address.endPinDrag(drop: true)
        #expect(order == ["b", "a"])
    }

    @Test func aPinKeepsItsButtonAcrossUpdates() {
        let address = field()
        address.setPins([pin("a"), pin("b")], animated: false)
        let button = address.pinButton(for: "a")
        address.setPins([pin("a", badge: "7"), pin("b")], animated: false)
        #expect(address.pinButton(for: "a") === button)
        #expect((button?.subviews.compactMap { $0 as? BadgeView }.first)?.text == "7")
        let badge = button?.subviews.compactMap { $0 as? BadgeView }.first
        address.setPins([pin("a", badge: "8"), pin("b")], animated: false)
        #expect((button?.subviews.compactMap { $0 as? BadgeView }.first) === badge)
        #expect(badge?.text == "8")
    }

    /// A pinned extension's popup opens under its own button wherever the address is, the sidebar shown, folded or
    /// hidden; with no address on screen, at the page's corner, never out of the window. A bar there for a page's
    /// tools alone has no address.
    @Test func popupsOpenWhereTheAddressIs() throws {
        let place = BrowserRootView.addressBarPlace
        defer { BrowserRootView.addressBarPlace = place }
        let space = Library.shared.spaces[0].id, manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "https://example.com/anchors")!, title: "A", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1200, height: 700))
        defer { controller.window?.close() }
        let root = controller.root, address = controller.sidebar.address
        for above in [false, true] {
            BrowserRootView.addressBarPlace = above ? .always : .off
            controller.placeAddress()
            for tools in above ? [false] : [false, true] {
                root.topBar.accessory = tools ? PageTools() : nil
                root.showsTopBar = above || tools
                for form in [BrowserRootView.SidebarForm.full, .folded, .hidden] {
                    let what = "above \(above) tools \(tools) \(form)"
                    root.setSidebarForm(form, animated: false)
                    root.debugFinishTravel()
                    root.layoutSubtreeIfNeeded()
                    address.setSaved(false, canSave: true)
                    address.setPins([pin("a"), pin("b")], animated: false)
                    address.layoutSubtreeIfNeeded()
                    let shown = above || form == .full
                    let popup = controller.popupAnchor(forPin: "b"), panel = controller.addressAnchor
                    #expect((popup.view === address) == shown, "\(what)")
                    if shown { #expect(popup.rect == address.pinButton(for: "b")?.frame, "\(what)") }
                    #expect((panel.view === root.overlay) == !shown, "\(what)")
                    for anchor in [popup, panel] {
                        #expect(root.bounds.contains(anchor.view.convert(anchor.rect, to: root)), "\(what)")
                    }
                    let bar = try #require(controller.commandBarAnchor(asked: nil), "\(what)")
                    #expect(root.bounds.contains(bar.convert(bar.bounds, to: root)), "\(what)")
                }
            }
        }
    }

    @Test func aPinListedTwiceIsOneButton() {
        let address = field()
        address.setPins([pin("a"), pin("b"), pin("a")], animated: false)
        address.setPins([pin("a"), pin("b"), pin("a")], animated: false)
        #expect(address.visiblePinIDs == ["a", "b"])
    }

    @Test func aPinThatWentLosesItsButton() {
        let address = field()
        address.setPins([pin("a"), pin("b")], animated: false)
        let button = address.pinButton(for: "a")
        address.setPins([pin("b")], animated: false)
        #expect(address.pinButton(for: "a") == nil)
        #expect(button?.superview == nil)
        #expect(address.visiblePinIDs == ["b"])
    }

    @Test func thePinFurthestFromSiteControlsHidesFirst() {
        let address = AddressView(frame: NSRect(x: 0, y: 0, width: 200 + AddressView.buttonSide + 2, height: 30))
        address.setSaved(false, canSave: true)
        address.setPins([pin("a"), pin("b"), pin("c")], animated: false)
        #expect(address.visiblePinIDs == ["b", "c"])
        #expect(address.pinButton(for: "a")?.isHidden == true)
    }

    // MARK: The overflow button (#596)

    @Test func theOverflowButtonShowsOnlyWithPinsPastTheThree() {
        let address = field()
        address.setPins([pin("a"), pin("b"), pin("c")], animated: false)
        #expect(address.overflowButton.isHidden && address.hiddenPinIDs.isEmpty)
        // Three or fewer in a narrow field: they give way as before, with no overflow button.
        let narrow = AddressView(frame: NSRect(x: 0, y: 0, width: 200 + AddressView.buttonSide + 2, height: 30))
        narrow.setSaved(false, canSave: true)
        narrow.setPins([pin("a"), pin("b"), pin("c")], animated: false)
        #expect(narrow.visiblePinIDs == ["b", "c"] && narrow.overflowButton.isHidden)
        address.setPins([pin("c"), pin("d"), pin("e")], hidden: [pin("a"), pin("b")], animated: false)
        #expect(!address.overflowButton.isHidden)
        address.setPins([pin("c"), pin("d"), pin("e")], animated: false)
        #expect(address.overflowButton.isHidden && address.hiddenPinIDs.isEmpty)
    }

    @Test func theOverflowMenuListsExactlyTheHiddenPinsInOrder() throws {
        let address = field()
        address.setPins([pin("c"), pin("d"), pin("e")], hidden: [pin("a"), pin("b")], animated: false)
        // The overflow button takes a button's room: the pin furthest from Site Controls joins the menu, after the rest.
        #expect(address.visiblePinIDs == ["d", "e"])
        #expect(address.hiddenPinIDs == ["a", "b", "c"])
        let titles = address.overflowEntries().compactMap { entry -> String? in if case .item(let item) = entry { item.title } else { nil } }
        #expect(titles == ["a", "b", "c", String(localized: "Manage Extensions…", comment: "Item at the bottom of the extensions menu: opens Settings › Extensions.")])
        let entries = address.overflowEntries()
        guard case .separator = entries[entries.count - 2] else { Issue.record("no separator before Manage Extensions"); return }
        // After the pins, before the star and Site Controls, a gap apart, the same square.
        let last = try #require(address.pinButton(for: "e")?.frame)
        let more = address.overflowButton.frame
        #expect(more.minX - last.maxX == AddressView.fieldGap && address.saveButton.frame.minX - more.maxX == AddressView.fieldGap)
        #expect(more.size == address.siteControlsButton.frame.size && more.width == more.height)
    }

    @Test func choosingAHiddenPinDoesWhatItsButtonDoes() throws {
        let address = field()
        var clicked: [String] = []
        var managed = false
        func acting(_ id: String, badge: String = "") -> AddressView.Pin {
            AddressView.Pin(id: id, image: nil, label: id, badge: badge, action: { _ in clicked.append(id) }, menu: { nil })
        }
        address.onManageExtensions = { managed = true }
        address.setPins([acting("c"), acting("d"), acting("e")], hidden: [acting("a", badge: "4"), acting("b")], animated: false)
        let items = address.overflowEntries().compactMap { entry -> MenuPanel.Item? in if case .item(let item) = entry { item } else { nil } }
        items[1].action()
        #expect(clicked == ["b"])
        #expect(items[0].badge?.text == "4" && items[0].badge?.attention == false && items[1].badge == nil)
        items.last?.action()
        #expect(managed)
    }

    @Test func aHiddenPinNeedingAttentionDotsTheOverflowButton() {
        let address = field()
        var waiting = pin("a")
        waiting.needsAttention = true
        address.setPins([pin("c"), pin("d"), pin("e")], hidden: [pin("b")], animated: false)
        #expect(!address.overflowNeedsAttention)
        address.setPins([pin("c"), pin("d"), pin("e")], hidden: [waiting, pin("b")], animated: false)
        #expect(address.overflowNeedsAttention)
        let item = address.overflowEntries().compactMap { entry -> MenuPanel.Item? in if case .item(let item) = entry { item } else { nil } }.first
        #expect(item?.badge?.attention == true)
        // One showing in the bar wears its own dot, not the overflow button's.
        var showing = pin("e")
        showing.needsAttention = true
        address.setPins([pin("c"), pin("d"), showing], hidden: [pin("b")], animated: false)
        #expect(!address.overflowNeedsAttention)
    }

    @Test func theStarSitsBetweenThePinsAndSiteControls() throws {
        let address = field()
        address.setPins([pin("a"), pin("b")], animated: false)
        let last = try #require(address.pinButton(for: "b")?.frame)
        #expect(address.visiblePinIDs == ["a", "b"])
        #expect(address.saveButton.frame.minX > last.maxX)
        #expect(address.saveButton.frame.maxX < address.siteControlsButton.frame.minX)
    }

    /// Nothing to pin takes the star's slot away, and the pins that were hidden for it come back (#442).
    @Test func aHiddenStarGivesItsRoomToThePins() throws {
        let address = AddressView(frame: NSRect(x: 0, y: 0, width: 200 + AddressView.buttonSide + 2, height: 30))
        address.setSaved(false, canSave: true)
        address.setPins([pin("a"), pin("b"), pin("c")], animated: false)
        #expect(address.visiblePinIDs == ["b", "c"])

        // A Zigzag view: the star goes, and its room goes to the pins.
        address.setSaved(false, canSave: false)
        #expect(address.saveButton.isHidden)
        #expect(address.visiblePinIDs == ["a", "b", "c"])
        let last = try #require(address.pinButton(for: "c")?.frame)
        #expect(address.siteControlsButton.frame.minX - last.maxX == AddressView.fieldGap)
    }

    /// Points along the field, from where its pins are laid out, so the buttons after them can change.
    private func at(_ x: CGFloat, _ y: CGFloat = 15) -> NSPoint { NSPoint(x: x, y: y) }
    /// The middle of a pin's button.
    private func mid(_ address: AddressView, _ id: String) -> CGFloat { address.pinButton(for: id)?.frame.midX ?? .nan }

    @Test func aCarriedPinStaysFaintInItsPlaceAndNothingElseMoves() {
        let address = field()
        address.setPins([pin("a"), pin("b"), pin("c")], animated: false)
        let frames = ["a", "b", "c"].map { address.pinButton(for: $0)?.frame }
        #expect(address.beginPinDrag("a", at: at(mid(address, "a"))))
        address.movePinDrag(to: at(mid(address, "c") + 9))
        #expect(["a", "b", "c"].map { address.pinButton(for: $0)?.frame } == frames)
        #expect(address.pinButton(for: "a")?.alphaValue == CarriedCopy.faint)
        #expect(address.pinButton(for: "b")?.alphaValue == 1)
        #expect(address.pinDropDestination == 2)
        address.endPinDrag(drop: false)
        #expect(address.pinButton(for: "a")?.alphaValue == 1)
    }

    /// Offsets from a pin's middle; past the last pin, over the buttons after it, is still the end; past the field, nowhere.
    @Test(arguments: [("a", -25.0, nil), ("a", 5.0, nil), ("b", -3.0, nil), ("b", 7.0, 1), ("c", 9.0, 2), ("c", 34.0, 2), ("c", 80.0, nil)] as [(String, Double, Int?)])
    func aPinDropsIntoTheGapUnderThePointer(pin near: String, offset: Double, destination: Int?) {
        let address = field()
        address.setPins([pin("a"), pin("b"), pin("c")], animated: false)
        address.beginPinDrag("a", at: at(mid(address, "a")))
        address.movePinDrag(to: at(mid(address, near) + offset))
        #expect(address.pinDropDestination == destination)
    }

    @Test func offTheFieldAPinGoesBack() {
        let address = field()
        address.setPins([pin("a"), pin("b")], animated: false)
        var order: [String]?
        address.onPinsReordered = { order = $0 }
        address.beginPinDrag("a", at: at(mid(address, "a")))
        address.movePinDrag(to: at(mid(address, "b") + 9, 60))
        #expect(address.pinDropDestination == nil)
        address.endPinDrag(drop: true)
        #expect(order == nil)
        #expect(address.visiblePinIDs == ["a", "b"])
    }

    @Test func whileAPinIsCarriedContentChangesAndStructureWaits() {
        let address = field()
        address.setPins([pin("a"), pin("b")], animated: false)
        let button = address.pinButton(for: "a")
        #expect(address.beginPinDrag("b", at: at(mid(address, "b"))))
        address.setPins([pin("b", badge: "3")], animated: false)
        #expect(address.pinButton(for: "a") === button)
        #expect(address.pinButton(for: "b")?.subviews.compactMap { $0 as? BadgeView }.first?.text == "3")
        address.endPinDrag(drop: false)
        #expect(address.pinButton(for: "a") == nil)
    }

    @Test func droppingAPinReportsTheNewOrder() {
        let address = field()
        address.setPins([pin("a"), pin("b")], animated: false)
        var order: [String]?
        address.onPinsReordered = { order = $0 }
        address.beginPinDrag("a", at: at(mid(address, "a")))
        address.movePinDrag(to: at(mid(address, "b") + 9))
        address.endPinDrag(drop: true)
        #expect(order == ["b", "a"])
    }

    @Test func callingOffADragChangesNothing() {
        let address = field()
        address.setPins([pin("a"), pin("b")], animated: false)
        var order: [String]?
        address.onPinsReordered = { order = $0 }
        address.beginPinDrag("a", at: at(mid(address, "a")))
        address.movePinDrag(to: at(mid(address, "b") + 9))
        address.endPinDrag(drop: false)
        #expect(order == nil)
        #expect(address.visiblePinIDs == ["a", "b"])
    }

    /// A pinned extension is one more of the field's buttons: Reader's and Site Controls' square, corners and press
    /// area, the same gap between every pair, its icon a site icon's 16pt in the middle.
    @Test func aPinnedButtonIsTheFieldsOwnButton() {
        let address = AddressView(frame: NSRect(x: 0, y: 0, width: 400, height: Tokens.Sidebar.addressHeight))
        address.setSaved(false, canSave: true)
        address.setReader(available: true, active: false)
        address.setPins([pin("a", badge: "18"), pin("b")], animated: false)
        guard let a = address.pinButton(for: "a"), let b = address.pinButton(for: "b") else { Issue.record("no pins"); return }
        let row = [address.readerButton, a, b, address.saveButton, address.siteControlsButton]
        for button in row {
            #expect(button.frame.size == NSSize(width: AddressView.fieldSide, height: AddressView.fieldSide))
            #expect(button.frame.minY == AddressView.fieldInset)
            #expect(button.radius == address.siteControlsButton.radius)
        }
        let gaps = zip(row, row.dropFirst()).map { $1.frame.minX - $0.frame.maxX }
        #expect(Set(gaps) == [AddressView.fieldGap])
        #expect(address.bounds.maxX - address.siteControlsButton.frame.maxX == AddressView.fieldInset)
        #expect(a.imageSide == 16 && b.imageSide == Tokens.Sidebar.addressIcon)
    }

    /// Reader's button is a toggle: it stays put when Reader turns on, shows pressed, and says what a click does.
    @Test func readersOneButtonSaysWhatAClickDoes() {
        let address = AddressView(frame: NSRect(x: 0, y: 0, width: 400, height: Tokens.Sidebar.addressHeight))
        address.setReader(available: true, active: false)
        let readerX = address.readerButton.frame.minX
        let width = address.buttonsWidth
        #expect(address.readerButton.toolTip?.hasPrefix("Show Reader") == true)
        #expect(address.readerButton.accessibilityLabel() == "Show Reader")
        address.setReader(available: true, active: true)
        #expect(address.readerButton.frame.minX == readerX)
        #expect(address.buttonsWidth == width)
        #expect(address.readerButton.isSelected)
        #expect(address.readerButton.toolTip?.hasPrefix("Hide Reader") == true)
        #expect(address.readerButton.accessibilityLabel() == "Hide Reader")
        #expect(!address.subviews.contains { ($0 as? IconButton)?.symbol == "textformat.size" })
        address.setReader(available: true, active: false)
        #expect(!address.readerButton.isSelected)
    }

    /// The count is a 12pt pill in the button's bottom-right corner, never past the button's edges, however long.
    @Test(arguments: ["1", "18", "999", "9999", "new"])
    func theCountPillStaysInsideTheButton(text: String) {
        let button = NSRect(x: 0, y: 0, width: AddressView.buttonSide, height: AddressView.buttonSide)
        let pill = BadgeView.frame(for: text, in: button, inset: BadgeView.buttonInset)
        #expect(button.contains(pill))
        #expect(pill.height == BadgeView.height)
        #expect(pill.width >= pill.height)
        #expect(pill.maxX == button.maxX - BadgeView.buttonInset && pill.maxY == button.maxY - BadgeView.buttonInset)
    }

    /// Placed by the badge itself, in the address's button (top-left origin) and a Site Controls tile alike.
    @Test func theCountIsPlacedTheSameInTheAddressAndATile() {
        let address = field()
        address.setPins([pin("a", badge: "18")], animated: false)
        guard let button = address.pinButton(for: "a"), let badge = button.subviews.compactMap({ $0 as? BadgeView }).first else {
            Issue.record("no badge"); return
        }
        badge.layout()
        #expect(badge.frame == BadgeView.frame(for: "18", in: button.bounds, inset: BadgeView.buttonInset))
        let tile = PanelTile(image: nil, symbol: "puzzlepiece.extension", caption: nil)
        tile.frame = NSRect(x: 0, y: 0, width: 40, height: 40)
        tile.badge = "18"
        guard let tileBadge = tile.subviews.compactMap({ $0 as? BadgeView }).first else { Issue.record("no tile badge"); return }
        tileBadge.layout()
        #expect(tileBadge.frame.size == badge.frame.size)
        #expect(tile.bounds.contains(tileBadge.frame))
    }

    /// The pin mark on a tile: a badge centered on the icon's bottom-right corner, bottom-left beside a count, just
    /// outside it, so it covers the corner and no more; never a target.
    @Test func aTilesPinMarkIsClearOfTheIconAndTakesNoClicks() {
        let tile = NSRect(x: 100, y: 50, width: SiteExtensionsLayout.tileSide, height: SiteExtensionsLayout.tileSide)
        let side = SiteExtensionsLayout.iconSide
        let icon = NSRect(x: tile.midX - side / 2, y: tile.midY - side / 2, width: side, height: side)
        for badged in [false, true] {
            let frame = PinMark.frame(on: tile, iconSide: side, badged: badged)
            let corner = NSPoint(x: badged ? icon.minX : icon.maxX, y: icon.maxY)
            #expect(abs(frame.midX - corner.x) <= 1.5 && abs(frame.midY - corner.y) <= 1.5)
            #expect(!icon.contains(NSPoint(x: frame.midX, y: frame.midY)))
            // Off the icon's middle: within a third of its side from the corner.
            #expect(frame.minX >= icon.maxX - side / 3 || frame.maxX <= icon.minX + side / 3)
        }
        let mark = PinMark()
        #expect(mark.hitTest(NSPoint(x: mark.bounds.midX, y: mark.bounds.midY)) == nil)
        #expect(!mark.isAccessibilityElement())
    }

    @Test func aPopupOpeningClosesTheOtherOneInItsWindowOnly() {
        let windows = (NSObject(), NSObject())
        let window = ObjectIdentifier(windows.0), other = ObjectIdentifier(windows.1)
        let shown: [String: ObjectIdentifier?] = ["a": window, "b": other, "c": window, "new": window, "sheet": nil]
        #expect(Set(ExtensionPopups.makingWay(for: "new", in: window, among: shown)) == ["a", "c"])
        #expect(ExtensionPopups.makingWay(for: "new", in: window, among: ["new": window]).isEmpty)
        #expect(ExtensionPopups.makingWay(for: "x", in: nil, among: shown) == ["sheet"])
        withExtendedLifetime(windows) {}
    }

    /// A popup stays inside the window, shifting along or past the anchor's address field.
    @Test func aPopupStaysInsideTheWindow() {
        let room = NSRect(x: 0, y: 0, width: 1280, height: 800)
        let margin = ExtensionPopups.windowMargin
        func popup(_ x: CGFloat, _ width: CGFloat) -> ClosedRange<CGFloat> { (x - width / 2)...(x + width / 2) }
        func inside(_ span: ClosedRange<CGFloat>) -> Bool { span.lowerBound >= room.minX + margin - 0.5 && span.upperBound <= room.maxX - margin + 0.5 }
        // Room to center: anchored at the middle.
        let page = NSRect(x: 600, y: 10, width: 26, height: 26)
        #expect(ExtensionPopups.pointingX(anchor: page, reach: page, width: 360, room: room) == page.midX)
        // Narrow popup under the sidebar address shifts right.
        let address = NSRect(x: 6, y: 40, width: 228, height: 30)
        let narrow = ExtensionPopups.pointingX(anchor: address, reach: address, width: 300, room: room)
        #expect(inside(popup(narrow, 300)) && address.contains(NSPoint(x: narrow, y: address.midY)))
        // Wider than twice the address: past its end, inside the window.
        let wide = ExtensionPopups.pointingX(anchor: address, reach: address, width: 500, room: room)
        #expect(inside(popup(wide, 500)) && wide > address.maxX - Tokens.Space.x3)
        // A pinned button near the edge shifts along its address.
        let pin = NSRect(x: 150, y: 44, width: 22, height: 22)
        let fromPin = ExtensionPopups.pointingX(anchor: pin, reach: address, width: 380, room: room)
        #expect(inside(popup(fromPin, 380)) && fromPin > pin.midX && fromPin <= address.maxX)
        let right = NSRect(x: 1250, y: 10, width: 26, height: 26)
        #expect(inside(popup(ExtensionPopups.pointingX(anchor: right, reach: right, width: 360, room: room), 360)))
        // Wider than the window: as centered as the address allows.
        #expect(ExtensionPopups.pointingX(anchor: address, reach: address, width: 2000, room: room) == address.maxX - Tokens.Space.x3)
    }

    @Test func keepingDropsOnlyWhatIsNoLongerKept() {
        #expect(ExtensionPins(ids: ["a", "b", "c"]).keeping { $0 != "b" }.ids == ["a", "c"])
    }

    @Test func removingAHiddenPinRemovesItsButton() {
        let address = AddressView(frame: NSRect(x: 0, y: 0, width: 200 + AddressView.buttonSide + 2, height: 30))
        address.setPins([pin("a"), pin("b"), pin("c")], animated: false)
        let button = address.pinButton(for: "a")
        #expect(button?.superview === address)
        address.setPins([pin("b"), pin("c")], animated: false)
        #expect(button?.superview == nil)
    }

    @Test func aPinRemovedDuringADragGoesEvenIfTheStoreSaysNothing() {
        let address = field()
        address.setPins([pin("a"), pin("b")], animated: false)
        address.beginPinDrag("a", at: at(mid(address, "a")))
        address.movePinDrag(to: at(mid(address, "b") + 9))
        address.setPins([pin("a")], animated: false)
        address.endPinDrag(drop: true)
        #expect(address.pinButton(for: "b") == nil)
        #expect(address.visiblePinIDs == ["a"])
    }

    @Test func aDropWithPendingChangesKeepsTheDroppedOrder() {
        let address = field()
        address.setPins([pin("a"), pin("b"), pin("c")], animated: false)
        address.beginPinDrag("a", at: at(mid(address, "a")))
        address.movePinDrag(to: at(mid(address, "b") + 17))
        address.setPins([pin("a"), pin("b", badge: "2"), pin("c")], animated: false)
        address.endPinDrag(drop: true)
        #expect(address.visiblePinIDs == ["b", "a", "c"])
    }

    @Test func pinControlsAreOnlyRebuiltWhenWhatShowsChanges() {
        let address = field()
        address.setPins([pin("a"), pin("b")], animated: false)
        let action = address.pinButton(for: "a")?.accessibilityCustomActions()?.first
        #expect(action != nil)
        address.layout()
        #expect(address.pinButton(for: "a")?.accessibilityCustomActions()?.first === action)
        address.setPins([pin("b"), pin("a")], animated: false)
        #expect(address.pinButton(for: "a")?.accessibilityCustomActions()?.first !== action)
    }

    private func fieldInWindow() -> (AddressView, NSWindow) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: [.borderless], backing: .buffered, defer: true)
        let address = field()
        window.contentView?.addSubview(address)
        return (address, window)
    }

    /// A space switch onto a page without Reader: the new host is placed at once at its full width, never drawn at the
    /// old page's width ("…eloper.apple.com").
    @Test func aNewHostIsPlacedAtOnce() {
        let (address, window) = fieldInWindow()
        address.setReader(available: true, active: false)
        address.show(url: URL(string: "https://example.com/"), notSecure: false)
        address.layoutSubtreeIfNeeded()
        let narrow = address.labelFrame
        address.show(url: URL(string: "https://developer.apple.com/"), notSecure: false)
        #expect(address.labelFrame == narrow)
        address.setReader(available: false, active: false)
        #expect(address.labelFrame.width == narrow.width + AddressView.fieldSide + AddressView.fieldGap)
        _ = window
    }

    /// Reader coming and going on the same page: the host takes its new width at once, never cut by the old width
    /// nor running under the new button.
    @Test func aButtonOnTheSamePageNeverCutsOrCoversTheHost() {
        let (address, window) = fieldInWindow()
        address.show(url: URL(string: "https://developer.apple.com/"), notSecure: false)
        address.layoutSubtreeIfNeeded()
        let wide = address.labelFrame
        address.setReader(available: true, active: false)
        #expect(address.labelFrame.maxX <= address.readerButton.frame.minX)
        address.setReader(available: false, active: false)
        #expect(address.labelFrame == wide)
        _ = window
    }

    /// In the sidebar, the host starts on the rows' leading edge, where their icons do (#587).
    @Test func theHostStartsWhereTheRowsDo() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "http://127.0.0.1:9/address/edge")!, title: "Edge", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        let sidebar = controller.sidebar
        sidebar.address.show(url: tab.url, notSecure: false)
        sidebar.layoutSubtreeIfNeeded()
        let host = sidebar.convert(sidebar.address.labelFrame, from: sidebar.address).minX + Label.inset
        let row = try #require(sidebar.list.row(for: tab) as? TabRowView)
        let icon = sidebar.convert(row.icon.frame, from: row).minX
        #expect(host == icon, "host \(host), row icon \(icon)")
        #expect(icon == Tokens.Sidebar.iconColumn)
    }

    /// The not-secure mark appearing before the same host: it glides right with its end already in place.
    @Test(.animationsOn) func onlyTheSameHostMovingRightGlides() {
        let old = NSRect(x: 10, y: 5, width: 150, height: 20), right = NSRect(x: 26, y: 5, width: 134, height: 20)
        #expect(AddressView.labelGlideStart(from: old, to: right, sameText: true) == old)
        #expect(AddressView.labelGlideStart(from: old, to: right, sameText: false) == nil)
        #expect(AddressView.labelGlideStart(from: right, to: old, sameText: true) == nil)
        #expect(AddressView.labelGlideStart(from: old, to: NSRect(x: 10, y: 5, width: 120, height: 20), sameText: true) == nil)
        let (address, window) = fieldInWindow()
        address.show(url: URL(string: "https://developer.apple.com/"), notSecure: false)
        address.layoutSubtreeIfNeeded()
        let before = address.labelFrame
        address.show(url: URL(string: "http://developer.apple.com/"), notSecure: true)
        #expect(address.labelFrame.minX == before.minX)
        #expect(address.labelFrame.maxX == before.maxX)
        _ = window
    }

    /// The prompt is whole beside the star and Site Controls in every language, at the width the sidebar opens at (#1057).
    @Test func thePromptFitsTheSidebarInEveryLanguage() throws {
        let address = AddressView(frame: NSRect(x: 0, y: 0, width: Tokens.Metric.sidebarWidth - Tokens.Sidebar.edge * 2, height: Tokens.Sidebar.addressHeight))
        address.setSaved(false, canSave: true)
        address.show(url: nil, notSecure: false)
        address.layoutSubtreeIfNeeded()
        let room = address.labelFrame.width - Label.inset * 2
        let key = "Search or enter address"
        var prompts = ["en": key]
        for language in ["de", "es", "fr", "it", "ja", "ko", "nl", "pl", "pt-BR", "ru", "tr", "zh-Hans", "zh-Hant"] {
            let bundle = try #require(Bundle(path: Bundle.main.path(forResource: language, ofType: "lproj") ?? ""))
            prompts[language] = bundle.localizedString(forKey: key, value: nil, table: nil)
        }
        for (language, prompt) in prompts {
            let width = ceil(Label(prompt, font: Tokens.Font.sidebarRow()).inkWidth)
            #expect(width <= room, "\(language): \(prompt) is \(width) wide in \(room)")
        }
    }

    @Test func searches() {
        #expect(CommandRanker.url(from: "node.js") == nil)
        #expect(CommandRanker.url(from: "main.swiftui") == nil)
        #expect(CommandRanker.url(from: "user@example.com") == nil)
        #expect(CommandRanker.url(from: "foo..com") == nil)
        #expect(CommandRanker.url(from: "localhostfoo") == nil)
        #expect(CommandRanker.url(from: "hello world") == nil)
    }
}

/// Tools the bar gives a place to, as the developer bar's are.
private final class PageTools: NSView, TopBarAccessory {
    var isOnPage = false
    func width(fitting room: CGFloat) -> CGFloat { min(room, 80) }
}
