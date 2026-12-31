import AppKit
import Network
import os
import WebKit

/// Dark pages: a page without a dark look of its own is drawn dark, one that has its own is left alone.
///
/// Settings › Appearance › Dark pages turns it on always, while the Mac is dark, or not at all, and the site panel's
/// Dark page dropdown sets one site Automatic, On, Off or Force (`SiteChoice`). Where it's on, the page is first told dark is preferred (the web view's
/// appearance is dark, so `prefers-color-scheme: dark` matches and a site with its own dark theme uses it). A page
/// that still draws itself light is darkened by Dark Reader's dynamic theme (`darkreader.js`, run by dark-pages.js in
/// Zigzag's own script world, with Dark Reader's site fixes from `DarkReaderFixes`), which rewrites the site's own
/// style, so pictures and video stay as they are. Every frame gets it and decides for itself, as a page would: a
/// light widget comes out dark and a dark video player as it is. Sites seen dark on their own are remembered
/// (`DarkSeen`) and start on their own dark. Force darkens a site that looks dark as if it didn't (#134). A page is
/// looked at again whenever its look may have changed, so a site switching its own theme is darkened, or left alone,
/// as it now looks. Where dark pages aren't wanted, a page is asked for its light look, or the Mac's (`look`). Pure black backgrounds draws white as black instead of a dark gray. Reader has its own themes and
/// its own web view, and isn't touched.
enum DarkPages {
    enum Mode: String, CaseIterable {
        case off, system, always
    }

    /// Where the choices are kept; tests use their own.
    static var defaults: UserDefaults = .standard
    /// The setting or a site's choice changed.
    static let changed = Signal<Void>()
    /// Posted with the tab as its object when its page is darkened or stops being darkened (`Tab.darkPage`), for
    /// whatever colors itself after the page, like the bar above it.
    static let pageDarkenedNotification = Notification.Name("ZigzagPageDarkenedChanged")

    private static let modeKey = "DarkPages"
    private static let onKey = "DarkPagesOnSites"
    private static let offKey = "DarkPagesOffSites"
    private static let forcedKey = "DarkPagesForcedSites"
    private static let blackKey = "DarkPagesPureBlack"

    static var mode: Mode {
        get { defaults.string(forKey: modeKey).flatMap(Mode.init(rawValue:)) ?? .off }
        set { defaults.set(newValue.rawValue, forKey: modeKey); refreshAll() }
    }

    /// Settings › Appearance › Pure black backgrounds: a darkened page's white becomes black instead of a dark gray.
    static var pureBlack: Bool {
        get { defaults.bool(forKey: blackKey) }
        set { defaults.set(newValue, forKey: blackKey); refreshAll() }
    }

    /// Sites (hosts without "www.") turned on, or off, in the site panel. A site covers its subdomains.
    static var sitesOn: Set<String> {
        get { Set(defaults.stringArray(forKey: onKey) ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: onKey) }
    }

    static var sitesOff: Set<String> {
        get { Set(defaults.stringArray(forKey: offKey) ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: offKey) }
    }

    /// Sites darkened even when they look dark on their own (Force dark in the site panel, #134): for a site that
    /// says it's dark and isn't all the way, or draws parts of itself light.
    static var sitesForced: Set<String> {
        get { Set(defaults.stringArray(forKey: forcedKey) ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: forcedKey) }
    }

    static func site(of url: URL?) -> String? { ContentBlocker.site(of: url) }

    private static func covers(_ sites: Set<String>, _ site: String) -> Bool {
        sites.contains { site == $0 || site.hasSuffix("." + $0) }
    }

    /// A site's Dark page choice, as Site Controls' dropdown has it (#134): Automatic follows Settings › Appearance ›
    /// Dark pages, On and Off hold whatever it says, and Force darkens the site even where it looks dark on its own.
    enum SiteChoice: String, CaseIterable {
        case automatic, on, off, force
    }

    /// What's kept for a site read as one choice: on its Off list it's off, whatever else is kept; forced, it's Force,
    /// on the On list or not (Force once went there only where the setting didn't darken the site already).
    static func siteChoice(on: Bool, off: Bool, forced: Bool) -> SiteChoice {
        if off { return .off }
        if forced { return .force }
        return on ? .on : .automatic
    }

    /// Which lists a choice puts a site on.
    static func lists(for choice: SiteChoice) -> (on: Bool, off: Bool, forced: Bool) {
        switch choice {
        case .automatic: (false, false, false)
        case .on: (true, false, false)
        case .off: (false, true, false)
        case .force: (true, false, true)
        }
    }

    /// The choice kept for the site of `url`: Automatic for none, or for no site.
    static func siteChoice(for url: URL?) -> SiteChoice {
        guard let site = site(of: url) else { return .automatic }
        return siteChoice(on: covers(sitesOn, site), off: covers(sitesOff, site), forced: covers(sitesForced, site))
    }

    /// Keeps a choice for the site of `url`, in place of what it or a site it's part of had. Kept as chosen, the
    /// same as the setting or not: Automatic is the way back to following it.
    static func setSiteChoice(_ choice: SiteChoice, for url: URL?) {
        guard let site = site(of: url) else { return }
        let others = { (sites: Set<String>) in sites.filter { !(site == $0 || site.hasSuffix("." + $0)) } }
        var yes = others(sitesOn), no = others(sitesOff), forced = others(sitesForced)
        let lists = lists(for: choice)
        if lists.on { yes.insert(site) }
        if lists.off { no.insert(site) }
        if lists.forced { forced.insert(site) }
        sitesOn = yes
        sitesOff = no
        sitesForced = forced
        refreshAll()
    }

    /// The site's own choice: on (Force too), off, or nil to follow the setting.
    static func choice(for url: URL?) -> Bool? {
        switch siteChoice(for: url) {
        case .automatic: nil
        case .on, .force: true
        case .off: false
        }
    }

    /// Turns dark pages on or off for a site, or back to following the setting (nil). Anything but on lets go of Force.
    static func setChoice(_ on: Bool?, for url: URL?) {
        setSiteChoice(on.map { $0 ? .on : .off } ?? .automatic, for: url)
    }

    /// Whether a site is darkened even when it looks dark on its own.
    static func isForced(_ url: URL?) -> Bool { siteChoice(for: url) == .force }

