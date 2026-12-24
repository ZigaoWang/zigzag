import AppKit
import Testing
import WebKit
@testable import Zigzag

/// The rules behind page dialogs, confirmations and the save-password offer: a dialog stays on the page that asked,
/// a destructive confirmation never goes ahead on Return, and a login is only offered once the site took it.
@MainActor
struct DialogPasswordFixesTests {
    // MARK: Saving a password only after the sign-in worked

    private func page(_ host: String?, form: Bool, filled: Bool = false) -> PasswordCapture.PageAfterLogin {
        PasswordCapture.PageAfterLogin(host: host, hasPasswordField: form, passwordFilled: filled)
    }

    @Test func signInThatWorkedIsOffered() {
        // On to a page without the form: signed in.
        #expect(PasswordCapture.verdict(loginHost: "github.com", page: page("github.com", form: false)) == .offer)
        // On to another site entirely (the app behind a sign-in service), even one with a password field.
        #expect(PasswordCapture.verdict(loginHost: "login.example.com", page: page("app.other.org", form: true)) == .offer)
        // Another host of the same site with no form, as sign-ins often hop from accounts. to www.
        #expect(PasswordCapture.verdict(loginHost: "accounts.example.com", page: page("www.example.com", form: false)) == .offer)
    }

    @Test func failedSignInIsDropped() {
        // The same form back, its password empty: the password was wrong.
        #expect(PasswordCapture.verdict(loginHost: "github.com", page: page("github.com", form: true)) == .drop)
        // Another host of the same site showing the form again is still a failed try, not another site.
        #expect(PasswordCapture.verdict(loginHost: "example.com", page: page("www.example.com", form: true)) == .drop)
    }

    @Test func unansweredSignInWaits() {
        // The password still typed in: the site hasn't answered yet.
        #expect(PasswordCapture.verdict(loginHost: "github.com", page: page("github.com", form: true, filled: true)) == .wait)
        // A page whose address isn't known yet judges by the form alone.
        #expect(PasswordCapture.verdict(loginHost: "github.com", page: page(nil, form: true, filled: true)) == .wait)
        #expect(PasswordCapture.verdict(loginHost: "github.com", page: page(nil, form: true)) == .drop)
    }

    // MARK: Confirmations

    private func action(_ keyCode: UInt16, _ modifiers: NSEvent.ModifierFlags = [], characters: String? = nil, destructive: Bool,
                        buttonFocused: Bool = false, confirmFocused: Bool = false) -> ConfirmSheet.KeyAction {
        ConfirmSheet.keyAction(keyCode: keyCode, modifiers: modifiers, characters: characters, destructive: destructive,
                               buttonFocused: buttonFocused, confirmFocused: confirmFocused)
    }

    @Test func returnNeverConfirmsSomethingDestructive() {
        #expect(action(36, destructive: true) == .swallow)
        #expect(action(76, destructive: true) == .swallow)
        // Not even with the destructive button focused by Tab: that takes Space.
        #expect(action(36, destructive: true, buttonFocused: true, confirmFocused: true) == .swallow)
        #expect(action(49, destructive: true, buttonFocused: true, confirmFocused: true) == .press)
        // Return on Cancel, reached with Tab, presses Cancel.
        #expect(action(36, destructive: true, buttonFocused: true, confirmFocused: false) == .press)
        // Escape always cancels.
        #expect(action(53, destructive: true) == .cancel)
    }

    @Test func returnConfirmsAnOrdinaryQuestion() {
        #expect(action(36, destructive: false) == .confirm)
        #expect(action(76, destructive: false) == .confirm)
        #expect(action(53, destructive: false) == .cancel)
    }

