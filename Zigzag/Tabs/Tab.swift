import AppKit
import WebKit

/// What Back does in a tab: move through its history, go back to its opener, or close the docked Mini showing it.
enum BackAction: Equatable {
    case history, returnToOpener, closeMini, none
}

/// What a tab asks of the window that shows it.
protocol TabHost: AnyObject {
    var hostWindow: NSWindow? { get }
    func tab(_ tab: Tab, openURL url: URL, disposition: OpenDisposition, by sender: Tab.LoadSender)
    /// Offers a shift-click to the host's in-page Mini. False falls back to the standalone Mini.
    @discardableResult
    func tab(_ tab: Tab, openInPageMini url: URL, configuration: WKWebViewConfiguration?, by sender: Tab.LoadSender) -> Bool
    func tab(_ tab: Tab, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, features: WKWindowFeatures) -> WKWebView?
    func tabDidRequestClose(_ tab: Tab)
    /// Its page is closed: what was asked of it, like Reader's article still being read, is dropped.
    func tabDidClose(_ tab: Tab)
    /// Back from a tab a link opened, with no page before this one in it.
    func tabWantsToReturnToOpener(_ tab: Tab)
    /// What Back does in `tab`, decided once here for every button, menu item and swipe.
    func tabBackAction(_ tab: Tab) -> BackAction
    /// Back was asked to close a docked Mini that is at the root of its history.
    func tabWantsToCloseOnBack(_ tab: Tab)
    func tab(_ tab: Tab, hoveringLink url: URL?)
    /// Its floating video's Return button: bring it on screen, so the video can go back into the page.
    func tabWantsToBeShown(_ tab: Tab)
    /// Swiped back or forward in its page: in a split, that page becomes the one you're in, as a click on it would.
    func tabWantsFocus(_ tab: Tab)
    /// True when a route (#286) opened the link in another space. Only browser windows route.
    func tab(_ tab: Tab, routesLink url: URL, arrival: SiteRoutes.Arrival, inBackground: Bool, by sender: Tab.LoadSender) -> Bool
    /// Its page went in or out of full screen in the window (#462).
    func tab(_ tab: Tab, pageFullScreenChanged on: Bool)
    /// The expand button over a page-filled page: the one explicit hand-off to WebKit's own full screen.
    func tabDidAskToExpandFullScreen(_ tab: Tab)
    /// No one there to answer its pages (AI apps' window): prompts get the quiet answer.
    var isUnattended: Bool { get }
    /// Its window is kept unseen, so its selected tab may sleep.
    var isOutOfSight: Bool { get }
}

extension TabHost {
    func tabWantsFocus(_ tab: Tab) {}
    func tabDidClose(_ tab: Tab) {}
    func tabBackAction(_ tab: Tab) -> BackAction {
        if tab.canGoBack || tab.webView?.canGoBack == true { return .history }
        return tab.returnsToOpener ? .returnToOpener : .none
    }
    func tabWantsToCloseOnBack(_ tab: Tab) {}
    func tab(_ tab: Tab, openInPageMini url: URL, configuration: WKWebViewConfiguration?, by sender: Tab.LoadSender) -> Bool { false }
    func tab(_ tab: Tab, routesLink url: URL, arrival: SiteRoutes.Arrival, inBackground: Bool, by sender: Tab.LoadSender) -> Bool { false }
    /// No space of the window's own for the page here (a web app, Zigzag Mini): The Whole Screen is WebKit's, as before.
    func tab(_ tab: Tab, pageFullScreenChanged on: Bool) {
        if on, !tab.profile.isHeadless, PageFullScreen.fills(for: tab.url) == .screen { PageFullScreen.handToWebKit(tab) }
    }
    func tabDidAskToExpandFullScreen(_ tab: Tab) { PageFullScreen.expand(tab) }
    /// Loads an address with no sender: page links and every caller except a rule.
    func tab(_ tab: Tab, openURL url: URL, disposition: OpenDisposition) {
        self.tab(tab, openURL: url, disposition: disposition, by: .page)
    }
    var isUnattended: Bool { false }
    var isOutOfSight: Bool { false }
}

enum OpenDisposition {
    case currentTab
    case foregroundTab
    case backgroundTab
    /// Zigzag Mini over the window (⇧-click, Open Link in Zigzag Mini).
    case mini
    case newWindow
    case privateWindow
}

/// One page in the browser. The tab owns its web view and the holder it sits in; views only borrow the holder to display.
/// A tab can be suspended (web view released, state kept) and restored without the user noticing.
final class Tab: NSObject {
    enum Change {
        case title, url, favicon, loading, progress, navigation, audio, themeColor, activity, snapshot, webView, capture, reader, language, document
        /// You renamed it (it also sends `.title`).
        case renamed
        /// Its PDF or Quick Look viewer came or went.
        case pdf
        /// Settings came or went over its page.
        case settings
        /// Dark pages began or stopped drawing its page dark (`darkPage`).
        case darkPage
        /// Its developer side changed: it became or stopped being a development tab (`isDevelopment`), or what you
        /// chose for it with the developer tools did (`developer`).
        case developer
        /// The count of its page's errors changed (`pageErrorCount`).
        case pageErrors
    }

    let id: UUID
    /// The space it's in. Changed only through `setSpace`, the one place that can see a tab change profile.
    private(set) var spaceID: UUID
    /// Set when this tab is the live page behind a bookmark. Such tabs live in the bookmark row, not the tab list.
    /// A favorite's page belongs in the favorite's profile, which is known only once this is.
    var bookmarkID: UUID? {
        didSet {
            guard bookmarkID != oldValue else { return }
            if isFavorite { settleProfile() }
            refreshChosenIcon()
            if (oldValue == nil) != (bookmarkID == nil) { ExtensionCenter.tabPinned(self) }
        }
    }
    /// The pin or favorite its page was open in when that left the library, with the split it was in then: if the pin
    /// comes back, its page goes back in it (`TabManager.libraryDidChange`). Nil once the tab is moved, nested, grouped
    /// or put in a split.
    var formerPin: (id: UUID, split: [UUID]?)?
    /// Set when this tab is the live page behind a favorite tile.
    var isFavorite = false { didSet { if isFavorite != oldValue { settleProfile() } } }
    /// Opened by an AI app while you give them tabs (#607), or by a page on the AI Apps profile: its page stays in that
    /// profile, whatever space it's in, so it's signed in to nothing of yours.
    var keepsToAIApps = false { didSet { if keepsToAIApps != oldValue { settleProfile() } } }
    /// The tab this one sits under in the list (nested tabs); nil at the top level. Pinned pages and favorites never
    /// have one. TabManager keeps it right (see TabTree).
    var parentID: UUID? { didSet { if parentID != nil { formerPin = nil } } }
    /// The tabs under this one are folded away in the sidebar.
    var isCollapsed = false
    /// Its tab group (#209), or nil. Pinned tabs and favorites never have one; TabManager maintains it (see TabGroups).
    var groupID: UUID? { didSet { if groupID != nil { formerPin = nil } } }

    private(set) var url: URL? {
        didSet {
            refreshDevelopment()
            if writtenPage != nil, let url, url.scheme != "about" { writtenPage = nil }
            // A new site may have its own icon (`SiteIcons`).
            if SiteIcons.site(of: url) != SiteIcons.site(of: oldValue) { refreshChosenIcon() }
        }
    }
    /// A page Zigzag wrote itself (View Source): there's nowhere to load it from again, so it stays with the tab until
    /// the tab goes to a real address. Never saved.
    var writtenPage: String?
    private(set) var title: String
    private(set) var favicon: NSImage?
    private(set) var themeColor: NSColor?
    /// What dark pages found on the page (`DarkPages`): whether Zigzag draws it dark, whether it's dark on its own,
    /// and its color as drawn. Nil until a page has been looked at; a page left alone (dark pages off there, a picture
    /// opened on its own) says it isn't darkened.
    private(set) var darkPage: DarkPages.State?
    /// The page's own color, for what's drawn in it around the page: its card's ground and the bar above it. Its
    /// background (a site's theme color can be its header's, and stay light on a page that turned dark), else its
    /// theme color. None with no page, or under what covers it with a color of its own (Settings, a PDF's light
    /// pages); a PDF's dark pages give the dark around them.
    var pageColor: NSColor? {
        if let pdfViewer, quickLookViewer == nil, settingsView == nil { return pdfViewer.darkGround }
        guard let webView, pdfViewer == nil, quickLookViewer == nil, settingsView == nil else { return nil }
        // The card's own ground is in the page's place: no page color for the card or the bar above it (#1029).
        if showsSpaceSurface { return nil }
        return colorOfPage(in: webView)
    }
    private func colorOfPage(in webView: WKWebView) -> NSColor? {
        // Woken into a new web view, the page keeps the color it had until it arrives there.
        if !pageArrived, let lastPageColor { return lastPageColor }
        return Self.pageColor(dark: darkPage, under: webView.underPageBackgroundColor, theme: themeColor)
    }
    /// `pageColor` as it was when the page was last pictured or its web view went (the tab slept).
    private(set) var lastPageColor: NSColor?
    /// A page has arrived in the web view the tab has now.
    private var pageArrived = false
    /// What's under a web view with no page in it yet.
    private static var blankGround: NSColor?
    /// Nothing says the page's color yet: none of it has drawn in this web view, it left no color before, and what's
    /// under it is WebKit's own blank, not a dark its site is known by (`DarkPages.applyLook`).
    var pageColorIsUnknown: Bool {
        guard let webView, !hasDrawnPage, lastPageColor == nil, darkPage?.color == nil, themeColor == nil else { return false }
        return webView.underPageBackgroundColor.usingColorSpace(.sRGB) == Self.blankGround?.usingColorSpace(.sRGB)
    }
    /// What `pageColor` is the moment the tab's page is shown: asleep, the color it had, else a web view's with no
    /// page yet. A space swipe draws a page not on screen in it.
    var restingPageColor: NSColor? {
        if let webView, comesUnderPicture { return colorOfPage(in: webView) }
        if webView != nil || pdfViewer != nil || quickLookViewer != nil || settingsView != nil { return pageColor }
        if comesOnSurface { return nil }
        return lastPageColor ?? Self.pageColor(dark: darkPage, under: Self.blankGround, theme: themeColor)
    }

    /// The rule for `pageColor`. A page drawn dark, by Zigzag or on its own, is the dark the page script saw (#134): a
    /// dark site can keep a white theme color for its header, and WebKit's own background under it can be white too,
    /// which painted the bar white over a dark page. That holds with dark pages off too, where the page script only
    /// looks. A dark page whose script found no dark of its own to give (all of it light at the top) gives none.
    /// Darkened, it's never light: a light color then is from before Dark Reader reached it (#250). Otherwise the
    /// background under the page, else the theme color.
    static func pageColor(dark: DarkPages.State?, under: NSColor?, theme: NSColor?) -> NSColor? {
        if let dark, dark.darkened, dark.color.map(DarkPages.isDark) != true { return DarkPages.background(black: DarkPages.pureBlack) }
        if let dark, let color = dark.color, dark.darkened || (dark.native && DarkPages.isDark(color)) { return color }
        return under ?? theme
    }
    private(set) var isLoading = false
    /// A new page is on its way in (a link followed, an address typed): the one showing is about to go. Until it
    /// arrives (`didCommit`) or never does.
    private(set) var isLeavingPage = false
    private(set) var progress: Double = 0
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    private(set) var isClosed = false
    /// How many main-frame documents have arrived here, at the same address or another: what was asked of one page
    /// knows another is here now (Reader, #850).
    private(set) var documentCommits = 0
    /// A PDF shows in Zigzag's own viewer, over WebKit's; nil for any other page.
    private(set) var pdfViewer: PDFViewerView?
    /// An Office or Apple document shows in Quick Look, over a blank page of Zigzag's; nil for any other page.
    private(set) var quickLookViewer: QuickLookViewerView?
    /// Each document's zoom in this tab, so Back and Forward show it as it was left.
    fileprivate var documentZooms: [URL: CGFloat] = [:]
    /// The bar over a Markdown, text, code, JSON or CSV file's page; nil for any other page.
    private(set) var fileHeader: FileHeaderView?
    /// What a file's bar takes of the page's top: a viewed file's, a document's or a PDF's on your Mac.
    var fileBarHeight: CGFloat { fileHeader != nil || quickLookViewer != nil ? FileHeaderView.height : pdfViewer?.headerHeight ?? 0 }
    /// The page is a PDF, in either viewer: saved as itself, not as a web archive.
    private(set) var showsPDF = false
    /// The viewer's fetch, cancelled when the viewer goes.
    private var pdfTask: Task<Void, Never>?
    /// Which viewer the file header was made for: the same file can open as text or as Markdown.
    fileprivate var fileHeaderKind: FilePage.Kind?
    /// Files the text, Markdown, JSON or CSV viewer couldn't fetch or read: they open as they would without it.
    private var fileViewerFailures: Set<URL> = []
    /// PDFs ours couldn't open on this page (a failed fetch, a password): WebKit's viewer stays for them, rather
    /// than ours trying again and flashing its blank over it.
    private var pdfFailed: Set<URL> = []
    /// The main frame's last navigation: anything but Back or Forward builds the viewer again, even for the same
    /// address (Reload).
    private var pdfFreshLoad = false
    /// The last navigation WebKit asked about went to its address anew, not by Reload, Back or Forward: a PDF opens on
    /// the page its link names.
    private var pdfNewVisit = false
    /// Whether that navigation asks by GET.
    private var loadIsGet = true
    /// Whether the page here was asked for by GET: a form's reply, sent by POST, is never fetched a second time, so
    /// WebKit's viewer shows it.
    private var pageIsGet = true
    /// The main frame's last response was a PDF, at this address: known before the page can be asked.
    private var pdfResponseURL: URL?
    /// What servers named this tab's PDFs (`Content-Disposition`), by address: Back brings one back with no response.
    private var pdfNames: [URL: String] = [:]
    /// The PDF is over Zigzag's viewer limit: WebKit's viewer shows it and its bytes are never copied or refetched.
    private var pdfResponseTooLarge = false
    /// Settings, over the page while the tab is at zigzag://settings; nil for any other page.
    private(set) var settingsView: SettingsView?
    /// Reader's web view while it covers the page; snapshots use it.
    weak var readerWebView: WKWebView? { didSet { changed.send(.reader) } }
    /// The profile Settings was asked to show before this tab had its page: shown once it has.
    private var settingsProfileAsked: UUID?
    /// The extension Settings was asked to open before this tab had its page: opened once it has.
    private var settingsExtensionAsked: String?
    private(set) var isPlayingAudio = false {
        // Heard until now, so it wasn't left alone (#1057).
        didSet { if oldValue, !isPlayingAudio { lastSeen = TabSleep.uptime } }
    }
    private(set) var isMuted = false
    private(set) var hasLoadedOnce = false
    private(set) var snapshot: NSImage? {
        didSet {
            readySnapshot = nil
            pictured = nil
            pictureTurn += 1
            snapshotIsDark = snapshot == nil ? nil : webView?.effectiveAppearance.isDark
            pictureIsOfError = false
            sharpCopy = .none
            // Its card in the tab overview gets the new picture ready ahead of the next open.
            // The same picture compressed (`packPicture`) isn't drawn again for it.
            if snapshot !== packedSnapshot { ReadyPictures.renew(snapshot, replacing: oldValue, in: webView?.window) }
            TabPictures.note(self)
        }
    }
    /// `snapshot` when it's kept compressed (read from disk, or packed by `TabPictures`), drawn only as it's shown.
    private weak var packedSnapshot: NSImage?
    /// Whether the app was dark when the snapshot was taken; nil when unknown (read from disk). A mismatch makes it
    /// stale.
    private(set) var snapshotIsDark: Bool?
    /// The full-size copy of `snapshot`, kept compressed for a page wider than a picture is taken: what a woken page
    /// shows (`wakeSharpPicture`). In its own file on disk, in memory only for a private tab.
    /// `asKept`: `snapshot` came from disk, and its file says whether there's one.
    private enum SharpCopy { case none, asKept, onDisk(stamp: String), inMemory(Data) }
    private var sharpCopy = SharpCopy.none
    /// The picture is of Zigzag's error page, see-through as it lies on its card's ground.
    private var pictureIsOfError = false
    /// `snapshot` as a bitmap drawn off the main thread, ready to show at once (a swipe back to this tab); nil until
    /// it's made.
    private(set) var readySnapshot: CGImage? {
        didSet { if readySnapshot != nil { TabPictures.note(self) } }
    }
    /// The file's bar over the page (`fileHeader`) as it was when the page was last pictured, for a space swipe.
    private(set) var fileBarPicture: CGImage?
    /// `FileHeaderView.look` when `fileBarPicture` was drawn.
    private var fileBarLook: String?
    /// Counts new pictures, so a picture still being drawn when a newer one came is dropped.
    private var pictureTurn = 0
    /// Where and when `readySnapshot` was taken, for a tab switch to show it (`PageHolder.cover`).
    private(set) var pictured: (url: URL?, at: Date)?
    /// Pictures asked of WebKit and not back yet.
    private var picturesAsked = 0
    /// A picture of the page is on its way.
    var isTakingPicture: Bool { picturesAsked > 0 }
    var lastActivated: Date { didSet { lastSeen = TabSleep.uptimeOn(lastActivated) } }
    /// When you last saw or heard it, by `TabSleep.uptime`: its time to sleep counts from here, the Mac's own sleep left
    /// out.
    var lastSeen: TimeInterval
    let createdAt: Date
    /// True for a tab opened by a search from the command bar, until the user leaves the results page.
    var isSearchTab = false
    /// A site installed as an app (`WebAppWindowController`): a link you click to another site goes to the browser.
    var keepsSite = false
    /// True while the page lives outside a tab list (Zigzag Mini, an installed app).
    var isOutsideTabList = false
    /// The last ⇧ or ⌥ link click the page kept, for its own navigation right after (#322).
    var followedClick: (url: URL, activation: LinkActivation, at: Date)?
    /// Set for tabs in a private window: their own throwaway storage, and nothing remembered.
    var privateStore: WKWebsiteDataStore? {
        didSet {
            guard privateStore !== oldValue else { return }
            autoDiscardable = true
            refreshChosenIcon()
        }
    }
    var isPrivate: Bool { privateStore != nil }

    /// What makes a fresh start count as used (#433): a page in an everyday browser window, not a private window,
    /// Zigzag Mini, or one of Zigzag's own pages such as Settings.
    static func countsAsBrowsingForSession(isPrivate: Bool, isInBrowserWindow: Bool, url: URL?) -> Bool {
        !isPrivate && isInBrowserWindow && !HistoryPage.isInternal(url)
    }

    /// Open tabs from another Mac (#595): a page not running here goes where it went there, and loads there when it's
    /// shown; one renamed there takes its name.
    func moveUnloaded(to url: URL, title: String) {
        guard webView == nil, !isClosed, url != self.url || title != self.title else { return }
        if url != self.url {
            let iconStays = Self.keepsIcon(from: self.url, to: url) && !showsErrorPage
            pendingInteractionState = nil
            self.url = url
            followHistory(of: nil)
            if !iconStays {
                favicon = FaviconStore.shared.cachedIcon(for: url)
                iconSource = nil
                changed.send(.favicon)
            }
            // Its picture is of the page before.
            if snapshot != nil {
                snapshot = nil
                SnapshotStore.remove(id)
                changed.send(.snapshot)
            }
            changed.send(.url)
        }
        if title != self.title {
            self.title = title
            changed.send(.title)
        }
    }

    /// Moves it to another space. On another profile, its page moves with it.
    func setSpace(_ id: UUID) {
        spaceID = id
        settleProfile()
    }

    /// Makes sure its page is in its space's profile, rebuilding it there if the space changed profile or the tab
    /// changed space. A private tab's page is in its window's own store, whatever the space.
    func settleProfile() {
        // A private page stays in its window's store; what it's offered (saved logins) is still its space's profile's.
        guard !isPrivate else { profile = Profiles.shared.profile(forSpace: spaceID); return }
        let wanted = homeProfile
        if wanted !== profile { rehome(to: wanted) }
    }

    /// The profile its page belongs in: its space's, or for a favorite, the profile the favorite is kept in,
    /// whichever of that profile's spaces it was last opened from.
    var homeProfile: Profile {
        if keepsToAIApps { return Self.aiAppsProfile }
        let favorite = isFavorite ? bookmarkID.flatMap { Library.shared.isFavorite($0) ? $0 : nil } : nil
        return Profiles.shared.profile(Library.shared.directory.profileID(ofPageIn: spaceID, favorite: favorite))
    }

    private static var aiAppsProfile: Profile {
        Profiles.shared.profile(Library.shared.profileID(ofSpace: Library.shared.headlessSpace().id))
    }

