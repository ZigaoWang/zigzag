import AppKit
import Testing
import WebKit
@testable import Zigzag

/// A link, an address or words dropped on an address field (#182): what the page goes to.
@MainActor
struct AddressDropTests {
    @Test func addressDragKeepsTheWholeLinkWhileTheLabelStaysTheSame() throws {
        let field = AddressView(frame: .zero)
        #expect(field.drop.link == nil)
        for path in ["one", "two?q=3#here"] {
            let url = try #require(URL(string: "https://example.org/" + path))
            field.show(url: url, notSecure: false)
            let item = try #require(field.drop.link)
            #expect(item.string(forType: .URL) == url.absoluteString)
            #expect(item.string(forType: .string) == url.absoluteString)
            #expect(item.string(forType: NSPasteboard.PasteboardType("public.url-name")) == "example.org")
        }
        field.buttonsOnly = true
        #expect(field.drop.link == nil)
        field.buttonsOnly = false
        for value in ["about:blank", "https://user:secret@example.org/", "file:///tmp/test"] {
            field.show(url: URL(string: value), notSecure: false)
            #expect(field.drop.link == nil)
        }
    }

    private func go(_ text: String?, urls: [URL] = []) -> String? {
        AddressDrop.destination(urls: urls, text: text, engine: .duckDuckGo)?.url.absoluteString
    }

    /// A schemeless address carries an http fallback; links and searches don't.
    @Test func anAddressWithoutASchemeCarriesItsHTTPFallback() {
        #expect(AddressDrop.destination(urls: [], text: "localtest.me:3600", engine: .duckDuckGo)?.httpFallback == true)
        #expect(AddressDrop.destination(urls: [URL(string: "https://localtest.me:3600")!], text: "localtest.me:3600", engine: .duckDuckGo)?
            .httpFallback == false)
        #expect(AddressDrop.destination(urls: [], text: "zigzag browser", engine: .duckDuckGo)?.httpFallback == false)
    }

    @Test func aLinkLoadsAsItIs() {
        let link = URL(string: "https://example.com/a?b=c")!
        #expect(go("Example", urls: [link]) == "https://example.com/a?b=c")
        // The first a page can open, past one it can't.
        #expect(go(nil, urls: [URL(string: "mailto:a@b.com")!, link]) == link.absoluteString)
        #expect(go(nil, urls: [URL(fileURLWithPath: "/tmp/page.html")]) == "file:///tmp/page.html")
    }

    @Test func textThatReadsAsAnAddressLoads() {
        #expect(go("wikipedia.org") == "https://wikipedia.org")
        #expect(go("  https://example.com/path \n") == "https://example.com/path")
        #expect(go("localhost:8080") == "http://localhost:8080")
        #expect(go("nas:5000") == "http://nas:5000")
        #expect(go("https://example.com/Shared Documents/Plan.pdf\n") == "https://example.com/Shared%20Documents/Plan.pdf")
        #expect(go("github.com/ZigaoWang/zigzag") == "https://github.com/ZigaoWang/zigzag")
    }

    @Test func otherTextIsSearchedFor() {
        #expect(go("zigzag browser") == "https://duckduckgo.com/?q=zigzag%20browser")
        // Not a real top-level domain, an email address: words.
        #expect(go("node.js")?.hasPrefix("https://duckduckgo.com/?q=node.js") == true)
        #expect(go("someone@example.com")?.hasPrefix("https://duckduckgo.com/") == true)
        // Over lines, one search.
        #expect(go("first line\nsecond") == "https://duckduckgo.com/?q=first%20line%20second")
        #expect(go("https://example.com/a\nsome words")?.hasPrefix("https://duckduckgo.com/") == true)
    }

    @Test func nothingUsableIsRefused() {
        #expect(go(nil) == nil)
        #expect(go("   \n ") == nil)
        #expect(go("javascript:alert(1)", urls: [URL(string: "javascript:alert(1)")!]) == nil)
        #expect(go("about:blank") == nil)
    }
}

/// Links and files dropped on the sidebar and the page area: which of a drag's they take (#1057).
@MainActor
struct DroppedLinksTests {
    private let a = URL(string: "https://a.example/1")!, b = URL(string: "https://b.example/2")!

    private func drag(_ source: Any?, urls: [URL] = [], text: String? = nil) -> Drag {
        let drag = Drag(source: source)
        if !urls.isEmpty { drag.draggingPasteboard.writeObjects(urls.map { $0 as NSURL }) }
        if let text { drag.draggingPasteboard.setString(text, forType: .string) }
        return drag
    }

