import AppKit
import PDFKit
import Testing
import WebKit
@testable import Zigzag

/// A page's own Print button reaches Zigzag: WebKit looks for these (unpublished) delegate methods on the web view's UI
/// delegate, and does nothing with `window.print()` without them.
@MainActor struct PagePrintingTests {
    @Test func aTabAnswersAPagesPrintRequest() {
        #expect(Tab.instancesRespond(to: NSSelectorFromString("_webView:printFrame:pdfFirstPageSize:completionHandler:")))
        #expect(Tab.instancesRespond(to: NSSelectorFromString("_webView:printFrame:")))
    }

    /// Popups answer a page's print() as tabs do (Zigzag Mini and installed apps are tabs).
    @Test func aPopupAnswersAPagesPrintRequest() {
        #expect(PopupWindowController.instancesRespond(to: NSSelectorFromString("_webView:printFrame:pdfFirstPageSize:completionHandler:")))
        #expect(PopupWindowController.instancesRespond(to: NSSelectorFromString("_webView:printFrame:")))
    }

    /// File › Print… (⌘P) reaches every kind of window with a page in front.
    @Test func everyPageWindowTakesPrint() {
        let print = #selector(BrowserWindowController.printPage(_:))
        #expect(BrowserWindowController.instancesRespond(to: print))
        #expect(PopupWindowController.instancesRespond(to: print))
        #expect(MiniWindowController.instancesRespond(to: print))
        #expect(WebAppWindowController.instancesRespond(to: print))
    }

    /// With a popup window in front, Print… is on: the popup takes it and doesn't turn it off.
    @Test func printIsOnWithAPopupInFront() {
        let popup = PopupWindowController.asking(configuration: WKWebViewConfiguration(), features: WKWindowFeatures(), parent: nil, opener: nil)
        defer { popup.discardHeldPage() }
        let item = NSMenuItem(title: "Print…", action: #selector(BrowserWindowController.printPage(_:)), keyEquivalent: "p")
        #expect(popup.window?.delegate === popup)
        #expect(popup.responds(to: item.action!))
        #expect((popup as NSObject as? NSMenuItemValidation)?.validateMenuItem(item) ?? true)
    }

    /// One print sheet per window: asking again while it's up gets nothing until it closes.
    @Test func oneSheetAtATime() {
        let window = NSWindow()
        let id = ObjectIdentifier(window)
        #expect(PagePrinting.claim(id))
        #expect(!PagePrinting.claim(id))
        PagePrinting.release(id)
        #expect(PagePrinting.claim(id))
        PagePrinting.release(id)
    }

    @Test func printingLaysAPageOutAsPrintDoes() {
        let info = PagePrinting.info()
        #expect(info.horizontalPagination == .fit)
        #expect(info.topMargin == 36 && info.leftMargin == 36)
    }

    @Test func thePrintThreadDefersTheEmptyPageMarkToTheScreen() async {
        // AppKit can clear needsDisplay before the test resumes. Observe the actual invalidation instead.
        final class Mark: EmptySpaceMark {
            var redraws = 0
            override var needsDisplay: Bool {
                get { super.needsDisplay }
                set {
                    if newValue { redraws += 1 }
                    super.needsDisplay = newValue
                }
            }
        }
        let mark = Mark(frame: NSRect(origin: .zero, size: EmptySpaceMark.size))
        let before = mark.redraws
        await withCheckedContinuation { done in
            DispatchQueue.global().async {
                mark.draw(.zero)
                DispatchQueue.main.async { done.resume() }
            }
        }
        #expect(mark.redraws == before + 1)
    }

    /// WebKit can draw the window frame from its print thread. Even a didSet on contentView
    /// gives Swift a main-actor getter that traps when AppKit reads it there.
    @Test func thePrintThreadReadsAppKitsContentViewGetter() throws {
        let popup = PopupWindowController.asking(configuration: WKWebViewConfiguration(), features: WKWindowFeatures(), parent: nil, opener: nil)
        defer { popup.discardHeldPage() }
        let window = try #require(popup.window)
        let getter = #selector(getter: NSWindow.contentView)
        let original = try #require(class_getInstanceMethod(NSWindow.self, getter))
        #expect(class_getInstanceMethod(BrowserWindow.self, getter) == original)
        #expect(class_getInstanceMethod(type(of: window), getter) == original)
    }

    /// A page saved as a PDF says it's done on the main thread, though WebKit prints it on one of its own; a see-through
    /// page has the window behind it drawn from there too.
    @Test(arguments: [false, true]) func aPageSavesAsAPDFAndSaysSo(seeThrough: Bool) async throws {
        let window = BrowserWindow(contentRect: NSRect(x: -6000, y: 200, width: 600, height: 400))
        defer { window.close() }
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 600, height: 400)), holder = PageHolder(holding: webView)
        holder.frame = webView.frame
        window.contentView?.addSubview(holder)
        window.orderBack(nil)
        webView.loadHTMLString("<p>Everything is on track.</p>", baseURL: nil)
        for _ in 0..<200 where webView.isLoading { try await Task.sleep(for: .milliseconds(25)) }
        if seeThrough { WebKitPrivateAPI.setDrawsBackground(false, of: webView) }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("print-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: file) }
        let operation = webView.printOperation(with: PagePrinting.savingInfo(to: file))
        operation.view?.frame = webView.bounds
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        var worked: Bool?
        PagePrinting.run(operation, for: window) { worked = $0 }
        for _ in 0..<2000 where worked == nil {
            for view in [window.contentView, holder, webView] { view?.needsDisplay = true }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(worked == true)
        #expect(PDFDocument(url: file)?.string?.contains("on track") == true)
    }

    /// A page's print() in a background tab (its page has no window) never gets a sheet: it's finished at once.
    @Test func aBackgroundTabsPrintFinishesAtOnce() {
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        #expect(!PagePrinting.isShown(webView, in: nil))
        var finished = false
        PagePrinting.printForPage(webView, frame: nil, in: nil) { finished = true }
        #expect(finished)
    }

    /// A page asking again just after its sheet closed is let be; after the pause it may ask again.
    @Test func printingAgainStraightAwayIsLetBe() {
        let now = Date()
        #expect(PagePrinting.mayPrint(shown: true, lastClosed: nil, now: now))
        #expect(!PagePrinting.mayPrint(shown: false, lastClosed: nil, now: now))
        #expect(!PagePrinting.mayPrint(shown: true, lastClosed: now.addingTimeInterval(-1), now: now))
        #expect(PagePrinting.mayPrint(shown: true, lastClosed: now.addingTimeInterval(-PagePrinting.pause - 0.1), now: now))
    }
}

/// Capture's arithmetic (#457): an area from a drag, its grips and nudges, how an element is taken, the card's
/// picture and the file's name.
struct PageCaptureGeometryTests {
    @MainActor @Test func aClickWithoutADragGivesNoEmptyCursorRect() {
        // A zero-size selection once handed AppKit a null move area, which it throws on, and Zigzag quit.
        for selection in [NSRect(x: 200, y: 150, width: 0, height: 0), NSRect(x: 200, y: 150, width: 6, height: 40)] {
            let rects = CaptureOverlay.cursorRects(for: selection)
            #expect(rects.allSatisfy { !$0.0.isNull && !$0.0.isEmpty && $0.0.width.isFinite })
            #expect(rects.count == 8)
        }
        #expect(CaptureOverlay.cursorRects(for: NSRect(x: 100, y: 100, width: 200, height: 100)).count == 9)
        #expect(CaptureOverlay.cursorRects(for: NSRect(x: CGFloat.nan, y: 0, width: 10, height: 10)).isEmpty)
    }

