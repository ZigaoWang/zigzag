import AppKit
import Testing
@testable import Zigzag

/// The loading line tells the truth: it goes where the page goes and stops where the page stops (#548).
@MainActor
@Suite(.serialized)
struct LoadingLineTests {
    /// Exercise both motion settings independently of the Mac running the test.
    private func line(reduceMotion: Bool = false, _ body: (PageCardView) async throws -> Void) async rethrows {
        let saved = Tokens.Motion.debugReduceMotion
        let animations = Tokens.Motion.debugAnimationsOn
        Tokens.Motion.debugReduceMotion = reduceMotion
        Tokens.Motion.debugAnimationsOn = !reduceMotion
        defer {
            Tokens.Motion.debugReduceMotion = saved
            Tokens.Motion.debugAnimationsOn = animations
        }
        try await body(PageCardView(frame: NSRect(x: 0, y: 0, width: 800, height: 600)))
    }

    /// A line that goes on by itself after the page stopped is a claim about a page that isn't moving: the one thing
    /// the line must never do.
    @Test func theLineStaysWhereThePageStopped() async throws {
        try await line { card in
            card.debugShowLoading(true, progress: 0.12)
            #expect(card.debugProgress == 0.12)
            try await Task.sleep(for: .milliseconds(1200))
            // Two of the old creep's steps at least: nothing arrived, so nothing moved.
            #expect(card.debugProgress == 0.12)
        }
    }

    /// A new request mid-load reports WebKit's starting 0.1 for a moment and then the load's own value again
    /// (measured: 0.50, 0.10, 0.50 within 5 ms). The line doesn't dip and bounce back for it.
    @Test func aMomentaryRestartDoesNotDipTheLine() async throws {
        try await line { card in
            card.debugShowLoading(true, progress: 0.5)
            card.debugShowLoading(true, progress: 0.1)
            #expect(card.debugProgress == 0.5)
            card.debugShowLoading(true, progress: 0.5)
            #expect(card.debugProgress == 0.5)
            try await Task.sleep(for: .milliseconds(300))
            #expect(card.debugProgress == 0.5)
        }
    }

    /// A new page opened while the last one is still finishing starts over at 0.1 and stays there until it answers
    /// (measured: 0.86, then 0.10 for 245 ms). The line goes back with it rather than keeping the old page's number.
    @Test func aNewPageMidLoadTakesTheLineBack() async throws {
        try await line { card in
            card.debugShowLoading(true, progress: 0.86)
            card.debugShowLoading(true, progress: 0.1)
            try await Task.sleep(for: .milliseconds(300))
            #expect(card.debugProgress == 0.1)
            card.debugShowLoading(true, progress: 0.23)
            #expect(card.debugProgress == 0.23)
        }
    }

    /// A page that never answers sits at the start and stays there. This is the case the line was lying about: a
    /// socket that is dead must not look like a page that is 90% done.
    @Test func aPageThatNeverAnswersStaysAtTheStart() async throws {
        try await line { card in
            card.debugShowLoading(true, progress: 0.1)
            try await Task.sleep(for: .milliseconds(1200))
            #expect(card.debugProgress == 0.1)
        }
    }

    /// The breath runs only while its window can be seen, and picks up again when it can.
    @Test(arguments: [false, true])
    func anUnseenLineDoesntBreathe(reduceMotion: Bool) async throws {
        try await line(reduceMotion: reduceMotion) { card in
            card.debugCanBeSeen = false
            card.debugShowLoading(true, progress: 0.1)
            for _ in 0..<200 where !card.debugIsWaiting { try await Task.sleep(for: .milliseconds(20)) }
            #expect(card.debugIsWaiting && !card.debugBreathes)
            card.debugCanBeSeen = true
            #expect(card.debugBreathes == !reduceMotion)
            card.debugCanBeSeen = false
            #expect(card.debugIsWaiting && !card.debugBreathes)
            card.debugCanBeSeen = true
            card.debugShowLoading(true, progress: 0.4)
            #expect(!card.debugIsWaiting && !card.debugBreathes)
        }
    }

    /// Two windows side by side: each one's line is in its own space's color, whichever is in front.
    @Test func theLineIsInItsOwnWindowsColor() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let spaces = [SpaceColor.fern, .coral].map { color in
            Library.shared.addSpace(name: "Line", color: color).id
        }
        let managers = spaces.map { TabManager(spaceID: $0) }
        defer { managers.forEach { $0.invalidate() } }
        let windows = managers.map { BrowserWindowController(tabManager: $0, frame: NSRect(x: -6000, y: 200, width: 900, height: 600)) }
        defer { windows.forEach { $0.window?.close() } }
        for (controller, id) in zip(windows, spaces) {
            let card = controller.root.card, space = try #require(Library.shared.space(id))
            card.debugShowLoading(true, progress: 0.2)
            #expect(card.debugLineColor == card.cgColor(Brand.Theme.of(space).accent))
        }
        #expect(windows[0].root.card.debugLineColor != windows[1].root.card.debugLineColor)
    }

    /// Held still, the line shows it's waiting; the next visible step ends the wait.
    @Test func aStillLineShowsItsWaitingUntilThePageMoves() async throws {
        try await line { card in
            card.debugShowLoading(true, progress: 0.1)
            #expect(!card.debugIsWaiting)
            try await Task.sleep(for: .milliseconds(1300))
            #expect(card.debugIsWaiting)
            // Too little to see is still waiting.
            card.debugShowLoading(true, progress: 0.102)
            #expect(card.debugIsWaiting)
            card.debugShowLoading(true, progress: 0.3)
            #expect(!card.debugIsWaiting)
        }
    }

    /// A page that keeps moving never looks like it's waiting.
    @Test func aMovingLineNeverWaits() async throws {
        try await line { card in
            for step in 1...6 {
                card.debugShowLoading(true, progress: 0.1 + Double(step) * 0.1)
                try await Task.sleep(for: .milliseconds(400))
                #expect(!card.debugIsWaiting)
            }
        }
    }

    /// Done is the whole line, from wherever it was, and the wait is over.
    @Test func theLineFinishesWhereItWas() async throws {
        try await line { card in
            card.debugShowLoading(true, progress: 0.35)
            card.debugShowLoading(false, progress: 0.35)
            #expect(card.debugProgress == 1)
            #expect(!card.debugIsWaiting)
        }
    }
}