    @Test func anAddressDragCanGoToAnotherPaneButNotBackToItsSource() throws {
        let field = AddressView(frame: NSRect(x: 0, y: 0, width: 220, height: 30))
        let other = PaneAddressView(frame: field.frame)
        let url = try #require(URL(string: "https://example.org/one"))
        field.show(url: url, notSecure: false)
        other.drop.pageURL = URL(string: "https://example.org/two")
        let info = Drag(source: field.drop)
        let item = try #require(field.drop.link)
        try #require(info.draggingPasteboard.writeObjects([item]))
        field.drop.onDrop = { _ in Issue.record("Reloaded the source"); return false }
        other.drop.onDrop = { $0.url == url }
        #expect(SidebarContainer.droppedURLs(info) == [url])
        #expect(!field.drop.perform(info))
        #expect(other.drop.perform(info))
        other.drop.pageURL = url
        #expect(!other.drop.perform(info))
    }

    @Test func textGivesTheLinksInIt() {
        let plan = "https://files.example/Shared Documents/Plan.pdf"
        for (text, links) in [
            ("https://a.example/1", [a.absoluteString]), ("  https://a.example/1\n", [a.absoluteString]),
            ("https://a.example/1\nhttps://b.example/2\n", [a.absoluteString, b.absoluteString]),
            ("- One https://a.example/1\n- Two https://b.example/2", [a.absoluteString, b.absoluteString]),
            ("https://a.example/1 is worth a read", [a.absoluteString]), ("https://a.example/1\nis worth a read", [a.absoluteString]),
            (plan, ["https://files.example/Shared%20Documents/Plan.pdf"]),
            ("two words", []), ("see https://a.example/1", []), ("", []), ("javascript:alert(1)", [])
        ] {
            #expect(SidebarContainer.droppedLinks(in: text).map { $0.absoluteString } == links, "\(text)")
        }
    }

    /// A link out of a page opens on the sidebar of its own window and any other, and beside the page only in another.
    @Test func aLinkOutOfAPageOpensOnTheSidebar() throws {
        let space = Library.shared.spaces[0].id
        func window() -> (TabManager, BrowserWindowController) {
            let manager = TabManager(spaceID: space, isPrivate: true)
            manager.select(manager.newTab(url: nil, spaceID: space))
            return (manager, BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 700)))
        }
        let (manager, controller) = window(), (others, other) = window()
        defer { for shown in [controller, other] { shown.window?.close() }; manager.invalidate(); others.invalidate() }
        let page = WKWebView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        controller.root.card.addSubview(page)
        defer { page.removeFromSuperview() }
        let local = URL(string: "http://127.0.0.1:9/dropped")!
        let link = drag(page, urls: [local]), file = drag(page, urls: [URL(fileURLWithPath: "/tmp/dropped.txt")])
        for root in [controller.root, other.root] {
            #expect(root.sidebarContainer.draggingEntered(link) == .copy)
            root.sidebarContainer.draggingExited(link)
            #expect(root.sidebarContainer.draggingEntered(file).isEmpty, "a page on the web names no files")
        }
        #expect(controller.root.draggingEntered(link).isEmpty, "let go beside its own page")
        #expect(other.root.draggingEntered(link) == .copy)
        other.root.draggingExited(link)
        // What Zigzag itself gives to other apps stays out; another app's file comes in.
        #expect(SidebarContainer.droppedURLs(drag(controller.root.card, urls: [a])).isEmpty)
        #expect(SidebarContainer.droppedURLs(drag(nil, urls: [URL(fileURLWithPath: "/tmp/dropped.txt")])).count == 1)

        let before = manager.currentTabs.count
        #expect(controller.root.sidebarContainer.performDragOperation(link))
        #expect(manager.currentTabs.count == before + 1)
        #expect(manager.selectedTab?.url == local)
    }

    /// A drag with a pasteboard of its own.
    private final class Drag: NSObject, NSDraggingInfo {
        let draggingSource: Any?
        let draggingPasteboard = NSPasteboard(name: NSPasteboard.Name("zigzag-drop-\(UUID().uuidString)"))

        init(source: Any?) {
            draggingSource = source
            super.init()
            draggingPasteboard.clearContents()
        }

        var draggingDestinationWindow: NSWindow? { nil }
        var draggingSourceOperationMask: NSDragOperation { .copy }
        var draggingLocation: NSPoint { .zero }
        var draggedImageLocation: NSPoint { .zero }
        var draggedImage: NSImage? { nil }
        var draggingSequenceNumber: Int { 1 }
        var draggingFormation: NSDraggingFormation = .default
        var animatesToDestination = false
        var numberOfValidItemsForDrop = 1
        var springLoadingHighlight: NSSpringLoadingHighlight { .none }
        func slideDraggedImage(to screenPoint: NSPoint) {}
        func resetSpringLoading() {}
        func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions, for view: NSView?, classes classArray: [AnyClass],
                                    searchOptions: [NSPasteboard.ReadingOptionKey: Any],
                                    using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    }
}
