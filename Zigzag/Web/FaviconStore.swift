import AppKit
import ImageIO
import Network
import os

/// Site icons, cached in memory and on disk by site: its host, and the port when it isn't the scheme's own.
final class FaviconStore {
    static let shared = FaviconStore()

    private var memory: [String: NSImage] = [:]
    private var fileIcons: [String: NSImage] = [:]

    /// A file on this Mac's icon, as Finder shows it, kept in its own colors in the sidebar.
    func fileIcon(for file: URL) -> NSImage {
        let path = file.withoutFragment.standardizedFileURL.path
        if let icon = fileIcons[path] { return icon }
        let icon = (NSWorkspace.shared.icon(forFile: path).copy() as? NSImage) ?? NSWorkspace.shared.icon(forFile: path)
        icon.size = NSSize(width: 32, height: 32)
        IconChoice.keepsColors(icon)
        if fileIcons.count >= 200 { fileIcons.removeAll(keepingCapacity: true) }
        fileIcons[path] = icon
        return icon
    }

    /// Icons in memory, at most a few hundred: a long session's worth of sites would otherwise all stay. Past that
    /// the cache starts over, and icons come back from disk as they're shown.
    private func keep(_ image: NSImage, for key: String) {
        if memory.count >= 400, memory[key] == nil { memory.removeAll(keepingCapacity: true) }
        memory[key] = image
    }
    /// Sites with no icon file yet, so asking again (every sidebar refresh) doesn't read the disk each time.
    private var missing: Set<String> = []
    private var inFlight: Set<String> = []
    private let session: URLSession = FaviconStore.makeSession()

    /// Icons are fetched without cookies: one jar for every fetch, whichever profile the page was in, would let a site
    /// tell one profile's visit from another's as the same person's.
    static func makeSession() -> URLSession { URLSession(configuration: makeConfiguration()) }