    let bounds = NSRect(x: 0, y: 0, width: 800, height: 600)

    @Test func aDragMakesAnAreaWithinThePage() {
        #expect(CaptureGeometry.rect(from: NSPoint(x: 300, y: 200), to: NSPoint(x: 100, y: 50), in: bounds) == NSRect(x: 100, y: 50, width: 200, height: 150))
        #expect(CaptureGeometry.rect(from: NSPoint(x: 700, y: 500), to: NSPoint(x: 900, y: 700), in: bounds) == NSRect(x: 700, y: 500, width: 100, height: 100))
        #expect(CaptureGeometry.sizeText(NSSize(width: 640.4, height: 359.6)) == "640 × 360")
    }

    @Test func gripsResizeAndTurnOver() {
        let r = NSRect(x: 100, y: 100, width: 200, height: 100)
        #expect(CaptureGeometry.handles(of: r).count == 8)
        #expect(CaptureGeometry.handles(of: r)[0] == NSPoint(x: 100, y: 100))
        #expect(CaptureGeometry.handles(of: r)[4] == NSPoint(x: 300, y: 200))
        #expect(CaptureGeometry.resized(r, handle: 4, to: NSPoint(x: 400, y: 300), in: bounds) == NSRect(x: 100, y: 100, width: 300, height: 200))
        #expect(CaptureGeometry.resized(r, handle: 1, to: NSPoint(x: 999, y: 50), in: bounds) == NSRect(x: 100, y: 50, width: 200, height: 150))
        // Past the opposite edge it turns over instead of vanishing.
        #expect(CaptureGeometry.resized(r, handle: 7, to: NSPoint(x: 350, y: 0), in: bounds) == NSRect(x: 300, y: 100, width: 50, height: 100))
    }

    @Test func movingKeepsTheSizeAndStopsAtTheEdges() {
        let r = NSRect(x: 100, y: 100, width: 200, height: 100)
        #expect(CaptureGeometry.moved(r, by: NSPoint(x: 10, y: -5), in: bounds) == NSRect(x: 110, y: 95, width: 200, height: 100))
        #expect(CaptureGeometry.moved(r, by: NSPoint(x: 1000, y: 1000), in: bounds) == NSRect(x: 600, y: 500, width: 200, height: 100))
        #expect(CaptureGeometry.moved(r, by: NSPoint(x: -1000, y: -1000), in: bounds) == NSRect(x: 0, y: 0, width: 200, height: 100))
    }