    /// Rebuilds the page in another profile: that profile's sign-ins and extensions, the same back and forward
    /// list. What the page held that wasn't saved (a form half filled in) is lost, as on a reload.
    private func rehome(to new: Profile) {
        let wasLive = webView != nil
        // The profile it leaves hears it close, whether or not its extensions were ever told it opened: they may
        // know it from having listed it.
        if #available(macOS 15.4, *) { ExtensionCenter.tabClosed(self) }
        if let webView {
            pendingInteractionState = webView.interactionState as? Data
            webView.pauseAllMediaPlayback(completionHandler: nil)
            tearDown(webView)
        }
        // A configuration WebKit handed over belongs to the profile of the page that asked for it.
        pendingConfiguration = nil
        // Nor does its sessionStorage go along to the other profile's sign-ins.
        pageState = pageState?.withoutSession
        profile = new
        // An installed app's page is in no window extensions know, so it's no tab to them.
        if #available(macOS 15.4, *), !isPrivate, !keepsSite {
            ExtensionCenter.tabOpened(self)
            if (host as? BrowserWindowController)?.tabManager.selectedTab === self { ExtensionCenter.tabActivated(self, previous: nil) }
        }
        if wasLive { ensureWebView() }
        changed.send(.webView)
    }

    /// The profile its page is made in: its space's. `settleProfile` moves the page when the two come apart.
    private(set) var profile: Profile {
        didSet { if oldValue !== profile { autoDiscardable = true } }
    }
    /// An extension can keep this tab out of automatic sleep until it closes or leaves the profile.
    var autoDiscardable = true
    /// The profile a link it sends to a browser window opens on. A private page's stay in its window, and AI apps' open
    /// as yours.
    var linkProfile: Profile? { isPrivate || keepsToAIApps ? nil : profile }
    /// The extensions that have been told this tab is open (ExtensionCenter).
    weak var toldTo: ExtensionHost?
    /// Its profile's extensions. In a private tab, only those allowed in private windows run (ExtensionHost).
    @available(macOS 15.4, *)
    var extensionHost: ExtensionHost? { profile.extensions }
    /// In a call, sharing your screen, in Picture in Picture or the mini player, waiting on a pop-up it opened, or used
    /// by an AI app: never slept or archived.
    var isInUse: Bool {
        if (isInMiniPlayer && !isCheckingForVideo) || AgentControl.shared.isUsing(id) { return true }
        guard let webView else { return false }
        return webView.cameraCaptureState != .none || webView.microphoneCaptureState != .none || webView.isPictureInPictureActive
            || webView.isSharingScreen || PopupWindowController.isOpener(self)
    }
    /// Its video is playing in the window's mini player, its page with it, or its page is kept in the window for its sound.
    var isInMiniPlayer = false {
        didSet {
            guard isInMiniPlayer != oldValue else { return }
            DebugRecording.record(isInMiniPlayer ? .miniPlayerEntered : .miniPlayerExited, site: url?.host(), isPrivate: isPrivate)
        }
    }
    /// `isInMiniPlayer`, but only for its sound: no card or minimized video has it.
    var isKeptForSound = false
    /// The mini player holds the page while checking a recent click. That alone shouldn't keep it out of Clear.
    var isCheckingForVideo = false
    /// Its page fills the page's area with something in full screen (PageFullScreen): The Page with the chrome, or
    /// The Whole Screen with the browser in its own space. Esc in the window leaves it.
    var isInPageFullScreen = false {
        didSet {
            guard isInPageFullScreen != oldValue else { return }
            pageHolder?.onExpand = { [weak self] in
                guard let self else { return }
                self.host?.tabDidAskToExpandFullScreen(self)
            }
            pageHolder?.showsExpand = isInPageFullScreen && !profile.isHeadless
            DebugRecording.record(isInPageFullScreen ? .pageFullScreenEntered : .pageFullScreenExited,
                                 site: url?.host(), isPrivate: isPrivate)
            host?.tab(self, pageFullScreenChanged: isInPageFullScreen)
        }
    }
    /// What you answered the page's questions (camera, location, notifications) while it's open: asked again once
    /// it loads another page or reloads, as a site set to Ask is.
    var permissionAnswers = PagePermissionAnswers()
    /// Per-tab WebRTC choice by origin, for private windows; never saved (`WebRTCProtection`).
    var webRTCHere: [String: Bool] = [:]
    /// The answer key each device was granted under ("camera", "microphone"): the page's origin, or an embedded
    /// frame's (`SitePermissions.answerKey`), so the capture menu keeps the answer for whoever is capturing.
    var captureKeys: [String: String] = [:]
    /// Per-tab JavaScript choice by site, for private windows; never saved (`SiteJavaScript`).
    var javaScriptHere: [String: Bool] = [:]
    /// From a site you've let send notifications: kept awake and out of the archive, so they keep coming.
    var notifiesUser: Bool {
        guard !WebNotifications.alwaysDenies(self), let origin = SiteOrigin.of(url) else { return false }
        return SitePermissions.notifications(origin: origin, profile: profile.id) == true
    }
    /// The tab that opened this one, so closing it can return there.
    weak var opener: Tab? { didSet { opener?.openedHere.add(self) } }
    /// Tabs opened from this one: when it closes, their Back stops offering to return here.
    private let openedHere = NSHashTable<Tab>.weakObjects()
    /// Opened from a link, with nothing earlier in this tab: Back closes it and goes back to the page that opened
    /// it, as Safari and Chrome do.
    var returnsToOpener: Bool {
        guard !canGoBack, !isOutsideTabList, bookmarkID == nil, let opener, !opener.isClosed else { return false }
        // In another window the opener is no longer beside it (shared tabs still count, #162).
        return opener.spaceID == spaceID && (opener.host === host || (store != nil && opener.store === store))
    }
    /// What Back does in this tab now: history, its opener, closing its docked Mini, or nothing.
    var backAction: BackAction {
        guard let host else {
            if canGoBack || webView?.canGoBack == true { return .history }
            return returnsToOpener ? .returnToOpener : .none
        }
        return host.tabBackAction(self)
    }
    var canGoBackOrReturn: Bool { backAction != .none }

    /// The window that made it, or with shared tabs (#162) the one that last showed it. Links and extensions use it.
    weak var host: TabHost?
    /// Its `TabStore`: the window's, or the shared one.
    weak var store: TabStore?
    /// With shared tabs (#162): the window showing its page now or last.
    weak var shownBy: TabManager?

    // MARK: With no one there

    /// No one is there to answer what its page asks (`TabHost.isUnattended`).
    var isUnattended: Bool { host?.isUnattended ?? false }
    /// Where its prompts show; nil with no one there, so each is answered no.
    private var promptWindow: NSWindow? { isUnattended ? nil : host?.hostWindow }
    /// For its alerts, confirms and prompts: none while it's asked whether it may close, as it couldn't answer that.
    private var scriptWindow: NSWindow? { leaving.isAsking ? nil : promptWindow }

    /// Something a page asked with no one there, answered no for it.
    struct Unanswered: Equatable {
        enum Kind: String { case alert, confirm, prompt, filePicker = "file picker", print, signIn = "sign-in", certificate, app = "open an app", permission, leave = "leave page", resend = "send a form again" }
        let kind: Kind
        /// What the page said, in its own words, or what it asked for.
        var message = ""
        /// The page that asked, which the tab may have left by the time the app is told.
        var page = ""
    }

    /// The latest few things its page asked with no one there, for the AI app using it (`takeUnanswered`).
    private(set) var unanswered: [Unanswered] = []

    /// Kept only where no one was there: anywhere else the person was asked, or will be.
    func noteUnanswered(_ kind: Unanswered.Kind, _ message: String = "") {
        guard isUnattended else { return }
        unanswered.append(Unanswered(kind: kind, message: message, page: url?.absoluteString ?? ""))
        if unanswered.count > 5 { unanswered.removeFirst(unanswered.count - 5) }
    }

    func takeUnanswered() -> [Unanswered] {
        defer { unanswered = [] }
        return unanswered
    }
    /// When its page last stopped unexpectedly, to tell a one-off from a page that keeps stopping.
    private var crashes: [Date] = []
    private struct DeferredReload {
        var video: PageVideos.PlaybackPlace?
    }
    private var reloadWhenShown: DeferredReload?
    /// Why its page last stopped, until it has loaded again and that's been said.
    private var stoppedFor: PageStop?
    private var videoReload: (navigation: WKNavigation, place: PageVideos.PlaybackPlace)?
    /// Where you were on the page and what you'd typed, read as you left it; it stays while the tab is out of sight.
    /// A sleeping tab's also holds its page's sessionStorage, which is also kept for the next launch (`SavedSessionStorage`).
    private(set) var pageState: PageState? {
        didSet { if oldValue?.session != pageState?.session { SavedSessionStorage.changed() } }
    }
    /// When its page first said it held a file you picked, or one uploading: its tab stays awake from then for
    /// `TabSleep.chosenFileStay`, unless memory runs short (#877). By `TabSleep.uptime`.
    private(set) var chosenFileAt: TimeInterval?
    /// Whether its page holds a file you picked, as last read. A sleep would reload the page, lose the file and cut
    /// its upload short.
    var holdsChosenFile: Bool { TabSleep.holdsChosenFile(seenAt: chosenFileAt, now: TabSleep.uptime) }
    /// The script putting the woken page's sessionStorage back, until it has run on its origin or a page has loaded.
    private var sessionScript: WKUserScript?
    /// The origin `sessionScript` puts its sessionStorage back on.
    private var sessionScriptOrigin: String?
    /// The page is loading again after it slept or stopped: once it's here, `pageState` puts it back.
    private var restoresPageState: Bool { keptState != nil }
    /// What was kept for that page from before the document now in its web view, less what was read of that one since:
    /// a field that had your text there and is empty again is one you sent or cleared.
    private var keptState: PageState?
    /// Its history was just restored, so WebKit's cached copy of its page is loaded again once it commits.
    private enum RestoredPage { case waiting, reloads }
    private var restoredPage: RestoredPage?
    /// The web view whose history was restored: its pages aren't told of every Back and Forward (`RestoredRoutes`).
    private weak var restoredHistory: WKWebView?
    /// A route its page never drew is being loaded.
    private var loadsRestoredRoute = false
    /// The host whose certificate warning this tab last showed: the only one its "Visit anyway" link may trust.
    private var certificateWarningHost: String?
    /// The certificate that warning was about: the one "Visit anyway" trusts.
    private var certificateWarningCertificate: Data?
    /// The nonce written into that warning's "Visit anyway" link, new for each warning.
    private var certificateWarningNonce: String?
    let changed = Signal<Change>()

    /// The page uses a certificate trusted via "Visit anyway": shown as not secure while in use, even after the
    /// exception expires.
    var usesCertificateException: Bool { CertificateExceptions.isShowingException(in: webView) }

    #if DEBUG
    /// visitanyway: what the warning's "Visit anyway" does, for a test copy whose clicks don't reach the page. Only
    /// while this tab shows a warning that offers it, for that warning's certificate.
    func debugVisitAnyway() {
        guard let webView, let host = certificateWarningHost, certificateWarningNonce != nil, let url = webView.url,
              url.host()?.lowercased() == host,
              CertificateExceptions.allow(host, port: url.port ?? 443, certificate: certificateWarningCertificate,
                                          in: webView.configuration.websiteDataStore) else { return }
        certificateWarningHost = nil
        certificateWarningNonce = nil
        load(url)
    }
    #endif

    /// The page isn't secure: plain http, or a certificate let through on the warning page.
    var isNotSecure: Bool { url?.scheme?.lowercased() == "http" || usesCertificateException }

    private(set) var webView: BrowserWebView?
    /// Waiting on the page's answer to whether it may close (`askToLeave`).
    private let leaving = LeaveAsk()
    /// The handler a page's loopback calls come through, so its sockets can be ended when it leaves.
    private weak var localReceivers: LocalReceiverMessages?
    /// Whether this tab made its web view's configuration, so the loopback door's script and handler are its to change.
    /// A page WebKit opened for another shares its opener's, and is left alone.
    private var ownsPageScripts = false
    /// Where the web view sits, with the Web Inspector when it's docked (`PageHolder`): what shows the tab borrows this,
    /// never the web view alone. Made with the first web view and kept, so the next one appears in its place.
    private(set) var pageHolder: PageHolder?
    /// Back/forward history and scroll position kept while suspended or across launches.
    private var pendingInteractionState: Data?
    private var pendingConfiguration: WKWebViewConfiguration?
    private var observations: [NSKeyValueObservation] = []
    private var observingAudio = false
    /// What WebKit says of its sound, and what the tab shows of it (`isPlayingAudio`).
    private var sound = PageSound()
    private var captureSoundTokens: [SignalToken] = []
    /// All the page plays is its own camera or microphone (`CaptureSound`): no Now Playing card, and its video
    /// doesn't follow into the mini player.
    private(set) var playsOnlyItsCapture = false
    /// Gets a Now Playing card for its sound: it plays sound that isn't only its own capture.
    var soundsForNowPlaying: Bool { isPlayingAudio && !playsOnlyItsCapture }
    /// Capture alone has its own indicator. Always leave a muted tab's unmute button available.
    var showsSpeaker: Bool { isMuted || soundsForNowPlaying }
    private var soundWait: DispatchWorkItem?
    private let videosReported = Coalescer()

    init(id: UUID = UUID(), url: URL?, title: String? = nil, spaceID: UUID, configuration: WKWebViewConfiguration? = nil,
         interactionState: Data? = nil, lastActivated: Date = Date(), createdAt: Date = Date(), isMuted: Bool = false,
         keepsToAIApps: Bool = false) {
        self.id = id
        // A web view WebKit made for a page's new window shows no address until its first page arrives: the page
        // that opened it can write into it while a load that never finishes would name another site over it.
        self.url = configuration == nil ? url.map(Self.extensionPageAddress) : nil
        self.title = title ?? (SettingsPage.isSettings(self.url) ? String(localized: "Settings", comment: "The name of the tab showing Zigzag's Settings.") : self.url?.host() ?? String(localized: "New Tab", comment: "The name of a tab with no page yet."))
        self.spaceID = spaceID
        // A page WebKit made for another page's new window is in that page's profile, whatever space it lands in.
        let made = configuration.flatMap { Profiles.shared.profile(ofStore: $0.websiteDataStore) }
        let profile = made ?? (keepsToAIApps ? Self.aiAppsProfile : Profiles.shared.profile(forSpace: spaceID))
        self.profile = profile
        // One of AI Apps' pages in a space of yours stays on their profile, never moved into yours.
        self.keepsToAIApps = keepsToAIApps || (made?.isHeadless == true && !Library.shared.isAIAppsSpace(spaceID))
        // AI apps' tabs start muted, each page with them (`ensureWebView`).
        self.isMuted = isMuted || profile.isHeadless
        self.pendingConfiguration = configuration
        self.pendingInteractionState = interactionState
        self.lastActivated = lastActivated
        self.lastSeen = TabSleep.uptimeOn(lastActivated)
        self.createdAt = createdAt
        super.init()
        if let url = self.url { favicon = FaviconStore.shared.cachedIcon(for: url) }
        chosenIcon = SiteIcons.icon(for: self.url)
        isDevelopment = DeveloperTools.applies(to: self.url)
        snapshot = SnapshotStore.load(id)
        packedSnapshot = snapshot
        if snapshot != nil { sharpCopy = .asKept }
        if #available(macOS 15.4, *) {
            extensionToken = changed.observe { [weak self] change in
                guard let self else { return }
                ExtensionCenter.tabChanged(self, change)
            }
        }
    }

    private var extensionToken: SignalToken?

    /// Its page is running: a web view is there. Not while it sleeps, nor for a tab restored after a relaunch until
    /// it's shown or something loads it. What every place that draws a tab tells "not running" from (#205).
    var isLoaded: Bool { webView != nil }
    var isSuspended: Bool { !isLoaded }
    /// Came back with the session after a relaunch and hasn't loaded since: its hover card says so, rather than
    /// that it was put to sleep.
    var isRestored = false
    /// Its page came back on its own (`TabSleep.startsQuietly`): it starts no sound until you use it. Ends as that
    /// page arrives, or with a page you load.
    private(set) var startsQuietly = false
    /// Why its page isn't running, for its hover card or a favorite's tooltip; nil while it is. Only a tab put to
    /// sleep tells of memory it freed.
    var notLoadedNote: String? {
        guard !isLoaded else { return nil }
        if let asleepNote { return asleepNote }
        return isRestored
            ? String(localized: "Not loaded since Zigzag reopened. Loads when you click it.", comment: "Under a tab's title in its hover card, or a favorite's tooltip: the tab came back after Zigzag was quit and opened again, and its page loads only once you click it.")
            : String(localized: "Not loaded yet. Loads when you click it.", comment: "Under a tab's title in its hover card, or a favorite's tooltip: the tab's page hasn't loaded yet and loads once you click it.")
    }
    /// Why it was put to sleep this run (not merely not loaded yet after a relaunch), nil awake: the sidebar marks it,
    /// so a tab never seems to have lost its page for no reason.
    private(set) var sleepCause: SleepMemory.Cause?
    var isAsleep: Bool { sleepCause != nil }
    /// About how much memory its page gave back as it slept (`SleepMemory.share`), for the hover card; nil awake.
    private(set) var freedMemory: UInt64?
    /// What the sidebar says of it while it sleeps, nil awake.
    var asleepNote: String? { sleepCause.map { SleepMemory.note($0, freed: freedMemory) } }
    /// A name you gave the tab (double-click to rename); it stays whatever the page calls itself.
    /// While a pinned page is first loading, where it ends up on its own (a site that redirects, like
    /// calendar.google.com) counts as the pinned page, so it's never "moved on" before you've done anything.
    var landingUntil: Date?
    var pinnedLanding: URL?
    /// Still on its way to where it ends up on its own.
    var isLanding: Bool { isLoading && landingUntil.map { Date() < $0 } ?? false }

    /// Pinned while loading: the final URL after redirects (e.g. en.wikipedia.org to its Main Page) also counts as the
    /// saved page, until the load ends plus the usual grace period.
    func settleLandingIfLoading() {
        guard isLoading else { return }
        landingUntil = .distantFuture
    }

    /// The status of the page's own response, while it's loading: what the refusal hint reads (#721).
    private var responseStatus: Int?

    /// The address whose refusal was already offered, so loading it again doesn't ask twice (#721).
    private var refusedFor: URL?

    /// The site's front page this load began at, and until when the page it lands on speaks for the site's icon:
    /// while it loads and a moment after, ended by anything you click or submit (#734).
    private var frontStart: URL?
    private var frontUntil: Date?
    /// When the front page's load began: a click or key in the page after it makes a route yours (`routeEndsLanding`).
    private var frontStartedAt: Date?

    /// Whether the page is where its site's front page landed (`FaviconStore.landedFromFront`).
    private func landedFromFront(_ page: URL) -> Bool {
        let saved = bookmarkID.flatMap { Library.shared.bookmark($0)?.url }
        return FaviconStore.landedFromFront(page: page, start: frontStart, startHolds: frontUntil.map { Date() < $0 } ?? false,
                                            saved: saved, landing: pinnedLanding)
    }

    /// Records the URL while a pinned page settles (`landingUntil`).
    private func noteLanding(_ url: URL?) {
        if let until = landingUntil, Date() < until, let url { pinnedLanding = url }
    }
    var customTitle: String? { didSet { if oldValue != customTitle { changed.send(.title); changed.send(.renamed) } } }
    /// An icon you gave the tab (an SF Symbol's name, or an emoji), drawn instead of its site's. The page of a pinned
    /// tab or a favorite shows that one's icon instead (`chosenIcon`).
    var customIcon: String? { didSet { if oldValue != customIcon { refreshChosenIcon() } } }
    /// The chosen icon, or the site's (`SiteIcons`); nil for the favicon. Posts `.favicon` on change.
    private(set) var chosenIcon: String?
    /// The link last under the pointer in its page and its text, as the hover script said: what Pin Link in the page's
    /// menu names the pin after (#326). Kept once the hover ends, as the press that opens the menu ends it.
    private(set) var lastHoveredLink: (url: URL, text: String)?

    /// A development tab (#141): Developer tools is on and the page it shows is on a site you develop
    /// (`DevelopmentSites`). The page it shows is the one last committed; before any, the address it's going to, so
    /// a new tab on its way to localhost and one restored asleep are told too. An address shown early, for a page
    /// that hasn't come, changes nothing: a sign-in that passes through another site doesn't flicker it.
    private(set) var isDevelopment = false

    /// Looks again at whether it's a development tab: its page changed, or Settings › Developer did.
    /// `settingsChanged`: the page is the one it was, so what it was told and allowed as it loaded (its user agent,
    /// its scripts) only follows once it loads again.
    func refreshDevelopment(settingsChanged: Bool = false) {
        let now = DeveloperTools.applies(to: committedURL ?? url)
        guard now != isDevelopment else { return }
        isDevelopment = now
        if !now { pageErrorCount = 0 }
        if let webView { PageErrors.counts(in: webView, now) }
        // Its choices come into effect with it, and are lifted with it.
        if !developer.isUnchanged { applyDeveloperState(); applyDeveloperStateToPage() }
        changed.send(.developer)
        if settingsChanged, developer.needsReload(from: DeveloperState()) { reloadForDeveloperChoices() }
    }

    /// Reloads for a developer tools change, unless `PageImages.defersReload` reloads once the rule is in. A sleeping
    /// tab stays asleep: it takes them as it wakes.
    private func reloadForDeveloperChoices() {
        guard let webView, !PageImages.defersReload(of: webView) else { return }
        reload()
    }

    /// The last size the page had with the developer tools, for Toggle Page Size to give it again.
    private(set) var developerLastSize: CGSize?

    /// What you chose for this tab with the developer tools (`DeveloperState`). Read through `developerInEffect`.
    var developer = DeveloperState() {
        didSet {
            guard developer != oldValue else { return }
            if let size = developer.size { developerLastSize = size }
            // A page's size is laid out by its window alone: dragging it leaves the page's look be.
            var resized = oldValue
            resized.size = developer.size
            if developer != resized {
                applyDeveloperState()
                applyDeveloperStateToPage()
            }
            // What a page is told and allowed as it loads shows once it has loaded again.
            if isDevelopment, developer.needsReload(from: oldValue) { reloadForDeveloperChoices() }
            changed.send(.developer)
            if developer.imagesOff != oldValue.imagesOff { shareImagesChoice() }
        }
    }

    /// Disable Images is shared with the tabs this one opened or was opened by (`PageImages`); they reload too.
    private func shareImagesChoice() {
        guard let webView else { return }
        for other in PageImages.sharing(with: webView) {
            guard let tab = (other as? BrowserWebView)?.owner, tab !== self, tab.developer.imagesOff != developer.imagesOff else { continue }
            tab.developer.imagesOff = developer.imagesOff
        }
    }

    /// A development tab's uncaught errors and failed promises since its page came, in every frame of it
    /// (`PageErrors`), for the count on the console's button. Nothing is counted on any other tab.
    private(set) var pageErrorCount = 0

    /// The page threw `count` more errors.
    func countPageErrors(_ count: Int) {
        guard isDevelopment, count > 0 else { return }
        pageErrorCount += count
        changed.send(.pageErrors)
    }

    /// A new page, or none: its errors went with the last one.
    private func forgetPageErrors() {
        guard pageErrorCount != 0 else { return }
        pageErrorCount = 0
        changed.send(.pageErrors)
    }

    /// Looks again at which chosen icon shows: after its own changes, it becomes or stops being a pinned page's or a
    /// favorite's, or the library changes (that page given an icon, or ⌘Z taking one back).
    func refreshChosenIcon() {
        let site = SiteIcons.icon(for: url ?? bookmarkID.flatMap { Library.shared.bookmark($0)?.url }, privateStore: privateStore)
        let icon = Self.chosenIcon(own: customIcon, bookmarkID: bookmarkID, site: site) { Library.shared.bookmark($0) }
        guard icon != chosenIcon else { return }
        chosenIcon = icon
        changed.send(.favicon)
    }

    /// A pinned tab or favorite uses its bookmark's icon; other tabs their own; else the site's icon.
    static func chosenIcon(own: String?, bookmarkID: UUID?, site: String? = nil, bookmark: (UUID) -> Bookmark?) -> String? {
        guard let bookmarkID else { return own ?? site }
        return bookmark(bookmarkID)?.icon ?? site
    }

    /// What stands for the tab wherever it's drawn (its row, a favorite's tile, the switcher, the command bar): the
    /// icon you chose, else its site's.
    var displayIcon: NSImage? { Self.displayIcon(chosen: chosenIcon, favicon: favicon) }

    static func displayIcon(chosen: String?, favicon: NSImage?) -> NSImage? { chosen.map(IconChoice.pageIcon) ?? favicon }

    /// The address it's kept at when pinned or made a favorite: its own, or an empty tab's.
    var keptURL: URL { url ?? Bookmark.emptyTab }

    var displayTitle: String {
        if let customTitle, !customTitle.isEmpty { return customTitle }
        // Zigzag's own pages go by their names wherever the chrome names them.
        if SettingsPage.isSettings(url) { return String(localized: "Settings", comment: "The name of the tab showing Zigzag's Settings.") }
        if HistoryPage.isHistory(url) { return String(localized: "History", comment: "The name of the tab showing Zigzag's History.") }
        if ArchivePage.isArchive(url) { return ArchivePage.title }
        if BookmarksPage.isBookmarks(url) { return BookmarksPage.title }
        if !title.isEmpty { return title }
        // A file on your Mac, or a PDF from the web, is called by its name: it has no title of its own.
        if let url, let name = HistoryStore.fileName(of: url) { return name }
        return url?.host() ?? String(localized: "New Tab", comment: "The name of a tab with no page yet.")
    }
    var isBlank: Bool { url == nil }
    /// The address you see and copy: a file's own, not its viewer's (Markdown, text, Quick Look, a folder's list).
    var shownURL: URL? { FilePages.source(of: url) ?? url }

    // MARK: Web view lifecycle

    #if DEBUG
    /// For tests: says it shows `url` without loading it.
    func debugShow(_ url: URL) { self.url = url }
    /// For tests: as if the page had given this icon.
    func debugUseFavicon(_ image: NSImage?) { favicon = image }
    /// For tests: as if the page had had nothing to show for `seconds`.
    func debugWaited(_ seconds: TimeInterval) { if unshownSince != nil { unshownSince = CACurrentMediaTime() - seconds } }
    /// For tests: as if the page were found to be in this language.
    func debugForeignLanguage(_ language: Locale.Language?) { foreignLanguage = language }
    /// For tests: as if read when you left it with text typed.
    func debugTyped() { if let url { pageState = PageState(url: url, scroll: .zero, hasTypedText: true) } }
    #endif

    /// Returns the live web view, creating or restoring it if needed. `initialSize`: the view's starting frame, so a
    /// section page can be laid out at its source viewport from the first request; `initialPageZoom` and
    /// `initialMagnification` give a section its fixed layout viewport and render scale before the first load.
    @discardableResult
    func ensureWebView(initialSize: CGSize? = nil, initialPageZoom: CGFloat = 1,
                       initialMagnification: CGFloat = 1) -> BrowserWebView {
        if let webView { return webView }
        let fromWebKit = pendingConfiguration != nil
        let quiet = TabSleep.startsQuietly(restored: isRestored, asleep: sleepCause != nil, openedByPage: fromWebKit)
        sleepCause = nil
        isRestored = false
        freedMemory = nil
        let extensionConfiguration = fromWebKit ? nil : Self.extensionConfiguration(for: url, in: profile)
        let configuration = pendingConfiguration ?? extensionConfiguration ?? WebKitSetup.makeConfiguration(for: profile)
        pendingConfiguration = nil
        // Otherwise a page's new window shares its opener's preferences (WebRTC, styles).
        if fromWebKit { WebKitSetup.separatePreferences(of: configuration) }
        PageLocation.attach(to: configuration)
        if extensionConfiguration != nil {
            configuration.applicationNameForUserAgent = WebKitSetup.applicationNameForUserAgent
            WebKitSetup.turnOffBackspaceNavigation(configuration.preferences)
            FeatureFlags.applyOwn(to: configuration.preferences)
        } else if !fromWebKit {
            WebKitSetup.configure(configuration, for: profile)
            WebNotifications.attach(to: configuration, alwaysDenies: WebNotifications.alwaysDenies(self), profile: profile.id)
            Passkeys.attach(to: configuration, isPrivate: privateStore != nil, profile: profile)
            HistoryPage.attach(to: configuration)
            WebRTCProtection.attach(to: configuration)
            // The data store is what makes the page private to WebKit: only extensions allowed in private windows reach it.
            if let privateStore {
                configuration.websiteDataStore = privateStore
                SiteCookiePolicy.detach(from: configuration.userContentController)
            }
        }
        // Extensions' user scripts (BridgeUserScripts), in a page WebKit opened for another too. Extensions' own
        // pages run none, and private pages only allowed extensions'.
        if #available(macOS 15.4, *), extensionConfiguration == nil,
           configuration.webExtensionController === profile.extensions.controller {
            profile.extensions.bridge.userScripts.attach(configuration.userContentController, isPrivate: privateStore != nil)
            // After the private store above: a private page gets OldTwitter's challenge call only when it may run there.
            profile.extensions.attachOldTwitterSolver(to: configuration, isPrivate: privateStore != nil)
        }
        // A page's own scripts may ask Zigzag to make a loopback call, when Settings and the site's switch both say
        // yes. An extension's own page has its bridge instead, and a private tab keeps WebKit's own networking.
        // The script goes only into an allowed page, so every other page keeps WebKit's own networking.
        ownsPageScripts = !fromWebKit
        if extensionConfiguration == nil {
            localReceivers = fromWebKit ? nil
                : LocalReceiverShim.attach(to: configuration, tab: self, origin: url.flatMap(SiteOrigin.of),
                                           isPrivate: isPrivate)
        }
        showsExtensionPage = extensionConfiguration != nil
        openedByPage = fromWebKit
        if Self.isExtensionPage(url) { ExtensionPageErrors.attach(to: configuration) }
        #if DEBUG
        if DebugBridge.mutesEverything {
            configuration.mediaTypesRequiringUserActionForPlayback = .all
            configuration.userContentController.addUserScript(WKUserScript(source: Self.elementMuting(true), injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .defaultClient))
        }
        // ZIGZAG_PAGE_PROBE=<file>: a script of your own put into each page as it starts, after Zigzag's, to watch
        // what a page does or stage what a site does in a test copy.
        if let probe = ProcessInfo.processInfo.environment["ZIGZAG_PAGE_PROBE"], let source = try? String(contentsOfFile: probe, encoding: .utf8) {
            configuration.userContentController.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page))
        }
        #endif

        let webView = BrowserWebView(frame: NSRect(origin: .zero, size: initialSize ?? Tokens.Metric.windowDefaultSize),
                                     configuration: configuration)
        webView.owner = self
        PageLocation.attach(toPoolOf: webView)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        // Back and forward by swiping is ours (SwipeNavigator): quicker than WebKit's sliding page.
        webView.allowsBackForwardNavigationGestures = false
        Self.observePaints(of: webView)
        hasDrawnPage = false
        pageArrived = false
        if Self.blankGround == nil { Self.blankGround = webView.underPageBackgroundColor }
        webView.bouncesSidewaysOnlyWhenWide()
        webView.allowsMagnification = true
        if initialPageZoom != 1 { webView.pageZoom = initialPageZoom }
        if initialMagnification != 1 { webView.setMagnification(initialMagnification, centeredAt: .zero) }
        webView.isInspectable = true
        Self.stopsAutomaticInsets(webView)
        if !watchesCover { Self.setWatchesCover(false, of: webView) }
        #if DEBUG
        if DebugBridge.mutesEverything { isMuted = webView.setPageAudioMuted(true) ?? true }
        #endif
        self.webView = webView
        showsErrorDocument = false
        // Unseen until its page has drawn: its card or the page's last picture stands in (#1029).
        pageShows = true
        hidePage(in: webView)
        PageHandlers.use(webView, owned: !fromWebKit && extensionConfiguration == nil)
        WebRTCProtection.apply(to: webView, for: url, in: self)
        if let pageHolder { pageHolder.hold(webView) } else { pageHolder = PageHolder(holding: webView) }
        observe(webView)
        DarkPages.attach(to: webView)
        PageFullScreen.attach(to: webView)
        PageImages.join(webView)
        // A page opened by another inherits its Disable Images (`shareImagesChoice`).
        if fromWebKit, !developer.imagesOff,
           PageImages.sharing(with: webView).contains(where: { ($0 as? BrowserWebView)?.owner?.developer.imagesOff == true }) {
            developer.imagesOff = true
        }
        // What you chose for this tab with the developer tools comes with a new web view, before its first page is
        // asked for: it's asked for as the browser chosen, and starts with the look chosen.
        if !developer.isUnchanged { applyDeveloperState() } else { applyUserAgent() }

        if let writtenPage {
            pendingInteractionState = nil
            webView.loadHTMLString(writtenPage, baseURL: nil)
        } else if Self.isExtensionPage(url), let url {
            // Extension pages always load fresh: their saved history state can come back as a blank page, and one
            // from an extension that's gone gets explained rather than restored.
            pendingInteractionState = nil
            loadOwn(url, in: webView)
        } else if let state = pendingInteractionState {
            restoredPage = .waiting
            keepsPlace = true
            putSessionBack(in: webView)
            restoreState(state, in: webView)
            pendingInteractionState = nil
            takeKeptPlace()
            keptState = pageState?.belongs(to: webView.url ?? url) == true ? pageState : nil
            // Interaction state restores history but may not start a load on its own.
            if webView.url == nil, let url { loadOwn(url, in: webView) }
        } else if let url, !fromWebKit {
            putSessionBack(in: webView)
            loadFirst(url, in: webView)
        }
        startsQuietly = quiet
        // A new web view starts with sound and playing; carry over what you'd set on the old one.
        if isMuted { setMuted(true) }
        // A development tab's pages are listened to for the count of their errors.
        if isDevelopment { PageErrors.counts(in: webView, true) }
        forgetPause()
        refreshSettingsPage()
        refreshQuickLook()
        refreshFileHeader()
        followHistory(of: webView)
        changed.send(.webView)
        return webView
    }

    /// Takes Back and Forward from the history there is now: a new web view that has none doesn't report it.
    private func followHistory(of webView: WKWebView?) {
        let back = webView?.canGoBack ?? false, forward = webView?.canGoForward ?? false
        guard back != canGoBack || forward != canGoForward else { return }
        canGoBack = back
        canGoForward = forward
        changed.send(.navigation)
    }

    /// What keeps its page awake when you'd put it to sleep (Suspend Page), as it keeps it from sleeping on its own.
    enum StaysAwake: Equatable {
        case sound, call, screenSharing, miniPlayer, pictureInPicture, typedText, chosenFile

        /// Said in the toast when it stays awake.
        var note: String {
            switch self {
            case .sound: String(localized: "Not put to sleep while it plays sound", comment: "Toast after Suspend Page in a tab's menu: the page stays awake because it's playing sound.")
            case .call: String(localized: "Not put to sleep while it uses the camera or microphone", comment: "Toast after Suspend Page in a tab's menu: the page stays awake because it's in a call.")
            case .screenSharing: String(localized: "Not put to sleep while it shares your screen", comment: "Toast after Suspend Page in a tab's menu: the page stays awake because it's sharing or recording your screen.")
            case .miniPlayer: String(localized: "Not put to sleep while it plays in the mini player", comment: "Toast after Suspend Page in a tab's menu: the page stays awake because its video plays in the window's mini player.")
            case .pictureInPicture: String(localized: "Not put to sleep while its video is in Picture in Picture", comment: "Toast after Suspend Page in a tab's menu: the page stays awake because its video floats in Picture in Picture.")
            case .typedText: String(localized: "Not put to sleep while it has text you typed", comment: "Toast after Suspend Page in a tab's menu: the page stays awake so what you typed into it isn't lost.")
            case .chosenFile: String(localized: "Not put to sleep while it has a file you picked", comment: "Toast after Suspend Page in a tab's menu: the page stays awake so the file you chose, perhaps uploading, isn't lost.")
            }
        }
    }

    /// Why it can't be put to sleep now, nil when it can. Text you typed is known only once the page is asked.
    var staysAwake: StaysAwake? {
        guard let webView else { return nil }
        if webView.cameraCaptureState != .none || webView.microphoneCaptureState != .none { return .call }
        if webView.isSharingScreen { return .screenSharing }
        if webView.isPictureInPictureActive { return .pictureInPicture }
        if isInMiniPlayer, !isKeptForSound { return .miniPlayer }
        if isPlayingAudio { return .sound }
        return nil
    }

    /// Playback or a call can start while the page answers or its snapshot is taken. Check again just before
    /// releasing it. Suspend Page can still put a paused tab kept only for its sound to sleep.
    private func canSuspend(chosen: Bool, because reason: String?, refused: ((StaysAwake) -> Void)?) -> Bool {
        guard chosen else {
            // A tab may have been protected while its page state or snapshot was being read.
            guard !isPlayingAudio, !isInUse else { return false }
            return autoDiscardable || reason == TabSleep.extensionReason || reason == EnergyWatch.sleepReason
        }
        guard let why = staysAwake else { return true }
        refused?(why)
        return false
    }

    /// Releases the web view but keeps everything needed to bring it back. Not while something you typed is in it.
    /// `because`: why, for Help › Report a Problem. `chosen`: you asked (Suspend Page): a page still loading sleeps
    /// too, and `refused` hears what kept it awake.
    func suspend(because reason: String? = nil, chosen: Bool = false, refused: ((StaysAwake) -> Void)? = nil) {
        suspend(because: reason, chosen: chosen, refused: refused, stillEligible: nil)
    }

    /// A batch can outlive its original selection. Check before asking the page and again after its snapshot.
    func suspend(because reason: String?, chosen: Bool, refused: ((StaysAwake) -> Void)?, stillEligible: ((Tab) -> Bool)?,
                 didSleep: ((Tab) -> Void)? = nil) {
        guard let webView, stillEligible?(self) != false, canSuspend(chosen: chosen, because: reason, refused: refused) else { return }
        sleepTicket += 1
        let ticket = sleepTicket
        readPageState(includingSession: true) { [weak self] state in
            self?.sleep(webView, ticket: ticket, state: state, because: reason, chosen: chosen, refused: refused, stillEligible: stillEligible, didSleep: didSleep)
        }
        // A page stuck in a loop (what EnergyWatch sleeps) never answers: what was read as you left it decides.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.answerWait(chosen: chosen, because: reason)) { [weak self] in
            MainActor.assumeIsolated {
                self?.sleep(webView, ticket: ticket, state: self?.pageState, because: reason, chosen: chosen, refused: refused, stillEligible: stillEligible, didSleep: didSleep)
            }
        }
    }

    /// How long `suspend` waits for the page's answer, which carries its sessionStorage (#502).
    static func answerWait(chosen: Bool, because reason: String?) -> TimeInterval {
        if chosen || reason == EnergyWatch.sleepReason || reason == TabSleep.extensionReason { return 2 }
        return reason == TabSleep.memoryReason ? 10 : 30
    }

    /// The asking for `suspend` still waiting, so whichever of the page's answer and the wait for it comes first decides.
    private var sleepTicket = 0

    /// Whether the page holds something a sleep would lose, asked as `suspend` asks: text you typed, or a file you
    /// picked, perhaps uploading. A page that doesn't answer in two seconds goes by what was read as you left it.
    func checkStaysAwake(_ completion: @escaping (StaysAwake?) -> Void) {
        let answer = Once { (state: PageState?) in
            completion(state?.hasTypedText == true ? .typedText : state?.hasChosenFile == true ? .chosenFile : nil)
        }
        readPageState { answer.call($0) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            MainActor.assumeIsolated { answer.call(self?.pageState) }
        }
    }

    /// Runs its closure the first time it's called only.
    private final class Once {
        private var body: ((PageState?) -> Void)?
        init(_ body: @escaping (PageState?) -> Void) { self.body = body }
        func call(_ state: PageState?) {
            let run = body
            body = nil
            run?(state)
        }
    }

    private func sleep(_ webView: BrowserWebView, ticket: Int, state: PageState?, because reason: String?, chosen: Bool,
                       refused: ((StaysAwake) -> Void)?, stillEligible: ((Tab) -> Bool)?, didSleep: ((Tab) -> Void)?) {
        guard sleepTicket == ticket, self.webView === webView else { return }
        sleepTicket += 1
        guard state?.hasTypedText != true else { refused?(.typedText); return }
        // A file you picked is in the page, or was a moment ago. It holds the page for `TabSleep.chosenFileStay` from
        // when it was first seen, and never against memory running short.
        if state?.hasChosenFile == true {
            let first = chosenFileAt ?? TabSleep.uptime
            chosenFileAt = first
            if chosen || (MemoryPressure.shared.level == .normal && TabSleep.holdsChosenFile(seenAt: first, now: TabSleep.uptime)) {
                refused?(.chosenFile)
                return
            }
        } else {
            chosenFileAt = nil
        }
        // Let a loading page finish (a redirect after wake, #305); retry next time. Not one stuck in a loop.
        guard !webView.isLoading || chosen || reason == EnergyWatch.sleepReason else { return }
        // Not once it's shown again since it was to sleep.
        guard TabManager.mayStillSleep(self) else { return }
        // WebKit's copy of every origin's and frame's sessionStorage comes from its network process, so a page too busy
        // to answer still keeps it (#502).
        let sleep = { [weak self] (whole: Data?) in
            guard let self, self.webView === webView else { return }
            self.captureSnapshot { [weak self] in
                guard let self, self.webView === webView, TabManager.mayStillSleep(self),
                      stillEligible?(self) != false, self.canSuspend(chosen: chosen, because: reason, refused: refused) else { return }
                self.goToSleep(webView, state: state, whole: whole, because: reason, chosen: chosen)
                didSleep?(self)
            }
        }
        if hasLoadedOnce { WholeSession.fetch(webView, sleep) } else { sleep(nil) }
    }

    private func goToSleep(_ webView: BrowserWebView, state: PageState?, whole: Data?, because reason: String?, chosen: Bool) {
        pendingInteractionState = webView.interactionState as? Data
        if let page = state?.url ?? webView.url ?? url,
           let session = PageState.Session.kept(read: state?.session, whole: whole, page: page) {
            pageState = (state ?? PageState(url: page, scroll: .zero)).with(session: session)
        }
        let freed = chosen ? nil : memoryInUse(by: webView)
        tearDown(webView, keepingSettings: url.map(SettingsPage.isSettings) ?? false)
        forgetPause()
        // The page that filled itself is gone: the one that loads as it wakes doesn't.
        isInPageFullScreen = false
        freedMemory = freed
        sleepCause = chosen ? .chosen : reason == EnergyWatch.sleepReason ? .energy : .memory
        changed.send(.webView)
        if let reason { Diagnostics.note("Tab put to sleep", site: url?.host(), reason, isPrivate: isPrivate) }
    }

    /// Its share of its page process's memory, as it goes to sleep: the process's footprint over the tabs awake in it.
    private func memoryInUse(by webView: BrowserWebView) -> UInt64? {
        guard let pid = EnergyWatch.processID(of: webView), pid > 0 else { return nil }
        let sharing = WindowManager.shared.everyOpenTab.filter { tab in
            tab.webView.flatMap(EnergyWatch.processID) == pid
        }.count
        return SleepMemory.share(footprint: ProcessMemory.footprint(pid), tabsSharing: sharing)
    }

    /// Reads where you are on the page and what you've typed (`pageState`), as you leave it and before it sleeps.
    /// `includingSession`: its sessionStorage too, for a tab going to sleep.
    func readPageState(includingSession: Bool = false, _ completion: ((PageState?) -> Void)? = nil) {
        guard let webView, hasLoadedOnce, !Self.isExtensionPage(url), pdfViewer == nil, quickLookViewer == nil, settingsView == nil else { completion?(pageState); return }
        let commit = documentCommits
        PageFrames.shared.holdTypedText(in: webView) { [weak self, weak webView] typedInFrame in
            guard let webView else { completion?(nil); return }
            webView.evaluateJavaScript(includingSession ? PageState.sleepReader : PageState.reader, in: nil, in: .defaultClient) { [weak self, weak webView] result in
                guard let self, let webView, self.webView === webView else { completion?(nil); return }
                // Another page came meanwhile: the answer may be the last one's.
                guard commit == self.documentCommits else { self.readPageState(includingSession: includingSession, completion); return }
                // A page that won't say (still loading, or its process gone) keeps what was read before.
                // The sessionStorage goes only to the caller: a tab that then stays awake keeps none of it.
                if case .success(let value) = result, var state = PageState(value, url: webView.url, typedInFrame: typedInFrame) {
                    // Its page is still loading back: what was kept for it may not be in it yet.
                    if let kept = self.keptState, kept.belongs(to: state.url) {
                        let missing = kept.missing(from: state, inPlace: self.isInPlace(at: state.scroll))
                        self.keptState = missing
                        state = state.adding(missing)
                    }
                    self.pageState = state.withoutSession
                    self.place = PagePlace(state)
                    self.chosenFileAt = state.hasChosenFile ? (self.chosenFileAt ?? TabSleep.uptime) : nil
                    completion?(state)
                    return
                }
                completion?(self.pageState)
            }
        }
    }

    /// The page script said what it found. Whatever colors itself after the page (the bar above it) hears of it as
    /// `.darkPage`, and as `DarkPages.pageDarkenedNotification`.
    func darkPageChanged(_ state: DarkPages.State) {
        guard state != darkPage else { return }
        let wasDarkened = darkPage?.darkened ?? false
        // Its look changed out of sight: the picture taken as it was left is of the look before.
        if webView?.window == nil, state.darkened != darkPage?.darkened || state.native != darkPage?.native || state.color != darkPage?.color { forgetPictured() }
        darkPage = state
        changed.send(.darkPage)
        if state.darkened != wasDarkened { NotificationCenter.default.post(name: DarkPages.pageDarkenedNotification, object: self) }
    }

    /// The sessionStorage its page kept, asleep or as Zigzag last quit, goes back as that page loads (`sessionRestorer`).
    private func putSessionBack(in webView: WKWebView) {
        // Every origin's and frame's, before the page asks for any.
        if let data = pageState?.session?.data, pageState?.belongs(to: url) == true { WholeSession.restore(data, into: webView) }
        if let session = pageState?.session, !session.items.isEmpty, pageState?.belongs(to: url) == true,
           let script = PageState.sessionRestorer(session) {
            let controller = webView.configuration.userContentController
            controller.add(SessionRestored.shared, contentWorld: .defaultClient, name: PageState.sessionMessage)
            controller.addUserScript(script)
            sessionScript = script
            sessionScriptOrigin = session.origin
        }
        pageState = pageState?.withoutSession
    }

    /// Made from the last session: the sessionStorage its page had as Zigzag quit, for its first load to put back.
    func takeSavedSession(_ session: PageState.Session, from page: URL) {
        guard !isPrivate, webView == nil, pageState == nil, PageState(url: page, scroll: .zero).belongs(to: url) else { return }
        pageState = PageState(url: page, scroll: .zero, session: session)
    }

    /// Takes the woken page's sessionStorage script out: it has run, a page has loaded, or the tab moved on.
    private func dropSessionScript(from webView: WKWebView) {
        guard let script = sessionScript else { return }
        sessionScript = nil
        sessionScriptOrigin = nil
        let controller = webView.configuration.userContentController
        OwnScripts.remove(from: controller) { $0 === script }
        controller.removeScriptMessageHandler(forName: PageState.sessionMessage, contentWorld: .defaultClient)
    }

    /// The woken page has its sessionStorage back (`SessionRestored`).
    func sessionRestored() {
        if let webView { dropSessionScript(from: webView) }
    }

    /// A site's data was cleared in `store` (`site` nil: every site's, but the `kept` sites'): sleeping tabs there
    /// forget the sessionStorage they hold for it, so waking doesn't sign you back in.
    static func forgetSessions(in store: WKWebsiteDataStore, site: String? = nil, keeping kept: Set<String> = []) {
        for tab in WindowManager.shared.everyOpenTab { tab.forgetSession(in: store, site: site, keeping: kept) }
        if let profile = SessionCookies.profile(of: store) { SavedSessionStorage.forgetWaiting(in: profile, site: site, keeping: kept) }
        // Gone from the file for the next launch at once.
        SavedSessionStorage.saveNow()
    }

    /// `forgetSessions` for this tab.
    func forgetSession(in store: WKWebsiteDataStore, site: String? = nil, keeping kept: Set<String> = []) {
        guard (privateStore ?? profile.storeIfMade) === store else { return }
        // WebKit's copy may hold any site's: it goes whichever site was cleared.
        if let session = pageState?.session, session.data != nil { pageState = pageState?.with(session: session.withoutWhole) }
        guard let origin = pageState?.session?.origin ?? sessionScriptOrigin,
              SavedSessionStorage.isCleared(origin, site: site, keeping: kept) else { return }
        pageState = pageState?.withoutSession
        // Woken, with the script still waiting to run: it goes too.
        if let webView { dropSessionScript(from: webView) }
    }

    /// Shown again: unless its page is loading back, what was read as you left it isn't needed.
    func shown() {
        guard !restoresPageState else { return }
        pageState = nil
        chosenFileAt = nil
    }

    private func restorePageState(in webView: WKWebView) {
        // WebKit's copy of the page, about to be asked for again, or an error page: what's kept is for the page that comes.
        guard let kept = keptState, !awaitsReload, !showsErrorDocument else { return }
        keptState = nil
        defer { pageState = nil }
        // On screen, what was read of this document as you left it is in it still, or you've sent or cleared it.
        guard var state = webView.window == nil ? pageState : kept, state.belongs(to: webView.url) else { return }
        if placedCommit == documentCommits || !keepsPlace { state = state.withoutScroll }
        webView.callAsyncJavaScript(PageState.restorer, arguments: state.restoreArguments, in: nil, in: .defaultClient) { _ in }
    }

    // MARK: Back where you were (#1044)

    /// Where you were on the page when it was last read, kept with the session for the next launch.
    var place: PagePlace?
    /// A restored page arrives first as WebKit kept it, then is asked for again: it isn't shown before the page asked for.
    private var awaitsReload = false
    /// Only the automatic refresh of the cached document, before that navigation starts.
    private weak var restoreRefresh: WKNavigation?
    /// The document being scrolled back to where you were as it loads, nil once it's there, or you or the page moved it.
    private var placingCommit: Int?
    /// The last document `putBackPlace` took on: `restorePageState` leaves its scroll alone.
    private var placedCommit: Int?
    /// The last document `putBackPlace` is done with: it's where you were, or you or the page moved it.
    private var settledCommit: Int?
    /// The restored page was seen before it was asked for again: you may have moved it since, so it stays where it is.
    private var keepsPlace = true
    /// The page has drawn, and is shown as soon as it's where you were.
    private var showsOncePlaced = false
    /// Longest a page that has drawn waits, under its picture, to be where you were; and with no picture over it.
    static let longestPlacing: TimeInterval = 1.5, longestPlacingUnpictured: TimeInterval = 0.25

    /// Made from the last session: where you were on its page, for its first load.
    private func takeKeptPlace() {
        guard let place, place.x > 0 || place.y > 0, pageState.map({ $0.scroll == .zero && $0.fields.isEmpty }) ?? true else { return }
        let state = PageState(url: place.url, scroll: CGPoint(x: place.x, y: place.y), placesItself: place.placesItself, session: pageState?.session)
        if state.belongs(to: url) { pageState = state }
    }

    /// The page coming back is here, empty yet: scrolled to where you were as soon as it's long enough. One that handles
    /// its own scrolling is left to do so first (`restorePageState`).
    private func putBackPlace(in webView: WKWebView) {
        placingCommit = nil
        showsOncePlaced = false
        guard restoresPageState, keepsPlace, let state = pageState, state.belongs(to: webView.url), !state.placesItself, state.scroll != .zero else { return }
        let commit = documentCommits
        placingCommit = commit
        placedCommit = commit
        webView.callAsyncJavaScript(PageState.placer, arguments: ["x": Double(state.scroll.x), "y": Double(state.scroll.y)], in: nil, in: .defaultClient) { [weak self, weak webView] _ in
            guard let self, let webView else { return }
            self.settledCommit = commit
            guard self.placingCommit == commit else { return }
            self.placed(webView)
        }
    }

    /// Whether a page loading back, read at `scroll`, is where it stays: put back, or seen and moved since.
    private func isInPlace(at scroll: CGPoint) -> Bool {
        guard pageShows, !showsErrorDocument else { return false }
        if placedCommit == documentCommits { return settledCommit == documentCommits }
        return !keepsPlace || scroll != .zero
    }

    /// The page is where you were, or has waited for that long enough.
    private func placed(_ webView: WKWebView) {
        placingCommit = nil
        guard showsOncePlaced else { return }
        showsOncePlaced = false
        showPage(in: webView)
    }

    /// Whether the page that has drawn waits to be shown until it's where you were.
    private func waitsToBePlaced(_ webView: WKWebView) -> Bool {
        guard let commit = placingCommit, webView.window != nil else { return false }
        guard !showsOncePlaced else { return true }
        showsOncePlaced = true
        let longest = pageHolder?.picture != nil ? Self.longestPlacing : Self.longestPlacingUnpictured
        DispatchQueue.main.asyncAfter(deadline: .now() + longest) { [weak self, weak webView] in
            guard let self, let webView, self.placingCommit == commit, self.showsOncePlaced else { return }
            self.placed(webView)
        }
        return true
    }

    /// You scrolled the page: once it rests, where it is is read for the session.
    func scrolled() {
        scrolledSinceSave = true
        scrolledAt = ProcessInfo.processInfo.systemUptime
        guard !readsPlace, !isPrivate else { return }
        readsPlace = true
        readPlace(after: Self.placeRest)
    }
    private var scrolledAt: TimeInterval = 0
    private var readsPlace = false
    private static let placeRest: TimeInterval = 0.5

    private func readPlace(after wait: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            let left = self.scrolledAt + Self.placeRest - ProcessInfo.processInfo.systemUptime
            guard left <= 0.01 else { self.readPlace(after: left); return }
            self.readsPlace = false
            guard let webView = self.webView, self.pageShows, self.hasLoadedOnce else { return }
            let commit = self.documentCommits
            webView.evaluateJavaScript(PagePlace.reader, in: nil, in: .defaultClient) { [weak self, weak webView] result in
                guard let self, let webView, self.webView === webView, self.documentCommits == commit, let url = webView.url,
                      case .success(let value) = result, let place = PagePlace(value, url: url) else { return }
                self.place = place
            }
        }
    }

    /// Freed without closing, it still lets go of its page on the main run loop.
    isolated deinit {
        if observingAudio, let webView { webView.removeObserver(self, forKeyPath: "_isPlayingAudio") }
        if let webView { PageRetirement.release(webView) }
    }

    /// `keepingSnapshot`: its window closed but the tab may come back (reopening the last window), so its
    /// thumbnail stays until the next save prunes what isn't kept.
    func close(keepingSnapshot: Bool = false) {
        isClosed = true
        // Whatever was asked of its page while it showed, like Reader's article, goes with it.
        host?.tabDidClose(self)
        // Given to AI apps (#607): the grant ends with the tab.
        AgentControl.shared.forget(id)
        pageState = nil
        keptState = nil
        for tab in openedHere.allObjects where !tab.canGoBack { tab.changed.send(.navigation) }
        // Sound stops the moment it closes, whatever may still hold the page for a moment.
        webView?.pauseAllMediaPlayback(completionHandler: nil)
        if let webView { tearDown(webView) }
        // Its holder leaves whatever was showing it (the page card, Zigzag Mini, a card it stayed in during a video's full
        // screen), as its page does.
        pageHolder?.removeFromSuperview()
        if !keepingSnapshot {
            SnapshotStore.remove(id)
            // Undo steps can hold a closed tab for a while; its picture (megabytes, on a Retina screen) needn't.
            snapshot = nil
        }
    }

    /// `keepingSettings`: the page may come back as it was (a sleep), so the Settings view stays for it: building one
    /// again costs the whole first-open time (#357).
    private func tearDown(_ webView: BrowserWebView, keepingSettings: Bool = false) {
        // Its page is going: the mini player asks nothing more of it.
        (host as? BrowserWindowController)?.miniPlayer.cancelSecondLook(for: self)
        if webView === self.webView, let color = pageColor { lastPageColor = color }
        loadTimings.forget()
        webView.snapshots.removeAll()
        dropSessionScript(from: webView)
        Autofill.shared.forget(webView)
        // What the page had open to an app on this Mac ends with it.
        localReceivers?.pageLeft()
        // Tabs that shared the rule keep their images.
        PageImages.set(false, in: webView)
        setPDFViewer(nil)
        setQuickLookViewer(nil)
        setFileHeader(nil)
        if settingsView != nil, !keepingSettings {
            settingsView = nil
            changed.send(.settings)
        }
        PageDialogs.pageGone(webView)
        // Closed or put to sleep another way while asked: whoever asked doesn't close it again.
        leaving.callOff()
        observations.forEach { $0.invalidate() }
        observations = []
        if observingAudio {
            webView.removeObserver(self, forKeyPath: "_isPlayingAudio")
            observingAudio = false
        }
        videosToken = nil
        captureSoundTokens = []
        videoReload = nil
        PageVideos.shared.forget(webView)
        playsOnlyItsCapture = false
        videosReported.cancel()
        sound = PageSound()
        soundWait?.cancel()
        soundWait = nil
        coverWait?.cancel()
        coverWait = nil
        ignoresCover = false
        soundStopped = nil
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.owner = nil
        webView.removeFromSuperview()
        self.webView = nil
        PageRetirement.retire(webView)
        translationOffer = .unread
        isLoading = false
        isLeavingPage = false
        extensionWait = nil
        awaitedLoad = nil
        pendingLoadWaits = false
        isPlayingAudio = false
        reloadWhenShown = nil
        forgetPageErrors()
    }

    /// History snapshot for session restore. Cheap when the web view is suspended.
    /// Went somewhere since the session was last saved, so its back/forward data has to be encoded again.
    var navigatedSinceSave = true
    /// Scrolled, clicked or typed in since the session was last saved: where you are on the page is in its
    /// back/forward data too.
    var scrolledSinceSave = false

    var interactionStateForSaving: Data? {
        if let webView { return webView.interactionState as? Data }
        return pendingInteractionState
    }

    // MARK: Navigation

    /// Another page: what was known of the one before (its language, that it's shown translated) goes with it.
    /// Called before the tab takes the new address, wherever it does, so a page you typed in isn't still taken
    /// as translated (#197).
    /// `sameDocument`: the page moved to another of its own routes (pushState); it stays as it's shown.
    private func leavePage(for url: URL, sameDocument: Bool = false) {
        guard url != self.url, !(sameDocument && isTranslated) else { return }
        translationOffer = .unread
        guard foreignLanguage != nil || isTranslated else { return }
        foreignLanguage = nil
        isTranslated = false
        changed.send(.language)
    }

    /// `httpFallback`: `url` is https chosen for a scheme-less address; retry once over http if unreachable
    /// (`CommandRanker.Destination`).
    /// Returns WebKit's navigation for the load, when it went straight to the web view.
    @discardableResult
    func load(_ url: URL, by sender: LoadSender = .zigzag, httpFallback: Bool = false) -> WKNavigation? {
        // A folder or an Office or Apple document on your Mac goes to Zigzag's list or Quick Look (#566).
        let viewer = FilePages.viewer(forLocal: url)
        let url = viewer ?? Self.extensionPageAddress(url)
        let sender: LoadSender = viewer != nil && sender.isPage ? .zigzag : sender
        // Typed again, a file the viewer couldn't show tries the viewer again (#748).
        if sender == .you { fileViewerFailures.remove(url.withoutFragment) }
        // A tab with no page yet: its new web view loads the viewer once, as Zigzag's own load. Loaded twice, the
        // second would no longer be Zigzag's, and one of Zigzag's pages is refused then.
        if viewer != nil, webView == nil {
            self.url = url
            changed.send(.url)
            firstLoad = FirstLoad(sender: sender, httpFallback: false)
            ensureWebView()
            return nil
        }
        // Extension pages and websites need differently set up web views; crossing over swaps it.
        if let webView, Self.isExtensionPage(url) != showsExtensionPage {
            guard !isUnattended else { crossOver(from: webView, to: url, by: sender, httpFallback: httpFallback); return nil }
            // WebKit hears of no load, so a page with changes it may lose is asked here.
            leaving.ask(webView, forLoad: true, show: {}) { [weak self, weak webView] leaves in
                guard leaves, let self, let webView, self.webView === webView else { return }
                crossOver(from: webView, to: url, by: sender, httpFallback: httpFallback)
            }
            return nil
        }
        if let webView { dropSessionScript(from: webView) }
        leavePage(for: url)
        // The page that opened this tab can still write into the one showing: the address waits for the new page.
        // So does one a page asked for: it shows once it arrives, as any page's own navigation does.
        pendingLoadWaits = webView != nil && (openedByPage || sender.isPage)
        if !pendingLoadWaits {
            self.url = url
            changed.send(.url)
        }
        let showedDocument = quickLookViewer != nil
        let webView = ensureWebView()
        let navigation = load(url, in: webView, by: sender, httpFallback: httpFallback)
        // Nothing went to WebKit to be decided.
        if navigation == nil { pendingLoadWaits = false }
        refreshSettingsPage()
        refreshQuickLook(fresh: showedDocument && url == self.url)
        refreshFileHeader()
        return navigation
    }

    /// Goes from a site to an extension's page, or back, in a new web view, which loads it first, as `sender`'s.
    private func crossOver(from webView: BrowserWebView, to url: URL, by sender: LoadSender, httpFallback: Bool) {
        dropSessionScript(from: webView)
        leavePage(for: url)
        self.url = url
        changed.send(.url)
        tearDown(webView)
        firstLoad = FirstLoad(sender: sender, httpFallback: httpFallback)
        ensureWebView()
    }

    /// Who sent a tab to an address. Only you can let a link open another app without asking, and only Zigzag (you
    /// included) can take a tab to one of its own pages or show the address before the page arrives.
    enum LoadSender: Equatable {
        /// Typed in the address bar or chosen from the command bar.
        case you
        /// Zigzag itself: a bookmark, a restored tab, an extension or an agent asking through Zigzag.
        case zigzag
        /// A page: its window.open(), a link it opened in a new tab or a card, a link in its article or PDF.
        case page
        /// The same, for a link of a page that Zigzag opens itself (`linkSender`).
        case link(PageLink)
        /// A download rule opening its action's address. Rules never catch this load, or it would loop.
        case rule

        var isPage: Bool {
            switch self {
            case .page, .link: true
            case .you, .zigzag, .rule: false
            }
        }

        var link: PageLink? { if case .link(let link) = self { link } else { nil } }
    }

    /// Where a page may navigate a tab on its own: only the web. App links go to ExternalLinks (which asks); local
    /// files, javascript:, extension and Zigzag pages are refused, except a local page linking to a file beside it.
    /// data: too: WebKit blocks top-level data: navigation and loading it ourselves (⌘-click, Zigzag Mini) would bypass that.
    enum PageLinkRoute: Equatable { case load, app, refuse }

    static func route(forPageLink url: URL, from page: URL?) -> PageLinkRoute {
        let scheme = url.scheme?.lowercased() ?? ""
        if ["http", "https", "about", "blob"].contains(scheme) { return .load }
        if scheme == "file" { return page?.isFileURL == true || FilePages.source(of: page)?.isFileURL == true ? .load : .refuse }
        if scheme.isEmpty || ExtensionOrigin.isExtensionScheme(scheme) || ["javascript", "data", HistoryPage.scheme].contains(scheme) { return .refuse }
        return .app
    }

    /// Goes where a page asked this tab to go (its window.open() into a card or a web app's window): as the page's
    /// doing, never Zigzag's or yours. An app's link asks first, from this page; anything else not on the web goes nowhere.
    func openFromPage(_ url: URL, isClick: Bool, asker: WKSecurityOrigin?) {
        switch Self.route(forPageLink: url, from: self.url) {
        case .load:
            load(url, by: linkSender(asker: asker, wasClicked: isClick))
        case .app:
            guard let webView else { return }
            ExternalLinks.open(url, isMainFrame: true, isClick: isClick, linkClick: false, from: webView, asker: asker, byYou: false)
        case .refuse:
            Diagnostics.note("Refused a page's link", site: self.url?.host(), "\(url.scheme ?? "no scheme"):", isPrivate: isPrivate)
        }
    }

    /// The page looks like an article, so Reader is offered.
    private(set) var isArticle = false
    /// The check waiting for a route to draw; the next route's takes its place.
    private var articleCheck: Task<Void, Never>?
    /// The page's language, when it isn't the reader's and can be translated.
    private(set) var foreignLanguage: Locale.Language?
    /// The page's Content-Language header, what it's in when the page itself doesn't say.
    private(set) var headerLanguage: String?
    /// Which language check is the current one: one for a page since left changes nothing.
    fileprivate var languageCheck = 0
    /// The page's text is shown translated.
    var isTranslated = false
    /// Where the page is with being offered for translation, or translated on its own, which happens once a page.
    enum TranslationOffer {
        /// Not known to be in another language.
        case unread
        /// In another language, and still to be offered or translated.
        case due
        /// Offered, translated, or left alone as your choices say.
        case made
    }
    var translationOffer = TranslationOffer.unread

    /// True while the web view was built for an extension's own pages (settings, dashboards).
    private var showsExtensionPage = false
    /// Held while its address, an extension's page, waits for that extension to load. Any other load ends it.
    private var extensionWait: SignalToken?
    /// The load the page started that is on its way: its address waits until it commits (see followAddress).
    private var awaitedLoad: AwaitedLoad?
    private struct AwaitedLoad {
        /// Nil where WebKit doesn't say which it is.
        let navigation: WKNavigation?
        let url: URL
    }
    /// Zigzag started a load whose address waits, as one a page asked for. WebKit names it before it's decided; the
    /// decision ends this.
    private var pendingLoadWaits = false
    /// The address stays the page's, whatever WebKit names.
    private var addressWaits: Bool { awaitedLoad != nil || pendingLoadWaits }
    /// What the navigation under way was redirected through to sign you in.
    private var signInRedirects = SignInRedirects()
    /// The last load that started on a site without ad blocking: WebKit leaves the lists out of it to its end.
    private weak var unblockedLoad: WKNavigation?
    /// Such a load, refused where it was redirected to a site that's blocked, and the one made there in its place.
    private struct LoadedAgain {
        weak var refused: WKNavigation?
        weak var load: WKNavigation?
        /// Whether a click started it: WebKit doesn't know that of the new load.
        let clicked: Bool
    }
    private var loadedAgain: LoadedAgain?
    /// A click on AMO's file link, from the click until its response.
    private var addonsClick: ExtensionStore.AddonsClick?
    /// That file, checked against AMO's API, until it becomes a download.
    private var addonsInstall: (click: ExtensionStore.AddonsClick, file: ExtensionStore.PublishedAddonsFile)?
    /// Its web view was made by WebKit for a page's new window, so that page (its opener) can script it: every
    /// address it goes to waits until it commits, Zigzag's own loads too.
    private var openedByPage = false
    /// It's asking to be shown for the question it has as it closes, not on its own account.
    private(set) var comesForwardToAsk = false
    /// Zigzag's own pending load (address bar, external link), so its address shows at once. `.you` for typed or chosen
    /// addresses, so app links open without asking. Never `.page`. Only the main-frame decision for this URL counts.
    private var ownLoadPending: OwnLoad?
    /// True while the page was opened by a download rule, so the rule can't take that navigation or its download.
    /// Cleared on commit, failure or download.
    private var openedByRule = false
    /// The last address a download rule opened. Outlives `openedByRule`, which a failed replaced navigation can clear
    /// early.
    private var ruleOpenedURL: URL?
    /// The address whose handoff question was last declined, so its response and download don't ask again.
    private var ruleDeclinedURL: URL?
    /// The handoff question was declined; the download manager must not ask again for WebKit's download.
    private var declinedRuleDownload = false
    /// The rule last asked about a clicked link, and the link, when that left it in the browser.
    private var leftInBrowser: (rule: UUID, url: URL)?
    /// Handoffs being asked about or sent, so a second click isn't handed off again.
    private let handoffsUnderWay = HandoffsUnderWay()
    struct OwnLoad: Equatable {
        let sender: LoadSender
        let url: URL
    }
    /// How the tab's initial address loads: the sender (a page's new-tab link is the page's) and whether http fallback
    /// applies.
    var firstLoad = FirstLoad()
    /// The address the tab was made with, before any redirect.
    private var madeWith: URL?
    struct FirstLoad: Equatable {
        var sender: LoadSender = .zigzag
        /// An address given without a scheme (`CommandRanker.Destination`).
        var httpFallback = false
    }
    /// One-time http retry for a scheme-less address loaded over https (`CommandRanker.Destination`), as other browsers
    /// do. Ends on another load, a main-frame decision for another URL, or a commit.
    private var pendingHTTPFallback: HTTPFallback?
    struct HTTPFallback: Equatable {
        /// The address tried first.
        let secure: URL
        /// The same address over http.
        let plain: URL
        /// The sender, reused for the http load.
        let sender: LoadSender
    }
    /// Where Zigzag itself is taking this tab back or forward (its buttons, a swipe, the keyboard, restored history):
    /// the only Back or Forward that may land on one of Zigzag's own pages. A page's history.back() may not.
    private var ownHistoryTarget: URL?
    /// Where ⌘← or ⌘→ may take the page, until when: WebKit goes there itself, and it's Zigzag's Back or Forward too.
    private var keyHistoryTarget: (url: URL, until: TimeInterval)?
    /// Download policy and site gate for its pages (same as pop-up windows').
    private let downloads = DownloadCoordinator()
    /// When each step of its loads came, for Report a Problem when one stalls (#548).
    let loadTimings = LoadTimings()
    /// The loads WebKit has started (`didStartProvisionalNavigation`), held weakly.
    private let startedNavigations = NSHashTable<WKNavigation>.weakObjects()

    /// Whether WebKit has started this load: a load still in flight before it may keep `isLoading` on until then.
    func hasStarted(_ navigation: WKNavigation) -> Bool { startedNavigations.contains(navigation) }

    static func isExtensionPage(_ url: URL?) -> Bool { ExtensionOrigin.isExtensionURL(url) }

    /// An extension's page, as Chrome or WebKit names it, at the address that extension is at here: Chrome's
    /// chrome-extension://<id>/ for one added since #668, WebKit's webkit-extension://<id>/ for one from before
    /// (ExtensionOrigin). Any other address comes back as it was.
    static func extensionPageAddress(_ url: URL) -> URL { ExtensionOrigin.address(url) }

    /// What a page may open in a new window or tab (window.open, target=_blank, Open Link in New Tab): anything but
    /// Zigzag's own pages, which open from Zigzag.
    static func mayOpenInNewWebView(_ url: URL?) -> Bool { url?.scheme?.lowercased() != HistoryPage.scheme }

    /// WebKit shows an extension's pages only in a web view set up by that extension.
    private static func extensionConfiguration(for url: URL?, in profile: Profile) -> WKWebViewConfiguration? {
        guard #available(macOS 15.4, *) else { return nil }
        return profile.extensions.context(forPage: url)?.webViewConfiguration
    }

    /// Starts this tab with another tab's back/forward list, then navigates: used for search folding.
    func restoreHistory(_ state: Data, thenLoad url: URL, by sender: LoadSender = .zigzag) {
        if let webView {
            restoreState(state, in: webView)
        } else {
            pendingInteractionState = state
        }
        let webView = ensureWebView()
        leavePage(for: url)
        self.url = url
        changed.send(.url)
        load(url, in: webView, by: sender)
    }

    /// Gives a new tab another's back and forward history (Duplicate).
    func restoreState(_ state: Data) {
        restoreState(state, in: ensureWebView())
    }

    /// Restoring history goes to the page it was on, as Zigzag's own Back or Forward would: Settings comes back too.
    private func restoreState(_ state: Data, in webView: WKWebView) {
        restoredHistory = webView
        webView.interactionState = state as NSData
        ownHistoryTarget = webView.backForwardList.currentItem?.url ?? url
    }

    /// Loads a page in this tab's web view as Zigzag's own doing (not the page's), so its address shows at once.
    private func loadOwn(_ url: URL, in webView: WKWebView) {
        load(url, in: webView, by: .zigzag)
    }

    /// `httpFallback`: retry once over http if https is unreachable. Without it, a pending fallback holds only for the
    /// same address (a reload).
    @discardableResult
    private func load(_ url: URL, in webView: WKWebView, by sender: LoadSender, httpFallback: Bool = false) -> WKNavigation? {
        // A file the tab was allowed to go to, shown in Zigzag's own viewer: a load of Zigzag's.
        let viewer = FilePages.viewer(forLocal: url)
        let url = viewer ?? url
        let sender: LoadSender = viewer != nil && sender.isPage ? .zigzag : sender
        startsQuietly = false
        extensionWait = nil
        ownLoadPending = sender.isPage ? nil : OwnLoad(sender: sender, url: url)
        DownloadCoordinator.expect(sender.link, to: url, in: webView)
        if httpFallback {
            pendingHTTPFallback = Self.overHTTP(url).map { HTTPFallback(secure: url, plain: $0, sender: sender) }
        } else if let pending = pendingHTTPFallback, !Self.sameAddress(pending.secure, url) {
            pendingHTTPFallback = nil
        }
        return load(url, in: webView)
    }

    /// The sender of a main-frame navigation: the pending own load only if it's for the same URL. WebKit may normalize
    /// it (lowercase host, "/" path, no :443, no dot segments).
    static func ownSender(of pending: OwnLoad?, for request: URL?) -> LoadSender? {
        guard let pending, let request else { return nil }
        return sameAddress(pending.url, request) ? pending.sender : nil
    }

    /// The http URL to retry after a failure that looks like a server without https (`ErrorPage.fallsBackToHTTP`), only
    /// at the original address and never for HSTS sites (WebKit would upgrade anyway). Nil shows the error page.
    static func fallbackURL(for pending: HTTPFallback?, after error: NSError, failing: URL?, strictTransport: Bool) -> URL? {
        guard let pending, let failing, failing.scheme?.lowercased() == "https", sameAddress(pending.secure, failing), !strictTransport,
              ErrorPage.fallsBackToHTTP(ErrorPage.kind(of: error, url: failing)) else { return nil }
        return pending.plain
    }

    /// The https URL as http, otherwise unchanged; nil for other schemes.
    static func overHTTP(_ url: URL) -> URL? {
        guard url.scheme?.lowercased() == "https", var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        parts.scheme = "http"
        return parts.url
    }

    nonisolated static func sameAddress(_ a: URL, _ b: URL) -> Bool {
        if a == b || a.absoluteString == b.absoluteString { return true }
        func tidy(_ url: URL) -> String? {
            guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return nil }
            parts.scheme = parts.scheme?.lowercased()
            parts.host = parts.host?.lowercased()
            if let port = parts.port, (parts.scheme == "https" && port == 443) || (parts.scheme == "http" && port == 80) { parts.port = nil }
            if parts.host != nil {
                parts.percentEncodedPath = withoutDotSegments(parts.percentEncodedPath)
                if parts.percentEncodedPath.isEmpty { parts.percentEncodedPath = "/" }
            }
            return parts.string
        }
        guard let left = tidy(a), let right = tidy(b) else { return false }
        return left == right
    }

    /// Removes "." and ".." segments (RFC 3986, 5.2.4).
    nonisolated static func withoutDotSegments(_ path: String) -> String {
        var output: [Substring] = []
        let segments = path.split(separator: "/", omittingEmptySubsequences: false)
        for (index, segment) in segments.enumerated() {
            let isLast = index == segments.count - 1
            switch segment {
            case ".":
                if isLast { output.append("") }
            case "..":
                if output.count > 1 { output.removeLast() }
                if isLast { output.append("") }
            default:
                output.append(segment)
            }
        }
        let joined = output.joined(separator: "/")
        return path.hasPrefix("/") && !joined.hasPrefix("/") ? "/" + joined : joined
    }

    /// The first load of a tab made with an address, as whoever gave it.
    private func loadFirst(_ url: URL, in webView: WKWebView) {
        madeWith = url
        let first = firstLoad
        firstLoad = FirstLoad()
        load(url, in: webView, by: first.sender, httpFallback: first.httpFallback)
    }

    /// Local files need read access granted to their folder; everything else is a plain request.
    private func load(_ url: URL, in webView: WKWebView) -> WKNavigation? {
        // WebKit quietly ignores a page from an extension it doesn't have; say what happened instead.
        if Self.isExtensionPage(url), Self.extensionConfiguration(for: url, in: profile) == nil {
            // Opened by an extension that's still loading (1Password's welcome page, right after it installs):
            // wait for it, briefly, before saying the page is unavailable. One that's off or isn't installed says so
            // at once.
            if #available(macOS 15.4, *), url.host().map(profile.installs.isEnabled) == true {
                let wait = profile.extensions.changed.observe { [weak self] in
                    guard let self, Self.extensionConfiguration(for: url, in: self.profile) != nil else { return }
                    self.extensionWait = nil
                    self.load(url)
                }
                extensionWait = wait
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self, weak webView, weak wait] in
                    guard let self, let webView, let wait, self.extensionWait === wait else { return }
                    self.extensionWait = nil
                    ErrorPage.show(error: NSError(domain: NSURLErrorDomain, code: NSURLErrorResourceUnavailable), url: url, in: webView)
                }
                return nil
            }
            ErrorPage.show(error: NSError(domain: NSURLErrorDomain, code: NSURLErrorResourceUnavailable), url: url, in: webView)
            return nil
        }
        if url.isFileURL { return webView.loadFileURL(url, allowingReadAccessTo: Self.readAccess(for: url)) }
        return webView.load(URLRequest(url: url))
    }

    /// Read access for a local page: its folder. For files loose in Downloads or the download folder, only the file
    /// (unless a saved page with "_files"). Never the home folder or above.
    static func readAccess(for file: URL, downloadFolders: [URL] = Tab.downloadFolders,
                           home: URL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)) -> URL {
        let folder = file.deletingLastPathComponent()
        let path = folder.resolvingSymlinksInPath().standardizedFileURL.path
        let homePath = home.resolvingSymlinksInPath().standardizedFileURL.path
        if path == "/" || homePath == path || homePath.hasPrefix(path.hasSuffix("/") ? path : path + "/") { return file }
        guard downloadFolders.contains(where: { $0.resolvingSymlinksInPath().standardizedFileURL.path == path }) else { return folder }
        let saved = folder.appendingPathComponent(file.deletingPathExtension().lastPathComponent + "_files")
        return FileManager.default.fileExists(atPath: saved.path) ? folder : file
    }

    /// Where downloads land: Downloads, and the folder chosen in Settings if it's another.
    static var downloadFolders: [URL] {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask) + [DownloadManager.folder]
    }

    /// The awaited load came or failed. The end of one it took the place of doesn't end the wait.
    private func endAddressWait(by navigation: WKNavigation?) {
        if let awaited = awaitedLoad?.navigation, awaited !== navigation { return }
        awaitedLoad = nil
    }

    /// Takes the web view's address as the tab's: the page shown now, or one Zigzag itself is loading.
    private func followAddress(of wv: WKWebView) {
        Freezes.mark("address change")
        // `url` can already be the awaited load's.
        guard let url = addressWaits ? WebKitPrivateAPI.committedURL(of: wv) ?? wv.url : wv.url else { return }
        let siteChanged = FaviconStore.siteKey(for: url) != self.url.flatMap { FaviconStore.siteKey(for: $0) }
        // Not loading: a route of the same page, which a translated page keeps translating.
        leavePage(for: url, sameDocument: !wv.isLoading)
        let changedPage = url != self.url
        self.url = url
        self.navigatedSinceSave = true
        // Same-document URL changes (YouTube, GitHub, Gmail) go in history but don't count as visits, so a page can't
        // boost its own ranking.
        // With the title it shows: a route that keeps it (a search's address filling in) is never left untitled.
        if changedPage, !wv.isLoading { self.recordHistory(url, title: wv.title, countsVisit: false) }
        // Its language too, once the new page has drawn: it never finishes loading to be read then (#218).
        if changedPage, !wv.isLoading { self.checkLanguage(of: wv, after: 1.5) }
        // Whether it's an article as well. Until it's read, Reader stays as it was: it may only be a section of the page.
        // Back within the page says it's loading; a page that does load is read once it's here.
        if changedPage { self.checkArticleAgain(in: wv) }
        // Another site: never the last site's icon. Its own if it's known, otherwise none until the page offers one.
        if siteChanged {
            self.favicon = FaviconStore.shared.cachedIcon(for: url)
            self.changed.send(.favicon)
            if self.favicon == nil { self.refreshFavicon() }
        }
        self.changed.send(.url)
        self.refreshSettingsPage()
        self.refreshQuickLook()
        self.refreshFileHeader()
    }

    func goBack() {
        switch backAction {
        case .history:
            keepPictureForSwipes()
            ownHistoryTarget = webView?.backForwardList.backItem?.url
            webView?.goBack()
        case .returnToOpener:
            host?.tabWantsToReturnToOpener(self)
        case .closeMini:
            host?.tabWantsToCloseOnBack(self)
        case .none:
            break
        }
    }
    func goForward() {
        keepPictureForSwipes()
        ownHistoryTarget = webView?.backForwardList.forwardItem?.url
        webView?.goForward()
    }
    /// ⌘← or ⌘→ goes to the page (`BrowserWindow`). Left alone by the page and away from a text field, WebKit goes
    /// back or forward itself, so the page is pictured now and that step counts as Zigzag's own.
    func keyMayGoThroughHistory(back: Bool) {
        guard let list = webView?.backForwardList, let item = back ? list.backItem : list.forwardItem else { return }
        keepPictureForSwipes(unlessWithin: SwipeSnapshots.retake)
        keyHistoryTarget = (item.url, ProcessInfo.processInfo.systemUptime + 1)
    }

    /// A swipe went to `item`: its name shows at once, while the page itself may take a while to come.
    func headsTo(_ item: WKBackForwardListItem) {
        titleWaits = true
        guard let name = item.title, !name.isEmpty, name != title else { return }
        title = name
        changed.send(.title)
    }
    /// A swipe went to another page: what WebKit says until that page is here names the page left.
    private var titleWaits = false
    /// The page has no name of its own yet, so the tab still goes by the page before.
    private var titleIsPageBefores = false

    /// The page a swipe went to never came as a new document (a route of this one, or a step called off): the tab goes
    /// by the name the page has now, which WebKit won't say again.
    func endTitleWait() {
        guard titleWaits, let webView, !webView.isLoading, !isLeavingPage else { return }
        titleWaits = false
        takeTitle(of: webView)
    }

    private func takeTitle(of webView: WKWebView) {
        guard let name = webView.title, !name.isEmpty, name != title else { return }
        // A PDF that names itself keeps that name over WebKit's (its file name, or nothing).
        if let viewer = pdfViewer, viewer.documentTitle != nil, viewer.url == webView.url { return }
        title = name
        changed.send(.title)
    }

    /// A page from the Back or Forward button's menu.
    func go(to item: WKBackForwardListItem) {
        keepPictureForSwipes()
        ownHistoryTarget = item.url
        webView?.go(to: item)
    }
    func reload() {
        guard let webView else { ensureWebView(); return }
        startsQuietly = false
        // A reload isn't asked for again (`asksAgain`), so a user agent chosen since goes on first.
        applyUserAgent()
        if let writtenPage { webView.loadHTMLString(writtenPage, baseURL: nil); return }
        if webView.url == nil, let url { loadOwn(url, in: webView) } else if quickLookViewer == nil { webView.reload() }
        if quickLookViewer != nil { reloadDocument() }
    }
    func reloadFromOrigin() {
        // An extension can reload a sleeping tab. Restoring its session starts the navigation.
        guard let webView else { ensureWebView(); return }
        if writtenPage != nil { reload(); return }
        if quickLookViewer != nil { reloadDocument() } else { webView.reloadFromOrigin() }
    }
    func stopLoading() {
        webView?.stopLoading()
        if let webView { PageDialogs.loadStopped(webView) }
        // Nothing more is coming: the last picture of the page goes.
        awaitsReload = false
        pageHolder?.endStandIn()
    }

    func markActivated(at date: Date = Date()) {
        lastActivated = date
        changed.send(.activity)
    }

    // MARK: Audio

    /// Mutes or unmutes everything the page plays. A sleeping tab remembers it for when its page loads again. What
    /// shows (the speaker, the menu's Mute or Unmute) is what WebKit says the page is now, not only what was asked.
    func setMuted(_ muted: Bool) {
        if let webView {
            if let now = webView.setPageAudioMuted(muted) {
                isMuted = now
            } else {
                // This WebKit has no page muting, so each media element is muted instead, in the document-start world
                // where the page can't override it.
                webView.runOwnScript(Self.elementMuting(muted))
                isMuted = muted
            }
        } else {
            isMuted = muted
        }
        changed.send(.audio)
    }

    #if DEBUG
    /// The row's speaker as if the page played sound or were muted, with the page itself left as it is (screenshots).
    func debugShowSound(playing: Bool, muted: Bool) {
        isPlayingAudio = playing
        isMuted = muted
        changed.send(.audio)
    }
    #endif

    private static let setAutomaticInsets = NSSelectorFromString("_setAutomaticallyAdjustsContentInsets:")

    /// The page is placed under Zigzag's own bars, never under the window's title bar, so WebKit isn't to inset it for
    /// one (#204). Left to adjust itself, it insets the page by the title bar it finds above it, as it does in its
    /// own full screen window, where the page is first laid out with a band along its top. Not public API, so only
    /// where WebKit has it.
    static func stopsAutomaticInsets(_ webView: WKWebView) {
        guard webView.responds(to: setAutomaticInsets) else { return }
        typealias SetBool = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(webView.method(for: setAutomaticInsets), to: SetBool.self)(webView, setAutomaticInsets, false)
    }

    /// Mutes (or unmutes) the page's audio and video, and any it plays later, where WebKit can't mute the page.
    static func elementMuting(_ muted: Bool) -> String {
        """
        (() => {
          window.__zigzagMuted = \(muted);
          document.querySelectorAll('audio,video').forEach(m => m.muted = \(muted));
          if (window.__zigzagMuteWatch) return;
          window.__zigzagMuteWatch = true;
          document.addEventListener('play', (e) => { if (window.__zigzagMuted && e.target instanceof HTMLMediaElement) e.target.muted = true; }, true);
        })()
        """
    }

    /// Pauses (or resumes) everything the page is playing, through WebKit's own media control.
    private(set) var isPlaybackPaused = false
    private var playbackHold: CaptureSound.Hold?

    func setPlaybackPaused(_ paused: Bool) {
        guard let webView else { return }
        isPlaybackPaused = paused
        playbackHold = paused ? CaptureSound.shared.hold(in: webView) : nil
        webView.setAllMediaPlaybackSuspended(paused) { }
        changed.send(.audio)
    }

    /// The page paused from its Now Playing card is gone: the card has nothing left to play.
    private func forgetPause() {
        guard isPlaybackPaused else { return }
        isPlaybackPaused = false
        playbackHold = nil
        changed.send(.audio)
    }

    /// You pressed in the page: a file its Now Playing card paused stays paused, and the page can play it again, before
    /// it gets the press. A call or a game has no Play on its page, so its sound goes on. `refused`: the page had the
    /// press already, and couldn't play what it asked to.
    func givePlaybackBack(refused: Bool = false) {
        guard isPlaybackPaused, let webView else { return }
        // Paused first, or WebKit plays the file again on resuming. That stops what's live too, so it's started after.
        let pausedFile = playbackHold?.mayPlayFile ?? true
        if pausedFile { webView.pauseAllMediaPlayback(completionHandler: nil) }
        setPlaybackPaused(false)
        if pausedFile || refused { CaptureSound.shared.goOn(in: webView, withRefused: refused) }
    }

    // MARK: Camera and microphone

    var isUsingCamera: Bool { CaptureToggle.shows(cameraCaptureState) }
    var isUsingMicrophone: Bool { CaptureToggle.shows(microphoneCaptureState) }
    /// Whether the tab holds a device at all, muted included: the sidebar says so from any tab you're on, so a call
    /// running elsewhere isn't invisible.
    var holdsCapture: Bool { isUsingCamera || isUsingMicrophone }

    /// Muted is still in use: the page keeps its device, and the button shows so it can be picked up again.
    var isCameraMuted: Bool { CaptureToggle.isMuted(cameraCaptureState) }
    var isMicrophoneMuted: Bool { CaptureToggle.isMuted(microphoneCaptureState) }

    /// The soft controls: silence a device without ending its stream, so a call carries on and can be picked up
    /// again. `.muted` keeps the capture the page holds.
    /// Muting is yours: the page asking for the device again doesn't turn it back on (WebKit would), only you do.
    func muteCamera(_ muted: Bool) {
        cameraMutedByYou = muted
        webView?.setCameraCaptureState(muted ? .muted : .active) { }
    }

    func muteMicrophone(_ muted: Bool) {
        microphoneMutedByYou = muted
        webView?.setMicrophoneCaptureState(muted ? .muted : .active) { }
    }

    private var cameraMutedByYou = false
    private var microphoneMutedByYou = false
    /// What you muted on this page, for tests.
    var mutedByYou: (camera: Bool, microphone: Bool) { (cameraMutedByYou, microphoneMutedByYou) }

    #if DEBUG
    /// Puts the tab to sleep now, as `suspend` does once nothing keeps it awake.
    func debugSleepNow() {
        guard let webView else { return }
        goToSleep(webView, state: pageState, whole: nil, because: "test", chosen: false)
    }

    /// The web view goes, as when the tab sleeps, and a new one comes.
    func replaceWebViewForTesting() {
        if let webView { tearDown(webView) }
        ensureWebView()
    }
    #endif

    /// The page's capture changed: a device you muted that came back on is muted again, and one that ended is no
    /// longer yours to keep muted.
    private func keepYourMute(_ webView: WKWebView) {
        switch webView.cameraCaptureState {
        case .active where cameraMutedByYou: webView.setCameraCaptureState(.muted) { }
        case .none: cameraMutedByYou = false
        default: break
        }
        switch webView.microphoneCaptureState {
        case .active where microphoneMutedByYou: webView.setMicrophoneCaptureState(.muted) { }
        case .none: microphoneMutedByYou = false
        default: break
        }
    }

    private var cameraCaptureState: WKMediaCaptureState {
        #if DEBUG
        if let state = debugCameraCapture { return state }
        #endif
        return webView?.cameraCaptureState ?? .none
    }

    private var microphoneCaptureState: WKMediaCaptureState {
        #if DEBUG
        if let state = debugMicrophoneCapture { return state }
        #endif
        return webView?.microphoneCaptureState ?? .none
    }

    #if DEBUG
    /// A device as if the page held it, the page itself left as it is (screenshots and the sidebar's dot).
    func debugShowCapture(camera: WKMediaCaptureState? = nil, microphone: WKMediaCaptureState? = nil) {
        debugCameraCapture = camera
        debugMicrophoneCapture = microphone
        changed.send(.capture)
    }
    private var debugCameraCapture: WKMediaCaptureState?
    private var debugMicrophoneCapture: WKMediaCaptureState?
    #endif

    /// A kept Block for the device: the stream ends now, and the page asks again on its next load, where the kept
    /// answer refuses it without a question.
    func stopCamera() {
        webView?.setCameraCaptureState(.none) { }
    }

    func stopMicrophone() {
        webView?.setMicrophoneCaptureState(.none) { }
    }

    // MARK: Snapshots

    /// Pictures the page as it is after each of `delays`, unless a swipe is under way, the page is loading or it asks
    /// something then: asking on the way back, WebKit's history is already at the page gone to.
    func refreshPictureForSwipes(after delays: TimeInterval...) {
        pictureRefresh.forEach { $0.cancel() }
        guard SwipeNavigator.anyOn else { pictureRefresh = []; return }
        // Settings is pictured as it's left (`keepPictureForSwipes` before every way out); a picture of its 400 views
        // each time it loads or changes section would only hold the main thread.
        guard settingsView == nil else { pictureRefresh = []; return }
        pictureRefresh = delays.map { delay in
            let work = DispatchWorkItem { [weak self] in
                guard let self, let webView = self.webView as? BrowserWebView, webView.window != nil, !webView.isLoading,
                      !webView.swipeNavigator.isBusy, !PageDialogSheet.isUp(on: webView) else { return }
                self.keepPictureForSwipes()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            return work
        }
    }
    private var pictureRefresh: [DispatchWorkItem] = []

    /// The page has moved to another of its own routes since it loaded (pushState): it can leave by a click with no
    /// navigation to picture it before.
    private(set) var movesItself = false

    /// WebKit says when a page has drawn enough to show (`_webView:renderingProgressDidChange:`), for a swipe's
    /// picture to wait for. Private API, set only where WebKit has it.
    private static func observePaints(of webView: WKWebView) {
        let setter = NSSelectorFromString("_setObservedRenderingProgressEvents:")
        guard webView.responds(to: setter), let method = class_getInstanceMethod(type(of: webView), setter) else { return }
        typealias Set = @convention(c) (AnyObject, Selector, UInt) -> Void
        unsafeBitCast(method_getImplementation(method), to: Set.self)(webView, setter, SwipeNavigator.paintEvents)
    }

    /// The page has drawn something since its web view was made: what a picture shown over it waits for.
    private(set) var hasDrawnPage = false

    /// A page Zigzag draws itself (Settings, a PDF, a Quick Look file): on screen as soon as it's shown.
    var drawsItself: Bool { settingsView != nil || pdfViewer != nil || quickLookViewer != nil }

    /// What lies over its page and hides all of it: Reader, or what Zigzag draws itself.
    var pageCover: NSView? { readerWebView?.superview ?? pdfViewer ?? quickLookViewer ?? settingsView }

    @objc(_webView:renderingProgressDidChange:)
    func webView(_ webView: WKWebView, renderingProgressDidChange events: UInt) {
        if webView === self.webView, events & SwipeNavigator.paintEvents != 0 {
            hasDrawnPage = true
            showPage(in: webView)
        }
        (webView as? BrowserWebView)?.swipeNavigator.renderingProgress(events)
    }

    // MARK: Before the page shows (#1029)

    /// Something of the page is on screen in its web view: it has drawn, or finished loading. Until then the web view
    /// is kept unseen, so WebKit's blank white never shows: its card's own ground or the page's last picture is there.
    private(set) var pageShows = true
    /// Longest a page that has come stays unseen without WebKit saying it has drawn.
    static let longestUnshown: TimeInterval = 3
    /// Counts the web view being hidden and shown, so a reveal asked for before it was hidden again is dropped.
    private var pageShowTurn = 0
    /// Since when the page on its way has had nothing to show (`CACurrentMediaTime`), nil once it shows.
    private(set) var unshownSince: CFTimeInterval?
    private var revealAsked = false
    /// The page in the web view is Zigzag's error page: known as it commits, before anything else hears of it.
    private(set) var showsErrorDocument = false

    /// What's in the page's place is its card's own ground: nothing of a page shows yet, or Zigzag's error page does.
    var showsSpaceSurface: Bool {
        webView != nil && !drawsItself && readerWebView == nil && (!pageShows || showsErrorDocument) && pageHolder?.picture == nil
    }

    /// Nothing of the page is there yet, nor a picture of it, nor a question it asks: its card says what's coming
    /// (`LoadingCardView`).
    var isAwaited: Bool {
        guard showsSpaceSurface, !pageShows, let webView else { return false }
        return !PageDialogSheet.blocksLoadingCard(on: webView)
    }

    /// Shown now, the card's own ground would be in the page's place: a page not shown yet with no picture to stand in,
    /// or Zigzag's error page. A space swipe draws it so, as the landing shows it.
    var comesOnSurface: Bool {
        if webView != nil { return showsSpaceSurface && !comesUnderPicture }
        return !drawsItself && !SettingsPage.isSettings(url) && !FilePage.isViewer(url) && swipePicture == nil
    }

    /// Its page hasn't shown yet in a web view out of sight, and its picture stands in for it as it comes.
    private var comesUnderPicture: Bool {
        guard let webView, webView.window == nil, !pageShows, !drawsItself, readerWebView == nil else { return false }
        return swipePicture != nil
    }

    /// The picture a space swipe draws the page with: for a page not here yet, only one known to be of its address, as
    /// for the page once it's shown.
    var swipePicture: Any? {
        guard let picture: Any = readySnapshot ?? snapshot else { return nil }
        if webView != nil, pageShows { return picture }
        // Here with only its card in its place: drawn as that.
        if webView?.window != nil, pageHolder?.picture == nil { return nil }
        return Self.picture(of: wakePictured?.url, isOf: url) ? picture : nil
    }

    /// Whether a picture taken of the page at `taken` may stand in for the one at `shown`: the same address, of the
    /// same origin. An address with no origin (about:, data:) says nothing of whose page it was.
    nonisolated static func picture(of taken: URL?, isOf shown: URL?) -> Bool {
        guard let taken, let shown, taken == shown, let origin = SiteOrigin.of(taken) else { return false }
        return origin == SiteOrigin.of(shown)
    }

    private static let afterPresented = NSSelectorFromString("_doAfterNextPresentationUpdate:")

    /// Whether WebKit says when a page has drawn: without it, a hidden page would only show once it finished.
    private static func toldOfPaints(_ webView: WKWebView) -> Bool {
        webView.responds(to: NSSelectorFromString("_setObservedRenderingProgressEvents:"))
    }

    /// Keeps the web view unseen until its page has drawn: a new web view, or a page arriving after an error page.
    private func hidePage(in webView: WKWebView) {
        guard webView === self.webView, Self.toldOfPaints(webView) else { return }
        pageShowTurn += 1
        revealAsked = false
        // Whatever was asked was about the page before.
        asksAboutError = false
        drewWhileAsked = false
        webView.alphaValue = 0
        guard pageShows else { return }
        pageShows = false
        unshownSince = CACurrentMediaTime()
        changed.send(.themeColor)
    }

    /// The picture that stands in for the page while it isn't shown yet: the one drawn ready, else the kept one.
    var wakePicture: CGImage? { readySnapshot ?? snapshot?.cgImage(forProposedRect: nil, context: nil, hints: nil) }

    /// What the picture is of: the address and whether the page was dark, as taken this run or kept with it on disk.
    var wakePictured: (url: URL?, dark: Bool?)? {
        if let pictured { return (pictured.url, snapshotIsDark) }
        guard snapshot != nil, let kept = SnapshotStore.about(id) else { return nil }
        return (kept.url, kept.dark)
    }

    /// A picture standing in for the page came or went: what's in the page's place changed.
    func standInChanged() { changed.send(.themeColor) }

    /// Zigzag's error page came, or a page came where one was: the error page lies on the card's own ground, and a page
    /// arriving after it is unseen until it has drawn, so neither flashes WebKit's white.
    private func errorDocumentCommitted(_ isError: Bool, in webView: WKWebView) {
        guard isError != showsErrorDocument else { return }
        showsErrorDocument = isError
        if !isError { hidePage(in: webView) }
        ErrorPage.showing(isError, in: webView)
        DarkPages.lookChanged(for: webView)
        changed.send(.themeColor)
    }

    /// The page going now is the last one's Back or Forward, whose page WebKit may have kept.
    private var goesBackForward = false
    /// The particular history entry and load that can be replaced if Back or Forward fails.
    private var traversal: (navigation: WKNavigation, item: WKBackForwardListItem)?
    /// Waiting to hear whether the page that came is an error page kept by WebKit, and whether it has drawn meanwhile.
    private var asksAboutError = false, drewWhileAsked = false

    /// A page came where an error page has been: WebKit may have brought that one back, with no load of Zigzag's to know
    /// it by. The document is asked, unseen meanwhile when it was Back or Forward. `settled`: whether it's an error page.
    private func recognizeErrorPage(in webView: WKWebView, _ settled: @escaping (Bool) -> Void) {
        guard ErrorPage.mayReturn(to: webView) else { settled(false); return }
        let commit = documentCommits
        if goesBackForward {
            hidePage(in: webView)
            asksAboutError = true
        }
        ErrorPage.recognize(in: webView) { [weak self, weak webView] isError in
            guard let self, let webView, webView === self.webView, self.documentCommits == commit else { return }
            settled(isError)
            let show = { [weak self, weak webView] in
                guard let self, let webView, webView === self.webView, self.documentCommits == commit else { return }
                let drew = self.drewWhileAsked || isError
                self.asksAboutError = false
                if drew { self.showPage(in: webView) }
            }
            guard isError else { show(); return }
            self.errorDocumentCommitted(true, in: webView)
            if !self.developer.isUnchanged { self.applyDeveloperStateToPage() }
            // In its space's colors as they are now, before it's seen.
            ErrorPage.refreshColors(in: webView, show)
        }
    }

    /// Whatever WebKit says of its drawing, a page that has come is seen after `longestUnshown`.
    private func boundUnshown(in webView: WKWebView) {
        guard webView === self.webView, !pageShows else { return }
        let turn = pageShowTurn, commit = documentCommits
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.longestUnshown) { [weak self, weak webView] in
            // Another page came since: it has its own wait.
            guard let self, let webView, self.documentCommits == commit else { return }
            self.reveal(webView, turn: turn)
        }
    }

    private func reveal(_ webView: WKWebView, turn: Int) {
        guard webView === self.webView, pageShowTurn == turn, !pageShows else { return }
        asksAboutError = false
        if awaitsReload { keepsPlace = false }
        pageShows = true
        unshownSince = nil
        webView.alphaValue = 1
        pageHolder?.endStandIn()
        changed.send(.themeColor)
        // Left before it was seen, and still here: pictured now that it is, unless the next comes first.
        let left = leftUnshown
        leftUnshown = nil
        if let left, left.commit == documentCommits, left.item === webView.backForwardList.currentItem {
            keepPictureForSwipes { [weak self] in self?.documentCommits == left.commit }
        }
    }

    /// A page left before it was shown, with no picture for a swipe back to it yet.
    private var leftUnshown: (item: WKBackForwardListItem, commit: Int)?

    /// Shows the web view once what its page drew is on screen, so its first frame isn't WebKit's blank one.
    private func showPage(in webView: WKWebView) {
        if webView === self.webView, asksAboutError { drewWhileAsked = true; return }
        guard webView === self.webView, !pageShows, !revealAsked, !awaitsReload, !waitsToBePlaced(webView) else { return }
        revealAsked = true
        let turn = pageShowTurn, commit = documentCommits
        let reveal = { [weak self, weak webView] in
            guard let self, let webView else { return }
            // Another page came before this one's frame did: that one is shown once it has drawn.
            guard self.documentCommits == commit else { return }
            self.reveal(webView, turn: turn)
        }
        // Out of sight there's no frame to wait for.
        guard webView.window != nil, webView.responds(to: Self.afterPresented) else { reveal(); return }
        let presented: @convention(block) () -> Void = { MainActor.assumeIsolated { reveal() } }
        webView.perform(Self.afterPresented, with: presented)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { reveal() }
    }

    /// Another page of the same document (`_WKSameDocumentNavigationType`: 0 anchor, 1 push, 2 replace, 3 pop state).
    @objc(_webView:navigation:didSameDocumentNavigation:)
    func webView(_ webView: WKWebView, navigation: WKNavigation?, didSameDocumentNavigation type: Int) {
        (webView as? BrowserWebView)?.swipeNavigator.sameDocumentArrived()
        (webView as? BrowserWebView)?.snapshots.settle()
        movesItself = true
        // A route you take in a single-page site ends the front page's landing, as a link click does (#734).
        if webView === self.webView, frontUntil != nil, let started = frontStartedAt {
            let pressed = (webView as? BrowserWebView)?.pressedAt.map { $0 > started } ?? false
            if FaviconStore.routeEndsLanding(type: type, inputSinceLoad: pressed) { frontUntil = nil }
        }
        // A file page's switch is its own page: its address shows at once, Back's too.
        if webView === self.webView, FilePage.isViewer(webView.url) {
            awaitedLoad = nil
            if webView.url != url { followAddress(of: webView) }
        }
        // A route the page took over itself (the Navigation API) never commits: with no load on its way, it's here (#611).
        // At another address, the awaited load has yet to start.
        if webView === self.webView, addressWaits, !isLeavingPage {
            if (WebKitPrivateAPI.committedURL(of: webView) ?? webView.url) == awaitedLoad?.url { awaitedLoad = nil }
            if webView.url != url { followAddress(of: webView) }
        }
        if type == 3, webView === self.webView, webView === restoredHistory { loadRouteIfNotDrawn(in: webView) }
        // The route's own name has until the swipe's picture goes to come.
        if titleWaits, webView === self.webView {
            DispatchQueue.main.asyncAfter(deadline: .now() + SwipeNavigator.routeWait) { [weak self] in self?.endTitleWait() }
        }
        // Pictured once the route has drawn, and again for one whose content came after its address.
        refreshPictureForSwipes(after: 0.3, 1.2)
    }

    /// Back or Forward in a restored history went to a route: loaded from the site if the page never draws it (#611).
    private func loadRouteIfNotDrawn(in webView: WKWebView) {
        guard let url = webView.url, ["http", "https"].contains(url.scheme?.lowercased()) else { return }
        let commit = documentCommits
        webView.callAsyncJavaScript(RestoredRoutes.missed, arguments: ["wait": RestoredRoutes.wait], in: nil, in: .defaultClient) { [weak self, weak webView] result in
            guard let self, let webView, webView === self.webView, commit == self.documentCommits, webView.url == url, !webView.isLoading,
                  (try? result.get()) as? Bool == true else { return }
            self.loadsRestoredRoute = true
            (webView as? BrowserWebView)?.swipeNavigator.routeLoads()
            webView.reload()
        }
    }

    /// Pictures the page showing now for a swipe back or forward to it later (`SwipeSnapshots`): Reader, a PDF, a
    /// Quick Look document or Settings as they cover it. None if it was pictured at this address within `unlessWithin`,
    /// nor while no swipe can go back or forward (`SwipeNavigator.anyOn`).
    /// `isHere`: whether the page is still the one to picture as the picture comes.
    func keepPictureForSwipes(unlessWithin: TimeInterval? = nil, isHere: (() -> Bool)? = nil) {
        guard SwipeNavigator.anyOn, let webView, let item = webView.backForwardList.currentItem, hasLoadedOnce else { return }
        guard pageShows else { leftUnshown = (item, documentCommits); return }
        let cover = pdfViewer.flatMap { $0.window != nil ? $0.snapshot() : nil }
            ?? quickLookViewer.flatMap { $0.window != nil ? $0.snapshot() : nil }
            ?? settingsView.flatMap { $0.window != nil ? $0.snapshot() : nil }
        let shown = readerWebView.flatMap { $0.window != nil && $0.bounds.width > 0 ? $0 : nil } ?? webView
        let bar = cover == nil && shown === webView ? fileHeader.flatMap { $0.window != nil ? $0.snapshot() : nil } : nil
        webView.snapshots.capture(shown, of: item, at: webView.url, color: pageColor, cover: cover, header: bar, unlessWithin: unlessWithin, isHere: isHere)
    }

    /// A scroll: pictured where it stops, at most once every `SwipeSnapshots.retake` at one address.
    func refreshPictureAfterScroll() {
        guard let webView, let item = webView.backForwardList.currentItem else { return }
        let age = webView.snapshots.age(of: item, at: webView.url) ?? .infinity
        refreshPictureForSwipes(after: max(0.6, SwipeSnapshots.retake - age))
    }

    /// Retakes the page's picture. `keep: false` only refreshes it in memory (a preview being watched, every second)
    /// and leaves the disk alone until `keepSnapshot()`.
    func captureSnapshot(keep: Bool = true, _ completion: (() -> Void)? = nil) {
        Freezes.mark("tab picture")
        guard let webView, webView.window != nil, webView.bounds.width > 0, hasLoadedOnce else { completion?(); return }
        // A PDF's picture is of Zigzag's viewer, as you see it (dark pages and all), not WebKit's underneath.
        // Settings likewise: the picture is of what covers the page, not the empty page under it.
        if let image = pdfViewer.flatMap({ $0.window != nil ? $0.snapshot() : nil }) ?? quickLookViewer.flatMap({ $0.window != nil ? $0.snapshot() : nil })
            ?? settingsView.flatMap({ $0.window != nil ? $0.snapshot() : nil }) {
            snapshot = image
            // Window appearance, as covering views draw in it.
            snapshotIsDark = webView.window?.effectiveAppearance.isDark
            if keep { savePicture() }
            changed.send(.snapshot)
            completion?()
            return
        }
        // Nothing of the page to picture until it shows: the last picture of it stays.
        guard pageShows else { completion?(); return }
        // In Reader, snapshot the article.
        let shown = readerWebView.flatMap { $0.window != nil && $0.bounds.width > 0 ? $0 : nil } ?? webView
        if let color = pageColor { lastPageColor = color }
        // A file's bar is over the page, not in WebKit's picture of it.
        if let fileHeader, fileHeader.window != nil {
            // Drawn again only when the bar has changed: the page is pictured every second while a preview is watched.
            let look = fileHeader.look
            if fileBarPicture == nil || look != fileBarLook {
                fileBarPicture = fileHeader.snapshot()?.cgImage(forProposedRect: nil, context: nil, hints: nil)
                fileBarLook = look
            }
        } else if fileHeader == nil {
            fileBarPicture = nil
            fileBarLook = nil
        }
        let config = WKSnapshotConfiguration()
        config.afterScreenUpdates = false
        // A tab switch shows only a picture of the page itself, not Reader, nor an error page, which is see-through and
        // never stands in for the page at its address.
        let ofError = shown === webView && showsErrorDocument
        // Wider than a picture is kept: taken whole, for a sharp copy too (#1044).
        let isWide = keep && shown === webView && !ofError && shown.bounds.width > PageHolder.pictureWidth
        config.snapshotWidth = NSNumber(value: Double(isWide ? shown.bounds.width : min(shown.bounds.width, PageHolder.pictureWidth)))
        // Named for the page that's here: `url` can be of one still on its way.
        let address = shown === webView && !ofError ? WebKitPrivateAPI.committedURL(of: webView) : nil
        let showTurn = pageShowTurn
        let taken = Date()
        // The last picture no longer shows the page as it is until this one is done.
        pictured = nil
        picturesAsked += 1
        let commits = pageCommits
        let inReader = shown !== webView
        shown.takeSnapshot(with: config, completionHandler: SnapshotReply.later { [weak self] image in
            guard let self else { completion?(); return }
            // Gone from view meanwhile (it stopped, another came): the picture may be of a blank page.
            guard let image, inReader || showTurn == self.pageShowTurn else { self.picturesAsked -= 1; completion?(); return }
            let window = (inReader ? self.readerWebView : self.webView)?.window
            let about = isWide ? SnapshotStore.Kept(url: address, dark: self.webView?.effectiveAppearance.isDark, stamp: UUID().uuidString) : nil
            // WebKit's picture is read back and converted the first time it's drawn: done here, off the main thread.
            self.settlePicture(image, in: window, sharp: about) { picture in
                self.picturesAsked -= 1
                self.snapshot = picture.image
                self.readySnapshot = picture.ready
                // A page that arrived or finished loading out of sight meanwhile isn't the one pictured.
                if let address, commits == self.pageCommits { self.pictured = (address, taken) }
                self.pictureIsOfError = ofError
                if let sharp = picture.sharp, let stamp = about?.stamp, commits == self.pageCommits {
                    self.sharpCopy = self.isPrivate ? .inMemory(sharp) : .onDisk(stamp: stamp)
                }
                if keep { self.savePicture(sharp: picture.sharp) }
                self.changed.send(.snapshot)
                completion?()
            } dropped: { self.picturesAsked -= 1; completion?() }
        })
    }

    /// `image` drawn into a plain bitmap off the main thread, then `use`d, unless a newer picture came meanwhile.
    /// `sharp`: what a wide one is of; it's brought down to `PageHolder.pictureWidth`, and comes with a compressed copy at its own size.
    private func settlePicture(_ image: NSImage, in window: NSWindow?, sharp: SnapshotStore.Kept? = nil,
                               use: @escaping @MainActor ((image: NSImage, ready: CGImage, sharp: Data?)) -> Void,
                               dropped: @escaping @MainActor () -> Void) {
        pictureTurn += 1
        let turn = pictureTurn
        let settled: @MainActor (NSImage?, CGImage?, Data?) -> Void = { [weak self] picture, ready, sharp in
            guard let self, self.pictureTurn == turn, let picture, let ready else { dropped(); return }
            use((picture, ready, sharp))
        }
        if let sharp {
            ReadyPictures.settle(wide: image, to: PageHolder.pictureWidth, about: sharp, in: window, completion: settled)
        } else {
            ReadyPictures.settle(image, in: window) { settled($0, $1, nil) }
        }
    }

    /// Counts pages arriving, so a picture asked for before one isn't taken as the new page's.
    private var pageCommits = 0

    /// The picture no longer shows the page as it is: a tab switch won't put it over the page.
    private func forgetPictured() {
        pageCommits += 1
        pictured = nil
    }

    /// Writes the picture to disk, unless the tab is private.
    private func savePicture(sharp: Data? = nil) {
        guard let snapshot, !isPrivate else { return }
        // What it's of goes with it, so after a relaunch it stands in only for that page (#1029).
        // An error page is see-through and a JPEG isn't: it's kept on its space's color.
        let ground = pictureIsOfError ? Library.shared.space(spaceID).map { $0.inOwnLook($0.background) } : nil
        var stamp: String?
        if case .onDisk(let kept) = sharpCopy { stamp = kept }
        SnapshotStore.save(snapshot, for: id, of: pictured?.url, dark: snapshotIsDark, on: ground, stamp: stamp, sharp: stamp == nil ? nil : sharp)
    }

    /// The full-size copy of `wakePicture`, decoded off the main thread for `window`; nil when there's none of it.
    func wakeSharpPicture(in window: NSWindow, _ use: @escaping @MainActor (CGImage) -> Void) {
        let data: Data?, stamp: String?
        switch sharpCopy {
        case .none: return
        case .asKept: (data, stamp) = (nil, SnapshotStore.about(id)?.stamp)
        case .onDisk(let kept): (data, stamp) = (nil, kept)
        case .inMemory(let kept): (data, stamp) = (kept, nil)
        }
        let turn = pictureTurn, id = id, space = ReadyPictures.colorSpace(of: window)
        nonisolated(unsafe) let use = use
        DispatchQueue.global(qos: .userInitiated).async {
            guard let kept = data ?? stamp.flatMap({ SnapshotStore.sharp(id, stamp: $0) }),
                  let source = CGImageSourceCreateWithData(kept as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  let ready = ReadyPictures.render(image, width: nil, in: space) else { return }
            nonisolated(unsafe) let picture = ready
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { if self?.pictureTurn == turn { use(picture) } }
            }
        }
    }

    /// The bytes its drawn picture takes: `readySnapshot`, else `snapshot` unless it's kept compressed.
    var drawnPictureBytes: Int {
        if let readySnapshot { return readySnapshot.bytesPerRow * readySnapshot.height }
        guard let snapshot, snapshot !== packedSnapshot else { return 0 }
        return SnapshotStore.bytes(of: snapshot)
    }

    /// Whether its picture is being packed, or couldn't be.
    var pictureIsPacking: Bool { packingTurn == pictureTurn }
    /// Whether `TabPictures` may pack its picture: its page is out of sight, no swipe may show it at once, and it isn't
    /// being packed already.
    var pictureCanBePacked: Bool {
        webView?.window == nil && !pictureIsPacking && drawnPictureBytes > 0 && !TabPictures.keepsDrawn(self)
    }
    /// Whether its picture could stand in for its page on a tab switch (`PageHolder.cover`).
    var pictureCanStandIn: Bool { webView != nil && pictured != nil }
    /// The `pictureTurn` whose picture is being packed, or couldn't be.
    private var packingTurn: Int?
    /// Used again: a packing under way leaves the picture drawn.
    func keepPicture() { packingTurn = nil }

    /// Swaps the drawn picture for a compressed copy, made off the main thread: a JPEG, or a PNG for one with
    /// see-through parts. Where and when it was taken stay, so it stands in again once it's drawn (`prepareReadySnapshot`).
    func packPicture() {
        guard pictureCanBePacked, let snapshot else { return }
        // Drawn from a compressed one already: that's kept, and the drawn copy goes.
        if snapshot === packedSnapshot {
            readySnapshot = nil
            TabPictures.note(self)
            return
        }
        guard let source = readySnapshot ?? snapshot.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let turn = pictureTurn, size = snapshot.size
        packingTurn = turn
        nonisolated(unsafe) let bitmap = source
        DispatchQueue.global(qos: .utility).async {
            let packed = SwipeSnapshots.pack(bitmap) ?? Self.packLosslessly(bitmap), blank = TabThumbnailView.isBlank(bitmap)
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    // A newer picture, or the tab used again meanwhile (`TabPictures.note`): it stays drawn.
                    guard let self, self.pictureTurn == turn, self.packingTurn == turn else { return }
                    // Come into sight meanwhile: it stays drawn. One that couldn't be compressed isn't tried again.
                    guard self.webView?.window == nil, !TabPictures.keepsDrawn(self) else { self.packingTurn = nil; return }
                    guard let packed, let image = NSImage(data: packed) else { return }
                    image.size = size
                    TabThumbnailView.remember(image, blank: blank)
                    let dark = self.snapshotIsDark, pictured = self.pictured, ofError = self.pictureIsOfError, sharp = self.sharpCopy
                    ReadyPictures.carry(from: self.snapshot, to: image)
                    self.packedSnapshot = image
                    self.snapshot = image
                    self.snapshotIsDark = dark
                    self.pictured = pictured
                    self.pictureIsOfError = ofError
                    self.sharpCopy = sharp
                    SnapshotStore.letGo(self.id)
                }
            }
        }
    }

    /// `image` as a PNG. Off the main thread.
    nonisolated private static func packLosslessly(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// Makes `readySnapshot` in the background if it isn't ready (a picture read from disk, or of a PDF or Settings).
    /// One already ready counts as just used, so it isn't packed while it's about to show.
    func prepareReadySnapshot() {
        if readySnapshot != nil { TabPictures.note(self) }
        guard readySnapshot == nil, let snapshot else { return }
        ReadyPictures.settle(snapshot, in: webView?.window) { [weak self] _, ready in
            guard let self, self.snapshot === snapshot, self.readySnapshot == nil else { return }
            self.readySnapshot = ready
        }
    }

    #if DEBUG
    /// Gives the tab `image` as its picture, as one read from disk is: not ready until it's prepared.
    func debugUseSnapshot(_ image: NSImage?) {
        packedSnapshot = image
        snapshot = image
        if image != nil, let url { pictured = (url, Date()) }
    }
    /// Gives the tab `image` as a picture just taken: drawn, and ready.
    func debugTakePicture(_ image: NSImage) {
        snapshot = image
        readySnapshot = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        if let url { pictured = (url, Date()) }
    }
    /// Marks the page as an article, as Reader's check finds one.
    func debugSetArticle(_ on: Bool) { isArticle = on }
    /// Makes the picture a tab switch would show `seconds` older.
    func debugAgePicture(by seconds: TimeInterval) { if let pictured { self.pictured = (pictured.url, pictured.at.addingTimeInterval(-seconds)) } }
    #endif

    /// A page that has only ever loaded out of sight (opened in the background) has no picture: WebKit draws it
    /// only in a window. Its holder is put in `host` for a moment, at `size`, under everything else, to be drawn and
    /// pictured, then let go, unless something else took it meanwhile (you went to its tab).
    func captureSnapshotOutOfSight(in host: NSView, size: NSSize, _ completion: @escaping () -> Void) {
        // Settings or the PDF viewer over the page: briefly placed in the window so it draws in the window's
        // appearance.
        let cover: NSView? = pdfViewer ?? quickLookViewer ?? settingsView
        if let cover, cover.window == nil, host.window != nil, size.width > 0, size.height > 0 {
            let home = cover.superview, frame = cover.frame, resizing = cover.autoresizingMask
            let above = home.flatMap { home in home.subviews.firstIndex(of: cover).map { home.subviews.dropFirst($0 + 1).first } } ?? nil
            cover.autoresizingMask = []
            cover.frame = NSRect(origin: .zero, size: size)
            host.addSubview(cover)
            cover.layoutSubtreeIfNeeded()
            let image = pdfViewer?.snapshot() ?? quickLookViewer?.snapshot() ?? settingsView?.snapshot()
            cover.removeFromSuperview()
            if let above { home?.addSubview(cover, positioned: .below, relativeTo: above) } else { home?.addSubview(cover) }
            cover.frame = frame
            cover.autoresizingMask = resizing
            if let image {
                snapshot = image
                snapshotIsDark = host.effectiveAppearance.isDark
                savePicture()
                changed.send(.snapshot)
            }
            completion()
            return
        }
        guard let webView, pageShows, let letGo = holdOutOfSight(in: host, size: size) else {
            completion()
            return
        }
        let config = WKSnapshotConfiguration()
        config.afterScreenUpdates = true
        config.snapshotWidth = NSNumber(value: Double(min(size.width, 1280)))
        // A moment in the window first, for it to draw.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self, weak webView] in
            guard let self, let webView, webView.window != nil else { letGo(); completion(); return }
            // Read while still in the window: the page's own appearance (Dark Pages sets one) or the window's.
            let dark = webView.effectiveAppearance.isDark
            webView.takeSnapshot(with: config, completionHandler: SnapshotReply.later { [weak self, weak host] image in
                letGo()
                guard let self, let image else { completion(); return }
                self.settlePicture(image, in: host?.window) { picture in
                    if !TabThumbnailView.isBlank(picture.image) {
                        self.snapshot = picture.image
                        self.readySnapshot = picture.ready
                        self.snapshotIsDark = dark
                        self.savePicture()
                        self.changed.send(.snapshot)
                    }
                    completion()
                } dropped: { completion() }
            })
        }
    }

    /// Holds on its page out of sight, where it's held, which placement it is, and its holder's old mask.
    private var outOfSightHolds = 0
    private weak var outOfSightHost: NSView?
    private var outOfSightSetting = 0
    private var resizingBeforeHold: NSView.AutoresizingMask = []
    private var shownBeforeHold = false
    /// Its page is in a window only to be drawn unseen (`holdOutOfSight`), not on show.
    var isHeldOutOfSight: Bool { outOfSightHolds > 0 && pageHolder?.superview === outOfSightHost }

    /// Puts its page in `host` to draw unseen; the last release frees it. Nil with no page or one in a window.
    func holdOutOfSight(in host: NSView, size: NSSize) -> (() -> Void)? {
        guard let webView, let holder = pageHolder, webView.superview === holder, hasLoadedOnce,
              host.window != nil, size.width > 0, size.height > 0 else { return nil }
        if holder.superview === host, outOfSightHolds > 0 {
            outOfSightHolds += 1
        } else {
            guard webView.window == nil else { return nil }
            resizingBeforeHold = holder.autoresizingMask
            holder.autoresizingMask = []
            holder.frame = NSRect(origin: .zero, size: size)
            shownBeforeHold = webView.hasBeenShown
            outOfSightHolds = 1
            outOfSightHost = host
            host.addSubview(holder)
            outOfSightSetting += 1
        }
        let setting = outOfSightSetting
        return { [weak self, weak holder, weak host, weak webView] in
            guard let self, setting == self.outOfSightSetting else { return }
            self.outOfSightHolds = max(0, self.outOfSightHolds - 1)
            guard self.outOfSightHolds == 0, let holder, let host, holder.superview === host else { return }
            holder.removeFromSuperview()
            holder.autoresizingMask = self.resizingBeforeHold
            webView?.hasBeenShown = self.shownBeforeHold
        }
    }

    /// Whether the overview should picture a page out of sight: it has a live page that's loaded, it isn't on
    /// screen, and it has no picture yet.
    nonisolated static func needsPictureOutOfSight(hasWebView: Bool, onScreen: Bool, loaded: Bool, hasPicture: Bool) -> Bool {
        hasWebView && !onScreen && loaded && !hasPicture
    }

    /// Whether the snapshot was taken in the other appearance. Unknown counts as current.
    nonisolated static func pictureIsStale(takenDark: Bool?, dark: Bool) -> Bool {
        takenDark.map { $0 != dark } ?? false
    }

    /// Compared with the page's appearance (app or Dark Pages), or the window's when Settings or the PDF viewer covers
    /// it.
    func snapshotIsStale(windowDark: Bool) -> Bool {
        let covered = pdfViewer != nil || quickLookViewer != nil || settingsView != nil
        let dark = covered ? windowDark : webView?.effectiveAppearance.isDark ?? windowDark
        return Self.pictureIsStale(takenDark: snapshotIsDark, dark: dark)
    }

    /// Saves the picture last taken in memory only, so it's there after a relaunch.
    func keepSnapshot() {
        savePicture()
    }

    /// The address last written to history, so a load and its address change count as one visit.
    private var lastRecorded: URL?
    /// The address an error page is showing for ("Can't find…"): not a visit, so not history or a suggestion.
    private var errorShownFor: URL?
    /// Only showing an error page ("Can't find…") for where it tried to go: there's no page to go back to.
    var showsErrorPage: Bool { url != nil && url == errorShownFor }

    /// `countsVisit`: false for same-document URL changes; kept in history without raising its rank.
    private func recordHistory(_ url: URL, title: String?, countsVisit: Bool = true) {
        // Zigzag's own pages (History, Settings) aren't visits, and neither is a page that failed to load.
        // A file in one of Zigzag's viewers is remembered at its own address.
        let url = FilePages.source(of: url)?.withoutFragment ?? url
        guard !isPrivate, url != lastRecorded, url != errorShownFor, !HistoryPage.isInternal(url) else { return }
        lastRecorded = url
        // PDFs have no title; use the response name (`pdfName`).
        let named = (title ?? "").isEmpty && pdfResponseURL == url ? pdfName(of: url) : title
        profile.history.recordVisit(url: url, title: named, count: Self.visitCount(countsVisit: countsVisit))
    }

    /// Written once the title settles: a page that counts in its title ("(3) Inbox") isn't a database write every second.
    private func recordTitle(_ title: String, for url: URL) {
        // An error page's title is its site's name.
        guard !isPrivate, url != errorShownFor else { return }
        if let waiting = titleWrite {
            // For a page since left, it has settled.
            if waiting.url != url { waiting.work.perform() }
            waiting.work.cancel()
        }
        let history = profile.history
        let work = DispatchWorkItem { [weak self] in
            self?.titleWrite = nil
            history.updateTitle(title, for: url)
        }
        titleWrite = (url, work)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    /// 1 for a load, 0 for a same-document change.
    static func visitCount(countsVisit: Bool) -> Int { countsVisit ? 1 : 0 }

    // MARK: Observation

    private func observe(_ webView: BrowserWebView) {
        // A new page process starts unmuted, so nothing of yours to keep.
        cameraMutedByYou = false
        microphoneMutedByYou = false
        observations = [
            webView.observe(\.title, options: [.new]) { [weak self] wv, _ in
                MainActor.assumeIsolated {
                    guard let self, let title = wv.title, !title.isEmpty, !self.titleWaits else { return }
                    // A PDF that names itself keeps that name over WebKit's (its file name, or nothing).
                    if let viewer = self.pdfViewer, viewer.documentTitle != nil, viewer.url == wv.url { return }
                    self.titleIsPageBefores = false
                    self.title = title
                    self.changed.send(.title)
                    // The page shown: `url` can already be the next one's.
                    if let url = WebKitPrivateAPI.committedURL(of: wv) ?? wv.url { self.recordTitle(title, for: url) }
                }
            },
            webView.observe(\.url, options: [.new]) { [weak self] wv, _ in
                MainActor.assumeIsolated {
                    // A page sending the tab somewhere: the address stays on the page you see until the new one
                    // arrives, so a navigation that never completes can't show another site's name over this page.
                    // In a tab its opener can script, Zigzag's own load waits too: WebKit names it before it starts.
                    // What you chose for this tab with the developer tools is for a development page: the page the
                    // web view is going to gets it, or goes without, before it starts.
                    if let self, !self.developer.isUnchanged { self.applyDeveloperState() }
                    guard let self, !(self.addressWaits && wv.isLoading), !(self.openedByPage && self.ownLoadPending != nil) else { return }
                    self.followAddress(of: wv)
                }
            },
            webView.observe(\.isLoading, options: [.new]) { [weak self] wv, _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    // A load started over an unshown page is a wait of its own.
                    if wv.isLoading, !self.isLoading, !self.pageShows { self.unshownSince = CACurrentMediaTime() }
                    self.isLoading = wv.isLoading
                    // Nothing on its way any more (a download, a load that stopped without a word).
                    if !wv.isLoading { self.isLeavingPage = false }
                    // Load ended: start the usual grace period (`settleLandingIfLoading`).
                    if !wv.isLoading, self.landingUntil == .distantFuture { self.landingUntil = Date().addingTimeInterval(8) }
                    if !wv.isLoading, self.frontUntil == .distantFuture { self.frontUntil = Date().addingTimeInterval(8) }
                    self.changed.send(.loading)
                    // Back and Forward can bring a PDF back from memory without a finished load: check here too.
                    if !wv.isLoading { self.checkForPDF(wv) }
                }
            },
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.progress = wv.estimatedProgress
                    self.changed.send(.progress)
                }
            },
            webView.observe(\.canGoBack, options: [.new]) { [weak self] wv, _ in
                MainActor.assumeIsolated {
                    self?.canGoBack = wv.canGoBack
                    self?.changed.send(.navigation)
                }
            },
            webView.observe(\.canGoForward, options: [.new]) { [weak self] wv, _ in
                MainActor.assumeIsolated {
                    self?.canGoForward = wv.canGoForward
                    self?.changed.send(.navigation)
                }
            },
            // The page's certificate came (or changed): the address says whether it's one let through on the warning.
            webView.observe(\.serverTrust, options: [.new]) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.changed.send(.navigation) }
            },
            webView.observe(\.cameraCaptureState, options: [.new]) { [weak self] webView, _ in
                MainActor.assumeIsolated {
                    self?.keepYourMute(webView)
                    self?.changed.send(.capture)
                    self?.refreshCaptureOnly()
                }
            },
            webView.observe(\.microphoneCaptureState, options: [.new]) { [weak self] webView, _ in
                MainActor.assumeIsolated {
                    self?.keepYourMute(webView)
                    self?.changed.send(.capture)
                    self?.refreshCaptureOnly()
                }
            },
            webView.observe(\.themeColor, options: [.new]) { [weak self] wv, _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.themeColor = wv.themeColor
                    self.changed.send(.themeColor)
                }
            },
            // A page that turns dark after it loads (Gmail): the bar above the page follows its color.
            webView.observe(\.underPageBackgroundColor, options: [.new]) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.changed.send(.themeColor) }
            },
        ]
        if webView.responds(to: NSSelectorFromString("_isPlayingAudio")) {
            webView.addObserver(self, forKeyPath: "_isPlayingAudio", options: [.new], context: nil)
            observingAudio = true
        }
        let heard = { [weak self, weak webView] (page: WKWebView) in
            guard let self, let webView, page === webView, self.webView === webView else { return }
            self.refreshCaptureOnly()
        }
        // VoiceOver presses a page's button without a click on the web view.
        let refused = { [weak self, weak webView] (page: WKWebView) in
            guard let self, let webView, page === webView, self.webView === webView, webView.window != nil else { return }
            self.givePlaybackBack(refused: true)
        }
        captureSoundTokens = [CaptureSound.shared.changed.observe(heard), PageVideos.shared.reported.observe(heard),
                              CaptureSound.shared.refused.observe(refused)]
        watchVideos(of: webView)
    }

    override nonisolated func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        guard keyPath == "_isPlayingAudio" else { return }
        let playing = (change?[.newKey] as? Bool) ?? false
        MainActor.assumeIsolated {
            self.refreshSound(webKit: playing)
            if playing, let webView = self.webView { PageVideos.shared.look(in: webView) }
        }
    }

    /// Plays sound while WebKit says so, unless that sound came from a video or audio that has stopped (`PageSound`).
    private func refreshSound(webKit: Bool? = nil) {
        soundWait?.cancel()
        soundWait = nil
        guard let webView else { return }
        let media = PageVideos.shared.playsSound(in: webView)
        let (playing, recheck) = sound.update(webKit: webKit ?? sound.webKit, media: media)
        if let recheck {
            let wait = DispatchWorkItem { [weak self] in self?.refreshSound() }
            soundWait = wait
            DispatchQueue.main.asyncAfter(deadline: .now() + recheck, execute: wait)
        }
        guard playing != isPlayingAudio else { return }
        isPlayingAudio = playing
        refreshCoverWatch()
        changed.send(.audio)
    }

    /// Whether all the page plays is its own capture changed: Now Playing hears of it as of any sound.
    private func refreshCaptureOnly() {
        let only = webView.map { CaptureSound.shared.playsOnlyCapture(in: $0) } ?? false
        guard only != playsOnlyItsCapture else { return }
        playsOnlyItsCapture = only
        changed.send(.audio)
    }

    // MARK: Covered windows

    /// Whether WebKit hides a page whose window is covered or on another desktop. Debug builds never let it, so
    /// scripted screenshots capture pages behind other apps; ZIGZAG_REAL_OCCLUSION=1 keeps it, as release builds have it.
    static let watchesCover: Bool = {
        #if DEBUG
        return ProcessInfo.processInfo.environment["ZIGZAG_REAL_OCCLUSION"] == "1"
        #else
        return true
        #endif
    }()

    /// Never for AI apps' pages, which run as if seen.
    var watchesCover: Bool { Self.watchesCover && !profile.isHeadless }

    static func setWatchesCover(_ on: Bool, of webView: WKWebView) {
        let occlusion = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
        guard webView.responds(to: occlusion) else { return }
        typealias SetBool = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(webView.method(for: occlusion), to: SetBool.self)(webView, occlusion, on)
    }

    /// The wait, once the page stops playing, before a covered window hides it again.
    private var coverWait: DispatchWorkItem?
    /// A covered window doesn't hide the page now (`ignoresCover`).
    private var ignoresCover = false
    /// When its sound stopped, while a covered window still doesn't hide it.
    private var soundStopped: Date?
    /// The page's videos and sound: a covered window hides it again while a video plays; its sound may be over.
    private var videosToken: SignalToken?

    /// A page playing sound with no video showing (a music player) stays on screen to WebKit while its window is
    /// covered (an installed app's behind other apps, most often), and for a while after it stops, so a playlist's
    /// next song can load and start (#199). `_isPlayingAudio` leaves out a silent Web Audio graph.
    private func refreshCoverWatch() {
        guard watchesCover, let webView else { return }
        coverWait?.cancel()
        coverWait = nil
        let video = PageVideos.shared.playing(in: webView, any: true) != nil
        if isPlayingAudio, !video { soundStopped = nil } else if ignoresCover, soundStopped == nil { soundStopped = Date() }
        let quiet = soundStopped.map { Date().timeIntervalSince($0) }
        let ignores = MiniPlayerLayout.ignoresCover(playingSound: isPlayingAudio, showingVideo: video, quiet: quiet)
        if ignores != ignoresCover {
            ignoresCover = ignores
            Self.setWatchesCover(!ignores, of: webView)
        }
        guard ignores else { soundStopped = nil; return }
        guard let quiet else { return }
        let wait = DispatchWorkItem { [weak self] in self?.refreshCoverWatch() }
        coverWait = wait
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, MiniPlayerLayout.nextItemWait - quiet), execute: wait)
    }

    private func watchVideos(of webView: BrowserWebView) {
        guard watchesCover else { return }
        videosToken = PageVideos.shared.reported.observe { [weak self, weak webView] page in
            guard let self, let webView, page === webView, self.webView === webView else { return }
            // Many frames reporting at once: looked at once.
            self.videosReported.schedule { [weak self] in
                self?.refreshSound()
                self?.refreshCoverWatch()
            }
        }
    }

    /// The page and icon links the tab's icon came from, so the second look at the same page (on commit, then on
    /// finish) doesn't fetch and save it again, which redraws every window's sidebar.
    private var iconSource: (page: URL, links: [[String: String]])?
    /// The site whose page was last committed here, so a private tab keeps its zoom from page to page on it.
    private var zoomHost: String?

    /// Gives the tab back the whole-page zoom an ended section was laid over. In a private tab that zoom is the
    /// unsaved one for the section's site, so a later page on the same site keeps it instead of the saved site zoom.
    func restoreSectionZoom(_ zoom: CGFloat, for url: URL?) {
        if let webView, abs(webView.pageZoom - zoom) > 0.0001 { webView.pageZoom = zoom }
        if isPrivate, let url { zoomHost = HistoryStore.normalizedHost(url) }
    }
    /// The page last committed here: the site the tab's icon belongs to.
    private var committedURL: URL? { didSet { refreshDevelopment() } }

    /// Tab icon while an error page is shown: a warning, never the previous page's or site's icon.
    static let errorPageIcon = Tokens.Symbol.image("exclamationmark.triangle", size: Tokens.Symbol.row)

    /// Warning for an error page, else the site's cached icon.
    static func immediateIcon(for url: URL, errorPage: Bool) -> NSImage? {
        errorPage ? errorPageIcon : FaviconStore.shared.cachedIcon(for: url)
    }

    /// Whether the icon stays as a new page commits: only on the same site (www. or not, on its own port). The first
    /// page committed in a tab keeps the icon it was restored with.
    nonisolated static func keepsIcon(from previous: URL?, to committed: URL) -> Bool {
        guard let previous else { return true }
        func site(_ url: URL) -> String { FaviconStore.siteKey(for: url) ?? url.scheme ?? "" }
        return site(previous) == site(committed)
    }
    /// The title waiting to go into History, a moment after the page last changed it, and that page's address.
    private var titleWrite: (url: URL, work: DispatchWorkItem)?

    /// The page changed its icon links (a light or dark swap): read them again.
    func pageIconsChanged() { refreshFavicon() }

    fileprivate func refreshFavicon() {
        guard let webView, let pageURL = webView.url else { return }
        // Error pages keep the warning.
        if showsErrorPage {
            favicon = Self.immediateIcon(for: pageURL, errorPage: true)
            changed.send(.favicon)
            return
        }
        // Private tabs only use icons already saved from normal browsing; they never fetch or save one.
        // A file on this Mac wears its own icon, never one of a page's.
        if isPrivate || pageURL.isFileURL || Self.isExtensionPage(pageURL) || HistoryPage.isInternal(pageURL) {
            favicon = FaviconStore.shared.cachedIcon(for: pageURL)
            changed.send(.favicon)
            return
        }
        // Read now: the tab may have closed or gone to sleep by the time its page answers.
        let store = webView.configuration.websiteDataStore
        webView.runOwnScript(PageScripts.iconLinks) { [weak self] answer in
            MainActor.assumeIsolated {
                let links = ((try? answer.get()) as? [[String: String]]) ?? []
                if let self, self.favicon != nil, let source = self.iconSource, source.page == pageURL, source.links == links { return }
                let fromFront = self?.landedFromFront(pageURL) ?? false
                let route = ProfileProxy.pageFetchRoute(in: store, for: pageURL)
                FaviconStore.shared.resolve(pageURL: pageURL, links: links, fromFront: fromFront, route: route) { image in
                    guard let self, let image, let shown = self.url,
                          FaviconStore.siteKey(for: shown) == FaviconStore.siteKey(for: pageURL), !self.showsErrorPage else { return }
                    self.iconSource = (pageURL, links)
                    self.favicon = image
                    self.changed.send(.favicon)
                }
            }
        }
    }
}

