import AppKit
import Testing
import WebKit
@testable import Zigzag

/// Pictures of the small sheets, cards and notices with no shots elsewhere, light and dark, drawn from the window's
/// layers; written to build/test-logs/shots as `surface-<name>-<light|dark>.png`.
@MainActor @Suite(.serialized)
struct SmallSurfaceShots {
    private func pump(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    private func window(dark: Bool, title: String = "Example") -> (BrowserWindowController, Tab, () -> Void) {
        let library = Library.shared.snapshot
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tab = Tab(url: URL(string: "https://example.com/")!, title: title, spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 680))
        controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        controller.root.frame = NSRect(x: 0, y: 0, width: 1000, height: 680)
        controller.root.layoutSubtreeIfNeeded()
        return (controller, tab, {
            controller.window?.close()
            manager.invalidate()
            Library.shared.restore(library)
        })
    }

    private func shoot(_ name: String, _ open: (BrowserWindowController, Tab, NSView) throws -> Void) throws {
        for dark in [false, true] {
            let (controller, tab, done) = window(dark: dark)
            defer { done() }
            let host = try #require(controller.window?.contentView)
            try open(controller, tab, host)
            pump(0.7)
            try PanelPolishShots.savePNG(try PanelPolishShots.render(host), "surface-\(name)-\(dark ? "dark" : "light")")
            for sheet in host.subviews.compactMap({ $0 as? FormSheet }) { sheet.close(); sheet.removeFromSuperview() }
        }
    }

    @Test func formSheets() throws {
        let space = Library.shared.spaces[0].id
        let url = URL(string: "https://example.com/")!
        try shoot("live-folder") { controller, _, _ in LiveFolderSheet.show(in: controller) }
        try shoot("space-rule") { _, _, host in _ = SiteRouteSheet.edit(SiteRoutes.Route(site: "example.com", spaceID: space), in: host, isNew: true) }
        try shoot("kept-cookies") { _, _, host in _ = KeptCookiesSheet.add(in: host, profile: Profiles.shared.default.id) }
        try shoot("development-site") { _, _, host in _ = DevelopmentSiteSheet.add(in: host) }
        try shoot("page-size") { _, _, host in _ = PageSizeSheet.add(in: host) }
        try shoot("new-profile") { _, _, host in _ = ProfileSheets.new(in: host) }
        try shoot("user-agent") { _, tab, host in _ = SiteUserAgents.showCustomSheet(for: url, in: host, tab: tab) }
        try shoot("save-place") { _, _, host in _ = SavePlaceSheet.show(page: .init(url: url, title: "Example"), spaceID: space, in: host) { _ in } }
        try shoot("site-search") { _, _, host in _ = SiteSearchSheet.show(.new, in: host) }
        try shoot("phone-link") { _, _, host in _ = PhoneLinkSheet.show(in: host, url: URL(string: "http://192.168.1.20:3000/")!) {} }
        try shoot("site-style") { controller, tab, _ in _ = SiteStyleSheet.show(for: tab, in: controller) }
        try shoot("web-app-install") { controller, tab, _ in WebAppInstallSheet.show(for: tab, in: controller) }
    }

    /// The header's symbol picture in a sheet, if it has one.
    private func headerPicture(_ sheet: FormSheet) -> NSRect? {
        sheet.header.subviews.compactMap { $0 as? NSImageView }.first { !$0.isHidden && $0.image != nil }?.frame
    }