    @Test func anElementIsTakenWholeEvenOffScreen() {
        let screen = NSSize(width: 800, height: 600)
        func route(_ r: NSRect, inner: Bool = false, pinned: Bool = false) -> CaptureGeometry.Route {
            CaptureGeometry.route(css: r, viewport: screen, inner: inner, pinned: pinned)
        }
        #expect(route(NSRect(x: 10, y: 10, width: 300, height: 200)) == .onScreen)
        #expect(route(NSRect(x: 10, y: 900, width: 300, height: 200)) == .scrollIntoView)
        #expect(route(NSRect(x: 10, y: 400, width: 300, height: 400)) == .scrollIntoView)
        #expect(route(NSRect(x: 10, y: 100, width: 700, height: 2000)) == .whole)
        #expect(route(NSRect(x: 10, y: 100, width: 700, height: 2000), inner: true) == .visiblePart)
        #expect(route(NSRect(x: 0, y: 500, width: 800, height: 200), pinned: true) == .visiblePart)
    }

    @Test func anElementIsTakenWithinAFixedNumberOfScreenfulsAndArea() {
        let viewport = NSSize(width: 800, height: 600)
        let normal = NSRect(x: 10, y: 100, width: 700, height: 2000)
        #expect(CaptureGeometry.clamp(normal, viewport: viewport) == normal)
        // Scrolled near its end, with what follows it in view: still all of it.
        let ending = NSRect(x: -500, y: -1700, width: 900, height: 2000)
        #expect(CaptureGeometry.clamp(ending, viewport: viewport) == ending)
        // A page's enormous element is kept to 40 screenfuls across and 40 in area, still over the viewport.
        let huge = CaptureGeometry.clamp(NSRect(x: -10_000_000, y: -10_000_000, width: 20_000_000, height: 20_000_000), viewport: viewport)
        let maxArea = viewport.width * viewport.height * CaptureGeometry.maxViewports
        #expect(CaptureGeometry.maxViewports == 40)
        #expect(huge.width > 0 && huge.height > 0)
        #expect(huge.width <= viewport.width * CaptureGeometry.maxViewports)
        #expect(huge.height <= viewport.height * CaptureGeometry.maxViewports)
        #expect(huge.width * huge.height <= maxArea + 1)
        #expect(huge.maxX >= 0 && huge.minX <= viewport.width && huge.maxY >= 0 && huge.minY <= viewport.height)
        // Zoomed into the web view's points it is bounded too.
        let page = CaptureGeometry.clamp(NSRect(x: 2_000_000, y: 2_000_000, width: 10_000_000, height: 10_000_000), viewport: viewport)
            .offsetBy(dx: 500, dy: 900)
        #expect(CaptureGeometry.viewRect(css: page, zoom: 1.5).width <= viewport.width * CaptureGeometry.maxViewports * 1.5 + 0.001)
        #expect(CaptureGeometry.viewRect(css: page, zoom: 1.5).height <= viewport.height * CaptureGeometry.maxViewports * 1.5 + 0.001)
        // Nothing or no place is no picture.
        for bad in [NSRect(x: 0, y: 0, width: 0, height: 10), NSRect(x: 0, y: 0, width: -10, height: 10),
                    NSRect(x: CGFloat.nan, y: 0, width: 10, height: 10), NSRect(x: 0, y: 0, width: CGFloat.infinity, height: 10)] {
            #expect(CaptureGeometry.clamp(bad, viewport: viewport) == .zero, "\(bad)")
        }
        #expect(CaptureGeometry.clamp(NSRect(x: 0, y: 0, width: 10, height: 10), viewport: .zero) == .zero)
    }

    /// WebKit splits a PDF taller than 14,400 points into pages: the picture is all of them, in order.
    @Test func aLongPictureIsDrawnToItsEnd() throws {
        let data = NSMutableData()
        let context = try #require(CGDataConsumer(data: data).flatMap { CGContext(consumer: $0, mediaBox: nil, nil) })
        // Red, green and blue.
        for (index, height) in [14_400, 14_400, 600].enumerated() {
            var box = CGRect(x: 0, y: 0, width: 20, height: height)
            context.beginPage(mediaBox: &box)
            context.setFillColor(CGColor(red: index == 0 ? 1 : 0, green: index == 1 ? 1 : 0, blue: index == 2 ? 1 : 0, alpha: 1))
            context.fill(box)
            context.endPage()
        }
        context.closePDF()
        let png = try #require(PageScreenshot.render(data as Data, backing: 1))
        let picture = try #require(NSBitmapImageRep(data: png))
        #expect(picture.pixelsWide == 20 && picture.pixelsHigh == 29_400)
        for (y, page) in [(5, 0), (14_390, 0), (14_410, 1), (28_790, 1), (28_810, 2), (29_395, 2)] {
            let color = try #require(picture.colorAt(x: 10, y: y)?.usingColorSpace(.sRGB))
            let parts = [color.redComponent, color.greenComponent, color.blueComponent]
            #expect(parts.map { $0 > 0.7 } == [page == 0, page == 1, page == 2], "\(y): \(parts)")
        }
    }