// MARK: - WKNavigationDelegate

extension Tab: WKNavigationDelegate {
    /// The AMO page being read, when the address is one. Asked for as Firefox so the store's own button offers the
    /// add-on ("Add to Firefox" → hand over the .xpi) instead of a browser download.
    nonisolated static func addonsPage(_ url: URL) -> URL? {
        guard let host = url.host(), ExtensionStore.addonsHost(host),
              url.scheme?.lowercased() == "https", url.port == nil || url.port == 443 else { return nil }
        return url
    }

    /// A checked Add to Firefox click goes straight to the install sheet, unless downloads from AMO are kept blocked.
    nonisolated static func skipsDownloadQuestion(kept: Bool?) -> Bool { kept != false }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, preferences: WKWebpagePreferences) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        // The page about to be left is pictured as it is now, before anything of the next one shows. Back and Forward
        // picture it before going: by now WebKit's history is already at the page gone to (#611). One that would send a
        // form again comes here as that instead.
        if navigationAction.targetFrame?.isMainFrame == true, ![.backForward, .formResubmitted].contains(navigationAction.navigationType) { keepPictureForSwipes() }
        if webView === self.webView, navigationAction.targetFrame?.isMainFrame == true {
            goesBackForward = navigationAction.navigationType == .backForward
            traversal = nil
        }
        // The last session's session cookies go back in before its first request, and those an ended network process took.
        let dataStore = webView.configuration.websiteDataStore
        NetworkProcessCookies.check(dataStore)
        if SessionCookies.isRestoring(dataStore) { await SessionCookies.ready(dataStore) }
        let decidesMainFrame = navigationAction.targetFrame?.isMainFrame == true
        let navigation = decidesMainFrame ? WebKitPrivateAPI.mainFrameNavigation(of: navigationAction) : nil
        let isLoadedAgain = navigation != nil && navigation === loadedAgain?.load
        let userInitiated = PopupNotice.isUserInitiated(navigationAction) || (isLoadedAgain && loadedAgain?.clicked == true)
        // The own load ends at the next main-frame decision so it never lingers. Only a decision for its URL counts as
        // own.
        defer { if decidesMainFrame { pendingLoadWaits = false } }
        let ownSender = decidesMainFrame ? Self.ownSender(of: ownLoadPending, for: navigationAction.request.url) : nil
        let ownLoad = ownSender != nil
        let keyHistory = navigationAction.navigationType == .backForward && keyHistoryTarget.map {
            $0.url == navigationAction.request.url && ProcessInfo.processInfo.systemUptime < $0.until
        } == true
        let ownHistory = decidesMainFrame && (ownHistoryTarget != nil && navigationAction.request.url == ownHistoryTarget || keyHistory)
        if decidesMainFrame {
            downloads.noteMainFrame(WebKitPrivateAPI.mainFrameNavigation(of: navigationAction), to: navigationAction.request.url, in: webView,
                                    by: ownLoad ? PageLink() : PageLink(site: SiteOrigin.of(navigationAction.sourceFrame.securityOrigin),
                                                                        wasClicked: userInitiated))
            // A link to a file the viewer couldn't show tries the viewer again (#748).
            if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url { fileViewerFailures.remove(url.withoutFragment) }
            // A route loaded because its page never drew it never sends a form again.
            if loadsRestoredRoute {
                loadsRestoredRoute = false
                if PageDialogs.sendsFormAgain(navigationAction) {
                    (webView as? BrowserWebView)?.swipeNavigator.pageArrived()
                    return (.cancel, preferences)
                }
            }
            // WebKit brings a restored page back from its cache, however old.
            if restoredPage == .waiting {
                restoredPage = Self.revalidatesRestoredPage(url: navigationAction.request.url, method: navigationAction.request.httpMethod,
                                                            type: navigationAction.navigationType) ? .reloads : nil
            } else {
                restoredPage = nil
            }
            // A click on AMO's file, read from the page it was made on; any navigation to something else ends it.
            if let click = ExtensionStore.AddonsClick(target: navigationAction.request.url, page: webView.url ?? url, userInitiated: userInitiated) {
                addonsClick = click
            } else if addonsClick?.covers(navigationAction.request.url) != true {
                addonsClick = nil
            }
            // Reset per navigation; redirects keep it. A rule's own load can't be taken by a rule, as a page or a
            // download.
            declinedRuleDownload = false
            if ownSender == .rule {
                openedByRule = true
                ruleOpenedURL = navigationAction.request.url
            } else if [.linkActivated, .formSubmitted, .backForward, .reload].contains(navigationAction.navigationType) {
                openedByRule = false
            }
            // A new click re-asks even for a just-declined address.
            if userInitiated, navigationAction.navigationType == .linkActivated { ruleDeclinedURL = nil }
            ownLoadPending = nil
            ownHistoryTarget = nil
            keyHistoryTarget = nil
            // The http fallback ends when the main frame goes elsewhere.
            if let pending = pendingHTTPFallback, !(navigationAction.request.url.map { Self.sameAddress(pending.secure, $0) } ?? false) {
                pendingHTTPFallback = nil
            }
            // A form is sent again only once you say so. Going anywhere else takes the question away.
            if PageDialogs.sendsFormAgain(navigationAction) {
                // A swipe's picture would lie over the question.
                (webView as? BrowserWebView)?.swipeNavigator.pageArrived()
                noteUnanswered(.resend)
                let sends = await PageDialogs.sendFormAgain(webView, window: promptWindow)
                if sends != true {
                    if sends == false { formNotSent(to: navigationAction.request.url, in: webView) }
                    return (.cancel, preferences)
                }
            } else {
                PageDialogs.endFormQuestion(webView, overtaken: true)
            }
        }
        if let frame = navigationAction.targetFrame, !frame.isMainFrame {
            downloads.noteFrame(navigatingTo: navigationAction.request.url, from: SiteOrigin.of(frame.securityOrigin))
        }
        // Clicked downloads save. Script-started ones save too, but not a burst (`DownloadPolicy`); a click or key in
        // the page since the last one lets the next through.
        if let policy = downloads.decide(shouldDownload: navigationAction.shouldPerformDownload, clicked: userInitiated || ownLoad,
                                         isMainFrame: navigationAction.targetFrame?.isMainFrame ?? true,
                                         lastInput: DownloadPolicy.lastInput(in: webView)) {
            // Clicked again while the server is still answering the first: that one is shown, not a second (#648).
            if policy == .download, let target = navigationAction.request.url,
               DownloadManager.shared.bringForwardStarting(target, in: webView) {
                return (.cancel, preferences)
            }
            // A download rule may take it; then WebKit makes no download.
            if policy == .download, let target = navigationAction.request.url,
               await handOffIfWanted(target, request: navigationAction.request, appliesToLinks: false, webView: webView,
                                     wasClicked: userInitiated,
                                     pageOrigin: askingOrigin(navigationAction, webView: webView)) {
                return (.cancel, preferences)
            }
            // No rule: ask once per site whether it may download. Unprompted downloads never ask, but a stored answer
            // applies.
            if policy == .download, let target = navigationAction.request.url,
               await !mayDownload(target, in: webView, retry: navigationAction.request, asking: userInitiated || ownLoad,
                                  frameSites: navigationAction.targetFrame?.isMainFrame == false ? downloads.frameSites(for: target) : []) {
                return (.cancel, preferences)
            }
            if policy == .cancel {
                // Unprompted download. Allow Once re-requests it from the page to provide the gesture; a request that
                // can't be repeated (POST) leaves the notice as is.
                let origin = SiteOrigin.of(webView.url) ?? SiteOrigin.of(navigationAction.request.url)
                // Never asked: Allow Once refetches without storing an answer.
                refusedDownload(in: webView, action: origin.flatMap {
                    askAgain(origin: $0, request: navigationAction.request, in: webView, keepAnswer: false)
                })
            }
            return (policy, preferences)
        }

        guard let url = navigationAction.request.url else { return (.cancel, preferences) }
        // JavaScript per Settings and site choice (`SiteJavaScript`), for the main frame's target; frames follow their
        // page, as WebKit decides per frame. Zigzag's error pages keep their own.
        let isErrorPage = decidesMainFrame && ErrorPage.isLoad(navigationAction)
        let page = decidesMainFrame ? url : webView.url
        SiteJavaScript.apply(to: preferences, for: page, here: javaScriptHere, errorPage: isErrorPage)
        // A page that came back on its own plays no sound until you use it (#493); a click into another page may.
        if decidesMainFrame {
            if TabSleep.autoplaysWithoutSound(startsQuietly: startsQuietly, userInitiated: userInitiated) {
                WebKitSetup.autoplayWithoutSound(preferences)
            } else {
                startsQuietly = false
            }
        }
        // JavaScript turned off with the developer tools is off for a development page and its frames: decided for the
        // page being gone to, so one anywhere else never loads without its scripts.
        if !isErrorPage, developerInEffect(at: page).javaScriptOff { preferences.allowsContentJavaScript = false }
        // The page is asked for as the browser it's to be told it's in (the developer tools' User Agent): a request
        // made as another is made again, so no page off the list is asked for as one you chose for your own site.
        if decidesMainFrame {
            // addons.mozilla.org shows Add to Firefox only to Firefox; then a site's kept choice (#392).
            let wanted = userAgent(at: url)
            let again = Self.asksAgain(sent: webView.customUserAgent, wanted: wanted, isGet: (navigationAction.request.httpMethod ?? "GET") == "GET",
                                       type: navigationAction.navigationType)
            if (webView.customUserAgent ?? "") != (wanted ?? "") { webView.customUserAgent = wanted }
            if again {
                // Once this one is refused, so the new one is its own navigation, decided on its own.
                let request = navigationAction.request, link = downloads.mainFrameLink
                DispatchQueue.main.async { [weak self, weak webView] in
                    guard let self, let webView, self.webView === webView else { return }
                    if let ownSender {
                        self.load(url, in: webView, by: ownSender)
                    } else {
                        self.pendingLoadWaits = true
                        DownloadCoordinator.expect(link, to: url, in: webView)
                        webView.load(request)
                    }
                }
                return (.cancel, preferences)
            }
        }

        // A clicked link's redirect is still that click to WebKit. One that signs you in stays here.
        let signsIn = decidesMainFrame
            && signInRedirects.signsIn(at: url, isRedirect: WebKitPrivateAPI.isRedirect(navigationAction) == true)
        // A link rule may take the click before anything loads (YouTube to mpv, magnet to rTorrent). Sign-in redirects,
        // reloads, history and scripted navigation are skipped.
        var askedRule: UUID?
        if userInitiated, !signsIn, navigationAction.navigationType == .linkActivated, navigationAction.targetFrame?.isMainFrame ?? true {
            if await handOffIfWanted(url, request: navigationAction.request, appliesToLinks: true, webView: webView,
                                     wasClicked: true,
                                     pageOrigin: askingOrigin(navigationAction, webView: webView)) {
                return (.cancel, preferences)
            }
            askedRule = ruleThatLeft(url)
        }

        // Schemes the web view cannot handle go to the system (mailto:, facetime:, app links). Extension pages stay here.
        // "Visit this site anyway" on the certificate warning: trust it for this session and go. Only a click on the
        // warning this tab is showing, in its own main frame (not a window that opened it), for that same host, with
        // that warning's nonce; any other page or frame asking for it gets nothing.
        if url.scheme == CertificateExceptions.scheme {
            let fromWarning = Self.isClickOnWarning(targetsMainFrame: navigationAction.targetFrame?.isMainFrame == true,
                                                    sourceIsMainFrame: navigationAction.sourceFrame.isMainFrame,
                                                    sameWebView: navigationAction.sourceFrame.webView === webView, userInitiated: userInitiated,
                                                    pageHost: webView.url?.host()?.lowercased(), warnedHost: certificateWarningHost)
            if fromWarning, let nonce = certificateWarningNonce,
               let real = CertificateExceptions.destination(of: url, warnedHost: certificateWarningHost, nonce: nonce), let host = real.host() {
                CertificateExceptions.allow(host, port: real.port ?? 443, certificate: certificateWarningCertificate,
                                            in: webView.configuration.websiteDataStore)
                certificateWarningHost = nil
                certificateWarningNonce = nil
                DispatchQueue.main.async { [weak self] in self?.load(real) }
            }
            return (.cancel, preferences)
        }
        // Zigzag's own pages (Settings, History) open from Zigzag or from one another, never because a website
        // sent the tab there: a page could time it so your next click lands on a switch.
        if url.scheme?.lowercased() == HistoryPage.scheme,
           !Self.mayGoToInternalPage(ownLoad: ownLoad, ownHistory: ownHistory, isBackForward: navigationAction.navigationType == .backForward,
                                     fromInternalPage: navigationAction.sourceFrame.securityOrigin.protocol == HistoryPage.scheme
                                        && FilePages.mayLink(fromHost: navigationAction.sourceFrame.securityOrigin.host, current: webView.url, to: url)) {
            return (.cancel, preferences)
        }
        // ⌘ or a middle click in a folder's list opens a tab, as on any page. Only Zigzag may open its own pages there.
        if navigationAction.targetFrame?.isMainFrame ?? true, let target = FolderPage.opensApart(url, from: webView.url),
           case .newTab(let inFront) = Self.linkActivation(type: navigationAction.navigationType, isMainFrame: true,
                                                           modifiers: navigationAction.modifierFlags, buttonNumber: navigationAction.buttonNumber) {
            host?.tab(self, openURL: target, disposition: inFront ? .foregroundTab : .backgroundTab, by: target.isFileURL ? .page : .zigzag)
            return (.cancel, preferences)
        }
        // A folder's list opening a file in it: the tab goes to the file, as a local page's link would. WebKit opens
        // no symbolic link, so one goes to the file it points to.
        if navigationAction.targetFrame?.isMainFrame ?? true, let file = FolderPage.opening(url) {
            DispatchQueue.main.async { [weak self] in self?.load(FolderPage.target(of: file), by: .page) }
            return (.cancel, preferences)
        }
        // Chrome's address for the page of an extension at WebKit's address here: opened from Zigzag or that
        // extension's own pages, refused from others. One at Chrome's address is that page, as any extension page is.
        if url.scheme?.lowercased() == ExtensionOrigin.chrome, Self.extensionPageAddress(url).scheme != ExtensionOrigin.chrome {
            let page = Self.extensionPageAddress(url)
            let source = navigationAction.sourceFrame.securityOrigin
            let ownPage = ExtensionOrigin.isExtensionScheme(source.protocol) && source.host.lowercased() == page.host()
            if Self.isExtensionPage(page), navigationAction.targetFrame?.isMainFrame ?? true, ownSender != nil || ownPage {
                DispatchQueue.main.async { [weak self] in self?.load(page, by: ownSender ?? .page) }
            } else {
                Diagnostics.note("Refused a page's link", site: webView.url?.host(), "chrome-extension:", isPrivate: isPrivate)
            }
            return (.cancel, preferences)
        }
        if ExternalLinks.isExternal(url) {
            ExternalLinks.open(url, isMainFrame: navigationAction.targetFrame?.isMainFrame ?? true,
                               isClick: PopupNotice.isUserInitiated(navigationAction),
                               linkClick: navigationAction.navigationType == .linkActivated, sourceIsMainFrame: navigationAction.sourceFrame.isMainFrame, from: webView,
                               asker: navigationAction.sourceFrame.securityOrigin, byYou: ownSender == .you)
            return (.cancel, preferences)
        }

        // Going between an extension's pages and the web takes a different web view. Only an extension's page may
        // cross: a website sending you into an extension's own pages would get them a web view set up with the
        // extension's powers, so that's refused (Zigzag's own loads, from the address bar or an extension, swap in load).
        if navigationAction.targetFrame?.isMainFrame ?? true, Self.isExtensionPage(url) != showsExtensionPage,
           ["http", "https"].contains(url.scheme?.lowercased() ?? "") || Self.isExtensionPage(url) {
            if showsExtensionPage { DispatchQueue.main.async { [weak self] in self?.load(url) } }
            return (.cancel, preferences)
        }

        let isLinkClick = navigationAction.navigationType == .linkActivated
        // Anything you do yourself ends the pinned page's settling-in.
        if isLinkClick || navigationAction.navigationType == .formSubmitted { landingUntil = nil; frontUntil = nil }
        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
        // Only a link to the web opens elsewhere (a tab, a card): one to a file or a script stays the page's to try,
        // where WebKit holds it to what the page may reach.
        let toTheWeb = Self.route(forPageLink: url, from: self.url) == .load
        // A page navigation to the link a ⇧ or ⌥ click was just on is that click's; a real link click clears the mark.
        if isLinkClick { followedClick = nil }
        // A frame's link opens a tab on ⌘ or a middle click, as on the page; every other click stays the frame's.
        if isLinkClick, !isMainFrame, toTheWeb,
           case .newTab(let inFront) = Self.linkActivation(type: navigationAction.navigationType, isMainFrame: false,
                                                           modifiers: navigationAction.modifierFlags, buttonNumber: navigationAction.buttonNumber) {
            let sender = linkSender(asker: navigationAction.sourceFrame.securityOrigin, wasClicked: userInitiated)
            if userInitiated, host?.tab(self, routesLink: url, arrival: .linkNewTab, inBackground: !inFront, by: sender) == true { return (.cancel, preferences) }
            host?.tab(self, openURL: url, disposition: inFront ? .foregroundTab : .backgroundTab, by: sender)
            return (.cancel, preferences)
        }
        let followed = isMainFrame && toTheWeb && navigationAction.navigationType == .other ? followedActivation(for: url) : nil
        if (isLinkClick || followed != nil) && isMainFrame && toTheWeb {
            let flags = navigationAction.modifierFlags
            let activation = Self.linkActivation(type: navigationAction.navigationType, isMainFrame: isMainFrame,
                                                 modifiers: flags, buttonNumber: navigationAction.buttonNumber,
                                                 followed: followed)
            // Site routes (#286) apply to clicks and new-tab links; not Zigzag Mini (⇧), download (⌥) or page-initiated.
            let opensTab = activation.isNewTab
            let sender = linkSender(asker: navigationAction.sourceFrame.securityOrigin, wasClicked: userInitiated || followed != nil,
                                    askedRule: askedRule)
            if followed == nil, userInitiated, !signsIn, opensTab || flags.isDisjoint(with: [.shift, .option]),
               host?.tab(self, routesLink: url, arrival: opensTab ? .linkNewTab : .linkClick, inBackground: opensTab && !flags.contains(.shift),
                         by: sender) == true {
                return (.cancel, preferences)
            }
            switch activation {
            case .newTab, .mini:
                openApart(url, as: activation, by: sender)
                return (.cancel, preferences)
            case .download:
                if DownloadManager.shared.bringForwardStarting(url, in: webView) { return (.cancel, preferences) }
                return (.download, preferences)
            case .page:
                break
            }
            // A plain click on a link to another site that has an app: ask, or use the answer kept, and open it in the
            // app (#1116). Only a real left click in a browser tab: new tabs, Minis, apps, private windows, modified or
            // middle clicks, menu dispositions and AI-app profiles stay in Zigzag.
            if navigationAction.targetFrame?.isMainFrame == true, isLinkClick, !isPrivate, InstalledAppLinks.isEnabled,
               let browserHost = host as? BrowserWindowController,
               let app = InstalledAppLinks.target(for: url, from: self.url, targetFrameIsMainFrame: true, isBrowserWindow: true,
                                                  isPrivate: isPrivate, navigationType: navigationAction.navigationType,
                                                  modifiers: navigationAction.modifierFlags, buttonNumber: navigationAction.buttonNumber,
                                                  userInitiated: userInitiated, signsIn: signsIn,
                                                  hasPendingDisposition: BrowserWebView.pendingDisposition(for: webView) != nil,
                                                  profile: profile.id, enabled: true) {
                switch await InstalledAppLinks.route(for: app, target: url, tab: self, host: browserHost,
                                                     profile: profile.id) {
                case .open:
                    // The destination may have been removed while the question was open.
                    guard InstalledAppLinks.isEnabled, let current = WebAppStore.shared.app(app.id),
                          current.profileID == profile.id, current.url == app.url else { break }
                    InstalledAppLinks.open(current, at: url)
                    return (.cancel, preferences)
                case .cancel:
                    return (.cancel, preferences)
                case .stay:
                    break
                }
            }
            // A pinned tab or favorite keeps its site: a link that leaves it opens beside it, in a new tab, so the
            // pinned Gmail is still Gmail when you come back. A site installed as an app sends it to the browser.
            // Signing in still happens right here.
            if !signsIn, bookmarkID != nil || isFavorite || keepsSite, let here = self.url, Self.leavesSite(from: here, to: url) {
                host?.tab(self, openURL: url, disposition: .foregroundTab, by: sender)
                return (.cancel, preferences)
            }
        }
        // A local Markdown file's or folder's link to another file opens it as a file page's link would; WebKit won't
        // from here.
        if isMainFrame, isLinkClick, url.isFileURL, FilePages.source(of: webView.url)?.isFileURL == true {
            DispatchQueue.main.async { [weak self] in self?.load(url, by: .page) }
            return (.cancel, preferences)
        }
        // A folder on your Mac, or an Office or Apple document: Zigzag's list or Quick Look shows it instead (#566).
        // Only where the tab was already going (a load of Zigzag's or yours, Back, a local page's link), never a
        // website's try at a file, which WebKit refuses.
        if isMainFrame, url.isFileURL, ownLoad || ownHistory || navigationAction.sourceFrame.securityOrigin.protocol == "file",
           let viewer = FilePages.viewer(forLocal: url) {
            DispatchQueue.main.async { [weak self] in self?.load(viewer, by: .zigzag) }
            return (.cancel, preferences)
        }
        // Sent on from a site without ad blocking to one that's blocked: loaded again there, as WebKit can't put the
        // lists back in this load. Once, so sites that keep sending each other on still end.
        if let navigation, navigation === unblockedLoad, !isLoadedAgain, ContentBlocker.blocks(on: url),
           Self.canLoadAgain(navigationAction), await !hasOpener(webView) {
            let request = navigationAction.request
            DispatchQueue.main.async { [weak self, weak webView] in
                guard let self, let webView, self.webView === webView else { return }
                self.pendingLoadWaits = true
                self.loadedAgain = LoadedAgain(refused: navigation, load: webView.load(request), clicked: userInitiated)
            }
            return (.cancel, preferences)
        }
        // A page with changes it may lose, left for another site: WebKit asks it only for a load in its own process.
        if let navigation, !isErrorPage, await !leaving.agrees(to: navigation, going: url, on: webView) {
            // It stays, under its own name.
            DispatchQueue.main.async { [weak self, weak webView] in
                guard let self, let webView, self.webView === webView else { return }
                self.titleWaits = false
                self.takeTitle(of: webView)
            }
            return (.cancel, preferences)
        }
        // For the page about to load here: a link opening a new tab is decided again in that tab, for its own page.
        if decidesMainFrame {
            pdfFreshLoad = navigationAction.navigationType != .backForward
            pdfNewVisit = ![.backForward, .reload].contains(navigationAction.navigationType)
            loadIsGet = (navigationAction.request.httpMethod ?? "GET").uppercased() == "GET"
            // An alternate document inherits this decision without a fresh policy callback. When scripts are off,
            // use the usual error load so its buttons still work without enabling scripts for a site.
            if webView === self.webView, navigationAction.navigationType == .backForward, loadIsGet,
               ["http", "https"].contains(url.scheme?.lowercased()), preferences.allowsContentJavaScript,
               let navigation, let item = webView.backForwardList.currentItem, item.url == url {
                traversal = (navigation, item)
            }
            // The page's ad blocking follows where it's going: allowed sites load without it. Only now, once it's
            // going there.
            if !showsExtensionPage, ContentBlocker.prepare(webView, for: url, preferences: preferences) {
                unblockedLoad = navigation
            }
            // The site's zapped elements, hidden from document start (`PageBoosts`).
            PageBoosts.prepare(webView, for: showsExtensionPage ? nil : url, privateStore: privateStore,
                               errorPage: isErrorPage)
            // Set WebRTC for the destination before its page is created (`WebRTCProtection`).
            WebRTCProtection.apply(to: webView, for: url, in: self)
            // Only back/forward and own loads show the address before commit. Reloads wait too: a redirect that never
            // commits mustn't show its name.
            let waits = openedByPage || (!ownLoad && navigationAction.navigationType != .backForward)
            awaitedLoad = waits ? AwaitedLoad(navigation: navigation, url: url) : nil
        }
        // The community lists' scriptlets for the document's site, in place before it starts (a frame's follow the
        // page it's in, as the blocklist does).
        if !showsExtensionPage, navigationAction.targetFrame != nil {
            await ContentBlocker.prepareFilters(in: webView, for: url, mainFrame: isMainFrame)
            if !isPrivate, !(await SiteCookiePolicy.allowsLoad(in: webView, profile: profile.id, url: url, mainFrame: isMainFrame)) {
                return (.cancel, preferences)
            }
        }
        // The loopback door belongs to the page that is about to start, not to the tab. Put in or taken out here, it is
        // in place before that page's own code runs; a page without its switch keeps WebKit's own networking.
        if decidesMainFrame {
            localReceivers = LocalReceiverShim.sync(webView, tab: self, origin: navigationAction.request.url.flatMap(SiteOrigin.of),
                                                    isPrivate: isPrivate, owns: ownsPageScripts, current: localReceivers, leaving: true)
        }
        return (.allow, preferences)
    }

    /// Whether a load can be made again where it was redirected to: not Back, Forward or a reload, which keep their
    /// place in the tab's history, nor a form still being sent.
    private static func canLoadAgain(_ action: WKNavigationAction) -> Bool {
        (action.request.httpMethod ?? "GET").uppercased() == "GET" && ![.backForward, .reload, .formResubmitted].contains(action.navigationType)
    }

    /// Whether the page still has the one that opened it: a load of Zigzag's would part them, and a sign-in needs both.
    /// Yes when it doesn't say, or the tab was sent elsewhere meanwhile.
    private func hasOpener(_ webView: WKWebView) async -> Bool {
        guard openedByPage else { return false }
        let address = webView.url
        let answer = (try? await webView.runOwnScript("!!window.opener")) as? Bool
        return answer != false || webView.url != address
    }

    /// Where a main-frame link click opens: ⌘ or middle click a new tab (⇧ in front), ⇧ Zigzag Mini, ⌥ download, else the
    /// page. `followed` is a ⇧ or ⌥ click the page kept and then navigated to itself.
    enum LinkActivation: Equatable {
        case page, mini, download
        case newTab(inFront: Bool)

        var isNewTab: Bool { if case .newTab = self { true } else { false } }
    }

    nonisolated static func linkActivation(type: WKNavigationType, isMainFrame: Bool, modifiers: NSEvent.ModifierFlags,
                                           buttonNumber: Int, followed: LinkActivation? = nil) -> LinkActivation {
        guard isMainFrame else {
            // In a frame, only ⌘ and the middle button: ⇧ and ⌥ stay the frame's.
            let opensTab = type == .linkActivated && (buttonNumber == 4 || modifiers.contains(.command))
            return opensTab ? .newTab(inFront: modifiers.contains(.shift)) : .page
        }
        if type == .linkActivated {
            // ⌘ wins over ⌥, as in Chrome.
            if buttonNumber == 4 /* middle click */ || modifiers.contains(.command) { return .newTab(inFront: modifiers.contains(.shift)) }
            if modifiers.contains(.shift) { return .mini }
            if modifiers.contains(.option) { return .download }
            return .page
        }
        return followed ?? .page
    }

    /// Who loads a link of this page that Zigzag opens itself, in another tab, a card or another space. The new page knows
    /// nothing of this one, so what its file's handoff needs of it goes along. `asker`: the frame's, when WebKit says.
    func linkSender(asker: WKSecurityOrigin? = nil, wasClicked: Bool, askedRule: UUID? = nil) -> LoadSender {
        .link(PageLink(site: asker.flatMap(SiteOrigin.of) ?? SiteOrigin.of(webView?.url ?? url), wasClicked: wasClicked, askedRule: askedRule))
    }

    /// Opens a clicked link in its new tab or Zigzag Mini.
    private func openApart(_ url: URL, as activation: LinkActivation, by sender: LoadSender) {
        switch activation {
        case .newTab(let inFront):
            host?.tab(self, openURL: url, disposition: inFront ? .foregroundTab : .backgroundTab, by: sender)
        case .mini:
            if host?.tab(self, openInPageMini: url, configuration: nil, by: sender) == true { return }
            host?.tab(self, openURL: url, disposition: .mini, by: sender)
        case .page, .download:
            break
        }
    }

    /// A web link clicked in a PDF: ⌘, ⇧ and the middle button open it where they do on a page; any other click opens
    /// it in this tab.
    func openPDFLink(_ url: URL, click: NSEvent) {
        // Your own click, though the page's web view never hears it.
        if let webView { PageInput.notePress(in: webView) }
        let activation = Self.linkActivation(type: .linkActivated, isMainFrame: true, modifiers: click.modifierFlags,
                                             buttonNumber: click.buttonNumber == 2 ? 4 : 0)
        let sender = linkSender(wasClicked: true)
        switch activation {
        case .newTab(let inFront):
            if host?.tab(self, routesLink: url, arrival: .linkNewTab, inBackground: !inFront, by: sender) == true { return }
            openApart(url, as: activation, by: sender)
        case .mini:
            openApart(url, as: activation, by: sender)
        case .page, .download:
            load(url, by: sender)
        }
    }

    /// A ⇧-click the page handled itself: no web view comes back for WebKit's configuration to belong to, so the Mini
    /// gets none, matching the off path that opens the standalone Mini.
    @discardableResult
    func openPageHandledMini(_ url: URL) -> Bool {
        host?.tab(self, openInPageMini: url, configuration: nil, by: linkSender(wasClicked: true)) == true
    }

    /// Where a request for a new window opens. A real link click uses `linkActivation`'s precedence (⌘ wins, ⇧ alone is
    /// Zigzag Mini); a page that handled the click itself (`window.open`, YouTube and parts of Google) is known by the
    /// URL-scoped click record, taken once.
    func newWindowActivation(for url: URL?, type: WKNavigationType, isMainFrame: Bool,
                             modifiers: NSEvent.ModifierFlags, buttonNumber: Int) -> LinkActivation {
        if type == .linkActivated {
            return Self.linkActivation(type: type, isMainFrame: isMainFrame, modifiers: modifiers, buttonNumber: buttonNumber)
        }
        return followedActivation(for: url) ?? .page
    }

    /// How long after a ⇧ or ⌥ click the page's navigation still counts as that click's.
    static let followedClickWindow: TimeInterval = 2

    /// From the page script: a ⇧ or ⌥ click landed on `url` and the page kept it.
    func modifiedClickFollowed(_ url: URL, mini: Bool, download: Bool) {
        let activation: LinkActivation = mini ? .mini : download ? .download : .page
        followedClick = activation == .page ? nil : (url, activation, Date())
    }

    /// A local Markdown file's link to another local file, clicked: opened as a file page's link would be (#594).
    func fileLinkClicked(_ url: URL, newTab: Bool, inFront: Bool) {
        guard url.isFileURL, (url.host() ?? "").isEmpty, FilePage.isMarkdown(webView?.url),
              FilePage.source(of: webView?.url)?.isFileURL == true else { return }
        if newTab {
            host?.tab(self, openURL: url, disposition: inFront ? .foregroundTab : .backgroundTab)
        } else {
            load(url, by: .page)
        }
    }

    /// The kept click `url` follows, taken once: same link, within the window.
    func followedActivation(for url: URL?) -> LinkActivation? {
        guard let clicked = followedClick, let url, Date().timeIntervalSince(clicked.at) < Self.followedClickWindow,
              Self.sameAddress(clicked.url, url) else { return nil }
        followedClick = nil
        return clicked.activation
    }

    /// Whether a "Visit anyway" link came from the certificate warning itself: a click in the main frame of the web
    /// view showing it, on the host it warned about.
    static func isClickOnWarning(targetsMainFrame: Bool, sourceIsMainFrame: Bool, sameWebView: Bool, userInitiated: Bool,
                                 pageHost: String?, warnedHost: String?) -> Bool {
        targetsMainFrame && sourceIsMainFrame && sameWebView && userInitiated && warnedHost != nil && pageHost == warnedHost
    }

    /// Whether a restored page is loaded again: a web page fetched with GET, so a form is never sent twice.
    nonisolated static func revalidatesRestoredPage(url: URL?, method: String?, type: WKNavigationType) -> Bool {
        guard type == .backForward, (method ?? "GET").uppercased() == "GET", let scheme = url?.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    /// Whether a navigation may land on one of Zigzag's own pages: Zigzag's own load, Back or Forward, or a link
    /// from another of its pages. Back and Forward only when Zigzag started them: a page can call history.back().
    static func mayGoToInternalPage(ownLoad: Bool, ownHistory: Bool, isBackForward: Bool, fromInternalPage: Bool) -> Bool {
        ownLoad || ownHistory || (fromInternalPage && !isBackForward)
    }

    /// Registrable domain by the Public Suffix List (bbc.co.uk; myapp.vercel.app is separate from evil.vercel.app). A
    /// host without one (IP, single label, a suffix itself) is its own site.
    nonisolated static func site(of url: URL) -> String? {
        SiteIdentity(url: url)?.site
    }

    /// Whether a link you click from `here` to `url` goes to another site, so a tab that keeps its site (a pinned
    /// page, a favorite, a site installed as an app) hands it on. A page the shared policy classifies as signing you
    /// in stays.
    nonisolated static func leavesSite(from here: URL, to url: URL) -> Bool {
        site(of: here) != site(of: url) && NavigationKind.of(url) != .signIn
    }

    /// Pages that sign you in to the site you're on, which have to stay in its tab to work. Kept as a predicate for
    /// callers that ask about keeping, and answered by the shared navigation policy.
    nonisolated static func isSignIn(_ url: URL) -> Bool {
        NavigationKind.of(url) == .signIn
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let response = navigationResponse.response
        if navigationResponse.isForMainFrame {
            loadTimings.responded()
            headerLanguage = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Language")
            // Kept for the hint a site's refusal may need once the page has finished (#721).
            responseStatus = (response as? HTTPURLResponse)?.statusCode
            DebugRecording.record(.loadResponse,
                                 "mime=\(DebugTrace.mimeCategory(response.mimeType)) status=\(DebugTrace.statusText(responseStatus))",
                                 site: response.url?.host() ?? webView.url?.host(), isPrivate: isPrivate)
        }
        // A redirect may land on another origin: the door follows the address that is really going to be shown.
        if navigationResponse.isForMainFrame, navigationResponse.canShowMIMEType, let landed = response.url {
            localReceivers = LocalReceiverShim.sync(webView, tab: self, origin: SiteOrigin.of(landed),
                                                    isPrivate: isPrivate, owns: ownsPageScripts, current: localReceivers, leaving: true)
        }
        // A site that asks to be reached only securely gets no "Visit anyway" on a certificate warning later.
        StrictTransport.note(response, in: webView.configuration.websiteDataStore)
        // A server error with nothing in it (a proxy on this Mac that couldn't reach the site), or a proxy asking for
        // a password, would be a blank page: the error page says what happened instead, once this load has stopped.
        if navigationResponse.isForMainFrame, let failure = ErrorPage.emptyServerFailure(response) {
            DispatchQueue.main.async { [weak self, weak webView] in
                guard let self, let webView, self.webView === webView else { return }
                self.handle(failure, in: webView)
            }
            return .cancel
        }
        // Markdown, text, code, JSON or CSV: shown by Zigzag's viewer instead, at the file's own address (#566).
        if navigationResponse.isForMainFrame, let kind = FilePage.kind(for: response, isGet: loadIsGet), let source = response.url,
           !fileViewerFailures.contains(source.withoutFragment) {
            DispatchQueue.main.async { [weak self, weak webView] in
                guard let self, let webView, self.webView === webView else { return }
                self.load(FilePage.address(for: source, kind: kind), by: .zigzag)
            }
            return .cancel
        }
        // An Office or Apple document from the web: fetched again and shown in Quick Look, at its own address (#566).
        if navigationResponse.isForMainFrame, let name = QuickLookPage.shows(response, isGet: loadIsGet), let source = response.url {
            DispatchQueue.main.async { [weak self, weak webView] in
                guard let self, let webView, self.webView === webView else { return }
                self.load(QuickLookPage.address(for: source, name: name), by: .zigzag)
            }
            return .cancel
        }
        let mime = (response.mimeType ?? "").lowercased()
        // A PDF on its way: Zigzag's viewer covers the page as soon as it commits, before WebKit's own shows.
        if navigationResponse.isForMainFrame {
            pdfResponseURL = mime == "application/pdf" ? response.url : nil
            if mime == "application/pdf", let address = response.url?.withoutFragment { pdfNames[address] = HistoryStore.suggestedName(of: response) }
            pdfResponseTooLarge = mime == "application/pdf" && PDFViewerView.isTooLarge(said: response.expectedContentLength)
        }
        let disposition = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition") ?? ""
        let policy = downloads.decide(mimeType: mime, contentDisposition: disposition.lowercased(), canShowMIMEType: navigationResponse.canShowMIMEType,
                                      isMainFrame: navigationResponse.isForMainFrame,
                                      lastInput: DownloadPolicy.lastInput(in: webView))
        // WebRTC follows the shown page after redirects; a response that isn't shown changes nothing.
        if navigationResponse.isForMainFrame {
            WebRTCProtection.apply(to: webView, for: policy == .allow ? response.url : webView.url, in: self)
            // The page that stays gets its own ad blocking back.
            if policy != .allow, !showsExtensionPage {
                ContentBlocker.apply(to: webView, for: WebKitPrivateAPI.committedURL(of: webView) ?? url)
            }
        }
        // Look Up on a link to a file: nothing is saved for a look.
        if policy == .download, navigationResponse.isForMainFrame, !hasLoadedOnce, webView.backForwardList.currentItem == nil,
           let preview = host as? MiniWindowController, preview.previewActivation != nil, let link = madeWith ?? response.url {
            preview.closeForFile(at: link)
            return .cancel
        }
        // A file blocked by `DownloadPolicy`, a frame's too: a refused export never goes without a word.
        if policy == .cancel {
            refusedDownload(in: webView, text: navigationResponse.isForMainFrame ? DownloadPolicy.refusedText : DownloadPolicy.refusedFrameText,
                            note: DownloadPolicy.refusedNote(isMainFrame: navigationResponse.isForMainFrame))
        }
        #if DEBUG
        if policy == .download {
            debugLog("download chosen: mime=\(mime) canShow=\(navigationResponse.canShowMIMEType) mainFrame=\(navigationResponse.isForMainFrame) attachment=\(!disposition.isEmpty)")
        }
        #endif
        // A server-sent file (attachment, or a type WebKit can't show) may go to another app. Cancelling here avoids a
        // download row and a blank tab. `decide` already held back a burst of unclicked ones.
        if policy == .download, let target = response.url {
            let name = DownloadHandoff.name(for: target, given: DownloadCoordinator.filename(from: disposition))
            let filename = name.filename
            let wasClicked = downloads.mainFrameWasClicked && navigationResponse.isForMainFrame
            let link = navigationResponse.isForMainFrame ? downloads.mainFrameLink : PageLink()
            if await handOffIfWanted(target, request: URLRequest(url: target), appliesToLinks: false, webView: webView,
                                     name: name, mime: mime,
                                     wasClicked: wasClicked || link.wasClicked,
                                     pageOrigin: link.site, askedRule: link.askedRule) {
                closeIfOnlyADownload(webView)
                return .cancel
            }
            // Add to Firefox: the clicked file is checked against AMO's API now, so the download knows it's the store's.
            if navigationResponse.isForMainFrame, let click = addonsClick, click.covers(target),
               DownloadPolicy.isExtensionPackage(mimeType: mime, filename: filename) {
                addonsClick = nil
                switch ExtensionStore.addonsInstall(file: target, published: await ExtensionStore.publishedAddonsFile(slug: click.slug, profile: profile.id)) {
                case .install(let published):
                    addonsInstall = (click, published)
                    // The install sheet is the one question, as on the Chrome Web Store; a kept Block for AMO still wins.
                    if Self.skipsDownloadQuestion(kept: SiteOrigin.of(webView.url ?? target).flatMap { SitePermissions.downloads(origin: $0, tab: self, profile: profile.id) }) { return policy }
                case .unreachable:
                    if let host = webView.window?.contentView {
                        DownloadManager.noticeCouldNotAdd(String(localized: "Firefox Add-ons didn’t answer, so this extension couldn’t be checked and wasn’t added. Try again in a moment.",
                                                                 comment: "Shown when Add to Firefox on addons.mozilla.org was clicked but the store's API couldn't be reached to check the file."), in: host)
                    }
                    return .cancel
                case .notCurrent:
                    break
                }
            }
            // No rule took it: the site's download permission decides. The request isn't available here and a guess
            // would turn a POST into a GET, so no retry is offered. An unclicked page response never asks; a frame's
            // file asks as the page's would, since WebKit never says whether its frame was clicked.
            let isFrame = !navigationResponse.isForMainFrame
            if await !mayDownload(target, in: webView, asking: wasClicked || isFrame,
                                  frameSites: isFrame ? downloads.frameSites(for: target) : []) { return .cancel }
        }
        return policy
    }

    /// Shows a toast for a blocked download.
    private func refusedDownload(in webView: WKWebView, text: String = DownloadPolicy.refusedText, note: String = DownloadPolicy.refusedNote(isMainFrame: true),
                                 action: (title: String, run: () -> Void)? = nil) {
        Diagnostics.note("Download refused", site: url?.host(), note, isPrivate: isPrivate)
        guard let host = webView.window?.windowController as? PromptHost else { return }
        // Toasts with an action stay longer and can be dismissed.
        host.promptToast(text, symbol: "arrow.down.circle", duration: action == nil ? 3 : 6,
                         action: action, closes: action != nil)
    }

    /// A link here was looked up and is a file: says so, with a button that saves it as a click on the link would.
    func offerLinkedFile(at link: URL) {
        guard let webView, let host = webView.window?.windowController as? PromptHost else { return }
        let save = { [weak self, weak webView] in
            guard let self, let webView else { return }
            let request = URLRequest(url: link)
            Task { @MainActor in
                guard await self.mayDownload(link, in: webView, retry: request) else { return }
                webView.startDownload(using: request) { DownloadManager.shared.track($0, window: webView.window) }
            }
        }
        host.promptToast(String(localized: "This link downloads a file", comment: "Toast after Look Up on a link that turned out to be a file: the preview went and nothing was saved. Its button, Download, saves the file."),
                         symbol: "arrow.down.circle", duration: 6,
                         action: (String(localized: "Download", comment: "Button at the top of an Office or Apple document from the web shown in a tab: saves it to Downloads."), save), closes: true)
    }

    /// Whether the site may download; false means cancel (a toast explains). Asked once per site: "This time" for the
    /// page, "Always" saved. `retry`: the request to offer again, if repeatable. `frameSites`: a frame's own sites.
    private func mayDownload(_ url: URL, in webView: WKWebView, retry: URLRequest? = nil, asking: Bool = true,
                             frameSites: [String] = []) async -> Bool {
        let outcome = await downloads.requestPermission(targetURL: url, pageURL: webView.url, frameSites: frameSites, asking: asking) { request in
            await SitePermissions.downloadsAllowed(origin: request.origin, frameSites: request.frameSites, window: host?.hostWindow,
                                                   isPrivate: isPrivate, tab: self, asking: request.asking, profile: profile.id)
        }
        switch outcome {
        case .allowed:
            return true
        case .refused(let refusal):
            refusedDownload(in: webView, text: refusal.text, note: refusal.note,
                            action: refusal.origin.flatMap { askAgain(origin: $0, request: retry, in: webView) })
            DownloadManager.shared.dropFileHandoff(for: url, from: webView)
            return false
        }
    }

    /// A blocked download's Allow Once. WebKit's refusal is final, so it re-requests through the tab's page (the site's
    /// session) and allows it for the page, like "This time". The result is tracked like any download.
    private func askAgain(origin: String, request: URLRequest?, in webView: WKWebView,
                          keepAnswer: Bool = true) -> (title: String, run: () -> Void)? {
        guard let request, DownloadPolicy.canBeAskedAgain(request) else { return nil }
        return (String(localized: "Allow Once", comment: "Button in the notice saying a site’s download was blocked: asks the site for the file again and saves it."),
                { [weak self, weak webView] in
                    guard let webView else { return }
                    // Allow for this page only, and only when the site question blocked it; a site's Block still
                    // applies.
                    if keepAnswer { SitePermissions.allowThisDownload(origin: origin, tab: self) }
                    webView.startDownload(using: request) { download in
                        DownloadManager.shared.track(download, window: webView.window)
                    }
                })
    }

    /// The filename in a Content-Disposition header (extended or plain), shared with pop-ups.
    nonisolated static func filename(from disposition: String) -> String? {
        DownloadCoordinator.filename(from: disposition)
    }

    /// The requesting origin: the frame's if the navigation came from one, else the page's (an ad iframe asks as the
    /// ad).
    private func askingOrigin(_ action: WKNavigationAction, webView: WKWebView) -> String? {
        SiteOrigin.of(action.sourceFrame.securityOrigin) ?? SiteOrigin.of(webView.url ?? self.url)
    }

    /// A second click while the first is still asked or sent isn't handed off again (#714).
    private func handOffIfWanted(_ url: URL, request: URLRequest, appliesToLinks: Bool, webView: WKWebView,
                                 name: (filename: String, isKnown: Bool)? = nil, mime: String = "", wasClicked: Bool = false,
                                 pageOrigin: String? = nil, askedRule: UUID? = nil) async -> Bool {
        // A download link has no name yet. A page's own load is called off by WebKit when the next one starts.
        await handoffsUnderWay.once(url, asLink: appliesToLinks, savesOnce: !appliesToLinks && name == nil) {
            await self.handOff(url, request: request, appliesToLinks: appliesToLinks, webView: webView, name: name, mime: mime,
                               wasClicked: wasClicked, pageOrigin: pageOrigin, askedRule: askedRule)
        }
    }

    /// Runs the first matching rule. True means it took the URL and the navigation is cancelled. Uses this tab's cookie
    /// store and space. `askedRule`: the one already asked about the link that led here, which isn't asked again.
    private func handOff(_ url: URL, request: URLRequest, appliesToLinks: Bool, webView: WKWebView,
                         name: (filename: String, isKnown: Bool)?, mime: String, wasClicked: Bool,
                         pageOrigin: String?, askedRule: UUID?) async -> Bool {
        if appliesToLinks { leftInBrowser = nil }
        // Zigzag and extension pages are never handed off. A rule-opened page can't be taken again by its rule.
        guard !openedByRule, !wasOpenedByRule(url), !wasDeclined(url) else { return false }
        guard url.scheme?.lowercased() != HistoryPage.scheme, !Self.isExtensionPage(url) else { return false }
        // Links have no filename; a download's name lets an earlier file-type destination match first.
        // No response yet means no name from the server, only the address's.
        let name = name ?? DownloadHandoff.name(for: url, given: nil)
        let handoffName = appliesToLinks ? "" : name.filename
        guard let rule = DownloadHandoff.firstMatch(url, appliesToLinks: appliesToLinks, filename: handoffName,
                                                    isPrivate: isPrivate, in: profile) else { return false }
        if rule.id == askedRule {
            declinedRuleDownload = true
            return false
        }
        let referrer = request.value(forHTTPHeaderField: "Referer").flatMap { URL(string: $0) } ?? self.url
        var handoff = DownloadHandoff.Request(url: url, referrer: referrer, pageOrigin: pageOrigin ?? SiteOrigin.of(webView.url ?? self.url),
                                              filename: name.filename, filenameIsKnown: name.isKnown,
                                              mime: mime, space: Library.shared.space(spaceID)?.name ?? "",
                                              dataStore: webView.configuration.websiteDataStore, isPrivate: isPrivate,
                                              window: host?.hostWindow, tab: self, wasClicked: wasClicked)
        let decision = await DownloadHandoff.decide(rule, request: handoff, tab: self, forDownload: !appliesToLinks,
                                                    profile: profile.id)
        handoff.place = decision.place
        // Declined for a download: Zigzag keeps the file and the download manager must not ask again.
        if decision.declined {
            ruleDeclinedURL = url
            if !appliesToLinks { declinedRuleDownload = true }
        }
        switch decision.gate {
        case .handOff:
            // A File rule needs the download first: let WebKit make it, and the download manager runs the rule on the
            // saved file when it finishes.
            if DownloadHandoff.defersToSavedFile(rule, forDownload: !appliesToLinks) {
                DownloadManager.shared.expectFileHandoff(rule, request: handoff, from: webView)
                return false
            }
            let outcome = await DownloadHandoff.perform(rule, request: handoff)
            if case .failed = outcome {
                DownloadHandoff.report(outcome, rule: rule, request: handoff)
                // Nobody has the file, so Zigzag saves it and the download manager doesn't try the rule again.
                if !appliesToLinks {
                    declinedRuleDownload = true
                    return false
                }
            }
            if outcome == .handedOff {
                DownloadManager.shared.recordHandoff(rule, request: handoff, profile: profile.id)
            }
            // A matched rule that didn't take it (declined Open URL) acts as no match; the download manager must not
            // offer it to the same rule again.
            if case .noMatch = outcome {
                if appliesToLinks { leftInBrowser = (rule.id, url) } else { declinedRuleDownload = true }
                return false
            }
            // Close a tab opened only for this link.
            closeIfOnlyADownload(webView)
            return true
        case .browser:
            if appliesToLinks { leftInBrowser = (rule.id, url) }
            return false
        case .cancel:
            // Don't Allow: neither loads nor downloads.
            return true
        }
    }

    /// The rule just asked about a click on a link to `url`, left in the browser.
    private func ruleThatLeft(_ url: URL) -> UUID? {
        leftInBrowser.flatMap { Self.sameAddress($0.url, url) ? $0.rule : nil }
    }

    /// Whether `url` is the last declined handoff address.
    private func wasDeclined(_ url: URL?) -> Bool {
        guard let url, let declined = ruleDeclinedURL else { return false }
        return Self.sameAddress(declined, url)
    }

    /// Whether `url` is the last address a download rule opened.
    private func wasOpenedByRule(_ url: URL?) -> Bool {
        guard let url, let opened = ruleOpenedURL else { return false }
        return Self.sameAddress(opened, url)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        let byRule = openedByRule || wasOpenedByRule(download.originalRequest?.url)
        let declined = declinedRuleDownload || wasDeclined(download.originalRequest?.url)
        openedByRule = false
        declinedRuleDownload = false
        DownloadManager.shared.track(download, window: host?.hostWindow, openedByRule: byRule, rulesAlreadyDeclined: declined)
        closeIfOnlyADownload(webView, download)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        let byRule = openedByRule || wasOpenedByRule(download.originalRequest?.url)
        let declined = declinedRuleDownload || wasDeclined(download.originalRequest?.url)
        openedByRule = false
        declinedRuleDownload = false
        let store = addonsInstall.flatMap { $0.click.covers(download.originalRequest?.url) ? $0.file : nil }
        addonsInstall = nil
        DownloadManager.shared.track(download, window: host?.hostWindow, openedByRule: byRule, rulesAlreadyDeclined: declined, addonsFile: store,
                                     link: navigationResponse.isForMainFrame ? downloads.mainFrameLink : nil)
        closeIfOnlyADownload(webView, download)
    }

    /// A tab opened just to fetch a file has nothing to show; it goes away once the download starts, or once Ask Each
    /// Time's save sheet on its window is answered.
    private func closeIfOnlyADownload(_ webView: WKWebView, _ download: WKDownload? = nil) {
        guard !hasLoadedOnce, webView.backForwardList.currentItem == nil, bookmarkID == nil else { return }
        let close = { [weak self] in
            guard let self else { return }
            self.host?.tabDidRequestClose(self)
        }
        if let download { DownloadManager.shared.afterAsked(download, close) } else { DispatchQueue.main.async(execute: close) }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        if webView === self.webView { reloadWhenShown?.video = nil }
        if videoReload?.navigation !== navigation { videoReload = nil }
        DebugRecording.record(.loadStarted, site: webView.url?.host(), isPrivate: isPrivate)
        if let navigation {
            ErrorPage.cancelAlternate(in: webView)
            startedNavigations.add(navigation)
        }
        leaving.loadStarted(navigation)
        loadTimings.started(navigation, url: webView.url, isPrivate: isPrivate)
        if webView === self.webView {
            frontStart = webView.url.flatMap { FaviconStore.isFrontPage($0) ? $0 : nil }
            frontUntil = frontStart == nil ? nil : .distantFuture
            frontStartedAt = Date()
        }
        // A link preview from the page that's going has nothing left to describe, and a hover from it during the
        // load must not bring the preview back.
        hoveredLinkChanged(nil)
        isLeavingPage = true
        extensionWait = nil
        // Ended while the page is still in its process: the next page may get a new one (#348).
        if Passkeys.available { Passkeys.endRequests(in: webView) {} }
    }

    func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
        DebugRecording.record(.loadRedirected, site: webView.url?.host(), isPrivate: isPrivate)
        loadTimings.redirected(navigation, to: webView.url)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        DebugRecording.record(.loadCommitted, site: webView.url?.host(), isPrivate: isPrivate)
        Freezes.mark("page start")
        if webView === self.webView {
            pageArrived = true
            documentCommits += 1
            pageIsGet = loadIsGet
            // The page that filled itself is gone; one from the back/forward cache doesn't say it isn't in full screen.
            isInPageFullScreen = false
        }
        // The picture taken for a tab switch is of the page before, and what you typed went with it.
        if webView === self.webView {
            forgetPictured()
            (webView as? BrowserWebView)?.typingUndo.removeAllActions()
        }
        // What the page before played is forgotten; this one hasn't said.
        if webView === self.webView {
            CaptureSound.shared.forget(webView)
            refreshCaptureOnly()
            // In a tab you're on, the new page isn't held by what you paused on the one before.
            if isPlaybackPaused, webView.window != nil { setPlaybackPaused(false) }
        }
        loadTimings.committed(navigation)
        isLeavingPage = false
        if webView === self.webView, committedURL != nil, webView.url != committedURL { titleIsPageBefores = !titleWaits }
        titleWaits = false
        movesItself = false
        // A page swiped away from is replaced: the new one shows in place once it has drawn.
        (webView as? BrowserWebView)?.swipeNavigator.pageCommitted()
        (webView as? BrowserWebView)?.snapshots.settle()
        let isErrorPage = ErrorPage.committed(navigation, in: webView)
        if webView === self.webView {
            asksAboutError = false
            // In place of WebKit's copy of it, or an error page: what you typed into the one before is kept for the next.
            if restoresPageState, awaitsReload || isErrorPage { keptState = pageState }
            awaitsReload = restoredPage == .reloads
            // Loaded again since it stopped: only an error page is still asked for again as the tab is shown.
            if !isErrorPage { reloadWhenShown = nil }
            revealAsked = false
            if !awaitsReload { if isErrorPage { placingCommit = nil } else { putBackPlace(in: webView) } }
            if !restoresPageState {
                place = nil
                // What was read of the page before went with it. Not under an error page: Back may still have what you typed.
                if !isErrorPage {
                    pageState = nil
                    chosenFileAt = nil
                }
            }
        }
        // An error page come back to is known a moment later.
        var asked = false
        if webView === self.webView {
            errorDocumentCommitted(isErrorPage, in: webView)
            if !isErrorPage {
                recognizeErrorPage(in: webView) { [weak self, weak webView] isError in
                    guard let self, let webView, let url = webView.url else { return }
                    if isError {
                        // Its title came before it was known to be one.
                        if self.titleWrite?.url == url { self.titleWrite?.work.cancel(); self.titleWrite = nil }
                        self.showErrorIcon(for: url)
                    } else if asked {
                        self.recordHistory(url, title: webView.title)
                    }
                }
            }
            boundUnshown(in: webView)
        }
        goesBackForward = false
        traversal = nil
        if webView === restoredHistory { webView.evaluateJavaScript(RestoredRoutes.watch, in: nil, in: .defaultClient, completionHandler: nil) }
        DarkPages.pageCommitted(in: webView)
        // A reload asks the site again and keeps the restored history.
        let reloadsRestored = restoredPage == .reloads
        if reloadsRestored {
            restoredPage = nil
            restoreRefresh = webView.reload()
        }
        // The reload starts as quietly as the restored page would have.
        if !reloadsRestored { startsQuietly = false }
        // Page committed: no fallback needed.
        pendingHTTPFallback = nil
        // The rule-opened page arrived, so its links and downloads are normal again.
        openedByRule = false
        ruleOpenedURL = nil
        ruleDeclinedURL = nil
        declinedRuleDownload = false
        forgetPageErrors()
        // A new document, even at the same address: nothing translated is in it.
        isTranslated = false
        translationOffer = .unread
        changed.send(.document)
        // A click on the page before doesn't let this one open a pop-up.
        PopupNotice.forgetInput(in: webView)
        // The new page is here: its address shows.
        endAddressWait(by: navigation)
        // Before the address updates, so a pinned page isn't marked as moved on.
        noteLanding(webView.url)
        if webView.url != url { followAddress(of: webView) }
        if webView === self.webView {
            articleCheck?.cancel()
            // The same page loaded again keeps its Reader button until it's read.
            if webView.url?.withoutFragment != committedURL?.withoutFragment { setArticle(false) }
        }
        if !showsExtensionPage { ContentBlocker.pageArrived(in: webView, at: webView.url) }
        // The page before is gone, and what it had open to apps on this Mac goes with it.
        localReceivers?.pageLeft()
        // The page that landed is the page the door is for: it stays for an allowed origin, and a page that went
        // somewhere else has it taken out, so the dev page it became keeps its own fetch, XHR and HMR socket.
        if let landed = webView.url {
            localReceivers = LocalReceiverShim.sync(webView, tab: self, origin: SiteOrigin.of(landed),
                                                    isPrivate: isPrivate, owns: ownsPageScripts, current: localReceivers)
        }
        // Answers to the last page's questions were for that page: this one asks again.
        permissionAnswers.forget()
        // A sign-in menu belongs to the page it opened on.
        Autofill.shared.pageChanged(in: webView)
        // Its dialogs start over: blocking them was for the page you blocked, not a reload of it.
        PageDialogs.pageLoaded(webView)
        // Back after its page stopped: why, if it's something you'd otherwise wonder about.
        if let stop = stoppedFor {
            stoppedFor = nil
            if let text = stop.reloadedText, webView.window != nil, let controller = host as? BrowserWindowController {
                Toast.show(text, symbol: "memorychip", duration: 5, closes: true, in: controller)
            }
        }
        let fresh = pdfFreshLoad
        pdfFreshLoad = false
        // A new page: a PDF that couldn't open before gets another try, unless it brought the helper down
        // (`SafePDF.broughtDownTheHelper`).
        pdfFailed = []
        checkForPDF(webView, fresh: fresh)
        hasLoadedOnce = true
        // A page has actually loaded in an everyday browser window: on a fresh start that's browsing, and the
        // session from before gives way (#433). A Mini, a private window or Settings isn't browsing.
        if Self.countsAsBrowsingForSession(isPrivate: isPrivate, isInBrowserWindow: host is BrowserWindowController,
                                            url: webView.url) {
            WindowManager.shared.pageLoaded()
        }
        // The page's own icon as soon as it's here, not only once it finishes (some sites never quite do).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.refreshFavicon() }
        // A new page under a tab that isn't showing: its picture is of the old one, and can't be retaken until it
        // shows. The card falls back to the site's icon rather than show the wrong page.
        if webView.window == nil, snapshot != nil {
            snapshot = nil
            SnapshotStore.remove(id)
            changed.send(.snapshot)
        }
        if let url = webView.url {
            // A new site never keeps the previous icon: the site's cached one, else the globe. A page after an error
            // page drops the warning too.
            if !Self.keepsIcon(from: committedURL, to: url) || showsErrorPage {
                favicon = FaviconStore.shared.cachedIcon(for: url)
                iconSource = nil
                changed.send(.favicon)
            }
            committedURL = url
            // Apply developer tools styles to the new page now that it's known whether it's a development page.
            if !developer.isUnchanged { applyDeveloperStateToPage() }
            // A section Mini owns its pageZoom for the fixed layout viewport: the site's own zoom never changes it.
            if let mini = host as? MiniWindowController, mini.section != nil, mini.tab.webView === webView {
                // Left as the section's rendering set it.
            } else {
                // A private window's zoom isn't saved for the site, so it lasts while you stay on that site in this tab.
                let host = HistoryStore.normalizedHost(url)
                if !(isPrivate && host == zoomHost) {
                    let zoom = ZoomLevels.zoom(for: url)
                    if webView.pageZoom != zoom { webView.pageZoom = zoom }
                }
                zoomHost = host
            }
            if isSearchTab, !SearchFolding.isSearchResultsPage(url) { isSearchTab = false }
            errorShownFor = nil
            if isErrorPage { showErrorIcon(for: url) }
            // Not a visit until it's known whether it's an error page again.
            if asksAboutError { asked = true } else { recordHistory(url, title: webView.title) }
        }
    }

    /// The page at `url` is an error page: its tab shows the warning icon.
    private func showErrorIcon(for url: URL) {
        errorShownFor = url
        favicon = Self.immediateIcon(for: url, errorPage: true)
        iconSource = nil
        changed.send(.favicon)
    }

    /// A site that turned the page away because this Safari is old says so, with the way out in the offer (#721).
    /// Read from the finished document, because the response decision has the status but not the words. Once per
    /// address: the user may load the page again to read it, and doesn't need the offer back.
    private func offerUserAgentIfRefused(_ webView: WKWebView) {
        guard let status = responseStatus, (400...499).contains(status), let url = webView.url,
              url != refusedFor, let controller = WindowManager.shared.window(of: self), controller.promptShows(self)
        else { return }
        webView.evaluateJavaScript("document.body ? document.body.innerText : ''") { [weak self, weak webView] result, _ in
            guard let self, let webView, webView === self.webView, let text = result as? String,
                  BrowserRefusal.isAboutTheBrowser(status: status, text: text) else { return }
            self.refusedFor = webView.url
            Diagnostics.note("User agent", site: SiteOrigin.label(SiteOrigin.of(url) ?? ""), "the site refused it, offered a change", isPrivate: self.isPrivate)
            Toast.show(String(localized: "This site may need a newer browser", comment: "Notice over a page that turned Zigzag away because its user agent is old. Its button opens the user agent menu."),
                       symbol: "safari",
                       action: (String(localized: "Site Controls", comment: "Name of the button by the address that opens the site panel: its tooltip and VoiceOver name."), { [weak self] in
                           guard let self, let controller = WindowManager.shared.window(of: self) else { return }
                           controller.showSiteControls(about: self)
                       }),
                       duration: 10, owner: Self.refusalNoticeOwner, in: controller)
        }
    }

    /// Not the tab, which would match other offers' owners.
    private static let refusalNoticeOwner = NSObject()

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        DebugRecording.record(.loadFinished, site: webView.url?.host(), isPrivate: isPrivate)
        Freezes.mark("page loaded")
        // A page with nothing to draw shows once it's all here.
        showPage(in: webView)
        // Finished out of sight: the picture taken as it was left is of a page half here.
        if webView === self.webView, webView.window == nil { forgetPictured() }
        loadTimings.finished(navigation)
        // Pictured as it now is: a page that changes its own address is left before it can be pictured.
        refreshPictureForSwipes(after: 0.3)
        // Back, Forward and reload end here too, even where the address stays the same.
        navigatedSinceSave = true
        // Here with no title: named by its file or its site.
        if webView === self.webView, titleIsPageBefores, (webView.title ?? "").isEmpty {
            titleIsPageBefores = false
            title = ""
            changed.send(.title)
        }
        // The page is all here now: what the developer tools put into it is too.
        if !developer.isUnchanged { applyDeveloperStateToPage() }
        noteLanding(webView.url)
        checkForPDF(webView)
        refreshFavicon()
        offerUserAgentIfRefused(webView)
        restorePageState(in: webView)
        if let reload = videoReload, reload.navigation === navigation {
            videoReload = nil
            if webView === self.webView, !showsErrorDocument { reload.place.restore(in: webView) }
        }
        // A page has loaded: whatever woke it, the sessionStorage script has had its chance.
        dropSessionScript(from: webView)
        // A tab without a picture yet gets one once its page has drawn.
        if snapshot == nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self, self.webView === webView, self.snapshot == nil, !PageVideos.shared.avoidsSnapshot(in: webView) else { return }
                self.captureSnapshot()
            }
        }
        Task { [weak self] in
            let article = await Reader.isArticle(webView)
            // Read ahead only for the page you're looking at: ten links opened in the background shouldn't each be
            // parsed and have their pictures fetched. Reader still opens on any page; it just reads it then.
            if article, webView.window != nil { Reader.prepare(webView); ReaderView.prewarm(for: webView.configuration.websiteDataStore) }
            guard let self, self.webView === webView else { return }
            self.setArticle(article)
        }
        checkLanguage(of: webView)
    }

    private func setArticle(_ article: Bool) {
        guard article != isArticle else { return }
        isArticle = article
        changed.send(.reader)
    }

    /// The page went to another address of its own: read again once it has drawn. Reader isn't prepared ahead here, since
    /// a page can change its address over and over as you scroll.
    private func checkArticleAgain(in webView: WKWebView) {
        articleCheck?.cancel()
        articleCheck = Task { [weak self, weak webView] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, let webView else { return }
            let article = await Reader.isArticle(webView)
            guard !Task.isCancelled, let self, self.webView === webView else { return }
            self.setArticle(article)
        }
    }

    /// Reads the page's language. A page that draws its text after it loads (a web app, a feed) has too little to
    /// tell at first: it's read again a moment later, a couple of times (#218).
    private func checkLanguage(of webView: WKWebView, after delay: TimeInterval = 0, retries: Int = 2) {
        languageCheck += 1
        let check = languageCheck
        let url = webView.url
        // History, Settings and error pages aren't foreign-language pages to translate.
        guard PageTranslator.readsLanguage(of: url, errorPage: url != nil && url == errorShownFor) else {
            if foreignLanguage != nil {
                foreignLanguage = nil
                changed.send(.language)
            }
            return
        }
        Task { [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard let self, self.languageCheck == check, self.webView === webView, webView.url == url, !self.isTranslated else { return }
            let seen = await PageTranslator.reading(of: webView, header: self.headerLanguage)
            let language = await PageTranslator.foreign(seen.language)
            guard self.languageCheck == check, self.webView === webView, webView.url == url, !self.isTranslated else { return }
            self.foreignLanguage = language
            if language != nil, self.translationOffer == .unread { self.translationOffer = .due }
            self.changed.send(.language)
            if !seen.enough, retries > 0 { self.checkLanguage(of: webView, after: 2, retries: retries - 1) }
        }
    }

    /// A failure after the page started showing (a stalled image, a dropped connection near the end) leaves the
    /// page as it is: you may be reading it. Only a page that never arrived gets the error page.
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if videoReload?.navigation === navigation { videoReload = nil }
        recordLoadFailure(error as NSError, in: webView)
        loadTimings.failed(navigation, error: error as NSError)
        // Not the end of a restored page cut short to be asked for again.
        if !webView.isLoading { awaitsReload = false }
        showPage(in: webView)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if videoReload?.navigation === navigation { videoReload = nil }
        recordLoadFailure(error as NSError, in: webView)
        loadTimings.failed(navigation, error: error as NSError)
        if navigation == nil { ErrorPage.cancelAlternate(in: webView) }
        // Refused to be loaded again (`loadedAgain`): that load goes on from here.
        if let navigation, navigation === loadedAgain?.refused {
            endAddressWait(by: navigation)
            return
        }
        // Failed with nothing on its way: the last picture goes, and the surface stays until a page draws. A load
        // called off for another (a woken page's history put back) isn't the end of it; Stop is (`stopLoading`).
        let cancelled = (error as NSError).domain == NSURLErrorDomain && (error as NSError).code == NSURLErrorCancelled
        defer { if webView === self.webView, !cancelled, !ErrorPage.isComing(in: webView), !webView.isLoading { pageHolder?.endStandIn() } }
        isLeavingPage = false
        // A swipe's page that never came: the one still showing goes back in place, under its own name.
        (webView as? BrowserWebView)?.swipeNavigator.pageArrived()
        titleWaits = false
        takeTitle(of: webView)
        restoredPage = nil
        if awaitsReload, !webView.isLoading {
            awaitsReload = false
            showPage(in: webView)
        }
        endAddressWait(by: navigation)
        // Failed load: clear rule-opened and declined state.
        openedByRule = false
        declinedRuleDownload = false
        // Retrying over http; the address stays until that load shows.
        if fallBackToHTTP(after: error as NSError, in: webView) { return }
        // Restore the address of the page still showing.
        if webView.url != url { followAddress(of: webView) }
        // The load that failed took the door with it: the page still showing keeps the one for where it is.
        if let showing = webView.url {
            localReceivers = LocalReceiverShim.sync(webView, tab: self, origin: SiteOrigin.of(showing),
                                                    isPrivate: isPrivate, owns: ownsPageScripts, current: localReceivers)
        }
        var revisiting: WKBackForwardListItem?
        if webView === self.webView, let traversal, navigation === traversal.navigation {
            self.traversal = nil
            if Self.isFailure(error as NSError), traversal.item === webView.backForwardList.currentItem,
               (error as NSError).userInfo[NSURLErrorFailingURLErrorKey] as? URL == traversal.item.url {
                // No new policy decision to remove the site's styles before the error page loads.
                PageBoosts.prepare(webView, for: nil, privateStore: privateStore, errorPage: true)
                revisiting = traversal.item
            }
        }
        handle(error, in: webView, revisiting: revisiting)
    }

    /// Not failures: cancelled, frame-load-interrupted (downloads, policy) and media WebKit plays itself (direct .mp4
    /// or .mp3, "plug-in handled load").
    private static func isFailure(_ error: NSError) -> Bool {
        !(error.code == NSURLErrorCancelled || (error.domain == "WebKitErrorDomain" && [102, 204].contains(error.code)))
    }

    /// The error's failing URL, else the tab's.
    private func failingURL(of error: NSError) -> URL? {
        (error.userInfo[NSURLErrorFailingURLErrorKey] as? URL) ?? url
    }

    /// Retries a scheme-less address over http once instead of the error page (`Tab.fallbackURL`), as other browsers
    /// do, after WebKit finishes this failure. Other failures end the fallback; non-failures (policy cancels) keep it.
    private func fallBackToHTTP(after error: NSError, in webView: WKWebView) -> Bool {
        guard let pending = pendingHTTPFallback, Self.isFailure(error) else { return false }
        pendingHTTPFallback = nil
        let failing = failingURL(of: error)
        let strict = failing?.host().map { StrictTransport.isKnown($0.lowercased(), in: webView.configuration.websiteDataStore) } ?? false
        guard let plain = Self.fallbackURL(for: pending, after: error, failing: failing, strictTransport: strict) else { return false }
        Diagnostics.note("Opened over http", site: failing?.host(), "https: \(Diagnostics.describe(error))", isPrivate: isPrivate)
        DispatchQueue.main.async { [weak self, weak webView] in
            guard let self, let webView, self.webView === webView else { return }
            self.load(plain, by: pending.sender)
        }
        return true
    }

    /// Load errors can quote the page or a file path. Keep only the code.
    private func recordLoadFailure(_ error: NSError, in webView: WKWebView) {
        guard DebugRecording.isRecording() else { return }
        let stopped = error.code == NSURLErrorCancelled || (error.domain == "WebKitErrorDomain" && [102, 204].contains(error.code))
        let site = failingURL(of: error)?.host() ?? webView.url?.host()
        DebugRecording.record(stopped ? .loadCancelled : .loadFailed, String(error.code), site: site, isPrivate: isPrivate)
    }

    private func handle(_ error: Error, in webView: WKWebView, revisiting: WKBackForwardListItem? = nil) {
        let nsError = error as NSError
        guard Self.isFailure(nsError) else { return }
        let failingURL = failingURL(of: nsError)
        // "Visit anyway" only with the very certificate it trusts in hand, and never for a site that asked to be
        // reached only securely (HSTS): then the warning says why there's no way past.
        let failingHost = failingURL?.host()?.lowercased()
        let certificate = ErrorPage.offersProceed(nsError) ? CertificateExceptions.certificate(in: nsError) : nil
        let store = webView.configuration.websiteDataStore
        let strict = failingHost.map { StrictTransport.isKnown($0, in: store) } ?? false
        let offers = ErrorPage.offersProceed(nsError) && failingHost != nil && CertificateExceptions.mayOffer(certificate: certificate, strictTransport: strict)
        certificateWarningHost = offers ? failingHost : nil
        certificateWarningCertificate = offers ? certificate : nil
        certificateWarningNonce = offers ? CertificateExceptions.makeNonce() : nil
        let noWayPast: ErrorPage.NoWayPast? = !ErrorPage.offersProceed(nsError) || offers ? nil : strict ? .strictTransport : .noCertificate
        // Through which proxy, if one is in the way: a proxy on this Mac or an extension's.
        let route = failingURL.flatMap { ErrorPage.blamesProxy(nsError, url: $0) ? ProxyCheck.route(for: $0, in: store) : nil }
        Diagnostics.note("Page didn’t load", site: failingURL?.host(), Diagnostics.describe(nsError) + (route.map { ", \($0.summary)" } ?? ""), isPrivate: isPrivate)
        ErrorPage.show(error: nsError, url: failingURL, in: webView, proceedNonce: certificateWarningNonce, noWayPast: noWayPast, revisiting: revisiting)
    }

    /// Its form wasn't sent again: the page stays, under its own name. Woken, restored or stopped, there's no page to
    /// stay on, and the error page says so.
    private func formNotSent(to target: URL?, in webView: WKWebView) {
        // Once this one is refused: the error page is a navigation of its own.
        DispatchQueue.main.async { [weak self, weak webView] in
            guard let self, let webView, self.webView === webView else { return }
            self.titleWaits = false
            guard !self.pageArrived || self.stoppedFor != nil else { self.takeTitle(of: webView); return }
            self.stoppedFor = nil
            self.keptState = nil
            ErrorPage.show(error: NSError(domain: ErrorPage.formDomain, code: 1), url: target, in: webView)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        pageStopped(webView, reason: nil)
    }

    /// The same, with WebKit's reason (its private `_WKProcessTerminationReason`); WebKit calls this one instead
    /// when it's here.
    @objc(_webView:webContentProcessDidTerminateWithReason:)
    func webView(_ webView: WKWebView, webContentProcessDidTerminateWithReason reason: Int) {
        pageStopped(webView, reason: reason)
    }

    private func pageStopped(_ webView: WKWebView, reason: Int?) {
        guard webView === self.webView else { return }
        reloadWhenShown = nil
        videoReload = nil
        let place = PageVideos.shared.playbackPlace(in: webView)
        PageVideos.shared.forget(webView)
        // Its process ended while asked: the close is called off, and the page loads again as after any crash.
        leaving.callOff()
        // What else it asked goes with it, so a question about loading it again isn't left waiting behind.
        PageDialogs.endFormQuestion(webView, overtaken: true)
        PageDialogs.pageGone(webView)
        let stop = PageStop(webKitReason: reason, lowOnMemoryAgo: MemoryPressure.shared.warningAgo)
        let site = (url ?? webView.url)?.host()
        DebugRecording.record(.contentProcessTerminated, stop.detail, site: site, isPrivate: isPrivate)
        stoppedFor = stop
        translationOffer = .unread
        awaitsReload = false
        placingCommit = nil
        placedCommit = nil
        keepsPlace = true
        keptState = pageState?.belongs(to: webView.url ?? url) == true ? pageState : nil
        // Out of sight, it waits until it's next shown: memory pressure doesn't reload every background tab at once.
        // A background tab temporarily attached for a thumbnail is still out of sight.
        guard webView.window != nil, !isHeldOutOfSight else {
            reloadWhenShown = DeferredReload(video: place)
            Diagnostics.note("Page stopped", site: site, "\(stop.detail), reloads when shown", isPrivate: isPrivate)
            return
        }
        // Its page is gone from the web view: its card, not WebKit's white, until it has drawn again.
        hidePage(in: webView)
        let now = Date()
        crashes = crashes.filter { now.timeIntervalSince($0) < 60 } + [now]
        Diagnostics.note("Page stopped", site: site, "\(stop.detail), " + (crashes.count >= 2 ? "twice in a minute" : "reloaded"), isPrivate: isPrivate)
        // Twice in a minute: say so, rather than crash and reload forever.
        if crashes.count >= 2 {
            stoppedFor = nil
            keptState = nil
            ErrorPage.show(error: NSError(domain: ErrorPage.crashDomain, code: 1), url: url ?? webView.url, in: webView)
            return
        }
        pageHolder?.coverStopped(self)
        reloadStoppedPage(webView, video: place)
    }

    private func reloadStoppedPage(_ webView: WKWebView, video place: PageVideos.PlaybackPlace?) {
        // Crashed before anything loaded: load its address, since there's nothing to reload.
        if webView.url == nil, let url {
            loadOwn(url, in: webView)
        } else if let navigation = webView.reload(), let place {
            videoReload = (navigation, place)
        }
    }

    /// Shown again after its page stopped while out of sight.
    func reloadIfItStopped() {
        guard let deferred = reloadWhenShown, let webView else { return }
        reloadWhenShown = nil
        hidePage(in: webView)
        pageHolder?.coverStopped(self)
        // Already asked for again (Reload Page on its row): it comes as it is.
        guard !webView.isLoading else { return }
        reloadStoppedPage(webView, video: deferred.video)
        startsQuietly = true
    }

    func webView(_ webView: WKWebView, respondTo challenge: URLAuthenticationChallenge) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        let answer = await AuthenticationPrompt.respond(to: challenge, window: promptWindow, store: webView.configuration.websiteDataStore, page: webView,
                                                        tab: isPrivate ? nil : self)
        // With no one there, sign-in and certificate requests are refused, and the app is told.
        let method = challenge.protectionSpace.authenticationMethod
        if isUnattended, answer.0 == .cancelAuthenticationChallenge,
           [NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest, NSURLAuthenticationMethodNTLM].contains(method) {
            noteUnanswered(.signIn, challenge.protectionSpace.host)
        }
        if isUnattended, answer.0 == .rejectProtectionSpace, method == NSURLAuthenticationMethodClientCertificate {
            noteUnanswered(.certificate, challenge.protectionSpace.host)
        }
        return answer
    }
}

