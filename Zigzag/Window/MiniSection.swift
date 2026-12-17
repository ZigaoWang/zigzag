import AppKit
import CoreGraphics
import Foundation
import WebKit

/// A part of a page kept in Zigzag Mini, as Firefox's Mini Window does (#784).
///
/// The Mini shows the same page it always shows, scaled by **magnification** rather than `pageZoom`: zooming with
/// `pageZoom` lays a responsive page out again at a narrower width, so the columns stack and the place we meant to show
/// moves. Magnification scales what is drawn and leaves the layout alone, as a pinch does.
///
/// The part itself is an element, followed by a selector: Mini asks where it is, scales it to fill the window, and asks
/// again whenever the window changes size. Scroll positions are the page's own CSS pixels and are unaffected by
/// magnification, so the two don't fight.
struct MiniSection: Equatable {
    /// How to find the element in the page.
    var selector: String
    /// Its size when it was picked, in CSS pixels: the window opens to it, and a page that hasn't answered yet is
    /// scaled from it.
    var size: CGSize

    /// The range ⌘+ and ⌘− step through, so a section and the zoom buttons agree on what's reasonable.
    static let magnificationRange: ClosedRange<Double> = 0.5...3

    /// The magnification that fits an element in a window: the smaller of the two directions, so all of the element
    /// shows and only the page around it is cut off.
    static func magnification(for size: CGSize, in window: CGSize) -> Double {
        guard size.width > 0, size.height > 0, window.width > 0, window.height > 0 else { return 1 }
        let fit = min(Double(window.width / size.width), Double(window.height / size.height))
        return min(max(fit, magnificationRange.lowerBound), magnificationRange.upperBound)
    }

    /// The window to open for an element this size: the page's room for it, plus the strip, within what can be read
    /// and what fits on screen.
    static func windowSize(for size: CGSize, on screen: CGSize? = nil) -> CGSize {
        let strip = Tokens.Metric.miniStripHeight
        let smallest = CGSize(width: 240, height: 180)
        let largest = CGSize(width: 900, height: 720)
        var contentWidth = min(max(size.width, smallest.width), largest.width)
        var contentHeight = min(max(size.height, smallest.height), largest.height)
        if let screen {
            contentWidth = min(contentWidth, max(smallest.width, screen.width))
            contentHeight = min(contentHeight, max(smallest.height, screen.height - strip))
        }
        let window = CGSize(width: max(Tokens.Metric.miniWindowMinSize.width, contentWidth),
                            height: max(Tokens.Metric.miniWindowMinSize.height, contentHeight + strip))
        return CGSize(width: window.width.rounded(), height: window.height.rounded())
    }

    /// Where the element is now, in CSS pixels from the page's top left, or null when the page no longer has it. The
    /// answer is what the Mini scrolls to and scales from; asking again after a resize is how the section follows the
    /// element as the page lays out again.
    static func layoutScript(for selector: String) -> String {
        """
        (function () {
          var el = document.querySelector(\(jsString(selector)));
          if (!el) { return null; }
          var r = el.getBoundingClientRect();
          if (r.width < 1 || r.height < 1) { return null; }
          return JSON.stringify({ x: r.left + window.scrollX, y: r.top + window.scrollY,
                                  width: Math.round(r.width), height: Math.round(r.height) });
        })()
        """
    }

