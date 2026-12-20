import AppKit
import Testing
@testable import Zigzag

/// Panels and sheets draw Zigzag's slim scroll bar, never the standard one (#1007).
@MainActor
struct SlimScrollerTests {
    private func scrolls(in view: NSView) -> [NSScrollView] {
        (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap { scrolls(in: $0) }
    }

    private func expectSlim(_ view: NSView, _ name: String) {
        let found = scrolls(in: view)
        #expect(!found.isEmpty, "\(name) has no scroll view")
        for scroll in found { #expect(scroll.verticalScroller is SlimScroller, "\(name)'s scroller is the standard one") }
    }

    @Test func multilineFieldAndAcknowledgements() {
        expectSlim(MultilineField(text: ""), "MultilineField")
        expectSlim(AcknowledgementsView(frame: NSRect(x: 0, y: 0, width: 400, height: 300)), "Acknowledgements")
    }

    @Test func formSheet() {
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        let sheet = FormSheet.show(in: host, title: "Title", rows: [], confirmTitle: "OK") { _ in }
        expectSlim(sheet, "FormSheet")
    }

    @Test func sitePanel() throws {
        let tab = Tab(url: try #require(URL(string: "https://example.com/")), title: "Example", spaceID: UUID())
        expectSlim(try #require(SitePanel.forTesting(tab: tab)), "SitePanel")
    }

    @Test func settings() {
        let settings = SettingsView(pane: .appearance)
        #expect(scrolls(in: settings).count == 2)
        expectSlim(settings, "Settings")
    }

    @Test func whatsNew() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        WhatsNewSheet.present(in: controller)
        let host = try #require(controller.window?.contentView)
        let sheet = try #require(host.subviews.first { $0 is WhatsNewSheet })
        expectSlim(sheet, "WhatsNew")
    }
}
