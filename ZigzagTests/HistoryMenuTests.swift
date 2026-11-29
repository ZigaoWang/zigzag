import AppKit
import Foundation
import Testing
@testable import Zigzag

/// History menu (#271): today's pages in the menu, earlier days in submenus.
struct HistoryMenuTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    private func visit(_ url: String, _ day: Int, _ hour: Int, _ minute: Int = 0, title: String = "") -> HistoryEntry {
        HistoryEntry(url: URL(string: url)!, title: title, visitCount: 1, lastVisit: date(day, hour, minute))
    }

    /// Monday, November 16, 2026, 3 p.m.
    private var now: Date { date(16, 15) }

    @Test func todayAndEarlierDays() {
        let grouped = HistoryMenuDays.group([
            visit("https://a.example/", 16, 9),
            visit("https://b.example/", 16, 14),
            visit("https://c.example/", 15, 23, 59),
            visit("https://d.example/", 14, 0, 1),
            visit("https://e.example/", 15, 8),
        ], now: now, calendar: calendar)
        #expect(grouped.today.map(\.url.host) == ["b.example", "a.example"])
        #expect(grouped.earlierToday.isEmpty)
        #expect(grouped.earlier.map(\.start) == [date(15, 0), date(14, 0)])
        #expect(grouped.earlier.map { $0.entries.map(\.url.host) } == [["c.example", "e.example"], ["d.example"]])
    }

    @Test func aPageIsListedOnceADayAtItsLatestVisit() {
        let grouped = HistoryMenuDays.group([
            visit("https://a.example/", 16, 9, title: "Old"),
            visit("https://b.example/", 16, 10),
            visit("https://a.example/", 16, 11, title: "New"),
            visit("https://a.example/", 15, 11),
        ], now: now, calendar: calendar)
        #expect(grouped.today.map(\.url.host) == ["a.example", "b.example"])
        #expect(grouped.today.first?.title == "New")
        // Another day lists it again.
        #expect(grouped.earlier.first?.entries.count == 1)
    }

    @Test func listsAreCapped() {
        let pages = (0..<60).map { visit("https://site\($0).example/", 16, 14, 59 - $0) }
            + (0..<60).map { visit("https://old\($0).example/", 15, 12, 59 - $0) }
        let grouped = HistoryMenuDays.group(pages, now: now, calendar: calendar, todayLimit: 15, dayLimit: 40)
        #expect(grouped.today.count == 15)
        #expect(grouped.today.first?.url.host == "site0.example")
        // The rest of today, up to the cap, newest first after the menu's.
        #expect(grouped.earlierToday.count == 40)
        #expect(grouped.earlierToday.first?.url.host == "site15.example")
        #expect(grouped.earlier.first?.entries.count == 40)
    }

    @Test func onlyTheLastWeek() {
        let grouped = HistoryMenuDays.group([
            visit("https://week.example/", 9, 12),
            visit("https://older.example/", 8, 23),
            // Clock set back: a "tomorrow" visit isn't listed.
            visit("https://later.example/", 17, 9),
        ], now: now, calendar: calendar, earlierDays: 7)
        #expect(grouped.today.isEmpty)
        #expect(grouped.earlier.map(\.start) == [date(9, 0)])
    }

    @Test func titlesAreOneShortLine() {
        let long = String(repeating: "word ", count: 30)
        let title = HistoryMenuDays.menuTitle(HistoryEntry(url: URL(string: "https://a.example/")!, title: long, visitCount: 1, lastVisit: now))
        #expect(title.count == 60)
        #expect(title.hasSuffix("…"))
        #expect(HistoryMenuDays.shortened("Two\nlines") == "Two lines")
        // No title: the site and path, without "www." or a trailing slash.
        #expect(HistoryMenuDays.menuTitle(HistoryEntry(url: URL(string: "https://www.a.example/x/")!, title: "  ", visitCount: 1, lastVisit: now)) == "a.example/x")
        #expect(HistoryMenuDays.menuTitle(HistoryEntry(url: URL(string: "https://a.example/")!, title: "", visitCount: 1, lastVisit: now)) == "a.example")
        // A PDF: its file name.
        #expect(HistoryMenuDays.menuTitle(HistoryEntry(url: URL(string: "https://a.example/docs/paper.pdf")!, title: "", visitCount: 1, lastVisit: now)) == "paper.pdf")
    }

    @Test func redirectHopsAndSignInBouncesAreSkipped() {
        let grouped = HistoryMenuDays.group([
            visit("https://www.google.com/url?q=https://a.example/&sa=U", 16, 14, 1),
            visit("https://www.google.com/url?q=https://a.example/", 16, 14, 2, title: "Redirecting"),
            visit("https://t.co/abc", 16, 14, 3),
            visit("https://login.microsoftonline.com/common/oauth2/authorize?client_id=1", 16, 14, 4, title: "Sign in to your account"),
            visit("https://accounts.google.com/v3/signin/identifier?continue=x", 16, 14, 5, title: "Sign in - Google Accounts"),
            visit("https://github.com/login/oauth/authorize?client_id=1", 16, 14, 6, title: "Authorize"),
            visit("https://nam12.safelinks.protection.outlook.com/?url=x", 16, 14, 7),
            visit("https://a.example/", 16, 14, 8, title: "A"),
        ], now: now, calendar: calendar)
        #expect(grouped.today.map(\.title) == ["A"])
    }

    @Test func untitledAddressesWithAQueryAreSkipped() {
        let grouped = HistoryMenuDays.group([
            visit("https://www.google.com/search?q=taku&sei=1", 16, 14, 1),
            visit("https://forms.cloud.microsoft/?id=5", 16, 14, 2),
            visit("https://a.example/page#top", 16, 14, 3),
            // A page without a title at a plain address stays, named by its address.
            visit("https://b.example/notes", 16, 14, 4),
            // A titled page with a query stays.
            visit("https://www.google.com/search?q=taku", 16, 14, 5, title: "taku - Google Search"),
        ], now: now, calendar: calendar)
        #expect(grouped.today.map { HistoryMenuDays.menuTitle($0) } == ["taku - Google Search", "b.example/notes"])
    }

    @Test func theSameTitleOnTheSameSiteIsOnePageADay() {
        let grouped = HistoryMenuDays.group([
            visit("https://www.google.com/search?q=taku&sei=1", 16, 14, 1, title: "taku - Google Search"),
            visit("https://www.google.com/search?q=taku&sei=2", 16, 14, 5, title: "taku - Google Search"),
            visit("https://google.com/search?q=taku", 16, 14, 3, title: "taku - Google Search"),
            // Another site with that title stays.
            visit("https://a.example/", 16, 14, 2, title: "taku - Google Search"),
            visit("https://www.google.com/search?q=taku&sei=3", 15, 9, title: "taku - Google Search"),
        ], now: now, calendar: calendar)
        #expect(grouped.today.map(\.url.absoluteString) == ["https://www.google.com/search?q=taku&sei=2", "https://a.example/"])
        #expect(grouped.earlier.first?.entries.count == 1)
    }

    @Test func aDayIsCappedAfterSkipping() {
        let noise = (0..<50).map { visit("https://www.google.com/url?q=\($0)", 15, 13, $0 % 60) }
        let pages = (0..<50).map { visit("https://site\($0).example/", 15, 12, $0, title: "Page \($0)") }
        let grouped = HistoryMenuDays.group(noise + pages, now: now, calendar: calendar, dayLimit: 40)
        #expect(grouped.earlier.first?.entries.count == 40)
        #expect(grouped.earlier.first?.entries.first?.title == "Page 49")
    }

    @Test @MainActor func aDaySubmenuIsBuiltOnlyWhenItOpens() {
        var builds = 0
        let pages = HistoryMenu.Pages { menu in
            builds += 1
            menu.addItem(NSMenuItem(title: "Page", action: nil, keyEquivalent: ""))
        }
        let menu = NSMenu()
        menu.delegate = pages
        #expect(builds == 0)
        pages.menuNeedsUpdate(menu)
        pages.menuNeedsUpdate(menu)
        #expect(builds == 1)
        #expect(menu.items.map(\.title) == ["Page"])
    }

    @Test @MainActor func pagesAreReadOffTheMainThreadSinceADay() async {
        let store = HistoryStore(path: ":memory:")
        store.recordVisit(url: URL(string: "https://old.example/")!, title: "Old", at: date(1, 9))
        store.recordVisit(url: URL(string: "https://new.example/")!, title: "New", at: date(16, 9))
        store.recordVisit(url: URL(string: "https://newer.example/")!, title: "Newer", at: date(16, 10))
        let pages = await store.pages(since: date(9, 0), limit: 10)
        #expect(pages.map(\.title) == ["Newer", "New"])
    }

    @Test func dayTitles() {
        let english = Locale(identifier: "en_US")
        #expect(HistoryMenuDays.title(of: date(14, 0), now: now, calendar: calendar, locale: english) == "Saturday, November 14")
        #expect(HistoryMenuDays.title(of: date(15, 0), now: now, calendar: calendar, locale: english) == "Yesterday")
        #expect(HistoryMenuDays.title(of: date(14, 0), now: now, calendar: calendar, locale: Locale(identifier: "zh_Hans")).contains("11月14日"))
    }
}