// MARK: - WKUIDelegate

extension Tab: WKUIDelegate {
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let made = newWebView(for: webView, configuration: configuration, navigationAction: navigationAction, windowFeatures: windowFeatures)
        // The new window's first request goes as the site's chosen browser, not asked for twice (#392).
        SiteUserAgents.prepare(made, for: navigationAction.request.url)
        return made
    }

    private func newWebView(for webView: WKWebView, configuration: WKWebViewConfiguration, navigationAction: WKNavigationAction,
                            windowFeatures: WKWindowFeatures) -> WKWebView? {
        // WebKit's request for a menu choice doesn't count as clicked.
        let isMenuChoice = BrowserWebView.hasPendingMenuChoice(for: webView)
        // An explicit menu choice wins over a click record.
        if !isMenuChoice {
            // A ⇧-click the page handles itself arrives as its own `window.open`, whose request carries no modifiers:
            // the click record is what says Zigzag Mini. Native clicks use the same precedence, so Command-Shift stays
            // a tab.
            let activation = newWindowActivation(for: navigationAction.request.url,
                                                 type: navigationAction.navigationType,
                                                 isMainFrame: navigationAction.sourceFrame.isMainFrame,
                                                 modifiers: navigationAction.modifierFlags,
                                                 buttonNumber: navigationAction.buttonNumber)
            if activation == .mini, let url = navigationAction.request.url {
                if openPageHandledMini(url) { return nil }
                host?.tab(self, openURL: url, disposition: .mini, by: linkSender(asker: navigationAction.sourceFrame.securityOrigin, wasClicked: true))
                return nil
            }
        }
        // Zigzag's own Open in New Tab, New Window or Zigzag Mini always opens, and Pin Link always pins; a page's own
        // request needs a click or your say.
        if !isMenuChoice, !PopupNotice.isClicked(navigationAction, in: webView, isPrivate: isPrivate) {
            // Page pop-up: a saved destination for the site opens without asking, else the banner asks and nothing
            // opens yet. Zigzag pages never open this way.
            guard Self.mayOpenInNewWebView(navigationAction.request.url) else { return nil }
            // A blank `window.open()` counts too, so allowed sites keep the open-blank-then-navigate pattern sign-ins
            // and payments use. WebKit passes a scheme-less URL, not nil.
            let (target, isBlank) = PopupNotice.popupTarget(navigationAction.request.url)
            // Pop-ups route like page links: app URLs ask, and anything the web can't open top-level (data:,
            // javascript:, file) opens nowhere.
            switch PopupNotice.route(target, from: url) {
            case .refuse:
                Diagnostics.note("Refused a page's pop-up", site: url?.host(), "\(target.scheme ?? "no scheme"):", isPrivate: isPrivate)
                return nil
            case .app:
                // Frame pop-ups stay silently blocked, so an iframe ad can't raise an app question.
                guard navigationAction.sourceFrame.isMainFrame else {
                    Diagnostics.note("Blocked a frame's pop-up", site: url?.host(),
                                     "\(target.scheme ?? "no scheme"):", isPrivate: isPrivate)
                    return nil
                }
                openFromPage(target, isClick: false, asker: navigationAction.sourceFrame.securityOrigin)
                return nil
            case .open:
                break
            }
            // A saved destination covers the whole site, including frame and blank pop-ups, but only Allow and Zigzag
            // Mini open those: This Tab or New Tab would navigate without a click.
            if !isPrivate, let stored = PopupNotice.storedAction(origin: SiteOrigin.of(url), profile: profile.id) {
                let destination = PopupNotice.destination(for: stored)
                guard PopupNotice.storedDestinationMayOpen(destination, forBlankOrFrame: isBlank || !navigationAction.sourceFrame.isMainFrame) else {
                    return nil
                }
                switch destination {
                case .deny:
                    return nil
                case .viewer where AgentControl.shared.opensBehind(self), .automatic:
                    // Legacy allow or Site Controls Allow: plain window.open opens a tab, a sized one a pop-up, as
                    // before the card. An AI app's doing opens no window over you, whatever the site keeps.
                    return host?.tab(self, createWebViewWith: configuration, for: navigationAction, features: windowFeatures)
                case .viewer:
                    // Return a real window while WebKit still offers it, so `window.opener` keeps working.
                    return PopupWindowController.open(configuration: configuration, features: windowFeatures, parent: webView.window, opener: self)
                case .thisTab, .newTab:
                    if let promptHost = host as? PromptHost {
                        PopupNotice.open(target, action: stored, from: self, in: promptHost)
                    }
                    return nil
                }
            }
            // Only the main frame asks, and only for an address; frame pop-ups are blocked silently and blank windows
            // have nothing to ask about yet.
            guard !isBlank, navigationAction.sourceFrame.isMainFrame else {
                Diagnostics.note("Blocked a frame's or a blank pop-up", site: url?.host(),
                                 "\(target.scheme ?? "no scheme"):", isPrivate: isPrivate)
                return nil
            }
            // For Report a Problem: whether you had just clicked or typed in a page, which WebKit didn't count.
            Diagnostics.note("Pop-up without a click", site: url?.host(),
                             PopupNotice.unclickedNote(inMini: host is MiniWindowController,
                                                       sinceInput: PageInput.since(in: webView) ?? -1),
                             isPrivate: isPrivate)
            return PopupNotice.ask(navigationAction, from: url, isPrivate: isPrivate, profile: profile.id, tab: self,
                                   in: host as? PromptHost, configuration: configuration, features: windowFeatures)
        }
        // Zigzag's own pages never open as a page's new window: Settings would show over it before anything loaded.
        guard Self.mayOpenInNewWebView(navigationAction.request.url) else {
            BrowserWebView.forgetMenuChoice(for: webView)
            return nil
        }
        // A link a rule wants goes straight to its app, never a blank window. Zigzag's Open in New Window or Tab still
        // opens.
        if !isMenuChoice, let url = navigationAction.request.url, PopupNotice.isUserInitiated(navigationAction),
           let rule = DownloadHandoff.firstMatch(url, appliesToLinks: true, isPrivate: isPrivate, in: profile) {
            _ = BrowserWebView.takePendingDisposition(for: webView)
            handOffInNewWindow(rule, url: url, request: navigationAction.request, webView: webView,
                               pageOrigin: askingOrigin(navigationAction, webView: webView),
                               wasClicked: navigationAction.navigationType == .linkActivated)
            return nil
        }
        // An app's link asks on this page, never in a new tab that stays behind empty.
        if !isMenuChoice, let url = navigationAction.request.url, Self.route(forPageLink: url, from: self.url) == .app {
            ExternalLinks.open(url, isMainFrame: true, isClick: PopupNotice.isUserInitiated(navigationAction), linkClick: false, from: webView,
                               asker: navigationAction.sourceFrame.securityOrigin, inNewWindow: true)
            return nil
        }
        let made = host?.tab(self, createWebViewWith: configuration, for: navigationAction, features: windowFeatures)
        // Only your click or your menu choice gets this far, so a file it opens counts as clicked.
        if let made, let url = navigationAction.request.url {
            DownloadCoordinator.expect(PageLink(site: askingOrigin(navigationAction, webView: webView), wasClicked: true), to: url, in: made)
        }
        return made
    }

    /// Rule caught a new-window link; the handoff is async, so no window is created.
    private func handOffInNewWindow(_ rule: DownloadRule, url: URL, request: URLRequest, webView: WKWebView,
                                    pageOrigin: String?, wasClicked: Bool) {
        let referrer = request.value(forHTTPHeaderField: "Referer").flatMap { URL(string: $0) } ?? self.url
        let base = DownloadHandoff.Request(url: url, referrer: referrer, pageOrigin: pageOrigin ?? SiteOrigin.of(webView.url ?? self.url),
                                           filename: DownloadTokens.filename(for: url, suggested: ""),
                                           space: Library.shared.space(spaceID)?.name ?? "",
                                           dataStore: webView.configuration.websiteDataStore, isPrivate: isPrivate,
                                           window: host?.hostWindow, tab: self, wasClicked: wasClicked)
        // For the tab it opens when the rule doesn't take it.
        let past = PageLink(site: base.pageOrigin, wasClicked: true, askedRule: rule.id)
        // A clicked link's question came before WebKit asked for the window.
        if wasClicked, ruleThatLeft(url) == rule.id {
            host?.tab(self, openURL: url, disposition: .foregroundTab, by: .link(past))
            return
        }
        Task { @MainActor in
            // Clicked again while it's still asked or sent, it's one handoff, as for a link that opens here.
            _ = await handoffsUnderWay.once(url, asLink: true) {
                var handoff = base
                let decision = await DownloadHandoff.decide(rule, request: handoff, tab: self, profile: self.profile.id)
                handoff.place = decision.place
                switch decision.gate {
                case .handOff:
                    let outcome = await DownloadHandoff.perform(rule, request: handoff)
                    if case .failed = outcome { DownloadHandoff.report(outcome, rule: rule, request: handoff) }
                    if outcome == .handedOff {
                        DownloadManager.shared.recordHandoff(rule, request: handoff, profile: self.profile.id)
                    }
                    // Declined or nowhere to open: open the tab it would have opened, since the window was already refused.
                    if case .noMatch = outcome { self.host?.tab(self, openURL: url, disposition: .foregroundTab, by: .link(past)) }
                case .browser:
                    // The window was refused, so open the link in a tab.
                    self.host?.tab(self, openURL: url, disposition: .foregroundTab, by: .link(past))
                case .cancel:
                    break
                }
                return true
            }
        }
    }

    func webViewDidClose(_ webView: WKWebView) {
        // The page agreed to close when asked (`askToLeave`): whoever asked closes it.
        if leaving.pageCloses(webView) { return }
        host?.tabDidRequestClose(self)
    }

    /// A link to this tab by its name, or the page that opened it calling `focus()` (WKUIDelegatePrivate, unpublished).
    /// Without it, WebKit loads the link here with the tab still behind.
    @objc(_focusWebView:)
    func webViewWantsFocus(_ webView: WKWebView) {
        guard !isUnattended, PageInput.bringsForward(webView) else { return }
        ComingForward.asks("a page's link to an open tab")
        host?.tabWantsToBeShown(self)
    }

    /// Asks the page whether it may close, as Safari does before closing a tab: a page with changes it may lose asks
    /// "Leave this page?" first. At once without a page (a sleeping tab) or when the page has no beforeunload handler.
    /// `done(false)`: you chose to stay, or it's already asking, and then its question comes back in front of you.
    func askToLeave(_ done: @escaping (Bool) -> Void) {
        guard let webView else { done(true); return }
        leaving.ask(webView, show: { showQuestion() }, done: done)
    }

    /// Closed by an extension or a script: a page with changes it may lose asks first, as when you close it. `done` once
    /// it has closed or stays.
    func closeUnlessItStays(_ done: @escaping () -> Void = {}) {
        // No one is there to answer.
        guard !isUnattended else { closeInItsWindow(); done(); return }
        askToLeave { [weak self] leaves in
            if leaves, let self, !isClosed { closeInItsWindow() }
            done()
        }
    }

    private func closeInItsWindow() {
        let window = host as? BrowserWindowController
        let holder = window?.tabManager.tab(with: id) === self ? window : WindowManager.shared.controllers.first { $0.tabManager.tab(with: id) === self }
        holder?.tabManager.close(self)
    }

    /// Its question comes to the front, a Mini over another tab asking first. `then(false)`: the Mini stays, so it does.
    private func showQuestion(then: @escaping (Bool) -> Void = { _ in }) {
        guard let browser = host as? BrowserWindowController else {
            comeForwardToAsk()
            then(true)
            return
        }
        browser.inPageMini.makeRoom(for: self) { [weak self] cleared in
            if cleared, let self, leaving.questionShows { comeForwardToAsk() }
            then(cleared)
        }
    }

    /// Its tab comes to the front, so what it asks as it closes isn't asked out of sight.
    private func comeForwardToAsk() {
        guard !isUnattended else { return }
        ComingForward.asks("a page asking before it closes")
        comesForwardToAsk = true
        defer { comesForwardToAsk = false }
        host?.tabWantsToBeShown(self)
        (host as? BrowserWindowController)?.inPageMini.makeWay(for: self)
    }

    /// Several pages, one after another; `done(false)` at the first that stays.
    static func askToLeave(_ pages: [any AsksToLeave], done: @escaping (Bool) -> Void) {
        guard let first = pages.first else { done(true); return }
        first.askToLeave { leaves in
            guard leaves else { done(false); return }
            askToLeave(Array(pages.dropFirst())) { othersLeave in
                if !othersLeave { first.staysAfterAll() }
                done(othersLeave)
            }
        }
    }

    /// Right-click › Download Image or Download Linked File. WebKit hands these to the browser through this
    /// (unpublished but long-standing) delegate method; without it they'd go nowhere.
    @objc(_webView:contextMenuDidCreateDownload:)
    func webView(_ webView: WKWebView, contextMenuDidCreate download: WKDownload) {
        DownloadManager.shared.track(download, window: host?.hostWindow).startedByYou = true
    }

    /// A page's own Print button (`window.print()`): WebKit asks the browser to print through this (WKUIDelegatePrivate,
    /// unpublished, as Safari answers it); without it the button does nothing. The print panel comes up as for ⌘P, and
    /// the page waits until it's done, so its own "after print" steps run when they should. An iframe's print()
    /// prints that frame; a background tab's is let be.
    @objc(_webView:printFrame:pdfFirstPageSize:completionHandler:)
    func webView(_ webView: WKWebView, printFrame frame: AnyObject?, pdfFirstPageSize size: CGSize, completionHandler: @escaping () -> Void) {
        // No one there to print for.
        guard !isUnattended else { noteUnanswered(.print); completionHandler(); return }
        PagePrinting.printForPage(webView, frame: frame, in: host?.hostWindow, completion: completionHandler)
    }

    /// The same request from older WebKit, which doesn't wait.
    @objc(_webView:printFrame:)
    func webView(_ webView: WKWebView, printFrame frame: AnyObject?) {
        guard !isUnattended else { noteUnanswered(.print); return }
        PagePrinting.printForPage(webView, frame: frame, in: host?.hostWindow, completion: {})
    }

    /// The window the page is told it's in (`window.outerWidth` and the rest): the page's own place on screen
    /// (PageWindowFrame). WKUIDelegatePrivate, unpublished; without it a page sees a window of no size at all.
    @objc(_webView:getWindowFrameWithCompletionHandler:)
    func webView(_ webView: WKWebView, getWindowFrameWithCompletionHandler completion: @escaping (CGRect) -> Void) {
        completion(PageWindowFrame.frame(of: webView, hostWindow: host?.hostWindow))
    }

    /// The key icon macOS 27 shows in sign-in fields (AutofillKeyIcon), clicked. WebKit reports it through this
    /// (WKUIDelegatePrivate, unpublished); without it the click is only a click on the field.
    @objc(_webView:didClickAutoFillButtonWithUserInfo:)
    func webView(_ webView: WKWebView, didClickAutoFillButtonWithUserInfo userInfo: Any?) {
        guard let webView = webView as? BrowserWebView else { return }
        Autofill.shared.keyIconClicked(in: webView)
    }

    /// Reported by our hover script: the link under the pointer, or nil. `quiet` keeps the readable text for a menu
    /// without showing the link preview after the press that hid it.
    func hoveredLinkChanged(_ url: URL?, text: String? = nil, quiet: Bool = false) {
        // The page is going: a hover from it is for a page that won't be here, and must not bring the preview back
        // after the click cleared it.
        guard !isLeavingPage else { return }
        if let url { lastHoveredLink = (url, text ?? "") }
        if !quiet { host?.tab(self, hoveringLink: url) }
    }

    /// The floating video's Return button. WebKit puts the video back only once its page is on screen, and asks the
    /// browser to show it here (WKUIDelegatePrivate, unpublished). Without it, Return from another tab does nothing.
    @objc(_webViewFullscreenMayReturnToInline:)
    func webViewFullscreenMayReturnToInline(_ webView: WKWebView) {
        ComingForward.asks("Picture in Picture's Return")
        host?.tabWantsToBeShown(self)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
        noteUnanswered(.alert, message)
        await PageDialogs.alert(message: message, frame: frame, window: scriptWindow)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        noteUnanswered(.confirm, message)
        return await PageDialogs.confirm(message: message, frame: frame, window: scriptWindow)
    }

    /// The page asks before it goes with changes it may lose (WKUIDelegatePrivate, unpublished); without it WebKit
    /// lets it go without asking.
    @objc(_webView:runBeforeUnloadConfirmPanelWithMessage:initiatedByFrame:completionHandler:)
    func webView(_ webView: WKWebView, runBeforeUnloadConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        // WebKit can carry a restored document's old user activation across a close. Revalidating that
        // untouched copy mustn't ask to leave it again. A click or key in the new view still gets the prompt.
        if webView === self.webView, awaitsReload, let refresh = restoreRefresh, !hasStarted(refresh),
           !leaving.isAsking, !PageInput.hasBeenUsed(webView) {
            restoreRefresh = nil
            return completionHandler(true)
        }
        // Asked already: by Zigzag, for another site, or for the load this one replaces (`loadedAgain`).
        let replaces = loadedAgain?.load.map { !hasStarted($0) } == true && leaving.hasAgreed(webView)
        if !leaving.isAsking, replaces || leaving.agreedLoad != nil { return completionHandler(true) }
        // With no one there it leaves, as WebKit did without asking, and the app is told.
        noteUnanswered(.leave, message)
        leaving.pageAsks()
        guard leaving.isClosing, !PageDialogs.areBlocked(webView) else {
            // A swipe's picture would lie over the question.
            (webView as? BrowserWebView)?.swipeNavigator.pageArrived()
            askWhetherToLeave(webView, completionHandler)
            return
        }
        showQuestion { [weak self] cleared in
            // Its page may have stopped while the Mini asked: nothing is left to ask about.
            guard let self, cleared, leaving.isAsking else {
                completionHandler(false)
                self?.leaving.answered(false)
                return
            }
            askWhetherToLeave(webView, completionHandler)
        }
    }

    private func askWhetherToLeave(_ webView: WKWebView, _ completionHandler: @escaping (Bool) -> Void) {
        Task { @MainActor in
            let leaves = await PageDialogs.leave(webView, window: promptWindow)
            completionHandler(leaves)
            leaving.answered(leaves)
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? {
        noteUnanswered(.prompt, prompt)
        return await PageDialogs.prompt(message: prompt, defaultText: defaultText, frame: frame, window: scriptWindow)
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
        // With no window, the panel would open alone mid-screen: no one there, no file.
        guard !isUnattended else { noteUnanswered(.filePicker); return nil }
        // An AI app's click: no panel it can't answer; its answer says to use upload_file.
        if AgentControl.shared.isClicking(id) { AgentControl.shared.noteRefusedChooser(id); return nil }
        return await PageDialogs.openPanel(parameters: parameters, window: host?.hostWindow)
    }

    /// WebKit's own question for location (not public API, but how Safari asks): answered with Zigzag's prompt.
    @objc(_webView:requestGeolocationPermissionForOrigin:initiatedByFrame:decisionHandler:)
    private func webView(_ webView: WKWebView, requestGeolocationPermissionFor origin: WKSecurityOrigin, initiatedBy frame: WKFrameInfo,
                 decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        Task { decisionHandler(await SitePermissions.requestLocation(origin: origin, window: promptWindow, isPrivate: isPrivate, tab: self, profile: profile.id)) }
    }

    /// A page checking whether it's allowed something before it asks; without an answer WebKit says you'd be asked.
    @objc(_webView:queryPermission:forOrigin:completionHandler:)
    private func webView(_ webView: WKWebView, queryPermission name: String, for origin: WKSecurityOrigin,
                         completionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        completionHandler(SitePermissions.state(of: name, origin: SiteOrigin.of(origin), page: SiteOrigin.of(webView.url), tab: self, profile: profile.id))
    }

    // The completion-handler form: its Swift async name differs between SDKs, and a near miss is never called.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType, decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        // Camera and microphone don't need WebRTC; it's only offered when a page starts a call (`WebRTCProtection`).
        Task { decisionHandler(await SitePermissions.request(origin: origin, type: type, window: promptWindow, isPrivate: isPrivate, tab: self, profile: profile.id)) }
    }

    /// Screen sharing (Meet, Zoom, Teams). WebKit asks the browser through this unpublished method; the answer
    /// (`DisplayCaptureChoice`) is 2 for macOS's window picker, 1 for its screen picker, 0 for no. Asked every time.
    @objc(_webView:requestDisplayCapturePermissionForOrigin:initiatedByFrame:withSystemAudio:decisionHandler:)
    func webView(_ webView: WKWebView, requestDisplayCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                 withSystemAudio: Bool, decisionHandler: @escaping (Int) -> Void) {
        Task { @MainActor in
            decisionHandler(await SitePermissions.requestDisplayCapture(origin: origin, window: promptWindow, tab: self, profile: profile.id).rawValue)
        }
    }
}


