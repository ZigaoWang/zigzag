import AppKit
import Testing
@testable import Zigzag

/// The getting-started guide: its steps in order, what moves it on, and where its ring may go.
@MainActor @Suite(.serialized)
struct TutorialTests {
    /// Each test keeps the guide's progress in a scratch suite, never the app's own defaults.
    private func withScratchStore(_ body: () -> Void) {
        let name = "TutorialTests.\(UUID().uuidString)"
        let saved = Tutorial.store
        Tutorial.store = UserDefaults(suiteName: name)!
        defer {
            Tutorial.store.removeScratchSuite(name)
            Tutorial.store = saved
        }
        Tutorial.restart()
        body()
    }

    @Test func stepsComeInOrder() {
        // The overview comes before Split View: its two pages are two cards there, then the pair to put side by side.
        #expect(Tutorial.tasks.map(\.id) == ["newTab", "pin", "peek", "overview", "split", "space", "switch"])
    }

    @Test func onlyTheCurrentStepCounts() {
        withScratchStore {
            #expect(Tutorial.current?.id == "newTab")
            Tutorial.complete("pin")
            #expect(!Tutorial.done.contains("pin"))
            Tutorial.complete("newTab")
            #expect(Tutorial.current?.id == "pin")
        }
    }

    @Test func overviewCountsOnceYouLeaveIt() {
        withScratchStore {
            Tutorial.done = ["newTab", "pin", "peek"]
            #expect(Tutorial.current?.id == "overview")
            // Leaving without having opened it: nothing.
            Tutorial.overviewClosed()
            #expect(Tutorial.current?.id == "overview")
            // Opening it isn't the step yet.
            Tutorial.overviewOpened()
            #expect(Tutorial.current?.id == "overview")
            // Back on a tab: done.
            Tutorial.overviewClosed()
            #expect(Tutorial.current?.id == "split")
        }
    }

    @Test func overviewOpenedEarlyDoesntCountLater() {
        withScratchStore {
            Tutorial.done = ["newTab"]
            // Opened during another step, then that step's done while it's open: leaving it doesn't skip ahead.
            Tutorial.overviewOpened()
            Tutorial.done = ["newTab", "pin", "peek"]
            Tutorial.overviewClosed()
            #expect(Tutorial.current?.id == "overview")
        }
    }

    @Test func aSpaceFromAnywhereCountsAndCanBeTakenBack() {
        withScratchStore {
            Tutorial.done = ["newTab", "pin", "peek", "overview", "split"]
            #expect(Tutorial.current?.id == "space")
            Tutorial.complete("space")
            #expect(Tutorial.current?.id == "switch")
            // Cancelled while naming it: the guide asks again.
            Tutorial.undo("space")
            #expect(Tutorial.current?.id == "space")
        }
    }

    @Test func finishedBeforeNewStepsStaysFinished() {
        withScratchStore {
            Tutorial.done = ["newTab", "pin", "peek", "space"]
            Tutorial.migrate()
            #expect(Tutorial.current == nil)
        }
    }

    @Test func ringFollowsTheCornerItRings() {
        let row = NSRect(x: 3, y: 200, width: 300, height: 30)
        // Pulled in tight by the window's edge: the row's own corner, not a big fixed one.
        #expect(Tutorial.ringRadius(inner: 6, visible: row, ring: row, fallback: 12) == 6)
        // The full outset: the row's corner grown by it.
        #expect(Tutorial.ringRadius(inner: 6, visible: row, ring: row.insetBy(dx: -5, dy: -5), fallback: 12) == 11)
        // Something without a corner of its own keeps the usual one.
        #expect(Tutorial.ringRadius(inner: 0, visible: row, ring: row, fallback: 12) == 12)
    }

    @Test func ringKeepsItsGapBesideTheWindowEdge() {
        let window = NSRect(x: 0, y: 0, width: 800, height: 600)
        // A sidebar row, the sidebar's padding in from the window's edge: the whole gap and ring on every side, not a
        // ring pulled onto the row's own edge.
        let row = NSRect(x: Tokens.Metric.sidebarPadding, y: 200, width: 224, height: 30)
        #expect(Tutorial.ringRect(visible: row, within: window) == row.insetBy(dx: -Tokens.Tour.ringOutset, dy: -Tokens.Tour.ringOutset))
    }

