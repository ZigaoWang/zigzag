import AppKit
import Testing
@testable import Zigzag

/// Address shows, Address bar width and Star in the address (#1030, #1036).
@MainActor
@Suite(.serialized)
struct AddressOptionsTests {
    /// Settings for the length of `body`, from the argument domain, so nothing is written.
    static func with(_ values: [String: Any], _ body: () throws -> Void) rethrows {
        let defaults = UserDefaults.standard
        let saved = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defaults.setVolatileDomain(saved.merging(values) { $1 }, forName: UserDefaults.argumentDomain)
        tell()
        defer {
            defaults.setVolatileDomain(saved, forName: UserDefaults.argumentDomain)
            tell()
        }
        try body()
    }

    private static func tell() {
        NotificationCenter.default.post(name: AddressOptions.changed, object: nil)
        NotificationCenter.default.post(name: TabListOptions.changed, object: nil)
    }

    private static let full = [AddressOptions.fullKey: true], hover = [AddressOptions.starKey: true]
    private static let topic = URL(string: "https://www.linux.do/t/topic/482293?page=2")!
    private static let topicText = "linux.do/t/topic/482293?page=2"

    private func field(_ url: URL?, width: CGFloat = 400, notSecure: Bool = false) -> AddressView {
        let address = AddressView(frame: NSRect(x: 0, y: 0, width: width, height: Tokens.Sidebar.addressHeight))
        address.show(url: url, notSecure: notSecure)
        address.layoutSubtreeIfNeeded()
        return address
    }

    private func label(in view: NSView) -> Label { view.subviews.compactMap { $0 as? Label }.first ?? Label("", font: Tokens.Font.body()) }

    private func ink(_ label: Label, at index: Int) -> NSColor? {
        label.attributedStringValue.attribute(.foregroundColor, at: index, effectiveRange: nil) as? NSColor
    }

    private func bar(width: CGFloat = 1400, _ url: URL?, star: IconButton? = nil) -> TopBarView {
        let bar = TopBarView()
        bar.frame = NSRect(x: 0, y: 0, width: width, height: TopBarView.height)
        let buttons = ["chevron.left", "chevron.right", "arrow.clockwise"].map { SidebarView.chromeButton($0, toolTip: "") }
        bar.hold(buttons: buttons, address: AddressView(), pin: star)
        bar.showPin(star != nil)
        bar.showPage(url: url, notSecure: false)
        bar.layoutSubtreeIfNeeded()
        return bar
    }

    // MARK: Address shows

    @Test func theAddressShowsTheSiteUntilChanged() throws {
        let address = field(Self.topic), bar = bar(Self.topic)
        #expect(!AddressOptions.showsFull)
        #expect(label(in: address).stringValue == "linux.do" && bar.pill.text == "linux.do")
        // At once, and back.
        try Self.with(Self.full) {
            address.layoutSubtreeIfNeeded()
            #expect(label(in: address).stringValue == Self.topicText && bar.pill.text == Self.topicText)
        }
        address.layoutSubtreeIfNeeded()
        bar.layoutSubtreeIfNeeded()
        #expect(label(in: address).stringValue == "linux.do" && bar.pill.text == "linux.do")
        #expect(ink(label(in: address), at: 0) == Tokens.Color.textPrimary)
        #expect(label(in: bar.pill).stringValue == "linux.do" && label(in: bar.pill).textColor == Tokens.Color.textSecondary)
    }

    @Test func theFullAddressKeepsTheSiteStrongAndTheRestQuiet() throws {
        try Self.with(Self.full) {
            let address = field(URL(string: "https://paypal.com:secret@evil.example/login")!)
            let text = label(in: address)
            #expect(text.stringValue == "evil.example/login")
            #expect(ink(text, at: 0) == Tokens.Color.textPrimary && ink(text, at: 11) == Tokens.Color.textPrimary)
            #expect(ink(text, at: 12) == Brand.Theme.for(address).quietInk)
            #expect(address.accessibilityLabel() == "evil.example/login")
            // As WebKit loads it.
            address.show(url: URL(string: "https://bücher.de/a")!, notSecure: false)
            #expect(text.stringValue == "xn--bcher-kva.de/a")
        }
    }