// MARK: - PDFs

extension Tab {
    /// Whether the page is a PDF, asked of the document itself so Back, Forward and restored tabs are caught too.
    /// A PDF gets Zigzag's viewer, read in the sandboxed PDF helper; anything else drops it. `fresh`: a new load of
    /// the page (Reload, or going to the same address again), which fetches the PDF again even if it's showing.
    func checkForPDF(_ webView: WKWebView, fresh: Bool = false) {
        guard let url = webView.url, !url.absoluteString.hasPrefix("blob:"), url.scheme != "data" else {
            showsPDF = false
            (webView as? BrowserWebView)?.isPDF = false
            setPDFViewer(nil)
            return
        }
        // The response said PDF: the viewer goes up now, while WebKit still loads it (the page can't be asked till then).
        if pdfResponseURL == url { showPDF(url, in: webView, userAgent: nil, fresh: fresh) }
        // Runs in Zigzag's world, without a user gesture (`runOwnScript`).
        webView.runOwnScript(Self.pdfCheckScript) { [weak self, weak webView] answer in
            MainActor.assumeIsolated {
                guard let self, let webView, webView === self.webView, webView.url == url else { return }
                let contentType = (try? answer.get()) as? String
                // While a PDF still loads, WebKit's page may not say so yet: the response already did.
                guard contentType == "application/pdf" || self.pdfResponseURL == url else {
                    self.showsPDF = false
                    (webView as? BrowserWebView)?.isPDF = false
                    if self.pdfViewer != nil { self.setPDFViewer(nil) }
                    return
                }
                self.showPDF(url, in: webView, userAgent: webView.sentUserAgent, fresh: fresh && self.pdfResponseURL != url)
            }
        }
    }