    @Test func ringStaysInsideTheWindow() {
        let window = NSRect(x: 0, y: 0, width: 800, height: 600)
        // The + in the bottom corner: a smaller ring, still round and centered on it, inside the window.
        let corner = Tutorial.ringRect(visible: NSRect(x: 770, y: 570, width: 28, height: 28), outset: 5, within: window, margin: 3)
        #expect(corner == NSRect(x: 771, y: 571, width: 26, height: 26))
        // Well inside: the full outset.
        let inside = Tutorial.ringRect(visible: NSRect(x: 100, y: 100, width: 200, height: 30), outset: 5, within: window, margin: 3)
        #expect(inside == NSRect(x: 95, y: 95, width: 210, height: 40))
        // A row hanging past the left edge (a sidebar sliding in) is ringed only where it shows, with no outset
        // past the edge.
        let left = Tutorial.ringRect(visible: NSRect(x: -50, y: 200, width: 200, height: 30), outset: 5, within: window, margin: 3)
        #expect(left == NSRect(x: 3, y: 200, width: 147, height: 30))
        // Every ring it makes is whole inside the window, less the margin.
        for rect in [corner, inside, left].compactMap({ $0 }) {
            #expect(window.insetBy(dx: 3, dy: 3).contains(rect))
        }
    }

    @Test func noKeysNoPressTheseKeys() {
        // A step whose shortcut was taken away in Settings says how to do it without keys.
        for task in Tutorial.tasks where task.keys.isEmpty {
            #expect(!task.note.contains("these keys"), "\(task.id): \(task.note)")
        }
    }

    @Test func lastStepFollowsWhereYouAre() {
        // Made in the sidebar, the new space opens: the step is to go back.
        #expect(Tutorial.switchGoesBack(currentSpaceIndex: 1))
        // Made in Settings, you're still in the first: the step is to go to the new one.
        #expect(!Tutorial.switchGoesBack(currentSpaceIndex: 0))
    }

    @Test func overviewPicturesOnlyUnseenLoadedPages() {
        #expect(Tab.needsPictureOutOfSight(hasWebView: true, onScreen: false, loaded: true, hasPicture: false))
        #expect(!Tab.needsPictureOutOfSight(hasWebView: true, onScreen: true, loaded: true, hasPicture: false))
        #expect(!Tab.needsPictureOutOfSight(hasWebView: true, onScreen: false, loaded: false, hasPicture: false))
        #expect(!Tab.needsPictureOutOfSight(hasWebView: true, onScreen: false, loaded: true, hasPicture: true))
        #expect(!Tab.needsPictureOutOfSight(hasWebView: false, onScreen: false, loaded: true, hasPicture: false))
    }

    @Test func draggedTabStaysInTheWindow() {
        let window = NSRect(x: 0, y: 0, width: 760, height: 560)
        let size = NSSize(width: 228, height: 30)
        let grab = CGPoint(x: 40, y: 15)
        // A narrow window: the middle of the drop is too near the edge for the whole tab.
        let narrow = TourDemo.dragEnd(drop: NSRect(x: 520, y: 0, width: 220, height: 560), grab: grab, size: size, within: window)
        #expect(narrow.x + size.width <= window.maxX)
        // A wide one: right over the middle of the drop.
        let wide = TourDemo.dragEnd(drop: NSRect(x: 400, y: 0, width: 360, height: 560), grab: grab, size: size, within: NSRect(x: 0, y: 0, width: 1400, height: 560))
        #expect(wide.x == CGFloat(540))
    }

    @Test func noRingForWhatYouCantSee() {
        let window = NSRect(x: 0, y: 0, width: 800, height: 600)
        #expect(Tutorial.ringRect(visible: nil, outset: 5, within: window, margin: 3) == nil)
        #expect(Tutorial.ringRect(visible: .zero, outset: 5, within: window, margin: 3) == nil)
        // Scrolled or slid fully out of the window.
        #expect(Tutorial.ringRect(visible: NSRect(x: 900, y: 100, width: 40, height: 20), outset: 5, within: window, margin: 3) == nil)
    }

