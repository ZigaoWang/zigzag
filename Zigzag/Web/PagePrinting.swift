import AppKit
import WebKit

/// Printing a page: its print panel as a sheet on its window, laid out as Zigzag's Print… does (fit to the page's
/// width, half-inch margins). Used by the File menu's Print… and by a page's own Print button (`window.print()`).
@MainActor enum PagePrinting {
    static func info() -> NSPrintInfo {
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        info.topMargin = 36; info.bottomMargin = 36; info.leftMargin = 36; info.rightMargin = 36
        return info
    }

    /// One print at a time per window: a page asking again while its panel is up waits for nothing.
    private static var printing: Set<ObjectIdentifier> = []
    /// When each page's last print sheet closed, so a page that calls print() again straight away (some do, in a
    /// loop) doesn't put the sheet straight back up. Held weakly: a closed tab's page lets go of its entry.
    private static let lastClosed = NSMapTable<WKWebView, NSDate>.weakToStrongObjects()
    /// How long after its sheet closes a page's own print() is let be.
    nonisolated static let pause: TimeInterval = 2

    /// WebKit's (unpublished) print of one frame, as Safari prints an iframe's `contentWindow.print()`.
    static let framePrint = NSSelectorFromString("_printOperationWithPrintInfo:forFrame:")

    /// A page's own `print()`, from its main frame or from an iframe (`frame`, WebKit's handle for it). Only a page you
    /// can see gets a print sheet: a background tab's is finished at once, as is one asking again within `pause` of
    /// its last sheet closing.
    static func printForPage(_ webView: WKWebView, frame: AnyObject?, in window: NSWindow?, completion: @escaping () -> Void) {
        guard mayPrint(shown: isShown(webView, in: window), lastClosed: lastClosed.object(forKey: webView) as Date?, now: Date()) else {
            completion(); return
        }
        print(webView, frame: frame, in: window) { [weak webView] in
            if let webView { lastClosed.setObject(Date() as NSDate, forKey: webView) }
            completion()
        }
    }

    /// Whether a page's own print() gets a sheet: it's on screen, and its last sheet didn't just close.
    nonisolated static func mayPrint(shown: Bool, lastClosed: Date?, now: Date) -> Bool {
        guard shown else { return false }
        if let lastClosed, now.timeIntervalSince(lastClosed) < pause { return false }
        return true
    }

    /// On screen in its window: not a background tab (whose page has no window), not a pane hidden behind a zoomed
    /// one, not in a window that's minimized or hidden.
    static func isShown(_ webView: WKWebView, in window: NSWindow?) -> Bool {
        guard let own = webView.window, window == nil || own === window else { return false }
        return own.isVisible && !own.isMiniaturized && !webView.isHiddenOrHasHiddenAncestor
    }

    static func print(_ webView: WKWebView, frame: AnyObject? = nil, in window: NSWindow?, completion: @escaping () -> Void) {
        guard let window = window ?? webView.window else { completion(); return }
        // Kept by id, not by the window: a window freed while its sheet was up still lets go of its place.
        let id = ObjectIdentifier(window)
        guard window.attachedSheet == nil, claim(id) else { completion(); return }
        let operation = operation(for: webView, frame: frame)
        operation.view?.frame = webView.bounds
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true
        run(operation, for: window) { _ in
            release(id)
            completion()
        }
    }

    /// Prints or saves for `window`, then says whether it worked.
    static func run(_ operation: NSPrintOperation, for window: NSWindow, then done: @escaping (_ success: Bool) -> Void) {
        let ended = Done(done)
        operation.runModal(for: window, delegate: ended, didRun: #selector(Done.printOperationDidRun(_:success:contextInfo:)),
                           contextInfo: Unmanaged.passRetained(ended).toOpaque())
    }

    /// File › Print… for the tab's page: a PDF prints as itself, page for page, from WebKit's copy underneath Zigzag's
    /// viewer (read in the page's sandboxed process, and paper is never dark); any other page as Print… lays it out.
    static func print(_ tab: Tab, in window: NSWindow?) {
        guard canPrint(tab), let webView = tab.webView else { return }
        if let viewer = tab.quickLookViewer {
            if let web = viewer.printedView as? WKWebView { print(web, in: window, completion: {}); return }
            guard let window = window ?? viewer.window, let operation = operation(for: tab, info: info()) else { return }
            operation.showsPrintPanel = true
            operation.showsProgressPanel = true
            operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
            return
        }
        guard tab.showsPDF, let window = window ?? webView.window else { print(webView, in: window, completion: {}); return }
        let operation = webView.printOperation(with: NSPrintInfo.shared.copy() as! NSPrintInfo)
        operation.view?.frame = webView.bounds
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    /// Whether the tab shows something that prints: a page or a document. Settings has nothing to print, and nor does a
    /// document Quick Look draws out of process (PowerPoint), which would come out empty.
    static func canPrint(_ tab: Tab) -> Bool {
        guard tab.webView != nil, tab.url != nil, tab.settingsView == nil else { return false }
        return tab.quickLookViewer.map { $0.printedView != nil } ?? true
    }

    /// Export as PDF: paged like a printout (Letter or A4, whichever this Mac uses), not one endless strip.
    static func savingInfo(to url: URL) -> NSPrintInfo {
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        return info
    }

    /// What prints the tab: the document over the page where Quick Look draws one, else the page itself.
    static func operation(for tab: Tab, info: NSPrintInfo) -> NSPrintOperation? {
        guard canPrint(tab) else { return nil }
        let shown = tab.quickLookViewer?.printedView ?? tab.webView
        guard let web = shown as? WKWebView else { return shown.map { NSPrintOperation(view: $0, printInfo: info) } }
        let operation = web.printOperation(with: info)
        operation.view?.frame = web.bounds
        return operation
    }

    /// Takes the window's one print place; false while its print sheet is already up.
    static func claim(_ id: ObjectIdentifier) -> Bool { printing.insert(id).inserted }
    static func release(_ id: ObjectIdentifier) { printing.remove(id) }

    /// The frame that asked, when WebKit can print one frame on its own; otherwise the whole page.
    static func operation(for webView: WKWebView, frame: AnyObject?) -> NSPrintOperation {
        if let frame, webView.responds(to: framePrint),
           let operation = webView.perform(framePrint, with: info(), with: frame)?.takeUnretainedValue() as? NSPrintOperation {
            return operation
        }
        return webView.printOperation(with: info())
    }

    /// Hears the print sheet close, then lets itself go (it was kept by `contextInfo` until then). WebKit prints a page
    /// on a thread of its own, and AppKit says it ended from there.
    private final class Done: NSObject {
        let action: (Bool) -> Void
        init(_ action: @escaping (Bool) -> Void) { self.action = action }
        @objc nonisolated func printOperationDidRun(_ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
            nonisolated(unsafe) let kept = contextInfo
            let end: @MainActor @Sendable () -> Void = { [self] in
                action(success)
                if let kept { Unmanaged<Done>.fromOpaque(kept).release() }
            }
            if Thread.isMainThread { MainActor.assumeIsolated(end) } else { DispatchQueue.main.async { MainActor.assumeIsolated(end) } }
        }
    }
}
