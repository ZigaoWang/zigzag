import AppKit
import Testing
import WebKit
@testable import Zigzag

/// Typing in a field or a page has its own undo, apart from the window's: ⌘Z after leaving the field undoes the sidebar
/// and never replays typing on text that has changed since (#786), and in a page it never reaches another page's typing.
@MainActor @Suite(.serialized) struct FieldUndoTests {
    private func inWindow(_ body: (BrowserWindowController, NSWindow, [Tab]) throws -> Void) throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = (0..<2).map { Tab(url: URL(string: "about:blank#undo\($0)")!, title: "T\($0)", spaceID: space) }
        manager.adopt(tabs, in: space)
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        try body(controller, try #require(controller.window), tabs)
    }

    private func field(in window: NSWindow) -> PlainTextField {
        let field = PlainTextField(font: Tokens.Font.body(), placeholder: "")
        field.frame = NSRect(x: 10, y: 10, width: 300, height: 22)
        window.contentView?.addSubview(field)
        return field
    }

    private func type(_ text: String, into view: NSTextView) {
        view.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func undoFailed(since start: Date) -> Bool {
        Diagnostics.events.contains { $0.date >= start && $0.kind == "Undo failed" }
    }

    @Test func redoingAPinAfterReopeningATabKeepsLaterPages() throws {
        try inWindow { controller, _, tabs in
            let manager = controller.tabManager, undo = controller.sidebarUndo
            let space = manager.currentSpaceID
            controller.pageChange("Pin") { manager.bookmarkTab(tabs[0], in: space) }
            let pin = try #require(tabs[0].bookmarkID)
            manager.close(tabs[1])
            let reopened = try #require(manager.reopenClosedTab(tabs[1].id))
            let later = manager.newTab(url: URL(string: "about:blank#later")!, spaceID: space)
            undo.undo()
            try #require(tabs[0].bookmarkID == nil)
            undo.redo()
            #expect(manager.bookmarkTab(for: pin) === tabs[0])
            #expect(manager.tab(with: reopened.id) === reopened)
            #expect(manager.tab(with: later.id) === later)
        }
    }

    @Test func typingInALeftFieldIsNotReplayedAndUndoReopensTheTab() throws {
        try inWindow { controller, window, tabs in
            let undo = controller.sidebarUndo
            controller.closeTab(nil)
            #expect(tabs[0].isClosed)

            let field = field(in: window)
            #expect(window.makeFirstResponder(field))
            let editor = try #require(field.currentEditor() as? NSTextView)
            #expect(editor.undoManager !== undo)
            type("a long address typed here", into: editor)
            window.makeFirstResponder(nil)
            // The same field editor, used again with shorter text, as the next time the field is clicked.
            field.stringValue = "ab"
            #expect(window.makeFirstResponder(field))
            window.makeFirstResponder(nil)

            let start = Date()
            #expect(catchingException { undo.undo() } == nil)
            #expect(!undoFailed(since: start))
            let back = controller.tabManager.selectedTab
            #expect(back?.url == tabs[0].url && back?.isClosed == false)
        }
    }

    @Test func typingUndoesInTheFieldUntilItsTextIsReplaced() throws {
        try inWindow { controller, window, _ in
            let field = field(in: window)
            #expect(window.makeFirstResponder(field))
            let editor = try #require(field.currentEditor() as? NSTextView)
            let undo = try #require(editor.undoManager)
            type("typed", into: editor)
            #expect(undo.canUndo)
            undo.undo()
            #expect(editor.string == "")
            #expect(!controller.sidebarUndo.canUndo)

            type("a long address typed here", into: editor)
            field.stringValue = "ab"
            #expect(!undo.canUndo)
            let start = Date()
            #expect(catchingException { undo.undo() } == nil)
            #expect(!undoFailed(since: start))
            window.makeFirstResponder(nil)
        }
    }

    /// Whatever is left behind, a step AppKit can't replay never takes Zigzag down, and the sidebar's undo goes on.
    @Test func aStepThatCantBeReplayedIsDroppedAndUndoGoesOn() throws {
        try inWindow { controller, window, tabs in
            let undo = controller.sidebarUndo
            let view = NSTextView(frame: NSRect(x: 10, y: 40, width: 300, height: 60))
            view.allowsUndo = true
            window.contentView?.addSubview(view)
            #expect(window.makeFirstResponder(view))
            #expect(view.undoManager === undo)
            type("some typing to undo", into: view)
            // The text changes under the step, out of undo's sight.
            view.textStorage?.replaceCharacters(in: NSRange(location: 0, length: view.textStorage?.length ?? 0), with: "")
            window.makeFirstResponder(nil)

            let start = Date()
            #expect(catchingException { undo.undo() } == nil)
            #expect(undoFailed(since: start))
            #expect(!undo.canUndo)

            controller.closeTab(nil)
            #expect(tabs[0].isClosed)
            undo.undo()
            let back = controller.tabManager.selectedTab
            #expect(back?.url == tabs[0].url && back?.isClosed == false)
        }
    }

    // MARK: Pages

    /// A step of the window's, as a change in the sidebar makes.
    private final class Step: NSObject {
        var isDone = false

        func set(_ done: Bool, with undo: UndoManager) {
            isDone = done
            undo.registerUndo(withTarget: self) { $0.set(!done, with: undo) }
            undo.setActionName("Test Step")
        }
    }

    /// A toast's Undo takes back the change it tells of, alone: not one of the same name made before it or since.
    @Test func aToastsUndoTakesBackItsOwnChangeAlone() throws {
        try inWindow { controller, _, _ in
            let undo = controller.sidebarUndo
            undo.groupsByEvent = false
            @MainActor func make(_ step: Step) {
                undo.beginUndoGrouping()
                step.set(true, with: undo)
                undo.endUndoGrouping()
            }
            let older = Step(), step = Step(), newer = Step()
            make(older)
            make(step)
            var said = 0
            guard let button = controller.undoButton(for: "Test Step", changed: { _ in said += 1 }) else {
                Issue.record("no Undo")
                return
            }
            make(newer)
            button.run()
            #expect(older.isDone && step.isDone && newer.isDone)
            #expect(said == 1)
            // Undone and done again, it's the same change.
            undo.undo()
            undo.undo()
            undo.redo()
            #expect(step.isDone && !newer.isDone)
            button.run()
            #expect(!step.isDone && older.isDone)
            // Taken back already.
            button.run()
            #expect(older.isDone)
            #expect(said == 1)
            let none = controller.undoButton(for: "Another Step")
            #expect(none?.title == nil)
        }
    }

    /// A window with two tabs, each on a page with a text field, the first in front.
    private func inPages(_ body: (BrowserWindowController, [Tab], [BrowserWebView]) async throws -> Void) async throws {
        let server = try LocalPageServer { _, _ in .html("<title>page</title><input id=field>") }
        let site = try await server.start()
        defer { server.stop() }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = (0..<2).map { Tab(url: nil, title: "T\($0)", spaceID: space) }
        manager.adopt(tabs, in: space)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        for tab in tabs.reversed() {
            manager.select(tab)
            _ = tab.load(site)
            #expect(await until { tab.webView?.title == "page" && tab.webView?.isLoading == false })
        }
        try await body(controller, tabs, tabs.compactMap { $0.webView as? BrowserWebView })
    }

    private func until(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<250 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    private func type(_ text: String, in page: BrowserWebView) async throws {
        page.window?.makeFirstResponder(page)
        let script = "document.getElementById('field').focus(); document.execCommand('insertText', false, text)"
        _ = try await page.callAsyncJavaScript(script, arguments: ["text": text], contentWorld: .page)
        #expect(await until { page.typingUndo.canUndo })
    }

    private func text(in page: BrowserWebView) async throws -> String? {
        try await page.evaluateJavaScript("document.getElementById('field').value") as? String
    }

    private func holds(_ wanted: String, in page: BrowserWebView) async throws -> Bool {
        for _ in 0..<100 {
            if try await text(in: page) == wanted { return true }
            try await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    /// Edit › Undo or Redo as the menu bar offers it in the page: its name, nil when it's off.
    private func offered(_ action: Selector, in page: BrowserWebView) -> String? {
        let item = NSMenuItem(title: "", action: action, keyEquivalent: "")
        return page.validateUserInterfaceItem(item) ? item.title : nil
    }

    private let undo = #selector(BrowserWebView.undo(_:)), redo = #selector(BrowserWebView.redo(_:))

    @Test func undoNeverReachesTypingInAnotherTab() async throws {
        try await inPages { controller, tabs, pages in
            try await type("a paragraph", in: pages[0])
            #expect(!controller.sidebarUndo.canUndo)
            controller.tabManager.select(tabs[1])
            #expect(await until { pages[1].window != nil })
            pages[1].window?.makeFirstResponder(pages[1])
            #expect(offered(undo, in: pages[1]) == nil && !controller.handleUndoKey(redo: false))
            try await Task.sleep(for: .milliseconds(200))
            #expect(try await text(in: pages[0]) == "a paragraph")

            controller.tabManager.select(tabs[0])
            #expect(await until { pages[0].window != nil })
            pages[0].window?.makeFirstResponder(pages[0])
            #expect(offered(undo, in: pages[0]) == pages[0].typingUndo.undoMenuItemTitle)
            #expect(controller.handleUndoKey(redo: false))
            #expect(try await holds("", in: pages[0]))
            pages[0].redo(nil)
            #expect(try await holds("a paragraph", in: pages[0]))
        }
    }

    @Test func undoAndRedoInAPageGoThroughItsTypingAndTheSidebarInTurn() async throws {
        try await inPages { controller, _, pages in
            let page = pages[0], step = Step(), sidebar = controller.sidebarUndo
            try await type("typed", in: page)
            step.set(true, with: sidebar)
            #expect(offered(undo, in: page) == sidebar.undoMenuItemTitle)
            #expect(controller.handleUndoKey(redo: false))
            #expect(!step.isDone && page.typingUndo.canUndo)
            #expect(controller.handleUndoKey(redo: false))
            #expect(try await holds("", in: page))
            #expect(offered(undo, in: page) == nil && !controller.handleUndoKey(redo: false))

            #expect(controller.handleUndoKey(redo: true))
            #expect(try await holds("typed", in: page))
            #expect(!step.isDone && offered(redo, in: page) == sidebar.redoMenuItemTitle)
            #expect(controller.handleUndoKey(redo: true))
            #expect(step.isDone && offered(redo, in: page) == nil)
        }
    }

    /// The sidebar's step, undone, isn't done again behind what you typed since.
    @Test func typingLeavesNothingOfTheSidebarsToRedo() async throws {
        try await inPages { controller, _, pages in
            let step = Step()
            step.set(true, with: controller.sidebarUndo)
            pages[0].window?.makeFirstResponder(pages[0])
            #expect(controller.handleUndoKey(redo: false))
            #expect(offered(redo, in: pages[0]) != nil)
            try await type("typed", in: pages[0])
            #expect(offered(redo, in: pages[0]) == nil && !controller.handleUndoKey(redo: true))
            #expect(!step.isDone)
        }
    }

    @Test func aPagesScriptNeverUndoesTheSidebar() async throws {
        try await inPages { controller, _, pages in
            let step = Step()
            step.set(true, with: controller.sidebarUndo)
            pages[0].window?.makeFirstResponder(pages[0])
            _ = try await pages[0].evaluateJavaScript("document.getElementById('field').focus(); document.execCommand('undo')")
            try await Task.sleep(for: .milliseconds(300))
            #expect(step.isDone && controller.sidebarUndo.canUndo)
        }
    }

    /// What you typed went with the page before: ⌘Z on the next one goes straight to the sidebar.
    @Test func anotherPageInTheTabHasNoTypingToUndo() async throws {
        try await inPages { controller, tabs, pages in
            let step = Step()
            step.set(true, with: controller.sidebarUndo)
            try await type("typed", in: pages[0])
            let next = try #require(URL(string: "next", relativeTo: pages[0].url)?.absoluteURL)
            _ = tabs[0].load(next)
            #expect(await until { pages[0].backForwardList.currentItem?.url == next && !pages[0].isLoading })
            #expect(!pages[0].typingUndo.canUndo)
            pages[0].window?.makeFirstResponder(pages[0])
            #expect(controller.handleUndoKey(redo: false))
            #expect(!step.isDone)
        }
    }
}
