import AppKit
import Testing
@testable import Zigzag

/// Typing in a field has its own undo, apart from the window's: ⌘Z after leaving the field undoes the sidebar and never
/// replays typing on text that has changed since (#786).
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
}