    @Test func theBarAbovePageShowsTheFullAddress() throws {
        try Self.with(Self.full) {
            let bar = bar(Self.topic)
            let text = label(in: bar.pill)
            #expect(text.stringValue == Self.topicText)
            #expect(ink(text, at: 0) == Tokens.Color.textPrimary && ink(text, at: 9) == Tokens.Color.textSecondary)
            // One that runs on doesn't take the whole bar.
            bar.showPage(url: URL(string: "https://linux.do/" + String(repeating: "long/", count: 80))!, notSecure: false)
            bar.layoutSubtreeIfNeeded()
            #expect(bar.pill.frame.width <= PaneHeaderView.addressMaxWidth)
        }
    }

    @Test func aLongAddressLosesItsEndNeverItsSite() throws {
        try Self.with(Self.full) {
            let long = URL(string: "https://accounts.google.com/signin/" + String(repeating: "challenge/", count: 30))!
            let address = field(long, width: 300)
            let text = label(in: address)
            #expect(text.stringValue.hasPrefix("accounts.google.com/signin/"))
            let paragraph = text.attributedStringValue.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
            #expect(paragraph?.lineBreakMode == .byTruncatingTail)
            #expect(text.cell?.usesSingleLineMode == true || text.maximumNumberOfLines == 1)
            // No room for more than the site: the site alone.
            address.frame.size.width = 160
            address.layoutSubtreeIfNeeded()
            #expect(text.stringValue == "accounts.google.com")
            // And back with the room.
            address.frame.size.width = 300
            address.layoutSubtreeIfNeeded()
            #expect(text.stringValue.hasPrefix("accounts.google.com/signin/"))
        }
    }

    @Test func theFullAddressFollowsAPageChangingItInPlace() throws {
        try Self.with(Self.full) {
            let address = field(URL(string: "https://linux.do/t/topic/1")!)
            address.show(url: URL(string: "https://linux.do/t/topic/1/20")!, notSecure: false)
            address.layoutSubtreeIfNeeded()
            #expect(label(in: address).stringValue == "linux.do/t/topic/1/20")
        }
    }

    @Test func pagesWithNoSiteKeepTheirName() throws {
        let urls: [URL?] = [nil, URL(string: "file:///Users/a/report.pdf"), URL(string: "zigzag://history"), URL(string: "about:blank"), URL(string: "https://example.com/")]
        let before = urls.map { label(in: field($0)).stringValue }
        let bars = urls.map { bar($0).pill.text }
        try Self.with(Self.full) {
            #expect(urls.map { label(in: field($0)).stringValue } == before)
            #expect(urls.map { bar($0).pill.text } == bars)
        }
    }

