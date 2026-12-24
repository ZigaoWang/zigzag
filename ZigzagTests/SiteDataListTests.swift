import AppKit
import Testing
import WebKit
@testable import Zigzag

/// Settings' list of what websites keep (#207): grouping by site, finding, sorting, removing, and the list made
/// only of rows in view, on a made-up store of thousands of sites.
@MainActor
struct SiteDataListTests {
    /// A store of made-up sites: what it lists, what's been removed from it, and how many times it was read.
    final class FakeSource: SiteDataSource {
        var stored: [SiteDataRecord]
        var sizesByName: [String: Int64]
        var reads = 0
        var removedNames: [String] = []
        var removedAll = false

        init(_ records: [SiteDataRecord], sizes: [String: Int64] = [:]) {
            stored = records
            sizesByName = sizes
        }

        /// Set, the next answer of that kind waits for `letGo`, with what was there when it was asked.
        var holdsRecords = false
        var holdsSizes = false
        private var held: CheckedContinuation<Void, Never>?
        var isHolding: Bool { held != nil }

        func letGo() {
            held?.resume()
            held = nil
        }

        func records() async -> [SiteDataRecord] {
            reads += 1
            let now = stored
            if holdsRecords {
                holdsRecords = false
                await withCheckedContinuation { held = $0 }
            }
            return now
        }

        func sizes() async -> [String: Int64] {
            let now = sizesByName.filter { name, _ in stored.contains { $0.name == name } }
            if holdsSizes {
                holdsSizes = false
                await withCheckedContinuation { held = $0 }
            }
            return now
        }

        func remove(_ names: [String]) async {
            removedNames += names
            stored.removeAll { names.contains($0.name) }
        }

        func removeAll() async {
            removedAll = true
            stored = []
        }

        var cleared: [String] = []

        func clear(_ kind: WebsiteData.Kind, site: String) async {
            cleared.append("\(kind) \(site)")
            let gone: SiteDataKinds = kind == .cache ? .cache : [.cookies, .saved]
            stored = stored.compactMap { record in
                guard SiteDataListing.site(of: record.name) == site else { return record }
                let left = record.kinds.subtracting(gone)
                return left.isEmpty ? nil : SiteDataRecord(name: record.name, kinds: left, size: record.size)
            }
        }

        /// `count` sites, "site-0000.example" on, every seventh with a shop. subdomain too.
        static func many(_ count: Int) -> FakeSource {
            var records: [SiteDataRecord] = []
            var sizes: [String: Int64] = [:]
            for i in 0..<count {
                let site = "site-\(String(format: "%04d", i)).example"
                records.append(SiteDataRecord(name: site, kinds: .cookies))
                sizes[site] = Int64(i * 1000)
                if i % 7 == 0 {
                    records.append(SiteDataRecord(name: "shop." + site, kinds: .cache))
                    sizes["shop." + site] = 500
                }
            }
            return FakeSource(records, sizes: sizes)
        }
    }

    // MARK: Grouping

    @Test func recordsOfOneRegistrableDomainAreOneSite() {
        let entries = SiteDataListing.group([
            SiteDataRecord(name: "news.bbc.co.uk", kinds: .cache, size: 10),
            SiteDataRecord(name: "bbc.co.uk", kinds: .cookies, size: 5),
            SiteDataRecord(name: "apple.com", kinds: .saved),
            SiteDataRecord(name: "localhost", kinds: .cookies),
        ])
        #expect(entries.map(\.site) == ["apple.com", "bbc.co.uk", "localhost"])
        let bbc = entries[1]
        #expect(bbc.kinds == [.cookies, .cache])
        #expect(bbc.size == 15)
        #expect(Set(bbc.names) == ["news.bbc.co.uk", "bbc.co.uk"])
        #expect(entries[0].size == nil)
    }

    @Test func kindsComeFromWebKitsTypes() {
        #expect(SiteDataKinds(types: [WKWebsiteDataTypeCookies]) == .cookies)
        #expect(SiteDataKinds(types: [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache]) == .cache)
        #expect(SiteDataKinds(types: [WKWebsiteDataTypeLocalStorage, WKWebsiteDataTypeCookies]) == [.saved, .cookies])
        #expect(SiteDataRow.describe([.cookies, .cache]) == String(localized: "Cookies and cache", comment: "Under a site in Settings › Privacy › Site Data: what it keeps on this Mac. A label, no full stop."))
    }