    // MARK: Skip and what covers the card

    @Test func skipOnlySkipsTheStepItNames() {
        withScratchStore {
            Tutorial.skip("pin")
            #expect(Tutorial.current?.id == "newTab")
            Tutorial.skip("newTab")
            #expect(Tutorial.current?.id == "pin")
            #expect(Tutorial.skipped == "newTab")
        }
    }

    @Test func skippingTheOnlySpaceSkipsGoingBack() {
        withScratchStore {
            let before = Library.shared.snapshot
            defer { Library.shared.restore(before) }
            for extra in Library.shared.yourSpaces.dropFirst() { Library.shared.removeSpace(extra.id) }
            Tutorial.done = ["newTab", "pin", "peek", "overview", "split"]
            Tutorial.skip("space")
            #expect(Tutorial.current == nil)
        }
    }

    @Test func restartForgetsASkip() {
        withScratchStore {
            Tutorial.skip()
            Tutorial.restart()
            #expect(Tutorial.skipped == nil)
            #expect(Tutorial.current?.id == "newTab")
        }
    }

    @Test func cardGoesBesideWhatCoversIt() throws {
        let window = NSRect(x: 0, y: 0, width: 1470, height: 940)
        let page = NSRect(x: 290, y: 8, width: 1172, height: 924)
        let card = NSRect(x: 515, y: 836, width: 440, height: 64)
        // The space editor beside the sidebar, top to bottom: centered in the page right of it, at the same height.
        let editor = NSRect(x: 298, y: 60, width: 300, height: 860)
        let spot = try #require(Tutorial.cardSpot(card, page: page, window: window, covers: [editor], margin: 16, minWidth: 280))
        #expect(!spot.intersects(editor) && page.contains(spot))
        #expect(spot.minY == card.minY && spot.width == card.width)
        #expect(abs(spot.midX - (editor.maxX + page.maxX) / 2) <= 1)
        // Just missing it isn't clear of it: it moves off as if covered. A margin away, it stays.
        let near = NSRect(x: 214, y: 60, width: 300, height: 860)
        let moved = try #require(Tutorial.cardSpot(card, page: page, window: window, covers: [near], margin: 16, minWidth: 280))
        #expect(moved.minX >= near.maxX + 16 && moved.minY == card.minY && moved.width == card.width && page.contains(moved))
        #expect(Tutorial.cardSpot(card, page: page, window: window, covers: [near.offsetBy(dx: -15, dy: 0)], margin: 16, minWidth: 280) == card)
        // Clear of it already: it stays.
        #expect(Tutorial.cardSpot(card, page: page, window: window, covers: [NSRect(x: 300, y: 60, width: 200, height: 200)], margin: 16, minWidth: 280) == card)
        // A Mini down at the bottom with no room beside it: above it.
        let low = NSRect(x: 426, y: 300, width: 900, height: 640)
        let above = try #require(Tutorial.cardSpot(card, page: page, window: window, covers: [low], margin: 16, minWidth: 280))
        #expect(!above.intersects(low) && above.maxY <= low.minY)
        // One as tall as the page: beside it over the sidebar rather than under it.
        let tall = NSRect(x: 426, y: 30, width: 900, height: 900)
        let aside = try #require(Tutorial.cardSpot(card, page: page, window: window, covers: [tall], margin: 16, minWidth: 280))
        #expect(!aside.intersects(tall) && window.contains(aside))
        // Nowhere clear: nil.
        #expect(Tutorial.cardSpot(card, page: page, window: window, covers: [window], margin: 16, minWidth: 280) == nil)
    }

    // MARK: In a window