    /// Custom User Agent: the whole agent shows in a wrapping field, and its title has the symbol its siblings have.
    @Test func userAgentSheetMeasured() throws {
        let url = URL(string: "https://example.com/")!
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 680))
        let sheet = SiteUserAgents.showCustomSheet(for: url, in: host, tab: nil)
        let sibling = KeptCookiesSheet.add(in: host, profile: Profiles.shared.default.id)
        defer { [sheet, sibling].forEach { $0.close(); $0.removeFromSuperview() } }
        [sheet, sibling].forEach { $0.frame = host.bounds; $0.layoutSubtreeIfNeeded() }
        let picture = try #require(headerPicture(sheet), "no icon at the title")
        #expect(picture == headerPicture(sibling), "icon \(picture), sibling's \(String(describing: headerPicture(sibling)))")
        let field = try #require(PanelPolishShots.all(sheet).compactMap { $0 as? MultilineField }.first)
        let text = try #require(PanelPolishShots.all(field).compactMap { $0 as? NSTextView }.first)
        let layout = try #require(text.layoutManager), container = try #require(text.textContainer)
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container).height
        let shown = try #require(text.enclosingScrollView).contentView.bounds.height
        // Wraps over more than one line, every line in view.
        #expect(used > NSLayoutManager().defaultLineHeight(for: Tokens.Font.body()) * 1.5, "one line: \(used)")
        #expect(used <= shown + 0.5, "agent needs \(used), field shows \(shown)")
    }

    /// Page size sheets: width and height fields as wide as the largest size, not the row.
    @Test func pageSizeFieldsMeasured() throws {
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 680))
        for sheet in [PageSizeSheet.add(in: host), PageSizeSheet.custom(in: host, current: CGSize(width: 393, height: 852)) { _ in }] {
            defer { sheet.close(); sheet.removeFromSuperview() }
            sheet.frame = host.bounds
            sheet.layoutSubtreeIfNeeded()
            let pair = try #require(PanelPolishShots.all(sheet).compactMap { $0 as? SizeFields }.first)
            pair.layoutSubtreeIfNeeded()
            let fields = pair.subviews.compactMap { $0 as? FilledField }
            #expect(fields.count == 2)
            let widest = "\(PageSizes.limits.upperBound)"
            for field in fields {
                #expect(field.frame.width == SizeFields.fieldWidth, "field \(field.frame.width) wide")
                let ink = ceil((widest as NSString).size(withAttributes: [.font: field.field.font ?? Tokens.Font.body()]).width)
                #expect(ink <= field.field.frame.width, "\(widest) needs \(ink), field text has \(field.field.frame.width)")
                #expect(field.frame.height == fields[0].frame.height && field.frame.minY == fields[0].frame.minY)
            }
            // Side by side inside the row, each far narrower than the row they used to fill.
            #expect(fields[1].frame.minX > fields[0].frame.maxX)
            #expect(fields[1].frame.maxX <= pair.frame.width, "\(fields[1].frame.maxX) of \(pair.frame.width)")
            #expect(SizeFields.fieldWidth < pair.frame.width / 2, "\(SizeFields.fieldWidth) of \(pair.frame.width)")
        }
    }

    /// The symbol on a card over the page: its ink starts at the card's margin, and `words` a step after it.
    private func expectSymbolOnMargin(_ card: NSView, _ symbol: String, _ words: String) throws {
        card.layoutSubtreeIfNeeded()
        // A panel holds its parts in its surface.
        let parts = card.subviews.flatMap(\.subviews)
        let picture = try #require(parts.compactMap { $0 as? NSImageView }.first { !$0.isHidden }, "no symbol: \(words)")
        let label = try #require(parts.compactMap { $0 as? Label }.first { $0.stringValue == words }, "no words: \(words)")
        let size = Tokens.TypeSize.heading, ink = Tokens.Symbol.inkSize(symbol, size: size)
        let left = picture.frame.midX + Tokens.Symbol.inkOffset(symbol, size: size).width - ink.width / 2
        let gap = label.frame.minX + Label.inset - left - ink.width
        #expect(abs(left - CardOverThePage.pad) <= Tokens.Space.x1, "\(words): the symbol starts \(left) in")
        #expect(abs(gap - Tokens.Space.x3) <= Tokens.Space.x1, "\(words): \(gap) from the symbol to the words")
    }

    @Test func notices() throws {
        try shoot("script-running") { controller, tab, _ in _ = NoticeCard.show(ScriptNotice(script: "resize-photos.sh", state: .running), tab: tab, in: controller) }
        try shoot("script-failed") { controller, tab, _ in
            let notice = ScriptNotice(script: "resize-photos.sh", state: .failed("convert: unable to open image 'IMG_2041.HEIC'"))
            try expectSymbolOnMargin(NoticeCard.show(notice, tab: tab, in: controller), notice.symbol, notice.title)
        }
        try shoot("updated-note") { controller, _, _ in WhatsNewOffer.show(in: controller) }
        try shoot("web-store-offer") { controller, _, _ in WebStoreOffer.show("abcdefghijklmnopabcdefghijklmnop", in: controller) }
        WebStoreOffer.hide()
        try shoot("permission-toast") { controller, _, _ in
            Toast.show(PermissionToast.line(remembered: true), symbol: PermissionToast.symbol("camera"), duration: 60, owner: controller.root.overlay, in: controller)
        }
    }

    /// A running script's Z is the size of a toast's, in the middle of where its result's mark comes.
    @Test func aRunningScriptsMarkIsSmall() throws {
        let (controller, tab, done) = window(dark: false)
        defer { done() }
        let card = NoticeCard.show(ScriptNotice(script: "resize-photos.sh", state: .running), tab: tab, in: controller)
        pump(0.4)
        card.layoutSubtreeIfNeeded()
        // A panel holds its parts in its surface.
        let parts = card.subviews.flatMap(\.subviews)
        let spinner = try #require(parts.compactMap { $0 as? Spinner }.first), picture = try #require(parts.compactMap { $0 as? NSImageView }.first)
        #expect(!spinner.isHidden && picture.isHidden)
        #expect(spinner.frame.size == NSSize(width: Tokens.Metric.favicon, height: Tokens.Metric.favicon))
        #expect(spinner.frame.midX == picture.frame.midX && spinner.frame.midY == picture.frame.midY)
    }

    /// The store bar's line is never cut short (#774): every line it can show, in every language, at the narrowest
    /// window, a middle one and a wide one, wraps or widens the bar until all of it shows.
    @Test func webStoreOfferLineFits() throws {
        let lines = ["Downloading…", "Review what it can do, then Add", "Adding to Zigzag…",
                     "Added. Find it in Site Controls, by the address.", "This extension isn’t in the Chrome Web Store anymore.",
                     "Couldn’t download this extension. Check your connection and try again.",
                     "This extension’s package couldn’t be verified, so it wasn’t installed.",
                     "This extension’s package is damaged, so it wasn’t installed.", "This extension doesn’t work in Zigzag yet.",
                     "The profile this was going to has been deleted. Nothing was added.", "A browser theme. Zigzag doesn’t use them."]
        let languages = Bundle.main.localizations.filter { $0 != "Base" }
        #expect(languages.count >= 13, "\(languages)")
        for width: CGFloat in [Tokens.Metric.windowMinSize.width, 760, 1000] {
            let (controller, _, done) = window(dark: false)
            defer { WebStoreOffer.hide(); done() }
            controller.window?.setContentSize(NSSize(width: width, height: 680))
            controller.root.frame = NSRect(x: 0, y: 0, width: width, height: 680)
            controller.root.sidebarWidth = Tokens.Metric.sidebarMinWidth
            controller.root.layoutSubtreeIfNeeded()
            WebStoreOffer.show("abcdefghijklmnopabcdefghijklmnop", in: controller)
            let offer = try #require(WebStoreOffer.debugCurrent)
            let card = controller.root.cardFrame
            for language in languages {
                let bundle = try #require(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)))
                let t = { (key: String) in bundle.localizedString(forKey: key, value: nil, table: nil) }
                for key in lines {
                    for button in [nil, t("Try Again"), t("Add to Zigzag")] {
                        let text = t(key)
                        WebStoreOffer.debugSay(text, button: button)
                        offer.layoutSubtreeIfNeeded()
                        let line = offer.debugLine
                        // What the label's own cell draws at its width, every line.
                        let cell = try #require(line.cell)
                        let needs = ceil(cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: line.frame.width, height: 10_000)).height)
                        let tag = "\(language) at \(width): \(text)"
                        #expect(line.frame.height >= needs, "\(tag): \(line.frame.height) tall, needs \(needs)")
                        #expect(line.fitsOneLine(line.frame.width) || line.maximumNumberOfLines == 0, "\(tag): cut to one line")
                        #expect(line.frame.maxY <= offer.bounds.height - Tokens.Space.x2, "\(tag): below the bar")
                        if button != nil { #expect(line.frame.maxX <= offer.debugButton.frame.minX, "\(tag): under the button") }
                        #expect(offer.frame.minX >= card.minX && offer.frame.maxX <= card.maxX, "\(tag): \(offer.frame) out of \(card)")
                    }
                }
            }
        }
    }

    /// The store bar claims nothing about an extension before you add it: its name alone, in the middle of the bar.
    @Test func webStoreOfferOpensWithTheNameAlone() throws {
        let (controller, _, done) = window(dark: false)
        defer { WebStoreOffer.hide(); done() }
        WebStoreOffer.show("abcdefghijklmnopabcdefghijklmnop", in: controller)
        let offer = try #require(WebStoreOffer.debugCurrent)
        func isAlone(_ when: String) {
            offer.layoutSubtreeIfNeeded()
            #expect(offer.debugLine.isHidden && !offer.debugButton.isHidden, "\(when)")
            #expect(offer.debugName.frame.minY == offer.debugName.centeredY(in: offer.bounds.height), "\(when): \(offer.debugName.frame) in \(offer.bounds)")
        }
        isAlone("open")
        WebStoreOffer.debugStage(.downloading)
        offer.layoutSubtreeIfNeeded()
        #expect(!offer.debugLine.isHidden && offer.debugLine.frame.minY >= offer.debugName.frame.maxY)
        WebStoreOffer.debugStage(.cancelled)
        isAlone("after Cancel")
    }

    /// The store bar has the size and insets of the other cards over a page.
    @Test func webStoreOfferHasTheCardsMeasures() throws {
        let (controller, _, done) = window(dark: false)
        defer { WebStoreOffer.hide(); done() }
        WebStoreOffer.show("abcdefghijklmnopabcdefghijklmnop", in: controller)
        let offer = try #require(WebStoreOffer.debugCurrent)
        offer.layoutSubtreeIfNeeded()
        let pad = CardOverThePage.pad, side = CardOverThePage.iconSide
        #expect(offer.frame.size == NSSize(width: CardOverThePage.width, height: pad * 2 + side))
        // A panel holds its parts in its surface.
        let parts = offer.subviews.flatMap(\.subviews)
        let picture = try #require(parts.compactMap { $0 as? NSImageView }.first { !$0.isHidden })
        #expect(picture.frame == NSRect(x: pad, y: pad, width: side, height: side))
        #expect(offer.debugName.frame.minX + Label.inset == pad + side + Tokens.Space.x3)
        let close = try #require(parts.compactMap { $0 as? IconButton }.first)
        #expect(close.frame.maxX == offer.bounds.maxX - Tokens.Space.x2)
    }

    /// A long name is cut before the button, and the bar is as wide in each step.
    @Test func webStoreOfferKeepsItsWidthWithALongName() throws {
        let (controller, _, done) = window(dark: false, title: "Grammarly: AI Writing Assistant and Grammar Checker App - Chrome Web Store")
        defer { WebStoreOffer.hide(); done() }
        WebStoreOffer.show("abcdefghijklmnopabcdefghijklmnop", in: controller)
        let offer = try #require(WebStoreOffer.debugCurrent)
        #expect(offer.frame.width == CardOverThePage.width, "open: \(offer.frame)")
        let stages: [BrowserWindowController.InstallStage] = [.downloading, .adding, .cancelled]
        for stage in stages {
            WebStoreOffer.debugStage(stage)
            #expect(offer.frame.width == CardOverThePage.width, "\(stage): \(offer.frame)")
        }
        offer.layoutSubtreeIfNeeded()
        #expect(!offer.debugName.fitsOneLine(offer.debugName.frame.width))
        #expect(offer.debugName.frame.maxX <= offer.debugButton.frame.minX)
    }

    /// The store bar offers Try Again only where the store or WebKit could answer differently the next time.
    @Test func webStoreOfferTriesAgainOnlyWhereItCanHelp() throws {
        let (controller, _, done) = window(dark: false)
        defer { WebStoreOffer.hide(); done() }
        WebStoreOffer.show("abcdefghijklmnopabcdefghijklmnop", in: controller)
        let offer = try #require(WebStoreOffer.debugCurrent)
        let failures: [(ExtensionStore.InstallError, Bool)] = [(.download, true), (.notListed, false), (.verification, true), (.unsupported, false), (.unpack, true)]
        for (error, helps) in failures {
            WebStoreOffer.debugStage(.failed(error.message, canRetry: error.canRetry))
            #expect(offer.debugButton.isHidden == !helps, "\(error)")
            #expect(offer.debugLine.stringValue == error.message)
        }
        // The profile went away meanwhile: another press adds it to the one you're in.
        WebStoreOffer.debugStage(.failed("Nothing was added."))
        #expect(!offer.debugButton.isHidden)
    }

    @Test func webStoreOfferNotListedShot() throws {
        let error = ExtensionStore.InstallError.notListed
        try shoot("web-store-offer-not-listed") { controller, _, _ in
            WebStoreOffer.show("abcdefghijklmnopabcdefghijklmnop", in: controller)
            WebStoreOffer.debugStage(.failed(error.message, canRetry: error.canRetry))
        }
        WebStoreOffer.hide()
        // The narrowest window: the line wraps and the bar grows.
        try shoot("web-store-offer-narrow") { controller, _, _ in
            let width = Tokens.Metric.windowMinSize.width
            controller.window?.setContentSize(NSSize(width: width, height: 680))
            controller.root.frame = NSRect(x: 0, y: 0, width: width, height: 680)
            controller.root.sidebarWidth = Tokens.Metric.sidebarMinWidth
            controller.root.layoutSubtreeIfNeeded()
            WebStoreOffer.show("abcdefghijklmnopabcdefghijklmnop", in: controller)
            WebStoreOffer.debugStage(.failed(error.message, canRetry: error.canRetry))
        }
        WebStoreOffer.hide()
    }

    @Test func permissionQuestion() async throws {
        for dark in [false, true] {
            let (controller, tab, done) = window(dark: dark)
            defer { done() }
            let host = try #require(controller.window?.contentView)
            let cancel = QuestionCancellation()
            let asking = Task { await PermissionPrompt.ask(host: "example.com", origin: "https://example.com", what: "your camera", symbol: "video.fill",
                                                           in: controller, tab: tab, title: "Use your camera", cancellation: cancel) }
            try await Task.sleep(for: .milliseconds(900))
            pump(0.3)
            try PanelPolishShots.savePNG(try PanelPolishShots.render(host), "surface-permission-\(dark ? "dark" : "light")")
            let card = try #require(PanelPolishShots.all(host).compactMap { $0 as? PermissionPrompt }.first)
            try expectSymbolOnMargin(card, "video", "Use your camera?")
            cancel.cancel()
            _ = await asking.value
        }
    }

    /// An AI app's upload question with ten files, in a wide window and in the narrowest: every name on the card.
    @Test func uploadQuestion() async throws {
        let names = (1...9).map { "IMG_204\($0).HEIC" } + ["Quarterly report for the whole finance team, final signed version.pdf"]
        let files = names.map { MCPUploadFiles.File(url: URL(fileURLWithPath: "/tmp/\($0)"), name: $0, size: 1, type: "image/heic") }
        for dark in [false, true] {
            for narrow in [false, true] {
                let (controller, tab, done) = window(dark: dark)
                defer { done() }
                if narrow {
                    let width = Tokens.Metric.windowMinSize.width
                    controller.window?.setContentSize(NSSize(width: width, height: 680))
                    controller.root.frame = NSRect(x: 0, y: 0, width: width, height: 680)
                    controller.root.sidebarWidth = Tokens.Metric.sidebarMinWidth
                    controller.root.layoutSubtreeIfNeeded()
                }
                let host = try #require(controller.window?.contentView)
                let asking = Task { await MCPUpload.ask(client: MCPClient(key: "shots", name: "Notes Helper"), origin: "https://example.com",
                                                        site: "example.com", files: files, tab: tab, in: controller) { true } }
                try await Task.sleep(for: .milliseconds(900))
                pump(0.3)
                try PanelPolishShots.savePNG(try PanelPolishShots.render(host), "surface-upload\(narrow ? "-narrow" : "")-\(dark ? "dark" : "light")")
                let card = try #require(PanelPolishShots.all(host).compactMap { $0 as? PermissionPrompt }.first)
                let list = try #require(card.subviews.flatMap(\.subviews).compactMap { $0 as? Label }.first { $0.stringValue == names.joined(separator: "\n") })
                #expect(list.frame.height >= Label("Hg", font: Tokens.Font.small()).lineHeight * CGFloat(names.count), "\(list.frame)")
                #expect(controller.promptOverlay.bounds.contains(card.frame), "\(card.frame)")
                PermissionPrompt.debugAnswer(nil, in: controller)
                _ = await asking.value
            }
        }
    }

    @Test func signInCard() throws {
        for dark in [false, true] {
            let request = SignInRequests.Pending(client: MCPClient(key: "k", name: "Notes Helper"), site: "google.com",
                                                 reason: "I need your calendar to find a free afternoon.",
                                                 sources: [(Profiles.shared.default, 9)])
            let card = SignInCard(frame: .zero)
            card.fill(request, profile: 0)
            let width: CGFloat = 460
            let (window, host) = PanelPolishShots.host(NSSize(width: width, height: card.height(for: width)), dark: dark)
            defer { window.close() }
            card.frame = NSRect(x: 24, y: 24, width: width, height: card.height(for: width))
            host.addSubview(card)
            pump(0.2)
            try PanelPolishShots.save(host, "sign-in-card", dark: dark)
            try expectSymbolOnMargin(card, "person.badge.key", card.debugQuestion)
            // On the question's line, by its caps.
            let parts = card.subviews.flatMap(\.subviews)
            let picture = try #require(parts.compactMap { $0 as? NSImageView }.first)
            let question = try #require(parts.compactMap { $0 as? Label }.first)
            let caps = question.capsSpan
            #expect(abs(picture.frame.midY - question.frame.minY - (caps.top + caps.bottom) / 2) <= 0.5)
        }
    }

    @Test func passwordMenu() throws {
        let origin = try #require(Origin(URL(string: "https://example.com")))
        func login(_ name: String) -> Credential {
            Credential(id: UUID(), origin: origin, username: name, title: "", notes: "", otpAuth: "", created: Date(), modified: Date())
        }
        for dark in [false, true] {
            let menu = AutofillMenu(items: [.login(login("student@example.com")), .login(login("work@example.com")), .generate, .systemPasswords], origin: origin)
            let width: CGFloat = 300
            let (window, host) = PanelPolishShots.host(NSSize(width: width, height: menu.contentHeight), dark: dark)
            defer { window.close() }
            menu.frame = NSRect(x: 24, y: 24, width: width, height: menu.contentHeight)
            host.addSubview(menu)
            menu.debugHover(0, true)
            pump(0.3)
            try PanelPolishShots.save(host, "password-menu", dark: dark)
        }
    }

    @Test func captureToolbar() throws {
        for (name, capture) in [("capture-toolbar", false), ("capture-toolbar-drawn", true)] {
            for dark in [false, true] {
                let bar = CaptureToolbar(frame: .zero)
                bar.showsCapture = capture
                bar.mode = .area
                let h = Tokens.Metric.controlHeight + (Tokens.Space.x1 + 2) * 2
                let w = bar.fittingWidth(compact: false)
                let (window, host) = PanelPolishShots.host(NSSize(width: w, height: h + 40), dark: dark)
                defer { window.close() }
                bar.frame = NSRect(x: 24, y: 24, width: w, height: h)
                host.addSubview(bar)
                let tag = CaptureSizeTag(frame: .zero)
                tag.text = "640 × 480"
                tag.frame = NSRect(origin: NSPoint(x: 24, y: 24 + h + 12), size: tag.fittingSize)
                host.addSubview(tag)
                pump(0.2)
                try PanelPolishShots.save(host, name, dark: dark)
                let parts = PanelPolishShots.all(bar)
                let visible = try #require(parts.compactMap { $0 as? CaptureButton }.max { $0.frame.minX < $1.frame.minX }).frame
                let cancel = try #require(parts.first { $0 is IconButton }).frame
                let lines = parts.filter { $0 is ColorView && $0.frame.width == 1 && !$0.isHidden }.map(\.frame)
                if capture {
                    // Capture stands apart from Visible by its fill, with no line beside it.
                    let pill = try #require(parts.first { $0 is PillButton }).frame
                    #expect(lines.count == 1 && lines[0].maxX < visible.minX, "\(name) \(lines)")
                    #expect(pill.minX - visible.maxX == Tokens.Space.x2 && pill.maxX < cancel.minX, "\(name) \(visible) \(pill) \(cancel)")
                } else {
                    #expect(lines.count == 2 && lines[1].minX > visible.maxX && lines[1].maxX < cancel.minX, "\(name) \(lines)")
                }
            }
        }
    }

    @Test func miniLinksNote() throws {
        for dark in [false, true] {
            let (window, host) = PanelPolishShots.host(NSSize(width: 480, height: 300), dark: dark, margin: 0)
            defer { window.close() }
            let note = MiniLinksNote(accent: .controlAccentColor)
            note.anchor = { NSRect(x: 420, y: 8, width: 28, height: 28) }
            note.show(over: host)
            pump(0.6)
            try PanelPolishShots.save(host, "mini-links-note", dark: dark)
        }
    }

    /// Report a Problem's list in German and Russian, light and dark: every title and line whole on its row.
    @Test func reportListTranslated() throws {
        for language in ["de", "ru"] {
            let bundle = try #require(Bundle(path: Bundle.main.path(forResource: language, ofType: "lproj") ?? ""))
            func word(_ key: String) -> String { bundle.localizedString(forKey: key, value: nil, table: nil) }
            for dark in [false, true] {
                let rows = [
                    ReportChannelRow(symbol: "envelope", title: word("Email Report"), detail: word("Opens your mail app with the report attached."), trailing: "arrow.up.right"),
                    ReportChannelRow(symbol: "at", title: word("Copy Address"), detail: Feedback.address, trailing: "doc.on.doc"),
                    ReportChannelRow(symbol: "exclamationmark.bubble", title: word("Report on GitHub"), detail: word("Opens a new public issue in a tab."), trailing: "arrow.up.right"),
                    ReportChannelRow(symbol: "doc.text", title: word("Show Report in Finder"), detail: word("Read it first, or drag it into an email or a GitHub issue."), trailing: "arrow.up.right"),
                ]
                #expect(word("Show Report in Finder") != "Show Report in Finder", "\(language) not translated")
                let list = ReportChannelList(rows)
                let width = Tokens.Dialog.wideWidth - Tokens.Dialog.padding * 2
                let (window, host) = PanelPolishShots.host(NSSize(width: width, height: list.height(for: width)), dark: dark)
                defer { window.close() }
                list.frame = NSRect(x: 24, y: 24, width: width, height: list.height(for: width))
                host.addSubview(list)
                list.layoutSubtreeIfNeeded()
                rows[1].showCopied()
                list.layoutSubtreeIfNeeded()
                for row in rows {
                    for label in PanelPolishShots.all(row).compactMap({ $0 as? Label }) where !label.isHidden {
                        if label.maximumNumberOfLines == 1 {
                            #expect(label.inkWidth <= label.frame.width - Label.inset * 2 + 0.5, "\(language) \(label.stringValue) cut in \(label.frame.width)")
                        } else {
                            // A line that wraps gets the height its lines take.
                            let needed = label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: label.frame.width, height: 1000)).height ?? 0
                            #expect(needed <= label.frame.height + 0.5, "\(language) \(label.stringValue) needs \(needed) in \(label.frame.height)")
                        }
                    }
                }
                try PanelPolishShots.save(host, "report-list-\(language)", dark: dark)
            }
        }
    }

    /// A main button saying "Copied" keeps its accent look, and a click while it says so does nothing.
    @Test func flashKeepsTheLook() throws {
        for dark in [false, true] {
            let (window, host) = PanelPolishShots.host(NSSize(width: 260, height: 32), dark: dark)
            defer { window.close() }
            var clicks = 0
            let rest = PillButton(title: "Copy Address", style: .prominent)
            let flashing = PillButton(title: "Copy Address", style: .prominent)
            flashing.onClick = { _ in clicks += 1 }
            rest.frame = NSRect(x: 24, y: 24, width: 120, height: 32)
            flashing.frame = NSRect(x: 154, y: 24, width: 120, height: 32)
            [rest, flashing].forEach(host.addSubview)
            flashing.flash("Copied")
            #expect(flashing.isEnabled)
            let click = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            flashing.onClick?(click)
            #expect(clicks == 0)
            pump(0.1)
            try PanelPolishShots.save(host, "flash-copied", dark: dark)
        }
    }

    /// The note after an update waits while the getting-started guide is up, or begun and not ended.
    /// Every text push button is a capsule, whatever its size or look; an icon-only one a circle.
    @Test func textButtonsAreCapsules() throws {
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        host.wantsLayer = true
        var buttons: [NSView] = []
        for style in [PillButton.Style.plain, .quiet, .prominent] {
            buttons.append(PillButton(title: "Open", style: style))
            buttons.append(PillButton(symbol: "plus", style: style))
        }
        buttons.append(TextButton(title: "Show All"))
        buttons.append(TextButton.form("Choose…"))
        buttons.append(RestartPill(title: "Restart"))
        buttons.append(TactileButton(title: "Continue"))
        for (i, height) in [20, 24, 28, 30, 32, 36, 44].map(CGFloat.init).enumerated() {
            for (j, button) in buttons.enumerated() {
                let width = button is PillButton && (button as? PillButton)?.title.isEmpty == true ? height : 90
                button.frame = NSRect(x: CGFloat(j % 6) * 96, y: CGFloat(i) * 2, width: width, height: height)
                host.addSubview(button)
                host.layoutSubtreeIfNeeded()
                #expect(abs((button.layer?.cornerRadius ?? 0) - height / 2) < 0.01, "\(type(of: button)) at \(height): \(button.layer?.cornerRadius ?? 0)")
            }
        }
        PanelPolishShots.expectCapsuleButtons(in: host)
    }

    @Test func updatedNoteWaitsForTheGuide() throws {
        let name = "SmallSurfaceShots-guide-\(UUID().uuidString)"
        let saved = Tutorial.store
        Tutorial.store = UserDefaults(suiteName: name)!
        defer {
            Tutorial.store.removeScratchSuite(name)
            Tutorial.store = saved
        }
        let (controller, _, done) = window(dark: false)
        defer { done() }
        Tutorial.done = []
        Tutorial.isHidden = false
        #expect(!GuidedTour.holdsTheWindow, "not begun")
        GuidedTour.start(in: controller)
        pump(0.2)
        #expect(GuidedTour.holdsTheWindow, "the guide is up")
        GuidedTour.debugCurrent?.removeFromSuperview()
        Tutorial.done = ["newTab"]
        #expect(GuidedTour.holdsTheWindow, "begun and not ended: it picks up again")
        Tutorial.isHidden = true
        #expect(!GuidedTour.holdsTheWindow, "ended")
    }

    @Test func updateCard() throws {
        for (name, state) in [("downloading", UpdateCardState.downloading(version: "1.0.1", received: 31_000_000, total: 88_000_000)),
                              ("ready", .ready(version: "1.0.1")), ("available", .available(version: "1.0.1"))] {
            for dark in [false, true] {
                let (window, host) = PanelPolishShots.host(NSSize(width: 240, height: UpdateCard.height(for: state)), dark: dark)
                defer { window.close() }
                let card = UpdateCard(frame: NSRect(x: 24, y: 24, width: 240, height: UpdateCard.height(for: state)))
                host.addSubview(card)
                card.show(state)
                pump(0.4)
                try PanelPolishShots.save(host, "update-card-\(name)", dark: dark)
            }
        }
    }
}