    @Test func picturesFollowZoomOnWholePixels() {
        #expect(CaptureGeometry.viewRect(css: NSRect(x: 8, y: 16, width: 100, height: 40), zoom: 1.25) == NSRect(x: 10, y: 20, width: 125, height: 50))
        #expect(CaptureGeometry.pixelAligned(NSRect(x: 10.3, y: 0.26, width: 100.1, height: 50), scale: 2) == NSRect(x: 10.5, y: 0.5, width: 100, height: 50))
        #expect(CaptureGeometry.pixelAligned(NSRect(x: 10.3, y: 0.26, width: 100.1, height: 50), scale: 1) == NSRect(x: 10, y: 0, width: 100, height: 50))
    }

    @Test func theCardShowsTheWholePictureAtItsShape() {
        func size(_ w: CGFloat, _ h: CGFloat) -> NSSize { CaptureGeometry.thumbnailSize(for: NSSize(width: w, height: h), width: 280, maxHeight: 320) }
        #expect(size(1000, 500) == NSSize(width: 280, height: 140))
        #expect(size(1000, 1000) == NSSize(width: 280, height: 280))
        // Taller than the most the card shows: that much, its top.
        #expect(size(1000, 1400) == NSSize(width: 280, height: 320))
        #expect(CaptureGeometry.thumbnailShowsTop(for: NSSize(width: 1000, height: 1400), in: size(1000, 1400)))
        // A banner: the card's width, just shorter.
        #expect(size(1400, 150) == NSSize(width: 280, height: 30))
        // Thinner than the least the card shows: that much, the picture centered in it.
        #expect(size(2000, 50) == NSSize(width: 280, height: Tokens.Space.x6))
    }

    @Test func aFullPageShowsItsTopAtTheCardsWidth() {
        for image in [NSSize(width: 1400, height: 9000), NSSize(width: 600, height: 1800), NSSize(width: 100, height: 20_000), NSSize(width: 333, height: 777)] {
            let box = CaptureGeometry.thumbnailSize(for: image, width: 216, maxHeight: 160)
            #expect(box == NSSize(width: 216, height: 160), "\(image)")
            #expect(CaptureGeometry.thumbnailShowsTop(for: image, in: box), "\(image)")
            let drawn = CaptureGeometry.thumbnailPicture(for: image, in: box)
            #expect(drawn.origin == .zero && drawn.width == box.width, "\(image)")
            #expect(abs(drawn.width / drawn.height - image.width / image.height) < 1e-9, "\(image)")
            // The top of the capture, all its width, at the frame's shape.
            let source = CaptureGeometry.thumbnailSource(for: image, in: box)
            #expect(source.origin == .zero && abs(source.width - image.width) < 1e-6, "\(image)")
            #expect(abs(source.width / source.height - box.width / box.height) < 1e-9, "\(image)")
        }
    }

    @Test func theCardsPictureIsNeverStretched() {
        let images: [NSSize] = [NSSize(width: 1000, height: 500), NSSize(width: 1400, height: 150), NSSize(width: 1000, height: 700),
                                NSSize(width: 1000, height: 740), NSSize(width: 3000, height: 7), NSSize(width: 4, height: 2)]
        for image in images {
            let box = CaptureGeometry.thumbnailSize(for: image, width: 216, maxHeight: 160)
            #expect(!CaptureGeometry.thumbnailShowsTop(for: image, in: box), "\(image)")
            let drawn = CaptureGeometry.thumbnailPicture(for: image, in: box)
            #expect(abs(drawn.width / drawn.height - image.width / image.height) < 1e-9 * image.width / image.height, "\(image)")
            // The whole capture shows.
            let source = CaptureGeometry.thumbnailSource(for: image, in: box)
            #expect(source.width > image.width - image.width / box.width && source.height > image.height - image.height / box.height, "\(image)")
            // Within the frame but for under a point of rounding, and centered in it.
            #expect(drawn.width - box.width < 1 && drawn.height - box.height < 1, "\(image)")
            #expect(abs(drawn.midX - box.width / 2) < 1e-9 && abs(drawn.midY - box.height / 2) < 1e-9, "\(image)")
            // The frame hugs the picture unless the picture is thinner than the least the card shows.
            if box.width > Tokens.Space.x6, box.height > Tokens.Space.x6 {
                #expect(abs(drawn.width - box.width) < 1 && abs(drawn.height - box.height) < 1, "\(image)")
            }
        }
    }