    /// `proxies`: the page's profile's own (an extension's), so an icon goes the way the page did (#789).
    static func makeConfiguration(proxies: [ProxyConfiguration] = []) -> URLSessionConfiguration {
        let config = URLSessionConfiguration.default
        config.proxyConfigurations = proxies
        config.dropsCookies()
        // Icons are stored by host in Zigzag's own store; the shared disk cache would also keep a list of their
        // sites, which Clear History doesn't reach.
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 10
        config.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) \(WebKitSetup.applicationNameForUserAgent)"]
        return config
    }

    /// The most an icon may be: one past it is given up as it arrives, so a link to an endless stream costs nothing.
    nonisolated static let maxIconBytes = 2_000_000

    /// Whether Zigzag may fetch `icon` for `page`. A page picks its icon links, and the fetch is Zigzag's own, so it
    /// could reach what the page's own requests can't: http and https only (never file:, which reads this Mac's
    /// files), and on a public address (`IconAddress`), unless the page is itself on this Mac or its network.
    /// `proxied`: the fetch goes through the profile's proxies; nil checks the Mac's settings only. `secureDNS`: through
    /// Secure DNS's tunnel (`PageFetchRoute`), which checks where the name leads as this does, so it's not looked up here.
    nonisolated static func mayFetch(_ icon: URL, for page: URL, proxied: Bool? = nil, secureDNS: Bool = false) async -> Bool {
        guard ["http", "https"].contains(icon.scheme?.lowercased() ?? "") else { return false }
        if IconAddress.isLocal(page) { return true }
        if secureDNS { return IconAddress.mayFetchByName(icon) }
        // An intranet page (split-horizon DNS) may have its own site's icons on its network, which it reaches itself.
        if IconAddress.sameSite(icon, page), await IconAddress.resolvesLocally(page) { return true }
        // By what the name resolves to, not as written: a page writes the link, and its name can answer this Mac's
        // address or a router's. Behind a proxy in fake-IP mode every name answers one in 198.18.0.0/15, the proxy's
        // own, and those are fetched through it (`IconAddress.mayFetchIcon`), so a proxy's icons still come.
        return await IconAddress.mayFetchIcon(icon, proxied: proxied)
    }

    /// An icon's bytes, checked by `mayFetch` here and at every redirect, and at most `maxIconBytes` of them.
    nonisolated static func download(_ icon: URL, for page: URL, configuration: URLSessionConfiguration, secureDNS: Bool = false,
                                     limit: Int = maxIconBytes) async -> Data? {
        let proxied: Bool? = configuration.proxyConfigurations.isEmpty ? nil : true
        guard await mayFetch(icon, for: page, proxied: proxied, secureDNS: secureDNS) else { return nil }
        return await CappedDownload(limit: limit, mayFollow: { await mayFetch($0, for: page, proxied: proxied, secureDNS: secureDNS) })
            .fetch(URLRequest(url: icon), configuration: configuration)
    }

    /// Fires with the site whose icon changed.
    let updated = Signal<String>()

    /// The site an icon is kept for: what `updated` sends when one arrives, so a view can tell whether it's its own.
    nonisolated func iconKey(for url: URL?) -> String? { url.flatMap(key(for:)) }

    /// A site's icons are kept apart by port as well as by host: two services on one address, each on its own port,
    /// each have their own icon. The port a scheme uses by default is left out, so `example.com` and
    /// `example.com:443` stay one site.
    nonisolated static func siteKey(for url: URL) -> String? {
        SiteIdentity(url: url)?.iconKey
    }

    nonisolated private func key(for url: URL) -> String? { Self.siteKey(for: url) }

    /// A site's section: its host's key and the first part of the path (`nytimes.com/athletic`). Nil for a front page.
    nonisolated static func sectionKey(for url: URL) -> String? {
        guard let site = siteKey(for: url), !site.contains("/"),
              let first = url.pathComponents.dropFirst().first?.lowercased(), !first.isEmpty, first.count <= 64 else { return nil }
        return site + "/" + first
    }

    /// The section a page is the front of (`nytimes.com/athletic`, not its articles), whose icon it can speak for.
    nonisolated static func sectionFront(of url: URL) -> String? {
        url.pathComponents.filter { $0 != "/" }.count == 1 ? sectionKey(for: url) : nil
    }

    /// A site's front page: no path past the host.
    nonisolated static func isFrontPage(_ url: URL) -> Bool { url.pathComponents.allSatisfy { $0 == "/" } }

    /// Whether a page is where its own site's front page landed: a load begun there that redirected or routed on
    /// (x.com to /home) while `startHolds`, or a pinned front page's landing. Such a page's icon is the site's.
    nonisolated static func landedFromFront(page: URL, start: URL?, startHolds: Bool, saved: URL?, landing: URL?) -> Bool {
        guard let site = siteKey(for: page) else { return false }
        func front(_ url: URL?) -> Bool { url.map { isFrontPage($0) && siteKey(for: $0) == site } ?? false }
        if startHolds, front(start) { return true }
        guard front(saved), let landing else { return false }
        return siteKey(for: landing) == site && landing.path() == page.path()
    }

    /// Whether a same-document move (`_WKSameDocumentNavigationType`: 1 push, 3 pop) ends a front page's landing: one
    /// after your click or key in the page since its load began, not the page's own late redirect (x.com to /home).
    nonisolated static func routeEndsLanding(type: Int, inputSinceLoad: Bool) -> Bool {
        (type == 1 || type == 3) && inputSinceLoad
    }

    /// Sections whose icon isn't their site's (The Athletic under nytimes.com, #734), looked up before the site's.
    private lazy var sections = Set(UserDefaults.standard.stringArray(forKey: Self.sectionsDefault) ?? [])
    private static let sectionsDefault = "faviconSections"
    private static let maxSections = 500

    private func saveSections() { UserDefaults.standard.set(Array(sections), forKey: Self.sectionsDefault) }

    /// The keys a page's icon is kept under: its section's when that has its own, then its site's.
    func keys(for url: URL) -> [String] {
        guard let site = key(for: url) else { return [] }
        if let section = Self.sectionKey(for: url), sections.contains(section) { return [section, site] }
        return [site]
    }

    private init() {
        // Before Google's apps had their own icons, one of them could have taken over google.com's.
        if !UserDefaults.standard.bool(forKey: "faviconGoogleApps") {
            try? FileManager.default.removeItem(at: file(for: "google.com"))
            UserDefaults.standard.set(true, forKey: "faviconGoogleApps")
        }
        // Icons used to be stretched to 64 pixels, small ones blurred; they're fetched again at their own size.
        if !UserDefaults.standard.bool(forKey: "faviconNativeSize2") {
            try? FileManager.default.removeItem(at: Paths.favicons)
            try? FileManager.default.createDirectory(at: Paths.favicons, withIntermediateDirectories: true)
            UserDefaults.standard.set(true, forKey: "faviconNativeSize2")
        }
        Self.keepOldIconsAsStandIns(in: Paths.favicons)
    }

    nonisolated private static let ownFirstMark = ".own-first"

    /// A home-screen icon could be kept as a site's own before the two were told apart (#386). Icons kept before then
    /// stay, as stand-ins that a site's own icon replaces when one of its pages loads. Marked in the folder itself,
    /// so it goes with the icons it describes.
    nonisolated static func keepOldIconsAsStandIns(in folder: URL) {
        let fm = FileManager.default
        let ownFirst = folder.appendingPathComponent(ownFirstMark)
        guard !fm.fileExists(atPath: ownFirst.path) else { return }
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        for file in files where file.pathExtension == "png" && !file.lastPathComponent.hasSuffix(".touch.png") {
            let standIn = file.deletingPathExtension().appendingPathExtension("touch.png")
            guard !fm.fileExists(atPath: standIn.path) else { continue }
            try? fm.moveItem(at: file, to: standIn)
        }
        fm.createFile(atPath: ownFirst.path, contents: Data())
    }

    private func file(for key: String) -> URL { Self.files(forKey: key).own }

    /// A site's home-screen icon, kept only while it has no icon of its own: the first own icon found replaces it (#386).
    private func standInFile(for key: String) -> URL { Self.files(forKey: key).standIn }

    /// Whether the site's kept icon is one of its own, not a home-screen stand-in.
    private func hasOwnIcon(_ key: String) -> Bool {
        if memory[key] != nil && !standIns.contains(key) { return true }
        // Looked for already and not there: no need to ask the disk again.
        if missing.contains(key) { return false }
        DiskWatch.note()
        return FileManager.default.fileExists(atPath: file(for: key).path)
    }

    /// Sites whose icon in memory is a home-screen stand-in.
    private var standIns: Set<String> = []

    func cachedIcon(for url: URL) -> NSImage? {
        // An extension's own pages wear the extension's icon.
        if #available(macOS 15.4, *), let ext = ExtensionCenter.webExtension(ofPage: url) {
            return ext.icon(for: NSSize(width: 32, height: 32))
        }
        // Zigzag's own pages wear a symbol.
        if SettingsPage.isSettings(url) { return Tokens.Symbol.image("gearshape", size: Tokens.Symbol.row) }
        if ArchivePage.isArchive(url) { return Tokens.Symbol.image("archivebox", size: Tokens.Symbol.row) }
        if BookmarksPage.isBookmarks(url) { return Tokens.Symbol.image("book", size: Tokens.Symbol.row) }
        // A file on this Mac wears its own icon, as Finder shows it: a PDF's, a document's, a folder's. One from the
        // web wears its site's icon, else a symbol of its kind.
        if url.isFileURL { return fileIcon(for: url) }
        if let kind = FilePage.kind(of: url), let source = FilePage.source(of: url) {
            if source.isFileURL { return fileIcon(for: source) }
            let symbol = switch kind {
            case .markdown: "doc.text"
            case .text: "doc.plaintext"
            case .json: "curlybraces"
            case .csv: "tablecells"
            }
            return cachedIcon(for: source) ?? Tokens.Symbol.image(symbol, size: Tokens.Symbol.row)
        }
        if let source = QuickLookPage.source(of: url) {
            if source.isFileURL { return fileIcon(for: source) }
            return cachedIcon(for: source) ?? Tokens.Symbol.image("doc.richtext", size: Tokens.Symbol.row)
        }
        if let source = FolderPage.source(of: url) { return fileIcon(for: source) }
        if url.scheme == HistoryPage.scheme { return Tokens.Symbol.image("clock.arrow.circlepath", size: Tokens.Symbol.row) }
        return keys(for: url).lazy.compactMap { self.icon(forKey: $0) }.first
    }

    /// The icon kept under a key, from memory or disk.
    private func icon(forKey key: String) -> NSImage? {
        if let image = memory[key] { return image }
        guard !missing.contains(key) else { return nil }
        // Only PNGs Zigzag drew and wrote itself (`store`), never a site's bytes: read here as they are, not sent to
        // the picture helper again.
        DiskWatch.note()
        if let image = NSImage(contentsOf: file(for: key)) {
            keep(image, for: key)
            standIns.remove(key)
            return image
        }
        if let image = NSImage(contentsOf: standInFile(for: key)) {
            keep(image, for: key)
            standIns.insert(key)
            return image
        }
        missing.insert(key)
        return nil
    }

    /// A site's icon files: its own, and the home-screen stand-in.
    nonisolated static func files(forKey key: String) -> (own: URL, standIn: URL) {
        let name = key.replacingOccurrences(of: "/", with: "_")
        return (Paths.favicons.appendingPathComponent(name + ".png"), Paths.favicons.appendingPathComponent(name + ".touch.png"))
    }

    nonisolated private static func fileNames(forKey key: String) -> [String] {
        let (own, standIn) = files(forKey: key)
        return [own.lastPathComponent, standIn.lastPathComponent]
    }

    /// Whether the icon file `name` is `page`'s site's, or its section's.
    nonisolated static func isIcon(_ name: String, of page: URL) -> Bool {
        [siteKey(for: page), sectionKey(for: page)].contains { $0.map { fileNames(forKey: $0).contains(name) } ?? false }
    }

    /// The hosts the icon file `name` may be of: a port follows the host after a ":", a section or one of Google's apps
    /// after a "_", which a host may have too.
    nonisolated static func hosts(ofIcon name: String) -> [String] {
        let key = name.hasSuffix(".touch.png") ? name.dropLast(10) : name.dropLast(4)
        guard let site = key.split(separator: ":", omittingEmptySubsequences: false).first, !site.isEmpty else { return [] }
        return [String(site)] + site.indices.filter { site[$0] == "_" && $0 != site.startIndex }.map { String(site[..<$0]) }
    }

    /// Icons read ahead off the main thread (`RestoreFiles`), kept as `cachedIcon` would keep them.
    func take(_ key: String, own: Data?, standIn: Data?) {
        guard memory[key] == nil, !missing.contains(key) else { return }
        if let own, let image = NSImage(data: own) {
            keep(image, for: key)
            standIns.remove(key)
        } else if let standIn, let image = NSImage(data: standIn) {
            keep(image, for: key)
            standIns.insert(key)
        } else {
            missing.insert(key)
        }
    }

    /// The icon kept for a site, as `cachedIcon` has it, but read from disk off the main thread, for a long list
    /// showing many sites at once (Settings' website data, #207). Never fetched: only what's already kept. Not put
    /// in memory either, so a list of thousands doesn't push out the sidebar's icons.
    func storedIcon(for url: URL) async -> NSImage? {
        guard let key = key(for: url) else { return nil }
        if let image = memory[key] { return image }
        guard !missing.contains(key) else { return nil }
        let file = file(for: key)
        let standIn = standInFile(for: key)
        let data = await Task.detached(priority: .userInitiated) { (try? Data(contentsOf: file)) ?? (try? Data(contentsOf: standIn)) }.value
        guard let data, let image = NSImage(data: data) else { return nil }
        return image
    }

    /// Picks the best declared icon (falling back to /favicon.ico), downloads, caches, and returns it. The same page
    /// gets the same icon in every tab: a page that declares none (or none yet, early in its load) wears its site's
    /// own, and a home-screen icon stands in only while the site has none of its own (#386).
    /// `fromFront`: the page is where its site's front page landed (`landedFromFront`), so it speaks for the site.
    /// `route`: the page's profile's (`ProfileProxy.pageFetchRoute`), which its icons are fetched through too.
    func resolve(pageURL: URL, links: [[String: String]], fromFront: Bool = false, route: PageFetchRoute,
                 completion: @escaping (NSImage?) -> Void) {
        guard let key = key(for: pageURL) else { completion(nil); return }
        let hasOwn = hasOwnIcon(key)
        if links.isEmpty, hasOwn, let own = cachedIcon(for: pageURL) { completion(own); return }
        let (icons, touch) = Self.rank(links: links, pageURL: pageURL)
        // A section's front page decides once its icon is in whether it's the site's or the section's own.
        let section = hasOwn && !fromFront ? Self.sectionFront(of: pageURL) : nil
        let save = section == nil && (fromFront || Self.speaksForSite(pageURL, hasIcon: hasOwn))
        fetchFirst(icons, touch: touch, page: pageURL, key: key, save: save, route: route) { [weak self] image, fromTouch in
            // Only home-screen icons loaded this time, yet the site has its own: that one.
            if fromTouch, let self, self.hasOwnIcon(key), let own = self.cachedIcon(for: pageURL) { completion(own); return }
            if let self, let section, let image, !fromTouch { completion(self.place(image, section: section, site: key)); return }
            // The site's own icon now: a section icon kept for this page from before goes.
            if let self, fromFront, image != nil, !fromTouch, let stale = Self.sectionFront(of: pageURL), self.sections.remove(stale) != nil {
                self.saveSections()
                self.forget(stale)
            }
            completion(image)
        }
    }

    /// Keeps a section front's icon: as its site's when the two look alike, else for the section alone, so
    /// nytimes.com/athletic's icon never becomes nytimes.com's (#734).
    private func place(_ image: NSImage, section: String, site: String) -> NSImage {
        if let siteIcon = icon(forKey: site), !Self.looksAlike(image, siteIcon) {
            guard sections.contains(section) || sections.count < Self.maxSections else { return image }
            if sections.insert(section).inserted { saveSections() }
            store(image, key: section, normalized: image)
            // Views follow their site's key.
            updated.send(site)
            return memory[section] ?? image
        }
        if sections.remove(section) != nil {
            saveSections()
            forget(section)
        }
        store(image, key: site, normalized: image)
        return memory[site] ?? image
    }

    /// Drops the icon kept under a key, from memory and disk.
    private func forget(_ key: String) {
        memory[key] = nil
        standIns.remove(key)
        missing.insert(key)
        let files = Self.files(forKey: key)
        Self.writer.async {
            try? FileManager.default.removeItem(at: files.own)
            try? FileManager.default.removeItem(at: files.standIn)
        }
    }

    /// Whether two icons show the same picture, at any size: at most a few of their pixels differ at 16 by 16.
    static func looksAlike(_ a: NSImage, _ b: NSImage) -> Bool {
        guard let x = thumbnail(a), let y = thumbnail(b) else { return false }
        var differing = 0
        for pixel in stride(from: 0, to: x.count, by: 4) {
            let change = (0..<4).map { abs(Int(x[pixel + $0]) - Int(y[pixel + $0])) }.max() ?? 0
            if change > 80 { differing += 1 }
        }
        return differing * 100 <= (x.count / 4) * 6
    }

    private static func thumbnail(_ image: NSImage, side: Int = 16) -> [UInt8]? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            // High quality filters the edges of large icons more than those already at 16 pixels.
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn ? pixels : nil
    }

    /// Whether a page's icon becomes its whole site's. A page deep in a site can wear its own (each claude.ai artifact
    /// has one), and that mustn't replace the icon of the site's favorites and tabs; a front page's icon can.
    static func speaksForSite(_ pageURL: URL, hasIcon: Bool) -> Bool {
        !hasIcon || pageURL.pathComponents.filter { $0 != "/" }.count <= 1
    }

    /// Sites whose icon couldn't be found: when to look again, and how long the wait was. A site that's down, blocks
    /// requests or has no icon is asked again after a minute, then twice as long each time up to a day, never at
    /// every sidebar refresh.
    private var failures: [String: (next: Date, wait: TimeInterval)] = [:]

    /// The wait before asking a site again after it gave no icon, from the wait before it.
    nonisolated static func retryWait(after previous: TimeInterval?) -> TimeInterval {
        min(max((previous ?? 30) * 2, 60), 24 * 3600)
    }

    /// Sites whose icon came but the picture helper didn't answer for (too slow, or gone twice): asked again after
    /// `unreadWait`, without counting as a site that has none.
    private var unread: Set<String> = []
    nonisolated static let unreadWait: TimeInterval = 15

    /// A site's icon with no page to go by: through the first profile's Secure DNS while it's in use there (#996).
    private static func siteRoute(for page: URL) -> PageFetchRoute { ProfileProxy.pageFetchRoute(profile: Profile.defaultID, for: page) }

    /// Loads an icon for a URL we have never visited (bookmarks, imports, history): the site's usual addresses
    /// first, then the icons its page lists, then the ones its front page lists. One fetch per site at a time.
    func prefetch(for url: URL) {
        guard let key = key(for: url), memory[key] == nil, !inFlight.contains(key) else { return }
        if let failure = failures[key], failure.next > Date() { return }
        // Known missing from an earlier look: no disk on every sidebar refresh.
        if !missing.contains(key) {
            DiskWatch.note()
            guard !FileManager.default.fileExists(atPath: file(for: key).path),
                  !FileManager.default.fileExists(atPath: standInFile(for: key).path) else { return }
        }
        inFlight.insert(key)
        #if DEBUG
        Self.debugPrefetch?(url)
        #endif
        let done: (Bool) -> Void = { [weak self] found in
            guard let self else { return }
            self.inFlight.remove(key)
            let helperFailed = self.unread.remove(key) != nil
            if found {
                self.failures[key] = nil
            } else if helperFailed {
                // The picture helper didn't answer for an icon the site did send: that's not the site having
                // none, so it's asked again soon, its wait as it was.
                self.failures[key] = (Date().addingTimeInterval(Self.unreadWait), self.failures[key]?.wait ?? 0)
            } else {
                let wait = Self.retryWait(after: self.failures[key]?.wait)
                self.failures[key] = (Date().addingTimeInterval(wait), wait)
            }
        }
        // A Google app's icon isn't at the host's root, only on its own page.
        guard !key.contains("/") else { fetchListed(on: [url], key: key, done: done); return }
        // The page itself, then the site's front page, when the address is deeper: an app's address often only
        // leads to its sign-in, but its front page lists the icons.
        var pages = [url]
        if let home = URL(string: "/", relativeTo: url)?.absoluteURL, home.path() != url.path() { pages.append(home) }
        let (icons, touch) = Self.rank(links: [], pageURL: url)
        fetchFirst(icons, touch: touch, page: url, key: key, route: Self.siteRoute(for: url)) { [weak self] image, _ in
            guard image == nil else { done(true); return }
            // Nothing at the usual addresses (Brave Search keeps its icons on a CDN): the icons the pages list.
            self?.fetchListed(on: pages, key: key, done: done)
        }
    }

    /// The first of `pages` that lists icons, and the best of them that loads.
    private func fetchListed(on pages: [URL], key: String, done: @escaping (Bool) -> Void) {
        guard let page = pages.first else { done(false); return }
        let rest = Array(pages.dropFirst())
        declaredIcons(of: page) { [weak self] links in
            guard let self else { return }
            guard !links.isEmpty else { self.fetchListed(on: rest, key: key, done: done); return }
            let (icons, touch) = Self.rank(links: links, pageURL: page)
            self.fetchFirst(icons, touch: touch, page: page, key: key, route: Self.siteRoute(for: page)) { [weak self] image, _ in
                if image == nil { self?.fetchListed(on: rest, key: key, done: done) } else { done(true) }
            }
        }
    }

    /// The icon links a page's head declares, read from its HTML without loading it in a web view. Asked as the
    /// browser (some sites turn other clients away). A page that sends you to a sign-in lists the sign-in's icons
    /// (Google Calendar's would be Google's account page's), not its own: none then.
    private func declaredIcons(of url: URL, completion: @escaping @MainActor ([[String: String]]) -> Void) {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        // The page itself, fetched as it would load.
        let proxies = SecureDNSRoutes.fetchRoute(for: Profile.defaultID)?.proxies ?? []
        let own = proxies.isEmpty ? nil : URLSession(configuration: Self.makeConfiguration(proxies: proxies))
        let session = own ?? session
        Task {
            let head = await Self.head(request, in: session)
            own?.finishTasksAndInvalidate()
            guard let head, !Self.isSignIn(head.landed, from: url) else { completion([]); return }
            // Made absolute, as a page's own script reports them.
            completion(Self.iconLinks(in: head.html).map { link -> [String: String] in
                var link = link
                link["href"] = link["href"].flatMap { URL(string: $0, relativeTo: head.landed)?.absoluteString }
                return link
            })
        }
    }

    /// The start of a page, at most `limit` bytes, and where it was found. A pin can be a video or a stream that never
    /// ends: what isn't a page is let go of once it says so, and nothing past the limit is fetched.
    @concurrent nonisolated static func head(_ request: URLRequest, in session: URLSession, limit: Int = 200_000) async -> (html: String, landed: URL)? {
        guard let url = request.url, let (bytes, response) = try? await session.bytes(for: request) else { return nil }
        defer { bytes.task.cancel() }
        if let type = response.mimeType?.lowercased(), !type.contains("html"), !type.contains("xml"), type != "text/plain" { return nil }
        var data = Data()
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count >= limit { break }
            }
        } catch { return nil }
        // Repaired, not refused: the limit can fall inside a character, and older pages aren't UTF-8.
        return (String(decoding: data, as: UTF8.self), response.url ?? url)
    }

    /// Whether asking for `asked` landed on a sign-in somewhere else rather than on the site, by the shared navigation
    /// policy (a site that moved, notion.so to notion.com, still counts as itself). A site opened directly at `/login`
    /// keeps the same host, so it can still read its own icons.
    nonisolated static func isSignIn(_ landed: URL, from asked: URL) -> Bool {
        guard landed.host()?.lowercased() != asked.host()?.lowercased() else { return false }
        if NavigationKind.of(landed) == .signIn { return true }
        // After a redirect, sign-in services the shared list doesn't name (Auth0, Keycloak, Cloudflare Access) count too.
        let text = ((landed.host() ?? "") + landed.path()).lowercased()
        return ["login", "signin", "sign-in", "sign_in", "accounts.", "auth", "sso"].contains { text.contains($0) }
    }

    /// `<link rel="…icon…" href="…" sizes="…">` tags, as the page's own icon script reports them.
    nonisolated static func iconLinks(in html: String) -> [[String: String]] {
        guard let tag = try? NSRegularExpression(pattern: "<link\\b[^>]*>", options: .caseInsensitive),
              // Quoted or not: minified pages often leave the quotes off.
              let attribute = try? NSRegularExpression(pattern: "([a-zA-Z-]+)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s\"'>]+))") else { return [] }
        let range = NSRange(html.startIndex..., in: html)
        return tag.matches(in: html, range: range).compactMap { match in
            guard let r = Range(match.range, in: html) else { return nil }
            let text = String(html[r])
            var fields: [String: String] = [:]
            for a in attribute.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let k = Range(a.range(at: 1), in: text),
                      let v = (2...4).lazy.compactMap({ Range(a.range(at: $0), in: text) }).first else { continue }
                fields[text[k].lowercased()] = String(text[v])
            }
            guard let rel = fields["rel"]?.lowercased(), rel.contains("icon"), fields["href"] != nil else { return nil }
            return fields
        }
    }

    /// Where to look for a page's icon, best first: the site's own icons, and apart from them its home-screen ones,
    /// made for a phone's screen on a solid square of their own, only for a site with no icon of its own.
    /// /favicon.ico stands in when the page declares no icon, /apple-touch-icon.png when it declares no home-screen
    /// one.
    nonisolated static func rank(links: [[String: String]], pageURL: URL) -> (icons: [URL], touch: [URL]) {
        func size(_ link: [String: String]) -> Int? {
            let sizes = link["sizes"] ?? ""
            if sizes == "any" { return 512 }
            return sizes.split(separator: " ").compactMap { Int($0.split(separator: "x").first ?? "") }.max()
        }
        // An SVG first, then the smallest of 64px or more, then of 32px or more, then the rest, largest first.
        var icons: [(URL, Int)] = [], touch: [(URL, Int)] = []
        for link in links {
            // An icon on the web or in the page itself; never file: or any other scheme a link can name.
            guard let href = link["href"], let url = URL(string: href),
                  ["http", "https", "data"].contains(url.scheme?.lowercased() ?? "") else { continue }
            let isSVG = (link["type"] ?? "").contains("svg") || url.pathExtension.lowercased() == "svg"
            if (link["rel"] ?? "").contains("apple-touch") {
                // A home-screen icon that doesn't say is the usual 180px.
                touch.append((url, size(link) ?? 180))
            } else {
                let s = size(link) ?? 16
                icons.append((url, isSVG ? 2100 : s >= 64 ? 2000 - s : s >= 32 ? 1000 - s : s))
            }
        }
        var components = URLComponents()
        components.scheme = pageURL.scheme ?? "https"
        components.host = pageURL.host()
        components.port = pageURL.port
        // The site's usual addresses are only looked at for a site on the web.
        guard ["http", "https"].contains(components.scheme?.lowercased() ?? "") else {
            return (icons.sorted { $0.1 > $1.1 }.map(\.0), touch.sorted { $0.1 > $1.1 }.map(\.0))
        }
        if icons.isEmpty {
            components.path = "/favicon.ico"
            if let fallback = components.url { icons.append((fallback, 0)) }
        }
        if touch.isEmpty {
            components.path = "/apple-touch-icon.png"
            if let fallback = components.url { touch.append((fallback, 0)) }
        }
        return (icons.sorted { $0.1 > $1.1 }.map(\.0), touch.sorted { $0.1 > $1.1 }.map(\.0))
    }

    /// Without `save`, the icon is only handed back, for the one page that declared it.
    /// A 16px icon (too small to stay sharp anywhere bigger than a tab) is kept only until a larger one of the site's
    /// own turns up further down the list. The home-screen icons in `touch` are tried only when the site has none
    /// of its own at all: a small icon of its own still wins over a home-screen tile.
    /// `isTouch`: these are home-screen icons, kept only as a stand-in (`standInFile`) for a site with none of its own,
    /// and the completion says so.
    private func fetchFirst(_ candidates: [URL], touch: [URL] = [], page: URL, key: String, save: Bool = true, small: NSImage? = nil,
                            isTouch: Bool = false, route: PageFetchRoute, completion: @escaping (NSImage?, Bool) -> Void) {
        func finish(_ image: NSImage, normalized: NSImage? = nil) {
            if isTouch {
                if hasOwnIcon(key) { completion(normalized ?? Self.normalize(image), true); return }
                store(image, key: key, normalized: normalized, standIn: true)
                completion(memory[key], true)
            } else if save {
                store(image, key: key, normalized: normalized)
                completion(memory[key], false)
            } else {
                completion(normalized ?? Self.normalize(image), false)
            }
        }
        func found(_ image: NSImage, rest: [URL], read: Decoded? = nil) {
            // An icon that draws nothing (an SVG styled by the page, which AppKit can't follow) is passed over.
            if read?.blank ?? Self.isBlank(image) {
                fetchFirst(rest, touch: touch, page: page, key: key, save: save, small: small, isTouch: isTouch, route: route, completion: completion)
                return
            }
            let pixels = image.representations.map(\.pixelsWide).max() ?? 0
            if pixels > 0, pixels < 32, !rest.isEmpty {
                fetchFirst(rest, touch: touch, page: page, key: key, save: save, small: small ?? image, isTouch: isTouch, route: route, completion: completion)
            } else if pixels > 0, pixels < 32, let small, (small.representations.map(\.pixelsWide).max() ?? 0) >= pixels {
                finish(small)
            } else {
                finish(image, normalized: read?.normalized)
            }
        }
        guard let next = candidates.first else {
            if let small {
                finish(small)
            } else if !touch.isEmpty {
                fetchFirst(touch, page: page, key: key, save: save, isTouch: true, route: route, completion: completion)
            } else {
                completion(nil, isTouch)
            }
            return
        }
        let rest = Array(candidates.dropFirst())
        let side = Tokens.Metric.favicon
        let configuration = route.proxies.isEmpty ? session.configuration : Self.makeConfiguration(proxies: route.proxies)
        Task {
            let data: Data?
            if next.scheme?.lowercased() == "data" {
                // The page's own bytes, read like any icon.
                data = SafePictures.bytes(ofDataURL: next.absoluteString, limit: Self.maxIconBytes)
            } else {
                data = await Self.download(next, for: page, configuration: configuration, secureDNS: route.secureDNS)
            }
            // Read by the picture helper, then drawn to its square and looked at off the main thread: many tabs
            // loading at once each fetch one.
            let (read, unavailable) = if let data { await Self.read(data, side: side) } else { (nil, false) }
            if let read {
                found(read.image, rest: rest, read: read)
            } else {
                if unavailable { unread.insert(key) }
                fetchFirst(rest, touch: touch, page: page, key: key, save: save, small: small, isTouch: isTouch, route: route, completion: completion)
            }
        }
    }

    /// An icon as read from what a site sent, with its square and whether that draws anything.
    nonisolated struct Decoded: @unchecked Sendable {
        let image: NSImage
        let normalized: NSImage
        let blank: Bool
    }

    /// The most pixels across an icon is kept at (`normalize`), and so the most the picture helper is asked for.
    nonisolated static let maxPixels = 128

    /// What a site sent, read by the sandboxed picture helper (never here: a site picks these bytes), then squared.
    /// Nil for what isn't an allowed picture, or when the helper can't read it: the site has no icon then.
    nonisolated static func decode(_ data: Data, side: CGFloat, using pictures: SafePictures = .shared) async -> Decoded? {
        await read(data, side: side, using: pictures).decoded
    }

    /// As `decode`, and whether it failed for the helper not answering rather than for the bytes: the icon is asked
    /// for again later then.
    nonisolated static func read(_ data: Data, side: CGFloat, using pictures: SafePictures = .shared) async -> (decoded: Decoded?, unavailable: Bool) {
        let picture: SafePictures.Picture
        switch await pictures.read(data, maxSide: maxPixels) {
        case .picture(let read): picture = read
        case .notAPicture: return (nil, false)
        case .unavailable: return (nil, true)
        }
        let decoded = await Task.detached(priority: .utility) {
            let image = picture.nsImage
            let normalized = normalize(image, side: side)
            return Decoded(image: image, normalized: normalized, blank: isBlankSquare(normalized))
        }.value
        return (decoded, false)
    }

    /// Clearing history: the icons saved for sites you visited go too (all of them, or those saved since `date`), so
    /// the icon folder never stands in for the history you cleared. Icons of what names the site anyway stay: your
    /// pinned pages and favorites, bookmarks, open tabs, and the pages left in `histories`.
    /// They're set aside rather than deleted, so ⌘Z can put them back, and are gone for good the next time Zigzag
    /// starts (`Paths.setAsideIcons`).
    func setAsideVisited(since date: Date? = nil, leaving histories: [HistoryStore] = []) -> URL? {
        // An icon still on its way to disk is set aside with the rest, not written after.
        Self.finishWriting()
        let tabs = WindowManager.shared.everyOpenTab + MiniWindowController.all.map(\.tab) + WebAppWindowController.all.map(\.tab)
        let bookmarks = BookmarkStore.shared.snapshot.values.flatMap { tree in tree.items.values.compactMap(\.url) }
        let pages = (Library.shared.favorites + Library.shared.allBookmarks.map(\.0)).map(\.url) + tabs.filter { !$0.isPrivate }.compactMap(\.url) + bookmarks
        let kept = Set(pages.flatMap { keys(for: $0) }.flatMap(Self.fileNames(forKey:)))
        let files = (try? FileManager.default.contentsOfDirectory(at: Paths.favicons, includingPropertiesForKeys: [.contentModificationDateKey],
                                                                   options: .skipsHiddenFiles)) ?? []
        let aside = Paths.setAsideIcons.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: aside, withIntermediateDirectories: true)
        var going = files.filter { file in
            guard !kept.contains(file.lastPathComponent) else { return false }
            guard let date, let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return true }
            return modified >= date
        }
        for history in histories where !going.isEmpty {
            let left = history.sitesLeft(among: going.map(\.lastPathComponent))
            going.removeAll { left.contains($0.lastPathComponent) }
        }
        Self.setAside(going, of: files, in: Paths.favicons, to: aside)
        // Sections whose icon went with it are forgotten too, and come back with ⌘Z.
        let gone = sections.filter { !FileManager.default.fileExists(atPath: file(for: $0).path) }
        if !gone.isEmpty {
            sections.subtract(gone)
            saveSections()
            try? JSONEncoder().encode(Array(gone)).write(to: aside.appendingPathComponent(Self.asideSections))
        }
        // Read again from disk as needed: what's left is what you kept.
        memory.removeAll()
        standIns.removeAll()
        missing.removeAll()
        return aside
    }

    /// The sections set aside with their icons, kept beside them for ⌘Z.
    private static let asideSections = "sections.json"

    /// Icons set aside by clearing history, back where they were (any saved again since stay as they are now).
    func putBack(_ aside: URL) {
        let list = aside.appendingPathComponent(Self.asideSections)
        if let data = try? Data(contentsOf: list), let back = try? JSONDecoder().decode([String].self, from: data) {
            sections.formUnion(back)
            saveSections()
        }
        try? FileManager.default.removeItem(at: list)
        Self.putBack(aside, into: Paths.favicons)
        missing.removeAll()
    }

    /// Moves `going`, some of `files` in `folder`, into the empty folder `aside`. When most of them go, those that stay
    /// move and the folders change places: one at a time, months of icons held Zigzag up for a second.
    nonisolated static func setAside(_ going: [URL], of files: [URL], in folder: URL, to aside: URL) {
        let names = Set(going.map(\.lastPathComponent)), staying = files.filter { !names.contains($0.lastPathComponent) }
        if staying.count < going.count {
            // The folder's mark stays with it too, or its icons would be taken for old ones at the next launch.
            let staying = staying + [folder.appendingPathComponent(ownFirstMark)]
            move(staying, to: aside)
            if swap(folder, aside) { return }
            move(staying.map { aside.appendingPathComponent($0.lastPathComponent) }, to: folder)
        }
        move(going, to: aside)
    }

    /// Moves what's in `aside` back into `folder`, but for what `folder` has again, and removes `aside`.
    nonisolated static func putBack(_ aside: URL, into folder: URL) {
        func files(in place: URL) -> [URL] { (try? FileManager.default.contentsOfDirectory(at: place, includingPropertiesForKeys: nil)) ?? [] }
        let since = files(in: folder)
        var isBack = false
        if since.count < files(in: aside).count {
            for file in since { try? FileManager.default.removeItem(at: aside.appendingPathComponent(file.lastPathComponent)) }
            move(since, to: aside)
            isBack = swap(folder, aside)
        }
        if !isBack { move(files(in: aside), to: folder) }
        try? FileManager.default.removeItem(at: aside)
    }

    nonisolated private static func move(_ files: [URL], to place: URL) {
        for file in files { try? FileManager.default.moveItem(at: file, to: place.appendingPathComponent(file.lastPathComponent)) }
    }

    /// Two folders on one disk change places in one step.
    nonisolated private static func swap(_ a: URL, _ b: URL) -> Bool {
        renamex_np(a.path, b.path, UInt32(RENAME_SWAP)) == 0
    }

    /// Keeps an icon we already have (onboarding's site logos), so the sidebar never starts with a globe.
    func remember(_ image: NSImage, for url: URL) {
        guard let key = key(for: url), memory[key] == nil else { return }
        store(image, key: key)
    }

    private func store(_ image: NSImage, key: String, normalized: NSImage? = nil, standIn: Bool = false) {
        let normalized = normalized ?? Self.normalize(image)
        keep(normalized, for: key)
        if standIn { standIns.insert(key) } else { standIns.remove(key) }
        missing.remove(key)
        unread.remove(key)
        failures[key] = nil
        // Encoded and written off the main thread, in order; clearing history waits for what's still being written.
        let url = standIn ? standInFile(for: key) : file(for: key)
        // An icon of the site's own retires its stand-in.
        let retired = standIn ? nil : standInFile(for: key)
        Self.writer.async {
            if let retired { try? FileManager.default.removeItem(at: retired) }
            if let tiff = normalized.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: url, options: .atomic)
            }
        }
        updated.send(key)
    }

    private static let writer = DispatchQueue(label: "app.zigzag.favicons", qos: .utility)

    /// Waits for the icons still being written.
    static func finishWriting() { writer.sync {} }

    /// Renders to a square bitmap so every icon draws the same, whatever the source format. It keeps the source's
    /// own pixels, up to 128: a small icon is never stretched here, so a view can tell how large it stays sharp.
    private static func normalize(_ image: NSImage) -> NSImage { normalize(image, side: Tokens.Metric.favicon) }

    /// `side`: the points the icon is drawn at. Draws into its own bitmap, so it's safe off the main thread.
    nonisolated private static func normalize(_ image: NSImage, side points: CGFloat) -> NSImage {
        let native = image.representations.map(\.pixelsWide).max() ?? 0
        // A drawing (an SVG the helper drew at the most it's asked for) is kept at that.
        let side = native <= 0 ? maxPixels : min(max(native, 16), maxPixels)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return image }
        rep.size = NSSize(width: side, height: side)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        let out = NSImage(size: NSSize(width: points, height: points))
        out.addRepresentation(rep)
        return out
    }

    private static func isBlank(_ image: NSImage) -> Bool { isBlankSquare(normalize(image)) }

    /// Whether a normalized icon draws nothing at all.
    nonisolated private static func isBlankSquare(_ normalized: NSImage) -> Bool {
        guard let rep = normalized.representations.first as? NSBitmapImageRep, let data = rep.bitmapData else { return false }
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide where data[y * rep.bytesPerRow + x * 4 + 3] > 8 { return false }
        }
        return true
    }


    /// The size, in points, an icon fills pixel for pixel on a Retina display; drawn any larger, it's scaled up.
    static func sharpSide(of image: NSImage) -> CGFloat {
        CGFloat(image.representations.map(\.pixelsWide).max() ?? 0) / 2
    }

    /// A color that represents the icon, used for tinting when a site has no theme color.
    func dominantColor(of image: NSImage) -> NSColor? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let side = 16
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        let pixels = data.bindMemory(to: UInt8.self, capacity: side * side * 4)
        // Bucket saturated pixels by hue; a logo has a color only if one hue clearly dominates.
        let bins = 12
        var weight = [Double](repeating: 0, count: bins)
        var sums = [(Double, Double, Double)](repeating: (0, 0, 0), count: bins)
        for i in 0..<(side * side) {
            let a = Double(pixels[i * 4 + 3]) / 255
            guard a > 0.5 else { continue }
            let pr = Double(pixels[i * 4]) / 255 / a, pg = Double(pixels[i * 4 + 1]) / 255 / a, pb = Double(pixels[i * 4 + 2]) / 255 / a
            let c = NSColor(srgbRed: pr, green: pg, blue: pb, alpha: 1)
            guard c.saturationComponent > 0.3, c.brightnessComponent > 0.25 else { continue }
            let bin = min(bins - 1, Int(c.hueComponent * Double(bins)))
            let w = c.saturationComponent
            weight[bin] += w
            sums[bin].0 += pr * w; sums[bin].1 += pg * w; sums[bin].2 += pb * w
        }
        let total = weight.reduce(0, +)
        guard total > 4, let best = weight.indices.max(by: { weight[$0] < weight[$1] }) else { return nil }
        // Neighboring bins belong to the same hue.
        let neighbors = [(best + bins - 1) % bins, best, (best + 1) % bins]
        let share = neighbors.map { weight[$0] }.reduce(0, +) / total
        guard share > 0.7 else { return nil }
        let w = weight[best]
        let color = NSColor(srgbRed: sums[best].0 / w, green: sums[best].1 / w, blue: sums[best].2 / w, alpha: 1)
        return color.saturationComponent > 0.35 ? color : nil
    }

    #if DEBUG
    static var debugPrefetch: ((URL) -> Void)?
    #endif
}