    /// Force dark for a site, or back to plain On.
    static func setForced(_ on: Bool, for url: URL?) {
        setSiteChoice(on ? .force : .on, for: url)
    }

    /// Whether a choice is kept under this exact name, not a parent site's.
    static func hasChoice(forSite site: String) -> Bool {
        sitesOn.contains(site) || sitesOff.contains(site) || sitesForced.contains(site)
    }

    /// Forgets the choice under this exact name; one kept for a parent site still covers it.
    static func forget(site: String) {
        sitesOn.remove(site)
        sitesOff.remove(site)
        sitesForced.remove(site)
        refreshAll()
    }

    /// Every site's choice forgotten (Settings › Privacy › Sites › Reset All).
    static func forgetAll() {
        sitesOn = []
        sitesOff = []
        sitesForced = []
        refreshAll()
    }

    // MARK: Deciding

    /// Whether pages should be dark: the site's own choice first, then the setting.
    static func wants(mode: Mode, systemIsDark: Bool, site: Bool?) -> Bool {
        if let site { return site }
        switch mode {
        case .off: return false
        case .system: return systemIsDark
        case .always: return true
        }
    }

    /// Whether Zigzag draws the page dark: only when it's wanted and the page isn't dark already. A page not looked
    /// at yet (`pageIsDark` nil) is darkened from the start, so it never shows white first.
    static func darkens(wants: Bool, pageIsDark: Bool?) -> Bool { wants && pageIsDark != true }

    /// Whether the Mac is in Dark Mode (the app's own appearance, which follows it).
    static var systemIsDark: Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    /// Whether pages at this address should be dark now.
    static func wants(_ url: URL?) -> Bool {
        wants(mode: mode, systemIsDark: systemIsDark, site: choice(for: url))
    }

    /// Only web pages, files and Zigzag's own documents; an extension's own page is its own business. History, the
    /// Archive and Settings follow the window instead (`HistoryPage.followsWindow`).
    static func applies(to url: URL?) -> Bool {
        guard let scheme = url?.scheme?.lowercased() else { return true }
        return ["http", "https", "file", "about", HistoryPage.scheme].contains(scheme) && !HistoryPage.followsWindow(url)
    }

    // MARK: Pages

    static let world = WKContentWorld.world(name: "zigzag-dark")
    static let messageName = "zigzagDark"
    static let fetchMessageName = "zigzagDarkFetch"
    static let imageMessageName = "zigzagDarkImage"