    /// An element's place from an answer, or nil when the page didn't have it.
    static func place(_ answer: Any?) -> CGRect? {
        guard let object = decode(answer), let x = object["x"] as? Double, let y = object["y"] as? Double,
              let width = object["width"] as? Double, let height = object["height"] as? Double,
              width >= 1, height >= 1
        else { return nil }
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// A picked element from the picker's message: the selector it reported and its size in CSS pixels.
    static func section(in body: [String: Any]) -> MiniSection? {
        guard let selector = body["section"] as? String, !selector.isEmpty,
              let width = (body["width"] as? NSNumber)?.doubleValue,
              let height = (body["height"] as? NSNumber)?.doubleValue,
              width >= 8, height >= 8
        else { return nil }
        return MiniSection(selector: selector, size: CGSize(width: width, height: height))
    }

    private static func decode(_ answer: Any?) -> [String: Any]? {
        guard let text = answer as? String, let data = text.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// A string as a JavaScript literal, escaped, since a selector carries quotes and backslashes.
    private static func jsString(_ text: String) -> String {
        let escaped = text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\n", with: "\\n")
        return "'\(escaped)'"
    }
}

/// Settings for opening a section Mini in the page instead of a window of its own. A separate choice from the
/// ⇧-click in-page setting, since its label is about links. Off by default: a section opens as a window with Keep on
/// Top, like other link Minis.
enum SectionMiniSettings {
    static let key = "InPageSectionMini"
    static var defaults: UserDefaults = .standard

    static var isEnabled: Bool {
        get { isEnabled(in: defaults) }
        set { setEnabled(newValue, in: defaults) }
    }

    static func isEnabled(in defaults: UserDefaults) -> Bool {
        defaults.object(forKey: key) as? Bool ?? false
    }

    static func setEnabled(_ on: Bool, in defaults: UserDefaults) {
        defaults.set(on, forKey: key)
    }
}

/// Picks the part of a page to keep in Zigzag Mini (#784): the same on-page overlay as Zap Element, with an inline
/// element under the pointer walked out to the nearest block around it. A click confirms the outlined element and
/// opens the Mini; Esc, a shortcut or navigation cancels. One page at a time.
final class MiniSectionPicker: NSObject, WKScriptMessageHandler {
    private(set) static var current: MiniSectionPicker?
    static let messageName = "zigzagSection"

    static let hint = String(localized: "Click the part to keep in Zigzag Mini. Press Esc to cancel.",
                             comment: "Toast while picking the part of a page to keep in Zigzag Mini, the small window for one page.")

    private weak var tab: Tab?
    private weak var webView: BrowserWebView?
    private weak var browser: BrowserWindowController?
    private var monitor: Any?
    private var tabToken: SignalToken?

    private init(tab: Tab, webView: BrowserWebView, browser: BrowserWindowController) {
        self.tab = tab
        self.webView = webView
        self.browser = browser
    }

    static func start(in webView: BrowserWebView, browser: BrowserWindowController) {
        current?.stop()
        // One picker at a time: Zap Element's steps aside if it was running.
        ZapPicker.current?.stop()
        guard let tab = webView.owner, webView.window != nil else { return }
        let picker = MiniSectionPicker(tab: tab, webView: webView, browser: browser)
        current = picker
        let content = webView.configuration.userContentController
        content.removeScriptMessageHandler(forName: messageName, contentWorld: PageBoosts.world)
        content.add(picker, contentWorld: PageBoosts.world, name: messageName)
        let accent = DarkPages.hex(Brand.Theme.for(webView).accent)
        webView.runOwnScript(PageBoosts.pickerSource(accent: accent, hint: hint, message: messageName, section: true),
                             world: PageBoosts.world)
        browser.window?.makeFirstResponder(webView)
        // Esc, shortcuts and clicks outside the page end it from Zigzag's side too.
        picker.monitor = TouchPress.addMonitor(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak picker] event in
            guard let picker else { return event }
            return picker.handle(event)
        }
        picker.tabToken = tab.changed.observe { [weak picker] change in
            if change == .url || change == .navigation || change == .webView { picker?.stop() }
        }
        Toast.show(hint, symbol: "scope", duration: 4, in: browser)
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard let webView, event.window === webView.window else { return event }
        if event.type == .keyDown {
            if event.keyCode == 53 { stop(); return nil }
            if !event.modifierFlags.intersection([.command, .control]).isEmpty { stop() }
            return event
        }
        let point = webView.convert(event.locationInWindow, from: nil)
        if !webView.bounds.contains(point) { stop() }
        return event
    }

    /// Removes the picker so the page gets clicks again.
    func stop() {
        if let monitor { TouchPress.removeMonitor(monitor) }
        monitor = nil
        tabToken = nil
        if let webView {
            webView.runOwnScript(PageBoosts.stopSource, world: PageBoosts.world)
            webView.configuration.userContentController.removeScriptMessageHandler(forName: Self.messageName, contentWorld: PageBoosts.world)
        }
        if Self.current === self { Self.current = nil }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard Self.current === self, message.frameInfo.isMainFrame, message.webView === webView,
              let body = message.body as? [String: Any] else { return }
        if body["done"] != nil { stop(); return }
        guard let section = MiniSection.section(in: body) else {
            if body["failed"] != nil, let browser {
                Toast.show(String(localized: "That can’t be kept in Zigzag Mini. Try something around it.",
                                  comment: "Toast when the part clicked with Move Section to Zigzag Mini can't be named well enough to follow."),
                           symbol: "scope", in: browser)
            }
            return
        }
        guard let tab, let browser else { stop(); return }
        let url = tab.url
        stop()
        Self.open(section, from: url, in: browser, opener: tab)
    }

    /// Opens a picked section the one way: in the page when the setting is on and the page's window can hold it, else
    /// as a standalone Mini with Keep on Top.
    @discardableResult
    static func open(_ section: MiniSection, from url: URL?, in browser: BrowserWindowController,
                     opener: Tab?) -> MiniWindowController {
        if let docked = browser.inPageMini.openSection(section, from: url, opener: opener) { return docked }
        return MiniWindowController.open(section: section, from: url, in: browser, opener: opener)
    }
}