    /// A browser window, the owner's size unless given, off screen, with the guide's progress in a scratch suite.
    private func inWindow(size: NSSize = NSSize(width: 1470, height: 940), _ body: (BrowserWindowController) throws -> Void) rethrows {
        let name = "TutorialTests.\(UUID().uuidString)"
        let saved = Tutorial.store
        Tutorial.store = UserDefaults(suiteName: name)!
        let before = Library.shared.snapshot
        defer {
            SpaceEditorPanel.current?.close()
            Library.shared.restore(before)
            Tutorial.store.removeScratchSuite(name)
            Tutorial.store = saved
        }
        Tutorial.restart()
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        manager.select(manager.newTab(url: URL(string: "about:blank"), spaceID: space))
        _ = manager.newTab(url: URL(string: "about:blank"), spaceID: space)
        // On the screen, as a Zigzag Mini over it is: a window off screen has its Mini put back on the screen, away from it.
        let area = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: area.minX, y: area.minY, width: size.width, height: size.height))
        defer { controller.window?.close() }
        controller.root.frame = NSRect(origin: .zero, size: size)
        controller.root.layoutSubtreeIfNeeded()
        try body(controller)
    }

    private func pump(_ seconds: TimeInterval = 0.6) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// The guide started at `step`, the steps before it done, settled.
    @discardableResult
    private func start(at step: String?, in controller: BrowserWindowController) throws -> GuidedTour {
        let ids = Tutorial.tasks.map(\.id)
        Tutorial.done = Set(step.flatMap { ids.firstIndex(of: $0) }.map { ids.prefix($0) } ?? ids[...])
        GuidedTour.start(in: controller)
        let tour = try #require(GuidedTour.debugCurrent)
        pump()
        tour.debugTick()
        return tour
    }

    private func onScreen(_ view: NSView) -> NSRect {
        view.window.map { $0.convertToScreen(view.convert(view.bounds, to: nil)) } ?? .zero
    }

    @Test func theFirstStepRingsNewTab() throws {
        try inWindow { controller in
            let tour = try start(at: "newTab", in: controller)
            let list = controller.sidebar.list
            let row = try #require(list.newTabRow)
            let ring = try #require(tour.debugRing), shown = row.convert(row.bounds, to: tour)
            #expect(ring.contains(shown), "ring \(ring) row \(shown)")
            #expect(ring.height <= shown.height + Tokens.Tour.ringOutset * 2, "ring \(ring) row \(shown)")
            // Off in Settings, there's no row to ring: the card alone says it.
            AddressOptionsTests.with([TabListOptions.newTabKey: false]) {
                list.layoutSubtreeIfNeeded()
                tour.debugTick()
                #expect(list.newTabRow == nil && tour.debugRing == nil && tour.debugShownStep == "newTab")
            }
        }
    }

    @Test func theFirstStepScrollsNewTabIntoSight() throws {
        try inWindow { controller in
            // Enough pinned tabs that New Tab is below the part of the list you see.
            let pages = (0..<60).map { (url: URL(string: "http://127.0.0.1:9/pinned/\($0)")!, title: "Pinned \($0)") }
            _ = Library.shared.appendBookmarks(pages, to: controller.tabManager.currentSpaceID)
            let list = controller.sidebar.list
            list.reload(animated: false)
            controller.root.layoutSubtreeIfNeeded()
            let row = try #require(list.newTabRow), clip = try #require(list.enclosingScrollView?.contentView)
            #expect(!clip.bounds.intersects(clip.convert(row.bounds, from: row)), "row \(row.frame) already in sight in \(clip.bounds)")
            let tour = try start(at: "newTab", in: controller)
            let shown = clip.convert(row.bounds, from: row)
            #expect(clip.bounds.insetBy(dx: -1, dy: -1).contains(shown), "row \(shown) list \(clip.bounds)")
            let ring = try #require(tour.debugRing)
            #expect(ring.contains(tour.convert(shown, from: clip)), "ring \(ring) row \(tour.convert(shown, from: clip))")
        }
    }

    /// No bigger than the screen, where the card would stay on the part that shows.
    @Test(arguments: [NSSize(width: 1470, height: 940), NSSize(width: 1000, height: 660)]) func theCardIsBesideTheSpaceEditor(size: NSSize) throws {
        let area = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        try inWindow(size: NSSize(width: min(size.width, area.width), height: min(size.height, area.height))) { controller in
            let tour = try start(at: "space", in: controller)
            let home = tour.debugCardOnScreen
            SpaceEditorPanel.toggle(spaceID: controller.tabManager.currentSpaceID, anchor: controller.sidebar.newSpaceAnchor, in: controller)
            let editor = try #require(SpaceEditorPanel.current)
            pump(0.3)
            tour.debugTick()
            let card = tour.debugCardOnScreen, panel = onScreen(editor)
            #expect(!card.intersects(panel.insetBy(dx: -Tokens.Space.x4, dy: -Tokens.Space.x4)), "card \(card) editor \(panel)")
            #expect(try #require(controller.window).frame.contains(card))
            #expect(card.minY == home.minY)
            if let ring = tour.debugRing { #expect(!ring.intersects(editor.frame)) }
            // Closed, it's back where it was.
            editor.close()
            tour.debugTick()
            #expect(tour.debugCardOnScreen == home)
        }
    }

    @Test func theCardIsBesideZigzagMini() throws {
        try inWindow { controller in
            let tour = try start(at: "peek", in: controller)
            let home = tour.debugCardOnScreen
            var dodged = 0
            let window = try #require(controller.window)
            #expect(window.frame.size == NSSize(width: 1470, height: 940))
            let page = window.convertToScreen(controller.root.convert(controller.root.cardFrame, to: nil))
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: controller.tabManager.selectedTab, in: controller)
            defer { mini.window?.close() }
            // Where it opens over the page, a tall one, and one dragged down to the bottom.
            let sizes = [NSRect(x: page.midX - 450, y: page.midY - 320, width: 900, height: 640),
                         NSRect(x: page.midX - 450, y: page.minY + 10, width: 900, height: page.height - 20),
                         NSRect(x: page.midX - 450, y: page.minY, width: 900, height: 640)]
            for wanted in sizes {
                mini.window?.setFrame(wanted, display: false)
                tour.debugTick()
                let frame = try #require(mini.window?.frame)
                if frame.intersects(home) { dodged += 1 }
                let card = tour.debugCardOnScreen
                #expect(!card.intersects(frame), "card \(card) mini \(frame)")
                #expect(window.frame.contains(card))
                #expect(tour.debugRing.map { !window.convertToScreen(tour.convert($0, to: nil)).intersects(frame) } ?? true)
            }
            // At least one of them sat where the card would have been.
            #expect(dodged > 0)
        }
    }

    @Test func skipGoesStraightToTheNextStep() throws {
        try inWindow { controller in
            // A second space, so going back is a step after the space one.
            _ = Library.shared.addSpace(name: "Work", color: .fern)
            let ids = Tutorial.tasks.map(\.id)
            for (index, id) in ids.enumerated() {
                let tour = try start(at: id, in: controller)
                #expect(tour.debugShownStep == id)
                tour.skipShownStep()
                pump()
                tour.debugTick()
                // No word that it was done: the next step's own card, as if the guide had started there.
                #expect(!tour.debugIsDone, "\(id)")
                #expect(!tour.debugIsSwapping && tour.debugCardAlpha == 1, "\(id)")
                let next = index + 1 < ids.count ? ids[index + 1] : nil
                #expect(tour.debugShownStep == next, "\(id)")
                #expect(controller.hasMiniFromPage == false && !controller.desk.isVisible && SpaceEditorPanel.current == nil, "\(id)")
                if let next {
                    let skipped = (title: tour.debugTitle, ring: tour.debugRing)
                    let fresh = try start(at: next, in: controller)
                    #expect(fresh.debugTitle == skipped.title, "\(id)")
                    #expect(fresh.debugRing == skipped.ring, "\(id): ring \(String(describing: skipped.ring)), fresh \(String(describing: fresh.debugRing))")
                } else {
                    // The last one: the end card, nothing ringed.
                    #expect(tour.debugRing == nil)
                    #expect(Tutorial.current == nil)
                }
            }
        }
    }

    /// Out of the way of a panel, the card takes no clicks and VoiceOver doesn't find it; back again, it does.
    @Test func theCardTakesNoClicksWhileItsAside() throws {
        try inWindow { controller in
            let tour = try start(at: "pin", in: controller)
            let card = try #require(GuidedTour.cardFrame(in: controller.root.overlay))
            let middle = controller.root.overlay.convert(NSPoint(x: card.midX, y: card.midY), to: tour.superview)
            try #require(tour.hitTest(middle) != nil)
            DownloadsPanel.show(from: controller.sidebar.downloadsAnchor, in: controller)
            defer { DownloadsPanel.closeCurrent() }
            tour.debugTick()
            #expect(tour.hitTest(middle) == nil)
            pump()
            #expect(GuidedTour.cardFrame(in: controller.root.overlay) == nil)
            // Gone at once: the end of its fade waits for the test to let go of the main thread.
            controller.root.overlay.subviews.filter { $0 is DownloadsPanelView }.forEach { $0.removeFromSuperview() }
            tour.debugTick()
            pump()
            #expect(tour.hitTest(middle) != nil && GuidedTour.cardFrame(in: controller.root.overlay) != nil)
        }
    }

    @Test func aBurstOfSkipsSkipsOneStep() throws {
        try inWindow { controller in
            let tour = try start(at: "pin", in: controller)
            for _ in 0..<5 { tour.skipShownStep() }
            #expect(Tutorial.current?.id == "peek")
            // Still nothing more while the card is changing, even past the double-click guard.
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            tour.skipShownStep()
            #expect(Tutorial.current?.id == "peek")
            pump()
            tour.debugTick()
            #expect(tour.debugShownStep == "peek")
            for _ in 0..<5 { tour.skipShownStep() }
            #expect(Tutorial.current?.id == "overview")
        }
    }

    @Test func skipDuringADoneNoteSkipsNothing() throws {
        try inWindow { controller in
            let tour = try start(at: "pin", in: controller)
            Tutorial.complete("pin")
            // The pin card is still fading out: its Skip doesn't skip the step after it.
            tour.skipShownStep()
            #expect(Tutorial.current?.id == "peek")
            pump()
            tour.debugTick()
            #expect(tour.debugIsDone)
            tour.skipShownStep()
            #expect(Tutorial.current?.id == "peek")
            #expect(Tutorial.skipped == nil)
        }
    }

    @Test func restartAfterSkipsStartsClean() throws {
        try inWindow { controller in
            let tour = try start(at: "newTab", in: controller)
            tour.skipShownStep()
            pump()
            Tutorial.restart()
            let again = try start(at: "newTab", in: controller)
            #expect(again !== tour)
            #expect(again.debugShownStep == "newTab" && !again.debugIsDone)
            #expect(Tutorial.skipped == nil)
            #expect(controller.root.overlay.subviews.filter { $0 is GuidedTour }.count == 1)
            // The old one is gone for good: a step done now is said once, by the new one.
            Tutorial.complete("newTab")
            pump()
            again.debugTick()
            #expect(again.debugIsDone)
        }
    }

    private func press(_ view: NSView) {
        _ = (view as? InteractiveView)?.accessibilityPerformPress()
        // Short: a done note moves on 2.2 s after the step.
        pump(0.3)
    }

    @Test func endTourAsksFirst() throws {
        try inWindow { controller in
            let tour = try start(at: "pin", in: controller)
            let before = (title: tour.debugTitle, ring: tour.debugRing, width: tour.debugCardFrame.width)
            // × asks: the guide goes on, the card turns into the question, the ring stays.
            press(tour.debugEnd)
            tour.debugTick()
            #expect(tour.debugAsksToEnd)
            #expect(!Tutorial.isHidden && tour.superview != nil)
            #expect(tour.debugTitle == "End the tour?")
            #expect(tour.debugSkip.isHidden && tour.debugEnd.isHidden && tour.debugStepCount.isHidden && tour.debugCaps.isEmpty)
            #expect(!tour.debugKeepGoing.isHidden && !tour.debugEndTour.isHidden)
            #expect(tour.debugRing == before.ring && tour.debugCardFrame.width == before.width)
            #expect(tour.debugCardFrame.height == Tokens.Tour.rowHeight)
            // Keep Going: the same card and step, nothing skipped.
            press(tour.debugKeepGoing)
            tour.debugTick()
            #expect(!tour.debugAsksToEnd)
            #expect(tour.debugTitle == before.title && tour.debugShownStep == "pin" && Tutorial.current?.id == "pin")
            #expect(Tutorial.skipped == nil && !Tutorial.done.contains("pin"))
            #expect(!tour.debugSkip.isHidden && !tour.debugEnd.isHidden && tour.debugKeepGoing.isHidden)
            // The step done while it asks: the guide moves on to its done note, as ever.
            press(tour.debugEnd)
            #expect(tour.debugAsksToEnd)
            Tutorial.complete("pin")
            pump()
            tour.debugTick()
            #expect(!tour.debugAsksToEnd && tour.debugIsDone && !Tutorial.isHidden)
            #expect(tour.debugKeepGoing.isHidden && !tour.debugEnd.isHidden)
            // A done note asked over comes back as that note.
            press(tour.debugEnd)
            #expect(tour.debugAsksToEnd)
            press(tour.debugKeepGoing)
            #expect(tour.debugIsDone && !tour.debugAsksToEnd)
            // End Tour ends it, as × did.
            press(tour.debugEnd)
            press(tour.debugEndTour)
            #expect(Tutorial.isHidden && tour.debugIsEnding)
        }
    }

    @Test func aStackedCardIsAsWideAsItsWords() throws {
        // No room for one row, more than enough for the words on a line of their own.
        try inWindow(size: NSSize(width: 800, height: 700)) { controller in
            let tour = try start(at: "newTab", in: controller)
            let room = controller.root.cardFrame.width - Tokens.Space.x8 * 2
            var widths: Set<CGFloat> = [], widest: CGFloat = 0
            for task in Tutorial.tasks {
                tour.debugShowCard(keys: task.keys, title: task.title, note: task.note, count: "Step 1 of 7")
                #expect(tour.debugRowTop > 0, "\(task.id) on one row")
                for words in tour.debugWords {
                    #expect(words.fitsOneLine(words.frame.width), "\(task.id) “\(words.stringValue)” wraps")
                    widest = max(widest, words.inkWidth)
                }
                widths.insert(tour.debugCardFrame.width)
            }
            let wanted = widest + Tokens.Tour.stackLead * 2
            #expect(widths == [wanted] && wanted < room, "cards \(widths), words \(widest), room \(room)")
            // The question × asks is as wide.
            press(tour.debugEnd)
            tour.debugTick()
            #expect(tour.debugAsksToEnd && widths == [tour.debugCardFrame.width], "question \(tour.debugCardFrame), steps \(widths)")
            press(tour.debugKeepGoing)
            // Words longer than any step's widen it instead of wrapping, and the question over them is as wide.
            tour.debugShowCard(keys: [], title: "Drag “A page with a longer name” onto the page", note: "It opens beside this one", count: "Step 5 of 7")
            let grown = tour.debugCardFrame.width
            #expect(grown > wanted && grown < room, "card \(grown), steps \(wanted), room \(room)")
            #expect(tour.debugWords.allSatisfy { $0.fitsOneLine($0.frame.width) })
            press(tour.debugEnd)
            tour.debugTick()
            #expect(tour.debugAsksToEnd && tour.debugCardFrame.width == grown, "question \(tour.debugCardFrame), card \(grown)")
        }
    }

    @Test func startBrowsingStaysInTheSpacesAccent() throws {
        try inWindow { controller in
            let work = Library.shared.addSpace(name: "Work", color: .fern)
            let tour = try start(at: "switch", in: controller)
            tour.skipShownStep()
            pump()
            // The last card up, then another space: Start Browsing takes its accent at once, not on hover.
            controller.tabManager.switchToSpace(work.id)
            pump(0.1)
            let finish = tour.debugFinish
            #expect(!finish.isHidden)
            func fill() throws -> NSColor { try #require(finish.layer?.backgroundColor.flatMap { NSColor(cgColor: $0) }?.usingColorSpace(.sRGB)) }
            let accent = try #require(finish.resolved(Brand.Theme.for(finish).accent).usingColorSpace(.sRGB))
            let normal = try fill()
            #expect(abs(normal.redComponent - accent.redComponent) < 0.01 && abs(normal.greenComponent - accent.greenComponent) < 0.01
                    && abs(normal.blueComponent - accent.blueComponent) < 0.01, "\(normal) vs \(accent)")
            finish.isHovered = true
            defer { finish.isHovered = false }
            let hovered = try fill()
            // Hovered: a lighter step of the same color, never another hue.
            #expect(abs(hovered.hueComponent - normal.hueComponent) < 0.03 || normal.saturationComponent < 0.05)
            #expect(hovered.brightnessComponent > normal.brightnessComponent)
        }
    }
}