/// Last-known page images, used for previews, the switcher, desk view and suspended tabs.
enum SnapshotStore {
    private static var memory: [UUID: NSImage] = [:]

    nonisolated static func file(_ id: UUID) -> URL { Paths.snapshots.appendingPathComponent(id.uuidString + ".jpg") }

    /// The full-size copy of a picture of a page wider than one is kept (#1044), beside it.
    nonisolated static func sharpFile(_ id: UUID, inFolder folder: URL = Paths.snapshots) -> URL {
        folder.appendingPathComponent(id.uuidString + sharpEnding + ".jpg")
    }
    nonisolated private static let sharpEnding = "-sharp"
    /// The most full-size copies kept on disk, the latest: one or two megabytes each on a Retina screen.
    nonisolated static let sharpLimit = 60

    /// Full-size copies on their way to disk, which a busy Mac can take a while over.
    nonisolated private static let writing = OSAllocatedUnfairLock<[UUID: (stamp: String, data: Data)]>(initialState: [:])

    /// The full-size copy that goes with the picture stamped `stamp`. Off the main thread.
    nonisolated static func sharp(_ id: UUID, stamp: String) -> Data? {
        if let kept = writing.withLock({ $0[id] }), kept.stamp == stamp { return kept.data }
        let url = sharpFile(id)
        return readAbout(url)?.stamp == stamp ? try? Data(contentsOf: url) : nil
    }