    @Test func theFileIsNamedAfterThePageAndTheTime() {
        var parts = DateComponents()
        (parts.year, parts.month, parts.day, parts.hour, parts.minute, parts.second) = (2026, 11, 21, 14, 3, 22)
        let date = Calendar.current.date(from: parts)!
        #expect(CaptureGeometry.fileName(title: "Docs: a/b", date: date) == "Docs- a-b 2026-11-21 at 14.03.22.png")
        #expect(CaptureGeometry.fileName(title: "  ", date: date) == "Capture 2026-11-21 at 14.03.22.png")
        // A page can't hide a name behind a dot, a dash or invisible characters.
        #expect(CaptureGeometry.fileName(title: " . -..hidden ", date: date) == "hidden 2026-11-21 at 14.03.22.png")
        #expect(CaptureGeometry.fileName(title: "Invoice\u{202E}fdp", date: date) == "Invoicefdp 2026-11-21 at 14.03.22.png")
        let long = CaptureGeometry.fileName(title: String(repeating: "x", count: 200), date: date)
        #expect(long.hasPrefix(String(repeating: "x", count: 80) + " 2026"))
        // The cap is in UTF-8 bytes, so an emoji-heavy title fits the disk without a half character.
        let emoji = CaptureGeometry.fileName(title: String(repeating: "😀", count: 100), date: date)
        #expect(emoji.utf8.count <= 255)
        #expect(emoji.hasPrefix(String(repeating: "😀", count: 20)))
        #expect(emoji.hasSuffix(" 2026-11-21 at 14.03.22.png"))
        #expect(!emoji.unicodeScalars.contains { $0.value == 0xFFFD })
    }
}

@MainActor struct PageCaptureKeysTests {
    private func key(_ characters: String, code: UInt16, flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                                      characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }

    /// ⇧⌘2 then ⌘T: the bar takes the typing, so Capture ends; a key Capture has no use for goes on (#457).
    @Test func theCommandBarEndsCaptureAndCaptureKeepsItsKeys() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "http://127.0.0.1:9/capture")!, title: "Capture", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        controller.window?.layoutIfNeeded()
        controller.capture.begin()
        #expect(controller.capture.isActive)
        #expect(controller.capture.handle(try key("x", code: 7)))
        #expect(controller.capture.handle(try key("1", code: 18)))
        #expect(!controller.capture.handle(try key("f", code: 3, flags: .command)))
        #expect(controller.capture.isActive)
        controller.commandBarWillShow()
        #expect(!controller.capture.isActive)
        controller.capture.begin()
        #expect(controller.capture.handle(try key("\u{1b}", code: 53)))
        #expect(!controller.capture.isActive)
    }

    /// The toolbar holds still while an area is drawn and for a click that slips, opens for Capture as the drag ends,
    /// keeps it while another area is drawn, and closes when there's none.
    @Test func theToolbarOpensForCaptureWhenTheDragEnds() throws {
        Tokens.Motion.debugAnimationsOn = true
        defer { Tokens.Motion.debugAnimationsOn = false }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "http://127.0.0.1:9/capture")!, title: "Capture", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 1000, height: 600))
        defer { controller.window?.close() }
        let window = try #require(controller.window)
        window.layoutIfNeeded()
        controller.capture.begin(.area)
        let shown = controller.root.overlay.subviews
        let overlay = try #require(shown.compactMap { $0 as? CaptureOverlay }.first)
        let toolbar = try #require(shown.compactMap { $0 as? CaptureToolbar }.first)
        func send(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) throws {
            let event = try #require(NSEvent.mouseEvent(with: type, location: overlay.convert(NSPoint(x: x, y: y), to: nil), modifierFlags: [], timestamp: 0,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            switch type {
            case .leftMouseDown: overlay.mouseDown(with: event)
            case .leftMouseDragged: overlay.mouseDragged(with: event)
            default: overlay.mouseUp(with: event)
            }
        }
        let still = toolbar.frame

        try send(.leftMouseDown, 100, 100)
        try send(.leftMouseDragged, 103, 102)
        #expect(overlay.selection != nil && !toolbar.showsCapture && toolbar.frame == still)
        try send(.leftMouseUp, 103, 102)
        #expect(overlay.selection == nil && !toolbar.showsCapture && toolbar.frame == still)

        try send(.leftMouseDown, 100, 100)
        try send(.leftMouseDragged, 300, 200)
        #expect(overlay.selection != nil && !toolbar.showsCapture && toolbar.frame == still)
        try send(.leftMouseUp, 300, 200)
        #expect(toolbar.showsCapture && toolbar.frame.width > still.width && abs(toolbar.frame.midX - still.midX) <= 1, "\(toolbar.frame) \(still)")
        let body = try #require(toolbar.subviews.first { $0 is ColorView })
        #expect(body.layer?.animation(forKey: "glideSize") != nil)

        try send(.leftMouseDown, 400, 100)
        try send(.leftMouseDragged, 402, 101)
        #expect(toolbar.showsCapture)
        try send(.leftMouseUp, 402, 101)
        #expect(!toolbar.showsCapture && toolbar.frame == still, "\(toolbar.frame) \(still)")
    }

    /// Russian types "ф" on the A key and "у" on E: the key picks the mode. AZERTY's A key types "q", which picks none.
    @Test func modeKeysWorkOnLayoutsWithoutLatinLetters() {
        #expect(PageCapture.mode(typed: "ф", keyCode: 0) == .area)
        #expect(PageCapture.mode(typed: "у", keyCode: 14) == .element)
        #expect(PageCapture.mode(typed: "а", keyCode: 3) == .fullPage)
        #expect(PageCapture.mode(typed: "м", keyCode: 9) == .visible)
        #expect(PageCapture.mode(typed: "ы", keyCode: 1) == nil)
        #expect(PageCapture.mode(typed: "A", keyCode: 0) == .area)
        #expect(PageCapture.mode(typed: "q", keyCode: 0) == nil)
        #expect(PageCapture.mode(typed: "a", keyCode: 12) == .area)
        #expect(PageCapture.mode(typed: "", keyCode: 0) == nil)
    }
}