    /// The address can show only the site while editing it or copying its link still uses the whole address.
    @Test func clickingAddressCommandLAndCopyingUseTheWholeAddress() throws {
        let url = Self.topic
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: url, title: "Topic", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1200, height: 600))
        defer { controller.commandBar.dismiss(restoringFocus: false); controller.window?.close() }
        let board = NSPasteboard.general
        let saved = board.pasteboardItems?.map { item in
            Dictionary(uniqueKeysWithValues: item.types.compactMap { type in item.data(forType: type).map { (type, $0) } })
        } ?? []
        defer {
            board.clearContents()
            if !saved.isEmpty {
                board.writeObjects(saved.map { parts -> NSPasteboardWriting in
                    let item = NSPasteboardItem()
                    for (type, data) in parts { item.setData(data, forType: type) }
                    return item
                })
            }
        }
        func check(_ values: [String: Any], _ note: String) throws {
            try Self.with(values) {
                let site = values[AddressOptions.fullKey] == nil
                let address = field(url)
                #expect(label(in: address).stringValue == (site ? "linux.do" : Self.topicText), "\(note)")
                controller.sidebar.address.onClick?(NSEvent())
                #expect(controller.commandBar.isVisible && controller.commandBar.mode == .editCurrent, "\(note)")
                #expect(controller.commandBar.debugState["field"] as? String == url.absoluteString, "\(note)")
                controller.commandBar.dismiss(restoringFocus: false)
                controller.openLocation(nil)
                #expect(controller.commandBar.isVisible && controller.commandBar.mode == .editCurrent, "\(note)")
                #expect(controller.commandBar.debugState["field"] as? String == url.absoluteString, "\(note)")
                controller.commandBar.dismiss(restoringFocus: false)
                controller.copyPageURL(nil)
                #expect(board.string(forType: .string) == url.absoluteString, "\(note)")
            }
        }
        try check([:], "site only")
        try check(Self.full, "full address")
    }

    /// Zigzag Mini and pop-up windows always show the whole address, whichever address choice is on.
    @Test func miniAndPopUpAddressesAlwaysShowTheFullAddress() throws {
        let url = Self.topic
        let tab = Tab(url: url, title: "Topic", spaceID: Library.shared.spaces[0].id)
        defer { tab.close() }
        let choices: [[String: Any]] = [[:], Self.full]
        for values in choices {
            try Self.with(values) {
                let mini = MiniTitleView(frame: NSRect(x: 0, y: 0, width: 420, height: 30))
                mini.show(tab)
                mini.layoutSubtreeIfNeeded()
                #expect(mini.text == Self.topicText)
                let header = PopupHeaderView(frame: NSRect(x: 0, y: 0, width: 900, height: PopupWindowController.headerHeight))
                header.show(url: url, secure: true)
                header.layoutSubtreeIfNeeded()
                let title = try #require(header.subviews.compactMap { $0 as? Label }.first)
                #expect(title.stringValue == Self.topicText)
            }
        }
    }

    @Test func theNotSecureMarkStaysBeforeTheSite() throws {
        func mark(_ address: AddressView) throws -> NSRect {
            try #require(address.subviews.compactMap { $0 as? NSImageView }.first { !$0.isHidden && $0.image != nil }).frame
        }
        let url = URL(string: "http://example.com/a/b")!
        let site = field(url, notSecure: true)
        let was = try mark(site)
        try Self.with(Self.full) {
            let address = field(url, notSecure: true)
            let now = try mark(address)
            #expect(now == was)
            #expect(was.maxX <= label(in: address).frame.minX + Label.inset + 0.5)
            #expect(address.accessibilityLabel()?.contains(SitePanel.notSecure) == true)
        }
    }

    // MARK: Splits

    /// A split of two in the bar's row, off screen.
    private func inSplit(_ values: [String: Any], _ body: ([PaneHeaderView]) throws -> Void) throws {
        try Self.with(values) {
            let before = Library.shared.snapshot
            defer { Library.shared.restore(before) }
            let space = Library.shared.spaces[0].id
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tabs = (0..<2).map { Tab(url: URL(string: "https://example.com/strips/\($0)")!, title: "\($0)", spaceID: space) }
            manager.adopt(tabs, in: space)
            manager.select(tabs[0])
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1500, height: 600))
            defer { controller.window?.close() }
            manager.makeSplit(tabs[0], with: tabs[1])
            manager.select(tabs[0])
            controller.root.layoutSubtreeIfNeeded()
            var strips: [PaneHeaderView] = []
            func gather(_ view: NSView) {
                if let strip = view as? PaneHeaderView, strip.address.text.hasPrefix("example.com/strips/") { strips.append(strip) }
                view.subviews.forEach(gather)
            }
            gather(controller.root)
            try #require(strips.count == 2)
            strips.forEach { $0.layoutSubtreeIfNeeded() }
            try body(strips)
        }
    }

    @Test func aSplitsStripTakesTheFullAddresssInks() throws {
        try inSplit(["addressBarPlace": "off"]) { strips in
            let text = label(in: strips[0].address)
            #expect(text.stringValue.hasPrefix("example.com/strips/") && text.textColor == Tokens.Color.textSecondary)
            try Self.with(Self.full) {
                strips[0].layoutSubtreeIfNeeded()
                #expect(text.stringValue.hasPrefix("example.com/strips/"))
                #expect(ink(text, at: 0) == Tokens.Color.textPrimary && ink(text, at: 12) == Tokens.Color.textSecondary)
            }
            strips[0].layoutSubtreeIfNeeded()
            #expect(ink(text, at: 0) == Tokens.Color.textSecondary)
        }
    }

    @Test func aSplitsStripFollowsTheWidth() throws {
        try inSplit(["addressBarPlace": "always"]) { strips in
            let was = strips.map(\.address.frame.width)
            try Self.with([AddressOptions.wideKey: true]) {
                strips.forEach { $0.needsLayout = true; $0.layoutSubtreeIfNeeded() }
                for (strip, width) in zip(strips, was) {
                    let room = strip.addressRoom.upperBound - strip.addressRoom.lowerBound
                    #expect(strip.address.frame.width == min(room, PaneHeaderView.addressWideWidth))
                    #expect(strip.address.frame.width > width)
                }
            }
        }
    }

    /// An empty tab's prompt: pins give way for it, and where there's still no room, as in the folded sidebar widened,
    /// it's the one word rather than cut, still named whole to VoiceOver (#1057).
    @Test func thePromptIsOneWordWhereItWouldBeCut() {
        let whole = String(localized: "Search or enter address", comment: "Placeholder of the address in the sidebar, on a new tab.")
        let word = String(localized: "Search", comment: "Placeholder of the address in the sidebar, on a new tab, where there’s no room for Search or enter address.")
        let address = field(nil, width: 228)
        address.setSaved(false, canSave: true)
        address.setPins([AddressView.Pin(id: "a", image: nil, label: "a", badge: "", action: { _ in }, menu: { nil })], animated: false)
        func says(width: CGFloat) -> String {
            address.setFrameSize(NSSize(width: width, height: address.frame.height))
            address.needsLayout = true
            address.layoutSubtreeIfNeeded()
            return label(in: address).stringValue
        }
        #expect(says(width: 228) == whole && address.visiblePinIDs.isEmpty)
        #expect(says(width: 194) == word && address.accessibilityLabel() == whole)
        Self.with(Self.hover) {
            #expect(says(width: 194) == word)
            address.isHovered = true
            #expect(says(width: 194) == word, "the same under the pointer, the star there")
            address.isHovered = false
        }
        #expect(says(width: 228) == whole)
    }

    // MARK: Width

    @Test func theWidthIsOfferedOnlyWithTheAddressAboveThePage() throws {
        let title = String(localized: "Address bar width", comment: "A setting in Settings › Appearance: how wide the address is in the bar above the page, Standard or Wide.")
        func row(in view: NSView) -> FormRow? {
            if let row = view as? FormRow, row.debugTitle == title { return row }
            return view.subviews.lazy.compactMap { row(in: $0) }.first
        }
        try Self.with(["addressBarPlace": "off"]) {
            let settings = SettingsView(pane: .appearance)
            let width = try #require(row(in: settings))
            #expect(width.isHidden)
            try Self.with(["addressBarPlace": "always"]) {
                NotificationCenter.default.post(name: BrowserRootView.addressPlaceChanged, object: nil)
                #expect(!width.isHidden)
            }
            NotificationCenter.default.post(name: BrowserRootView.addressPlaceChanged, object: nil)
            #expect(width.isHidden)
        }
    }

    /// Settings open in a second window: changing Address bar above the page or Hide automatically elsewhere, or with
    /// the switches there, hides and returns the Width and Top bar size rows together.
    @Test func theWidthAndTopBarSizeRowsComeAndGoTogetherInASecondWindow() throws {
        let defaults = UserDefaults.standard
        let savedRaw = defaults.object(forKey: "addressBarPlace")
        let savedAbove = defaults.object(forKey: "addressAbovePage")
        defer {
            if let savedRaw { defaults.set(savedRaw, forKey: "addressBarPlace") } else { defaults.removeObject(forKey: "addressBarPlace") }
            if let savedAbove { defaults.set(savedAbove, forKey: "addressAbovePage") } else { defaults.removeObject(forKey: "addressAbovePage") }
            NotificationCenter.default.post(name: BrowserRootView.addressPlaceChanged, object: nil)
        }
        BrowserRootView.addressBarPlace = .off
        let space = Library.shared.spaces[0].id
        let firstManager = TabManager(spaceID: space), secondManager = TabManager(spaceID: space)
        defer {
            firstManager.invalidate()
            secondManager.invalidate()
        }
        let first = BrowserWindowController(tabManager: firstManager, frame: NSRect(x: -6000, y: 200, width: 1040, height: 776))
        defer { first.window?.close() }
        let second = BrowserWindowController(tabManager: secondManager, frame: NSRect(x: -6000, y: 400, width: 1040, height: 776))
        defer { second.window?.close() }
        #expect(first.window !== second.window)

        SettingsPage.open(.appearance, in: second)
        second.root.layoutSubtreeIfNeeded()
        let settings = try #require(second.tabManager.selectedTab?.settingsView)
        settings.layoutSubtreeIfNeeded()
        let width = try #require(settings.debugAddressWidthRow)
        let size = try #require(settings.debugTopBarSizeRow)
        let hide = try #require(settings.debugAddressHideRow)
        #expect(width.isHidden && size.isHidden && hide.isHidden)

        // Another window, the View menu or sync changes the place: all three rows follow.
        BrowserRootView.addressBarPlace = .always
        #expect(!width.isHidden && !size.isHidden && !hide.isHidden)
        BrowserRootView.addressBarPlace = .autohide
        #expect(!width.isHidden && !size.isHidden && !hide.isHidden)

        // The switches in the second window's Settings.
        let bar = settings.debugAddressBarToggle
        bar.isOn = false
        bar.onChange?(false)
        #expect(BrowserRootView.addressBarPlace == .off)
        #expect(width.isHidden && size.isHidden && hide.isHidden)
        bar.isOn = true
        bar.onChange?(true)
        #expect(BrowserRootView.addressBarPlace == .always)
        #expect(!width.isHidden && !size.isHidden && !hide.isHidden)
        let autoHide = settings.debugAddressHideToggle
        autoHide.isOn = true
        autoHide.onChange?(true)
        #expect(BrowserRootView.addressBarPlace == .autohide)
        #expect(!width.isHidden && !size.isHidden && !hide.isHidden)
    }

    @Test func wideTakesTheBarsRoomUpToItsLimit() throws {
        let narrow = bar(width: 900, Self.topic), large = bar(width: 1800, Self.topic)
        let standard = large.pill.frame.width
        #expect(standard < 400)
        Self.with([AddressOptions.wideKey: true]) {
            for bar in [narrow, large] { bar.needsLayout = true; bar.layoutSubtreeIfNeeded() }
            #expect(large.pill.frame.width == PaneHeaderView.addressWideWidth)
            #expect(narrow.pill.frame.width > 700 && narrow.pill.frame.width < 900)
            for bar in [narrow, large] {
                for view in bar.subviews where view !== bar.pill && !view.isHidden && view is IconButton {
                    #expect(!view.frame.intersects(bar.pill.frame), "clear of the buttons")
                }
                #expect(bar.bounds.contains(bar.pill.frame))
            }
        }
        large.layoutSubtreeIfNeeded()
        #expect(large.pill.frame.width == standard, "back at once")
    }

    // MARK: The star

    @Test func theStarComesWithThePointerAndStaysForAPinnedPage() {
        let address = field(Self.topic)
        address.setSaved(false, canSave: true)
        #expect(address.showsStar && !address.saveButton.hidesGlyph)
        Self.with(Self.hover) {
            address.layoutSubtreeIfNeeded()
            #expect(!address.showsStar && address.saveButton.hidesGlyph)
            address.isHovered = true
            #expect(!address.saveButton.hidesGlyph)
            address.isHovered = false
            #expect(address.saveButton.hidesGlyph)
            address.setSaved(true, canSave: true)
            address.layoutSubtreeIfNeeded()
            #expect(!address.saveButton.hidesGlyph, "pinned: always")
        }
        address.setSaved(false, canSave: true)
        #expect(!address.saveButton.hidesGlyph)
    }

    @Test func theHiddenStarKeepsItsPlaceForTheKeyboardAndTakesNoClicks() throws {
        InteractiveView.debugKeyboardAccess = true
        defer { InteractiveView.debugKeyboardAccess = false }
        try Self.with(Self.hover) {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 60), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let address = field(Self.topic, width: 300)
            try #require(window.contentView).addSubview(address)
            address.setSaved(false, canSave: true)
            address.saveButton.onClick = { _ in }
            address.layoutSubtreeIfNeeded()
            let star = address.saveButton, text = label(in: address)
            let middle = NSPoint(x: star.frame.midX, y: star.frame.midY)
            #expect(!star.isHidden && star.isAccessibilityElement())
            #expect(address.hitTest(middle) === address)
            #expect(text.frame.maxX > star.frame.minX, "the site has its room")
            #expect(star.acceptsFirstResponder && window.makeFirstResponder(star))
            address.layoutSubtreeIfNeeded()
            #expect(!star.hidesGlyph && text.frame.maxX - Label.inset <= star.frame.minX + 0.5)
            #expect(address.hitTest(middle) === star)
            window.makeFirstResponder(nil)
            #expect(star.hidesGlyph)
        }
    }

    @Test func theOtherButtonsStayPutAsTheStarComes() {
        Self.with(Self.hover) {
            let address = field(Self.topic)
            address.setSaved(false, canSave: true)
            address.setPins(["a", "b"].map { AddressView.Pin(id: $0, image: nil, label: $0, badge: "", action: { _ in }, menu: { nil }) }, animated: false)
            address.layoutSubtreeIfNeeded()
            @MainActor func frames() -> [NSRect] {
                [address.siteControlsButton.frame, address.pinButton(for: "a")?.frame ?? .zero, address.pinButton(for: "b")?.frame ?? .zero, address.saveButton.frame]
            }
            let was = frames()
            address.isHovered = true
            address.layoutSubtreeIfNeeded()
            let now = frames()
            #expect(now == was)
            // First of them, so it leaves no gap.
            #expect(was[3].maxX < was[1].minX && was[2].maxX < was[0].minX)
        }
    }

    @Test func theBarsAddressKeepsItsWidthAsTheStarComes() throws {
        try Self.with(Self.hover) {
            let star = PaneHeaderView.button("star", toolTip: "Pin Page")
            let bar = bar(Self.topic, star: star), pill = bar.pill
            pill.layoutSubtreeIfNeeded()
            let was = pill.frame, text = label(in: pill).frame
            #expect(star.hidesGlyph)
            #expect(pill.hitTest(NSPoint(x: pill.frame.minX + star.frame.midX, y: pill.frame.midY)) === pill)
            // The site in the field's middle.
            #expect(abs(text.midX - pill.bounds.midX) <= 0.5)
            pill.isHovered = true
            bar.layoutSubtreeIfNeeded()
            pill.layoutSubtreeIfNeeded()
            #expect(!star.hidesGlyph && pill.frame == was)
            #expect(label(in: pill).frame == text, "the site doesn't move")
            pill.isHovered = false
            bar.showPin(true, pinned: true)
            pill.layoutSubtreeIfNeeded()
            #expect(!star.hidesGlyph && pill.frame == was)
        }
    }

    /// The star always there: the site is in the field's middle all the same, where it is with the star on hover (#1057).
    @Test func theBarsAddressIsInItsMiddleBesideTheStar() {
        func site() -> CGFloat {
            let star = PaneHeaderView.button("star", toolTip: "Pin Page")
            let bar = bar(Self.topic, star: star), pill = bar.pill
            bar.isOverPage = true
            bar.layoutSubtreeIfNeeded()
            pill.layoutSubtreeIfNeeded()
            #expect(pill.frame.width == PaneHeaderView.addressMaxWidth)
            #expect(abs(label(in: pill).frame.midX - pill.bounds.midX) <= 0.5)
            #expect(label(in: pill).frame.maxX - Label.inset <= star.frame.minX, "clear of the star")
            return label(in: pill).frame.midX - pill.bounds.midX
        }
        let always = site()
        Self.with(Self.hover) { #expect(site() == always) }
    }

    // MARK: Kept

    @Test func theChoicesTravelAndStartAsTheyWere() {
        #expect(!AddressOptions.showsFull && !AddressOptions.isWide && !AddressOptions.starOnHover)
        for key in [AddressOptions.fullKey, AddressOptions.wideKey, AddressOptions.starKey] {
            #expect(ZigzagBackup.settingKeys.contains(key) && SyncPreferences.owner(key).carried, "\(key)")
        }
    }
}