    /// Clear Cookies and Clear Cache take between them every type WebKit lists, so a cleared site doesn't come back
    /// with something no Clear… reaches. A type a new WebKit adds shows here.
    @Test func clearingBothKindsLeavesNothingToList() {
        let left = WKWebsiteDataStore.allWebsiteDataTypes().subtracting(WebsiteData.Kind.cookies.types).subtracting(WebsiteData.Kind.cache.types)
        #expect(left.isSubset(of: SiteDataKinds.unlistedTypes), "\(left.sorted())")
        #expect(SiteDataKinds(types: left).isEmpty)
    }

    /// WebKit keeps which sites ask for https by itself, apart from Zigzag's list: every way to clear a site's data
    /// removes that too, and it's no reason to list a site. If WebKit ever drops the type, this says so.
    @Test func clearingTakesWebKitsHTTPSRecordToo() throws {
        let selector = NSSelectorFromString("_allWebsiteDataTypesIncludingPrivate")
        let known = try #require((WKWebsiteDataStore.self as AnyObject).perform(selector)?.takeUnretainedValue() as? Set<String>)
        #expect(known.contains(WebsiteData.strictTransport))
        #expect(WebsiteData.Kind.cookies.types.contains(WebsiteData.strictTransport))
        #expect(!WebsiteData.Kind.cache.types.contains(WebsiteData.strictTransport))
        #expect(WebKitSiteData.types == WKWebsiteDataStore.allWebsiteDataTypes().union([WebsiteData.strictTransport]))
        #expect(SiteDataKinds(types: [WebsiteData.strictTransport]).isEmpty)
    }

    /// A site of which only the Mac's own note is left isn't listed; one that keeps something is removed with all its
    /// records.
    @Test func aSiteThatKeepsNothingIsntListed() {
        let noted = SiteDataKinds(types: SiteDataKinds.unlistedTypes)
        #expect(noted.isEmpty)
        let entries = SiteDataListing.group([
            SiteDataRecord(name: "a.example", kinds: noted),
            SiteDataRecord(name: "b.example", kinds: .cookies),
            SiteDataRecord(name: "cdn.b.example", kinds: noted),
        ])
        #expect(entries.map(\.site) == ["b.example"])
        #expect(Set(entries.first?.names ?? []) == ["b.example", "cdn.b.example"])
    }

    @Test func namesSortAsFinderDoesAndSizesLargestFirst() {
        let entries = [SiteDataEntry(site: "a10.com", kinds: .cookies, size: 1, names: []),
                       SiteDataEntry(site: "a2.com", kinds: .cookies, size: nil, names: []),
                       SiteDataEntry(site: "b.com", kinds: .cookies, size: 99, names: [])]
        #expect(SiteDataListing.sort(entries, by: .name).map(\.site) == ["a2.com", "a10.com", "b.com"])
        #expect(SiteDataListing.sort(entries, by: .size).map(\.site) == ["b.com", "a10.com", "a2.com"])
    }

    // MARK: Finding

    @Test func searchMatchesEveryWordAnywhereInTheName() {
        let entries = SiteDataListing.group(["github.com", "gitlab.com", "apple.com", "café.fr"].map { SiteDataRecord(name: $0, kinds: .cookies) })
        #expect(SiteDataListing.filter(entries, words: ["GIT"]).map(\.site) == ["github.com", "gitlab.com"])
        #expect(SiteDataListing.filter(entries, words: ["git", "lab"]).map(\.site) == ["gitlab.com"])
        #expect(SiteDataListing.filter(entries, words: ["cafe"]).map(\.site) == ["café.fr"])
        #expect(SiteDataListing.filter(entries, words: ["nothing"]).isEmpty)
        #expect(SiteDataListing.filter(entries, words: []).count == 4)
        #expect(SiteDataListing.matchRanges(of: ["hub"], in: "github.com") == [NSRange(location: 3, length: 3)])
    }

    // MARK: The model, on a fake store

    @Test func modelReadsGroupsAndAddsSizes() async {
        let source = FakeSource.many(2000)
        let model = SiteDataModel(source: source)
        #expect(model.state == .idle)
        model.refresh()
        #expect(model.state == .loading)
        await model.settle()
        #expect(model.state == .loaded)
        #expect(model.entries.count == 2000)
        #expect(model.hasSizes)
        // site-0007's shop. subdomain is part of it.
        #expect(model.entries.first { $0.site == "site-0007.example" }?.size == 7000 + 500)
        model.order = .size
        #expect(model.shown.first?.site == "site-1999.example")
    }

    @Test func aSecondReadKeepsTheListAndAsksOnce() async {
        let source = FakeSource.many(50)
        let model = SiteDataModel(source: source)
        model.refresh()
        model.refresh()
        await model.settle()
        #expect(source.reads == 1)
        var changes = 0
        model.changed = { changes += 1 }
        model.refresh()
        await model.settle()
        // Nothing changed: nothing is shown again.
        #expect(changes == 0)
        #expect(model.entries.count == 50)
    }