/// Capture over a real page.
@MainActor @Suite(.serialized)
struct PageCaptureOnPageTests {
    private func until(_ seconds: Double = 10, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds / 0.02) {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    /// A window with one tab at a page of `body`, loaded and at its size.
    private func page(_ body: String, _ run: (BrowserWindowController, Tab, WKWebView) async throws -> Void) async throws {
        let server = try LocalPageServer { _, path in .html("<!doctype html><title>\(path)</title>\(body)") }
        defer { server.stop() }
        let url = try await server.start().appendingPathComponent("page")
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: url, title: "Page", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 700))
        defer { controller.window?.close() }
        controller.window?.orderFrontRegardless()
        #expect(await until { tab.webView?.url == url && tab.webView?.isLoading == false })
        let webView = try #require(tab.webView)
        var sized = false
        for _ in 0..<200 where !sized {
            sized = abs((try await webView.evaluateJavaScript("innerWidth") as? Double ?? 0) - webView.bounds.width) <= 1
            if !sized { try await Task.sleep(for: .milliseconds(20)) }
        }
        #expect(sized)
        try await run(controller, tab, webView)
    }

    /// A page that counts posts in its address as you scroll is still the page; another one ends Capture.
    @Test func capturingStaysAsThePageRewritesItsAddress() async throws {
        try await page("<div style='height:4000px'>Topic</div>") { controller, tab, webView in
            controller.capture.begin(.area)
            #expect(controller.capture.isActive)
            _ = try await webView.evaluateJavaScript("history.replaceState(null, '', '/page/2'); 0")
            #expect(await until { tab.url?.path == "/page/2" })
            _ = try await webView.evaluateJavaScript("location.hash = 'later'; 0")
            #expect(await until { tab.url?.fragment == "later" })
            #expect(controller.capture.isActive)
            _ = try await webView.evaluateJavaScript("location.href = '/other'; 0")
            #expect(await until { !controller.capture.isActive })
        }
    }

    /// Element's picture of what's at `point` of the page's own coordinates, and the part of the overlay it lit.
    private func element(at point: NSPoint, zoom: CGFloat, in controller: BrowserWindowController) async throws -> (picture: NSBitmapImageRep, lit: NSRect) {
        let capture = controller.capture
        capture.begin(.element)
        capture.debugHover(NSPoint(x: point.x * zoom, y: point.y * zoom))
        var lit: [Double] { capture.debugState["highlight"] as? [Double] ?? [] }
        #expect(await until { lit.count == 4 })
        let box = try #require(lit.count == 4 ? NSRect(x: lit[0], y: lit[1], width: lit[2], height: lit[3]) : nil)
        capture.take(.element)
        #expect(await until { capture.debugPreview != nil })
        capture.dismissPreview()
        let data = try #require(PageCapture.pasteboard.data(forType: .png))
        return (try #require(NSBitmapImageRep(data: data)), box)
    }

    /// Whether the picture is all the element's: its color in the middle and at each corner, at its shape.
    private func shows(_ picture: NSBitmapImageRep, red: Bool = false, green: Bool = false, blue: Bool = false, size: NSSize) -> Bool {
        let right = picture.pixelsWide - 3, foot = picture.pixelsHigh - 3
        let shape = Double(picture.pixelsWide) / Double(picture.pixelsHigh) / Double(size.width / size.height)
        return abs(shape - 1) < 0.03 && [(2, 2), (right, 2), (2, foot), (right, foot), (right / 2, foot / 2)].allSatisfy { x, y in
            guard let color = picture.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
            return (color.redComponent > 0.7) == red && (color.greenComponent > 0.7) == green && (color.blueComponent > 0.7) == blue
        }
    }

    /// Pinched in, Element lights what's under the pointer and takes that, whole: on screen, partly off it, taller
    /// than what shows, and many screenfuls long.
    @Test func elementIsRightOnAPinchedPage() async throws {
        let body = """
        <style>body { margin: 0; height: 4000px } div { position: absolute; width: 60px }</style>
        <div style='background:#f00;left:40px;top:40px;height:40px'></div>
        <div style='background:#00f;left:200px;height:100px'></div>
        <div style='background:#0f0;left:300px;top:120px'></div>
        <div style='background:#ff0;left:120px;top:120px'></div>
        """
        try await page(body) { controller, _, webView in
            let height = webView.bounds.height
            let shown = NSRect(origin: .zero, size: webView.bounds.size)
            let half = NSRect(x: 200, y: height / 2 - 50, width: 60, height: 100), tall = NSRect(x: 300, y: 120, width: 60, height: height)
            let long = NSRect(x: 120, y: 120, width: 60, height: height * 25)
            _ = try await webView.evaluateJavaScript("const boxes = document.querySelectorAll('div'); boxes[1].style.top = '\(half.minY)px'; boxes[2].style.height = '\(tall.height)px'; boxes[3].style.height = '\(long.height)px'; 0")
            webView.magnification = 2
            for scroll in [NSPoint.zero, NSPoint(x: 30, y: 20)] {
                var scrolled = false
                for _ in 0..<200 where !scrolled {
                    let place = try await webView.evaluateJavaScript("scrollTo({ left: \(scroll.x), top: \(scroll.y), behavior: 'instant' }); [visualViewport.scale, scrollX, scrollY]") as? [Double]
                    scrolled = place == [2, Double(scroll.x), Double(scroll.y)]
                    if !scrolled { try await Task.sleep(for: .milliseconds(20)) }
                }
                #expect(scrolled)
                func lights(_ lit: NSRect, _ box: NSRect) -> Bool {
                    let box = box.offsetBy(dx: -scroll.x, dy: -scroll.y)
                    let seen = NSRect(x: box.minX * 2, y: box.minY * 2, width: box.width * 2, height: box.height * 2).intersection(shown)
                    return abs(lit.minX - seen.minX) <= 1 && abs(lit.minY - seen.minY) <= 1 && abs(lit.maxX - seen.maxX) <= 1 && abs(lit.maxY - seen.maxY) <= 1
                }
                @MainActor func take(_ box: NSRect, at y: CGFloat) async throws -> (picture: NSBitmapImageRep, lit: NSRect) {
                    try await element(at: NSPoint(x: box.midX - scroll.x, y: y - scroll.y), zoom: 2, in: controller)
                }
                let whole = NSRect(x: 40, y: 40, width: 60, height: 40)
                let onScreen = try await take(whole, at: whole.midY)
                #expect(lights(onScreen.lit, whole), "\(onScreen.lit)")
                #expect(shows(onScreen.picture, red: true, size: whole.size))

                let scrolledTo = try await take(half, at: height / 2 - 30)
                #expect(lights(scrolledTo.lit, half), "\(scrolledTo.lit)")
                #expect(shows(scrolledTo.picture, blue: true, size: half.size))
                #expect(try await webView.evaluateJavaScript("[scrollX, scrollY]") as? [Double] == [Double(scroll.x), Double(scroll.y)])

                let drawn = try await take(tall, at: 150)
                #expect(lights(drawn.lit, tall), "\(drawn.lit)")
                #expect(shows(drawn.picture, green: true, size: tall.size))

                let longest = try await take(long, at: 150)
                #expect(lights(longest.lit, long), "\(longest.lit)")
                #expect(shows(longest.picture, red: true, green: true, size: long.size))
            }
        }
    }

    /// Where Full Page's scrolls put a page and its boxes, as each is asked for. Heard in the script world they run in.
    private final class Scrolls: NSObject, WKScriptMessageHandler {
        static let name = "zigzagTestScrolls"
        static let script = """
        const tell = (y) => webkit.messageHandlers.\(name).postMessage(y);
        const page = window.scrollTo, box = Element.prototype.scrollTo;
        window.scrollTo = function (...to) { page.apply(window, to); tell(scrollY); };
        Element.prototype.scrollTo = function (...to) { box.apply(this, to); tell(this.scrollTop); };
        """
        private(set) var places: [Double] = []

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            if let y = message.body as? Double { places.append(y) }
        }
    }

    private func hearScrolls(of webView: WKWebView) async throws -> Scrolls {
        let scrolls = Scrolls()
        webView.configuration.userContentController.add(scrolls, contentWorld: .defaultClient, name: Scrolls.name)
        _ = try await webView.callAsyncJavaScript(Scrolls.script, contentWorld: .defaultClient)
        return scrolls
    }

    /// With smooth scrolling in its style (Bootstrap's default) each scroll still lands at once: at the top for the
    /// picture, and back where you were.
    @Test func fullPageScrollsAtOnceOnASmoothPage() async throws {
        try await page("<style>html { scroll-behavior: smooth }</style><div style='height:3000px'>Long</div>") { _, _, webView in
            _ = try await webView.evaluateJavaScript("scrollTo({ top: 900, behavior: 'instant' }); 0")
            let scrolls = try await hearScrolls(of: webView)
            #expect(await PageScreenshot.capture(webView).0 != nil)
            #expect(await until { scrolls.places.last == 900 }, "\(scrolls.places)")
            // Down the page a step at a time, then the top, then back.
            let down = Array(scrolls.places.dropLast(2))
            #expect(down == down.sorted() && (down.last ?? 0) > 900, "\(scrolls.places)")
            #expect(scrolls.places.dropLast().last == 0, "\(scrolls.places)")
        }
    }

    /// The still over the page goes once the page, or the box that scrolls inside it, is back where you were.
    @Test(arguments: [false, true]) func fullPageUncoversThePageWhereYouWere(inside: Bool) async throws {
        let body = inside
            ? "<style>body { margin: 0; overflow: hidden }</style><div id='box' style='height:100vh;overflow-y:auto'><div style='height:3000px'>Long</div></div>"
            : "<div style='height:3000px'>Long</div>"
        try await page(body) { _, _, webView in
            _ = try await webView.evaluateJavaScript("(document.getElementById('box') || document.scrollingElement).scrollTop = 900; 0")
            let scrolls = try await hearScrolls(of: webView)
            let (picture, onScreenOnly) = await PageScreenshot.capture(webView)
            // At once: the still goes as the picture is handed over.
            #expect(scrolls.places.last == 900, "\(scrolls.places)")
            #expect(!webView.subviews.contains { $0 is NSImageView })
            #expect(picture != nil && !onScreenOnly)
        }
    }
}