    /// The PDF's name until it has a title: the response's, else the file's, else the site.
    fileprivate func pdfName(of url: URL) -> String {
        HistoryStore.pdfName(of: url, suggested: pdfNames[url.withoutFragment])
    }

    /// Asks the page whether it's a PDF.
    static let pdfCheckScript = "document.contentType"

    /// The page at `url` is a PDF: Zigzag's viewer over it, unless it's showing already (and this isn't a new load).
    private func showPDF(_ url: URL, in webView: WKWebView, userAgent: String?, fresh: Bool) {
        self.showsPDF = true
        (webView as? BrowserWebView)?.isPDF = true
        let showing = self.pdfViewer?.url == url
        // A PDF has no page title, so the last page's would linger: it's named by its file until it says more.
        if !showing {
            self.titleIsPageBefores = false
            self.title = pdfName(of: url)
            self.changed.send(.title)
        }
        // A form's reply, or one ours couldn't open (on this page, or one that brought the helper down this session, which
        // a reload would only bring down again): WebKit's own viewer shows it.
        guard self.pageIsGet, !self.pdfFailed.contains(url), !SafePDF.broughtDownTheHelper(url),
              !(self.pdfResponseURL == url && self.pdfResponseTooLarge) else {
            if self.pdfViewer != nil { self.setPDFViewer(nil) }
            return
        }
        guard fresh || !showing else { return }
        // A quiet blank over WebKit's own viewer at once, so it never shows before ours.
        let viewer = PDFViewerView(url: url, isPrivate: self.isPrivate, profile: self.profile.id)
        viewer.serverName = pdfNames[url.withoutFragment]
        // WebKit doesn't ask about Back and Forward between two #parts of one PDF: the address names the page there too.
        let movedWithin = !showing && self.pdfViewer?.url.withoutFragment == url.withoutFragment
        viewer.opensAtNamedPage = pdfNewVisit || movedWithin
        viewer.onOpenLink = { [weak self] link, click in self?.openPDFLink(link, click: click) }
        viewer.onExternalLink = { [weak webView] link in
            if let webView { ExternalLinks.open(link, isMainFrame: true, isClick: true, from: webView, fromPDF: true) }
        }
        viewer.onSwipe = { [weak webView] event, room in (webView as? BrowserWebView)?.handleSwipe(event, room: room) ?? false }
        // The helper failed on it later (crashed on it, or took too long): WebKit's viewer underneath shows it.
        viewer.onFail = { [weak self, weak viewer] in
            guard let self, let viewer, self.pdfViewer === viewer else { return }
            self.pdfFailed.insert(url)
            self.setPDFViewer(nil)
        }
        self.setPDFViewer(viewer)
        self.pdfTask = Task { @MainActor [weak self, weak webView, weak viewer] in
            guard let webView else { return }
            let data = await PDFViewerView.load(url, from: webView, userAgent: userAgent)
            var opened: (SafePDF, SafePDF.Info)?
            if let data { opened = await PDFViewerView.open(data, from: url) }
            guard !Task.isCancelled, let self, let viewer, self.pdfViewer === viewer, self.webView === webView, webView.url == url else { return }
            // Couldn't fetch or open it: WebKit's viewer underneath shows instead, and stays.
            guard let (document, info) = opened else {
                self.pdfFailed.insert(url)
                self.setPDFViewer(nil)
                return
            }
            viewer.show(document, info: info)
            // The PDF's own title, when it has one, rather than its file name.
            if let name = info.title {
                viewer.documentTitle = name
                self.title = name
                self.changed.send(.title)
            }
        }
    }