    /// Clearing while the list is being read: what was read before isn't shown, and it's read again.
    @Test func clearingWhileItsReadIsNeverUndone() async throws {
        let source = twoSites()
        let model = SiteDataModel(source: source)
        model.refresh()
        await model.settle()
        let a = try #require(model.entries.first { $0.site == "a.example" })
        #expect(a.kinds == [.cookies, .saved, .cache])
        var seen: [SiteDataKinds?] = []
        model.changed = { seen.append(model.entries.first { $0.site == "a.example" }?.kinds) }
        source.holdsRecords = true
        model.refresh()
        while !source.isHolding { await Task.yield() }
        await model.clear(.cookies, of: a)
        source.letGo()
        await model.settle()
        #expect(source.reads == 3)
        #expect(!seen.isEmpty && seen.allSatisfy { $0 == .cache }, "\(seen)")
    }

    @Test func aClearForEverySiteWhileSizesComeInIsReadAgain() async {
        let source = FakeSource.many(20)
        let model = SiteDataModel(source: source)
        source.holdsSizes = true
        model.refresh()
        while !source.isHolding { await Task.yield() }
        #expect(model.entries.count == 20)
        // As Clear Cookies… does: it clears the store itself, then asks.
        source.stored.removeAll { $0.kinds == .cookies }
        model.refresh(afterClearing: true)
        source.letGo()
        await model.settle()
        #expect(model.entries.count == 3 && model.entries.allSatisfy { $0.kinds == .cache && $0.size == 500 })
    }

    /// A row that showed an open site shows a folded one next: its Clear… buttons go for Tab and VoiceOver too.
    @Test func aRowUsedAgainForAFoldedSiteHidesItsButtons() throws {
        let row = SiteDataRow(frame: NSRect(x: 0, y: 0, width: 600, height: 200))
        let kinds: SiteDataKinds = [.cookies, .cache]
        row.show(SiteDataEntry(site: "a.example", kinds: kinds, size: nil, names: ["a.example"]), words: [], icon: nil, open: true)
        row.layoutSubtreeIfNeeded()
        #expect((row.accessibilityChildren() ?? []).contains { $0 is PillButton })
        row.show(SiteDataEntry(site: "b.example", kinds: kinds, size: nil, names: ["b.example"]), words: [], icon: nil, open: false)
        row.layoutSubtreeIfNeeded()
        #expect(!(row.accessibilityChildren() ?? []).contains { $0 is PillButton })
        #expect(row.selfAndDescendants(of: PillButton.self).allSatisfy { $0.isHiddenOrHasHiddenAncestor })
    }

    @Test func filteringNarrowsWhatsShownAndFindASettingAddsItsWords() async {
        let model = SiteDataModel(source: FakeSource.many(2000))
        model.refresh()
        await model.settle()
        model.query = "site-01"
        #expect(model.shown.count == 100)
        model.outsideWords = ["0199"]
        #expect(model.shown.map(\.site) == ["site-0199.example"])
        #expect(model.isFiltering)
        model.query = ""
        model.outsideWords = []
        #expect(model.shown.count == 2000)
    }

    @Test func removingASiteRemovesAllItsRecordsAndItStaysGone() async {
        let source = FakeSource.many(20)
        let model = SiteDataModel(source: source)
        model.refresh()
        await model.settle()
        let site = model.entries.first { $0.site == "site-0007.example" }!
        await model.remove([site])
        #expect(Set(source.removedNames) == ["site-0007.example", "shop.site-0007.example"])
        #expect(!model.entries.contains { $0.site == site.site })
        model.refresh()
        await model.settle()
        #expect(model.entries.count == 19)
    }

    @Test func removeAllShownRemovesOnlyTheMatchesAndRemoveAllEverything() async {
        let source = FakeSource.many(30)
        let model = SiteDataModel(source: source)
        model.refresh()
        await model.settle()
        model.query = "site-001"
        await model.removeAllShown()
        #expect(!source.removedAll)
        #expect(source.removedNames.count == 10 + 1)
        model.query = ""
        #expect(model.entries.count == 20)
        await model.removeAllShown()
        #expect(source.removedAll)
        #expect(model.entries.isEmpty)
    }

    // MARK: The list