/// What dragging a capture out carries: a real file under its name, written once, kept a day, a private window's
/// apart, and the PNG.
@MainActor @Suite(.serialized)
struct CaptureDragFilesTests {
    static func png() throws -> Data {
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 6, bitsPerSample: 8, samplesPerPixel: 4,
                                                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        return try #require(rep.representation(using: .png, properties: [:]))
    }

    static func scratch() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ZigzagTests-CaptureDrag-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func card(_ data: Data, name: String, folder: URL?) -> CapturePreview {
        CapturePreview(image: NSImage(data: data) ?? NSImage(), data: data, name: name, note: nil, dragFolder: folder)
    }

    @Test func aDragCarriesTheFileWrittenOnceAndThePicture() throws {
        let data = try Self.png()
        let folder = Self.scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let name = "Example 2026-12-09 at 12.00.00.png"
        let card = Self.card(data, name: name, folder: folder)
        let before = CaptureDragFiles.writes.withLock { $0 }
        let item = try #require(card.debugDragItem() as? NSPasteboardItem)
        #expect(item.types.contains(.fileURL) && item.types.contains(.png))
        let url = try #require(item.string(forType: .fileURL).flatMap(URL.init(string:)))
        #expect(url.isFileURL && url.lastPathComponent == name)
        #expect(url.path.hasPrefix(folder.path))
        #expect(try Data(contentsOf: url) == data)
        #expect(item.data(forType: .png) == data)
        // A second drag carries the same file, not another.
        let again = try #require(card.debugDragItem() as? NSPasteboardItem)
        #expect(again.string(forType: .fileURL) == item.string(forType: .fileURL))
        #expect(CaptureDragFiles.writes.withLock { $0 } == before + 1)
    }