    /// The dark Dark Reader draws a page's white as: its own default, or black for Pure black.
    static func background(black: Bool) -> NSColor {
        black ? NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1) : NSColor(srgbRed: 0x18 / 255, green: 0x1a / 255, blue: 0x1b / 255, alpha: 1)
    }

    /// Dark Reader's theme: its own, with black for Pure black.
    static func theme(black: Bool) -> [String: Any] {
        ["mode": 1, "brightness": 100, "contrast": 100, "sepia": 0, "grayscale": 0,
         "darkSchemeBackgroundColor": black ? "#000000" : "#181a1b", "darkSchemeTextColor": "#e8e6e3"]
    }

    /// What a page last seen dark on its own starts on until it's looked at (#134): a dark color-scheme, so WebKit's
    /// own ground under the page is dark rather than white, and the site's own dark on the root (as it was seen), with
    /// the body clear so it shows. It goes in the frame the page is first looked at, before that frame is drawn: one
    /// that's dark keeps its own colors, a light one is darkened.
    static func prepaintCSS(black: Bool, color: String? = nil) -> String {
        let own = color.flatMap { hex -> String? in
            guard let parsed = Self.color(hex: hex), isDark(parsed) else { return nil }
            return self.hex(parsed)
        }
        let hex = own ?? self.hex(background(black: black))
        return ":root { color-scheme: dark !important; background-color: \(hex) !important; }\nbody { background-color: transparent !important; }\n"
    }

    /// Dark enough to start a page on, as dark-pages.js tells a dark page from a light one.
    static func isDark(_ color: NSColor) -> Bool {
        guard let c = color.usingColorSpace(.sRGB) else { return false }
        func f(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * f(c.redComponent) + 0.7152 * f(c.greenComponent) + 0.0722 * f(c.blueComponent) < 0.2
    }

    /// "#0d1117".
    static func hex(_ color: NSColor) -> String {
        let c = color.usingColorSpace(.sRGB) ?? color
        let v = [c.redComponent, c.greenComponent, c.blueComponent].map { min(255, max(0, Int(($0 * 255).rounded()))) }
        return String(format: "#%02x%02x%02x", v[0], v[1], v[2])
    }

    // Sites seen dark on their own are kept in `DarkSeen`, so their pages start on their own dark rather than being
    // darkened first and then let go. Kept for each profile: a page can see whether it was darkened from its first
    // moment, so one profile's list would tell a site it had been visited in another. A private window learns nothing
    // and is given nothing.

    /// Whose list of sites seen dark a page's store reads and adds to: its profile's; nil for a private one.
    static func nativeScope(of store: WKWebsiteDataStore?) -> String? {
        guard let store, store.isPersistent else { return nil }
        return store.identifier?.uuidString ?? "default"
    }

    /// Sites seen dark in a profile (`nativeScope`), as given to its pages.
    static func nativeSites(in scope: String?) -> Set<String> {
        Set(DarkSeen.sites(in: scope).filter(\.value.isNative).keys)
    }

    /// What's kept for the site a page at `url` in this store is going to, if it was seen dark there.
    static func seen(for store: WKWebsiteDataStore?, url: URL?) -> DarkSeen.Site? {
        DarkSeen.site(site(of: url), in: nativeScope(of: store)).flatMap { $0.isNative ? $0 : nil }
    }

    /// The site's own dark background in `look`, recorded when dark pages left it alone (`DarkSeen.Site.looks`); nil
    /// if it wasn't seen dark.
    static func ownLook(for store: WKWebsiteDataStore?, url: URL?, look: NSAppearance.Name) -> NSColor? {
        let kept = DarkSeen.site(site(of: url), in: nativeScope(of: store))?.looks?[look.rawValue]
        return kept.flatMap(color(hex:)).flatMap { isDark($0) ? $0 : nil }
    }

    /// What a page's script is given from it: its dark and its mark, not when it was seen.
    static func seenKey(_ seen: DarkSeen.Site?) -> String? {
        seen.map { "\($0.color ?? "")|\($0.marker ?? "")" }
    }

    static func resource(_ name: String) -> String {
        guard let url = Bundle.main.url(forResource: name, withExtension: "js") else { return "" }
        return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    /// The page script calling Dark Reader (`libraryScript`), cut where the choices go: what's before them, and what's after.
    private static let source = cut(resource("dark-pages").replacingOccurrences(of: "__DARKREADER__", with: "module.exports = window.__zigzagDarkReader(Image);"))

    /// Dark Reader itself, a few hundred kilobytes, as a function of the page script's `Image`: one script every web view
    /// shares, put in before each one's own page script, so that holds only the choices rather than its own copy.
    static let libraryScript = WKUserScript(
        source: scriptMark + "window.__zigzagDarkReader = (Image) => {\nconst module = { exports: {} };\nconst exports = module.exports;\n"
            + "const zigzagProxyEvent = '\(proxyEvent)';\n"
            + resource("darkreader") + "\nreturn module.exports;\n};",
        injectionTime: .atDocumentStart, forMainFrameOnly: false, in: world)

    /// The page script without Dark Reader, for a page where dark pages aren't wanted: it only says whether the page
    /// is dark on its own, and its color, for the bar above it (#134). Dark Reader's few hundred kilobytes aren't read
    /// for it, and nothing in it would start Dark Reader.
    static let plainDarkReader = "module.exports = { plain: true, enable() {}, disable() {}, setFetchMethod() {} };"
    private static let plainSource = cut(resource("dark-pages").replacingOccurrences(of: "__DARKREADER__", with: plainDarkReader))

    private static func cut(_ page: String) -> (head: String, tail: String) {
        let parts = page.components(separatedBy: "__CONFIG__")
        return parts.count == 2 ? (parts[0], parts[1]) : (page, "")
    }

    /// The choices as the page script reads them, for pages in this store, going to `url`.
    /// `standsBack`: the page's look was chosen for it (`standsBack(for:)`), so the page is told what one is told
    /// where dark pages are off.
    static func config(for store: WKWebsiteDataStore?, url: URL? = nil, standsBack: Bool = false) -> [String: Any] {
        let black = pureBlack
        let seen = seen(for: store, url: url)
        let top = !standsBack && applies(to: url) && wants(url)
        return [
            "on": !standsBack && wants(mode: mode, systemIsDark: systemIsDark, site: nil), "sitesOn": standsBack ? [] : sitesOn.sorted(), "sitesOff": sitesOff.sorted(),
            "sitesForced": standsBack ? [] : sitesForced.sorted(), "topWanted": top, "topForced": top && isForced(url),
            "native": nativeSites(in: nativeScope(of: store)).sorted(), "prepaint": prepaintCSS(black: black, color: seen?.color),
            "marker": seen?.marker ?? NSNull(), "theme": theme(black: black),
            "fix": DarkReaderFixes.fix(for: url).json, "frameFix": DarkReaderFixes.fix(for: nil).json]
    }

    private static func configJSON(for store: WKWebsiteDataStore?, url: URL?) -> String {
        (try? JSONSerialization.data(withJSONObject: config(for: store, url: url), options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }

    /// The first line of the page script, so it can be told from a web view's other scripts at a glance.
    static let scriptMark = "/* zigzag dark pages */\n"

    static func script(for store: WKWebsiteDataStore?, url: URL? = nil) -> WKUserScript {
        WKUserScript(source: scriptMark + source.head + configJSON(for: store, url: url) + source.tail,
                     injectionTime: .atDocumentStart, forMainFrameOnly: false, in: world)
    }

    /// The plain page script (`plainSource`), in the top page only: a frame's look is the page's business.
    static func plainScript(for store: WKWebsiteDataStore?, url: URL? = nil) -> WKUserScript {
        WKUserScript(source: scriptMark + plainSource.head + configJSON(for: store, url: url) + plainSource.tail,
                     injectionTime: .atDocumentStart, forMainFrameOnly: true, in: world)
    }

    /// The event Dark Reader asks for its proxy with, before its two switches. Named anew each launch: a page's own
    /// listeners hear it too, so a fixed name would say Zigzag (#591).
    private static let proxyEvent = PageBridgeName.random()

    /// Dark Reader's proxy, in the page's own world: it tells Dark Reader of style the page changes through the CSSOM
    /// (adopted sheets, inserted rules, custom elements), which it can't see from Zigzag's world. Dark Reader asks for it
    /// with an event (scripts/update-darkreader.sh), rather than as an inline script a page's Content-Security-Policy
    /// could block.
    static let proxyScript: WKUserScript = {
        let proxy = resource("darkreader-proxy")
        let source = scriptMark + """
        (() => {
        \(proxy)
          for (const a of [0, 1]) for (const b of [0, 1]) {
            document.addEventListener('\(proxyEvent)' + a + b, () => injectProxy(a === 1, b === 1));
          }
        })();
        """
        return WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page)
    }()

    /// By its first line only. A web view's scripts come to hundreds of kilobytes (autofill, Reader, an extension's
    /// bridge); searching all of them for a word, as this once did, held up every new tab for a quarter of a second
    /// and every open tab at once when a page taught it a site (#89).
    static func isOurs(_ script: WKUserScript) -> Bool { (script.source as NSString).hasPrefix(scriptMark) }

    /// The address a page is going to: the web view's own, or the one its tab was made for before the web view had one.
    /// A tab's first page is asked for after its web view is made (`Tab.ensureWebView`), so the web view has no address
    /// yet when its scripts are put in; the tab does. The page's choices are the ones for this address (#794).
    private static func address(of webView: WKWebView) -> URL? {
        webView.url ?? (webView as? BrowserWebView)?.owner?.url
    }

    /// Puts the page scripts, with the choices as they are now, into a web view's set of scripts, in place of the
    /// ones it had: Dark Reader only where dark pages are wanted for the page it's going to, since it's a few hundred
    /// kilobytes for every frame to read; elsewhere the plain script, which only says how the page looks. Pages already open hear of a change from `refresh`; this is for the pages
    /// loaded after it.
    private static func install(in webView: WKWebView) {
        let controller = webView.configuration.userContentController
        if !DarkReaderFixes.isRead { pagesWithoutFixes = true; readFixes() }
        OwnScripts.remove(from: controller, where: isOurs)
        let store = webView.configuration.websiteDataStore
        let url = address(of: webView)
        let wanted = wanted(in: webView)
        if wanted {
            controller.addUserScript(proxyScript)
            controller.addUserScript(libraryScript)
            controller.addUserScript(script(for: store, url: url))
        } else {
            controller.addUserScript(plainScript(for: store, url: url))
        }
        installed[ObjectIdentifier(controller)] = Installed(generation: generation, wanted: wanted, native: nativeSites(in: nativeScope(of: store)),
                                                            seen: seenKey(seen(for: store, url: url)), fix: fixKey(url))
    }

    /// Starts reading Dark Reader's fixes in the background, at launch. Pages made before they're read start without
    /// them, and are given them once read.
    static func readFixes() {
        guard !DarkReaderFixes.isRead, !readingFixes else { return }
        readingFixes = true
        DarkReaderFixes.load {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    readingFixes = false
                    if pagesWithoutFixes { pagesWithoutFixes = false; refreshAll() }
                }
            }
        }
    }
    private static var readingFixes = false
    /// A page was given its script before the fixes were read.
    private static var pagesWithoutFixes = false

    /// Counts up each time the choices change (the setting, a site's own, the Mac's appearance): a web view whose
    /// script is older gets the new one as it next goes to a page, if `refreshAll` hasn't reached it yet.
    private static var generation = 0
    /// What each web view's script (by their set, shared by a page and the pop-ups it opened) was given.
    private struct Installed {
        var generation: Int
        /// Whether it had the scripts at all.
        var wanted: Bool
        /// The profile's sites seen dark, then.
        var native: Set<String>
        /// The dark and mark of the site it was going to (`seenKey`).
        var seen: String?
        /// Which of Dark Reader's fixes it was given (`fixKey`).
        var fix: String
    }
    private static var installed: [ObjectIdentifier: Installed] = [:]

    /// Which fixes a page at `url` gets, to tell when the page a web view goes to needs others.
    static func fixKey(_ url: URL?) -> String { DarkReaderFixes.key(for: url) }

    /// Whether a page going to `site` needs the script put in again for what was learned since: only when that site
    /// joined or left the list it was given. Any page teaching it a site moved every tab to new scripts, a few hundred
    /// kilobytes each, as each next changed its address (#89); the list is only read for the page's own site.
    static func siteChanged(_ site: String?, given: Set<String>, now: Set<String>) -> Bool {
        guard let site else { return false }
        return covers(given, site) != covers(now, site)
    }

    private static func installIfStale(in webView: WKWebView) {
        let key = ObjectIdentifier(webView.configuration.userContentController)
        guard let given = installed[key], given.generation == generation else { install(in: webView); return }
        let url = address(of: webView)
        // Going somewhere dark pages are wanted, or aren't, while the last place was the other way.
        if given.wanted != wanted(in: webView) { install(in: webView); return }
        guard given.wanted else { return }
        let store = webView.configuration.websiteDataStore
        let now = nativeSites(in: nativeScope(of: store))
        if siteChanged(site(of: url), given: given.native, now: now) { install(in: webView); return }
        // The site's own dark or mark, learned or changed since: the page starts on them.
        if let seen = seenKey(seen(for: store, url: url)), seen != given.seen { install(in: webView); return }
        // A site with fixes of its own, or going from one.
        if fixKey(url) != given.fix { install(in: webView) }
    }

    private final class Entry {
        weak var webView: WKWebView?
        var observation: NSKeyValueObservation?
        /// The look again a moment after the address last changed: a single-page app changing its address as you
        /// scroll is looked at once it settles, not for every change.
        var recheck: DispatchWorkItem?
        /// The site whose page the script has looked at here, so the page has drawn in its own colors.
        var drawnSite: String?
        init(_ webView: WKWebView) { self.webView = webView }
    }

    /// Open pages hearing of a change a few at a time, the ones on screen first (`refreshAll`).
    private static let refreshes = StagedQueue<ObjectIdentifier>(perStep: 4, interval: 0.05)

    private static var entries: [ObjectIdentifier: Entry] = [:]
    private static var appearanceObservation: NSKeyValueObservation?

    /// A retired view can outlive its page. Don't run scripts in it after WebKit closes it.
    static func detach(from webView: WKWebView) {
        let id = ObjectIdentifier(webView)
        refreshes.remove(id)
        guard let entry = entries.removeValue(forKey: id) else { return }
        entry.observation?.invalidate()
        entry.recheck?.cancel()
    }

    /// A tab's new web view: it gets the page script and follows the choices from here on.
    static func attach(to webView: WKWebView) {
        let controller = webView.configuration.userContentController
        install(in: webView)
        controller.removeScriptMessageHandler(forName: messageName, contentWorld: world)
        controller.add(Messages.shared, contentWorld: world, name: messageName)
        controller.removeScriptMessageHandler(forName: fetchMessageName, contentWorld: world)
        controller.addScriptMessageHandler(Fetches.shared, contentWorld: world, name: fetchMessageName)
        controller.removeScriptMessageHandler(forName: imageMessageName, contentWorld: world)
        controller.addScriptMessageHandler(Images.shared, contentWorld: world, name: imageMessageName)
        let entry = Entry(webView)
        // Going to another site, its own choice applies before its page starts.
        entry.observation = webView.observe(\.url, options: [.new]) { [weak entry] webView, _ in
            MainActor.assumeIsolated {
                // Sites learned since its script was put in: the page it's going to starts with them.
                installIfStale(in: webView)
                applyLook(to: webView)
                // A single-page app's new view, which loads nothing: looked at again once it's drawn.
                entry?.recheck?.cancel()
                let work = DispatchWorkItem { [weak webView] in
                    MainActor.assumeIsolated { if let webView { recheck(webView) } }
                }
                entry?.recheck = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
            }
        }
        entries = entries.filter { $0.value.webView != nil }
        let live = Set(entries.values.compactMap { $0.webView.map { ObjectIdentifier($0.configuration.userContentController) } })
        installed = installed.filter { live.contains($0.key) || $0.key == ObjectIdentifier(controller) }
        entries[ObjectIdentifier(webView)] = entry
        applyLook(to: webView)
        if appearanceObservation == nil {
            // The Mac going dark or light, for "When the Mac is dark"; elsewhere a page not darkened follows the Mac's
            // look (`look`), which changes at once.
            appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.new]) { _, _ in
                DispatchQueue.main.async {
                    if mode == .system { refreshAll(); return }
                    entries = entries.filter { $0.value.webView != nil }
                    entries.values.compactMap(\.webView).forEach(applyLook)
                }
            }
        }
    }

    /// The web view's look for the page it's on: dark when dark pages are wanted there (even with the Mac light), so
    /// the page's own dark theme is the one used, and dark behind the page while it loads. Otherwise light, or the
    /// Mac's (`look`).
    private static func applyLook(to webView: WKWebView) {
        // Zigzag's error page lies on its card, light or dark with its window (#1029).
        if (webView as? BrowserWebView)?.owner?.showsErrorDocument == true {
            if webView.appearance != nil { webView.appearance = nil }
            webView.underPageBackgroundColor = .clear
            WebKitPrivateAPI.setDrawsBackground(false, of: webView)
            return
        }
        let url = address(of: webView)
        let wanted = wanted(in: webView)
        // Forced dark, the site is asked for its light look, which is darkened as a light site's is: its own dark
        // look, which drew parts of it light, is what Force dark is for. A look chosen for the page is the page's,
        // whatever dark pages would have asked.
        let chosen = chosenLook(of: webView)
        let look = chosen ?? Self.look(wanted: wanted, forced: isForced(url), siteOff: choice(for: url) == false, systemIsDark: systemIsDark)
        // History, the Archive and Settings are light or dark with the window, as Settings' own views are: nil
        // leaves the web view following its window.
        let appearance = chosen == nil && HistoryPage.followsWindow(url) ? nil : NSAppearance(named: look)
        if webView.appearance?.name != appearance?.name { webView.appearance = appearance }
        let tab = (webView as? BrowserWebView)?.owner
        // Not wanted here, the page isn't darkened any more: until its script says how it looks on its own, the bar
        // above it doesn't keep Zigzag's dark. What it said of its own dark stays (#134).
        if !wanted, let tab, let state = tab.darkPage, state.darkened {
            tab.darkPageChanged(State(darkened: false, native: false, color: nil, site: site(of: url) ?? "", looked: false))
        }
        let store = webView.configuration.websiteDataStore
        // A site seen dark on its own starts on its own dark; any other on the dark its white will be. A page that's
        // dark on its own shows its own dark past its edges, the one the bar above it takes (#134): WebKit's own color
        // there is the page's root's, which can be white under a dark page.
        let ground = seen(for: store, url: url)?.color.flatMap(color(hex:)).flatMap { isDark($0) ? $0 : nil } ?? background(black: pureBlack)
        // When dark pages aren't wanted, a site known to be dark loads on its own dark (and the bar above uses it)
        // instead of WebKit's white (#250); otherwise a dark site set to Off flashed white.
        let backdrop = wanted ? nil : loadingGround(tab?.darkPage, site: site(of: url), seen: ownLook(for: store, url: url, look: look))
        webView.underPageBackgroundColor = wanted ? underPage(tab?.darkPage, site: site(of: url), ground: ground) : backdrop
        // No white of WebKit's own under the page (#134): a new web view's first frame, or one bringing back a tab that
        // slept, was drawn on it before the page came, and stayed on screen until the page had drawn itself, since
        // WebKit holds what's shown while a page is on its way. Clear instead, the dark of the card shows there.
        // Once the page has drawn, WebKit draws its background again: left clear, the Mac's classic scroll bar had no
        // track of its own and showed whatever lay behind the page, a light band down a dark page.
        let drawn = entries[ObjectIdentifier(webView)]?.drawnSite.map { $0 == site(of: url) ?? "" } ?? false
        let draws = (!wanted && backdrop == nil) || drawn
        WebKitPrivateAPI.setDrawsBackground(draws, of: webView)
    }

    /// The look a page is asked for, which a site that follows the system's light or dark (`prefers-color-scheme`)
    /// draws itself in (#134). Where dark pages are wanted, dark, so a site's own dark theme comes first; forced, light,
    /// which is then darkened. Where they aren't: light for a site turned Off, else the Mac's own, never the window's,
    /// which a deep space color or a private window makes dark on a light Mac. A theme a site keeps for itself (picked
    /// on the site, kept in its storage) isn't the system's, and stays as the site keeps it.
    static func look(wanted: Bool, forced: Bool, siteOff: Bool, systemIsDark: Bool) -> NSAppearance.Name {
        if wanted { return forced ? .aqua : .darkAqua }
        return !siteOff && systemIsDark ? .darkAqua : .aqua
    }

    /// The look chosen for this page alone, light or dark whatever the Mac and dark pages say (`Tab.chosenLook`).
    /// Dark pages then leave the page as its site made it for that look. Asked for the address the web view is at,
    /// as every choice here is, so the page it's going to starts the right way.
    static func chosenLook(of webView: WKWebView) -> NSAppearance.Name? {
        (webView as? BrowserWebView)?.owner?.chosenLook(at: address(of: webView))
    }

    /// Whether dark pages stand back from a web view's pages: its look was chosen. A page and the pop-ups it opened
    /// share one set of scripts: all of them go without while any of them has a look chosen, rather than each
    /// putting its own in as it goes somewhere and undoing the other's.
    private static func standsBack(for webView: WKWebView) -> Bool {
        if chosenLook(of: webView) != nil || (webView as? BrowserWebView)?.owner?.showsErrorDocument == true { return true }
        let controller = webView.configuration.userContentController
        return entries.values.contains { entry in
            guard let other = entry.webView, other !== webView, other.configuration.userContentController === controller else { return false }
            return chosenLook(of: other) != nil
        }
    }

    /// Whether the page is as its site made it (`Tab.pageIsUntouched`): nothing is learned from one that isn't.
    private static func isUntouched(_ webView: WKWebView) -> Bool {
        (webView as? BrowserWebView)?.owner?.pageIsUntouched(at: address(of: webView)) ?? true
    }

    /// Whether dark pages are wanted for the page a web view is at: for its address, and not where they stand back.
    private static func wanted(in webView: WKWebView) -> Bool {
        let url = address(of: webView)
        return !standsBack(for: webView) && applies(to: url) && wants(url)
    }

    /// A page committed: WebKit tells only the page showing of a new look, so one on its way in another process kept the old.
    static func pageCommitted(in webView: WKWebView) {
        // Resent to the page now showing; WebKit drops it when the look is the same.
        webView.viewDidChangeEffectiveAppearance()
        guard entries[ObjectIdentifier(webView)] != nil else { return }
        // The page now showing hears the choices for the address it's really at: its first document may have started
        // with the script for no address (a tab's first page, before its web view had one), or with the one before it
        // (a tab WebKit made for a page's new window), and Dark Reader takes a site's fixes only when it's started with
        // them (#794).
        refresh(webView)
    }

    /// A page's look was chosen, or given back to follow the Mac: it changes at once, without loading again, and
    /// its page hears what dark pages now want of it.
    static func lookChanged(for webView: WKWebView) {
        applyLook(to: webView)
        installIfStale(in: webView)
        refresh(webView)
    }

    /// Behind a page where dark pages are wanted: a page dark on its own (and not darkened anyway), its own dark as the
    /// page script saw it; any other, the dark its white will be.
    static func underPage(_ state: State?, site: String?, ground: NSColor) -> NSColor? {
        guard let state, state.native, !state.darkened, state.site == site else { return ground }
        return state.color
    }

    /// Backdrop when dark pages aren't wanted, for a site seen dark in this look (`seen`, `ownLook`): that color
    /// until the page is checked, then the page script's color, or nil once it's found light. Nil for other sites.
    static func loadingGround(_ state: State?, site: String?, seen: NSColor?) -> NSColor? {
        guard let seen else { return nil }
        guard let state, state.looked, state.site == site else { return seen }
        guard state.native, !state.darkened, let color = state.color, isDark(color) else { return nil }
        return color
    }

    /// For what turns a page's own background on or off for a while (a page shown before it paints): back to how dark pages want it.
    static func restoreGround(of webView: WKWebView) { applyLook(to: webView) }

    /// The setting, a site's choice or the Mac's appearance changed: every open page follows at once, without
    /// reloading, and pages loaded later start the right way.
    static func refreshAll() {
        entries = entries.filter { $0.value.webView != nil }
        // Every script put in before now is out of date, so a page that goes somewhere before its turn below gets the
        // new one all the same.
        generation += 1
        // The look at once; the new script and the page's own change a few at a time, on screen first: all of them in
        // one go held Zigzag up with many tabs open.
        let webViews = entries.values.compactMap(\.webView).sorted { ($0.window != nil ? 0 : 1) < ($1.window != nil ? 0 : 1) }
        for webView in webViews {
            applyLook(to: webView)
            refreshes.add(ObjectIdentifier(webView)) { [weak webView] in
                guard let webView else { return }
                installIfStale(in: webView)
                refresh(webView)
            }
        }
        changed.send()
    }

    /// An open page, and each of its frames, told of the choices as they are now; one without the script yet (dark
    /// pages just turned on there) is given it.
    private static func refresh(_ webView: WKWebView) {
        let store = webView.configuration.websiteDataStore
        let url = address(of: webView)
        let wanted = wanted(in: webView)
        let config = config(for: store, url: url, standsBack: standsBack(for: webView))
        let frames: [WKFrameInfo?] = [nil] + PageFrames.shared.frames(in: webView)
        for frame in frames {
            // The plain script steps aside for Dark Reader's where dark pages are now wanted.
            webView.runOwnScript("""
                const d = window.__zigzagDark;
                if (d && d.plain && wanted) { d.retire(); return false; }
                if (d) { d.set(config); return true; }
                return false;
                """, asFunction: true, arguments: ["config": config, "wanted": wanted], in: frame, world: world) { result in
                guard wanted, case .success(let had) = result, (had as? Bool) == false else { return }
                MainActor.assumeIsolated {
                    guard entries[ObjectIdentifier(webView)]?.webView === webView else { return }
                    webView.runOwnScript(proxyScript.source, in: frame, world: .page)
                    webView.runOwnScript(libraryScript.source, in: frame, world: world)
                    webView.runOwnScript(script(for: store, url: url).source, in: frame, world: world)
                }
            }
        }
    }

    /// The page script's own look again, for a page that changed without loading (a single-page app's new view).
    static func recheck(_ webView: WKWebView) {
        webView.runOwnScript("if (window.__zigzagDark) window.__zigzagDark.check();", asFunction: true, world: world)
    }

    /// What the page script found on a page.
    struct State: Equatable {
        /// Zigzag is drawing the page dark.
        var darkened: Bool
        /// The page is dark on its own.
        var native: Bool
        /// The page's background as it's drawn now, darkened or not.
        var color: NSColor?
        var site: String
        /// The mark the page's own dark look set on its root by script (`DarkSeen.Site.marker`): "" for none, nil when
        /// the page didn't say.
        var marker: String? = nil
        /// False while the page is still loading and its look isn't known yet.
        var looked: Bool = true
    }

    /// What a page in this store found: a site it saw dark, or saw light, joins or leaves its profile's list, with
    /// its own dark and the mark it sets for it. True when the list changed (a site joined or left).
    @discardableResult
    static func learn(_ state: State, in scope: String?) -> Bool {
        guard let scope, !state.site.isEmpty else { return false }
        let before = DarkSeen.site(state.site, in: scope)
        var after: DarkSeen.Site?
        if state.native {
            var site = before ?? DarkSeen.Site(color: nil, marker: nil, date: Date())
            site.onlyLooks = nil
            // Its own look only: a page forced dark is drawn in Zigzag's.
            if !state.darkened {
                if let color = state.color, isDark(color) { site.color = hex(color) }
                if let marker = state.marker { site.marker = marker.isEmpty ? nil : marker }
            }
            if let before, site != before { site.date = Date() }
            after = site
        } else if state.darkened {
            // Seen light: no longer dark, but its recorded looks stay.
            if let before, before.onlyLooks == true {
                after = before
            } else {
                after = before?.looks.map { DarkSeen.Site(color: nil, marker: nil, looks: $0, onlyLooks: true, date: Date()) }
            }
        } else {
            after = before
        }
        if after != before { DarkSeen.set(state.site, after, in: scope) }
        return (before?.isNative == true) != (after?.isNative == true)
    }

    /// Records the site's own look when dark pages left it alone (#250): dark keeps that color for `look`
    /// (`DarkSeen.Site.looks`), light drops it. Only after the page is checked, never from a private window.
    static func learnLook(_ state: State, look: NSAppearance.Name, in scope: String?) {
        guard let scope, !state.site.isEmpty, state.looked, !state.darkened else { return }
        let before = DarkSeen.site(state.site, in: scope)
        var looks = before?.looks ?? [:]
        if !state.native {
            looks[look.rawValue] = nil
        } else if let color = state.color, isDark(color) {
            looks[look.rawValue] = hex(color)
        } else {
            return
        }
        guard looks != before?.looks ?? [:] else { return }
        var site = before ?? DarkSeen.Site(color: nil, marker: nil, onlyLooks: true, date: Date())
        site.looks = looks.isEmpty ? nil : looks
        site.date = Date()
        // A site kept only for its looks goes with the last one.
        DarkSeen.set(state.site, site.onlyLooks == true && site.looks == nil ? nil : site, in: scope)
    }

    /// `wanted`: dark pages are at work on the page (not the plain script): only then is its site learned dark or light.
    fileprivate static func received(_ state: State, wanted: Bool = true, from webView: WKWebView) {
        // Learned sites go into the scripts of pages loaded later in the same profile; not from a private window.
        // Each web view takes them as it next goes to a page (`installIfStale`): putting them into every open tab's
        // scripts at once held Zigzag up for seconds with many tabs open (#89).
        // This web view takes them at once, though: loading the same page again doesn't change its address, and it would
        // start darkened again, Dark Reader at work on a site that's dark on its own.
        // Not from a page whose look was chosen for it, or that the developer tools changed some other way: what it
        // shows then says nothing of the site as you'd find it.
        if wanted, !standsBack(for: webView), isUntouched(webView), learn(state, in: nativeScope(of: webView.configuration.websiteDataStore)) {
            install(in: webView)
        }
        // Left alone: record its own look for the next load (#250).
        if !wanted, !standsBack(for: webView), isUntouched(webView), let look = webView.appearance?.name {
            learnLook(state, look: look, in: nativeScope(of: webView.configuration.websiteDataStore))
        }
        if let tab = (webView as? BrowserWebView)?.owner { tab.darkPageChanged(state) }
        if state.looked, state.site == site(of: address(of: webView)) ?? "" { entries[ObjectIdentifier(webView)]?.drawnSite = state.site }
        applyLook(to: webView)
    }

    /// Hears the page script.
    private final class Messages: NSObject, WKScriptMessageHandler {
        static let shared = Messages()

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any], let webView = message.webView else { return }
            let state = State(darkened: body["darkened"] as? Bool ?? false, native: body["native"] as? Bool ?? false,
                              color: (body["color"] as? String).flatMap(DarkPages.color(hex:)), site: body["site"] as? String ?? "",
                              marker: (body["marker"] as? String).flatMap(DarkPages.marker(_:)), looked: body["looked"] as? Bool ?? true)
            DarkPages.received(state, wanted: body["wanted"] as? Bool ?? true, from: webView)
        }
    }

    // MARK: Fetching for Dark Reader

    /// Whether something Dark Reader can't fetch itself may be fetched for the page: public web only, never this Mac
    /// or its network, checked by the written address (any spelling) and every resolved address
    /// (`IconAddress.mayFetchForPage`). Rechecked on every redirect. `proxied`: through the profile's proxy. `secureDNS`:
    /// through Secure DNS's tunnel, which checks the resolved address itself.
    nonisolated static func fetchable(_ url: URL?, proxied: Bool = false, secureDNS: Bool = false) async -> Bool {
        guard let url else { return false }
        return await IconAddress.mayFetchForPage(url, proxied: proxied ? true : nil, secureDNS: secureDNS)
    }

    /// Allows a redirect only to where the fetch itself could go, and keeps the fetch's metrics: where it connected.
    nonisolated private final class FetchWatch: NSObject, URLSessionTaskDelegate, Sendable {
        let proxied: Bool, secureDNS: Bool
        private let collected = OSAllocatedUnfairLock<(metrics: URLSessionTaskMetrics?, waiting: CheckedContinuation<URLSessionTaskMetrics?, Never>?)>(initialState: (nil, nil))
        init(proxied: Bool, secureDNS: Bool) {
            self.proxied = proxied
            self.secureDNS = secureDNS
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            guard let url = request.url else { completionHandler(nil); return }
            let proxied = proxied, secureDNS = secureDNS
            Task { completionHandler(await DarkPages.fetchable(url, proxied: proxied, secureDNS: secureDNS) ? request : nil) }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
            let waiting = collected.withLock { state in
                state.metrics = metrics
                defer { state.waiting = nil }
                return state.waiting
            }
            waiting?.resume(returning: metrics)
        }

        /// The metrics once they've come, or nil after a few seconds without.
        func metrics() async -> URLSessionTaskMetrics? {
            await withCheckedContinuation { done in
                let ready = collected.withLock { state -> URLSessionTaskMetrics? in
                    if let metrics = state.metrics { return metrics }
                    state.waiting = done
                    return nil
                }
                if let ready { done.resume(returning: ready); return }
                Task {
                    try? await Task.sleep(for: .seconds(3))
                    let waiting = self.collected.withLock { state in
                        defer { state.waiting = nil }
                        return state.waiting
                    }
                    waiting?.resume(returning: nil)
                }
            }
        }
    }

    /// Whether a fetch connected only where it may: the name was checked before, but the connection resolves it
    /// again, so a name that answers with a public address and then a local one (DNS rebinding) is caught here.
    /// A proxy's connection is judged by the name alone, as the proxy resolves it; one read from cache was checked
    /// when it was fetched.
    nonisolated static func connectedPublicly(_ hops: [(address: String?, viaProxy: Bool, fromCache: Bool)]) -> Bool {
        !hops.isEmpty && hops.allSatisfy { hop in
            if hop.viaProxy || hop.fromCache { return true }
            guard let address = hop.address else { return false }
            return IconAddress.isPublicConnection(address)
        }
    }

    /// Only style sheets and pictures, which is all Dark Reader reads.
    nonisolated static func fetchableType(_ type: String) -> Bool {
        let type = type.lowercased()
        return type.contains("css") || type.hasPrefix("image/")
    }

    nonisolated static let maxFetchBytes = 5 * 1024 * 1024

    nonisolated private static func configuration(proxies: [ProxyConfiguration] = []) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 15
        configuration.httpMaximumConnectionsPerHost = 2
        configuration.proxyConfigurations = proxies
        return configuration
    }

    nonisolated private static let session = URLSession(configuration: configuration())

    /// A style sheet or image as type and base64, or nil if neither, too big or missing. `route`: the profile's own
    /// (`ProfileProxy.pageFetchRoute`), as its pages go. `@concurrent`: the address check may read the Mac's proxy
    /// settings, and the answer is encoded, both off the main thread.
    @concurrent nonisolated static func fetch(_ url: URL, route: PageFetchRoute = PageFetchRoute()) async -> [String: String]? {
        var request = URLRequest(url: url)
        request.setValue("text/css,image/*,*/*;q=0.1", forHTTPHeaderField: "Accept")
        let proxied = !route.proxies.isEmpty
        guard await fetchable(url, proxied: proxied, secureDNS: route.secureDNS) else { return nil }
        let session = proxied ? URLSession(configuration: configuration(proxies: route.proxies)) : session
        defer { if proxied { session.finishTasksAndInvalidate() } }
        let watch = FetchWatch(proxied: proxied, secureDNS: route.secureDNS)
        guard let (data, response) = try? await session.data(for: request, delegate: watch), let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode), data.count <= maxFetchBytes else { return nil }
        let type = http.value(forHTTPHeaderField: "Content-Type") ?? ""
        guard fetchableType(type) else { return nil }
        // A proxy (the profile's or the Mac's) resolves names itself; otherwise every hop must have reached a public address.
        if !proxied, !ProxyCheck.anyProxy(for: url) {
            guard let metrics = await watch.metrics(), connectedPublicly(metrics.transactionMetrics.map {
                ($0.remoteAddress, $0.isProxyConnection, $0.resourceFetchType == .localCache)
            }) else { return nil }
        }
        return ["type": type, "body": data.base64EncodedString()]
    }

    /// Fetches what a page's Dark Reader can't (from elsewhere, without CORS), without cookies. Never for a private
    /// window, whose pages ask nothing of the network they didn't ask themselves.
    private final class Fetches: NSObject, WKScriptMessageHandlerWithReply {
        static let shared = Fetches()

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
            guard let webView = message.webView, nativeScope(of: webView.configuration.websiteDataStore) != nil,
                  let href = message.body as? String, let url = URL(string: href) else { replyHandler(nil, nil); return }
            let route = ProfileProxy.pageFetchRoute(in: webView.configuration.websiteDataStore)
            Task {
                let got = await DarkPages.fetch(url, route: route)
                replyHandler(got, nil)
            }
        }
    }

    /// The largest SVG drawn for Dark Reader, and the largest side it's drawn at: it looks at a picture 32 pixels across.
    nonisolated static let maxImageBytes = 2 * 1024 * 1024
    nonisolated static let maxImageSide: CGFloat = 512

    /// An SVG picture, given as a data: URL, drawn as a PNG for Dark Reader to look at, with its own size in CSS
    /// pixels; nil if it isn't one. Where a page's policy won't let an image load a data: URL, its picture can't be
    /// looked at otherwise (#134). Drawn by the sandboxed picture helper: the page chose these bytes.
    nonisolated static func rasterize(_ dataURL: String, using pictures: SafePictures = .shared) async -> (width: Double, height: Double, png: String)? {
        guard dataURL.utf8.count <= maxImageBytes, dataURL.lowercased().hasPrefix("data:image/svg+xml"),
              let data = SafePictures.bytes(ofDataURL: dataURL, limit: maxImageBytes), PictureFormat.sniff(data) == .svg,
              let picture = await pictures.decode(data, maxSide: Int(maxImageSide)), picture.isVector else { return nil }
        // Drawn to fill the most it may; Dark Reader needs no more than the picture's own size.
        let scale = min(1, maxImageSide / max(picture.size.width, picture.size.height))
        let width = max(1, Int((picture.size.width * scale).rounded())), height = max(1, Int((picture.size.height * scale).rounded()))
        var image = picture.image
        if width < image.width || height < image.height, let space = CGColorSpace(name: CGColorSpace.sRGB),
           let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            image = context.makeImage() ?? image
        }
        guard let png = SafePictures.png(image) else { return nil }
        return (Double(picture.size.width), Double(picture.size.height), png.base64EncodedString())
    }

    /// Draws SVG pictures for a page's Dark Reader (`rasterize`), off the main thread.
    private final class Images: NSObject, WKScriptMessageHandlerWithReply {
        static let shared = Images()

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
            guard let url = message.body as? String else { replyHandler(nil, nil); return }
            Task.detached(priority: .utility) {
                let drawn = await DarkPages.rasterize(url)
                await MainActor.run { replyHandler(drawn.map { ["width": $0.width, "height": $0.height, "png": $0.png] }, nil) }
            }
        }
    }

    /// The marks a dark look is known by, as dark-pages.js reads them off the page's root.
    static let markerAttributes = ["data-color-mode", "data-theme", "data-bs-theme", "data-mode", "data-color-scheme", "data-mantine-color-scheme"]
    static let markerClasses = ["dark", "dark-mode", "theme-dark", "dark-theme"]

    /// A mark a page said its dark look set, if it's one of those (else nil: not kept); "" for none.
    static func marker(_ said: String) -> String? {
        if said.isEmpty { return "" }
        if said.hasPrefix("class:"), markerClasses.contains(String(said.dropFirst(6))) { return said }
        if said.hasPrefix("attr:") {
            let parts = said.dropFirst(5).split(separator: "=", maxSplits: 1).map(String.init)
            if parts.count == 2, markerAttributes.contains(parts[0]), parts[1] == "dark" { return said }
        }
        return nil
    }

    static func color(hex: String) -> NSColor? {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        return NSColor(srgbRed: CGFloat((value >> 16) & 0xff) / 255, green: CGFloat((value >> 8) & 0xff) / 255,
                       blue: CGFloat(value & 0xff) / 255, alpha: 1)
    }
}