    /// The tabs with a picture on disk, once listed: a new tab's is never looked for there.
    private static var onDisk: Set<UUID>?

    /// The ids in the folder, listed off the main thread by a restore (`RestoreFiles`).
    static func listed(_ ids: Set<UUID>) { onDisk = ids.union(memory.keys).union(onDisk ?? []) }

    nonisolated static func ids(inFolder folder: URL = Paths.snapshots) -> Set<UUID> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return Set(names.compactMap { UUID(uuidString: ($0 as NSString).deletingPathExtension) })
    }

    /// `data`: the file, read ahead off the main thread.
    static func load(_ id: UUID, data: Data? = nil) -> NSImage? {
        if let image = memory[id] { return image }
        let url = file(id)
        let image: NSImage
        if let data, let read = NSImage(data: data) {
            image = read
        } else {
            if onDisk == nil {
                DiskWatch.note()
                onDisk = ids()
            }
            guard onDisk?.contains(id) == true else { return nil }
            DiskWatch.note()
            guard let read = NSImage(contentsOf: url) else { return nil }
            image = read
        }
        // Whether it's blank, from the file's small thumbnail: the picture itself stays undecoded until it's shown.
        // Worked out off the main thread: every restored tab reads its picture as Zigzag opens (#89).
        DispatchQueue.global(qos: .utility).async {
            guard let blank = blankness(ofFile: url) else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { TabThumbnailView.remember(image, blank: blank) } }
        }
        // Read back from disk, it counts toward the limit like a fresh one, so the cache never grows without end.
        remember(image, for: id)
        return image
    }

    /// Whether the picture in a file is blank, from a small thumbnail of it.
    nonisolated static func blankness(ofFile url: URL) -> Bool? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                               kCGImageSourceThumbnailMaxPixelSize: 128] as CFDictionary) else { return nil }
        return TabThumbnailView.isBlank(thumbnail)
    }

    private static func remember(_ image: NSImage, for id: UUID) {
        if let old = memory[id] { memoryBytes -= bytes(of: old) }
        memory[id] = image
        memoryBytes += bytes(of: image)
        recent.removeAll { $0 == id }
        recent.append(id)
        while memoryBytes > memoryBudget, recent.count > 1 { forget(recent.removeFirst()) }
    }

    private static func forget(_ id: UUID) {
        if let image = memory.removeValue(forKey: id) { memoryBytes -= bytes(of: image) }
    }

    /// Snapshots kept in memory, most recent last; older ones are read back from disk when needed.
    private static var recent: [UUID] = []
    private static var memoryBytes = 0

    /// What the snapshots in memory may take together: about twelve as big as the main screen's (each at most 1280
    /// points wide), between 48 and 192 MB.
    static let memoryBudget: Int = {
        let screen = NSScreen.main
        let size = screen?.frame.size ?? NSSize(width: 1512, height: 982), scale = screen?.backingScaleFactor ?? 2
        let width = min(size.width, 1280), height = size.height * width / max(size.width, 1)
        let picture = Int(width * scale * height * scale * 4)
        return min(max(picture * 12, 48 << 20), 192 << 20)
    }()

    /// A snapshot's bytes drawn, from its largest bitmap.
    ///
    /// A representation's `pixelsWide`/`pixelsHigh` is the size it would be drawn at, times this screen's backing
    /// scale — not its bitmap's own pixels. On a 1× display a 2048-pixel picture at 1024 points therefore reports
    /// 1024×1024, a quarter of the 16 MB it holds, and the cache evicts four times later than its budget allows.
    /// (A 2× Mac hides the fault, because there points × 2 happen to match the bitmap.)
    ///
    /// So a bitmap rep is measured by its own pixels, and the `CGImage`-backed rep `save` is given by the bitmap it
    /// already holds: a lookup, not a draw. Any other kind is measured by its drawn size, so measuring never draws.
    static func bytes(of image: NSImage) -> Int {
        func drawnSize() -> Int {
            let scale = NSScreen.main?.backingScaleFactor ?? 2
            let width = Int(image.size.width * scale), height = Int(image.size.height * scale)
            return max(width, 0) * max(height, 0) * 4
        }
        let sizes = image.representations.map { rep -> Int in
            if rep is NSBitmapImageRep { return rep.pixelsWide * rep.pixelsHigh * 4 }
            guard rep.className.hasPrefix("NSCGImage"), let bitmap = rep.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return 0 }
            return bitmap.width * bitmap.height * 4
        }
        if let largest = sizes.max(), largest > 0 { return largest }
        return drawnSize()
    }

    /// Memory is short, or Zigzag has been in the background a while: the snapshots kept only here go; each tab
    /// keeps its own, and the rest are read back from disk when needed.
    static func trimMemory() {
        memory = [:]
        recent = []
        memoryBytes = 0
    }

    /// A tab packed its picture (`TabPictures`): the drawn one isn't kept here either; its file has it.
    static func letGo(_ id: UUID) {
        forget(id)
        recent.removeAll { $0 == id }
    }

    #if DEBUG
    static var debugMemoryBytes: Int { memoryBytes }
    static var debugMemoryCount: Int { memory.count }
    #endif

    /// `of`, `dark`: the page's address and whether it was dark, kept in the file with it (`about`). `on`: the color
    /// under a see-through picture. `sharp`: its full-size copy, `stamp`ed as it is; saved without one, an older
    /// picture's goes.
    static func save(_ image: NSImage, for id: UUID, of page: URL? = nil, dark: Bool? = nil, on ground: NSColor? = nil,
                     stamp: String? = nil, sharp: Data? = nil) {
        remember(image, for: id)
        onDisk?.insert(id)
        let kept = Kept(url: page, dark: dark, stamp: stamp)
        known[id] = kept
        // The bitmap is taken here, cheaply; turning it into a JPEG happens off the main thread.
        guard let bitmap = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let url = file(id)
        let under = ground?.cgColor
        let full = sharpFile(id)
        writing.withLock {
            if let sharp, let stamp { $0[id] = (stamp, sharp) } else if stamp == nil { $0[id] = nil }
        }
        disk.async {
            writeJPEG(under.flatMap { laid(bitmap, on: $0) } ?? bitmap, to: url, about: kept)
            if let sharp {
                if (try? sharp.write(to: full, options: .atomic)) != nil { Paths.makePrivate(full) }
                writing.withLock { if $0[id]?.stamp == stamp { $0[id] = nil } }
                trimSharp()
            } else if stamp == nil {
                try? FileManager.default.removeItem(at: full)
            }
        }
    }

    /// What a kept picture is of: the page's address and whether it was dark, nil for either not known.
    nonisolated struct Kept: Codable, Equatable {
        var url: URL?
        var dark: Bool?
        /// Shared with its full-size copy, when there's one.
        var stamp: String?
        /// How the address was found. Before 2 it could be of a page still on its way, not the one pictured: such a
        /// name, or none, isn't trusted.
        var format: Int? = Self.trusted
        static let trusted = 2
    }

    /// What each picture saved or read this run is of.
    private static var known: [UUID: Kept] = [:]

    /// What the picture kept for `id` is of; read from its file once, nil with none or none said.
    static func about(_ id: UUID) -> Kept? {
        if let kept = known[id] { return kept }
        // Asked once: a file with nothing to say is remembered too.
        let kept = onDisk?.contains(id) == false ? nil : readAbout(file(id))
        guard let kept else {
            known[id] = Kept(url: nil, dark: nil)
            return nil
        }
        known[id] = kept
        return kept
    }

    nonisolated static func readAbout(_ url: URL) -> Kept? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let iptc = properties[kCGImagePropertyIPTCDictionary] as? [CFString: Any],
              let text = iptc[kCGImagePropertyIPTCCaptionAbstract] as? String else { return nil }
        guard let kept = try? JSONDecoder().decode(Kept.self, from: Data(text.utf8)), kept.format == Kept.trusted else { return nil }
        return kept
    }

    /// Writes and removals in order, off the main thread.
    private static let disk = DispatchQueue(label: "app.zigzag.snapshots", qos: .utility)

    /// `bitmap` over a plain color.
    nonisolated static func laid(_ bitmap: CGImage, on color: CGColor) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: bitmap.width, height: bitmap.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let all = CGRect(x: 0, y: 0, width: bitmap.width, height: bitmap.height)
        context.setFillColor(color)
        context.fill(all)
        context.draw(bitmap, in: all)
        return context.makeImage()
    }

    nonisolated static func writeJPEG(_ bitmap: CGImage, to url: URL, about kept: Kept? = nil) {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, bitmap, options(quality: 0.7, about: kept))
        if CGImageDestinationFinalize(destination) { Paths.makePrivate(url) }
    }

    /// `bitmap` as a JPEG that says what it's of. Off the main thread.
    nonisolated static func jpeg(_ bitmap: CGImage, quality: Double, about kept: Kept) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, bitmap, options(quality: quality, about: kept))
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    nonisolated private static func options(quality: Double, about kept: Kept?) -> CFDictionary {
        var options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        if let kept, kept.url != nil || kept.dark != nil, let json = try? JSONEncoder().encode(kept) {
            options[kCGImagePropertyIPTCDictionary] = [kCGImagePropertyIPTCCaptionAbstract: String(decoding: json, as: UTF8.self)]
        }
        return options as CFDictionary
    }

    static func remove(_ id: UUID) {
        known[id] = nil
        forget(id)
        recent.removeAll { $0 == id }
        onDisk?.remove(id)
        let url = file(id)
        let full = sharpFile(id)
        writing.withLock { $0[id] = nil }
        disk.async {
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: full)
        }
    }

    /// Drops snapshot files for tabs that no longer exist.
    static func prune(keeping ids: Set<UUID>) {
        onDisk?.formIntersection(ids.union(memory.keys))
        let folder = Paths.snapshots
        disk.async {
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for file in files {
                let name = file.deletingPathExtension().lastPathComponent, isSharp = name.hasSuffix(sharpEnding)
                guard let id = UUID(uuidString: isSharp ? String(name.dropLast(sharpEnding.count)) : name) else { continue }
                if !ids.contains(id) { try? FileManager.default.removeItem(at: file) }
            }
            trimSharp()
        }
    }

    /// Keeps the latest full-size copies. Off the main thread.
    nonisolated static func trimSharp(in folder: URL = Paths.snapshots, to limit: Int = sharpLimit) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let sharp = files.filter { $0.deletingPathExtension().lastPathComponent.hasSuffix(sharpEnding) }
        guard sharp.count > limit else { return }
        func saved(_ file: URL) -> Date { (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        for file in sharp.sorted(by: { saved($0) > saved($1) }).dropFirst(limit) { try? FileManager.default.removeItem(at: file) }
    }

    /// Waits for the writes and removals still queued.
    static func finishWriting() { disk.sync {} }
}
