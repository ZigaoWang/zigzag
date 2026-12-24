import AppKit
import Foundation
import Testing
@testable import Zigzag

/// Arrowing onto a search suggestion puts its text in the field, as Chrome, Safari and Firefox do (#749).
@MainActor @Suite(.serialized) struct CommandBarFillTests {
    private final class Host: CommandBarHost {
        let window: NSWindow? = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled], backing: .buffered, defer: true)
        let overlay = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        var tab: Tab?
        var tabs: TabManager?
        var opened: [CommandResult.Kind] = []
        /// How the last one was opened.
        var modifiers: NSEvent.ModifierFlags = []
        var fromKey = false
        init() { window?.isReleasedWhenClosed = false; window?.contentView = overlay }
        var commandBarOverlay: NSView { overlay }
        var commandBarPageFrame: NSRect { overlay.bounds }
        func commandBarAnchor(asked: NSView?) -> NSView? { asked }
        var commandBarTabs: TabManager? { tabs }
        var commandBarProfile: Profile { tabs?.profile ?? Profiles.shared.default }
        var commandBarTab: Tab? { tab }
        var commandBarSpace: SpaceInfo? { nil }
        var commandBarIsPrivate: Bool { false }
        func commandBarWillShow() {}
        func commandBarRestoreFocus() {}
        func commandBarOpen(_ kind: CommandResult.Kind, modifiers: NSEvent.ModifierFlags, editing: Bool) -> Bool {
            opened.append(kind)
            self.modifiers = modifiers
            fromKey = Tokens.Motion.isFromKey
            return true
        }
        func commandBarDidHide() {}
    }

    private static let none = NSRange(location: NSNotFound, length: 0)

    private func key(_ characters: String, code: UInt16, in window: NSWindow, flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                      characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }

    private func type(_ text: String, in window: NSWindow) throws {
        for c in text { window.sendEvent(try key(String(c), code: 0, in: window)) }
    }

    private func down(_ window: NSWindow) throws { window.sendEvent(try key("\u{F701}", code: 125, in: window)) }
    private func up(_ window: NSWindow) throws { window.sendEvent(try key("\u{F700}", code: 126, in: window)) }
    private func escape(_ window: NSWindow) throws { window.sendEvent(try key("\u{1B}", code: 53, in: window)) }

    /// A bar whose engine answers "zqcat" with two suggestions, typed into with real keys.
    private func bar(_ host: Host, mode: CommandBarController.Mode = .newTab) throws -> (CommandBarController, NSWindow, NSTextView) {
        let bar = CommandBarController(host: host)
        bar.debugFetcher.debugAnswer = { $0.hasPrefix("zqcat") ? [$0 + " videos", $0 + " food"] : [] }
        bar.show(mode: mode)
        let window = try #require(host.window)
        let editor = try #require(window.firstResponder as? NSTextView)
        return (bar, window, editor)
    }

    private func mouse(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0))
    }

    private func rowViews(_ bar: CommandBarController) -> [CommandRowView] {
        bar.panelView.layoutSubtreeIfNeeded()
        // The panel keeps its content one level down, in its surface.
        return bar.panelView.subviews.flatMap(\.subviews).compactMap { $0 as? CommandRowView }
    }

    private func middle(_ view: NSView) -> NSPoint { view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil) }

    /// A favorite, once what the bar completes from has it.
    private func addFavorite(_ address: String) async {
        let profile = Profiles.shared.default.id
        _ = Library.shared.addFavorite(url: URL(string: address)!, title: "Kept", in: profile)
        await CommandBarSearchIndexStore.shared.prepare(profileID: profile)?.value
    }

    /// Once History has answered what the bar asked before this: its reads are one queue.
    private func historyAnswered() async {
        await Task.yield()
        _ = await Profiles.shared.default.history.completionSites(for: "zq", asker: 0)
        try? await Task.sleep(for: .milliseconds(20))
    }

    /// Runs `body` with gritstone.com a favorite and History busy, so what the bar asks isn't answered until `answer`.
    private func withHistoryBusy(returnWait: TimeInterval = 5, _ body: (_ answer: () -> Void) async throws -> Void) async throws {
        let before = Library.shared.snapshot, wait = CommandBarController.returnWait
        CommandBarController.returnWait = returnWait
        await addFavorite("https://gritstone.com")
        let gate = DispatchSemaphore(value: 0)
        let (busy, started) = AsyncStream.makeStream(of: Void.self)
        Task { _ = await Profiles.shared.default.history.search("zq", limit: 1, asker: 1) { _ in started.yield(); gate.wait(); return 0 } }
        for await _ in busy { break }
        defer {
            gate.signal()
            CommandBarController.returnWait = wait
            Library.shared.restore(before)
        }
        try await body { gate.signal() }
    }

    private func opens(_ host: Host) async throws {
        for _ in 0..<200 where host.opened.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
    }

    private func rows(_ bar: CommandBarController) -> [String] {
        (bar.debugState["rows"] as? [[String: Any]] ?? []).map { $0["kind"] as? String ?? "" }
    }

    @Test func arrowingOntoASuggestionFillsTheFieldAndUpGivesBackWhatWasTyped() throws {
        let host = Host()
        let (bar, window, editor) = try bar(host)
        defer { bar.dismiss(restoringFocus: false) }
        try type("zqcat", in: window)
        #expect(rows(bar).contains(String(describing: CommandResult.Kind.suggestion("zqcat videos"))))
        let asked = bar.debugFetcher.debugAsked.count

        try down(window)
        let first = try #require(bar.debugState["selected"] as? Int)
        #expect(editor.string == "zqcat videos")
        #expect(editor.selectedRange == NSRange(location: 12, length: 0))
        try down(window)
        #expect(editor.string == "zqcat food")
        #expect(editor.selectedRange == NSRange(location: 10, length: 0))
        // Arrowing asks the engine nothing, so the list holds still.
        #expect(bar.debugFetcher.debugAsked.count == asked)
        #expect(bar.debugState["typed"] as? String == "zqcat")

        try up(window)
        #expect(bar.debugState["selected"] as? Int == first)
        #expect(editor.string == "zqcat videos")
        try up(window)
        #expect(bar.debugState["selected"] as? Int == 0)
        #expect(editor.string == "zqcat")
        #expect(editor.selectedRange == NSRange(location: 5, length: 0))
        #expect(bar.debugFetcher.debugAsked.count == asked)
    }

    @Test func escOnceGivesBackWhatWasTypedAndTheBarStays() throws {
        let host = Host()
        let (bar, window, editor) = try bar(host)
        defer { bar.dismiss(restoringFocus: false) }
        try type("zqcat", in: window)
        try down(window)
        #expect(editor.string == "zqcat videos")
        try escape(window)
        #expect(bar.isVisible)
        #expect(editor.string == "zqcat")
        #expect(bar.debugState["selected"] as? Int == 0)
        try escape(window)
        #expect(!bar.isVisible)
    }

    @Test func typingOnAFillGoesOnFromItAndAsksAgain() throws {
        let host = Host()
        let (bar, window, editor) = try bar(host)
        defer { bar.dismiss(restoringFocus: false) }
        try type("zqcat", in: window)
        try down(window)
        let asked = bar.debugFetcher.debugAsked.count
        try type(" 4k", in: window)
        #expect(editor.string == "zqcat videos 4k")
        #expect(bar.debugState["typed"] as? String == "zqcat videos 4k")
        #expect(bar.debugFetcher.debugAsked.count == asked + 3)
        #expect(bar.debugFetcher.debugAsked.last == "zqcat videos 4k")
        #expect(bar.debugState["selected"] as? Int == 0)
        #expect(rows(bar).contains(String(describing: CommandResult.Kind.suggestion("zqcat videos 4k food"))))
        // Undo takes back the letters typed on the fill, never what Undo held for the shorter text before it.
        editor.undoManager?.undo()
        #expect(editor.string == "zqcat videos")
        editor.undoManager?.undo()
        #expect(editor.string == "zqcat videos")
    }

    @Test func returnOnAFilledSuggestionSearchesIt() throws {
        let host = Host()
        let (bar, window, _) = try bar(host)
        try type("zqcat", in: window)
        try down(window)
        try down(window)
        window.sendEvent(try key("\r", code: 36, in: window))
        #expect(host.opened == [.suggestion("zqcat food")])
        #expect(!bar.isVisible)
    }

    /// Past the last suggestion the list wraps to the top row, and the field to what was typed.
    @Test func wrappingToTheTopGivesBackWhatWasTyped() throws {
        let host = Host()
        let (bar, window, editor) = try bar(host)
        defer { bar.dismiss(restoringFocus: false) }
        try type("zqcat", in: window)
        let count = rows(bar).count
        for _ in 0..<(count - 1) { try down(window) }
        #expect(editor.string == "zqcat food")
        try down(window)
        #expect(bar.debugState["selected"] as? Int == 0)
        #expect(editor.string == "zqcat")
    }

    @Test func onlySearchSuggestionsFill() {
        #expect(CommandResult(kind: .suggestion("cats"), title: "cats", detail: "").fillText == "cats")
        #expect(CommandResult(kind: .searchOn(URL(string: "https://youtube.com/results?q=cats")!), title: "cats", detail: "").fillText == "cats")
        #expect(CommandResult(kind: .omnibox(extensionID: "x", content: "cats board", isDefault: false), title: "cats board", detail: "",
                              titleRuns: [OmniboxText.Run(range: NSRange(location: 0, length: 4), styles: [.match])]).fillText == "cats board")
        #expect(CommandResult(kind: .omnibox(extensionID: "x", content: "cats", isDefault: true), title: "cats", detail: "").fillText == nil)
        #expect(CommandResult(kind: .search("cats"), title: "cats", detail: "").fillText == nil)
        #expect(CommandResult(kind: .history(URL(string: "https://cats.com")!), title: "Cats", detail: "").fillText == nil)
        #expect(CommandResult(kind: .open(URL(string: "https://cats.com")!), title: "cats.com", detail: "").fillText == nil)
        #expect(CommandResult(kind: .switchTo(UUID()), title: "Cats", detail: "").fillText == nil)
        #expect(CommandResult(kind: .bookmark(UUID()), title: "Cats", detail: "").fillText == nil)
        #expect(CommandResult(kind: .action("pin"), title: "Pin Tab", detail: "").fillText == nil)
    }

    /// A letter typed over a selected completion keeps the completion showing while History's answer catches up.
    @Test func typingOverACompletionDoesNotDropItWhileHistoryAnswers() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let profile = Profiles.shared.default
        _ = Library.shared.addFavorite(url: URL(string: "https://github.com")!, title: "GitHub", in: profile.id)
        let host = Host()
        let (bar, window, editor) = try bar(host)
        defer { bar.dismiss(restoringFocus: false) }
        bar.debugType("g")
        for _ in 0..<200 where editor.string != "github.com" { try await Task.sleep(for: .milliseconds(5)) }
        #expect(editor.string == "github.com")
        #expect(editor.selectedRange == NSRange(location: 1, length: 9))
        // The next letter comes through the key monitor before the field inserts it.
        let letter = try key("i", code: 34, in: window)
        bar.debugLetterWillReplaceCompletion(letter)
        #expect(editor.string == "g")
        bar.debugType("gi")
        #expect(bar.debugState["typed"] as? String == "gi")
        #expect(editor.string == "github.com")
        #expect(editor.selectedRange == NSRange(location: 2, length: 8))
    }

    /// While an input method composes, the arrows are its own: the field is left to it.
    @Test func aCompositionIsLeftAlone() throws {
        let host = Host()
        let (bar, window, editor) = try bar(host)
        defer { bar.dismiss(restoringFocus: false) }
        try type("zqcat", in: window)
        editor.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: Self.none)
        bar.step(1)
        #expect(editor.hasMarkedText())
        #expect(editor.string == "zqcatni")
    }

    /// Rows that come under a resting pointer leave the choice with what was typed; the pointer moving on one picks it.
    @Test func aRowUnderARestingPointerIsPickedOnlyOnceItMoves() throws {
        let host = Host()
        let (bar, window, _) = try bar(host)
        var pointer = NSPoint(x: 5, y: 5)
        InteractiveView.debugPointerInWindow = { pointer }
        InteractiveView.heldButtons = { 0 }
        window.orderFrontRegardless()
        defer {
            InteractiveView.debugPointerInWindow = nil
            InteractiveView.heldButtons = { NSEvent.pressedMouseButtons }
            bar.dismiss(restoringFocus: false)
            window.close()
        }
        /// What the row's tracking area does as the pointer moves on it.
        func moved(on row: CommandRowView) throws {
            row.mouseMoved(with: try mouse(.mouseMoved, at: pointer, in: window))
        }
        try type("zqcat", in: window)
        let place = middle(rowViews(bar)[2])
        bar.debugType("")
        try #require(rowViews(bar).isEmpty)

        // Moved since the bar opened, then left where the third row will be.
        pointer = place
        try type("zqcat", in: window)
        let row = rowViews(bar)[2]
        row.refreshHover()
        #expect(row.isHovered)
        #expect(bar.debugState["selected"] as? Int == 0)
        try moved(on: row)
        #expect(bar.debugState["selected"] as? Int == 0, "still where it was")
        pointer.x += 3
        try moved(on: row)
        #expect(bar.debugState["selected"] as? Int == 2)

        // The arrows' choice stays while the pointer moves about on the row it was already on.
        try up(window)
        pointer.x += 3
        try moved(on: row)
        #expect(bar.debugState["selected"] as? Int == 1)
        // Onto another row, it's picked at once.
        pointer = middle(rowViews(bar)[0])
        rowViews(bar).forEach { $0.refreshHover() }
        #expect(bar.debugState["selected"] as? Int == 0)
    }

    /// A pointer still where it was as the bar opened leaves the first row chosen, slipping a little on its row too.
    @Test func thePointerWhereTheBarOpenedPicksNothing() throws {
        let host = Host()
        let (first, window, _) = try bar(host)
        try type("zqcat", in: window)
        var pointer = middle(rowViews(first)[2])
        first.dismiss(restoringFocus: false)
        InteractiveView.debugPointerInWindow = { pointer }
        InteractiveView.heldButtons = { 0 }
        window.orderFrontRegardless()
        defer {
            InteractiveView.debugPointerInWindow = nil
            InteractiveView.heldButtons = { NSEvent.pressedMouseButtons }
            window.close()
        }
        let (second, _, _) = try bar(host)
        defer { second.dismiss(restoringFocus: false) }
        try type("zqcat", in: window)
        let row = rowViews(second)[2]
        row.refreshHover()
        #expect(row.isHovered)
        pointer.x += 2
        row.mouseMoved(with: try mouse(.mouseMoved, at: pointer, in: window))
        #expect(second.debugState["selected"] as? Int == 0)
    }

    /// Nor does a row that came under it the last time the same bar was open, still lit as it opens again.
    @Test func aBarOpenedAgainForgetsTheRowThatCameUnderThePointer() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tabs = (0..<3).map { Tab(url: URL(string: "https://example.com/quillwort/\($0)")!, title: "Quillwort \($0)", spaceID: space) }
        defer { tabs.forEach { $0.close() }; manager.invalidate() }
        manager.adopt(tabs, in: space)
        let host = Host()
        host.tabs = manager
        var pointer = NSPoint(x: 5, y: 5)
        InteractiveView.debugPointerInWindow = { pointer }
        InteractiveView.heldButtons = { 0 }
        let (bar, window, _) = try bar(host)
        window.orderFrontRegardless()
        defer {
            InteractiveView.debugPointerInWindow = nil
            InteractiveView.heldButtons = { NSEvent.pressedMouseButtons }
            bar.dismiss(restoringFocus: false)
            window.close()
        }
        pointer = middle(try #require(rowViews(bar).last))
        try type("zqcat", in: window)
        let row = rowViews(bar)[2]
        row.refreshHover()
        #expect(row.isHovered)
        bar.debugActivate(bar.debugResults[0])
        #expect(!bar.isVisible)

        // The recent tabs come up in the same rows, the pointer where it was left.
        bar.show(mode: .newTab)
        try #require(rowViews(bar).count == 3 && rowViews(bar)[2] === row)
        row.refreshHover()
        #expect(row.isHovered)
        pointer.x += 2
        row.mouseMoved(with: try mouse(.mouseMoved, at: pointer, in: window))
        #expect(bar.debugState["selected"] as? Int == 0)
    }

    /// Suggestions arriving while a row is pressed wait: letting go opens the row that was pressed.
    @Test func suggestionsArrivingMidPressLeaveThePressedRowInPlace() throws {
        let host = Host()
        let (bar, window, _) = try bar(host)
        defer { bar.dismiss(restoringFocus: false) }
        try type("zqcat", in: window)
        let row = rowViews(bar)[1]
        row.mouseDown(with: try mouse(.leftMouseDown, at: middle(row), in: window))
        bar.debugSuggest(["zqcat toys", "zqcat videos"])
        row.mouseUp(with: try mouse(.leftMouseUp, at: middle(row), in: window))
        #expect(host.opened == [.suggestion("zqcat videos")])
    }

    /// A bar closed mid-press leaves no row pressed, which would hold results back the next time it opens.
    @Test func aBarClosedMidPressLeavesNoRowPressed() throws {
        let host = Host()
        let (bar, window, _) = try bar(host)
        try type("zqcat", in: window)
        let row = rowViews(bar)[1]
        row.mouseDown(with: try mouse(.leftMouseDown, at: middle(row), in: window))
        #expect(row.isPressed)
        bar.dismiss(restoringFocus: false)
        #expect(!row.isPressed)
    }

    /// Nor does a completion come in above a pressed row and move it down.
    @Test func aCompletionArrivingMidPressLeavesThePressedRowInPlace() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        await addFavorite("https://gritstone.com")
        let host = Host()
        let (bar, window, editor) = try bar(host)
        defer { bar.dismiss(restoringFocus: false) }
        bar.debugType("grits")
        let row = rowViews(bar)[0]
        row.mouseDown(with: try mouse(.leftMouseDown, at: middle(row), in: window))
        await historyAnswered()
        #expect(editor.string == "grits")
        row.mouseUp(with: try mouse(.leftMouseUp, at: middle(row), in: window))
        #expect(host.opened == [.search("grits")])
    }

    /// Return right after the last letter, before History says what it completes to: it goes to the site, once.
    @Test func returnBeforeHistoryAnswersOpensTheSite() async throws {
        try await withHistoryBusy { answer in
            let host = Host()
            let (bar, _, _) = try bar(host)
            defer { bar.dismiss(restoringFocus: false) }
            bar.debugType("grits")
            bar.debugEnter(.command)
            bar.debugEnter(.command)
            #expect(host.opened.isEmpty && bar.isVisible)
            answer()
            try await opens(host)
            #expect(host.opened == [.open(URL(string: "https://gritstone.com")!)])
            #expect(host.modifiers == .command && host.fromKey)
            #expect(!bar.isVisible)
            await historyAnswered()
            #expect(host.opened.count == 1)
        }
    }

    /// With nothing to complete, the answer sends it to the search.
    @Test func returnBeforeHistoryAnswersSearchesWhenNothingCompletes() async throws {
        try await withHistoryBusy { answer in
            let host = Host()
            let (bar, _, _) = try bar(host)
            defer { bar.dismiss(restoringFocus: false) }
            bar.debugType("zqnothing")
            bar.debugEnter()
            answer()
            try await opens(host)
            #expect(host.opened == [.search("zqnothing")])
        }
    }

    @Test func returnWaitsOnlyAMomentForHistory() async throws {
        try await withHistoryBusy(returnWait: 0.02) { _ in
            let host = Host()
            let (bar, _, _) = try bar(host)
            defer { bar.dismiss(restoringFocus: false) }
            bar.debugType("grits")
            bar.debugEnter()
            try await opens(host)
            #expect(host.opened == [.search("grits")])
        }
    }

    /// Text that can't complete, and a completion taken back with Esc, search at once.
    @Test func returnNeverWaitsWithNothingToWaitFor() async throws {
        try await withHistoryBusy { answer in
            let host = Host()
            let (bar, _, _) = try bar(host)
            defer { bar.dismiss(restoringFocus: false) }
            bar.debugType("grit stone")
            bar.debugEnter()
            #expect(host.opened == [.search("grit stone")])
            answer()

            let other = Host()
            let (second, window, editor) = try self.bar(other)
            defer { second.dismiss(restoringFocus: false) }
            second.debugType("grit")
            for _ in 0..<200 where editor.string != "gritstone.com" { try await Task.sleep(for: .milliseconds(5)) }
            second.debugLetterWillReplaceCompletion(try key("s", code: 1, in: window))
            second.debugType("grits")
            #expect(editor.string == "gritstone.com")
            second.debugEscape()
            #expect(editor.string == "grits")
            second.debugEnter()
            #expect(other.opened == [.search("grits")])
        }
    }

    /// The answer came while another row was picked, or the caret was elsewhere: back where typing left it, Return
    /// searches at once.
    @Test func returnNeverWaitsForAnAnswerAlreadyIn() async throws {
        try await withHistoryBusy { answer in
            let hosts = [Host(), Host()]
            let bars = try hosts.map { try bar($0) }
            defer { bars.forEach { $0.0.dismiss(restoringFocus: false) } }
            for (bar, _, _) in bars { bar.debugType("zqcat") }
            let (arrowed, window, _) = bars[0], (clicked, _, editor) = bars[1]
            try down(window)
            try #require(arrowed.debugState["selected"] as? Int == 1)
            editor.selectedRange = NSRange(location: 0, length: 0)
            answer()
            await historyAnswered()
            try up(window)
            editor.selectedRange = NSRange(location: 5, length: 0)
            arrowed.debugEnter()
            clicked.debugEnter()
            #expect(hosts.map(\.opened) == [[.search("zqcat")], [.search("zqcat")]])
        }
    }

    /// Another letter, the caret moved or Esc before the answer: the Return no longer stands.
    @Test func aWaitingReturnIsDroppedByWhatYouDoNext() async throws {
        try await withHistoryBusy { answer in
            let hosts = [Host(), Host(), Host()]
            let bars = try hosts.map { try bar($0) }
            defer { bars.forEach { $0.0.dismiss(restoringFocus: false) } }
            for (bar, _, _) in bars {
                bar.debugType("grits")
                bar.debugEnter()
            }
            bars[0].0.debugType("gritst")
            bars[1].2.selectedRange = NSRange(location: 0, length: 0)
            bars[2].0.debugEscape()
            answer()
            await historyAnswered()
            #expect(hosts.allSatisfy { $0.opened.isEmpty })
            #expect(bars.map { $0.0.isVisible } == [true, true, false])
        }
    }

    /// A server you've been to, typed with its port: it comes first, once, with the search still the next row.
    @Test func aServerYouHaveBeenToKeepsItsSearch() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        await addFavorite("https://zqnas:5000/")
        await addFavorite("http://zqnas/")
        let host = Host()
        let (bar, _, _) = try bar(host)
        defer { bar.dismiss(restoringFocus: false) }
        for (typed, address) in [("zqnas:5000", "https://zqnas:5000"), ("zqnas:80", "http://zqnas")] {
            bar.debugType(typed)
            await historyAnswered()
            #expect(bar.debugResults.prefix(2).map(\.kind) == [.open(URL(string: address)!), .search(typed)], "\(typed)")
        }
        bar.debugEnter()
        #expect(host.opened == [.open(URL(string: "http://zqnas")!)])
    }

    /// Over the address (⌘L), a suggestion fills the same way.
    @Test func theAddressFillsTheSameWay() throws {
        let host = Host()
        let tab = Tab(url: URL(string: "https://example.com/")!, spaceID: Library.shared.spaces[0].id)
        defer { tab.close() }
        host.tab = tab
        let (bar, window, editor) = try bar(host, mode: .editCurrent)
        defer { bar.dismiss(restoringFocus: false) }
        #expect(editor.string == "https://example.com/")
        try type("zqcat", in: window)
        try down(window)
        #expect(editor.string == "zqcat videos")
        try escape(window)
        #expect(editor.string == "zqcat")
    }
}
