import AppKit
import Testing
@testable import Zigzag

/// Report a Problem says where clicks and keys go (#993), and the Dock menu opens it when the menu bar doesn't answer.
@MainActor struct InputReportTests {
    @Test func theInputSectionSaysWhereClicksAndKeysGo() {
        let state = ProblemReport.InputState(appActive: true, key: .init(kind: "Zigzag Mini", visible: false),
                                             main: .init(kind: "browser", visible: true), firstResponder: "WKWebView",
                                             modal: nil, sheets: ["NSPanel on browser"], ignoringMouse: ["panel"],
                                             miniLinkHolding: true, fingerDown: false, touchHolding: true,
                                             monitors: ["NumberHints": 1, "Controls": 2])
        #expect(ProblemReport.inputLines(state) == [
            "", "Input, as Report a Problem opened",
            "Zigzag in front: yes",
            "Key window: Zigzag Mini, not visible",
            "Main window: browser, visible",
            "First responder: WKWebView",
            "Modal window: none",
            "Sheets: NSPanel on browser",
            "Shown windows ignoring the mouse: panel",
            "Zigzag Mini link wake holding windows: yes",
            "Touch: finger down no, hold yes",
            "Event monitors: 3 (Controls 2, NumberHints 1)",
        ])
    }

    @Test func aClearWindowAndNothingHeldReadPlainly() {
        let state = ProblemReport.InputState(appActive: false, key: .init(kind: "browser", visible: true, clear: true))
        let lines = ProblemReport.inputLines(state)
        #expect(lines.contains("Zigzag in front: no"))
        #expect(lines.contains("Key window: browser, shown but clear"))
        #expect(lines.contains("Main window: none"))
        #expect(lines.contains("First responder: none"))
        #expect(lines.contains("Sheets: none"))
        #expect(lines.contains("Shown windows ignoring the mouse: none"))
        #expect(lines.last == "Event monitors: 0")
    }

    @Test func monitorsCountByTheirOwnerUntilRemoved() throws {
        let before = EventMonitors.counts
        let plain = try #require(EventMonitors.add(matching: .keyDown, owner: "Zigzag/Window/FindBar.swift") { $0 })
        let touch = try #require(TouchPress.addMonitor(matching: [.leftMouseDown, .keyDown]) { $0 })
        #expect(EventMonitors.counts["FindBar"] == (before["FindBar"] ?? 0) + 1)
        #expect(EventMonitors.counts["InputReportTests"] == (before["InputReportTests"] ?? 0) + 1)
        #expect(ProblemReport.inputNow.monitors == EventMonitors.counts)
        EventMonitors.remove(plain)
        TouchPress.removeMonitor(touch)
        #expect(EventMonitors.counts == before)
    }

    @Test func ownersAreTheirFileNames() {
        #expect(EventMonitors.name("Zigzag/Window/MiniListPanel.swift") == "MiniListPanel")
        #expect(EventMonitors.name("Controls.swift") == "Controls")
    }

    @Test func theDockMenuReportsAProblem() throws {
        let delegate = try #require(NSApp.delegate as? AppDelegate)
        let menu = try #require(delegate.applicationDockMenu(NSApp))
        let item = try #require(menu.items.first { $0.action == #selector(AppDelegate.reportProblem(_:)) })
        #expect(item.title == String(localized: "Report a Problem…", comment: "Help menu item."))
        #expect(item.target === delegate)
    }
}