    /// ⌘+ (1), ⌘− (-1) or ⌘0 (0) on Zigzag's PDF viewer, whichever window shows the tab; false when it shows none.
    func zoomPDF(_ step: Int) -> Bool {
        guard let pdfViewer else { return false }
        if step > 0 { pdfViewer.zoomIn() } else if step < 0 { pdfViewer.zoomOut() } else { pdfViewer.fitWidth() }
        return true
    }

    fileprivate func setPDFViewer(_ viewer: PDFViewerView?) {
        guard viewer !== pdfViewer else { return }
        // The old viewer's fetch has nowhere to go.
        pdfTask?.cancel()
        pdfTask = nil
        // Its PDF's connection to the helper ends with it.
        pdfViewer?.document?.close()
        pdfViewer = viewer
        viewer?.onDarkGroundChange = { [weak self] in self?.changed.send(.darkPage) }
        changed.send(.pdf)
    }
}

extension Tab {
    /// The viewer couldn't fetch or read its file (a sign-in it can't send, past its limit): the file opens here as it
    /// would without the viewer, and keeps doing so in this tab until it's typed or linked to again.
    func fileViewerFailed(on source: URL) {
        fileViewerFailures.insert(source.withoutFragment)
        load(source, by: .zigzag)
    }
}

// MARK: - Quick Look