    @Test func nothingElseGetsPastTheSheet() {
        // ⌘W would close the tab behind it; typing would go into the page.
        #expect(action(13, .command, characters: "w", destructive: true) == .swallow)
        #expect(action(0, characters: "a", destructive: false) == .swallow)
        #expect(action(36, .command, destructive: false) == .swallow)
        // Space with nothing focused does nothing.
        #expect(action(49, destructive: false) == .swallow)
        // Tab moves between the sheet's buttons; ⌘Q still quits.
        #expect(action(48, destructive: true) == .moveFocus(backward: false))
        #expect(action(48, .shift, destructive: true) == .moveFocus(backward: true))
        #expect(action(12, .command, characters: "q", destructive: true) == .pass)
    }

    /// A question shown over `host`.
    private func question(in host: NSView, destructive: Bool = false, answer: @escaping (Bool) -> Void = { _ in }) throws -> ConfirmSheet {
        ConfirmSheet.show(in: host, title: "Clear history?", message: "Pages are forgotten.", confirmTitle: "Clear", destructive: destructive, completion: answer)
        return try #require(host.subviews.last as? ConfirmSheet)
    }

    private func testWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }

    /// On a Russian layout ⌘Q types ⌘Й, on a Greek one ⌘; and on a Hebrew one ⌘/: a question lets it through, and ⌘W
    /// (⌘Ц) stops there.
    @Test func theQuitKeyGetsPastTheSheetOnALayoutWithoutLatinLetters() throws {
        let window = testWindow(), host = try #require(window.contentView)
        defer { window.close() }
        let sheet = try question(in: host)
        defer { sheet.debugCancel() }
        for typed in ["й", ";", "/"] {
            let quit = try NSEvent.key(12, .command, typed: typed, in: window)
            #expect(sheet.handle(quit, in: window) === quit, "⌘\(typed)")
        }
        let close = try NSEvent.key(13, .command, typed: "ц", in: window)
        #expect(sheet.handle(close, in: window) == nil)
    }

    // MARK: Page dialogs

    /// Waits up to `seconds` for `condition`, running the main run loop.
    private func until(_ seconds: TimeInterval = 2, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func pageDialogWaitsOnItsOwnPageAndGoesWithIt() async throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        // A page whose tab isn't in front: not in any window.
        let page = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 600))
        let asking = Task { await PageDialogSheet.ask(in: window, title: "example.com says", message: "Hello", showsCancel: true,
                                                      offersBlock: false, page: page) }
        try await until { page.subviews.contains { $0 is PageDialogSheet } }
        // It sits on its page, not over the window (and so never over the sidebar or another tab's page).
        #expect(page.subviews.contains { $0 is PageDialogSheet })
        #expect(window.contentView?.subviews.contains { $0 is PageDialogSheet } != true)
        // Hidden: not showing (What's New may be up); in front: showing.
        #expect(!PageDialogSheet.isShowing(in: window))
        window.contentView?.addSubview(page)
        #expect(PageDialogSheet.isShowing(in: window))
        #expect(!PageDialogSheet.isShowing(in: NSWindow()))
        // Its tab closing answers it "cancel".
        PageDialogSheet.cancel(for: page)
        let result = await asking.value
        if case .cancelled = result {} else { Issue.record("expected cancelled, got \(result)") }
        // Visible: fades out, but stops counting as showing once answered.
        #expect(!PageDialogSheet.isShowing(in: window))
        try await until { !page.subviews.contains { $0 is PageDialogSheet } }
        #expect(!page.subviews.contains { $0 is PageDialogSheet })
    }

    /// What a page asks goes as another page takes its place, and what waits behind it is never shown (#1057).
    @Test(arguments: [false, true]) func anotherPageTakesThePagesQuestionsAway(popUp: Bool) async throws {
        var tab: Tab?
        let page: WKWebView, window: NSWindow
        if popUp {
            page = PopupWindowController.open(configuration: WKWebViewConfiguration(), features: WKWindowFeatures(), parent: nil, opener: nil)
            window = try #require(page.window)
        } else {
            let made = Tab(url: nil, spaceID: Library.shared.spaces[0].id)
            tab = made
            page = made.ensureWebView()
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.contentView?.addSubview(page)
        }
        defer {
            PageDialogSheet.cancel(for: page)
            tab?.close()
            window.close()
        }
        let questions = ["First", "Second"].map { title in
            Task { await PageDialogSheet.ask(in: window, title: title, message: "Hello", showsCancel: true, offersBlock: false, page: page) }
        }
        try await until { PageDialogSheet.isUp(on: page) }
        #expect(PageDialogSheet.isUp(on: page))
        page.loadHTMLString("<title>next</title>", baseURL: URL(string: "https://example.com/"))
        for _ in 0..<250 where page.title != "next" { try await Task.sleep(for: .milliseconds(20)) }
        #expect(page.title == "next")
        try #require(!PageDialogSheet.isUp(on: page), "still over the next page")
        for question in questions {
            let result = await question.value
            if case .left = result {} else { Issue.record("expected no answer, got \(result)") }
        }
        #expect(!PageDialogSheet.isUp(on: page))
    }

    private final class Said { var answer: PageDialogSheet.Result? }

    /// A page's dialog up over its page, the keyboard still on the page.
    private func withDialog(message: String = "Hello", fields: [PageDialogSheet.Field] = [], offersBlock: Bool = false,
                            choices: [PageDialogSheet.Choice] = [], remember: String? = nil,
                            _ body: (NSWindow, PageDialogSheet, Said) async throws -> Void) async throws {
        let window = testWindow(), page = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600)), said = Said()
        defer { window.close() }
        window.contentView?.addSubview(page)
        let asking = Task { said.answer = await PageDialogSheet.ask(in: window, title: "example.com says", message: message, fields: fields, showsCancel: true,
                                                                    offersBlock: offersBlock, page: page, choices: choices, remember: remember) }
        try await until { PageDialogSheet.isUp(on: page) }
        let sheet = try #require(page.subviews.first { $0 is PageDialogSheet } as? PageDialogSheet)
        // The sheet gives its first field the keyboard a moment after it comes up.
        try await Task.sleep(for: .milliseconds(50))
        #expect(window.makeFirstResponder(page))
        try await body(window, sheet, said)
        PageDialogSheet.cancel(for: page)
        await asking.value
    }

    /// Return, Continue or a double-click meant for the page sends no certificate: none counts in the question's first
    /// half second, and a held Return never does.
    @Test func aReturnMeantForThePageSendsNoCertificate() async throws {
        try await withDialog(choices: [.init(title: "Work ID", detail: ""), .init(title: "Home ID", detail: "")], remember: "Always") { window, sheet, said in
            let enter = try NSEvent.key(36, typed: "\r", in: window)
            let held = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                     characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: true, keyCode: 36))
            let rows = sheet.selfAndDescendants(of: InteractiveView.self).filter { $0.accessibilityRole() == .radioButton }
            let go = try #require(sheet.selfAndDescendants(of: DialogButtons.self).first?.trailing.last)
            sheet.shownAt = Date()
            #expect(sheet.handle(enter, in: window) == nil)
            try #require(rows.last).onDoubleClick?()
            _ = go.accessibilityPerformPress()
            sheet.shownAt = Date(timeIntervalSinceNow: -1)
            #expect(sheet.handle(held, in: window) == nil)
            try await Task.sleep(for: .milliseconds(50))
            try #require(said.answer == nil, "sent unread")
            #expect(sheet.handle(enter, in: window) == nil)
            try await until { said.answer != nil }
            guard case .chose(let index, _)? = said.answer else { Issue.record("no certificate sent"); return }
            #expect(index == 1)
        }
    }

    /// `body` with Full Keyboard Access on: Tab reaches buttons.
    private func withKeyboardAccess(_ body: () throws -> Void) rethrows {
        let access = InteractiveView.debugKeyboardAccess
        InteractiveView.debugKeyboardAccess = true
        defer { InteractiveView.debugKeyboardAccess = access }
        try body()
    }

    /// Return on the button with the focus ring is that button's, in a page's dialog; on the page it answers OK.
    @Test func returnPressesThePageDialogsFocusedButton() async throws {
        for cancels in [true, false] {
            try await withDialog(offersBlock: true) { window, sheet, said in
                let enter = try NSEvent.key(36, typed: "\r", in: window)
                let row = try #require(sheet.selfAndDescendants(of: DialogButtons.self).first)
                try withKeyboardAccess {
                    let block = try #require(row.leading.first), cancel = try #require(row.trailing.first)
                    guard cancels else { #expect(sheet.handle(enter, in: window) == nil); return }
                    for button in [block, cancel] {
                        #expect(window.makeFirstResponder(button))
                        #expect(sheet.handle(enter, in: window) === enter, "\(button.title)")
                    }
                    // Handed on, it presses Cancel.
                    window.firstResponder?.keyDown(with: enter)
                }
                try await until { said.answer != nil }
                switch said.answer {
                case .cancelled: #expect(cancels)
                case .confirmed: #expect(!cancels)
                default: Issue.record("\(String(describing: said.answer))")
                }
            }
        }
    }

    /// Typing with a page's dialog up doesn't reach the page underneath, with the keyboard on the page or on a button,
    /// which takes only Space. Shortcuts and F12 go on, and the dialog's own field takes what's typed in it.
    @Test func typingStaysOutOfThePageUnderADialog() async throws {
        let menu = NSApp.mainMenu ?? NSMenu(), hadMenu = NSApp.mainMenu != nil
        if !hadMenu { NSApp.mainMenu = menu }
        // No layout has this key, so nothing else answers to it.
        let item = NSMenuItem(title: "", action: nil, keyEquivalent: "\u{E123}")
        item.keyEquivalentModifierMask = .option
        menu.addItem(item)
        defer {
            menu.removeItem(item)
            if !hadMenu { NSApp.mainMenu = nil }
        }
        try await withDialog(fields: [.init(placeholder: "Name")]) { window, sheet, _ in
            let typed: [(UInt16, NSEvent.ModifierFlags, String)] = [(0, [], "a"), (51, [], "\u{7f}"), (125, [], "\u{F701}"), (37, .option, "\u{E124}")]
            let shortcuts: [(UInt16, NSEvent.ModifierFlags, String)] = [(13, .command, "w"), (111, [], "\u{F70F}"), (37, .option, "\u{E123}")]
            let space = try NSEvent.key(49, typed: " ", in: window)
            @MainActor func check(_ place: String) throws {
                for (code, modifiers, text) in typed {
                    let event = try NSEvent.key(code, modifiers, typed: text, in: window)
                    #expect(sheet.handle(event, in: window) == nil, "key \(code) on \(place)")
                }
                for (code, modifiers, text) in shortcuts {
                    let event = try NSEvent.key(code, modifiers, typed: text, in: window)
                    #expect(sheet.handle(event, in: window) === event, "key \(code) on \(place)")
                }
            }
            try check("the page")
            #expect(sheet.handle(space, in: window) == nil)
            try withKeyboardAccess {
                #expect(window.makeFirstResponder(try #require(sheet.selfAndDescendants(of: DialogButtons.self).first?.trailing.first)))
                try check("Cancel")
                #expect(sheet.handle(space, in: window) === space)
            }
            #expect(window.makeFirstResponder(try #require(sheet.selfAndDescendants(of: FilledField.self).first).field))
            for (code, modifiers, text) in typed {
                let event = try NSEvent.key(code, modifiers, typed: text, in: window)
                #expect(sheet.handle(event, in: window) === event, "key \(code) in the field")
            }
        }
    }

    /// Tab from the page goes into its dialog and round what's there, never back out.
    @Test func tabGoesRoundAPageDialog() async throws {
        try await withDialog(fields: [.init(placeholder: "Name"), .init(placeholder: "Password", secure: true)], offersBlock: true) { window, sheet, _ in
            let row = try #require(sheet.selfAndDescendants(of: DialogButtons.self).first)
            let stops: [NSView] = sheet.selfAndDescendants(of: FilledField.self).map(\.field) + row.onScreenOrder
            let tab = try NSEvent.key(48, typed: "\t", in: window), back = try NSEvent.key(48, .shift, typed: "\u{19}", in: window)
            @MainActor func reached(_ event: NSEvent) -> NSView? {
                #expect(sheet.handle(event, in: window) == nil)
                let view = window.firstResponder as? NSView
                return (view as? NSTextView).flatMap { $0.isFieldEditor ? $0.delegate as? NSView : nil } ?? view
            }
            try withKeyboardAccess {
                try #require(stops.count == 5)
                for stop in stops + [stops[0]] { #expect(reached(tab) === stop) }
                #expect(reached(back) === stops[4])
            }
        }
    }

    /// The same in Save password?: Never and Not Now take their own Return, the username field's saves.
    @Test func returnPressesTheSavePromptsFocusedButton() throws {
        let (controller, done) = BookmarkStoreTests.window()
        defer { SavePasswordPrompt.debugClose(); done() }
        let space = Library.shared.spaces[0].id, tab = Tab(url: nil, spaceID: space)
        controller.tabManager.adopt([tab], in: space)
        controller.tabManager.select(tab)
        // Saves nothing, whatever answers it.
        SavePasswordPrompt.debugPreview(in: controller)
        let window = try #require(controller.window)
        let prompt = try #require(controller.promptOverlay.subviews.compactMap { $0 as? SavePasswordPrompt }.first)
        prompt.isHidden = false
        let enter = try NSEvent.key(36, typed: "\r", in: window)
        let row = try #require(prompt.selfAndDescendants(of: DialogButtons.self).first)
        try withKeyboardAccess {
            for button in [try #require(row.leading.first), try #require(row.trailing.first)] {
                #expect(window.makeFirstResponder(button))
                #expect(prompt.handle(enter) === enter, "\(button.title)")
            }
        }
        #expect(window.makeFirstResponder(try #require(prompt.selfAndDescendants(of: FilledField.self).first).field))
        #expect(prompt.handle(enter) == nil)
    }

    /// A message of up to 12 lines shows whole. A longer one scrolls to its end, and stops partway through a line so
    /// it's seen to go on; the buttons stay on the page.
    @Test func aLongPageMessageScrolls() async throws {
        for count in [1, 12, 13, 40] {
            try await withDialog(message: (1...count).map { "Line \($0)" }.joined(separator: "\n")) { _, sheet, _ in
                sheet.layoutSubtreeIfNeeded()
                let scroll = try #require(sheet.selfAndDescendants(of: NSScrollView.self).first), text = try #require(scroll.documentView)
                let shown = scroll.contentView.bounds.height, line = text.frame.height / CGFloat(count)
                let row = try #require(sheet.selfAndDescendants(of: DialogButtons.self).first)
                #expect(sheet.bounds.contains(row.convert(row.bounds, to: sheet)), "\(count) lines")
                guard count > 12 else { #expect(shown == text.frame.height, "\(count) lines"); return }
                #expect(shown > line * 11 && shown < line * 12, "\(count) lines: \(shown)")
                text.scrollToVisible(NSRect(x: 0, y: text.frame.height - 1, width: 1, height: 1))
                #expect(scroll.contentView.bounds.maxY == text.frame.height, "\(count) lines")
            }
        }
    }

    // MARK: What VoiceOver says

    /// A page's dialog, a confirmation and a form each say their words as they come up, a dialog not again with its tab.
    @Test func voiceOverReadsASheetOnce() async throws {
        var heard: [String] = []
        let listening = Announcement.debugPosted.observe { heard.append($0) }
        defer { listening.cancel() }
        try await withDialog(message: "Delete 3 files?") { window, sheet, _ in
            let page = try #require(sheet.superview)
            page.removeFromSuperview()
            window.contentView?.addSubview(page)
            #expect(heard.filter { $0 == Words.sentences("example.com says", "Delete 3 files?") }.count == 1, "\(heard)")
        }
        let window = testWindow(), host = try #require(window.contentView)
        defer { window.close() }
        ConfirmSheet.show(in: host, title: "Read aloud?", message: "Once.", confirmTitle: "OK") { _ in }
        #expect(heard.last == Words.sentences("Read aloud?", "Once."))
        FormSheet.show(in: host, title: "Read a Form", message: "Once too.", rows: [], confirmTitle: "OK") { _ in }
        #expect(heard.last == Words.sentences("Read a Form", "Once too."))
    }

    /// A site's question, with the lines under it, and Save password? are read as they slide in, not again as their tab
    /// comes back; a script's notice as it starts and as it ends.
    @Test func voiceOverReadsAQuestionOverThePageOnce() async throws {
        let server = try LocalPageServer { _, _ in LocalPageServer.Reply.html("<!doctype html><title>page</title>") }
        let site = try await server.start()
        defer { server.stop() }
        let (controller, done) = BookmarkStoreTests.window()
        defer { SavePasswordPrompt.debugClose(); done() }
        let space = Library.shared.spaces[0].id, tabs = (0..<2).map { _ in Tab(url: nil, spaceID: space) }
        controller.tabManager.adopt(tabs, in: space)
        controller.tabManager.select(tabs[0])
        _ = tabs[0].load(site)
        let page = tabs[0].ensureWebView()
        try await until(5) { !page.isLoading && page.title == "page" }
        var heard: [String] = []
        let listening = Announcement.debugPosted.observe { heard.append($0) }
        defer { listening.cancel() }
        /// It's up, goes behind with its tab and comes back, and said `words` once.
        func check(_ words: String, isUp: () -> Bool) async throws {
            try await until(5, isUp)
            controller.tabManager.select(tabs[1])
            try await until(5) { !isUp() }
            controller.tabManager.select(tabs[0])
            try await until(5, isUp)
            #expect(isUp())
            #expect(heard.filter { $0 == words }.count == 1, "\(heard)")
        }
        let name = try #require(site.host()), files = "resume.pdf\nphoto.jpg"
        let asked = Task { await PermissionPrompt.ask(host: name, what: "", symbol: "arrow.up.doc", in: controller, tab: tabs[0], title: "Upload these files",
                                                      detail: files, showsEveryLine: true) }
        try await check(Words.sentences("\(name): Upload these files?", files)) { PermissionPrompt.isShowing(in: controller) }
        PermissionPrompt.debugAnswer(nil, in: controller)
        _ = await asked.value
        SavePasswordPrompt.debugPreview(in: controller)
        let offer = try #require(controller.promptOverlay.subviews.compactMap { $0 as? SavePasswordPrompt }.first)
        try await check(Words.sentences(String(localized: "Save password?"), "example.com")) { !offer.isHidden }
        SavePasswordPrompt.debugClose()
        let running = ScriptNotice(script: "resize.sh", state: .running), failed = ScriptNotice(script: "resize.sh", state: .failed("No such file."))
        let card = NoticeCard.show(running, tab: tabs[0], in: controller)
        try await until(5) { !card.isHidden }
        #expect(card.say(failed))
        #expect(heard.filter { $0.contains("resize.sh") } == [running.title, Words.sentences(failed.title, "No such file.")], "\(heard)")
    }

    /// A site's sign-in has its fields as tall as every other form's.
    @Test func pageSignInFieldsAreAsTallAsEveryForms() async throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let page = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let asking = Task { await PageDialogSheet.ask(in: window, title: "example.com", message: "Hello", fields: [.init(placeholder: "Name"), .init(placeholder: "Password", secure: true)],
                                                      showsCancel: true, offersBlock: false, page: page) }
        try await until { page.subviews.contains { $0 is PageDialogSheet } }
        let sheet = try #require(page.subviews.first { $0 is PageDialogSheet })
        sheet.layoutSubtreeIfNeeded()
        #expect(sheet.selfAndDescendants(of: FilledField.self).map(\.frame.height) == [Tokens.Metric.controlHeight, Tokens.Metric.controlHeight])
        PageDialogSheet.cancel(for: page)
        _ = await asking.value
    }
}
