import AppKit
import Testing
@testable import Zigzag

/// Pictures of the address and tab list choices in Settings › Appearance (#1030, #1036), light and dark, for review.
/// Drawn from the window's layers, never captured; written to build/test-logs/shots.
@MainActor @Suite(.serialized)
struct AppearanceOptionsShots {
    private static var shots: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
    }

    private func save(_ view: NSView, _ name: String) throws {
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        let layer = try #require(view.layer), scale: CGFloat = 2, size = view.bounds.size
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try #require(NSGraphicsContext(bitmapImageRep: rep)).cgContext
        context.scaleBy(x: scale, y: scale)
        if layer.contentsAreFlipped() || view.isFlipped {
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
        }
        layer.render(in: context)
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: Self.shots, withIntermediateDirectories: true)
        try png.write(to: Self.shots.appendingPathComponent("set-\(name).png"))
    }

    private func pump(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    private enum Page { case site, long, pinned, warned
        var url: URL {
            switch self {
            case .site, .pinned: URL(string: "https://linux.do/t/topic/482293")!
            case .long: URL(string: "https://github.com/ZigaoWang/zigzag/issues?q=is%3Aissue+is%3Aopen+label%3Aappearance+sort%3Aupdated-desc&page=2")!
            case .warned: URL(string: "https://nas.example.net/admin/storage/volumes")!
            }
        }
    }
    private struct Shot {
        var name: String, values: [String: Any], page = Page.site, form = BrowserRootView.SidebarForm.full, top = false, widened = false, hovered = false
    }

    private static let all: [String: Any] = [AddressOptions.fullKey: true, AddressOptions.wideKey: true, AddressOptions.starKey: true,
                                             TabListOptions.labelKey: false, TabListOptions.newTabKey: false]
    private static let shotList: [Shot] = [
        Shot(name: "open-default", values: [:]),
        Shot(name: "open-line", values: [TabListOptions.labelKey: false]),
        Shot(name: "open-line-hover", values: [TabListOptions.labelKey: false], hovered: true),
        Shot(name: "open-nonames", values: [SpaceHeaderView.shownKey: false]),
        Shot(name: "open-nonames-top", values: [SpaceHeaderView.shownKey: false], top: true),
        Shot(name: "widened-nonames", values: [SpaceHeaderView.shownKey: false], form: .folded, widened: true),
        Shot(name: "open-norow", values: [TabListOptions.newTabKey: false]),
        Shot(name: "open-full", values: [AddressOptions.fullKey: true]),
        Shot(name: "open-full-long", values: [AddressOptions.fullKey: true], page: .long),
        Shot(name: "open-full-warned", values: [AddressOptions.fullKey: true], page: .warned),
        Shot(name: "open-star", values: [AddressOptions.starKey: true]),
        Shot(name: "open-star-hover", values: [AddressOptions.starKey: true], hovered: true),
        Shot(name: "open-star-pinned", values: [AddressOptions.starKey: true], page: .pinned),
        Shot(name: "open-all-long", values: all, page: .long, hovered: true),
        Shot(name: "folded-all", values: all, form: .folded),
        Shot(name: "widened-all-long", values: all, page: .long, form: .folded, widened: true),
        Shot(name: "bar-default", values: [:], top: true),
        Shot(name: "bar-full", values: [AddressOptions.fullKey: true], top: true),
        Shot(name: "bar-full-long", values: [AddressOptions.fullKey: true], page: .long, top: true),
        Shot(name: "bar-wide", values: [AddressOptions.wideKey: true], top: true),
        Shot(name: "bar-wide-full-long", values: [AddressOptions.fullKey: true, AddressOptions.wideKey: true], page: .long, top: true),
        Shot(name: "bar-wide-full-warned", values: [AddressOptions.fullKey: true, AddressOptions.wideKey: true], page: .warned, top: true),
        Shot(name: "bar-star", values: [AddressOptions.starKey: true], top: true),
        Shot(name: "bar-star-hover", values: [AddressOptions.starKey: true], top: true, hovered: true),
        Shot(name: "bar-star-pinned", values: [AddressOptions.starKey: true], page: .pinned, top: true),
    ]

    @Test func shots() throws {
        let before = Library.shared.snapshot, kept = BrowserRootView.defaults
        BrowserRootView.defaults = UserDefaults(suiteName: "AppearanceOptionsShots")!
        defer {
            BrowserRootView.defaults.removePersistentDomain(forName: "AppearanceOptionsShots")
            BrowserRootView.defaults = kept
            Library.shared.restore(before)
        }
        let space = Library.shared.addSpace(name: "Reading").id
        for name in ["Mail", "Calendar"] {
            _ = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/\(name)")!, title: name, in: Library.shared.profileID(ofSpace: space))
        }
        for name in ["Docs", "Issues"] { _ = Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/\(name)")!, title: name, to: space) }
        for shot in Self.shotList {
            for dark in [false, true] {
                try AddressOptionsTests.with(shot.values.merging(["addressBarPlace": shot.top ? "always" : "off", "sidebarOnRight": false]) { $1 }) {
                    let look = NSApp.appearance
                    NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                    defer { NSApp.appearance = look }
                    let manager = TabManager(spaceID: space)
                    defer { manager.invalidate() }
                    let tabs = ["Zigzag", "Hacker News", "Wikipedia"].map { manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: $0) }
                    manager.select(tabs[0])
                    let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 520))
                    defer { controller.window?.close() }
                    controller.window?.appearance = NSApp.appearance
                    let root = controller.root, address = controller.sidebar.address
                    root.frame = NSRect(x: 0, y: 0, width: 1100, height: 520)
                    controller.placeAddress()
                    root.showsTopBar = shot.top
                    root.setSidebarForm(shot.form, animated: false)
                    pump(0.4)
                    if shot.widened {
                        root.debugEdgePointer(NSPoint(x: 20, y: root.bounds.midY))
                        root.reveal(true)
                        pump(0.5)
                    }
                    let url = shot.page.url, warned = shot.page == .warned, pinned = shot.page == .pinned
                    address.show(url: url, notSecure: warned)
                    address.setSaved(pinned, canSave: true)
                    root.topBar.showPage(url: url, notSecure: warned)
                    root.topBar.showPin(true, pinned: pinned)
                    if shot.hovered {
                        address.isHovered = true
                        root.topBar.pill.isHovered = true
                        controller.sidebar.list.debugHover(true)
                    }
                    root.layoutSubtreeIfNeeded()
                    controller.layoutTrafficLights()
                    pump(0.3)
                    try save(try #require(controller.window?.contentView), "\(shot.name)-\(dark ? "dark" : "light")")
                    if shot.widened {
                        root.debugEdgePointer(nil)
                        root.reveal(false)
                    }
                }
            }
        }
    }

    /// Settings › Appearance and Sidebar whole, with the address above the page and in the sidebar, where its width isn't offered.
    @Test func settingsRows() throws {
        for (pane, place) in [(SettingsPane.appearance, "always"), (.appearance, "off"), (.sidebar, "always")] {
            for dark in [false, true] {
                try AddressOptionsTests.with(["addressBarPlace": place, BookmarksBar.key: place == "always", BookmarksBar.iconsOnlyKey: dark]) {
                    let look = NSApp.appearance
                    NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                    defer { NSApp.appearance = look }
                    let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 960, height: 900), styleMask: [.borderless], backing: .buffered, defer: false)
                    window.isReleasedWhenClosed = false
                    defer { window.close() }
                    window.appearance = NSApp.appearance
                    let settings = SettingsView(pane: pane)
                    settings.frame = NSRect(x: 0, y: 0, width: 960, height: 900)
                    window.contentView = settings
                    settings.layoutSubtreeIfNeeded()
                    settings.debugReadNow()
                    pump(0.3)
                    settings.layoutSubtreeIfNeeded()
                    let scroll = try #require(settings.debugScroll), document = try #require(scroll.documentView)
                    let height = max(900, document.frame.height + settings.bounds.height - scroll.frame.height + 40)
                    window.setContentSize(NSSize(width: 960, height: height))
                    settings.frame = NSRect(x: 0, y: 0, width: 960, height: height)
                    settings.layoutSubtreeIfNeeded()
                    pump(0.3)
                    try save(settings, "settings-\(pane.rawValue)-bar-\(place)-\(dark ? "dark" : "light")")
                }
            }
        }
    }

    /// A list of links pasted into ⌘T and into the address, and the question before many open.
    @Test func pastedLinks() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.addSpace(name: "Reading").id
        let sites = ["https://linux.do/t/topic/482293", "https://github.com/ZigaoWang/zigzag", "https://en.wikipedia.org/wiki/Zigzag", "https://news.ycombinator.com/item?id=1", "https://example.com/"]
        for state in ["newtab", "address", "address-bar", "ask"] {
            for dark in [false, true] {
                try AddressOptionsTests.with(["addressBarPlace": state == "address-bar" ? "always" : "off", "sidebarOnRight": false]) {
                    let look = NSApp.appearance
                    NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                    defer { NSApp.appearance = look }
                    let manager = TabManager(spaceID: space)
                    defer { manager.invalidate() }
                    manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "Zigzag")
                    let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 640))
                    defer { controller.window?.close() }
                    controller.window?.appearance = NSApp.appearance
                    controller.root.frame = NSRect(x: 0, y: 0, width: 1100, height: 640)
                    controller.placeAddress()
                    controller.root.showsTopBar = state == "address-bar"
                    pump(0.4)
                    if state == "ask" {
                        controller.openLinks(LinkList.links(in: (0..<11).map { "https://example.com/\($0)" }.joined(separator: "\n")) ?? [])
                    } else {
                        controller.commandBar.show(mode: state == "newtab" ? .newTab : .editCurrent, anchor: state == "newtab" ? nil : state == "address" ? controller.sidebar.address : controller.root.topBar.pill)
                        controller.commandBar.debugPaste(sites.joined(separator: "\n"))
                    }
                    pump(0.6)
                    controller.root.layoutSubtreeIfNeeded()
                    try save(try #require(controller.window?.contentView), "links-\(state)-\(dark ? "dark" : "light")")
                    controller.commandBar.dismiss()
                }
            }
        }
    }
}