extension Tab {
    /// Quick Look comes and goes with the tab's address: an Office or Apple document's viewer over its blank page.
    /// `fresh`: Reload, or going to the same document again, which reads it again even if it's showing.
    fileprivate func refreshQuickLook(fresh: Bool = false) {
        guard let webView, let source = QuickLookPage.source(of: url) else {
            setQuickLookViewer(nil)
            return
        }
        guard fresh || quickLookViewer?.source != source else { return }
        let viewer = QuickLookViewerView(source: source, name: QuickLookPage.name(of: url), isPrivate: isPrivate, profile: profile.id)
        viewer.setZoom(documentZooms[source] ?? 1)
        viewer.onZoom = { [weak self] zoom in self?.documentZooms[source] = zoom }
        // Its fetch failed: Download fetches it as any download, from the page.
        viewer.onDownloadFromPage = { [weak webView] in
            guard let webView else { return }
            let window = webView.window
            webView.startDownload(using: URLRequest(url: source)) { DownloadManager.shared.track($0, window: window) }
        }
        setQuickLookViewer(viewer)
        viewer.load(from: webView)
    }

    /// The page under a document is blank: the document is read again instead. If its site no longer sends it, the
    /// tab goes to its address and shows what comes, such as the sign-in page.
    fileprivate func reloadDocument() {
        refreshQuickLook(fresh: true)
        guard let viewer = quickLookViewer, !viewer.source.isFileURL else { return }
        // Not on a first open: a site that sends WebKit the document and the viewer a page would loop.
        viewer.onFetchFailed = { [weak self, weak viewer] in
            guard let self, let viewer, self.quickLookViewer === viewer else { return }
            // Once the blank page is here: begun before WebKit has decided on that one, this load puts the document's
            // address back for a moment, and its viewer with it.
            Task { [weak self, weak viewer] in
                for _ in 0..<100 where self?.webView?.isLoading == true { try? await Task.sleep(for: .milliseconds(20)) }
                guard let self, let viewer, self.quickLookViewer === viewer else { return }
                self.load(viewer.source, by: .zigzag)
            }
        }
    }

    fileprivate func setQuickLookViewer(_ viewer: QuickLookViewerView?) {
        guard viewer !== quickLookViewer else { return }
        quickLookViewer?.close()
        quickLookViewer = viewer
        changed.send(.pdf)
    }
}

// MARK: - File header

extension Tab {
    /// A file page's bar comes and goes with the tab's address, its switches following the address's fragment.
    fileprivate func refreshFileHeader() {
        guard webView != nil, let kind = FilePage.kind(of: url), let source = FilePage.source(of: url)?.withoutFragment else {
            setFileHeader(nil)
            return
        }
        let fragment = url?.fragment
        if fileHeader?.source != source || fileHeaderKind != kind {
            let labels = FilePage.Labels.current
            let name = source.lastPathComponent.removingPercentEncoding ?? source.lastPathComponent
            let header = FileHeaderView(source: source, name: name.isEmpty ? (source.host() ?? "") : name,
                                        place: source.isFileURL ? .finder : .none, opens: source.isFileURL, wraps: kind == .text,
                                        views: (labels.preview, kind == .markdown ? labels.source : labels.raw))
            header.onWrap = { [weak self] on in self?.showFilePage(fragment: on ? nil : FilePage.noWrapAnchor) }
            header.onRaw = { [weak self, weak header] raw in
                // Preview comes back with Wrap as you left it.
                self?.showFilePage(fragment: raw ? FilePage.sourceAnchor : header?.wrapBox?.isOn == false ? FilePage.noWrapAnchor : nil)
            }
            fileHeaderKind = kind
            setFileHeader(header)
        }
        fileHeader?.show(wrap: fragment != FilePage.noWrapAnchor, raw: fragment == FilePage.sourceAnchor)
    }

    /// Goes to the page's switch as its own link would, so the choice is kept in the address and Back undoes it.
    func showFilePage(fragment: String?) {
        guard let webView, FilePage.isViewer(webView.url) else { return }
        let hash = fragment ?? ""
        guard hash.allSatisfy({ $0.isLetter || $0 == "-" }) else { return }
        // As a click, so Back stops at it: WebKit skips history a script makes without one.
        webView.evaluateJavaScript("location.href = '#\(hash)'", in: nil, in: .defaultClient) { _ in }
    }

    fileprivate func setFileHeader(_ header: FileHeaderView?) {
        guard header !== fileHeader else { return }
        fileHeader = header
        if header == nil { fileHeaderKind = nil }
        changed.send(.pdf)
    }
}

// MARK: - Settings

extension Tab {
    /// Settings comes and goes with the tab's address, and its section follows what comes after it.
    fileprivate func refreshSettingsPage() {
        guard webView != nil, SettingsPage.isSettings(url) else {
            if settingsView != nil {
                settingsView = nil
                changed.send(.settings)
                // Leaving Settings for a page: the gear goes with it, and the page's own icon comes in.
                favicon = url.flatMap { FaviconStore.shared.cachedIcon(for: $0) }
                changed.send(.favicon)
                if favicon == nil { refreshFavicon() }
            }
            return
        }
        // Website Data is part of Privacy until there's a second profile.
        let pane = SettingsPage.pane(for: url).shown(manyProfiles: Library.shared.hasManyProfiles)
        if let settingsView {
            if settingsView.pane != pane { settingsView.show(pane) }
            return
        }
        let view = SettingsView(pane: pane)
        if let asked = settingsProfileAsked { view.choose(profile: asked) }
        settingsProfileAsked = nil
        if let asked = settingsExtensionAsked { view.showExtension(asked) }
        settingsExtensionAsked = nil
        view.onPaneChange = { [weak self] pane in self?.settingsAddressFollows(pane) }
        settingsView = view
        changed.send(.settings)
    }

    /// Opens a section of the Settings this tab shows, or takes the tab there.
    func showSettings(_ pane: SettingsPane) {
        guard let settingsView else { load(SettingsPage.url(for: pane)); return }
        settingsView.show(pane)
        settingsAddressFollows(pane)
    }

    /// Shows a profile's things in the Settings this tab shows, now or once its page is there.
    func showSettings(of profile: UUID) {
        if let settingsView { settingsView.choose(profile: profile) } else { settingsProfileAsked = profile }
    }

    /// Opens one extension's box in the Settings this tab shows, now or once its page is there.
    func showSettings(extension id: String) {
        if let settingsView { settingsView.showExtension(id) } else { settingsExtensionAsked = id }
    }

    /// The address names the section, without adding a page to Back and Forward, so the tab comes back to it.
    private func settingsAddressFollows(_ pane: SettingsPane) {
        let path = pane == .general ? "/" : "/" + pane.path
        webView?.evaluateJavaScript("history.replaceState(null, '', '\(path)')")
    }
}

/// A page that asks "Leave this page?" before it closes: a tab's, a Zigzag Mini's or a pop-up's.
@MainActor protocol AsksToLeave: AnyObject {
    func askToLeave(_ done: @escaping (Bool) -> Void)
    /// It agreed to go, but a page asked after it stays, so nothing closes.
    func staysAfterAll()
}

extension AsksToLeave { func staysAfterAll() {} }
extension Tab: AsksToLeave {}

/// A page asked whether it may close (`WKWebView.tryClose`), until it has answered. WebKit gives it 50 ms and then closes
/// it unasked: one that's only busy or suspended too, and one you've just chosen to stay on, if it's slow to hear so.
final class LeaveAsk {
    /// WebKit's own wait (`tryCloseTimeoutDelay`, 50 ms), less what its clock and ours may differ by.
    static let webKitWait: TimeInterval = 0.04
    /// How long a page that has said nothing by then has, before it closes all the same. Tests set their own.
    static var patience: TimeInterval = 2
    /// How long after Stay a close is still WebKit's own.
    static let stays: TimeInterval = 1

    /// Whoever waits on it: who asked first, and any who asked again while it was deciding.
    private var answers: [(Bool) -> Void] = []
    private var turn = 0
    private var askedAt: TimeInterval = 0
    private var stayedAt = -TimeInterval.infinity
    /// WebKit can send its close before the question is answered, or after Leave.
    private enum Question { case none, asking, approved }
    private var question: Question = .none
    var questionShows: Bool { question == .asking }
    /// A close waits on that question, or did until it was called off: WebKit's own close may still come after it.
    private var isForClose = false
    /// WebKit gave up on it: a yes that comes later isn't passed on.
    private var timedOut = false
    /// Only loads wait on it (`agrees`): its question shows where the page is, and comes to the front for a close alone.
    private var isForLoad = false

    var isAsking: Bool { !answers.isEmpty }
    var isClosing: Bool { isAsking && !isForLoad }
    private let clock: () -> TimeInterval
    private var now: TimeInterval { clock() }

    init(clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) { self.clock = clock }

    /// Asks `page` whether it may go, at once when it has no beforeunload handler. With its question up already, `show`
    /// brings that one to the front and nothing closes; a load (`forLoad`) waits for its answer. Asked again while it
    /// decides, all get the one answer.
    func ask(_ page: WKWebView, forLoad: Bool = false, show: () -> Void, done: @escaping (Bool) -> Void) {
        if questionShows, !isAsking || PageDialogSheet.isUp(on: page) {
            if forLoad {
                if !isAsking { isForLoad = true }
                answers.append(done)
            } else {
                show()
                done(false)
            }
            return
        }
        // WebKit's wait starts in `tryClose`.
        let start = now
        guard isAsking || !page.tryClose() else { done(true); return }
        PageDialogs.endScriptDialogs(page)
        isForLoad = forLoad && (isForLoad || !isAsking)
        ask(from: start, done)
    }

    func ask(from start: TimeInterval? = nil, _ done: @escaping (Bool) -> Void) {
        answers.append(done)
        guard answers.count == 1 else { return }
        turn += 1
        askedAt = start ?? now
        timedOut = false
    }

    /// The page has changes it may lose: its question is about to show.
    func pageAsks() {
        question = .asking
        isForClose = isAsking
    }

    /// You answered its question. After Leave, WebKit closes the page (`pageCloses`), unless it had given up on it.
    func answered(_ leaves: Bool) {
        if leaves, !isForClose || isForLoad { agreedAt = now }
        if leaves, isAsking, isForClose, !timedOut {
            question = .approved
            return
        }
        if !leaves, isForClose { stayedAt = now }
        finish(leaves)
    }

    /// The page went another way, or its window did.
    func callOff() { finish(false) }

    /// `webViewDidClose`: false when the page closes itself, asked by no one.
    func pageCloses(_ webView: WKWebView) -> Bool {
        guard isAsking else { return now - stayedAt < Self.stays }
        if questionShows {
            timedOut = true
            return true
        }
        guard question != .approved, now - askedAt >= Self.webKitWait else { finish(true); return true }
        // It may still be about to ask. A script runs once it's done deciding, after its question if it has one.
        timedOut = true
        let asked = turn
        let closes = { [weak self] in
            guard let self, turn == asked, isAsking, !questionShows else { return }
            finish(true)
        }
        webView.runOwnScript("0") { _ in closes() }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.patience) { MainActor.assumeIsolated { closes() } }
        return true
    }

    // MARK: A load to another site

    /// How long a page that agreed to go isn't asked again, for what's loaded in its place: a document's viewer, or
    /// http where https can't be reached.
    static let agreesFor: TimeInterval = 30
    private var agreedAt = -TimeInterval.infinity
    /// The load it agreed to when Zigzag asked, until that starts: WebKit may ask about it as well.
    private(set) weak var agreedLoad: WKNavigation?
    private weak var startedLoad: WKNavigation?

    func loadStarted(_ load: WKNavigation?) {
        startedLoad = load
        if load === agreedLoad { agreedLoad = nil }
    }

    /// Whether `page` agreed to go a moment ago, and you haven't used it since.
    func hasAgreed(_ page: WKWebView) -> Bool {
        let since = now - agreedAt
        return since < Self.agreesFor && since < PageInput.sincePress(in: page, now: now) ?? .infinity
    }

    /// Whether `page` may go for a load of `url`. WebKit asks the page itself only for a load that stays in its process,
    /// so for another site's Zigzag asks it here, once, before the load starts.
    func agrees(to load: WKNavigation, going url: URL, on page: WKWebView) async -> Bool {
        guard load !== startedLoad, PageInput.hasBeenUsed(page), !hasAgreed(page),
              let here = WebKitPrivateAPI.committedURL(of: page), Tab.site(of: here) != Tab.site(of: url) else { return true }
        let leaves = await withCheckedContinuation { answer in
            ask(page, forLoad: true, show: {}) { answer.resume(returning: $0) }
        }
        if leaves {
            agreedAt = now
            agreedLoad = load
        }
        return leaves
    }

    private func finish(_ leaves: Bool) {
        question = .none
        isForLoad = false
        // Emptied first: the first to hear may close the page, which calls the rest off.
        let waiting = answers
        answers = []
        waiting.forEach { $0(leaves) }
    }
}

extension WKWebView {
    /// WebKit's `_tryClose`: true when the page can close at once; else it asks the page and calls `webViewDidClose`
    /// once it agrees.
    func tryClose() -> Bool {
        let close = NSSelectorFromString("_tryClose")
        guard responds(to: close) else { return true }
        typealias TryClose = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(method(for: close), to: TryClose.self)(self, close)
    }

    /// Mutes everything the page plays, Web Audio included, as WebKit's own tab muting does, and answers whether the
    /// page's sound is muted now. Nil where WebKit doesn't offer it.
    ///
    /// WebKit keeps one set of muted flags for the page (`_WKMediaMutedState`): its sound, and the camera, microphone
    /// and screen it's capturing. Setting it replaces them all, so only the sound's flag changes here: muting a tab
    /// in a call must never turn its muted microphone back on, nor unmuting it the camera.
    @discardableResult
    func setPageAudioMuted(_ muted: Bool) -> Bool? {
        let set = NSSelectorFromString("_setPageMuted:")
        guard responds(to: set) else { return nil }
        let flags = Self.mutedFlags(pageMutedState ?? 0, audioMuted: muted)
        typealias SetMuted = @convention(c) (AnyObject, Selector, Int) -> Void
        unsafeBitCast(method(for: set), to: SetMuted.self)(self, set, flags)
        return pageMutedState.map(Self.isAudioMuted) ?? muted
    }

    /// WebKit's muted flags for the page, when it says.
    var pageMutedState: Int? {
        let get = NSSelectorFromString("_mediaMutedState")
        guard responds(to: get) else { return nil }
        typealias MutedState = @convention(c) (AnyObject, Selector) -> Int
        return unsafeBitCast(method(for: get), to: MutedState.self)(self, get)
    }

    /// Whether the page is sharing or recording the screen or a window, muted or not (WebKit's `_displayCaptureState`).
    var isSharingScreen: Bool {
        guard responds(to: Self.displayCaptureSelector) else { return false }
        typealias CaptureState = @convention(c) (AnyObject, Selector) -> Int
        return unsafeBitCast(method(for: Self.displayCaptureSelector), to: CaptureState.self)(self, Self.displayCaptureSelector) != 0
    }
    static let displayCaptureSelector = NSSelectorFromString("_displayCaptureState")

    /// `_WKMediaAudioMuted`: the page's sound. The other flags are its capture devices and screen capture.
    nonisolated static let audioMutedFlag = 1

    nonisolated static func mutedFlags(_ current: Int, audioMuted: Bool) -> Int {
        audioMuted ? current | audioMutedFlag : current & ~audioMutedFlag
    }

    nonisolated static func isAudioMuted(_ flags: Int) -> Bool { flags & audioMutedFlag != 0 }
}

#if DEBUG
/// The test host plays pages on the owner's Mac without a sound: WebKit mutes every page, Web Audio too, while Zigzag
/// still sees each page muted only where it asked (`setPageAudioMuted`).
nonisolated enum TestHostSound {
    private typealias SetMuted = @convention(c) (AnyObject, Selector, Int) -> Void
    private typealias MutedState = @convention(c) (AnyObject, Selector) -> Int
    private typealias Initialize = @convention(c) (AnyObject, Selector, AnyObject) -> Void
    private static let setSelector = NSSelectorFromString("_setPageMuted:")
    private static let stateSelector = NSSelectorFromString("_mediaMutedState")
    private static let initializeSelector = NSSelectorFromString("_initializeWithConfiguration:")
    /// Whether Zigzag asked each web view's sound muted.
    nonisolated(unsafe) private static let asked = NSMapTable<WKWebView, NSNumber>.weakToStrongObjects()
    nonisolated(unsafe) private static var webKitState: MutedState?
    nonisolated(unsafe) private(set) static var isInstalled = false

    static func install() {
        guard !isInstalled,
              let setMethod = class_getInstanceMethod(WKWebView.self, setSelector),
              let stateMethod = class_getInstanceMethod(WKWebView.self, stateSelector),
              let initializeMethod = class_getInstanceMethod(WKWebView.self, initializeSelector) else { return }
        let set = unsafeBitCast(method_getImplementation(setMethod), to: SetMuted.self)
        let state = unsafeBitCast(method_getImplementation(stateMethod), to: MutedState.self)
        let initialize = unsafeBitCast(method_getImplementation(initializeMethod), to: Initialize.self)
        let flag = WKWebView.audioMutedFlag
        let setMuted: @convention(block) (WKWebView, Int) -> Void = { webView, flags in
            asked.setObject(NSNumber(value: WKWebView.isAudioMuted(flags)), forKey: webView)
            set(webView, setSelector, flags | flag)
        }
        let mutedState: @convention(block) (WKWebView) -> Int = { webView in
            WKWebView.mutedFlags(state(webView, stateSelector), audioMuted: asked.object(forKey: webView)?.boolValue ?? false)
        }
        let initializeQuietly: @convention(block) (WKWebView, AnyObject) -> Void = { webView, configuration in
            initialize(webView, initializeSelector, configuration)
            set(webView, setSelector, state(webView, stateSelector) | flag)
        }
        method_setImplementation(setMethod, imp_implementationWithBlock(setMuted))
        method_setImplementation(stateMethod, imp_implementationWithBlock(mutedState))
        method_setImplementation(initializeMethod, imp_implementationWithBlock(initializeQuietly))
        webKitState = state
        isInstalled = true
    }

    /// WebKit's own muted flags for the page, not what Zigzag asked.
    static func webKitMutedState(of webView: WKWebView) -> Int? {
        webKitState.map { $0(webView, stateSelector) }
    }
}
#endif

/// Tabs holding a drawn picture of their page, least lately pictured first. Past `budget` together, the oldest out
/// of sight keep theirs compressed instead (`Tab.packPicture`), drawn again only as they're shown; the tab in sight
/// and those pictured lately keep theirs ready for a switch, a swipe or a preview.
@MainActor
enum TabPictures {
    private struct Held { weak var tab: Tab? }
    private static var held: [Held] = []

    /// What drawn pictures may take together: the same as `SnapshotStore.memoryBudget`, about twelve screenfuls.
    static let budget = SnapshotStore.memoryBudget

    /// Whether a swipe in some window may show `tab`'s picture at once (`TabManager.keepsPictureDrawn`).
    static func keepsDrawn(_ tab: Tab) -> Bool {
        WindowManager.shared.everyController.contains { $0.tabManager.keepsPictureDrawn(tab) }
    }

    /// `tab`'s picture changed or was drawn: it's the latest, and the oldest out of sight are packed past `budget`.
    static func note(_ tab: Tab) {
        held.removeAll { $0.tab == nil || $0.tab === tab }
        tab.keepPicture()
        guard tab.drawnPictureBytes > 0 else { return }
        held.append(Held(tab: tab))
        let tabs = held.compactMap(\.tab)
        let bytes = tabs.map { $0.pictureIsPacking ? 0 : $0.drawnPictureBytes }
        let chosen = toPack(bytes, budget: budget) { tabs[$0] !== tab && tabs[$0].pictureCanBePacked }
        for i in chosen { tabs[i].packPicture() }
    }

    /// Oldest first. Checking whether a swipe needs a picture looks through windows and spaces, so ask only
    /// while over budget and only for pictures that can free memory.
    nonisolated static func toPack(_ bytes: [Int], budget: Int, canPack: (Int) -> Bool) -> [Int] {
        var total = bytes.reduce(0, +)
        var going: [Int] = []
        for i in bytes.indices {
            guard total > budget else { break }
            guard bytes[i] > 0, canPack(i) else { continue }
            total -= bytes[i]
            going.append(i)
        }
        return going
    }

    /// Memory is short, or Zigzag has been in the background a while: pictures out of sight that couldn't stand in
    /// for their page on a switch are packed; the rest stay within `budget`.
    static func trimMemory() {
        for entry in held {
            guard let tab = entry.tab, tab.pictureCanBePacked, !tab.pictureCanStandIn else { continue }
            tab.packPicture()
        }
    }
}