    @Test func theSharedFolderIsZigzagsOwnCaches() throws {
        let data = try Self.png()
        let item = try #require(Self.card(data, name: "Shared.png", folder: nil).debugDragItem() as? NSPasteboardItem)
        let url = try #require(item.string(forType: .fileURL).flatMap(URL.init(string:)))
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        #expect(url.path.hasPrefix(Paths.support.appendingPathComponent("Caches/Captures").path), "\(url.path)")
    }

    @Test func aPrivateWindowsCaptureLandsInItsOwnFolder() throws {
        let data = try Self.png()
        let id = UUID()
        let folder = CaptureDragFiles.privateFolder(id)
        defer { try? FileManager.default.removeItem(at: folder) }
        let item = try #require(Self.card(data, name: "Private.png", folder: folder).debugDragItem() as? NSPasteboardItem)
        let url = try #require(item.string(forType: .fileURL).flatMap(URL.init(string:)))
        #expect(url.path.hasPrefix(CaptureDragFiles.privateFolders.appendingPathComponent(id.uuidString).path), "\(url.path)")
        #expect(FileManager.default.fileExists(atPath: url.path))
    }

    @Test func cleanUpTakesOutOnlyWhatsADayOld() throws {
        let data = try Self.png()
        let folder = Self.scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let old = try CaptureDragFiles.write(data, name: "Old.png", in: folder)
        let fresh = try CaptureDragFiles.write(data, name: "Fresh.png", in: folder)
        let twoDays = Date().addingTimeInterval(-2 * CaptureDragFiles.keep)
        try FileManager.default.setAttributes([.modificationDate: twoDays], ofItemAtPath: old.deletingLastPathComponent().path)
        let hours = Date().addingTimeInterval(-CaptureDragFiles.keep / 2)
        try FileManager.default.setAttributes([.modificationDate: hours], ofItemAtPath: fresh.deletingLastPathComponent().path)
        CaptureDragFiles.cleanUp(folder)
        #expect(!FileManager.default.fileExists(atPath: old.path))
        #expect(FileManager.default.fileExists(atPath: fresh.path))
    }
}