    @Test func theListMakesRowsOnlyForWhatsInView() async {
        let model = SiteDataModel(source: FakeSource.many(2000))
        model.refresh()
        await model.settle()
        let list = SiteDataList(frame: NSRect(x: 0, y: 0, width: 600, height: 0))
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 500))
        let document = FlippedView(frame: NSRect(x: 0, y: 0, width: 600, height: 10))
        scroll.documentView = document
        document.addSubview(list)
        list.model = model
        // Thirty first, then every site after Show All, as tall as all of them.
        #expect(list.debugListed == SiteDataList.collapsedCount)
        list.showsAll = true
        #expect(list.debugListed == 2000)
        let height = list.height(for: 600)
        // Every box folded in a list this long, a gap between each.
        #expect(height == SiteDataList.rowHeight * 2000 + FoldStyle.gap * 1999)
        list.frame.size.height = height
        document.frame.size.height = height
        list.layoutSubtreeIfNeeded()
        let inView = list.debugRowViews
        #expect(inView > 0 && inView < 40)
        // Scrolled far down: a few views, reused, with room in view and past both edges now.
        document.scroll(NSPoint(x: 0, y: height / 2))
        list.layout()
        #expect(list.debugRowViews < 30, "\(inView) then \(list.debugRowViews)")
        // A search lists every match, without Show All's limit.
        list.showsAll = false
        model.query = "site-1"
        #expect(list.debugListed == 1000)
        model.query = "zzz"
        #expect(list.debugListed == 0)
        #expect(!list.find(["nothing-like-it"]))
    }

    // MARK: A site's box (#368)

    private func twoSites() -> FakeSource {
        FakeSource([SiteDataRecord(name: "a.example", kinds: [.cookies, .saved, .cache]), SiteDataRecord(name: "b.example", kinds: .cache),
                    SiteDataRecord(name: "c.example", kinds: .cookies)])
    }

    @Test func aSiteOpensToItsCookiesAndItsCache() {
        #expect(SiteDataList.kinds(of: SiteDataEntry(site: "a", kinds: [.cookies, .saved, .cache], size: nil, names: [])) == [.cookies, .cache])
        #expect(SiteDataList.kinds(of: SiteDataEntry(site: "a", kinds: .saved, size: nil, names: [])) == [.cookies])
        #expect(SiteDataList.kinds(of: SiteDataEntry(site: "a", kinds: .cache, size: nil, names: [])) == [.cache])
    }

    @Test func aShortListOpensAndAFoldIsKept() async {
        let model = SiteDataModel(source: twoSites())
        model.refresh()
        await model.settle()
        let list = SiteDataList(frame: NSRect(x: 0, y: 0, width: 600, height: 0))
        list.model = model
        // Three sites: open, each to its kinds.
        #expect(list.isOpen("a.example"))
        let open = list.height(for: 600)
        #expect(open == SiteDataList.rowHeight * 3 + SiteDataList.kindHeight * 4 + FoldStyle.gap * 2)
        list.setOpen("a.example", false)
        #expect(!list.isOpen("a.example"))
        #expect(list.height(for: 600) == open - SiteDataList.kindHeight * 2)
        // Read again, the fold stays.
        model.refresh()
        await model.settle()
        #expect(!list.isOpen("a.example"))
    }

    @Test func aBoxIsADisclosureTriangleWithItsKindsInside() async throws {
        let model = SiteDataModel(source: twoSites())
        model.refresh()
        await model.settle()
        let list = SiteDataList(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        let document = FlippedView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        scroll.documentView = document
        document.addSubview(list)
        var cleared: [String] = []
        list.onClear = { entry, kind in cleared.append("\(kind) \(entry.site)") }
        list.model = model
        list.frame.size.height = list.height(for: 600)
        list.layoutSubtreeIfNeeded()
        let row = try #require(list.debugRows.first)
        #expect(row.site == "a.example")
        #expect(row.header.accessibilityRole() == .disclosureTriangle)
        #expect(row.header.isAccessibilityExpanded())
        let clears = (row.accessibilityChildren() ?? []).compactMap { $0 as? PillButton }
        #expect(clears.count == 2)
        clears.last?.onClick?(NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                 context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        #expect(cleared == ["cache a.example"])
        // A click on the header folds it.
        #expect(row.header.accessibilityPerformPress())
        #expect(!list.isOpen("a.example"))
    }

    @Test func clearingOneKindLeavesTheRestListed() async {
        let source = twoSites()
        let model = SiteDataModel(source: source)
        model.refresh()
        await model.settle()
        let a = model.entries.first { $0.site == "a.example" }!
        await model.clear(.cache, of: a)
        await model.settle()
        #expect(source.cleared == ["cache a.example"])
        #expect(model.entries.first { $0.site == "a.example" }?.kinds == [.cookies, .saved])
        // Cookies take the saved data that signs a site in: nothing is left, and the site goes.
        let c = model.entries.first { $0.site == "c.example" }!
        await model.clear(.cookies, of: c)
        await model.settle()
        #expect(!model.entries.contains { $0.site == "c.example" })
        #expect(model.entries.count == 2)
    }
}
