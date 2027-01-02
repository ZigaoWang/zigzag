import AppKit
import Translation
import UniformTypeIdentifiers
import WebKit

/// One cross-window pinned move, undone once from either window that took part: the library is shared, so the first
/// ⌘Z restores it and the other window's entry then does nothing.
private final class CrossWindowPinnedUndo {
    let before: Library.Snapshot
    let after: Library.Snapshot
    var used = false

    init(before: Library.Snapshot, after: Library.Snapshot) {
        self.before = before
        self.after = after
    }
}

/// One browser window: its tabs, its sidebar, its page card, and everything floating above them.
final class BrowserWindowController: NSWindowController, NSWindowDelegate {
    /// Where tabs moved out of this window go back to on ⌘Z (#167): this window, or once it has closed, the window ⌘Z
    /// opened in its place.
    final class MoveHome {
        weak var window: BrowserWindowController?
        var frame: NSRect?
        var space = UUID()
    }
    var moveHome = MoveHome()

    /// The last to be asked about a key: one nothing took goes by quietly (`QuietKeys`).
    override func noResponder(for eventSelector: Selector) {
        if QuietKeys.answer(eventSelector, NSApp.currentEvent) { return }
        super.noResponder(for: eventSelector)
    }

    let tabManager: TabManager
    let sidebar = SidebarView()
    /// The sidebar the screen's edge brings out over other apps (#363), made the first time it comes out.
    private(set) var edgeSidebar: SidebarView?
    private var edgeContainer: SidebarContainer?
    let root: BrowserRootView
    let inPageMini = InPageMiniHost()
    /// Where ⌘L edits the address while neither the bar nor the sidebar shows it (#733); never drawn.
    let addressStandIn = NSView()
    private var inPageMiniEscMonitor: Any?
    var browserWindow: BrowserWindow { window as! BrowserWindow }

    private var tokens: [SignalToken] = []
    private var selectedTabToken: SignalToken?
    private weak var shownTab: Tab?
    private var fadeTimer: Timer?
    /// The page in The Whole Screen: the browser's own full-screen space, with the chrome out of the way.
    private var pageFullScreenTab: Tab?
    /// Whether the browser entered its space for that page, so leaving gives the window back.
    private var pageFullScreenAskedForSpace = false
    /// The space is still coming: leave it as soon as it arrives.
    private var pageFullScreenExitAfterEnter = false
    /// The expand button asked for WebKit's own full screen: taken once the browser's space is given back.
    private var pageFullScreenNativeAfterSpace: Tab?
    var onClose: ((BrowserWindowController) -> Void)?
    var onStateChange: (() -> Void)?

    lazy var commandBar = CommandBarController(host: self)
    /// From the bar's coming until it's gone: a Mini over the page keeps out of its way.
    private(set) var commandBarIsOut = false
    /// The bar is opening over the widened column's address, which stays out for it (#1010).
    var opensOnWidenedAddress = false
    lazy var findBar = FindBarController(window: self)
    lazy var desk = DeskController(window: self)
    lazy var previews = TabPreviewController(controller: self)
    lazy var folderPeek = FolderPeekController(controller: self)
    lazy var switcher = TabSwitcher(controller: self)
    lazy var spaceSwitcher = SpaceSwitcher(controller: self)
    /// Holding ⌘ a moment: the number on each favorite and row that ⌘ goes to.
    private(set) var numberHints: NumberHints?
    /// ⌘Z for sidebar actions; also the window's undo manager. A page's typing has its own (`PageUndo`).
    /// Each step it remembers holds on to the tabs it can bring back, closed ones too, so it keeps the last hundred
    /// rather than a whole day's worth.
    let sidebarUndo: WindowUndoManager = {
        let undo = WindowUndoManager()
        undo.levelsOfUndo = 100
        return undo
    }()
    /// Inside a `pageChange`: the steps it's made of (pin, then into a folder) are its own, one ⌘Z and one redo.
    var isInPageChange = false
    /// Inside a change `askCrossing` asked about: its steps don't ask again.
    var isCrossingAnswered = false
    lazy var linkStatus = LinkStatusController(overlay: root.overlay)
    /// With the sidebar hidden, notes a link opened in a background tab (#272).
    lazy var newTabNote = NewTabNote(controller: self)
    /// Capture (⇧⌘2): the mode over the page and the card it leaves.
    lazy var capture = PageCapture(controller: self)
    /// A playing video you've left, in a small card over the page.
    lazy var miniPlayer = MiniPlayer(controller: self)

    init(tabManager: TabManager, frame: NSRect?, sidebarVisible: Bool = true, sidebarFolded: Bool? = nil, sidebarWidth: CGFloat? = nil, compactWidth: CGFloat? = nil) {
        self.tabManager = tabManager
        root = BrowserRootView(sidebar: sidebar)
        let rect = frame ?? BrowserWindowController.defaultFrame()
        let window = BrowserWindow(contentRect: rect)
        super.init(window: window)
        window.delegate = self
        window.contentView = root
        window.sidebar = sidebar
        window.setFrame(rect, display: false)
        // Whole or folded, as the window was left (#737); hidden, it comes back that way.
        if let compactWidth { root.restoreCompactWidth(compactWidth) }
        root.restoreSidebar(shown: sidebarVisible, folded: sidebarFolded)
        inPageMini.browser = self
        // A width saved before the toolbar's buttons grew can be narrower than they now need. With none given, the
        // view keeps the width dragged out last time, which every window shares (#431).
        if let sidebarWidth {
            // A window restored from a session keeps its own; the shared width is written only by a drag (#431).
            root.sidebarWidth = min(max(sidebarWidth, Tokens.Metric.sidebarMinWidth), Tokens.Metric.sidebarMaxWidth)
        }
        root.onLayoutChange = { [weak self] in
            guard let self else { return }
            self.layoutTrafficLights()
            self.linkPreview?.scheduleLayout()
            self.commandBar.reposition()
            self.findBar.reposition()
            self.capture.reposition()
            self.miniPlayer.place()
            PermissionPrompt.reposition(in: self)
            NoticeCard.reposition(in: self)
            SignInCard.reposition(in: self)
            Toast.reposition(in: self)
            self.newTabNote.reposition()
            // One on its way out is left to go.
            if self.floatingDownloads.superview != nil, !self.floatingDownloads.dismissing {
                if self.root.chromeSidebarShown { self.hideFloatingDownloads() } else { self.showFloatingDownloads() }
            }
            self.placeFloatingUpdate()
            if DownloadsPanel.isOpen(in: self.window) || MiniListPanel.isOpen(in: self.window) {
                self.root.sidebarContainer.layoutSubtreeIfNeeded()
                DownloadsPanel.reposition(in: self.window)
                MiniListPanel.reposition(in: self.window)
            }
        }
        root.onInPageMiniLayout = { [weak self] _ in self?.inPageMini.browserLayoutChanged() }
        root.inPageMiniFrame = { [weak self] in
            guard let self, let window = self.window, let frame = (self.inPageMini.record?.controller ?? self.linkPreview?.controller)?.dockedScreenFrame else { return nil }
            return self.root.convert(window.convertFromScreen(frame), from: nil)
        }
        root.onInPageMiniSlide = { [weak self] show, duration in
            self?.inPageMini.sidebarSlid(show: show, duration: duration)
            self?.linkPreview?.controller?.sidebarSlid(show: show, duration: duration)
            self?.miniPlayer.sidebarSlid(show: show, duration: duration)
        }
        // Only a docked Mini needs the window's Esc monitor: with the setting off, none is installed.
        inPageMini.onRecordChanged = { [weak self] in self?.inPageMiniRecordChanged() }
        root.onSidebarWidthChange = { [weak self] _ in self?.onStateChange?() }
        root.onTouchPull = { [weak self] pulling in
            guard let self else { return }
            if pulling, !self.browserWindow.trafficLightsHidden, let image = self.browserWindow.trafficLightsImage() { self.trafficLightsPicture = image }
            self.sidebarPulled = pulling
            self.layoutTrafficLights()
        }
        root.onGrabberMoved = { [weak self] in self?.layoutTrafficLights() }
        browserWindow.onTrafficLightsOnScreenChange = { [weak self] in self?.trafficLightsOnScreenChanged() }
        root.onFingerWhereBarWent = { [weak self] point in self?.fingerLanded(where: point) ?? false }
        // An AI app's strip or a file's bar coming or going moves what hangs from the page's top with it.
        for card in root.paneCards {
            card.onTopRoom = { [weak self] slide, timing in
                guard let self else { return }
                PermissionPrompt.reposition(in: self, slide: slide, timing: timing)
                NoticeCard.reposition(in: self, slide: slide, timing: timing)
                SignInCard.reposition(in: self, slide: slide, timing: timing)
                Toast.reposition(in: self, slide: slide, timing: timing)
                self.findBar.reposition(slide: slide, timing: timing)
            }
        }
        root.onSlide = { [weak self] duration, timing in
            guard let self else { return }
            self.sidebarSliding(duration)
            SavePasswordPrompt.ride(duration, timing, in: self)
            PermissionPrompt.reposition(in: self, slide: duration, timing: timing)
            NoticeCard.reposition(in: self, slide: duration, timing: timing)
            SignInCard.reposition(in: self, slide: duration, timing: timing)
            Toast.reposition(in: self, slide: duration, timing: timing)
            self.findBar.reposition(slide: duration, timing: timing)
            self.newTabNote.reposition()
            self.placeFloatingUpdate()
        }
        // A panel opened from the slid-out sidebar keeps it out until the panel closes, so it's never left floating alone.
        // So does the guide while it points at something in it.
        root.editingAnchor = { [weak self] in self?.commandBar.editingAnchor }
        root.keepsRevealed = { [weak self] in
            SitePanel.isOpen(in: self?.window) || DownloadsPanel.isOpen(in: self?.window) || MiniListPanel.isOpen(in: self?.window)
                || GuidedTour.holdsSidebar(in: self?.window) || SpaceEditorPanel.isOpen(in: self?.window)
                || self?.popupHoldsSidebar == true || self?.folderPeek.isOpen == true
        }
        // The Whole Screen's bar stays down while a panel hangs from it or the keyboard is in it.
        root.keepsTopBar = { [weak self] in
            guard let self else { return false }
            if self.hasFloatingPanel { return true }
            guard let responder = self.window?.firstResponder as? NSView else { return false }
            return responder.isDescendant(of: self.root.topBar)
        }
        // One floating thing at a time, the sidebar that slides out included: while the command bar is up, or a panel
        // opened from the bar above the page, the pointer at the window's edge leaves it hidden. It would slide in
        // under them, and under a panel it would then be held there.
        root.blocksEdgeReveal = { [weak self] in
            self?.commandBar.isVisible == true || SitePanel.isOpen(in: self?.window) || DownloadsPanel.isOpen(in: self?.window)
                || MiniListPanel.isOpen(in: self?.window) || ReaderOptions.isOpen(in: self?.window)
        }
        // A click beside a zoomed pane puts it back.
        root.zoomScrim.onClick = { [weak self] in self?.unzoomPane() }
        root.onTilesChange = { [weak self] shape, final in
            guard let self, let tab = self.tabManager.selectedTab else { return }
            // The reset button shows while a grid's line is parted, and goes when it's one line again.
            self.root.paneCards.forEach { $0.header.resetsLayout = shape.isParted }
            guard final else { return }
            // A whole drag is one change: the group's lines when it began are what ⌘Z puts back (#435).
            self.applyTileShape(shape, undoTo: self.tabManager.split(for: tab)?.shape)
        }

        sidebar.delegate = self
        sidebar.onEditSpace = { [weak self] id in self?.openSpaceEditor(id, anchor: self?.sidebar.dot(for: id)) }

        sidebar.onSwipeSpace = { [weak self, weak sidebar] offset in
            self?.swipeSpace(by: offset, from: sidebar) ?? false
        }
        sidebar.onSwipeLook = { [weak self] space, share, side in self?.swipeLook(toward: space, share: share, side: side) }
        sidebar.onSwipeSettle = { [weak self] id, settle in self?.landSwipeLook(on: id, like: settle) }
        sidebar.selectedFavorite = { [weak self] space in self?.selectedFavorite(in: space) }
        sidebar.selectedTab = { [weak self] space in self?.tabManager.selectedTab(in: space) }
        sidebar.dressAddress = { [weak self] field, space in self?.dressAddress(field, for: self?.tabManager.selectedTab(in: space), in: space) }
        sidebar.onSwipeMayStart = { [weak self] spaces in self?.prepareSwipe(to: spaces) }
        sidebar.onSwipeDrawAhead = { [weak self] space in self?.drawSwipeAhead(to: space) }
        sidebar.backButton.onClick = { [weak self] _ in self?.goBack(nil) }
        // Right-click or hold Back or Forward: the pages that way, to jump several at once.
        Self.showsHistory(sidebar.backButton, back: true) { [weak self] in self?.selectedWebView }
        Self.showsHistory(sidebar.forwardButton, back: false) { [weak self] in self?.selectedWebView }
        // A finger's tap toggles once: the other toggle, now under it, doesn't take its tap.
        sidebar.sidebarButton.onClick = { [weak self] event in
            self?.toggleBrowserSidebar(nil)
            self?.browserWindow.spendFingerClick(event)
        }
        root.topBar.sidebarButton.onClick = { [weak self] event in
            self?.toggleBrowserSidebar(nil)
            self?.browserWindow.spendFingerClick(event)
        }
        // Right-click or hold the toggle: Open, Folded and Hidden, as View › Sidebar lists them (#1010).
        for button in [sidebar.sidebarButton, root.topBar.sidebarButton] + root.paneCards.map(\.header.sidebarButton) {
            button.drawsMenu = true
            button.holdOpensMenu = true
            button.onRightClick = { [weak self] _ in self?.sidebarFormsMenu() }
        }
        sidebar.forwardButton.onClick = { [weak self] _ in self?.goForward(nil) }
        sidebar.address.onRightClick = { [weak self] _ in
            if let self { SitePanel.toggle(in: self, from: self.sidebar.address) }
            return nil
        }
        sidebar.address.readerButton.onClick = { [weak self] _ in self?.toggleReader() }
        // Its menu opens as the press goes down, as a pop-up button's does.
        sidebar.address.translateButton.clicksOnMouseDown = true
        sidebar.address.translateButton.onClick = { [weak self] _ in self?.showTranslateMenu() }
        wireAddressButtons()
        // The site pill above the page (#275) acts as the address: click opens the command bar over it, as in split
        // panes; right-click, middle-click and drop act as on the sidebar address.
        let pill = root.topBar.pill
        pill.onClick = { [weak self, weak pill] _ in
            guard let self, let pill else { return }
            if let tab = self.tabManager.selectedTab { self.editAddress(of: tab, from: pill) } else { self.commandBar.show(mode: .editCurrent, anchor: pill) }
        }
        pill.onRightClick = { [weak self] _ in
            if let self { SitePanel.toggle(in: self, from: self.sidebar.address) }
            return nil
        }
        pill.onMiddleClick = { [weak self] in self?.closeTab(nil) }
        pill.drop.onDrop = { [weak self] destination in
            self?.open(destination.url, disposition: .currentTab, httpFallback: destination.httpFallback)
            return self != nil
        }
        // A link or words dropped on the address: the page you're on goes there (#182).
        sidebar.address.drop.onDrop = { [weak self] destination in
            self?.open(destination.url, disposition: .currentTab, httpFallback: destination.httpFallback)
            return self != nil
        }
        // The address stands for the tab you're on: a middle-click closes it, as on the tab's own row.
        sidebar.address.onMiddleClick = { [weak self] in self?.closeTab(nil) }
        sidebar.address.onPinsMoved = { [weak self] in
            if #available(macOS 15.4, *), let self { ExtensionCenter.repositionPinPopups(of: self) }
        }
        sidebar.address.onPinDragBegan = { [weak self] in
            if #available(macOS 15.4, *) { ExtensionCenter.closePopups(in: self?.window) }
        }
        sidebar.address.onPinsReordered = { [weak self] in self?.installs.reorderPins(visible: $0) }
        sidebar.address.onManageExtensions = { [weak self] in
            if let self { SettingsPage.open(.extensions, in: self) }
        }
        // Extensions with an icon for light bars and one for dark ones show the one for this bar (1Password).
        sidebar.address.onAppearanceChanged = {
            if #available(macOS 15.4, *) { ExtensionCenter.toolbarAppearanceChanged() }
        }
        sidebar.address.siteControlsButton.onClick = { [weak self] _ in
            if let self { SitePanel.toggle(in: self, from: self.sidebar.address) }
        }
        sidebar.address.siteControlsButton.onRightClick = { [weak self] _ in
            if let self { SitePanel.toggle(in: self, from: self.sidebar.address) }
            return nil
        }
        // One button per device, each a plain toggle: the page has it, or it's muted, and a click swaps the two.
        // Right-click, or a finger held, stops it or keeps the answer for the site.
        sidebar.address.cameraButton.onClick = { [weak self] _ in
            guard let tab = self?.tabManager.selectedTab, tab.isUsingCamera else { return }
            tab.muteCamera(!tab.isCameraMuted)
        }
        sidebar.address.microphoneButton.onClick = { [weak self] _ in
            guard let tab = self?.tabManager.selectedTab, tab.isUsingMicrophone else { return }
            tab.muteMicrophone(!tab.isMicrophoneMuted)
        }
        for (button, permission) in [(sidebar.address.cameraButton, SitePermission.camera), (sidebar.address.microphoneButton, .microphone)] {
            button.drawsMenu = true
            button.onRightClick = { [weak self] _ in
                guard let tab = self?.tabManager.selectedTab else { return nil }
                return Self.captureMenu(permission, of: tab)
            }
        }
        sidebar.onNowPlayingShow = { [weak self] tab in self?.tabManager.select(tab) }
        sidebar.onNowPlayingToggle = { [weak self] tab in self?.toggleNowPlaying(tab) }
        sidebar.onNowPlayingHide = { [weak self] tab in self?.hideNowPlaying(tab) }
        sidebar.onNowPlayingMenu = { [weak self] tab in self?.nowPlayingMenu(for: tab) }
        sidebar.onNowPlayingDock = { [weak self] tab in self?.miniPlayer.pressDockControl(for: tab) }
        sidebar.onDockFits = { [weak self] in self?.miniPlayer.place() }
        // Folded to icons (#737): names beside the column on the page, none while a card, menu or panel is up.
        sidebar.foldedLabelHost = { [weak self] in self?.root.overlay }
        // Resting on the tiles brings the whole sidebar out over the column, as the edge does while hidden (#1010).
        sidebar.onRest = { [weak self] in self?.root.reveal(true) }
        sidebar.onPointerExit = { [weak self] in self?.root.followPointer() }
        sidebar.onFocusUnfold = { [weak self] in self?.root.revealedByKeyboard = true }
        // Not over Downloads, Site Controls, a folder's panel or another panel out over the page.
        sidebar.foldedRestBlocked = { [weak self] in
            guard let self else { return true }
            return self.blocksSidebarHover || self.folderPeek.isOpen
        }
        // Folding, unfolding or hiding: nothing is named from the column on the way (#737).
        root.onFormChange = { [weak self] _ in
            self?.sidebar.hideFoldedLabel()
            self?.closeSidebarPanels()
        }
        sidebar.foldedEdgeStrip = { [weak self] in
            guard let handle = self?.root.resizeHandle, !handle.isHidden else { return nil }
            return handle.convert(handle.bounds, to: nil)
        }
        sidebar.foldedLabelBlocked = { [weak self] in
            guard let self else { return true }
            return self.previews.isShowing || self.folderPeek.isOpen || MenuPanel.current != nil || self.blocksSidebarHover
        }
        sidebar.foldedSpaceMenu = { [weak self] in self?.foldedSpaceMenu() ?? [] }
        // Updates show in every window, private too: they're app-wide, and restarting closes private windows like
        // quitting.
        sidebar.updateCard.onRestart = { Updater.shared.restartToUpdate() }
        sidebar.updateCard.onHide = { Updater.shared.dismissCard() }
        sidebar.updateCard.onUpdate = { Updater.shared.getUpdate() }
        sidebar.updateCard.onSkip = { Updater.shared.skipOffered() }
        sidebar.setUpdateCard(Updater.shared.cardState)
        tokens.append(Updater.changed.observe { [weak self] in
            guard let self else { return }
            // Closed in this window: hide like a closed card; fade in others.
            let hiding = Updater.shared.readiness.isDismissed && self.window?.isKeyWindow == true
            self.bothSidebars { $0.setUpdateCard(Updater.shared.cardState, hiding: hiding) }
            self.placeFloatingUpdate(hiding: hiding)
        })
        sidebar.reloadButton.onClick = { [weak self] _ in
            guard let tab = self?.tabManager.selectedTab else { return }
            tab.isLoading ? tab.stopLoading() : tab.reload()
        }

        tabManager.host = self
        tokens.append(tabManager.changed.observe { [weak self] change in self?.tabManagerChanged(change) })
        tokens.append(Library.shared.changed.observe { [weak self] in self?.libraryChanged() })
        // A live folder's pages read, or its refresh failing: their rows and menu follow.
        tokens.append(LiveFolders.shared.changed.observe { [weak self] in self?.bothSidebars { $0.list.refreshRows() } })
        // Tools above the page turned on or off (Settings › Developer): the page you're on gains or loses them.
        tokens.append(DeveloperTools.changed.observe { [weak self] in self?.showDeveloperBarTools() })
        // Always or Never Translate chosen in another window or Settings: the translate button follows.
        tokens.append(PageTranslator.choicesChanged.observe { [weak self] in self?.updateTranslateButton() })
        // Compatibility mode turned on or off, here or in Settings: Site Controls shows it.
        tokens.append(SiteCompatibility.changed.observe { [weak self] in self?.refreshAddress(for: self?.tabManager.selectedTab) })
        // A shortcut changed in Settings: the buttons' tooltips say the new keys at once.
        tokens.append(Shortcuts.changed.observe { [weak self] in
            self?.layoutTrafficLights()
            self?.updateReaderButton()
        })
        tokens.append(SidebarAppearance.changed.observe { [weak self] in self?.applySpaceColor(animated: true) })
        // Reduce Transparency turned on or off while Zigzag is open: the window follows at once.
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(displayOptionsChanged),
                                                          name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        // Low Power Mode on or off: clear glass comes and goes with it.
        PowerSaving.start()
        NotificationCenter.default.addObserver(self, selector: #selector(powerChanged), name: PowerSaving.changed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(paneStripsChanged), name: PaneStrips.changed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(placeAddress), name: BrowserRootView.addressPlaceChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(placeAddress), name: BrowserRootView.topBarCollapsedChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(placeSidebarSide), name: BrowserRootView.sidebarSideChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(followClosedForm), name: BrowserRootView.closedFormChosen, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshCompactHover), name: NSWindow.didChangeOcclusionStateNotification, object: window)
        placeAddress()
        // Autohide's pointer reveal: the person's pointer near the top brings the bar back, trusted input only.
        autohidePointerMonitor = EventMonitors.add(matching: .mouseMoved) { [weak self] event in
            self?.autohidePointerMoved(event)
            return event
        }
        // The setting or a site's choice changed: a page in full screen follows between The Page and The Whole Screen.
        tokens.append(PageFullScreen.changed.observe { [weak self] in self?.updatePageFullScreenForLayout() })
        tokens.append(DownloadManager.shared.changed.observe { [weak self] _ in self?.downloadsChanged() })
        tokens.append(MiniWindowController.switchableChanged.observe { [weak self] in self?.minisChanged() })
        tokens.append(DownloadManager.shared.started.observe { [weak self] item, window in
            guard let self, window == nil || window === self.window else { return }
            self.flyDownload(item)
        })
        tokens.append(DownloadManager.shared.broughtForward.observe { [weak self] item, window in
            guard let self, window == nil || window === self.window, !self.flyingDownloads.contains(item.id) else { return }
            self.revealFinished(item)
        })
        tokens.append(DownloadManager.shared.finished.observe { [weak self] item in self?.downloadFinished(item) })
        tokens.append(DownloadManager.shared.handoffCompleted.observe { [weak self] item in
            guard let self, item.isPrivate == self.tabManager.isPrivate else { return }
            // The window it came from pulses; if that isn't the one you're in, this one does too, so it's seen.
            if let source = item.window, source !== self.window, self.window?.isKeyWindow != true { return }
            self.bothSidebars { $0.pulseDownloads() }
        })
        // A URL handoff has no download, so it flies as it is attempted, the way a download's arc does (#698).
        tokens.append(DownloadHandoff.attempted.observe { [weak self] request in
            guard let self,
                  Self.showsHandoffFlight(from: request.window, isPrivate: request.isPrivate,
                                          in: self.window, privateWindow: self.tabManager.isPrivate),
                  !self.flyingHandoffs.contains(request.url.absoluteString),
                  !self.hasFloatingPanel || DownloadsPanel.isOpen(in: self.window) else { return }
            self.flyHandoff(request)
        })
        if #available(macOS 15.4, *) {
            tokens.append(ExtensionCenter.changed.observe { [weak self] in self?.scheduleExtensionActions() })
            tokens.append(ExtensionCenter.popupsChanged.observe { [weak self] in self?.scheduleExtensionActions() })
            // Badges tick for every request an ad blocker stops, in every tab: only the tab shown here is drawn
            // again, and no more than ten times a second.
            tokens.append(ExtensionCenter.actionUpdated.observe { [weak self] tab in
                guard let self, ExtensionCenter.update(for: tab, concerns: self.tabManager.selectedTab) else { return }
                self.scheduleExtensionActions(after: 0.1)
            })
        }

        // Fading is slow; checking once a minute is plenty.
        fadeTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                Freezes.mark("sidebar refresh")
                self?.bothSidebars { $0.list.refreshRows() }
            }
        }
        fadeTimer?.tolerance = 10
        // Half a minute apart from the tab sleep check, also once a minute, so the two never add up in one turn.
        fadeTimer?.fireDate = Date().addingTimeInterval(90)

        if tabManager.isPrivate {
            // Private windows are always dark and say so, so you never wonder which one you're in.
            window.appearance = NSAppearance(named: .darkAqua)
            sidebar.list.privateLabel = true
            sidebar.isPrivate = true
        }
        sidebar.listedSpaces = { [weak tabManager] in tabManager?.listedSpaces ?? Library.shared.yourSpaces }
        sidebar.showsTheirSpace = { [weak tabManager] in tabManager.map(Headless.switcherShowsTheirSpace(in:)) ?? false }
        sidebar.onShowTheirSpace = { [weak self] in Headless.showWindow(over: self) }
        // Their space comes and goes from the switcher with AI apps in the background.
        tokens.append(Headless.changed.observe { [weak self] in
            guard let self else { return }
            self.bothSidebars { $0.reloadSpaces(current: self.tabManager.currentSpaceID) }
        })
        applySpaceColor(animated: false)
        sidebar.reloadSpaces(current: tabManager.currentSpaceID)
        wireSpaceMoves(sidebar)
        sidebar.favorites.onOpen = { [weak self] favorite in self?.openKept(favorite) }
        sidebar.favorites.onMenu = { [weak self] favorite in
            guard let self else { return nil }
            return SidebarMenus.itemMenu(for: .pinned(favorite.id), controller: self)
        }
        wireTileDrags(sidebar.favorites)
        sidebar.favorites.onReorder = { [weak self] favorite, index in
            self?.move(.pinned(favorite.id), to: .favorites, at: TabManager.ItemLanding(index: index))
        }
        sidebar.list.onEscape = { [weak self] in self?.clearCardPick() }
        sidebar.list.pickedCards = { [weak self] in self?.cardPick.ids ?? [] }
        sidebar.list.clearPickedCards = { [weak self] in self?.clearCardPick() }
        wireEmptySearch()
        wirePinnedTiles()
        root.bookmarksBar.attach(to: self)
        reloadFavorites()
        sidebar.currentSpaceID = tabManager.currentSpaceID
        sidebar.list.reload(animated: false)
        showSelectedTab()
        downloadsChanged()
        minisChanged()
        window.eventInterceptor = { [weak self] event in self?.intercept(event) ?? false }
        numberHints = NumberHints(controller: self)
        // ⌘ may still be held, and the column's tiles show no numbers.
        sidebar.onTucked = { [weak self] in
            self?.numberHints?.hide()
            self?.resumeTitlebarRestore()
        }
        // Esc lets both kinds of pick go. Clicks on the page keep the picks, as they keep picked rows; the sidebar
        // clears them on empty space below its top, and a plain click on a card or row clears them as before.
        cardPickMonitor = EventMonitors.add(matching: [.keyDown]) { [weak self] event in
            guard let self, event.window === self.window, MenuPanel.current == nil else { return event }
            guard event.keyCode == 53, self.hasCardPicks || !self.sidebar.list.marked.isEmpty else { return event }
            self.clearCardPick()
            self.sidebar.list.clearMarks()
            return nil
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Puts a tile group's lines where `shape` has them, and with `undoTo` makes ⌘Z return them there (#435).
    func applyTileShape(_ shape: TileShape, undoTo inverse: TileShape?) {
        guard let tab = tabManager.selectedTab, let group = tabManager.split(for: tab) else { return }
        applyTileShape(shape, undoTo: inverse, in: group.ids)
    }

    /// As above, for the group of `ids`: a group's pages, not just where its lines were, so ⌘Z after selecting another
    /// split leaves that one alone (#435).
    private func applyTileShape(_ shape: TileShape, undoTo inverse: TileShape?, in ids: [UUID]) {
        let ids = ids.map(tabManager.reopenedID)
        // The group the drag was in, wherever it is: another split can be showing when ⌘Z runs, and the step must
        // still put its lines back rather than be used up doing nothing (#435).
        guard let group = tabManager.splits.first(where: { $0.ids == ids }) else { return }
        guard group.shape.regions == shape.regions, group.shape != shape else { return }
        guard let page = group.ids.compactMap({ tabManager.tab(with: $0) }).first else { return }
        tabManager.setTileShape(shape, for: page)
        // Only the group on screen is drawn; the other split is left as it is.
        if let shown = tabManager.selectedTab, tabManager.split(for: shown)?.ids == ids {
            root.setTiles(shape, animated: true)
            root.paneCards.forEach { $0.header.resetsLayout = shape.isParted }
        }
        onStateChange?()
        guard let inverse else { return }
        sidebarUndo.registerUndo(withTarget: self) { controller in
            controller.applyTileShape(inverse, undoTo: shape, in: ids)
        }
        sidebarUndo.setActionName(String(localized: "Resize Tiles", comment: "Undo action name, shown in the Edit menu as Undo Resize Tiles."))
    }

    static func defaultFrame() -> NSRect {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = NSSize(width: min(Tokens.Metric.windowDefaultSize.width, screen.width - Tokens.Space.x16),
                          height: min(Tokens.Metric.windowDefaultSize.height, screen.height - Tokens.Space.x16))
        return NSRect(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2, width: size.width, height: size.height)
    }

    // MARK: Model changes

    private func tabManagerChanged(_ change: TabManager.Change) {
        if DebugRecording.isRecording() {
            let privateWindow = tabManager.isPrivate
            switch change {
            case .structure:
                DebugRecording.record(.tabStructureChanged,
                                     "tabs=\(tabManager.allTabs.count) splits=\(tabManager.allTabs.filter { tabManager.split(for: $0) != nil }.count)",
                                     isPrivate: privateWindow)
            case .selection:
                DebugRecording.record(.tabSelected, "selected", site: tabManager.selectedTab?.url?.host(), isPrivate: privateWindow)
            case .space:
                DebugRecording.record(.spaceSwitched, "switched", site: tabManager.selectedTab?.url?.host(), isPrivate: privateWindow)
            case .content:
                break
            }
        }
        switch change {
        case .structure:
            // Many at once (`TabManager.together`): once, when they're all done.
            if tabManager.isBatching { break }
            inPageMini.tabsChanged()
            bothSidebars { $0.list.reload(animated: window?.isVisible == true) }
            // Pinned or unpinned from a row, a drag or ⌘Z, or its opener closed: the star and Back follow.
            refreshAddress(for: tabManager.selectedTab)
            newTabNote.listChanged()
            // A favorite opened or closed: its tile shows it.
            reloadFavorites()
            numberHints?.placesChanged()
            desk.tabsChanged()
            // A playing tab closed in the background: Now Playing lets it go, and so does the mini player.
            updateNowPlaying()
            miniPlayer.tabsChanged()
            if let iconPicker, !iconPicker.itemExists() { iconPicker.close() }
        case .selection:
            commandBar.pageArrived()
            // New Split View's empty pane is beside one page: on another, it goes with its bar.
            if let newPane, newPane.tab.map({ $0 !== tabManager.selectedTab || !tabManager.takesNewSplit($0) }) ?? true { endNewSplit() }
            showSelectedTab()
            // An AI app's bar goes with the tab it's using.
            AgentControl.shared.refresh(self)
            // "Translating…" belongs to its tab: it goes on there quietly, and shows again when you're back.
            translationViewChanged()
        case .space:
            endNewSplit()
            spaceChanged()
        case .content:
            updateNowPlaying()
            miniPlayer.soundChanged()
        }
        onStateChange?()
    }

    private var lastSpaceID: UUID?
    private(set) var handoff: NSUserActivity?

    private func spaceChanged() {
        inPageMini.hostTabLeft()
        // Cards picked in the space you left are not picked in the one you arrive in.
        clearCardPick()
        let spaces = tabManager.listedSpaces
        let old = lastSpaceID
        let oldIndex = old.flatMap { id in spaces.firstIndex { $0.id == id } } ?? 0
        let newIndex = spaces.firstIndex { $0.id == tabManager.currentSpaceID } ?? 0
        // Only a drag needs a picture of the list: otherwise the old list itself slides away.
        let snapshot = sidebar.list.isDragging ? sidebar.listSnapshot() : nil
        lastSpaceID = tabManager.currentSpaceID
        // Left for another space by key: the editor of the one you left closes, keeping what you did in it.
        if old != tabManager.currentSpaceID, let editor = SpaceEditorPanel.current, editor.controller === self,
           editor.spaceID != tabManager.currentSpaceID {
            editor.close()
        }
        // The icons beside a row go with the rows; a site's, from Site Controls, are no row's.
        if old != tabManager.currentSpaceID, let iconPicker, iconPicker.row != nil { iconPicker.close() }
        sidebar.currentSpaceID = tabManager.currentSpaceID
        sidebar.reloadSpaces(current: tabManager.currentSpaceID)
        sidebar.transitionList(direction: CGFloat((newIndex - oldIndex).signum()), from: old, snapshot: snapshot)
        reloadPinnedTiles()
        if let edgeSidebar {
            edgeSidebar.currentSpaceID = tabManager.currentSpaceID
            edgeSidebar.reloadSpaces(current: tabManager.currentSpaceID)
            if EdgeSidebar.shared.isShowing {
                edgeSidebar.transitionList(direction: CGFloat((newIndex - oldIndex).signum()), from: old, snapshot: nil)
            } else {
                edgeSidebar.list.reload(animated: false)
            }
        }
        // The slide goes to Core Animation first, so it carries on from the fingers at once: the new color (and with
        // it light or dark, which restyles everything) follows a moment later, and the page after that (tens of
        // milliseconds of WebKit work). From here they run on their own, so a swipe never catches on that work.
        #if DEBUG
        debugBeforeSpaceFlush?()
        #endif
        CATransaction.flush()
        // No window-wide cross-fade on a switch: the list is already sliding in, and a fade through a picture of the
        // window would freeze that slide and ghost the traffic lights.
        applySpaceColor(animated: true, crossFadesMode: false)
        desk.spaceChanged()
        #if DEBUG
        debugBeforeSpaceFlush?()
        #endif
        CATransaction.flush()
    }
    #if DEBUG
    /// Called as a switch puts what it has so far on screen, before the window has told the bar the new page.
    var debugBeforeSpaceFlush: (() -> Void)?
    #endif

    /// A favorite held over another space's dot opens that space after a beat, so it can be dropped among that
    /// space's tabs, as a tab can. Nil: the drag is over.
    private var favoriteSpringTarget: (space: UUID, work: DispatchWorkItem)?
    /// Shows another space while something is carried: the page on screen stays, and no page is chosen with the space,
    /// which is what brings its profile's favorites on a switch. One of the favorites' own tiles carried keeps them up
    /// until it's let go.
    private func showSpaceWhileCarrying(_ id: UUID) {
        let profile = tabManager.profile.id
        tabManager.showSpaceKeepingPage(id)
        if tabManager.profile.id != profile { reloadFavorites() }
    }
    /// The space a favorite's drag started in, to go back to if it's called off.
    private var favoriteDragOrigin: UUID?
    /// The space dot a sidebar drag is over: a pointer that stays inside it is the same answer, so the dots are left alone.
    private var dragDot: UUID?
    /// Where the page's split hint last sat. The same region again shows the same offer, so only its pill moves.
    private var dragPageDrop: TileDrop?
    private func favoriteSpring(at windowPoint: NSPoint?) {
        let hovered = windowPoint.flatMap { sidebar.spaceDot(at: $0) }
        guard hovered != favoriteSpringTarget?.space else { return }
        favoriteSpringTarget?.work.cancel()
        favoriteSpringTarget = nil
        guard let hovered else { return }
        Haptics.snap()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.showSpaceWhileCarrying(hovered) }
        }
        favoriteSpringTarget = (hovered, work)
        if hovered != tabManager.currentSpaceID { DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work) }
    }

    private func isOverList(_ screenPoint: NSPoint) -> Bool {
        guard let window else { return false }
        let list = sidebar.list.enclosingScrollView ?? sidebar.list
        let frame = list.convert(list.bounds, to: nil)
        let point = window.convertPoint(fromScreen: screenPoint)
        // The list draws its line up to its top edge, so a drop on that edge is the list's, as `contains` leaves
        // the maximum edges out.
        return point.x >= frame.minX && point.x <= frame.maxX && point.y >= frame.minY && point.y <= frame.maxY
    }

    /// The window showing where a favorite carried from here would land, when that's another window's list.
    private weak var favoriteDropWindow: BrowserWindowController?
    /// The page a drag is pulling out of its split or group: a middle takes it as it will be once out.
    private var pulledPage: TabManager.RowPage?
    /// Settings › Sidebar › Pinned tabs as tiles turned on or off (#539).
    private var pinnedTilesToken: NSObjectProtocol?
    private var privatePinsToken: NSObjectProtocol?

    /// A picked set on the card grids: favourites or pinned tiles, in grid order, with the anchor a ⇧-click extends
    /// from. The two grids never share a set; a plain click, Esc, empty sidebar space or a space switch lets it go.
    struct CardPick: Equatable {
        var favorites: [UUID] = []
        var pinned: [UUID] = []
        var favoriteAnchor: UUID?
        var pinnedAnchor: UUID?
        var ids: [UUID] { favorites + pinned }
        static let none = CardPick()

        /// Another window can remove, move or reorder cards. Keep the range anchor after Esc only while its card exists.
        static func visible(_ picked: [UUID], anchor: UUID?, in tiles: [(Bookmark, partners: [Bookmark])]) -> ([UUID], UUID?) {
            guard !picked.isEmpty || anchor != nil else { return ([], nil) }
            var remaining = Set(picked)
            let ids = tiles.compactMap { remaining.remove($0.0.id) }
            if let anchor, tiles.contains(where: { $0.0.id == anchor }) { return (ids, anchor) }
            return (ids, ids.last)
        }
    }
    private(set) var cardPick = CardPick.none
    var hasCardPicks: Bool { !cardPick.ids.isEmpty }
    private var cardPickMonitor: Any?

    /// One card a removal takes: a favorite card, a pinned card or a folder, by its first page or its id. A split and
    /// a folder count once. A tab row or a tab group is one card too: Delete closes it rather than taking anything out.
    struct RemovalCard: Equatable {
        let id: UUID
        let isFavorite: Bool
        var isFolder = false
        /// A live folder: Delete takes its feed pages and the folder itself, where a plain folder keeps them.
        var isLiveFolder = false
        /// A regular tab row: Delete closes it as ⌘W does, both pages of a split.
        var isTab = false
        /// A tab group row: Delete closes every tab in the group, as Close Group does.
        var isTabGroup = false

        var isTabKind: Bool { isTab || isTabGroup }
    }
    /// The card drag's whole set, frozen at the first move: a dot's space switch clears the live picks.
    private var cardDragItems: [SidebarItem]?
    /// Where a card drag was picked up, on screen. Same-window drops measure the sideways move from here.
    private var cardDragStartX: CGFloat?

    /// Handles a click on a card before it opens. ⌘ toggles one card and ⇧ extends from the anchor, in grid order;
    /// a plain click lets the pick go and the card opens. Returns true when the click was a pick.
    func cardClicked(isFavorite: Bool, id: UUID, event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift])
        guard !flags.isEmpty else {
            clearCardPick()
            sidebar.list.clearMarks()
            return false
        }
        let grid = isFavorite ? sidebar.favorites : sidebar.pinnedTiles
        let order = grid.tileIDs
        guard order.contains(id) else { return false }
        var ids = isFavorite ? cardPick.favorites : cardPick.pinned
        let anchor = isFavorite ? cardPick.favoriteAnchor : cardPick.pinnedAnchor
        var nextAnchor = anchor
        if flags.contains(.shift), let from = anchor ?? ids.last,
           let a = order.firstIndex(of: from), let b = order.firstIndex(of: id) {
            let range = Array(order[min(a, b)...max(a, b)])
            if ids.isEmpty { ids = range } else {
                for card in range where !ids.contains(card) { ids.append(card) }
                ids.sort { (order.firstIndex(of: $0) ?? 0) < (order.firstIndex(of: $1) ?? 0) }
            }
            nextAnchor = from
        } else if flags.contains(.command) {
            if let at = ids.firstIndex(of: id) { ids.remove(at: at) } else {
                ids.append(id)
                nextAnchor = id
            }
            ids.sort { (order.firstIndex(of: $0) ?? 0) < (order.firstIndex(of: $1) ?? 0) }
        } else {
            // ⇧ without an anchor starts the run at the card clicked.
            nextAnchor = id
            ids = [id]
        }
        if isFavorite {
            cardPick.favorites = ids
            cardPick.favoriteAnchor = nextAnchor
        } else {
            cardPick.pinned = ids
            cardPick.pinnedAnchor = nextAnchor
        }
        applyCardPick()
        return true
    }

    /// Draws each grid's own picks. The two grids and the list pick into one set.
    func applyCardPick() {
        bothSidebars {
            $0.favorites.setMarked(cardPick.favorites)
            $0.pinnedTiles.setMarked(cardPick.pinned)
        }
        // Picking a card gives the list the keyboard, so ⌘⌫ reaches the pick while the keys stay in the sidebar.
        if hasCardPicks { sidebar.list.takeFocusForPickedCards() } else { sidebar.list.cardPicksCleared() }
    }

    func clearCardPick() {
        guard hasCardPicks else { return }
        cardPick.favorites = []
        cardPick.pinned = []
        applyCardPick()
    }

    /// The picked favorites moved as one set, in grid order, one ⌘Z.
    private func moveFavoriteSet(_ ids: [UUID], toSlot slot: Int) {
        guard !tabManager.isPrivate, !ids.isEmpty else { return }
        pageChange(String(localized: "Move Favorite", comment: "Undo action name, shown in the Edit menu as Undo Move Favorite.")) {
            Library.shared.moveFavorites(ids, to: slot, in: self.tabManager.profile.id)
        }
    }

    /// The picked pinned cards moved as one set, in grid order, one ⌘Z.
    private func movePinnedTileSet(_ ids: [UUID], toSlot slot: Int) {
        guard !tabManager.isPrivate, !ids.isEmpty else { return }
        pageChange(String(localized: "Move Pinned Tab", comment: "Undo action name, shown in the Edit menu as Undo Move Pinned Tab.")) {
            Library.shared.movePinnedTiles(ids, toSlot: slot, in: self.tabManager.currentSpaceID)
        }
    }

    /// A picked tab and all the tabs nested under it, once each, in list order; other rows stay as they are.
    private func expandedCardItems(_ items: [SidebarItem], in manager: TabManager) -> [SidebarItem] {
        var rows: [SidebarItem] = []
        var seen = Set<SidebarItem>()
        for item in items {
            if case .tab(let id) = item, let tab = manager.tab(with: id) {
                for row in [tab] + manager.nestedTabs(under: tab) {
                    let card = SidebarItem.tab(row.id)
                    if seen.insert(card).inserted { rows.append(card) }
                }
            } else if seen.insert(item).inserted {
                rows.append(item)
            }
        }
        return rows
    }

    /// The favorites in a picked set, one id per card, in sidebar order. A split favorite counts once.
    func pickedFavoriteIDs(in items: [SidebarItem]) -> [UUID] {
        var ids: [UUID] = []
        for case .bookmark(let id) in items where Library.shared.isFavorite(id) {
            let card = Library.shared.favoriteSplits.first { $0.contains(id) }?.ids.first ?? id
            if !ids.contains(card) { ids.append(card) }
        }
        return ids
    }

    /// The cards a removal takes from a picked set, in picked order, one per card: a split favorite or a pinned split
    /// or group counts once, and a live folder's page is never a card.
    func pickedRemovalCards(in items: [SidebarItem]) -> [RemovalCard] {
        var cards: [RemovalCard] = []
        var favorites: Set<UUID> = [], pins: Set<UUID> = []
        for case .bookmark(let id) in items {
            if Library.shared.isFavorite(id) {
                let card = Library.shared.favoriteSplits.first { $0.contains(id) }?.ids.first ?? id
                if favorites.insert(card).inserted { cards.append(RemovalCard(id: card, isFavorite: true)) }
            } else if !Library.shared.isLivePage(id), Library.shared.spaceID(ofBookmark: id) != nil {
                let card = Library.shared.pinnedSplit(containing: id)?.ids.first
                    ?? Library.shared.pinnedGroup(containing: id)?.bookmarkIDs.first ?? id
                if pins.insert(card).inserted { cards.append(RemovalCard(id: card, isFavorite: false)) }
            }
        }
        return cards
    }

    /// The cards Delete takes from a picked set, in picked order. A split favorite or pinned split counts once, a page
    /// inside a pinned group folder stays its own card so Delete takes just that page, and a folder counts once with
    /// everything inside it, including a live folder with its feed. A live page is never a card of its own. A regular
    /// tab row counts once, both pages of a split with it, and a tab group counts once with every tab in it. A private
    /// window keeps its own tabs and leaves every shared card, folder and live folder alone.
    func pickedDeleteCards(in items: [SidebarItem]) -> [RemovalCard] {
        var cards: [RemovalCard] = []
        var favorites: Set<UUID> = [], pins: Set<UUID> = [], folders: Set<UUID> = []
        let isPrivate = tabManager.isPrivate
        // A picked group carries its own tabs, so one of them picked too is the same row.
        let groupIDs = Set(items.compactMap { item -> UUID? in
            guard case .tabGroup(let id) = item, tabManager.group(id) != nil else { return nil }
            return id
        })
        let tabsInGroups = Set(groupIDs.flatMap { tabManager.tabs(inGroup: $0).map(\.id) })
        // A picked folder carries its pages: one of them picked too is the same card, counted once.
        let folderIDs = items.compactMap { item -> UUID? in
            guard case .folder(let id) = item, Library.shared.folder(id) != nil else { return nil }
            return id
        }
        let pagesInFolders = Set(folderIDs.flatMap { Library.shared.allBookmarkIDs(inFolder: $0) })
        for item in items {
            switch item {
            case .bookmark(let id):
                guard !isPrivate else { continue }
                if pagesInFolders.contains(id) { continue }
                if Library.shared.isFavorite(id) {
                    let card = Library.shared.favoriteSplits.first { $0.contains(id) }?.ids.first ?? id
                    if favorites.insert(card).inserted { cards.append(RemovalCard(id: card, isFavorite: true)) }
                } else if !Library.shared.isLivePage(id), Library.shared.spaceID(ofBookmark: id) != nil {
                    let card = Library.shared.pinnedSplit(containing: id)?.ids.first ?? id
                    if pins.insert(card).inserted { cards.append(RemovalCard(id: card, isFavorite: false)) }
                }
            case .folder(let id):
                guard !isPrivate, let folder = Library.shared.folder(id), folders.insert(id).inserted else { continue }
                cards.append(RemovalCard(id: id, isFavorite: false, isFolder: true, isLiveFolder: folder.live != nil))
            case .tab(let id):
                guard !tabsInGroups.contains(id), let tab = tabManager.tab(with: id), tab.bookmarkID == nil,
                      !cards.contains(where: { $0.isTab && $0.id == id }) else { continue }
                cards.append(RemovalCard(id: id, isFavorite: false, isTab: true))
            case .tabGroup(let id):
                guard tabManager.group(id) != nil,
                      !cards.contains(where: { $0.isTabGroup && $0.id == id }) else { continue }
                cards.append(RemovalCard(id: id, isFavorite: false, isTabGroup: true))
            default:
                continue
            }
        }
        return cards
    }

    /// The cards a grid is carrying, then the picked rows: the primary card first in its grid's order, then the list
    /// in its own. A tab brings every tab nested under it as its own card.
    private func cardSetItems(_ grid: FavoritesView, primary: UUID) -> [SidebarItem] {
        let ids = cardPick.ids.isEmpty ? (grid.draggingIDs.isEmpty ? [primary] : grid.draggingIDs) : cardPick.ids
        var items = ids.map { SidebarItem.bookmark($0) }
        for row in sidebar.list.marked where !items.contains(row) { items.append(row) }
        return expandedCardItems(items, in: tabManager)
    }

    /// A picked card set let go in this window: on a grid, the tiles, the list or a space's dot. Returns whether it
    /// was taken and the view it landed on.
    private func dropCardSet(_ items: [SidebarItem], primary: UUID, at point: NSPoint) -> (Bool, NSView?) {
        // The caller's order is the source sidebar's order, read before the dot switched this window. Sorting
        // again here would read the target's grids and list, where the set has not landed yet.
        guard !tabManager.isPrivate, !items.isEmpty else { return (false, nil) }
        defer {
            clearCardDropTargets()
            sidebar.list.externalHover(at: nil)
        }
        if !items.allSatisfy(\.canBeFavorite) {
            if pinnedTilesTakeDrop || sidebar.favorites.isDropTarget { return (false, nil) }
            if let (_, list) = SidebarListView.list(at: point), let window = list.window,
               list.favoritesGrid(at: window.convertPoint(fromScreen: point)) != nil { return (false, nil) }
        }
        // A space's dot takes the set to that space, in this window or the one under the pointer.
        if let dot = sidebar.spaceDot(at: window?.convertPoint(fromScreen: point) ?? point) {
            moveCardSet(items, toSpace: dot, originSpace: favoriteDragOrigin)
            return (true, nil)
        }
        if let (target, list) = SidebarListView.list(at: point),
           let local = target.window?.convertPoint(fromScreen: point),
           let dot = target.sidebar.spaceDot(at: local), !target.tabManager.isPrivate {
            list.externalHover(at: nil)
            target.moveCardSet(items, toSpace: dot, from: self, originSpace: favoriteDragOrigin)
            return (true, nil)
        }
        if let other = otherWindowForFavorite(at: point) {
            // The release point resolves the target list again, so a set lands even if its last hover was missed.
            if !other.sidebar.favorites.isDropTarget, !other.pinnedTilesTakeDrop {
                other.sidebar.list.externalHover(at: point, allowsPinned: true, carrying: .bookmark(primary))
            }
            return (true, other.takeCardSet(items, from: self, at: point))
        }
        if let dot = sidebar.spaceDot(at: window?.convertPoint(fromScreen: point) ?? point) {
            moveCardSet(items, toSpace: dot, originSpace: favoriteDragOrigin)
            return (true, nil)
        }
        if pinnedTilesTakeDrop {
            let target = TileTarget(slot: sidebar.pinnedTiles.dropIndex, split: sidebar.pinnedTiles.splitTarget)
            let space = tabManager.currentSpaceID
            let open = pickedOpenPages(items, from: self)
            confirmProfileCrossing(open, to: space, restoreSpace: favoriteDragOrigin) { [weak self] in
                guard let self, self.tabManager.currentSpaceID == space else { return }
                _ = self.dropOnPinnedTiles(items, dragged: items[0], tile: target)
            }
            return (true, sidebar.pinnedTiles.tile(for: primary))
        }
        if sidebar.favorites.isDropTarget {
            _ = listDropOnFavorites(items, dragged: .bookmark(primary))
            return (true, sidebar.favorites.tile(for: primary))
        }
        guard isOverList(point) else { return (false, nil) }
        guard let drop = sidebar.list.externalDropTarget
                ?? sidebar.list.externalHover(at: point, allowsPinned: true, carrying: .bookmark(primary),
                                              nestX: cardNestX(for: point)) else {
            return (false, nil)
        }
        if drop.section == .bookmarks {
            listMovePicked(items, around: items.first ?? .bookmark(primary), to: drop,
                           in: tabManager.currentSpaceID, from: favoriteDragOrigin)
        } else {
            landPickedCardsInTabs(items, at: drop.index, group: drop.group, under: drop.folder)
        }
        return (true, nil)
    }

    /// A card set let go among a Tabs section: every card becomes a tab there, one profile question for the set and
    /// one undo. The destination is the window's current space, which the drop may have switched to.
    private func landPickedCardsInTabs(_ items: [SidebarItem], at index: Int, group: UUID?, under parent: UUID?) {
        let space = tabManager.currentSpaceID
        let from = favoriteDragOrigin ?? sourceSpace(of: items) ?? space
        let open = pickedOpenPages(items, from: self)
        confirmProfileCrossing(open, to: space, restoreSpace: favoriteDragOrigin) { [weak self] in
            self?.movePickedToTabs(items, at: index, in: space, group: group, under: parent, nestEach: true)
        }
    }

    /// The source space and the whole set are fixed when a card drag begins, before a swipe can change the space.
    private func cardDragBegan(_ grid: FavoritesView, primary: UUID, at start: NSPoint) {
        favoriteDragOrigin = tabManager.currentSpaceID
        cardDragStartX = start.x
        cardDragItems = sidebarOrdered(cardSetItems(grid, primary: primary))
    }

    /// A card drag in this window measures its sideways movement from where it was picked up, as a row drag does.
    /// Another window has no pick-up point here and uses the target list's own indent instead.
    private func cardNestX(for screenPoint: NSPoint) -> CGFloat? {
        guard let cardDragStartX else { return nil }
        return SidebarListView.nestX(pointer: screenPoint.x, grabbedAt: cardDragStartX, depth: 0)
    }

    /// Where a set comes from: the first tab, pinned page, folder or group in it that knows its space. The space
    /// a drag began in, when the list has already switched under it.
    private func sourceSpace(of items: [SidebarItem]) -> UUID? {
        for item in items {
            switch item {
            case .tab(let id):
                if let space = tabManager.tab(with: id)?.spaceID { return space }
            case .bookmark(let id):
                if let space = Library.shared.spaceID(ofBookmark: id) { return space }
            case .folder(let id):
                if let space = Library.shared.spaceID(ofFolder: id) { return space }
            case .tabGroup(let id):
                if let space = tabManager.tabs(inGroup: id).first?.spaceID { return space }
            default:
                continue
            }
        }
        return nil
    }

    /// Every card to a space, in order, as one change: a favourite comes down as a tab there, a pinned page moves.
    /// From another window, the tabs travel once and one undo covers both windows.
    func moveCardSet(_ items: [SidebarItem], toSpace space: UUID, from source: BrowserWindowController? = nil,
                     originSpace: UUID? = nil) {
        let origin = source ?? self
        guard !tabManager.isPrivate, !origin.tabManager.isPrivate, tabManager.keepsTo(space) else { return }
        // `items` is already in the source sidebar's order. It was read before a space dot could switch the source
        // window; sorting again would use the target's grids and list and pull unmatched rows to the end.
        let name = String(localized: "Move Picked Rows", comment: "Undo action name, shown in the Edit menu as Undo Move Picked Rows.")
        let open = pickedOpenPages(items, from: origin)
        let from = originSpace ?? sourceSpace(of: items) ?? origin.tabManager.currentSpaceID
        confirmProfileCrossing(open, to: space,
                               restoreSpace: origin === self ? from : nil) { [weak self] in
            guard let self else { return }
            let tabs = items.compactMap { item -> Tab? in
                guard case .tab(let id) = item else { return nil }
                return origin.tabManager.tab(with: id)
            }
            // Favorites are per profile, so a move to a space in another profile joins that profile's Favorites
            // after the ones it has. A space in the same profile already shows them, so nothing moves.
            let targetProfile = Library.shared.profileID(ofSpace: space)
            let movingFavorites = origin.pickedFavoriteIDs(in: items).filter {
                Library.shared.profileID(ofFavorite: $0) != targetProfile
            }
            let change = { [self] in
                if origin !== self, !tabs.isEmpty {
                    // The window may be showing a different profile from the dot. Never load the pages there.
                    if space == tabManager.currentSpaceID {
                        origin.move(tabs, to: self, at: 0)
                    } else if origin.tabManager.store !== tabManager.store {
                        receiveRows(tabs, from: origin, at: tabManager.tabs(in: space).count, in: space)
                    }
                }
                if !movingFavorites.isEmpty {
                    let slot = Library.shared.favoriteTiles(in: targetProfile).count
                    Library.shared.moveFavorites(movingFavorites, to: slot, in: targetProfile)
                }
                for item in items {
                    switch item {
                    case .bookmark(let id):
                        if Library.shared.isFavorite(id) {
                            // A favorite moved to the target profile's Favorites above, not down as a tab.
                        } else if Library.shared.spaceID(ofBookmark: id) != space {
                            Library.shared.moveBookmark(id, to: Int.max, in: space)
                        }
                    case .tab(let id):
                        if let tab = tabManager.tab(with: id), tab.spaceID != space {
                            tabManager.moveTabToSpace(tab, spaceID: space, at: Int.max)
                        }
                    case .folder(let id):
                        if !Library.shared.folders(in: space).contains(where: { $0.id == id }) {
                            Library.shared.moveFolder(id, to: Int.max, in: space, parent: nil)
                        }
                    case .tabGroup(let id):
                        if tabManager.tabs(inGroup: id).first?.spaceID != space {
                            tabManager.moveGroup(id, to: Int.max, in: space)
                        }
                    default: break
                    }
                }
            }
            if origin !== self {
                self.performCardSetUndoably(name: name, source: origin,
                                            movedTabs: origin.movedCardTabs(items, from: origin), change)
            } else {
                self.pageChange(name, change)
            }
        }
    }

    /// The tabs in a set, with their source window's place, for an undo that takes them back before restoring the
    /// windows' arrangements.
    private func movedCardTabs(_ items: [SidebarItem], from source: BrowserWindowController) -> [MovedCardTab] {
        items.compactMap { item -> MovedCardTab? in
            guard case .tab(let id) = item, let tab = source.tabManager.tab(with: id) else { return nil }
            let index = source.tabManager.tabs(in: tab.spaceID).firstIndex { $0 === tab } ?? 0
            return MovedCardTab(tab: tab, index: index, space: tab.spaceID)
        }
    }

    /// A picked card set from another window: every card at the grid or list its line showed, one profile question and
    /// one undo in both windows. A private window refuses the whole set.
    func takeCardSet(_ incoming: [SidebarItem], from source: BrowserWindowController, at point: NSPoint) -> NSView? {
        let items = source.sidebarOrdered(expandedCardItems(incoming, in: source.tabManager))
        guard !tabManager.isPrivate, !source.tabManager.isPrivate, !items.isEmpty else {
            sidebar.list.externalHover(at: nil)
            clearCardDropTargets()
            return nil
        }
        let overFavorites = sidebar.favorites.isDropTarget
        let overTiles = pinnedTilesTakeDrop
        if (overFavorites || overTiles) && !items.allSatisfy(\.canBeFavorite) {
            clearCardDropTargets()
            sidebar.list.externalHover(at: nil)
            return nil
        }
        let favoriteSlot = sidebar.favorites.dropIndex
        let tileTarget = overTiles
            ? TileTarget(slot: sidebar.pinnedTiles.dropIndex, split: sidebar.pinnedTiles.splitTarget) : nil
        let resolved = sidebar.list.externalDropTarget
        guard resolved != nil || overFavorites || overTiles else { return nil }
        sidebar.favorites.clearAim()
        sidebar.pinnedTiles.clearAim()
        sidebar.list.externalHover(at: nil)
        let space = tabManager.currentSpaceID
        let profile = tabManager.profile.id
        let name = String(localized: "Move Picked Rows", comment: "Undo action name, shown in the Edit menu as Undo Move Picked Rows.")
        window?.makeKeyAndOrderFront(nil)
        let open = pickedOpenPages(items, from: source)
        confirmProfileCrossing(open, to: space) { [weak self] in
            guard let self else { return }
            let tabs = items.compactMap { item -> Tab? in
                guard case .tab(let id) = item else { return nil }
                return source.tabManager.tab(with: id)
            }
            self.performCardSetUndoably(name: name, source: source, movedTabs: self.movedCardTabs(items, from: source)) {
                if self.tabManager.store !== source.tabManager.store, !tabs.isEmpty {
                    source.move(tabs, to: self, at: 0)
                }
                if overTiles {
                    _ = self.dropOnPinnedTiles(items, dragged: items[0], tile: tileTarget)
                } else if overFavorites {
                    var slot = favoriteSlot ?? Library.shared.favoriteTiles(in: profile).count
                    for item in items {
                        let before = Library.shared.favoriteTiles(in: profile).count
                        switch item {
                        case .tab(let id):
                            guard let tab = self.tabManager.tab(with: id) else { continue }
                            self.tabManager.favoriteTab(tab, at: slot)
                        case .bookmark(let id):
                            if Library.shared.isFavorite(id) {
                                Library.shared.moveFavorite(id, to: slot, in: profile)
                            } else {
                                Library.shared.makeFavorite(id, at: slot, in: profile)
                            }
                        default:
                            continue
                        }
                        slot += max(1, Library.shared.favoriteTiles(in: profile).count - before)
                    }
                } else if let resolved {
                    if resolved.section == .bookmarks {
                        self.performPickedMove(items, around: items[0], to: resolved, in: space)
                    } else {
                        self.movePickedToTabs(items, at: resolved.index, in: space,
                                              group: resolved.group, under: resolved.folder, nestEach: true)
                    }
                }
            }
        }
        return nil
    }

    /// A picked set of rows from another window over this window's Favorites: every item becomes a card at the slot,
    /// in order, with one profile question and one undo in both windows.
    func listFavoritePickedInWindow(_ incoming: [SidebarItem], from source: BrowserWindowController) -> Bool {
        guard incoming.allSatisfy(\.canBeFavorite) else { return false }
        let items = expandedCardItems(incoming, in: source.tabManager)
        guard !tabManager.isPrivate, !source.tabManager.isPrivate, sidebar.favorites.isDropTarget else { return false }
        let index = sidebar.favorites.dropIndex
        let space = tabManager.currentSpaceID
        let profile = tabManager.profile.id
        let name = String(localized: "Add to Favorites", comment: "Undo action name, shown in the Edit menu as Undo Add to Favorites.")
        window?.makeKeyAndOrderFront(nil)
        let open = pickedOpenPages(items, from: source)
        confirmProfileCrossing(open, to: space) { [weak self] in
            guard let self else { return }
            let tabs = items.compactMap { item -> Tab? in
                guard case .tab(let id) = item else { return nil }
                return source.tabManager.tab(with: id)
            }
            self.performCardSetUndoably(name: name, source: source, movedTabs: self.movedCardTabs(items, from: source)) {
                if self.tabManager.store !== source.tabManager.store, !tabs.isEmpty {
                    source.move(tabs, to: self, at: 0)
                }
                var slot = index ?? Library.shared.favoriteTiles(in: profile).count
                for item in items {
                    let before = Library.shared.favoriteTiles(in: profile).count
                    switch item {
                    case .tab(let id):
                        guard let tab = self.tabManager.tab(with: id) else { continue }
                        self.tabManager.favoriteTab(tab, at: slot)
                    case .bookmark(let id):
                        if Library.shared.isFavorite(id) {
                            Library.shared.moveFavorite(id, to: slot, in: profile)
                        } else {
                            Library.shared.makeFavorite(id, at: slot, in: profile)
                        }
                    default:
                        continue
                    }
                    slot += max(1, Library.shared.favoriteTiles(in: profile).count - before)
                }
            }
        }
        return true
    }

    /// A picked set of rows from another window over this window's pinned tiles: every item becomes a tile at the
    /// slot, in order, with one profile question and one undo in both windows.
    func listPinPickedInWindowToTiles(_ incoming: [SidebarItem], from source: BrowserWindowController) -> Bool {
        guard incoming.allSatisfy(\.canBeFavorite) else { return false }
        let items = expandedCardItems(incoming, in: source.tabManager)
        guard !tabManager.isPrivate, !source.tabManager.isPrivate, pinnedTilesTakeDrop, !items.isEmpty else { return false }
        let target = TileTarget(slot: sidebar.pinnedTiles.dropIndex, split: sidebar.pinnedTiles.splitTarget)
        let space = tabManager.currentSpaceID
        let name = String(localized: "Pin Tab", comment: "Undo action name, shown in the Edit menu as Undo Pin Tab.")
        window?.makeKeyAndOrderFront(nil)
        let open = pickedOpenPages(items, from: source)
        confirmProfileCrossing(open, to: space) { [weak self] in
            guard let self else { return }
            let tabs = items.compactMap { item -> Tab? in
                guard case .tab(let id) = item else { return nil }
                return source.tabManager.tab(with: id)
            }
            self.performCardSetUndoably(name: name, source: source, movedTabs: self.movedCardTabs(items, from: source)) {
                if self.tabManager.store !== source.tabManager.store, !tabs.isEmpty {
                    source.move(tabs, to: self, at: 0)
                }
                _ = self.dropOnPinnedTiles(items, dragged: items[0], tile: target)
            }
        }
        return true
    }

    /// One cross-window card-set move undone once from either window: the library and both windows' tabs go back.
    private final class CrossWindowCardUndo {
        var used = false
    }

    private struct CardSetState {
        let library: Library.Snapshot
        let target: TabManager.Arrangement
        let source: TabManager.Arrangement
    }

    /// A tab the landing moved between windows, and where it came from, to take it back before the arrangements
    /// are restored.
    private struct MovedCardTab {
        let tab: Tab
        let index: Int
        let space: UUID
    }

    private func performCardSetUndoably(name: String, source: BrowserWindowController,
                                       movedTabs: [MovedCardTab] = [], _ change: () -> Void) {
        let before = CardSetState(library: Library.shared.snapshot, target: tabManager.arrangement, source: source.tabManager.arrangement)
        let wasTarget = isInPageChange, wasSource = source.isInPageChange
        isInPageChange = true
        source.isInPageChange = true
        change()
        isInPageChange = wasTarget
        source.isInPageChange = wasSource
        let after = CardSetState(library: Library.shared.snapshot, target: tabManager.arrangement, source: source.tabManager.arrangement)
        guard before.library != after.library
                || !before.target.isSame(as: after.target)
                || !before.source.isSame(as: after.source) else { return }
        let token = CrossWindowCardUndo()
        for controller in [self, source] {
            controller.sidebarUndo.registerUndo(withTarget: controller) { target in
                guard !token.used else { return }
                guard target.libraryUnchanged(since: after.library) else { return }
                guard self.tabManager.isUnchanged(since: after.target),
                      source.tabManager.isUnchanged(since: after.source) else {
                    target.sayTabsChanged()
                    return
                }
                token.used = true
                Library.shared.restore(before.library, undoing: after.library)
                // A tab that changed windows comes back first: restoring the target would otherwise close it.
                for moved in movedTabs
                where self.tabManager.tab(with: moved.tab.id) === moved.tab
                    && source.tabManager.tab(with: moved.tab.id) !== moved.tab {
                    source.receiveRows([moved.tab], from: self, at: moved.index, in: moved.space)
                }
                self.tabManager.restore(before.target, undoing: after.target)
                source.tabManager.restore(before.source, undoing: after.source)
                self.clearCardPick()
                source.clearCardPick()
                target.sidebarUndo.setActionName(name)
            }
            controller.sidebarUndo.setActionName(name)
        }
    }

    /// Ends a card drag: the list it ended over keeps the row it landed in open, and closes the rest it opened from
    /// shut. A private or missed drop keeps none. Every other list this drag hovered is closed out too.
    private func finishCardDragEnd() {
        sidebar.list.externalHover(at: nil)
        favoriteDropWindow?.sidebar.list.externalHover(at: nil)
        favoriteDropWindow?.clearCardDropTargets()
        favoriteDropWindow = nil
    }

    /// Another window whose list is in front at a screen point, to take a favorite carried from here. Never to or
    /// from a private window: its pages stay in it.
    private func otherWindowForFavorite(at screenPoint: NSPoint) -> BrowserWindowController? {
        guard !tabManager.isPrivate, let (controller, _) = SidebarListView.list(at: screenPoint), controller !== self,
              !controller.tabManager.isPrivate else { return nil }
        return controller
    }

    /// Where a kept item let go over this window's list lands: a row's middle, or a gap in the list of a space.
    private enum ListLanding {
        case middle(of: TabManager.RowPage, onRight: Bool)
        case gap(SidebarListView.Section, index: Int, folder: UUID?, group: UUID?, space: UUID, drop: SidebarDrop?)
    }

    /// Whether what lands there is a tab from then on.
    private func isAmongTabs(_ landing: ListLanding) -> Bool {
        switch landing {
        case .middle(let target, _): tabManager.resolved(target).isTab
        case .gap(let section, _, _, _, _, _): section == .tabs
        }
    }

    /// The row's middle that lit for the item, else where the line showed (in the folder the gap is in). `drop`: the
    /// target another window's line resolved.
    private func listLanding(of page: TabManager.RowPage, to drop: SidebarDrop?, at screenPoint: NSPoint) -> ListLanding {
        if let split = sidebar.list.externalSplitTarget { return .middle(of: split.page, onRight: split.onRight) }
        let landing: (section: SidebarListView.Section, index: Int, folder: UUID?)
        if let drop {
            landing = (drop.section, drop.index, drop.folder)
        } else {
            landing = sidebar.list.dropTarget(at: screenPoint, allowsPinned: true, carrying: [page.sidebarItem])
        }
        return .gap(landing.section, index: landing.index, folder: landing.folder, group: drop?.group,
                    space: tabManager.currentSpaceID, drop: drop)
    }

    /// A kept item let go over this window's list: on a row's middle the two go side by side or it joins the split
    /// there; in a gap it's pinned, or a tab among the tabs. Returns the row it landed as.
    private func dropOnList(_ page: TabManager.RowPage, at landing: ListLanding) -> NSView? {
        switch landing {
        case .middle(let target, let onRight):
            dropOnMiddle(page, onto: target, onRight: onRight)
            return tabManager.liveTab(of: target).flatMap { sidebar.list.row(for: $0) } ?? sidebar.list.row(forBookmark: target.id)
        case .gap(.bookmarks, let index, let folder, _, let space, let drop):
            move(page, to: folder == nil ? .pinned : .folder, folder: folder,
                 at: TabManager.ItemLanding(space: space, index: index, gap: drop))
            return sidebar.list.row(forBookmark: page.id)
        case .gap(.tabs, let index, let parent, let group, let space, _):
            move(page, to: .tabs, at: TabManager.ItemLanding(space: space, index: index,
                                                            nesting: parent.map { .under($0) } ?? .fit,
                                                            grouping: group.map { .into($0) } ?? .fit))
            let tabs = tabManager.tabs(in: space)
            return tabs.indices.contains(index) ? sidebar.list.row(for: tabs[index]) : nil
        }
    }

    /// A pinned page or favorite carried over from another window: its open pages come along (one already open here
    /// stays instead, so the other one closes, asking first if it has changes it may lose; Stay calls it off), it lands
    /// as it would from this window's own, and this window comes forward. Into a space on another profile it asks
    /// first, before any page leaves its window.
    func take(_ bookmarkID: UUID, from source: BrowserWindowController, to drop: SidebarDrop? = nil, at screenPoint: NSPoint) -> NSView? {
        let page = TabManager.RowPage.pinned(bookmarkID), space = tabManager.currentSpaceID
        // Read now: the line and the lit row are gone by the time the sheet is answered.
        let landing = listLanding(of: page, to: drop ?? sidebar.list.externalDropTarget, at: screenPoint)
        let ids = Library.shared.pinnedSplit(containing: bookmarkID).map(\.ids) ?? [bookmarkID]
        window?.makeKeyAndOrderFront(nil)
        var landed: NSView?
        // Sharing windows have the same pages (#162): nothing to bring over.
        let brings = source.tabManager.store !== tabManager.store
        askToLeave(openInBoth(ids, with: source)) { [weak self, weak source] in
            guard let self, let source else { return }
            askCrossing(loadedPages(of: page, from: source, asTab: isAmongTabs(landing)), to: space) { [weak self, weak source] in
                guard let self else { return }
                if brings, let source {
                    for id in ids {
                        if tabManager.bookmarkTab(for: id) != nil {
                            if let live = source.tabManager.bookmarkTab(for: id) { source.tabManager.close(live) }
                        } else if let live = source.tabManager.detachBookmarkTab(id) {
                            tabManager.insertBookmarkTab(live, bookmarkID: id, space: space)
                        }
                    }
                }
                landed = dropOnList(page, at: landing)
            }
        }
        return landed
    }

    /// The other window's pages for pinned ones open here too: they close as theirs come here. None with windows that
    /// share their tabs.
    private func openInBoth(_ ids: [UUID], with source: BrowserWindowController) -> [Tab] {
        guard source.tabManager.store !== tabManager.store else { return [] }
        return ids.filter { tabManager.bookmarkTab(for: $0) != nil }.compactMap(source.tabManager.bookmarkTab(for:))
    }

    /// The star at the end of the address (#326) and the share button beside it: the star is the quick save, or with ⇧
    /// The star: a quick pin, or with ⇧ held the place picker.
    private func wireAddressButtons() {
        sidebar.address.saveButton.onClick = { [weak self] _ in self?.saveFromStar() }
    }

    /// The favorite you're on in `space`, if you're on one there.
    private func selectedFavorite(in space: UUID) -> UUID? {
        guard let tab = tabManager.selectedTab(in: space), tab.isFavorite else { return nil }
        return tab.bookmarkID
    }

    /// The favorite tiles this window shows: the profile's of the space you're in, none in a private window with the
    /// setting off (#885).
    var shownFavoriteTiles: [(Bookmark, partners: [Bookmark])] {
        guard SidebarView.showsSavedPages(isPrivate: tabManager.isPrivate) else { return [] }
        return Library.shared.favoriteTiles(in: tabManager.profile.id)
    }

    /// The empty page's field opens the command bar; its favorites are the sidebar's (#1035).
    private func wireEmptySearch() {
        root.emptyFavorites = { space in
            Library.shared.favoriteTiles(in: Library.shared.profileID(ofSpace: space.id)).map { [$0.0] + $0.partners }
        }
        root.emptySearch.onSearch = { [weak self] in self?.commandBar.show(mode: .newTab) }
        root.emptySearch.onOpen = { [weak self] favorite in self?.openKept(favorite) }
        root.emptySearch.onMenu = { [weak self] favorite in
            guard let self else { return nil }
            return SidebarMenus.itemMenu(for: .pinned(favorite.id), controller: self)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(emptySearchChanged), name: EmptyPageOptions.changed, object: nil)
    }

    @objc private func emptySearchChanged() { root.emptySearchChanged() }

    /// A letter typed with the empty page's field showing goes to the command bar, opened there. The key itself then
    /// goes on to the bar's field, so an input method starts with it too.
    private func typesIntoEmptySearch(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, root.emptySearch.isShown, !hasFloatingPanel, MenuPanel.current == nil,
              event.modifierFlags.isDisjoint(with: [.command, .control, .function]) else { return false }
        switch window?.firstResponder {
        case is NSText, is WKWebView: return false
        default: break
        }
        // A dead key (an accent to come) has no characters of its own yet.
        let typed = event.characters.flatMap { $0.isEmpty ? nil : $0 } ?? event.charactersIgnoringModifiers ?? ""
        guard let first = typed.unicodeScalars.first else { return false }
        return !CharacterSet.controlCharacters.union(.whitespacesAndNewlines).contains(first) && !(0xF700...0xF8FF).contains(first.value)
    }

    private func reloadFavorites() {
        root.refreshEmptySearch(animated: false)
        // The tiles are the profile's of the space you're in.
        let favorites = SidebarView.showsSavedPages(isPrivate: tabManager.isPrivate) ? Library.shared.favorites(in: tabManager.profile.id) : []
        // A library file with a favorite twice (a merged or restored copy) must not trap here: the first one counts.
        let tabs = Dictionary(favorites.compactMap { favorite in tabManager.bookmarkTab(for: favorite.id).map { (favorite.id, $0) } }, uniquingKeysWith: { first, _ in first })
        let tiles = shownFavoriteTiles
        (cardPick.favorites, cardPick.favoriteAnchor) = CardPick.visible(cardPick.favorites, anchor: cardPick.favoriteAnchor, in: tiles)
        let selected = tabManager.selectedTab?.isFavorite == true ? tabManager.selectedTab?.bookmarkID : nil
        bothSidebars {
            $0.favorites.reload(favorites: tiles, selectedID: selected, tabs: tabs, marked: cardPick.favorites)
            $0.needsLayout = true
        }
        reloadPinnedTiles()
    }

    private func libraryChanged() {
        // The list and favorites reload once already: the tab manager hears the same change first and sends
        // `.structure` (`tabManagerChanged`).
        // A change elsewhere in the library leaves the window as it is: repainting it fades the whole window.
        if tabManager.currentSpace != renderedSpace { applySpaceColor(animated: true) }
        bothSidebars { $0.reloadSpaces(current: tabManager.currentSpaceID) }
    }

    /// A device button's menu: stop the device outright, and Always Allow or Ask Every Time for the site. Private
    /// windows keep nothing, so they only stop.
    static func captureMenu(_ permission: SitePermission, of tab: Tab) -> NSMenu? {
        let camera = permission == .camera
        guard camera ? tab.isUsingCamera : tab.isUsingMicrophone else { return nil }
        let menu = NSMenu()
        menu.addItem(camera
            ? SidebarMenus.Item(String(localized: "Stop Camera", comment: "Right-click menu of the address bar's camera button: ends the page's use of the camera, rather than muting it."), symbol: "stop.circle") { [weak tab] in tab?.stopCamera() }
            : SidebarMenus.Item(String(localized: "Stop Microphone", comment: "Right-click menu of the address bar's microphone button: ends the page's use of the microphone, rather than muting it."), symbol: "stop.circle") { [weak tab] in tab?.stopMicrophone() })
        guard !tab.isPrivate, let origin = SiteOrigin.of(tab.url) else { return menu }
        // Kept for whoever is capturing: the page, or a call embedded in it.
        let subject = permission.rawValue
        let key = tab.captureKeys[subject] ?? origin
        let allowed = key == origin ? SitePermissions.choice(permission, origin: origin, profile: tab.profile.id) == .allow
            : SitePermissions.effectiveAction(subject, origin: key, profile: tab.profile.id) == "allow"
        func keep(_ choice: PermissionChoice) {
            if key == origin { return SitePermissions.setChoice(choice, for: permission, origin: origin, profile: tab.profile.id) }
            // An embedded call's own answer: nothing on the page is cut for it.
            SitePermissions.remember(choice == .allow ? "allow" : nil, subject: subject, origin: key, profile: tab.profile.id)
        }
        if allowed {
            menu.addItem(SidebarMenus.Item(String(localized: "Ask Every Time", comment: "Menu item of the address bar's camera button: the site, allowed the camera and microphone for good, asks again on every visit."), symbol: "arrow.counterclockwise") {
                keep(.ask)
            })
        } else {
            menu.addItem(SidebarMenus.Item(String(localized: "Always Allow on This Site", comment: "Menu item of the address bar's camera button: the site may use the camera and microphone from now on without asking."), symbol: "checkmark.circle") {
                keep(.allow)
            })
        }
        return menu
    }

    /// Back or Forward lists the pages that way in Zigzag's menu: on a right-click, a press held down, or a finger held.
    static func showsHistory(_ button: InteractiveView, back: Bool, of webView: @escaping () -> WKWebView?) {
        button.drawsMenu = true
        button.holdOpensMenu = true
        button.onRightClick = { _ in historyMenu(of: webView(), back: back) }
    }

    /// The pages behind or ahead of `webView`'s page, nearest first, for a right-click on Back or Forward.
    static func historyMenu(of webView: WKWebView?, back: Bool) -> NSMenu? {
        guard let webView else { return nil }
        let list = webView.backForwardList
        let items = back ? Array(list.backList.reversed()) : list.forwardList
        guard !items.isEmpty else { return nil }
        let menu = NSMenu()
        for item in items.prefix(15) {
            let title = item.title?.isEmpty == false ? item.title! : (item.url.host() ?? item.url.absoluteString)
            let entry = SidebarMenus.Item(title) { [weak webView] in
                if let owner = (webView as? BrowserWebView)?.owner { owner.go(to: item) } else { webView?.go(to: item) }
            }
            if let icon = SiteIcons.shownIcon(for: item.url, privateStore: (webView as? BrowserWebView)?.owner?.privateStore) {
                let small = icon.copy() as! NSImage
                small.size = NSSize(width: 16, height: 16)
                entry.image = small
            }
            menu.addItem(entry)
        }
        return menu
    }

    /// Opens the space panel beside the sidebar (or closes it, if it's already showing that space).
    func openSpaceEditor(_ spaceID: UUID, anchor: NSView? = nil) {
        // Over the edge panel while it is out: its editor is a card on the panel, not an errand in the window behind.
        if EdgeSidebar.shared.isShowing {
            previews.hide()
            SpaceEditorPanel.toggle(spaceID: spaceID, anchor: anchor ?? edgeSidebar?.list.headerView, in: self)
            return
        }
        if !root.chromeSidebarShown && !root.isSidebarFloatingVisible { root.reveal(true) }
        previews.hide()
        SpaceEditorPanel.toggle(spaceID: spaceID, anchor: anchor, in: self)
    }

    /// While anything is being dragged in the space editor: the window shows that version of the space, unsaved.
    func previewSpace(_ draft: SpaceInfo) {
        sidebar.previewDotColor(draft.swatch, for: draft.id)
        guard draft.id == tabManager.currentSpaceID, !tabManager.isPrivate else { return }
        render(draft, animated: false)
    }

    @objc private func displayOptionsChanged() { applySpaceColor(animated: false) }

    /// Only a change in power saving repaints the glass.
    /// Show bars above split pages turned on or off: each split page's strip stays or goes at once.
    @objc private func paneStripsChanged() {
        root.paneCards.forEach { $0.stripFloats = !PaneStrips.shown && $0.showsHeader }
    }

    @objc private func powerChanged() {
        guard PowerSaving.isOn != paintedPowerSaving else { return }
        paintedPowerSaving = PowerSaving.isOn
        applySpaceColor(animated: false)
    }
    private var paintedPowerSaving = PowerSaving.isOn

    /// Offers Undo after a drag collapses the top bar in this window (#1096), and announces the result.
    func showTopBarCollapseToast() {
        guard root.isTopBarCollapsed else { return }
        Toast.show(
            String(localized: "Top bar hidden. Drag down from the top to bring it back.",
                   comment: "Toast after dragging the top bar away. It says the bar is hidden and how to bring it back."),
            action: (title: String(localized: "Undo", comment: "Button in a toast: takes back what was just done."), run: { [weak self] in
                guard let self, root.isTopBarCollapsed else { return }
                root.restoreCollapsedTopBar()
                Announcement.post(String(localized: "Top bar restored",
                                          comment: "VoiceOver announcement after Undo brings a collapsed top bar back."))
            }),
            duration: Toast.undoDuration,
            owner: self,
            in: self
        )
    }

    /// Settings › Appearance › Address bar above the page: the sidebar's own back, forward, reload and address move
    /// to the bar above the page, or back. The same views, so everything that hangs from them follows; what was open
    /// from them is put away first. At once: a setting you change, not a layout you watch.
    @objc func placeAddress() {
        let place = BrowserRootView.addressBarPlace
        if !BrowserRootView.topBarCollapsed || place == .off || root.isImmersive || root.isInFullScreen {
            Toast.hide(for: self, in: self)
        }
        if place == .off, BrowserRootView.topBarCollapsed { BrowserRootView.topBarCollapsed = false }
        let collapsed = root.isTopBarCollapsed
        // In The Whole Screen the address comes down with the bar, whatever Settings › Appearance says: back, forward,
        // reload and the address are one place while the page has the screen.
        let above = Self.addressBelongsInBar(abovePage: place != .off && !collapsed, wholeScreen: pageFullScreenTab != nil)
        if sidebar.holdsAddress != !above {
            if window?.isVisible == true { closeFloatingPanels() }
            sidebar.holdsAddress = !above
            if above {
                // The star rides in the pill's end with the address above the page (#437), not beside the extensions.
                sidebar.address.starInPill = true
                root.topBar.hold(buttons: sidebar.addressButtons, address: sidebar.address, pin: sidebar.address.saveButton)
                let tab = tabManager.selectedTab
                root.topBar.showPage(url: tab?.url, notSecure: tab?.isNotSecure ?? false)
                root.topBar.showPin(sidebar.address.canSave, pinned: sidebar.address.isSaved)
            } else {
                root.topBar.pin = nil
                sidebar.address.starInPill = false
            }
        }
        root.barHoldsAddress = above
        showTopBar()
    }

    /// A compact sidebar stays docked, so no floating sidebar timer catches a missed mouse exit while the window is hidden.
    @objc private func refreshCompactHover() {
        if sidebar.showsCompactTitles { sidebar.refreshHover() }
    }

    /// Settings › Sidebar › Sidebar position, or View › Move Sidebar to Right: the sidebar slides over to the
    /// other edge and the pages glide the other way. What was open beside the sidebar is put away first.
    /// When the sidebar is closed changed in Settings or by sync: closed, this window closes that way now (#1028).
    @objc func followClosedForm() {
        root.followClosedForm()
        onStateChange?()
    }

    @objc func placeSidebarSide() {
        let onRight = BrowserRootView.sidebarOnRight
        guard root.sidebarOnRight != onRight else { return }
        let shown = window?.isVisible == true
        if shown { closeFloatingPanels() }
        previews.hide()
        hideFloatingDownloads()
        switchingSides = true
        root.setSidebarOnRight(onRight, animated: shown)
        switchingSides = false
        layoutTrafficLights()
    }

    /// While the sidebar changes sides: the lights' room in its row follows at once, with no picture riding over.
    private var switchingSides = false

    /// Handoff, as in Safari: the key window's page, offered to your iPhone, iPad or other Mac while it stays key.
    func updateHandoff(asKey: Bool = false) {
        let page = (asKey || window?.isKeyWindow == true) && !NSApp.isHidden ? handoffPage : nil
        handoff = HandoffPage.update(handoff, to: page)
    }

    /// The page Handoff offers while this window is key.
    var handoffPage: HandoffPage? {
        let tab = tabManager.selectedTab
        return HandoffPage.advertised(url: tab?.url, title: tab?.title ?? "", isPrivate: tabManager.isPrivate,
                                      errorPage: tab?.showsErrorPage ?? false)
    }

    /// Whether the window shows a look partway to another space, mid-swipe.
    private var showsSwipeLook = false

    /// A swipe or sideways wheel between spaces; one past your last goes to theirs, whose window comes up over this
    /// one. Landing on the next space, the page goes with its list, the new space's page coming in on the same curve
    /// from where the fingers left it. False when the space here didn't change, so the list springs home.
    private func swipeSpace(by offset: Int, from list: SidebarView?) -> Bool {
        let spaces = tabManager.listedSpaces
        if let index = spaces.firstIndex(where: { $0.id == tabManager.currentSpaceID }),
           Headless.swipeReachesTheirSpace(from: index, by: offset, count: spaces.count, shown: Headless.switcherShowsTheirSpace(in: tabManager)) {
            Headless.showWindow(over: self)
            return false
        }
        let before = tabManager.currentSpace, leaving = tabManager.selectedTab, leavingSplit = swipeSplit(of: leaving, in: before.id)
        let side: CGFloat = offset < 0 ? 1 : -1
        // The pages set off with the lists the moment the fingers lift, before the switch's work, so nothing waits on
        // it (#649, #650); when the picture coming in isn't of the page landed on, they go once it has switched.
        let target = spaces.firstIndex { $0.id == before.id }.flatMap { spaces.indices.contains($0 + offset) ? spaces[$0 + offset].id : nil }
        let arriving = target.flatMap { tabManager.selectedTab(in: $0) }
        let early = target != nil && root.landsEarly(arriving: arriving?.id)
        if early {
            root.landPages(side: side, leaving: leaving, split: leavingSplit, of: before, like: list?.landingSlide, arrived: arriving, early: true,
                           arrivingEmpty: arriving == nil)
            CATransaction.flush()
        }
        tabManager.switchSpace(by: offset)
        guard before.id != tabManager.currentSpaceID else { return false }
        if early {
            root.joinEarlyLanding(arrivingEmpty: arriving == nil)
        } else {
            root.landPages(side: side, leaving: leaving, split: leavingSplit, of: before, like: list?.landingSlide, arrived: tabManager.selectedTab)
        }
        list?.chromeSwitched()
        lastSwipeSwitch = ProcessInfo.processInfo.systemUptime
        return true
    }

    /// When a swipe last switched space, for Help › Report a Problem (#775).
    private var lastSwipeSwitch: TimeInterval?

    /// For Help › Report a Problem: whether a scroll over the sidebar can reach its swipe, and where the swipe stands (#775).
    var spaceSwipeStatus: ProblemReport.SpaceSwipeStatus {
        var status = sidebar.swipeStatus
        let now = ProcessInfo.processInfo.systemUptime
        status.sidebarShown = root.chromeSidebarShown || root.isSidebarFloatingVisible
        status.deskShown = desk.isVisible
        let container = root.sidebarContainer
        let middle = container.convert(NSPoint(x: container.bounds.midX, y: container.bounds.midY), to: root.superview)
        if status.sidebarShown, let hit = root.hitTest(middle), !Self.isInSidebar(hit, container) { status.coveredBy = String(describing: type(of: hit)) }
        status.lastSwitch = lastSwipeSwitch.map { now - $0 }
        status.pageSwipe = (selectedWebView as? BrowserWebView)?.swipeNavigator.reportState
        return status
    }

    /// The space and share the window's look was last drawn toward mid-swipe.
    private var swipeLookShown: (space: UUID, share: CGFloat)?

    /// Called off, the same blend runs back to the current space, including the tint over the floating sidebar.
    private func landSwipeLook(on id: UUID?, like settle: SidebarView.SwipeSettle) {
        guard showsSwipeLook, let shown = swipeLookShown, id == nil || shown.space == id,
              let neighbor = Library.shared.space(shown.space) else { return }
        let current = tabManager.currentSpace
        let (space, next, share) = id == nil ? (neighbor, current, 1 - shown.share) : (current, neighbor, shown.share)
        // One transaction: where the look ends and the way there reach the screen together, never the end alone.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let looks = root.landPaint(space, toward: next, from: share, began: settle.began, duration: settle.duration, progress: settle.progress)
        let floating = looks.map { look in
            (tint: look.color, gradient: look.end.map { ($0, look.share < 0.5 ? space.gradientAngle : next.gradientAngle) },
             grain: (space.grain ?? 0) * (1 - Double(look.share)) + (next.grain ?? 0) * Double(look.share))
        }
        for container in [root.sidebarContainer, edgeContainer].compactMap({ $0 }) { container.land(floating, began: settle.began, duration: settle.duration) }
    }

    /// Mid-swipe: the window's look `share` of the way to `id`'s, as far as the fingers have pulled that space in, and
    /// its page beside this one, moving the way the list does (`side`). Nil or none of the way: the current space's own
    /// again, as when a swipe is called off.
    private func swipeLook(toward id: UUID?, share: CGFloat, side: CGFloat) {
        guard !tabManager.isPrivate else { return }
        let space = tabManager.currentSpace
        guard let id, id != space.id, share > 0, let next = Library.shared.space(id) else {
            swipeLookShown = nil
            if showsSwipeLook { applySpaceColor(animated: true, crossFadesMode: false) }
            root.restPages()
            return
        }
        endNewSplit()
        swipeLookShown = (id, share)
        for container in [root.sidebarContainer, edgeContainer].compactMap({ $0 }) { container.endLanding() }
        // A fresh picture of the page leaving, for when the fingers lift and the live page turns to the new space.
        if !root.pagesSlid {
            for tab in swipeSplit(of: tabManager.selectedTab, in: space.id)?.panes ?? [tabManager.selectedTab].compactMap({ $0 }) { tab.captureSnapshot(keep: false) }
        }
        let incoming = tabManager.selectedTab(in: next.id)
        root.slidePages(share: share, side: side, incoming: incoming, split: swipeSplit(of: incoming, in: next.id), of: next)
        showsSwipeLook = true
        let (color, end) = root.paint(space, toward: next, share: share)
        root.sidebarContainer.tint = color
        root.sidebarContainer.gradient = end.map { ($0, share < 0.5 ? space.gradientAngle : next.gradientAngle) }
        let t = Double(min(share, 1))
        root.sidebarContainer.grain = (space.grain ?? 0) * (1 - t) + (next.grain ?? 0) * t
        root.sidebarContainer.texture = t < 0.5 ? space.texture : next.texture
        copyEdgeLook()
    }

    /// The split `tab` is in, as a swipe shows it in `space`: its pages and their shape; nil for a page alone.
    private func swipeSplit(of tab: Tab?, in space: UUID) -> (panes: [Tab], shape: TileShape)? {
        guard let tab, let pair = tabManager.split(for: tab, in: space) else { return nil }
        let panes = pair.ids.compactMap { tabManager.tab(with: $0) }
        return panes.count == pair.count ? (panes, pair.shape) : nil
    }

    /// Gets the spaces either side ready for a swipe before it starts: their pages' pictures made ready to draw, in
    /// the background, and the window's glass made if either needs it, so the first move only moves things (#650).
    private func prepareSwipe(to spaces: [UUID]) {
        guard !tabManager.isPrivate else { return }
        // The page on screen as its picture, dressed now for the lift.
        let current = swipeSplit(of: tabManager.selectedTab, in: tabManager.currentSpaceID)
        root.readySwipePanes(current?.panes.count ?? 0)
        root.readyLeaving(tabManager.selectedTab, split: current, of: tabManager.currentSpace)
        for id in spaces {
            guard let space = Library.shared.space(id) else { continue }
            // Only a picture of pixels (from disk or WebKit): one drawn by code draws on the main thread when shown.
            let selected = tabManager.selectedTab(in: id)
            // A split's cards made now too, each with its strip.
            let split = swipeSplit(of: selected, in: id)
            root.readySwipePanes(max(split?.panes.count ?? 0, current?.panes.count ?? 0))
            let pages = split?.panes ?? [selected].compactMap { $0 }
            for tab in pages {
                if let picture = tab.snapshot, !picture.representations.contains(where: { $0 is NSCustomImageRep }) { tab.prepareReadySnapshot() }
            }
            root.prepareGlass(for: space)
            // Its pages told now that they're coming into this window, a split's every one, so the landing doesn't wait on them (#649).
            for tab in pages {
                if let page = tab.webView, page.window == nil { Self.prepareMove(of: page, to: window) }
            }
        }
    }

    /// The page a swipe to `id` would bring in, drawn out of sight while the window is still, so the first swipe after
    /// the window opens only shows it. The swipe shows it again as things are then, so nothing drawn here goes stale.
    private func drawSwipeAhead(to id: UUID) {
        guard !tabManager.isPrivate, !showsSwipeLook, let space = Library.shared.space(id), window?.isVisible == true else { return }
        let incoming = tabManager.selectedTab(in: id)
        root.drawSwipeAhead(incoming, split: swipeSplit(of: incoming, in: id), of: space)
    }

    /// Tells WebKit a page is about to come into `window` (nil: it isn't after all). Moved in unannounced, a page that
    /// was shown before holds the main thread until its process has drawn for the window, up to a quarter second,
    /// which would stop a swipe's landing; told ahead, its process gets ready while the fingers move, and the move
    /// itself waits on nothing. Not moved in soon, it's told it isn't coming, so it doesn't stay awake out of sight.
    static func prepareMove(of page: WKWebView, to window: NSWindow?) {
        let prepare = NSSelectorFromString("_prepareForMoveToWindow:completionHandler:")
        guard page.responds(to: prepare) else { return }
        typealias Prepare = @convention(c) (AnyObject, Selector, NSWindow?, @escaping @convention(block) () -> Void) -> Void
        unsafeBitCast(page.method(for: prepare), to: Prepare.self)(page, prepare, window, {})
        guard window != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak page] in
            MainActor.assumeIsolated {
                guard let page, page.window == nil else { return }
                prepareMove(of: page, to: nil)
            }
        }
    }

    /// The space the window was last painted for.
    private var renderedSpace: SpaceInfo?

    private func applySpaceColor(animated: Bool, crossFadesMode: Bool = true) {
        Freezes.mark("space color")
        showsSwipeLook = false
        lastSpaceID = tabManager.currentSpaceID
        render(tabManager.currentSpace, animated: animated, crossFadesMode: crossFadesMode)
    }

    /// Draws the window for a space: its mode, color, gradient, how see-through it is, and grain.
    private func render(_ space: SpaceInfo, animated: Bool, crossFadesMode: Bool = true) {
        renderedSpace = space
        let (color, end) = root.paint(space, isPrivate: tabManager.isPrivate, animated: animated, crossFadesMode: crossFadesMode)
        root.sidebarContainer.tint = color
        root.sidebarContainer.gradient = end.map { ($0, space.gradientAngle) }
        root.sidebarContainer.grain = tabManager.isPrivate ? 0 : space.grain ?? 0
        #if DEBUG
        if GlassVariant.now.dropsGrain { root.sidebarContainer.grain = 0 }
        #endif
        root.sidebarContainer.texture = space.texture
        root.sidebarContainer.windowGlass = root.windowGlass
        copyEdgeLook()
        root.showEmptyPage(of: space, isPrivate: tabManager.isPrivate, animated: animated)
        // Another profile's space, whose buttons this window shows now.
        if #available(macOS 15.4, *) { ExtensionCenter.toolbarAppearanceChanged() }
    }

    #if DEBUG
    /// Stands in for the extensions' buttons by the address: the pins a page shows.
    static var debugAddressPins: ((Tab?) -> [AddressView.Pin])?

    /// Redraws the window for a new `GlassVariant`.
    func debugApplyGlassVariant() {
        applySpaceColor(animated: false)
        root.paneCards.forEach { $0.debugRefreshVariant() }
    }

    /// The Whole Screen's chrome for `tab` (nil: none) as the page taking it lays it out, without the Space.
    func debugWholeScreen(_ tab: Tab?) {
        pageFullScreenTab = tab
        root.isImmersive = tab != nil
        placeAddress()
        showTopBar()
        layoutTrafficLights()
    }
    #endif

    /// Back, Forward, Reload, the address and its star for the page you're on, in the sidebar or the bar above the
    /// page: the one place every path refreshes them, so none shows another's state.
    func refreshAddress(for tab: Tab?) {
        sidebar.update(tab: tab)
        root.topBar.showPage(url: tab?.url, notSecure: tab?.isNotSecure ?? false)
        root.topBar.showPin(sidebar.address.canSave, pinned: sidebar.address.isSaved)
    }

    /// The page coming forward has the keyboard, unless the command bar or the tab overview is up: they keep it.
    private var pageTakesKeys: Bool { !commandBar.isVisible && !desk.isVisible }

    private func showSelectedTab() {
        Freezes.mark("tab switch")
        SwitchSteps.time("shown tab") { showSelectedTabNow() }
    }

    private func showSelectedTabNow() {
        inPageMini.willSelect(tabManager.selectedTab)
        previews.hide()
        folderPeek.hide()
        let tab = tabManager.selectedTab
        // The site panel describes one page; another tab coming forward takes it away.
        if SitePanel.isOpen(in: window), SitePanel.shown?.describes(tab) == false { SitePanel.closeCurrent() }
        updateHandoff()
        if tab !== shownTab {
            // An extension's popup is about its page too. First: it hands the keyboard back, for the page coming forward.
            if #available(macOS 15.4, *) { ExtensionCenter.closePopups(in: window) }
            // So is Capture.
            capture.cancel()
            // Each tab shows with its bar there (#359).
            resetAutohide(animated: false)
            // Reader stays over its pane while you go between the pages of its split; anywhere else, it goes.
            // So it does once its page has moved on to another address meanwhile.
            if readerTab.flatMap(paneIndex) == nil || readerTab?.url != readerURL { closeReader() }
            // A page leaving the screen gives back the browser's space first, so its video can follow you.
            if let full = pageFullScreenTab, paneIndex(of: full) == nil { PageFullScreen.exit(full) }
            // A video playing in a page you're leaving follows you in the mini player; coming back puts it in its page.
            let before = root.paneCards.enumerated().compactMap { i, card in i == 0 || !card.isHidden ? card.webView : nil }
                .compactMap { ($0 as? BrowserWebView)?.owner }
            // Not from an unattended window: its video would come up on your screen from pages you never see.
            // Nor as New Split View's page opens: the one it opens beside stays (`changePanes`).
            if !isUnattended, !isFillingNewPane { SwitchSteps.time("mini player") { miniPlayer.switched(from: before, to: tab.map { tabManager.panes(of: $0) } ?? []) } }
            shownTab = tab
            selectedTabToken = tab?.changed.observe { [weak self] change in self?.selectedTabChanged(change) }
            if let tab, !tabManager.isShownElsewhere(tab), let webView = pageView(of: tab), window?.isKeyWindow == true, pageTakesKeys {
                // Reader's article, while it covers the page.
                let page = readerHere?.webView ?? webView
                // Not if you opened a field in between (#739); a field that had the keys already, a leaving bar's, doesn't count.
                let keysAtSelection = window?.firstResponder
                DispatchQueue.main.async { [weak self] in
                    guard let self, let window = self.window as? BrowserWindow, self.pageTakesKeys,
                          !window.fieldHasKeys || window.firstResponder === keysAtSelection else { return }
                    window.makeFirstResponder(page)
                }
            }
        }
        SwitchSteps.time("pages") { showPages() }
        // Shown in a pane some other way (split beside the page you're on): the mini player lets it go.
        miniPlayer.tabsChanged()
        // Back on the tab whose video went to the mini player: return it to the page.
        AutoPictureInPicture.shared.reconsider()
        SwitchSteps.time("address") { refreshAddress(for: tab) }
        SwitchSteps.time("top bar color") { paintTopBar() }
        // A collapsed pinned section and a folded tab group (#209) show the current tab, so they update with the
        // selection.
        let space = tabManager.currentSpaceID
        SwitchSteps.time("sidebar rows") {
            if SidebarListView.isCollapsed(space) || tabManager.groups(in: space).contains(where: { !$0.isOpen }) {
                bothSidebars { $0.list.reload(animated: true) }
            } else {
                bothSidebars { $0.refreshRows() }
            }
        }
        SwitchSteps.time("favorites") { reloadFavorites() }
        newTabNote.listChanged()
        sidebar.address.setCapture(camera: tab?.isUsingCamera ?? false, microphone: tab?.isUsingMicrophone ?? false,
                                   cameraMuted: tab?.isCameraMuted ?? false, microphoneMuted: tab?.isMicrophoneMuted ?? false)
        updateWindowTitle()
        SwitchSteps.time("extension buttons") { refreshExtensionActions() }
        updateNowPlaying()
        offerWebStoreExtension()
        SwitchSteps.time("page buttons") {
            updateReaderButton()
            updateTranslateButton()
            findBar.pageChanged()
        }
    }

    /// What the profile you're in decided about its extensions: the menus and the pins by the address are about those.
    private var installs: ExtensionInstalls { tabManager.profile.installs }

    /// Where an extension may read and change pages, Chrome's three choices, for `tab`'s site.
    static func siteAccessItem(for id: String, profile: Profile, tab: Tab?, isPrivate: Bool) -> NSMenuItem {
        let item = NSMenuItem(title: String(localized: "Site Access", comment: "Submenu of an extension's menu: which sites the extension may read and change."), action: nil, keyEquivalent: "")
        item.image = Tokens.Symbol.image("globe")
        let menu = NSMenu()
        menu.autoenablesItems = false
        let installs = profile.installs
        let access = installs.siteAccess(id)
        // A private window's site isn't offered: choosing it would keep it.
        let site = isPrivate ? nil : ContentBlocker.site(of: tab?.url)
        let all = SidebarMenus.Item(String(localized: "On All Sites", comment: "Site Access choice: the extension works on every site.")) { installs.setSiteAccess(id, .all); tab?.reload() }
        all.state = access == .all && !profile.extensions.asksForSitesOnlyOptionally(id) ? .on : .off
        let click = SidebarMenus.Item(String(localized: "On Click", comment: "Site Access choice: the extension works on a site only after its button is clicked.")) { installs.setSiteAccess(id, .click, sites: []); tab?.reload() }
        click.state = access == .click ? .on : .off
        menu.addItem(all)
        menu.addItem(click)
        if let site {
            // The sites it's off on: offered for the two choices that have them, as in Settings.
            if access != .sites {
                let excluded = installs.excludedSites(id)
                let off = SidebarMenus.Item(String(localized: "Excluded on \(site)", comment: "Site Access choice, checked: the extension is excluded from this site. Choosing it turns it back on here. The site is a domain.")) {
                    if ExtensionInstalls.covers(site, in: excluded) {
                        installs.removeExcludedSite(id, site)
                    } else {
                        installs.addExcludedSite(id, site)
                    }
                    tab?.reload()
                }
                off.state = ExtensionInstalls.covers(site, in: excluded) ? .on : .off
                menu.addItem(.separator())
                menu.addItem(off)
            }
            let sites = access == .sites ? installs.accessSites(id) : []
            let listed = sites.contains(site)
            let only = SidebarMenus.Item(access == .sites ? String(localized: "On \(site)", comment: "Site Access choice: the extension works on this site, one of the sites listed for it. The site is a domain.")
                                                                 : String(localized: "Only on \(site)", comment: "Site Access choice: the extension works only on this site. The site is a domain.")) {
                let next = listed ? sites.filter { $0 != site } : sites + [site]
                installs.setSiteAccess(id, .sites, sites: next)
                tab?.reload()
            }
            only.state = listed ? .on : .off
            menu.addItem(.separator())
            menu.addItem(only)
            // Turned off from the high energy notice under On Specific Sites: choosing it turns it back on. The other
            // choices show it as Excluded above.
            if access == .sites, installs.offSites(id).contains(site) {
                let off = SidebarMenus.Item(String(localized: "Off on \(site)", comment: "Site Access choice, checked: the extension is turned off on this site. Choosing it turns it back on there. The site is a domain.")) {
                    installs.setOff(id, on: site, false)
                    tab?.reload()
                }
                off.state = .on
                menu.addItem(off)
            }
            if access == .sites {
                for other in sites where other != site {
                    let entry = SidebarMenus.Item(String(localized: "On \(other)", comment: "Site Access choice: the extension works on this site, one of the sites listed for it. The site is a domain.")) { installs.setSiteAccess(id, .sites, sites: sites.filter { $0 != other }) }
                    entry.state = .on
                    menu.addItem(entry)
                }
            }
        }
        item.submenu = menu
        return item
    }

    /// What you can change for the site you're on: right-click the address.
    /// Clearing can't be taken back, so it asks first, even for the cache, which only costs a slower first load.
    func confirmClearCache() {
        // The profile you're in when you ask; a private window's own store.
        let store = tabManager.privateStore ?? tabManager.profile.store
        let only = ProfileSheets.onlyNote(tabManager.isPrivate ? nil : tabManager.profile.id)
        ConfirmSheet.show(in: root.overlay, title: String(localized: "Clear the cache for every site?", comment: "Title of the sheet that asks before clearing every site's cache."),
                          message: Words.sentences(String(localized: "Pages load a little slower the first time you open them again. You stay signed in.", comment: "Message of the sheet that asks before clearing every site's cache."), only),
                          confirmTitle: String(localized: "Clear Cache", comment: "Button that clears the cache, in the sheet that asks first."), destructive: false) { [weak self] confirmed in
            guard confirmed else { return }
            Task { @MainActor in
                await WebsiteData.clear(.cache, in: store)
                if let self { Toast.show(String(localized: "Cache cleared", comment: "Toast after every site's cache is cleared."), symbol: "arrow.clockwise", duration: 2, in: self) }
            }
        }
    }

    /// A clear can outlast the page that asked for it. Never wake a sleeping tab or
    /// reload a different tab, document or route when WebKit finishes.
    private static func reloadAfterClearing(_ tab: Tab?, in store: WKWebsiteDataStore) -> () -> Void {
        guard let tab, let page = tab.webView, page.configuration.websiteDataStore === store else { return {} }
        let document = tab.documentCommits, url = tab.url
        return { [weak tab, weak page] in
            guard let tab, !tab.isClosed, let page, tab.webView === page,
                  tab.documentCommits == document, tab.url == url, !tab.isLeavingPage, !page.isLoading else { return }
            tab.reload()
        }
    }

    /// Signing out of every site is a big step, so it asks first.
    func confirmClearCookies() {
        // The profile you're in when you ask; a private window's own store.
        let store = tabManager.privateStore ?? tabManager.profile.store
        let only = ProfileSheets.onlyNote(tabManager.isPrivate ? nil : tabManager.profile.id)
        // Sites you keep cookies for are left alone; a private window keeps none.
        let kept = tabManager.isPrivate ? [] : KeptCookies.sites(in: tabManager.profile.id)
        let reload = Self.reloadAfterClearing(tabManager.selectedTab, in: store)
        ConfirmSheet.show(in: root.overlay, title: kept.isEmpty ? String(localized: "Clear cookies and saved data for every site?", comment: "Title of the sheet that asks before clearing every site's cookies and saved data.") : KeptCookies.clearTitle,
                          message: Words.sentences(kept.isEmpty ? String(localized: "You’ll be signed out of every site, and their saved data is deleted, like drafts and offline copies. This can’t be undone. Your passwords, pinned tabs and history stay.", comment: "Message of the sheet that asks before clearing every site's cookies and saved data.")
                                                                : KeptCookies.clearMessage(keeping: kept.count), only),
                          confirmTitle: String(localized: "Clear Cookies and Saved Data", comment: "Button that clears cookies and saved data, in the sheet that asks first."), destructive: true) { [weak self] confirmed in
            guard confirmed else { return }
            Task { @MainActor in
                await WebsiteData.clear(.cookies, keeping: kept, in: store)
                reload()
                let toast = kept.isEmpty ? String(localized: "Cookies and saved data cleared. You’re signed out everywhere.", comment: "Toast after every site's cookies and saved data are cleared.")
                                         : String(localized: "Cookies and saved data cleared, except for the sites you keep", comment: "Toast after every site's cookies and saved data are cleared but those of the sites that keep theirs (Settings › Privacy).")
                if let self { Toast.show(toast, symbol: "trash", duration: 2.4, in: self) }
            }
        }
    }

    /// Clears one site's cache or cookies, then loads its page again: from Site Controls' ⋯ menu, View › Developer
    /// and the command bar, which all ask the same way. Only a web site has a cache and cookies of its own.
    func confirmClear(_ kind: WebsiteData.Kind, of tab: Tab) {
        Self.confirmClear(kind, of: tab, over: root.overlay) { [weak self] text in
            if let self { Toast.show(text, symbol: "checkmark.circle", in: self) }
        }
    }

    /// The sheet over `overlay` that asks before clearing one site's cache or cookies, then clears them; `done` says
    /// what was cleared. A browser window's, and Zigzag Mini's (#225).
    static func confirmClear(_ kind: WebsiteData.Kind, of tab: Tab, over overlay: NSView, done: @escaping @MainActor (String) -> Void) {
        guard let url = tab.url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""), let site = ContentBlocker.site(of: url) else { return }
        let store = tab.privateStore ?? tab.profile.store
        let reload = reloadAfterClearing(tab, in: store)
        let cookies = kind == .cookies
        let message = cookies ? String(localized: "You’ll be signed out of \(site), and its saved data is deleted, like drafts and offline copies. This can’t be undone. Other sites aren’t touched.", comment: "Message of the sheet that asks before clearing one site's cookies and saved data.")
                              : String(localized: "It loads a little slower the first time. You stay signed in.", comment: "Message of the sheet that asks before clearing one site's cache.")
        ConfirmSheet.show(in: overlay,
                          title: cookies ? String(localized: "Clear cookies and saved data for \(site)?", comment: "Title of the sheet that asks before clearing one site's cookies and saved data. The site is a domain, like example.com.")
                                         : String(localized: "Clear the cache for \(site)?", comment: "Title of the sheet that asks before clearing one site's cache. The site is a domain, like example.com."),
                          message: Words.sentences(message, tab.isDevelopment ? Self.everyPortNote(for: url, site: site) : nil),
                          confirmTitle: cookies ? String(localized: "Clear Cookies and Saved Data", comment: "Button that clears cookies and saved data, in the sheet that asks first.")
                                                : String(localized: "Clear Cache", comment: "Button that clears the cache, in the sheet that asks first."), destructive: cookies) { [weak tab] confirmed in
            guard confirmed, let tab, !tab.isClosed else { return }
            Task { @MainActor in
                await WebsiteData.clear(kind, site: site, in: store)
                reload()
                done(kind == .cache ? String(localized: "Cache cleared for \(site)", comment: "Toast after one site's cache is cleared. The site is a domain, like example.com.")
                                    : String(localized: "Cookies and saved data cleared for \(site)", comment: "Toast after one site's cookies and saved data are cleared. The site is a domain, like example.com."))
            }
        }
    }

    /// Added to that sheet on a development tab whose address has a port of its own (a development server): what
    /// a site keeps is kept for its host, so clearing localhost:3000 clears every other project on localhost too.
    /// `site`: the site as the sheet names it.
    static func everyPortNote(for url: URL, site: String) -> String? {
        guard let port = url.port, port != (url.scheme?.lowercased() == "https" ? 443 : 80) else { return nil }
        return String(localized: "That’s every port of \(site), not only \(String(port)).", comment: "Added to the message of the sheet that asks before clearing one site's cache or cookies, on a development site whose address has a port, like localhost:3000. The first placeholder is the site, the second the port's number.")
    }

    private var offeredExtensionID: String?

    /// On an extension's Chrome Web Store page, offers to add it to Zigzag (the store's own button only works in Chrome).
    private func offerWebStoreExtension() {
        guard #available(macOS 15.4, *) else { return }
        let id = ExtensionStore.webStoreID(from: tabManager.selectedTab?.url)
        guard id != offeredExtensionID else { return }
        if offeredExtensionID != nil { WebStoreOffer.hide() }
        offeredExtensionID = id
        guard let id, !installs.isInstalled(id) else { return }
        // Shown once the page has its title, so the bar can name the extension, and only where the store's own
        // button hasn't taken over (WebStoreButton): the bar stays for a store page that no longer asks it.
        DispatchQueue.main.asyncAfter(deadline: .now() + WebStoreButton.grace) { [weak self] in
            guard let self, self.offeredExtensionID == id, !WebStoreButton.isEngaged(self.selectedWebView, for: id) else { return }
            WebStoreOffer.show(id, in: self)
        }
    }

    /// The store's own button asked about the listing on screen: the bar over it steps aside.
    func webStoreButtonTookOver(_ id: String) {
        guard offeredExtensionID == id else { return }
        WebStoreOffer.hide()
    }

    /// The store's own button: Zigzag's usual download, review sheet and toasts, then whether it went in.
    func installExtensionFromStore(_ id: String) async -> Bool {
        await withCheckedContinuation { done in
            var finished = false
            installExtension(id, also: { stage in
                guard !finished else { return }
                switch stage {
                case .added: finished = true; done.resume(returning: true)
                case .failed, .cancelled, .theme: finished = true; done.resume(returning: false)
                case .downloading, .reviewing, .adding: break
                }
            })
        }
    }

    /// Adding from the store: verify the package, show what it can do, install only once confirmed.
    enum InstallStage {
        case downloading, reviewing, adding, added(String), failed(String, canRetry: Bool = true), cancelled, theme
        var isReviewing: Bool { if case .reviewing = self { true } else { false } }
    }

    /// Installs from the store: verify the package, show its permissions, install once confirmed. `progress` gets each
    /// stage (the store bar); without it, toasts show them. `also` gets stages alongside toasts (the store button waits
    /// on it). `into`: the sheet's starting profile when not the window's (from Settings).
    func installExtension(_ id: String, into chosenProfile: Profile? = nil, progress: ((InstallStage) -> Void)? = nil, also: ((InstallStage) -> Void)? = nil) {
        guard #available(macOS 15.4, *) else { also?(.failed("")); return }
        // The profile you were in when you asked: it's added there, wherever you are by the time it's ready.
        let profile = chosenProfile ?? tabManager.profile
        let report: (InstallStage) -> Void = { [weak self] stage in
            also?(stage)
            if let progress { progress(stage); return }
            guard let self else { return }
            switch stage {
            case .downloading: Toast.show(String(localized: "Downloading extension…", comment: "Toast while an extension downloads from the Chrome Web Store."), symbol: "arrow.down.circle", duration: 3600, in: self)
            case .reviewing, .cancelled: Toast.hide(in: self)
            case .theme: Toast.show(ExtensionStore.InstallError.theme.message, symbol: "exclamationmark.triangle", duration: 4, in: self)
            case .adding: Toast.show(String(localized: "Adding…", comment: "Toast while an extension is being added."), symbol: "arrow.down.circle", duration: 3600, in: self)
            case .added(let name): Toast.show(String(localized: "Added \(name)", comment: "Toast after an extension is added. The name is the extension's."), symbol: "checkmark.circle", duration: 2, in: self)
            case .failed(let message, _): Toast.show(message, symbol: "exclamationmark.triangle", duration: 4, in: self)
            }
        }
        report(.downloading)
        Task { [weak self] in
            let result = await ExtensionStore.prepareInstall(id, profile: profile.id)
            guard let self else { return }
            switch result {
            case .failure(.theme):
                // A theme has nothing for Zigzag to install: the store bar says so in its line, anywhere else a toast does (#454).
                report(.theme)
            case .failure(let error):
                report(.failed(error.message, canRetry: error.canRetry))
            case .success(let prepared):
                report(.reviewing)
                let info = prepared.extensionInfo
                let content = ExtensionSheet.Content(
                    icon: info.icon(for: NSSize(width: 40, height: 40)),
                    title: info.displayName.map { String(localized: "Add \($0)?", comment: "Title of the sheet that asks before adding an extension. The name is the extension's.") }
                        ?? String(localized: "Add this extension?", comment: "Title of the sheet that asks before adding an extension that has no name."),
                    subtitle: String(localized: "Version \(prepared.version), from the Chrome Web Store", comment: "Under the title of the sheet that asks before adding an extension."),
                    heading: String(localized: "It will be able to", comment: "Heading over the list of what an extension can do, in the sheet that asks before adding it."),
                    report: prepared.report,
                    confirm: String(localized: "Add Extension", comment: "Button that adds the extension, in the sheet that asks first."),
                    cancel: String(localized: "Cancel", comment: "Button that closes a sheet without doing anything."))
                // With more than one profile, the sheet says which it's added to, and lets you choose another.
                let profiles = Library.shared.profiles
                var asked = content
                if profiles.count > 1 {
                    asked.destination = ExtensionSheet.Destination(
                        label: String(localized: "Add to", comment: "Label in the sheet that asks before adding an extension, before the choice of the profile it's added to."),
                        options: ProfileChoice.options(profiles),
                        selected: profiles.firstIndex { $0.id == profile.id } ?? 0)
                }
                var sheet: ExtensionSheet?
                sheet = ExtensionSheet.present(asked, in: self, onConfirm: {
                    let chosen = sheet.map { $0.destinationIndex }.flatMap { profiles.indices.contains($0) ? profiles[$0] : nil }
                    // The profile chosen, held while the extension goes into it so it isn't removed meanwhile. One
                    // removed while the sheet was up gets nothing: never the first profile in its place.
                    guard let profile = Profiles.shared.listed(profiles.count > 1 ? chosen?.id ?? profile.id : profile.id),
                          Profiles.shared.hold(profile.id) else {
                        ExtensionStore.discard(prepared)
                        report(.failed(String(localized: "The profile this was going to has been deleted. Nothing was added.", comment: "Toast when the profile chosen in the sheet that adds an extension was deleted before the extension went in.")))
                        return
                    }
                    report(.adding)
                    Task {
                        defer { Profiles.shared.done(profile.id) }
                        switch await ExtensionStore.finishInstall(prepared, in: profile) {
                        case .success(let name):
                            report(.added(name))
                            // After the store bar has gone, when it's up, so the two never sit on each other.
                            DispatchQueue.main.asyncAfter(deadline: .now() + (progress == nil ? 1.5 : 3.4)) { [weak controller = self] in
                                controller?.offerSearchEngine(of: id)
                                controller?.offerICloudPasswords(of: id, in: profile)
                            }
                        case .failure(let error): report(.failed(error.message, canRetry: error.canRetry))
                        }
                    }
                }, onCancel: {
                    ExtensionStore.discard(prepared)
                    report(.cancelled)
                })
            }
        }
    }


    /// An extension just added that gives a search engine ("ChatGPT search"): asked, never switched to behind your
    /// back. Not now, it stays one of the engines in Settings.
    private func offerSearchEngine(of id: String) {
        guard let provider = ExtensionSearchProvider.provider(for: id), !ExtensionSearchProvider.isChosen(id) else { return }
        Toast.show(String(localized: "\(provider.name) can be your search engine", comment: "Toast after adding an extension that gives a search engine. The name is the engine's, like ChatGPT."),
                   symbol: "magnifyingglass",
                   action: (String(localized: "Use", comment: "Button in the toast offering an extension's search engine: makes it the one Zigzag searches with."), { ExtensionSearchProvider.use(provider) }),
                   duration: 10, closes: true, in: self)
    }

    /// iCloud Passwords extension added while Zigzag still uses iCloud for passwords: ask once whether it takes over
    /// (#248), never switch silently. Also in Settings › Passwords.
    private func offerICloudPasswords(of id: String, in profile: Profile) {
        let offered = ProfileKey.iCloudPasswordsOffered.name(in: profile.id)
        guard id == ICloudPasswords.id, ICloudPasswords.isOn(in: profile),
              PasswordFiller.offersSwitch(chosen: PasswordFiller.chosen(in: profile.id),
                                          zigzagHandles: PasswordCapture.offersToSave(in: profile) || Autofill.isOn(in: profile),
                                          offered: UserDefaults.standard.bool(forKey: offered)) else { return }
        UserDefaults.standard.set(true, forKey: offered)
        Toast.show(String(localized: "Use iCloud Passwords instead of Zigzag’s?", comment: "Toast after adding Apple's iCloud Passwords extension while Zigzag itself still saves and fills passwords. iCloud Passwords is the extension's name, as Apple writes it."),
                   symbol: "key",
                   action: (String(localized: "Use", comment: "Button in the toast offering iCloud Passwords: it fills passwords instead of Zigzag."), { ICloudPasswords.use(in: profile) }),
                   duration: 10, closes: true, in: self)
    }

    /// An update that wants more access waits for this.
    func reviewExtensionUpdate(_ id: String) {
        guard #available(macOS 15.4, *) else { return }
        Task { [weak self] in
            guard let (info, report) = await ExtensionStore.pendingUpdateReport(id), let self else { return }
            let content = ExtensionSheet.Content(
                icon: info.icon(for: NSSize(width: 40, height: 40)),
                title: info.displayName.map { String(localized: "\($0) wants more access", comment: "Title of the sheet shown when an extension's update asks for more access. The name is the extension's.") }
                    ?? String(localized: "This extension wants more access", comment: "Title of the sheet shown when an update of an extension with no name asks for more access."),
                subtitle: info.version.map { String(localized: "Version \($0) is ready. Until you allow it, the current version keeps running.", comment: "Under the title of the sheet shown when an extension's update asks for more access.") }
                    ?? String(localized: "An update is ready. Until you allow it, the current version keeps running.", comment: "Under the title of the sheet shown when an extension's update asks for more access, when the update has no version."),
                heading: String(localized: "It would also be able to", comment: "Heading over the list of what an extension's update could also do."),
                report: report,
                confirm: String(localized: "Allow and Update", comment: "Button that allows an extension's update its new access."),
                cancel: String(localized: "Not Now", comment: "Button that leaves an extension's update waiting."))
            ExtensionSheet.present(content, in: self, onConfirm: { [weak self] in
                Task {
                    guard await !ExtensionStore.approvePendingUpdate(id), let self else { return }
                    let name = info.displayName ?? String(localized: "This extension", comment: "Stands in for the name of an extension that has none.")
                    Toast.show(String(localized: "Couldn’t update \(name). The current version keeps running.", comment: "Toast after Allow and Update when an extension's new version doesn't start. The placeholder is the extension's name."),
                               symbol: "exclamationmark.triangle", duration: 4, in: self)
                }
            })
        }
    }

    /// Tabs with Now Playing cards, and those the user hid.
    private var nowPlayingChoice = NowPlayingChoice()

    /// The pane enlarged over the others for a moment, if any (#160).
    private(set) var paneZoom = PaneZoom()
    /// The split's pages, shape and zoomed pane as last shown, to tell when the panes move (`showPages`).
    private var shownPaneLayout = ""
    /// A split's pages, heard for a new document in a pane you aren't in: its bar comes back (Autohide).
    private var paneTokens: [SignalToken] = []
    private var zoomEscMonitor: Any?

    /// Zooms `tab`'s pane over the rest of its split or group, or puts it back if it's the one zoomed. Zoomed, it's
    /// the pane you're in.
    func toggleZoom(_ tab: Tab) {
        guard let pair = tabManager.split(for: tab) else { return }
        endNewSplit()
        paneZoom.toggle(tab.id, in: pair.ids, places: pair.shape.regions)
        if paneZoom.isZoomed, tabManager.selectedTab !== tab { tabManager.select(tab) } else { showPages() }
        if paneZoom.isZoomed, let webView = tab.webView { window?.makeFirstResponder(webView) }
    }

    /// Puts the zoomed pane back, if one is.
    func unzoomPane() {
        guard paneZoom.isZoomed else { return }
        paneZoom.clear()
        showPages()
    }

    /// While a pane is zoomed, Esc puts it back; other keys go to the page as usual.
    private func refreshZoomEsc() {
        if paneZoom.isZoomed, zoomEscMonitor == nil {
            zoomEscMonitor = EventMonitors.add(matching: .keyDown) { [weak self] event in
                guard let self, self.zoomTakesEsc(event) else { return event }
                self.unzoomPane()
                return nil
            }
        } else if !paneZoom.isZoomed, let monitor = zoomEscMonitor {
            EventMonitors.remove(monitor)
            zoomEscMonitor = nil
        }
    }

    /// The Esc that puts an enlarged pane back. Its page filling the pane leaves that first, with the next one here.
    func zoomTakesEsc(_ event: NSEvent) -> Bool {
        paneZoom.isZoomed && event.keyCode == 53 && event.window === window
            && event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
            && !(window?.firstResponder is NSText) && !escIsForWhatsInFront && PageFullScreen.pageInFullScreen(in: self) == nil
    }

    /// The developer tools' buttons (#141), in the bar above the page of a development tab shown on its own.
    private lazy var developerBarTools: DeveloperBarTools = {
        let tools = DeveloperBarTools()
        // It says the size the page really is, which the card knows.
        root.card.onPageArea = { [weak tools, weak card = root.card] area in
            tools?.pageScale = card?.pageScale ?? 1
            tools?.pageRoom = area
        }
        tools.pageScale = root.card.pageScale
        tools.pageRoom = root.card.pageArea
        return tools
    }()

    /// Gives the page you're on its developer tools in the bar above it, or takes them away: a development tab, on
    /// its own. With the address kept in the sidebar, the bar comes for them alone.
    private func showDeveloperBarTools() {
        let tab = tabManager.selectedTab
        showPageSize()
        let shows = showsDeveloperBarTools(for: tab)
        // Never made for a window that has no use for it.
        let had = root.topBar.accessory != nil
        guard shows || had else { return }
        root.topBar.accessory = shows ? developerBarTools : nil
        developerBarTools.show(shows ? tab : nil, in: self)
        if shows != had { showTopBar() }
    }

    /// The bar above the page is there while it holds the address (Settings › Appearance) or a page's own tools.
    /// The address and the sidebar's rows are where the setting puts them either way: nothing in the sidebar moves
    /// for a bar that's there for the tools alone.
    private func showTopBar() {
        // The Whole Screen owns the bar while it lasts: Autohide stands down, and starts over after.
        let autohides = root.barHoldsAddress && BrowserRootView.addressBarPlace == .autohide && !root.isImmersive
        if autohides != root.autohidesBar { autohidePanes.removeAll(); titlebarRevealedBars.removeAll() }
        root.autohidesBar = autohides
        syncScrollReports()
        root.showsTopBar = (root.barHoldsAddress || root.topBar.accessory != nil) && !root.isTopBarCollapsed
        root.needsLayout = true
        root.layoutSubtreeIfNeeded()
        layoutTrafficLights()
        paintTopBar()
    }

    /// One pane's Autohide state: each pane's bar follows its own page (#359).
    private struct AutohidePaneState {
        var tab: ObjectIdentifier?
        var lastScrollY: CGFloat = 0
        var reported = false
        var locked = false
        var dragging = false
        var gestureActive = false
        // The first wheel event starts a burst even when its timestamp is zero.
        var lastWheelAt: TimeInterval = -.infinity
        var revealRemaining: CGFloat = 0
    }
    private var autohidePanes: [Int: AutohidePaneState] = [:]
    /// Panes whose Autohide bars were away when AppKit's full-screen title bar came down, and where each was. They
    /// return with the title bar and go away with it again unless the person brought them back (#1083).
    private var titlebarRevealedBars: [Int: CGFloat] = [:]
    /// Whether AppKit's full-screen title bar was down at the last check.
    private var fullScreenTitlebarWasShown = false
    /// The pointer monitor that brings an Autohide bar back near the window's top.
    private var autohidePointerMonitor: Any?
    /// While the sidebar is sliding: the bar stays as it is, so the lights don't have to cross it.
    private var sidebarMovingUntil = Date.distantPast
    /// Settles a bar left part way out once the scroll stops.
    private var autohideSettleWork: DispatchWorkItem?
    /// How long a scroll has to stop before the bar settles.
    static let autohideSettleDelay: TimeInterval = 0.2

    /// The pane a page is in: its place in the selected tab's group, one page with index 0.
    func paneIndex(of tab: Tab) -> Int? { shownPanes.firstIndex { $0 === tab } }

    /// Allow a short scroll back to reread a line without bringing the hidden bar back (#1059).
    static let autohideRevealDistance: CGFloat = 24

    /// A new gesture may move the bar again after one took it out.
    private func beginAutohideGesture(state: inout AutohidePaneState) {
        state.locked = false
        state.revealRemaining = Self.autohideRevealDistance
    }

    /// AppKit's phases tell a new scroll gesture from the rest of one.
    func noteScrollGesture(_ event: NSEvent, inPane index: Int) {
        // AppKit can start a gesture before this page's first scroll report. Give both the same
        // tab so the report keeps the fingers-down state until the gesture ends.
        var state = autohidePanes[index] ?? AutohidePaneState(tab: shownPage(inPane: index).map(ObjectIdentifier.init))
        if event.phase == .began {
            beginAutohideGesture(state: &state)
            state.gestureActive = true
        } else if event.phase == .mayBegin {
            // Fingers resting, as they do to stop a page still gliding: no new gesture yet, but they hold the bar (#1059).
            state.gestureActive = true
        } else if event.phase == .changed, !state.gestureActive {
            // Some devices send a change without a began; treat it as the gesture's start.
            beginAutohideGesture(state: &state)
            state.gestureActive = true
        } else if event.phase == .ended || event.phase == .cancelled {
            // The gesture is over. The lock stays until the next gesture begins.
            state.gestureActive = false
            // The pane under the pointer can change when the empty pane opens.
            if let preview = newPane {
                for pane in preview.autohide.keys { newPane?.autohide[pane]?.gestureActive = false }
            }
            settleAutohideSoon()
        } else if !event.momentumPhase.isEmpty {
            // A busy page can go quiet while AppKit still sends momentum. Wait for a pause in
            // both streams. The last momentum event may fall outside the pane.
            let offset = root.autohideOffset(at: index)
            if offset > 0 && offset < root.autohideTravel(at: index) { settleAutohideSoon() }
        } else if event.phase.isEmpty {
            // A wheel or a mouse's scroll: a new burst after a pause, one gesture while it keeps coming.
            if event.timestamp - state.lastWheelAt > 0.25 { beginAutohideGesture(state: &state) }
            state.lastWheelAt = event.timestamp
        }
        autohidePanes[index] = state
        // A scroll up with the page already at its top: no scroll is left to report, so the bar comes back here.
        if event.scrollingDeltaY > 0, state.reported, state.lastScrollY <= 0.5, root.autohidesBar, root.barHoldsAddress,
           root.autohideOffset(at: index) > 0, !autohideHeld {
            reveal(pane: index, keepingContent: false)
        }
    }

    /// End the hold without unlocking the bar. Only the next gesture can do that.
    func scrollBarDragEnded(inPane index: Int, tab: Tab) {
        guard var state = autohidePanes[index], state.tab == ObjectIdentifier(tab), state.dragging else { return }
        state.dragging = false
        autohidePanes[index] = state
        settleAutohideSoon()
    }

    /// A page's scroll report; `delta` is its own movement since the last one, when the page sends it.
    func pageScrolled(to y: CGFloat, by delta: CGFloat? = nil, trusted: Bool, editing: Bool, dragging: Bool = false, key: Bool = false,
                      inPane index: Int = 0, tab: Tab? = nil) {
        let pane = max(0, min(index, root.autohidePaneCount - 1))
        var state = autohidePanes[pane] ?? AutohidePaneState()
        // A page put into this pane since the last report starts over: its first place is its own.
        if let tab, state.tab != ObjectIdentifier(tab) {
            state = AutohidePaneState(tab: ObjectIdentifier(tab))
            root.setAutohideOffset(0, at: pane)
        }
        let delta = state.reported ? delta ?? y - state.lastScrollY : 0
        state.lastScrollY = y
        state.reported = true
        // A scroll-bar drag is one gesture from press to release, as a trackpad swipe is.
        if dragging, !state.dragging {
            state.locked = false
            state.revealRemaining = 0
        }
        state.dragging = dragging
        autohidePanes[pane] = state
        guard root.autohidesBar, root.barHoldsAddress, root.showsTopBar, !editing, trusted, !autohideHeld,
              delta < 0 || !pointerOnBar(ofPane: pane) else { return }
        // WebKit can report our own scroll compensation during a gesture with zero page movement.
        if delta != 0 { titlebarRevealedBars.removeValue(forKey: pane) }
        // A key scroll is its own gesture.
        if key { state.locked = false; state.revealRemaining = 0 }
        // Up to the very top: the bar's place, however it went.
        if y <= 0.5, delta < 0 {
            state.locked = false
            state.revealRemaining = 0
            autohidePanes[pane] = state
            // Further out than the page just came, as after the same swipe took it away: it slides in, not all at once (#1059).
            if root.autohideOffset(at: pane) > -delta { reveal(pane: pane, keepingContent: false); return }
            root.setAutohideOffset(0, at: pane)
            refreshPageHoverSoon()
            return
        }
        let was = root.autohideOffset(at: pane)
        let travel = root.autohideTravel(at: pane)
        var movement = delta
        if was < travel { state.revealRemaining = 0 }
        if movement < 0, state.revealRemaining > 0 {
            // Only the excess moves the bar. Applying the whole report here would make it jump.
            let pageOnly = min(-movement, state.revealRemaining)
            state.revealRemaining -= pageOnly
            movement += pageOnly
            autohidePanes[pane] = state
            if movement == 0 { return }
        }
        let step = AddressBarAutohide.step(offset: was, pageDelta: movement, travel: travel, locked: state.locked)
        state.locked = step.locked
        autohidePanes[pane] = state
        settleAutohideSoon()
        // The bar's travel takes that much of the scroll: the page scrolls back by it, so the content moves once.
        // Before it grows: WebKit pulls a grown page back from its end itself, and the two would add up (#1059).
        let consumed = root.pageRise(from: was, to: step.offset)
        if abs(consumed) > 0.01, let webView = tab?.webView {
            scrollBack(webView, by: -consumed)
            refreshPageHoverSoon()
        }
        root.setAutohideOffset(step.offset, at: pane)
    }

    /// The page pulled `distance` past its top, or springing back from there: with a page on its own, right under the
    /// bar, the bar and the window buttons on it go along (#1059).
    func pageBounced(by distance: CGFloat) {
        let goesAlong = root.autohidesBar && root.tiles == nil && root.barOffset == 0 && root.card.pageMeetsBand
        let bounce = goesAlong ? max(0, distance) : 0
        guard bounce != root.barBounce else { return }
        root.barBounce = bounce
        if lightsInBar { layoutTrafficLights() }
    }

    /// Moves a pane's bar when no scroll moved it: the page scrolls back by as much as it can, so what's under the
    /// pointer stays there (#645).
    private func moveBarOnItsOwn(to offset: CGFloat, inPane index: Int, animated: Bool) {
        let was = root.autohideOffset(at: index)
        let target = min(max(offset, 0), root.autohideTravel(at: index))
        guard abs(target - was) > 0.01 else { return }
        let change = root.pageRise(from: was, to: target)
        let webView = shownPage(inPane: index)?.webView
        // Up only as far as the page is from its top; down, the room the bar takes is the page's to scroll into.
        var kept = change > 0 ? min(change, max(0, autohidePanes[index]?.lastScrollY ?? 0)) : change
        if webView == nil || abs(kept) <= 0.01 { kept = 0 }
        // While the page is at its shorter, as in `pageScrolled`: coming in, only that has the room to scroll into at its end.
        if kept > 0, let webView { scrollBack(webView, by: -kept) { [weak self] in self?.refreshPageHover() } }
        if root.tiles == nil {
            root.setBarOffset(target, animated: animated, kept: kept) { [weak self] in self?.refreshPageHover() }
        } else {
            root.setAutohideOffset(target, at: index)
            refreshPageHover()
        }
        if kept < 0, let webView { scrollBack(webView, by: -kept) { [weak self] in self?.refreshPageHover() } }
    }

    /// Scrolls a page for its bar's move, which it doesn't report as a scroll of yours (`ScrollMessages`).
    private func scrollBack(_ webView: WKWebView, by distance: CGFloat, done: (@MainActor () -> Void)? = nil) {
        #if DEBUG
        debugScrollsBack.append(distance)
        #endif
        let cssPixels = distance / (webView.pageZoom * webView.magnification)
        webView.evaluateJavaScript("window.__zigzagScrollBy?.(\(Double(cssPixels)))", in: nil, in: .defaultClient) { _ in
            MainActor.assumeIsolated { done?() }
        }
    }
    #if DEBUG
    /// How far each of its moves has scrolled the page, for the tests.
    var debugScrollsBack: [CGFloat] = []
    #endif

    /// The page shown in a pane: the selected tab, or its group's page there.
    private func shownPage(inPane index: Int) -> Tab? {
        let panes = shownPanes
        return panes.indices.contains(index) ? panes[index] : nil
    }

    #if DEBUG
    /// The pointer in window coordinates for tests, which have no real pointer over their window.
    var debugPointerInWindow: NSPoint?
    var debugPointerPressed = false
    /// The moves the pages were given while a test held the pointer, and where.
    var debugPageMoves: [(page: WKWebView, at: NSPoint)] = []
    #endif

    private var pageHoverWork: DispatchWorkItem?

    /// Once the bar stops moving, the page is told where the pointer is.
    private func refreshPageHoverSoon() {
        pageHoverWork?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.refreshPageHover() } }
        pageHoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: work)
    }

    /// The pages of the tab on screen, a split's each.
    var shownPages: [WKWebView] { tabManager.selectedTab.map { tabManager.panes(of: $0) }?.compactMap(\.webView) ?? [] }

    /// WebKit hears of the pointer only when it moves: a page moved under a still pointer gets a move where it is,
    /// so its hover, the cursor and the link address follow at once (#645).
    func refreshPageHover() {
        guard let window else { return }
        var point = window.mouseLocationOutsideOfEventStream
        var front = window.isVisible && window.isKeyWindow && NSApp.isActive
        var pressed = NSEvent.pressedMouseButtons != 0
        #if DEBUG
        if let debugPointerInWindow {
            point = debugPointerInWindow
            front = true
            pressed = debugPointerPressed
        }
        #endif
        guard front, !pressed, let frameView = window.contentView?.superview,
              let hit = frameView.hitTest(frameView.convert(point, from: nil)) else { return }
        let pages = tabManager.selectedTab.map { tabManager.panes(of: $0) } ?? []
        guard let webView = pages.compactMap(\.webView).first(where: { hit === $0 || hit.isDescendant(of: $0) }),
              webView.visibleRect.contains(webView.convert(point, from: nil)),
              let event = NSEvent.mouseEvent(with: .mouseMoved, location: point, modifierFlags: NSEvent.modifierFlags,
                                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                             context: nil, eventNumber: 0, clickCount: 0, pressure: 0) else { return }
        // As the window server delivers a move: to each of the page's tracking areas that asks for moves.
        let moved = #selector(NSResponder.mouseMoved(with:))
        for area in webView.trackingAreas where area.options.contains(.mouseMoved) {
            guard let owner = area.owner as? NSObject, owner.responds(to: moved) else { continue }
            owner.perform(moved, with: event)
            #if DEBUG
            if debugPointerInWindow != nil { debugPageMoves.append((webView, point)) }
            #endif
        }
    }

    private func settleAutohideSoon() {
        autohideSettleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.settleAutohide() } }
        autohideSettleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.autohideSettleDelay, execute: work)
    }

    /// A bar left part way out slides to the nearer end, or all the way in under the pointer, unless a finger or the
    /// scroll bar still has it.
    func settleAutohide() {
        guard root.autohidesBar, root.barHoldsAddress, !autohideHeld else { return }
        for index in 0..<root.autohidePaneCount {
            let state = autohidePanes[index]
            let offset = root.autohideOffset(at: index), travel = root.autohideTravel(at: index)
            guard state?.gestureActive != true, state?.dragging != true, offset > 0.01, offset < travel - 0.01 else { continue }
            let end = pointerOnBar(ofPane: index) ? 0 : Self.settledOffset(offset, travel: travel)
            moveBarOnItsOwn(to: end, inPane: index, animated: true)
        }
    }

    /// The nearer end for a bar part way out.
    nonisolated static func settledOffset(_ offset: CGFloat, travel: CGFloat) -> CGFloat { offset >= travel / 2 ? travel : 0 }

    /// A new page starts at its top, with the bar there (#359).
    private func resetAutohide(animated: Bool) {
        autohidePanes.removeAll()
        titlebarRevealedBars.removeAll()
        pageBounced(by: 0)
        root.setBarPutAway(false, animated: animated)
        syncScrollReports()
    }

    /// One page starts over; only its own pane's bar comes back.
    private func resetAutohide(of tab: Tab, animated: Bool) {
        // Esc restores the old layout, but a document that arrived meanwhile starts with its bar down.
        if let preview = newPane {
            let original = preview.before?.ids ?? [tab.id]
            if let index = original.firstIndex(of: tab.id), preview.barsOut.indices.contains(index) {
                newPane?.barsOut[index] = 0
                newPane?.autohide[index] = nil
            }
            // A full group temporarily leaves only the selected page beside the empty pane.
            if paneIndex(of: tab) == nil { return }
        }
        guard root.tiles != nil, let pane = paneIndex(of: tab) else { resetAutohide(animated: animated); return }
        autohidePanes[pane] = nil
        titlebarRevealedBars.removeValue(forKey: pane)
        root.setAutohideOffset(0, at: pane)
        syncScrollReports()
    }

    /// The pages that send scroll reports: the shown panes', and only while Autohide is on.
    private let scrollReporters = NSHashTable<WKWebView>.weakObjects()

    /// Turns the page script's reports on for the shown panes with Autohide on, off everywhere else.
    func syncScrollReports() {
        let wanted: [WKWebView] = root.autohidesBar ? tabsOnScreen.compactMap(\.webView) : []
        for webView in scrollReporters.allObjects where !wanted.contains(webView) {
            ScrollMessages.setReporting(false, in: webView)
            scrollReporters.remove(webView)
        }
        // Sent again each time: a new document starts with reports off.
        for webView in wanted {
            ScrollMessages.setReporting(true, in: webView)
            scrollReporters.add(webView)
        }
    }

    #if DEBUG
    var debugScrollReporters: [WKWebView] { scrollReporters.allObjects }
    #endif

    /// What holds every bar where it is: a sheet or command bar, or the sidebar out or sliding.
    private var autohideHeld: Bool {
        root.isSidebarFloatingVisible || isSidebarSliding() || window?.attachedSheet != nil || commandBar.isVisible
    }

    /// The pointer is on what shows of a pane's bar: it may come in under it, not go.
    private func pointerOnBar(ofPane index: Int) -> Bool {
        guard root.autohideOffset(at: index) < root.autohideTravel(at: index) - 0.5, let window else { return false }
        var point = window.mouseLocationOutsideOfEventStream
        #if DEBUG
        if let debugPointerInWindow { point = debugPointerInWindow }
        #endif
        return root.autohideBarContains(root.convert(point, from: nil), at: index)
    }

    private func isSidebarSliding() -> Bool { Date() < sidebarMovingUntil }

    private func autohidePointerMoved(_ event: NSEvent) {
        guard event.window === window else { return }
        pointerMoved(to: root.convert(event.locationInWindow, from: nil))
    }

    private var fullScreenBarDwell: Task<Void, Never>?

    /// Let the pointer cross the band on its way to the menu without opening a second bar.
    func pointerMoved(to point: NSPoint) {
        if BrowserRootView.topBarCollapsed, window?.isKeyWindow == true { root.updateTopBarPeek(at: point) }
        guard canRevealBar(at: point) else {
            fullScreenBarDwell?.cancel()
            fullScreenBarDwell = nil
            return
        }
        guard root.isInFullScreen else { revealAutohide(); return }
        guard fullScreenBarDwell == nil else { return }
        fullScreenBarDwell = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
            guard let self else { return }
            fullScreenBarDwell = nil
            guard let window, window.isKeyWindow, root.isInFullScreen, !autohideHeld,
                  NSEvent.pressedMouseButtons == 0,
                  canRevealBar(at: root.convert(window.mouseLocationOutsideOfEventStream, from: nil)) else { return }
            revealAutohide()
        }
    }

    private func canRevealBar(at point: NSPoint) -> Bool {
        guard root.autohidesBar, root.barHoldsAddress, root.showsTopBar else { return false }
        if root.isInFullScreen {
            guard !fullScreenTitlebarWasShown, !desk.isVisible, !root.isImmersive,
                  Self.inFullScreenRevealBand(point, bar: root.topBarFrame) else { return false }
        } else if point.y > Tokens.Space.x2 { return false }
        return (0..<root.autohidePaneCount).contains { root.autohideOffset(at: $0) > 0 }
    }

    static func inFullScreenRevealBand(_ point: NSPoint, bar: NSRect) -> Bool {
        let edge = max(Tokens.Space.x8, bar.maxY)
        return point.x >= bar.minX && point.x < bar.maxX && point.y >= edge && point.y < edge + Tokens.Space.x2
    }

    /// A finger where the bar went brings it back, with no pointer on a touch display to reach the top.
    private func fingerLanded(where point: NSPoint) -> Bool {
        guard root.autohidesBar, root.barHoldsAddress, root.isWhereBarWent(point) else { return false }
        revealAutohide()
        return true
    }

    /// The bar back in every pane that put its own away, so reaching for one doesn't leave another out of sight.
    func revealAutohide() {
        for index in 0..<root.autohidePaneCount { reveal(pane: index) }
    }

    /// One pane's bar back, sliding in for one page, free to go again with the next scroll down. A scroll up that
    /// brings it moves the content with it; anything else keeps the content where it is.
    private func reveal(pane index: Int, keepingContent: Bool = true, forTitlebar: Bool = false) {
        if !forTitlebar { titlebarRevealedBars.removeValue(forKey: index) }
        autohidePanes[index]?.locked = false
        if keepingContent {
            moveBarOnItsOwn(to: 0, inPane: index, animated: true)
        } else if root.tiles == nil {
            root.setBarOffset(0, animated: true) { [weak self] in self?.refreshPageHover() }
        } else {
            root.setAutohideOffset(0, at: index)
            refreshPageHoverSoon()
        }
    }

    /// Gives the page you're on the size chosen for it with the developer tools, or its room back. A page's own
    /// size is for a page shown on its own: a split's panes share the window as they are.
    private func showPageSize() {
        let tab = tabManager.selectedTab
        let size = shownSplit == nil ? tab?.developerInEffect.size : nil
        // Dragging a grip beside the page gives it that size, as choosing one does.
        if size != nil, root.card.onResizePage == nil { root.card.onResizePage = { [weak self] size in self?.setPageSize(size) } }
        guard root.card.pageSize != size else { return }
        root.card.pageSize = size
        paintTopBar()
    }

    /// Whether a tab has the tools in the bar above its page: Site Controls shows them where it doesn’t.
    func showsDeveloperBarTools(for tab: Tab?) -> Bool {
        DeveloperBarTools.shows(isDevelopment: tab?.isDevelopment == true, showsInBar: DeveloperTools.showsInBar,
                             inSplit: newPane != nil || tab.flatMap { tabManager.split(for: $0) } != nil)
    }

    /// A bar that comes or goes with the tab is laid out after the leaving pages are off and before the new ones are sized.
    private func settleBarBeforePages() {
        let tab = tabManager.selectedTab
        guard showsDeveloperBarTools(for: tab) != (root.topBar.accessory != nil) else { return }
        let staying = Set((tab.map { tabManager.panes(of: $0) } ?? []).compactMap { $0.webView.map(ObjectIdentifier.init) })
        for card in root.paneCards {
            if let page = card.webView, !staying.contains(ObjectIdentifier(page)) { card.show(nil) }
        }
        showDeveloperBarTools()
    }

    // MARK: New Split View's empty pane (#1055)

    /// The pane the next page goes in, there while New Split View's bar is open. It's only on screen: no tab, nothing
    /// in the list, in undo or in what's saved.
    private struct NewPane {
        /// The page it opened beside.
        weak var tab: Tab?
        let id: UUID
        /// The split with `id` in the empty pane's place, as last shown.
        var split: TabManager.SplitPair
        /// The split there was, and how far out Autohide had its bars.
        let before: TabManager.SplitPair?
        var barsOut: [CGFloat]
        var autohide: [Int: AutohidePaneState]
        /// The keyboard was in a Mini docked over the page.
        let miniHadKeys: Bool
    }
    private var newPane: NewPane?
    /// The picked page is opening: the panes stay as they are until it's there.
    private var isFillingNewPane = false

    /// The split on screen, New Split View's empty pane in it.
    private var shownSplit: TabManager.SplitPair? {
        newPane?.split ?? tabManager.selectedTab.flatMap { tabManager.split(for: $0) }
    }

    /// The page in each pane on screen, in order; nil for the empty one.
    private var shownPanes: [Tab?] {
        if let newPane { return newPane.split.ids.map { tabManager.tab(with: $0) } }
        return tabManager.selectedTab.map { tabManager.panes(of: $0) } ?? []
    }

    /// The tabs whose pages are on screen, in order.
    var tabsOnScreen: [Tab] { shownPanes.compactMap { $0 } }

    var commandBarPane: NSRect? {
        guard let newPane, let index = newPane.split.ids.firstIndex(of: newPane.id) else { return nil }
        let frames = root.tileFrames
        return frames.indices.contains(index) ? frames[index] : nil
    }

    func commandBarSplits(beside tab: Tab?) {
        guard !isFillingNewPane else { return }
        guard let tab else { closeNewPane(); return }
        guard newPane?.tab !== tab, tabManager.takesNewSplit(tab) else { return }
        let id = UUID(), mini = inPageMini.record?.controller.window
        let opened = NewPane(tab: tab, id: id, split: tabManager.newSplit(beside: tab, holding: id), before: tabManager.split(for: tab),
                             barsOut: root.autohidesBar ? (0..<root.autohidePaneCount).map { root.autohideOffset(at: $0) } : [], autohide: autohidePanes,
                             miniHadKeys: mini?.isKeyWindow == true)
        // A docked Mini steps aside for the pane (`coversInPageMini`): the bar is in this window.
        if opened.miniHadKeys { window?.makeKey() }
        changePanes { newPane = opened }
    }

    private func closeNewPane() {
        guard let closed = newPane else { return }
        // Another tab is on its way in, or the window is going: nothing to put back.
        guard !windowClosed, let tab = tabManager.selectedTab, tab === shownTab else { newPane = nil; return }
        let restoreBars = root.autohidesBar && !closed.barsOut.isEmpty && tabManager.split(for: tab) == closed.before
        changePanes(barsOut: restoreBars ? closed.barsOut : []) { newPane = nil }
        if restoreBars {
            autohidePanes = closed.autohide
            // The command bar interrupted any scroll-bar drag and may have held off a pending settle.
            for pane in closed.autohide.keys { autohidePanes[pane]?.dragging = false }
            if closed.barsOut.indices.contains(where: { closed.barsOut[$0] > 0 && closed.barsOut[$0] < root.autohideTravel(at: $0) }) {
                settleAutohideSoon()
            }
        }
        if closed.miniHadKeys, window?.isKeyWindow == true { inPageMini.record?.controller.window?.makeKey() }
    }

    /// Runs `open`, which puts the picked page beside the one New Split View opened beside: it comes into the empty
    /// pane, and nothing else moves. If none came, the panes close up.
    func fillNewPane(_ open: () -> Void) {
        guard newPane != nil else { open(); return }
        isFillingNewPane = true
        open()
        isFillingNewPane = false
        changePanes { newPane = nil }
    }

    /// New Split View's bar closes, and its empty pane with it.
    func endNewSplit() {
        if commandBar.isVisible, commandBar.mode == .split { commandBar.dismiss(restoringFocus: false) }
    }

    /// Shows the panes as `change` leaves them. A page that goes off the screen for it is left as going to another tab
    /// leaves one, and comes back the same way.
    private func changePanes(barsOut: [CGFloat] = [], _ change: () -> Void) {
        let before = tabsOnScreen
        change()
        let after = tabsOnScreen
        if !isUnattended, before.map(\.id) != after.map(\.id) { miniPlayer.switched(from: before, to: after) }
        showPages(barsOut: barsOut)
        paintTopBar()
        root.layoutSubtreeIfNeeded()
        // Under the page's strip, there or gone now.
        findBar.reposition()
    }

    /// Puts the selected tab in the page card, or the pages of its split or tile group side by side, each in a card.
    /// `barsOut`: Autohide's bars, for a layout put back (`BrowserRootView.setTiles`).
    private func showPages(barsOut: [CGFloat] = []) {
        guard !isFillingNewPane else { return }
        if let pane = newPane, let tab = pane.tab { newPane?.split = tabManager.newSplit(beside: tab, holding: pane.id) }
        // Before the page goes on its card, so it never takes the size of the page that was there.
        showPageSize()
        defer { showDeveloperBarTools() }
        settleBarBeforePages()
        // A link address belongs to the page it was pointed at in: a different page, a different space, it goes.
        linkStatus.show(nil, in: root.cardFrame)
        // Its page was on this card and another window has taken it (#162): Reader closes, not left behind Show Here.
        if let readerTab, readerCard?.shownElsewhere == nil, tabManager.isShownElsewhere(readerTab) { closeReader() }
        let tab = tabManager.selectedTab
        let pair = shownSplit
        let pages: [Tab?] = pair?.ids.map { tabManager.tab(with: $0) } ?? []
        // Every pane has its page, but for the empty one.
        let isWhole = pair?.ids.enumerated().allSatisfy { pages[$0] != nil || $1 == newPane?.id } == true
        let empty = isWhole ? newPane.flatMap { pair?.ids.firstIndex(of: $0.id) } : nil
        let cards = root.paneCards
        root.emptyPane = empty
        // The zoom lasts while its group is on screen as it was; anything else (a swap, a move, another layout) puts
        // the pane back.
        // Going to another pane of it (a click on its part of the row) puts the zoomed one back too.
        if paneZoom.isZoomed, paneZoom.tabID != tab?.id { paneZoom.clear() }
        // New Split View's empty pane only holds the zoom back.
        let zoomed = empty == nil ? paneZoom.index(in: isWhole ? pair?.ids : nil, places: pair?.shape.regions) : nil
        // Site Controls opened from a pane's strip sits under it: when the panes move (the split parts, a pane goes,
        // swaps or zooms), it would be left over nothing.
        let layout = isWhole ? "\(pair?.ids ?? []) \(String(describing: pair?.shape)) \(zoomed ?? -1)" : ""
        if layout != shownPaneLayout {
            shownPaneLayout = layout
            autohidePanes.removeAll()
            // A pane index can now belong to a different page, even if the split has the same shape.
            titlebarRevealedBars.removeAll()
            syncScrollReports()
            // Watch every real page, including ones temporarily out of sight during New Split View.
            let watched: [Tab] = layout.isEmpty ? [] : tab.map { tabManager.panes(of: $0) } ?? []
            paneTokens = watched.map { page in
                page.changed.observe { [weak self, weak page] change in
                    // The page you're in has its own watch (`selectedTabChanged`).
                    guard change == .document, let self, let page, page !== self.shownTab else { return }
                    self.resetAutohide(of: page, animated: false)
                }
            }
            if SitePanel.isOpen(in: window), SitePanel.shown?.isFromPane == true { SitePanel.closeCurrent() }
        }
        defer {
            refreshZoomEsc()
            if sidebar.list.zoomedTabID != paneZoom.tabID {
                sidebar.list.zoomedTabID = paneZoom.tabID
                updateNowPlaying()
            }
            // An AI app's strip belongs to the page in each pane.
            AgentControl.shared.refresh(self)
        }
        if let tab, let pair, isWhole {
            root.setTiles(pair.shape, animated: true, barsOut: barsOut)
            root.setZoomedPane(zoomed, animated: true)
            root.isEmpty = false
            let first = pages[0] ?? tab
            for (i, card) in cards.enumerated() {
                guard pages.indices.contains(i), let page = pages[i] else {
                    clear(card)
                    if i == empty { card.isEmptyPane = true }
                    continue
                }
                card.isEmptyPane = false
                card.header.resetLayout.onClick = { [weak self] _ in self?.resetTileLayout(nil) }
                card.header.orientation.onClick = { [weak self] _ in self?.toggleSplitOrientationWithUndo(first) }
                card.header.swap.onClick = { [weak self] _ in self?.swapSplitWithUndo(first) }
                // A page another sharing window shows stays there; the card says so (#162).
                if tabManager.mayShow(page) {
                    card.show(pageView(of: page))
                } else {
                    card.showElsewhere(page) { [weak self] in self?.showHere(page) }
                }
                // Any page may have crashed while out of sight (a space switch brings it back, not only selecting it).
                page.reloadIfItStopped()
                card.isFocusedPane = page === tab
                card.isUnfocusedPane = page !== tab
                card.showsHeader = true
                // Settings can have the strips away until the pointer comes to a page's top (#659); one in use stays.
                card.stripFloats = !PaneStrips.shown
                card.holdsStrip = { [weak self, weak card] in
                    guard let self, let card else { return false }
                    return self.commandBar.editingAnchor?.isDescendant(of: card.header) == true
                        || (SitePanel.isOpen(in: self.window) && SitePanel.shown?.isAnchored(in: card.header) == true)
                }
                // Each pane's header, line and address are its own page's, whichever of them you're in.
                card.header.dress(for: page, in: pair.shape, vertical: pair.vertical, zoomed: i == zoomed)
                card.showLoading(of: page)
                // A split of two ends showing the other page; a tile group's pages part, this one shown.
                let keep = pair.isGroup ? page : pages[i == 0 ? 1 : 0] ?? page
                card.header.close.onClick = { [weak self] _ in self?.unsplitWithUndo(page, keep: keep) }
                card.header.closeTab.onClick = { [weak self] _ in self?.closeWithUndo(page) }
                card.header.zoom.onClick = { [weak self] _ in self?.toggleZoom(page) }
                // Pressed and dragged, the strip carries its pane somewhere else (#160).
                card.header.onDrag = { [weak self] tab, press, moved in self?.dragPane(tab, press: press, moved: moved) ?? false }
                card.header.onEditAddress = { [weak self, weak card] tab in
                    guard let self, let card else { return }
                    self.editAddress(of: tab, from: card.header.address)
                }
                card.header.onSiteControls = { [weak self] tab, anchor in self?.showSiteControls(for: tab, from: anchor) }
            }
        } else {
            root.setZoomedPane(nil, animated: false)
            root.setTiles(nil, animated: true, barsOut: barsOut)
            root.isEmpty = tab == nil
            if let tab, !tabManager.mayShow(tab) {
                root.card.showElsewhere(tab) { [weak self] in self?.showHere(tab) }
            } else {
                root.card.showElsewhere(nil)
                root.card.show(tab.flatMap(pageView))
            }
            tab?.reloadIfItStopped()
            root.card.showLoading(of: tab)
            root.card.isFocusedPane = false
            root.card.isUnfocusedPane = false
            root.card.showsHeader = false
            root.card.stripFloats = false
            cards.dropFirst().forEach(clear)
        }
        func clear(_ card: PageCardView) {
            card.showElsewhere(nil)
            card.show(nil)
            card.showLoading(of: nil)
            card.header.show(nil)
            card.isFocusedPane = false
            card.isUnfocusedPane = false
            card.showsHeader = false
            card.stripFloats = false
        }
        placeReader()
        updatePageFullScreenForLayout()
    }

    /// Show Here (#162): moves the loaded page into this window; the other shows a placeholder.
    func showHere(_ tab: Tab) {
        guard !tab.isClosed, tabManager.tab(with: tab.id) === tab else { return }
        tabManager.select(tab)
        if let webView = tab.webView, window?.isKeyWindow == true { window?.makeFirstResponder(webView) }
    }

    // MARK: Downloads with the sidebar hidden

    /// With the sidebar hidden, its Downloads button stands in on its own, in the same bottom-left corner: a download
    /// flies into it and the panel opens above it, exactly as with the sidebar out. It goes once the panel closes.
    private(set) lazy var floatingDownloads: FloatingPanelView = {
        // A round glass button, the button filling it so its hover is the same circle.
        let chip = FloatingPanelView()
        chip.radius = Tokens.Metric.floatingButton / 2
        let button = IconButton(symbol: "arrow.down.circle", size: Tokens.Metric.floatingButton, symbolSize: Tokens.Symbol.glyph, toolTip: String(localized: "Downloads", comment: "Tooltip of the floating downloads button, shown while the sidebar is hidden."))
        button.onClick = { [weak self] _ in self?.showDownloads(nil) }
        chip.addSubview(button)
        chip.onLayout = { [weak chip, weak button] in
            guard let chip, let button else { return }
            button.frame = chip.bounds
            button.radius = chip.bounds.height / 2
        }
        return chip
    }()

    var floatingDownloadsButton: NSView { floatingDownloads.subviews.first ?? floatingDownloads }

    /// Shows the stand-in Downloads button where the sidebar's would be, if the sidebar is hidden.
    func showFloatingDownloads() {
        guard !(root.chromeSidebarShown || root.isSidebarFloatingVisible) else { return }
        let side = Tokens.Metric.floatingButton
        let inset = Tokens.Metric.sidebarPadding
        // In the sidebar's bottom corner, the left or the right one.
        let x = root.sidebarOnRight ? root.overlay.bounds.width - side - inset : inset
        floatingDownloads.frame = NSRect(x: x, y: root.overlay.bounds.height - side - inset, width: side, height: side)
        // With its shortcut, as the sidebar's Downloads button says it.
        (floatingDownloadsButton as? IconButton)?.toolTip = Shortcuts.tooltip(String(localized: "Downloads", comment: "Tooltip of the floating downloads button, shown while the sidebar is hidden."),
                                                                             for: #selector(showDownloads(_:)))
        guard floatingDownloads.superview == nil || floatingDownloads.dismissing else { return }
        // Wanted again on its way out, it turns round.
        if floatingDownloads.superview == nil { root.overlay.addSubview(floatingDownloads) }
        floatingDownloads.growsFrom = CGPoint(x: 0.5, y: 0.5)
        floatingDownloads.present(arrival: .pop)
        placeFloatingUpdate()
    }

    /// The panel closed, or the sidebar came back: the stand-in steps away.
    func hideFloatingDownloads() {
        guard floatingDownloads.superview != nil, !floatingDownloads.dismissing, !DownloadsPanel.isOpen(in: window) else { return }
        // A file on its way lands on it, and its landing opens the panel or sends the button off.
        let sidebarShown = root.chromeSidebarShown || root.isSidebarFloatingVisible
        guard sidebarShown || (flyingDownloads.isEmpty && flyingHandoffs.isEmpty) else { return }
        floatingDownloads.dismiss()
        placeFloatingUpdate()
    }

    // MARK: The update card with the sidebar hidden

    /// With the sidebar hidden, the update card floats in the sidebar's corner on a small panel, for a requested update
    /// and once when one is ready (`Updater.cardFloats`). Closed by its button or Restart, and for good once the
    /// sidebar returns.
    private lazy var floatingUpdate: (panel: FloatingPanelView, card: UpdateCard) = {
        let panel = FloatingPanelView()
        let card = UpdateCard()
        card.isFloating = true
        card.onRestart = { Updater.shared.restartToUpdate() }
        card.onHide = { Updater.shared.dismissCard() }
        card.onUpdate = { Updater.shared.getUpdate() }
        card.onSkip = { Updater.shared.skipOffered() }
        panel.addSubview(card)
        panel.onLayout = { [weak panel, weak card] in
            guard let panel, let card else { return }
            card.frame = panel.bounds
            // Concentric with the panel it fills.
            card.layer?.cornerRadius = panel.radius
        }
        return (panel, card)
    }()

    /// Shows, moves or hides the floating update card for the current state.
    func placeFloatingUpdate(hiding: Bool = false) {
        let updater = Updater.shared
        let (panel, card) = floatingUpdate
        guard let state = updater.cardState, updater.cardFloats, !root.showsWholeSidebar, !root.isSidebarFloatingVisible else {
            guard panel.superview != nil, !panel.dismissing else { return }
            panel.growsFrom = CGPoint(x: 0.5, y: 0.5)
            panel.dismiss(instantly: hiding && Tokens.Motion.isFromKey)
            return
        }
        card.show(state)
        // Same width and insets as in the sidebar, above the stand-in Downloads button if shown.
        let pad = Tokens.Metric.sidebarPadding
        let width = root.sidebarWidth - Tokens.Sidebar.edge * 2
        let height = UpdateCard.height(for: state)
        var bottom = root.overlay.bounds.height - pad
        if floatingDownloads.superview != nil, !floatingDownloads.dismissing { bottom = floatingDownloads.frame.minY - Tokens.Space.x2 }
        // Beside the folded column (#737), on the page.
        let column = root.isFolded ? root.dockedWidth : 0
        let x = root.sidebarOnRight ? root.overlay.bounds.width - column - width - pad : column + pad
        let frame = NSRect(x: x, y: bottom - height, width: width, height: height)
        let isNew = panel.superview == nil || panel.dismissing
        if panel.superview == nil { root.overlay.addSubview(panel) }
        if isNew {
            panel.frame = frame
            panel.growsFrom = CGPoint(x: 0.5, y: 0.5)
            panel.present(arrival: .pop)
        } else if panel.frame != frame {
            Tokens.Motion.animate(Tokens.Motion.snappy, moves: true) { panel.animator().frame = frame }
        }
    }

    /// The bar above the page in the shown page's color (`Tab.pageColor`). None over what covers the page (a PDF,
    /// Settings, Reader), which has a color of its own: the bar is the plain one then.
    private func paintTopBar() {
        Freezes.mark("top bar color")
        let covered = reader != nil && readerCard === root.card
        // The card's own word on its page's color: a page at a size of its own stands on plain ground, bar included.
        root.paintTopBar(covered ? nil : root.card.pageColor)
    }

    /// Where popovers that belong to the address bar (extension popups) open from: the address bar while the sidebar
    /// shows, or the top left of the page while it's hidden, so they never open off screen.
    var addressAnchor: (view: NSView, rect: NSRect) {
        // In split view the panes' strips stand in for the bar's address: from the address of the pane you're in.
        if root.stripsInBar {
            let address = focusedPaneAddress
            if !address.isHidden { return (address, address.bounds) }
            let pane = focusedPaneFrame
            return (root.overlay, NSRect(x: pane.minX + Tokens.Space.x3, y: pane.minY + Tokens.Space.x2, width: 1, height: 1))
        }
        // Above the page, from the address's end, where the Site Controls and the extensions are. A bar there for a
        // page's own tools alone has no address.
        if root.chromeBarShown, root.barHoldsAddress {
            let button = sidebar.address.siteControlsButton
            return (button, button.bounds)
        }
        if root.showsWholeSidebar || root.isSidebarFloatingVisible { return (sidebar.address, sidebar.address.bounds) }
        let card = root.cardFrame
        return (root.overlay, NSRect(x: card.minX + Tokens.Space.x3, y: card.minY + Tokens.Space.x2, width: 1, height: 1))
    }

    /// Where a popup opens from: under its pinned button when it was opened from one still showing, under the
    /// overflow button for a pin behind it, otherwise `addressAnchor`. `id` nil for any other popup.
    func popupAnchor(forPin id: String?) -> (view: NSView, rect: NSRect) {
        let address = sidebar.address
        let shows = root.barHoldsAddress ? root.chromeBarShown && !root.stripsInBar : root.showsWholeSidebar || root.isSidebarFloatingVisible
        guard let id, shows else { return addressAnchor }
        if address.visiblePinIDs.contains(id), let button = address.pinButton(for: id) { return (address, button.frame) }
        if address.hiddenPinIDs.contains(id), !address.overflowButton.isHidden { return (address, address.overflowButton.frame) }
        return addressAnchor
    }

    // AppKit still sends tracking events to rows behind an extension popover.
    // Suppress previews from the start of presentation, before occlusion state catches up.
    var blocksSidebarHover: Bool {
        if hasFloatingPanel { return true }
        guard #available(macOS 15.4, *) else { return false }
        return ExtensionCenter.isPopupShown(in: window)
    }

    private var popupHoldsSidebar: Bool {
        guard #available(macOS 15.4, *) else { return false }
        return ExtensionCenter.holdsSidebar(in: window)
    }

    /// The address in the strip of the split pane you're in.
    var focusedPaneAddress: NSView { (root.paneCards.first { $0.isFocusedPane } ?? root.card).header.address }

    /// The page you're working in: the whole page area, or in split view the focused pane.
    var focusedPaneFrame: NSRect {
        guard let tab = tabManager.selectedTab, let pair = shownSplit, root.tiles != nil,
              let index = pair.ids.firstIndex(of: tab.id) else { return root.cardFrame }
        let frames = root.tileFrames
        return frames.indices.contains(index) ? frames[index] : frames[0]
    }

    /// A split pane's address clicked: that pane becomes the one you're in, and its address opens for editing right
    /// over the pill, as the sidebar's does for the page you're in.
    func editAddress(of tab: Tab, from anchor: NSView) {
        if tabManager.selectedTab !== tab { tabManager.select(tab) }
        commandBar.show(mode: .editCurrent, anchor: anchor)
    }

    /// Site Controls from a split pane's strip: that pane becomes the one you're in, and the panel is about its page,
    /// under its address (#160).
    func showSiteControls(for tab: Tab, from anchor: NSView) {
        if SitePanel.isOpen(in: window), SitePanel.shown?.describes(tab) == false { SitePanel.closeCurrent() }
        guard let page = tabManager.siteControlsTab(from: tab), page === tab else { return }
        SitePanel.toggle(in: self, from: anchor, tab: page)
    }

    /// Site Controls from a notice about `tab`: a panel already open makes way, and in a split its pane becomes the one
    /// you're in, as from its own strip.
    func showSiteControls(about tab: Tab) {
        if SitePanel.isOpen(in: window) { SitePanel.closeCurrent() }
        guard tabManager.siteControlsTab(from: tab) === tab else { return }
        showSiteControls(nil)
    }

    /// In split view, clicking a pane makes its tab the one you're working in.
    func focusPane(at windowPoint: NSPoint) {
        guard let tab = tabManager.selectedTab, let pair = shownSplit else { return }
        // A pane zoomed over the rest is the one you're in; a click beside it puts it back (the scrim's).
        guard !paneZoom.isZoomed else { return }
        // A pane's strip up in the bar above the page is that pane's too.
        let panes = root.tileTargets
        let point = root.convert(windowPoint, from: nil)
        // Clicks on what floats over the page (find, the command bar, a prompt) are for it, not the pane below.
        if let base = root.overlay.superview, root.overlay.hitTest(base.convert(windowPoint, from: nil)) != nil { return }
        // Nor are those on the sidebar out over a page, or on the line between two, which reaches a little into both.
        let hit = root.hitTest(root.superview.map { $0.convert(windowPoint, from: nil) } ?? windowPoint)
        if hit is ResizeHandle || Self.isInSidebar(hit, root.sidebarContainer) { return }
        guard let clickedID = Self.pane(at: point, frames: panes, ids: pair.ids, current: tab.id),
              let clicked = tabManager.tab(with: clickedID) else { return }
        tabManager.select(clicked)
    }

    /// The pane at a point of the page, when it isn't the one you're in already: the one to go to. Nil between panes,
    /// outside them, or on the pane you're in.
    nonisolated static func pane(at point: NSPoint, frames: [NSRect], ids: [UUID], current: UUID) -> UUID? {
        guard let index = frames.firstIndex(where: { $0.contains(point) }), ids.indices.contains(index) else { return nil }
        return ids[index] == current ? nil : ids[index]
    }

    /// The pages you can see: the one you're in and those beside it in its split, or only the enlarged one.
    var tabsInView: [Tab] {
        guard let selected = tabManager.selectedTab else { return [] }
        return paneZoom.isZoomed ? [selected] : tabManager.panes(of: selected)
    }

    /// A card per tab playing audio (or paused from its card) that isn't on screen, unless hidden for that media
    /// (`NowPlayingChoice`). `hiding`: the tab whose card was just hidden.
    private func updateNowPlaying(hiding: UUID? = nil) {
        let inView = Set(tabsInView.map(\.id))
        // With shared tabs (#162), only this window's tabs; a tab shown elsewhere has its card there.
        let tabs = tabManager.recentTabs.filter { holds($0) && !tabManager.isShownElsewhere($0) }
        let candidates = tabs.map {
            NowPlayingChoice.Candidate(id: $0.id, page: NowPlayingChoice.page(of: $0.url),
                                       sounding: NowPlayingChoice.isSounding(playing: $0.soundsForNowPlaying, pausedFromCard: $0.isPlaybackPaused, inMiniPlayer: miniPlayer.holds($0)),
                                       isInView: inView.contains($0.id))
        }
        let byID = Dictionary(tabs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // The docked video's card always shows, with its dock button; the edge's sidebar has no dock.
        let docked = miniPlayer.dockedTab
        let shown = nowPlayingChoice.pick(from: candidates, keeping: docked?.id).compactMap { byID[$0] }
        let dock = shown.first { miniPlayer.holds($0) }.flatMap { tab in miniPlayer.dockControl(for: tab).map { (tab: tab, control: $0) } }
        // A video playing in another row's page that the card isn't showing: Show Video.
        let showable = Set(shown.filter { !miniPlayer.holds($0) && miniPlayer.dockControl(for: $0) == .show }.map(\.id))
        bothSidebars { side in
            side.setNowPlaying(shown.map { (tab: $0, paused: isPausedForNowPlaying($0)) }, dock: side === sidebar ? dock : nil,
                               showable: showable, showDocks: miniPlayer.showDocks, hiding: hiding)
        }
    }

    /// Paused from its card, or a video stopped in the mini player.
    private func isPausedForNowPlaying(_ tab: Tab) -> Bool {
        let playing = NowPlayingChoice.isPlaying(sound: tab.isPlayingAudio, miniPlayerVideo: miniPlayer.holds(tab) ? miniPlayer.isPlaying(tab) : nil)
        return NowPlayingChoice.isPaused(playing: playing, pausedFromCard: tab.isPlaybackPaused, inMiniPlayer: miniPlayer.holds(tab))
    }

    /// The mini player took or released a video; Now Playing keeps the card while it holds one.
    func miniPlayerChanged() { updateNowPlaying() }

    /// The mini player released a tab still on screen (taken when Zigzag went to the background); its card takes the
    /// page back.
    func miniPlayerGaveBack(_ webView: WKWebView) {
        let cards = root.paneCards.filter { $0.webView === webView }
        guard !cards.isEmpty else { return }
        cards.forEach { $0.show(nil) }
        showPages()
    }

    /// Now Playing's play button and menu item. A mini player video toggles there so the two agree; otherwise via
    /// WebKit media control.
    private func toggleNowPlaying(_ tab: Tab) {
        if !tab.isPlaybackPaused, miniPlayer.togglePlayback(of: tab) { return }
        tab.setPlaybackPaused(!tab.isPlaybackPaused)
    }

    /// Hides a tab's Now Playing card for its current media. Audio keeps playing; the card returns when the tab
    /// navigates.
    func hideNowPlaying(_ tab: Tab) {
        // Its video docked above it goes with it, and plays on in its tab.
        if miniPlayer.dockedTab === tab { miniPlayer.minimize() }
        nowPlayingChoice.hide(tab.id, page: NowPlayingChoice.page(of: tab.url))
        updateNowPlaying(hiding: tab.id)
    }

    /// Context menu for a Now Playing card: its actions by name, and Hide.
    private func nowPlayingMenu(for tab: Tab) -> NSMenu? {
        let menu = NSMenu()
        menu.autoenablesItems = false
        typealias S = SidebarMenus.Symbol
        menu.addItem(SidebarMenus.Item(String(localized: "Show Tab", comment: "VoiceOver action on the sidebar's Now Playing control: goes to the tab playing sound."), symbol: S.showTab) { [weak self] in
            self?.tabManager.select(tab)
        })
        menu.addItem(.separator())
        menu.addItem(SidebarMenus.Item(isPausedForNowPlaying(tab) ? String(localized: "Play", comment: "Tooltip of a button in the sidebar's Now Playing control, for a tab playing sound in the background.")
                                       : String(localized: "Pause", comment: "Tooltip of a button in the sidebar's Now Playing control, for a tab playing sound in the background."),
                                       symbol: isPausedForNowPlaying(tab) ? S.play : S.pause) { [weak self] in
            self?.toggleNowPlaying(tab)
        })
        menu.addItem(SidebarMenus.Item(tab.isMuted ? String(localized: "Unmute Tab", comment: "Tooltip of a button in the sidebar's Now Playing control, for a tab playing sound in the background.")
                                       : String(localized: "Mute Tab", comment: "Tooltip of a button in the sidebar's Now Playing control, for a tab playing sound in the background."),
                                       symbol: tab.isMuted ? S.unmute : S.mute) {
            tab.setMuted(!tab.isMuted)
        })
        if let control = miniPlayer.dockControl(for: tab) {
            menu.addItem(.separator())
            menu.addItem(SidebarMenus.Item(NowPlayingView.dockTitle(control), symbol: NowPlayingView.dockSymbol(control, docks: miniPlayer.showDocks)) { [weak self] in
                self?.miniPlayer.pressDockControl(for: tab)
            })
        }
        menu.addItem(.separator())
        menu.addItem(SidebarMenus.Item(String(localized: "Hide", comment: "Tooltip, VoiceOver action and menu item of the close button on the sidebar's Now Playing control: hides the control; the tab keeps playing."), symbol: S.close) { [weak self] in

            self?.hideNowPlaying(tab)
        })
        return menu
    }

    /// One button by the address, for everything about this page: quick actions, extensions, the site's own
    /// settings, and clearing its data. It shows a dot when an extension needs attention.
    private let extensionActionRefresh = Coalescer()

    /// Draws the buttons again once for a burst of changes.
    private func scheduleExtensionActions(after delay: TimeInterval = 0) {
        extensionActionRefresh.schedule(after: delay) { [weak self] in self?.refreshExtensionActions() }
    }

    func refreshExtensionActions() {
        extensionActionRefresh.cancel()
        let shown = extensionPins(for: tabManager.selectedTab, in: tabManager.currentSpaceID)
        sidebar.address.setSiteControls(needsAttention: shown.attention)
        sidebar.address.setPins(shown.pins, hidden: shown.hidden, animated: shown.animated)
    }

    /// The extensions' buttons by the address for `tab`, the page `space` shows: those that fit, those past the bar's
    /// three, whether one needs attention, and whether they change with a move (once the extensions have loaded).
    /// `starting`: brings up the profile's extensions if they aren't yet; otherwise a profile not opened shows none.
    private func extensionPins(for tab: Tab?, in space: UUID, starting: Bool = true) -> (pins: [AddressView.Pin], hidden: [AddressView.Pin], attention: Bool, animated: Bool) {
        var attention = false
        var pins: [AddressView.Pin] = []
        var hidden: [AddressView.Pin] = []
        var animated = false
        // A private window's new tab has none; its pages only those allowed there (ExtensionHost.pinnedActions).
        let profile = tab?.profile ?? (tabManager.isPrivate ? nil : Profiles.shared.profile(forSpace: space))
        if #available(macOS 15.4, *), let profile,
           let host = (starting || profile.isDefault) ? Optional(profile.extensions) : profile.startedExtensions {
            attention = host.needsAttention(for: tab)
            pins = host.pinnedActions(for: tab).map { addressPin(for: $0, host: host) }
            hidden = host.hiddenPinnedActions(for: tab).map { addressPin(for: $0, host: host) }
            animated = host.finishedLoading
        }
        #if DEBUG
        if let stand = Self.debugAddressPins { pins = stand(tab) }
        #endif
        return (pins, hidden, attention, animated)
    }

    /// Everything `field` shows beside the site for `tab`, the page `space` shows: the extensions' buttons, Reader,
    /// translate and the camera, put in at once. A swipe's field has them from its first frame, and the sidebar's own
    /// as a switch puts the new page in it, so none pops in as the switch lands.
    private func dressAddress(_ field: AddressView, for tab: Tab?, in space: UUID) {
        let shown = extensionPins(for: tab, in: space, starting: false)
        let translation = translation(for: tab)
        let reading = isShowingReader && readerTab != nil && (tab.map { tabManager.panes(of: $0) } ?? []).contains { $0 === readerTab }
        field.atOnce {
            field.setSiteControls(needsAttention: shown.attention)
            field.setPins(shown.pins, hidden: shown.hidden, animated: false)
            field.setReader(available: tab?.isArticle ?? false, active: reading)
            field.setTranslation(available: translation.available, translated: translation.translated, translating: translation.translating)
            field.setCapture(camera: tab?.isUsingCamera ?? false, microphone: tab?.isUsingMicrophone ?? false,
                             cameraMuted: tab?.isCameraMuted ?? false, microphoneMuted: tab?.isMicrophoneMuted ?? false)
        }
    }

    @available(macOS 15.4, *)
    private func addressPin(for item: ExtensionHost.ActionItem, host: ExtensionHost) -> AddressView.Pin {
        AddressView.Pin(id: item.id, image: item.icon, label: item.label, badge: item.badge, needsAttention: item.attention != nil,
                               isActive: host.isPopupOnScreen(item.id, in: window),
                               action: { [weak self] button in
            guard let self else { return }
            if let press = button.currentPress, host.popupClosed(item.id, in: self.window, since: press) { return }
            host.performAction(item, tab: self.tabManager.selectedTab, in: self, fromPin: true)
        }, menu: { [weak self] in self?.extensionMenu(for: item.context) })
    }

    var isShowingReader: Bool { reader != nil }

    private func extensionsFooterMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(SidebarMenus.Item(String(localized: "Manage Extensions…", comment: "Item at the bottom of the extensions menu: opens Settings › Extensions."), symbol: "puzzlepiece.extension") { [weak self] in
            if let self { SettingsPage.open(.extensions, in: self) }
        })
        let get = SidebarMenus.Submenu(String(localized: "Get Extensions", comment: "Item at the bottom of the extensions menu: a submenu of the Chrome Web Store, Firefox Add-ons and Apple's list of Safari extensions."),
                                       ExtensionStore.Shop.allCases.map { shop in
            SidebarMenus.Item(shop.title) { [weak self] in self?.tabManager.newTab(url: shop.url) }
        })
        get.image = Tokens.Symbol.image("bag")
        menu.addItem(get)
        return menu
    }

    /// Pin to Address Bar, or Unpin from Address Bar.
    static func pinItem(for id: String, installs: ExtensionInstalls) -> NSMenuItem {
        let pinned = installs.pins.contains(id)
        return SidebarMenus.Item(pinned ? SitePanel.unpinTitle : SitePanel.pinTitle, symbol: pinned ? "pin.slash" : "pin") { installs.togglePin(id) }
    }

    private func addPinItems(to menu: NSMenu, id: String) {
        menu.addItem(Self.pinItem(for: id, installs: installs))
        let visible = sidebar.address.visiblePinIDs
        guard visible.count > 1, let index = visible.firstIndex(of: id) else { return }
        menu.addItem(.separator())
        let left = SidebarMenus.Item(AddressView.moveLeftTitle, symbol: "arrow.left") { [weak self] in self?.sidebar.address.movePin(id, by: -1) }
        left.isEnabled = index > 0
        menu.addItem(left)
        let right = SidebarMenus.Item(AddressView.moveRightTitle, symbol: "arrow.right") { [weak self] in self?.sidebar.address.movePin(id, by: 1) }
        right.isEnabled = index < visible.count - 1
        menu.addItem(right)
    }

    /// An extension's menu: pinning, its settings, site access for `tab`, turning off, and removing, which asks over
    /// `overlay`. A browser window's, and an installed app's window's (#356).
    @available(macOS 15.4, *)
    static func extensionMenu(for context: WKWebExtensionContext, profile: Profile, tab: Tab?, isPrivate: Bool, over overlay: NSView,
                              openOptions: @escaping (URL) -> Void, pins: (NSMenu, String) -> Void) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let id = context.uniqueIdentifier
        let installs = profile.installs
        let title = NSMenuItem(title: context.webExtension.displayName ?? String(localized: "Extension", comment: "Heading of an extension's menu when the extension has no name."), action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        // Pinning first: Site Controls' tiles pin only from here.
        pins(menu, id)
        menu.addItem(.separator())
        if let options = context.optionsPageURL {
            menu.addItem(SidebarMenus.Item(String(localized: "Settings", comment: "Item in an extension's menu: opens the extension's own settings page."), symbol: "gearshape") { openOptions(options) })
        }
        menu.addItem(siteAccessItem(for: id, profile: profile, tab: tab, isPrivate: isPrivate))
        if let wants = wantsAccessItem(for: context, profile: profile, over: overlay) { menu.addItem(wants) }
        menu.addItem(SidebarMenus.Item(String(localized: "Turn Off", comment: "Item in an extension's menu: turns the extension off."), symbol: "pause.circle") { installs.setEnabled(id, false) })
        menu.addItem(SidebarMenus.Item(String(localized: "Remove from Zigzag…", comment: "Item in an extension's menu: removes the extension."), symbol: "trash") { [weak overlay] in
            guard let overlay else { return }
            ConfirmSheet.removeExtension(id: id, name: context.webExtension.displayName, from: profile, in: overlay)
        })
        return menu
    }

    /// Under On Specific Sites, the sites it asked for and can't reach, as Chrome's "wants access" in its extensions
    /// menu: opens its box in Settings › Extensions, where each has Allow (#688). Nil when it wants none.
    @available(macOS 15.4, *)
    static func wantsAccessItem(for context: WKWebExtensionContext, profile: Profile, over overlay: NSView) -> NSMenuItem? {
        let id = context.uniqueIdentifier
        let wanted = profile.installs.wantedSites(id, declared: context.webExtension.allRequestedMatchPatterns.map(\.string))
        guard let first = wanted.first else { return nil }
        let title = wanted.count == 1
            ? String(localized: "Wants Access to \(first.name)…", comment: "Item in an extension's menu when, under On Specific Sites, it can't reach one site it asked for: opens it in Settings › Extensions to allow it. The placeholder is a site, like property.com.au.")
            : String(localized: "Wants Access to \(wanted.count) Sites…", comment: "Item in an extension's menu when, under On Specific Sites, it can't reach several sites it asked for: opens it in Settings › Extensions to allow them.")
        let profileID = profile.id
        return SidebarMenus.Item(title, symbol: "hand.raised") { [weak overlay] in
            let window = overlay?.window
            guard let controller = WindowManager.shared.controllers.first(where: { $0.window === window })
                    ?? WindowManager.shared.keyController ?? WindowManager.shared.controllers.first else { return }
            SettingsPage.open(extension: id, of: profileID, in: controller)
        }
    }

    @available(macOS 15.4, *)
    func extensionMenu(for context: WKWebExtensionContext, footer: Bool = true) -> NSMenu {
        let profile = tabManager.profile
        let menu = Self.extensionMenu(for: context, profile: profile, tab: tabManager.selectedTab, isPrivate: tabManager.isPrivate, over: root.overlay,
                                      openOptions: { [weak self] options in
            guard let self else { return }
            // From a private window, in an everyday one: the page keeps the extension's own data.
            guard self.tabManager.isPrivate else { self.tabManager.newTab(url: options, title: context.webExtension.displayName); return }
            let everyday = WindowManager.shared.controllers.first { !$0.tabManager.isPrivate } ?? WindowManager.shared.newWindowKeepingSession()
            everyday.tabManager.newTab(url: options, spaceID: everyday.tabManager.space(for: profile), title: context.webExtension.displayName)
            everyday.window?.makeKeyAndOrderFront(nil)
        }, pins: { [weak self] menu, id in self?.addPinItems(to: menu, id: id) })
        guard footer else { return menu }
        menu.addItem(.separator())
        extensionsFooterMenu().items.forEach { $0.menu?.removeItem($0); menu.addItem($0) }
        return menu
    }

    private func selectedTabChanged(_ change: Tab.Change) {
        guard let tab = shownTab else { return }
        // Each card shows its own page's load (`PageCardView.showLoading`); the sidebar follows the page you're in.
        switch change {
        case .url, .navigation, .loading:
            if change == .url {
                refreshExtensionActions()
                updateHandoff()
                // A pinned tab that moved on shows it right away.
                if tab.bookmarkID != nil { bothSidebars { $0.list.refreshRows() } }
                // Remove the translation offer for the previous page.
                withdrawStaleTranslationOffer()
            }
            refreshAddress(for: tab)
            paintTopBar()
            updateWindowTitle()
            offerWebStoreExtension()
        case .title:
            updateWindowTitle()
            updateHandoff()
        case .webView:
            showPages()
            paintTopBar()
        case .pdf, .settings:
            paintTopBar()
        case .developer:
            showDeveloperBarTools()
        case .capture:
            sidebar.address.setCapture(camera: tab.isUsingCamera, microphone: tab.isUsingMicrophone,
                                       cameraMuted: tab.isCameraMuted, microphoneMuted: tab.isMicrophoneMuted)
        case .reader:
            updateReaderButton()
        case .language:
            updateTranslateButton()
            offerTranslation()
        case .document:
            // A new main-frame document starts at its top; an SPA's pushState is not one (#359).
            resetAutohide(of: tab, animated: true)
            updateTranslateButton()
        case .themeColor, .darkPage:
            paintTopBar()
        default:
            break
        }
        // Reader belongs to the page it was opened on.
        if change == .url, readerTab === tab, tab.url != readerURL { closeReader() }
    }

    // MARK: Translation

    /// One page's translation, running on its own: its own session with Apple's translation (its own invisible
    /// host), its own toast, shown only while its page is the one in view.
    private final class PageTranslation {
        weak var tab: Tab?
        weak var webView: WKWebView?
        /// The page it was asked for (`Tab.documentCommits`): another page in the tab ends it.
        let document: Int
        /// "Chinese", or "Chinese and Japanese" for a page with both.
        let name: String
        let site: String?
        /// The page's main language, assumed for the site's next pages.
        let source: Locale.Language?
        let host = TranslationHost()
        var token: SignalToken?
        var timeout: DispatchWorkItem?
        /// When the last batch came back, or it started: the time limit counts from here.
        var lastProgress = Date()
        /// How much of it is done, 0 to 1.
        var fraction: Double = 0
        /// Text a translated page added or changed: no toasts, and the page stays translated if it fails.
        let quiet: Bool

        /// Still the page it was asked for, or another route of it (pushState). A link still waiting for its answer, a
        /// download's or one that's stopped, hasn't left it.
        var onItsPage: Bool {
            guard let tab, let webView, tab.webView === webView else { return false }
            return tab.documentCommits == document
        }

        init(tab: Tab, webView: WKWebView, document: Int, name: String, site: String?, source: Locale.Language?, quiet: Bool) {
            self.tab = tab
            self.webView = webView
            self.document = document
            self.name = name
            self.site = site
            self.source = source
            self.quiet = quiet
        }
    }

    /// Translated tabs whose page's new text is being read.
    private var followingTranslation: Set<ObjectIdentifier> = []

    /// While the page shows translated, text it adds or changes (a feed loading more, another route) is translated
    /// too, a round at a time, from `source`.
    private func followTranslation(_ tab: Tab, webView: WKWebView, from source: Locale.Language?) {
        PageTranslator.follow(webView) { [weak self, weak tab] in
            if let self, let tab { self.translateMore(tab, from: source) }
        }
        translateMore(tab, from: source)
    }

    private func translateMore(_ tab: Tab, from source: Locale.Language?) {
        let key = ObjectIdentifier(tab)
        guard tab.isTranslated, !tab.isClosed, let webView = tab.webView, translations.run(for: key) == nil,
              !isPlanningTranslation(tab), followingTranslation.insert(key).inserted else { return }
        let document = tab.documentCommits
        Task { @MainActor [weak self, weak tab] in
            let text = await PageTranslator.more(in: webView)
            let target = PageTranslator.readerLanguage
            let planned = text.pieces.isEmpty ? [] : await Task.detached(priority: .utility) {
                PageTranslator.plan(text, page: source, into: target)
            }.value
            // Only languages already on this Mac: a round never brings up macOS's download sheet.
            var groups: [PageTranslator.Group] = []
            for group in planned where await PageTranslator.status(from: group.source, to: target) == .installed { groups.append(group) }
            self?.followingTranslation.remove(key)
            guard let self, let tab, tab.isTranslated, tab.webView === webView, tab.documentCommits == document else { return }
            if groups.isEmpty {
                // All of it already in your language, or in one that can't be translated here: on to the rest.
                if (text.more ?? 0) > 0, !text.pieces.isEmpty {
                    self.translateMore(tab, from: source)
                } else if self.readerAwaitsTranslation, self.readerTab === tab {
                    self.readerAwaitsTranslation = false
                    self.readAgain(in: tab)
                }
                return
            }
            self.startTranslating(tab, webView: webView, document: document, pieces: text.pieces, shown: Set(text.shown ?? []), groups: groups,
                                  into: target, site: ContentBlocker.site(of: tab.url), quiet: true, from: source)
        }
    }

    /// Each tab's translation while it runs.
    private var translations = TranslationRuns<ObjectIdentifier, PageTranslation>()
    /// Tabs whose page is being read to work out what to translate, before their translation starts, and which
    /// document it is (`Tab.documentCommits`).
    private var planningTranslation: [ObjectIdentifier: Int] = [:]
    /// Sites whose offer was closed with its ×: they don't ask again this session. Every other page asks.
    private var translationDeclined: Set<String> = []
    /// Sites translated this session and their source language; their other pages auto-translate when in that language.
    private var translatedSites: [String: Locale.Language] = [:]
    /// Never Translate This Site chosen in a private window: kept only while the window is open.
    private var neverTranslatedHere: Set<String> = []
    /// How long a translation may go without a batch coming back before it says so instead of spinning on: Apple's
    /// translation can wait on a prompt that never comes up, or not answer at all. A long page that keeps coming
    /// back keeps going (#465).
    private static let translationTimeout: TimeInterval = 45

    /// Whether the document in `tab` now is being read, not one it has left.
    private func isPlanningTranslation(_ tab: Tab) -> Bool { planningTranslation[ObjectIdentifier(tab)] == tab.documentCommits }

    /// The page in view: a Zigzag Mini's, or the tab you're on.
    private func translationInView(_ tab: Tab) -> Bool {
        translationMini(tab) != nil || PageTranslator.isInView(tab, selected: tabManager.selectedTab)
    }

    /// The Zigzag Mini showing `tab`, which this window translates: that page's toasts go over the Mini.
    private func translationMini(_ tab: Tab) -> MiniWindowController? {
        MiniWindowController.all.first { $0.tab === tab && $0.holdsPage }
    }

    /// A translation toast over the page it's about: a Zigzag Mini's, or this window's. The page's web view is its
    /// owner, so it goes with that page and never takes another toast down with it.
    private func translationToast(_ tab: Tab, _ text: String, symbol: String, action: (title: String, run: () -> Void)? = nil,
                                  duration: TimeInterval, announces: Bool = true) {
        if let mini = translationMini(tab) {
            Toast.show(text, symbol: symbol, action: action, duration: duration, over: mini.overlay, area: mini.promptToastPlace.area, announces: announces, owner: tab.webView)
        } else {
            Toast.show(text, symbol: symbol, action: action, duration: duration, owner: tab.webView, announces: announces, in: self)
        }
    }

    /// Whether a toast that isn't about `tab`'s translation, like Undo, is up where its own would show.
    private func showsAnotherToast(than tab: Tab) -> Bool {
        Toast.showsAnother(than: tab, tab.webView, over: translationMini(tab)?.overlay ?? root.overlay)
    }

    /// Takes down the translation toast about the page in `webView`, here or over its Zigzag Mini.
    private func hideTranslationToast(for webView: WKWebView) {
        Toast.hide(for: webView, in: self)
        for mini in MiniWindowController.all { Toast.hide(for: webView, over: mini.overlay) }
    }

    /// The page the visible translation offer is for; removed when the tab or page changes.
    private var translationOfferPage: URL?

    /// Removes the translation offer when its page is no longer in view: another tab, a navigation, or the page turned
    /// out to be in your language.
    private func withdrawStaleTranslationOffer() {
        guard let tab = Toast.owner(in: self) as? Tab else { return }
        if tab !== tabManager.selectedTab || !PageTranslator.offerStands(offeredFor: translationOfferPage, now: tab.url, foreign: tab.foreignLanguage != nil, translated: tab.isTranslated) {
            Toast.hide(for: tab, in: self)
        }
    }

    private func offerTranslation() {
        withdrawStaleTranslationOffer()
        guard let tab = tabManager.selectedTab, let language = tab.foreignLanguage, !tab.isTranslated,
              PageTranslator.readsLanguage(of: tab.url, errorPage: tab.showsErrorPage),
              let site = ContentBlocker.site(of: tab.url) else { return }
        switch PageTranslator.Choices().automatic(language: language, site: site, translatedHere: translatedSites[site] != nil,
                                                  neverHere: neverTranslatedHere, offers: PageTranslator.offers,
                                                  declined: translationDeclined.contains(site)) {
        case .translate: translatePage(asked: false)
        case .offer:
            showTranslationOffer(tab, language: language)
        case .nothing: tab.translationOffer = .made
        }
    }

    /// Offers or translates the page in view if that's still due. A turn later: closing tabs selects the next one
    /// before its own toast is up.
    private func offerDueTranslation() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.tabManager.selectedTab?.translationOffer == .due else { return }
            self.offerTranslation()
        }
    }

    private func showTranslationOffer(_ tab: Tab, language: Locale.Language) {
        let text = PageTranslator.offerTitle(language)
        let translate = (title: String(localized: "Translate", comment: "Button in the toast that offers to translate a page."), run: { [weak self, weak tab] in
            if let tab { self?.translatePage(tab: tab) }
        })
        let options = { [weak self, weak tab] () -> [MenuPanel.Entry] in
            guard let self, let tab else { return [] }
            return self.translateChoices(tab, language: language)
        }
        // Closed with its ×, the site stops asking this session.
        let declined = { [weak self, site = ContentBlocker.site(of: tab.url)] in
            if let site { self?.translationDeclined.insert(site) }
        }
        if let mini = translationMini(tab) {
            Toast.show(text, symbol: "translate", action: translate, options: options, duration: 6, closes: true, over: mini.overlay, area: mini.promptToastPlace.area, onClose: declined)
            return
        }
        // Another toast, like Undo, stays up: the offer comes once it has gone.
        guard !showsAnotherToast(than: tab) else {
            tab.translationOffer = .due
            Toast.onceGone(in: self) { [weak self] in self?.offerDueTranslation() }
            return
        }
        tab.translationOffer = .made
        translationOfferPage = tab.url
        Toast.show(text, symbol: "translate", action: translate, options: options, duration: 6, closes: true, owner: tab, onClose: declined, in: self)
    }

    /// The address bar's translate button: on pages in another language, and pressed while translated.
    private func updateTranslateButton() {
        let shown = translation(for: tabManager.selectedTab)
        sidebar.address.setTranslation(available: shown.available, translated: shown.translated, translating: shown.translating)
    }

    /// The translate button for `tab`: offered, pressed while translated, and in the accent while translating.
    private func translation(for tab: Tab?) -> (available: Bool, translated: Bool, translating: Bool) {
        guard let tab else { return (false, false, false) }
        let foreign = tab.foreignLanguage != nil && PageTranslator.readsLanguage(of: tab.url, errorPage: tab.showsErrorPage)
        let choices = PageTranslator.Choices()
        let site = ContentBlocker.site(of: tab.url)
        let never = (tab.foreignLanguage.map { choices.neverLanguages.contains(PageTranslator.code(of: $0)) } ?? false)
            || site.map { choices.neverSites.contains($0) || neverTranslatedHere.contains($0) } ?? false
        return (PageTranslator.offersButton(foreign: foreign, translated: tab.isTranslated, never: never), tab.isTranslated,
                translations.run(for: ObjectIdentifier(tab)).map { !$0.quiet } ?? isPlanningTranslation(tab))
    }

    /// The translate button's menu: Translate or Show Original, then the Always and Never choices.
    func showTranslateMenu() {
        guard let tab = tabManager.selectedTab else { return }
        let language = tab.foreignLanguage ?? ContentBlocker.site(of: tab.url).flatMap { translatedSites[$0] }
        var entries: [MenuPanel.Entry] = [.item(MenuPanel.Item(title: PageTranslator.menuTitle(translated: tab.isTranslated)) { [weak self, weak tab] in
            if let tab { self?.translatePage(tab: tab) }
        })]
        let choices = translateChoices(tab, language: language)
        if !choices.isEmpty { entries += [.separator] + choices }
        MenuPanel.show(entries, from: sidebar.address.translateButton, placement: .below)
    }

    /// Always Translate and Never Translate for the page's language and site, and the way to Settings.
    private func translateChoices(_ tab: Tab, language: Locale.Language?) -> [MenuPanel.Entry] {
        let choices = PageTranslator.Choices()
        var entries: [MenuPanel.Entry] = []
        if let language {
            let code = PageTranslator.code(of: language), name = PageTranslator.name(of: language)
            let always = choices.alwaysLanguages.contains(code), never = choices.neverLanguages.contains(code)
            entries.append(.item(MenuPanel.Item(title: String(localized: "Always Translate \(name)", comment: "Item in the translate menu: pages in this language are translated as they open. The name is a language's, like French."),
                                                isChecked: always) { [weak self, weak tab] in
                choices.setAlways(!always, code)
                guard !always, let self, let tab, !tab.isTranslated else { return }
                self.translatePage(tab: tab)
            }))
            entries.append(.item(MenuPanel.Item(title: String(localized: "Never Translate \(name)", comment: "Item in the translate menu: pages in this language are never offered or translated on their own. The name is a language's, like French."),
                                                isChecked: never) { [weak self, weak tab] in
                choices.setNever(!never, code)
                defer { self?.updateTranslateButton() }
                guard !never, let self else { return }
                self.translatedSites = PageTranslator.translated(self.translatedSites, neverLanguage: code)
                if let tab { self.stopOffering(tab) }
            }))
        }
        if let site = ContentBlocker.site(of: tab.url) {
            let never = choices.neverSites.contains(site) || neverTranslatedHere.contains(site)
            entries.append(.item(MenuPanel.Item(title: String(localized: "Never Translate This Site", comment: "Item in the translate menu: pages on this site are never offered or translated on their own."),
                                                isChecked: never) { [weak self, weak tab] in
                guard let self else { return }
                defer { self.updateTranslateButton() }
                if never {
                    choices.setNeverSite(false, site, isPrivate: false)
                    self.neverTranslatedHere.remove(site)
                    return
                }
                if !choices.setNeverSite(true, site, isPrivate: self.tabManager.isPrivate) { self.neverTranslatedHere.insert(site) }
                self.translatedSites = PageTranslator.translated(self.translatedSites, neverSite: site)
                if let tab { self.stopOffering(tab) }
            }))
        }
        entries += [.separator, .item(MenuPanel.Item(title: String(localized: "Translation Settings…", comment: "Item in the translate menu: opens Settings › Translation.")) { [weak self] in
            if let self { SettingsPage.open(.translation, in: self) }
        })]
        return entries
    }

    /// After a Never choice: the offer goes, and a translated page shows its original.
    private func stopOffering(_ tab: Tab) {
        if tab.isTranslated { translatePage(tab: tab); return }
        if translationInView(tab) {
            if let mini = translationMini(tab) { Toast.hide(over: mini.overlay) } else { Toast.hide(for: tab, in: self) }
        }
    }

    /// Translates the current tab or `chosen` (sidebar tab menu, page menu, Zigzag Mini), or reverts it. Tabs translate
    /// independently; toasts show only while the page is in view. `asked` is false for automatic translation, which
    /// never opens macOS's download sheet (#231).
    func translatePage(tab chosen: Tab? = nil, asked: Bool = true) {
        guard let tab = chosen ?? tabManager.selectedTab, let webView = tab.webView else { return }
        let key = ObjectIdentifier(tab)
        // A round for the page's new text gives way to Show Original.
        if let running = translations.run(for: key), running.quiet { endTranslation(running, for: key) }
        // Already on its way: asked again, it just says so.
        if let running = translations.run(for: key) {
            if translationInView(tab) { showTranslating(running, asked: asked) }
            return
        }
        guard !isPlanningTranslation(tab) else { return }
        tab.translationOffer = .made
        let site = ContentBlocker.site(of: tab.url)
        if tab.isTranslated {
            PageTranslator.follow(webView, nil)
            PageTranslator.restore(in: webView)
            readAgain(in: tab)
            tab.isTranslated = false
            if let site { translatedSites[site] = nil }
            updateTranslateButton()
            hideTranslationToast(for: webView)
            return
        }
        let document = tab.documentCommits
        planningTranslation[key] = document
        updateTranslateButton()
        // Read the page's language again now: what was seen as it loaded can be out of date (a site that changes
        // its page without loading a new one), and translating from the wrong language never finishes.
        // Still loading, there's too little text to tell yet: what was seen of it so far stands.
        // Asked for, every part of the page not in your language is translated, not only a page that's all in
        // another one (#197): an English page with a paragraph of Chinese has that paragraph translated.
        // Seen as in your language, or as too little to tell, it's asked for anyway: the whole page is read again
        // to find what it's in (#218).
        Task { @MainActor [weak self] in
            defer {
                if self?.planningTranslation[key] == document { self?.planningTranslation[key] = nil }
                self?.updateTranslateButton()
            }
            let target = PageTranslator.readerLanguage
            let kept = site.flatMap { self?.translatedSites[$0] }
            let seen = await PageTranslator.pageLanguage(of: webView, header: tab.headerLanguage) ?? (webView.isLoading ? tab.foreignLanguage : nil)
            // Another page came in meanwhile: it's offered or translated on its own.
            guard tab.documentCommits == document else { return }
            // Watched from here, so nothing the page adds while it's translated is missed.
            let text = await PageTranslator.text(in: webView, watching: true)
            let planned = await Task.detached(priority: .userInitiated) {
                let page = PageTranslator.keeping(kept, over: PageTranslator.sourceLanguage(seen: seen, text: text, into: target))
                return PageTranslator.plan(text, page: page, into: target)
            }.value
            var status: [LanguageAvailability.Status] = []
            for group in planned { status.append(await PageTranslator.status(from: group.source, to: target)) }
            let (groups, unsupported, offer) = PageTranslator.runnable(planned, status: status, asked: asked)
            guard let self, tab.webView === webView, tab.documentCommits == document, !tab.isClosed else { return }
            // Not translating after all: the page isn't watched.
            if offer || groups.isEmpty { PageTranslator.restore(in: webView) }
            // Language not installed: offer it so the user starts the download.
            if offer {
                if self.translationInView(tab), let language = planned.first?.source { self.showTranslationOffer(tab, language: language) }
                return
            }
            guard !groups.isEmpty else {
                guard self.translationInView(tab), asked || !self.showsAnotherToast(than: tab) else { return }
                if let language = unsupported.first {
                    self.translationToast(tab, String(localized: "Can’t translate \(PageTranslator.name(of: language)) on this Mac", comment: "Toast when the page's text is in a language Apple's translation can't translate on this Mac. The language is its name, like Latin."), symbol: "translate", duration: 3)
                } else {
                    self.translationToast(tab, String(localized: "Nothing on this page needed translating", comment: "Toast when Translate finds no text on the page that isn't already in the person's language."), symbol: "translate", duration: 2)
                }
                return
            }
            self.startTranslating(tab, webView: webView, document: document, pieces: text.pieces, shown: Set(text.shown ?? []), groups: groups,
                                  into: target, site: site, asked: asked)
        }
    }

    /// A translation just `asked` for takes the place of any toast; otherwise another one that's up, like Undo, stays
    /// until it goes.
    private func showTranslating(_ run: PageTranslation, asked: Bool = false, announces: Bool = true) {
        guard let tab = run.tab, asked || !showsAnotherToast(than: tab) else { return }
        let percent = PageTranslator.percent(run.fraction)
        let text = percent > 0
            ? String(localized: "Translating from \(run.name)… \(percent)%", comment: "Toast while a page is translated, with how much is done. The language is its name, like French; then a percent, like 40%.")
            : String(localized: "Translating from \(run.name)…", comment: "Toast while a page is translated. The language is its name, like French.")
        translationToast(tab, text, symbol: "translate", duration: Self.translationTimeout + 5, announces: announces)
    }

    /// Another page came into view (another tab chosen): the translation toast about the page that left goes, and the
    /// one for the page now in view, if it's translating, shows.
    func translationViewChanged() {
        withdrawStaleTranslationOffer()
        let tab = tabManager.selectedTab, page = Toast.owner(in: self) as? WKWebView
        if let page, page !== tab?.webView { Toast.hide(for: page, in: self) }
        if let tab, page !== tab.webView, let run = translations.run(for: ObjectIdentifier(tab)), !run.quiet { showTranslating(run) }
        // Loaded while you were on another tab: translated or offered now.
        offerDueTranslation()
    }

    /// `quiet`: a round for text a translated page added or changed, from `source`, the page's language.
    private func startTranslating(_ tab: Tab, webView: WKWebView, document: Int, pieces: [String], shown: Set<Int>, groups: [PageTranslator.Group],
                                  into target: Locale.Language, site: String?, asked: Bool = false, quiet: Bool = false, from source: Locale.Language? = nil) {
        var names: [String] = []
        for group in groups where !names.contains(PageTranslator.name(of: group.source)) { names.append(PageTranslator.name(of: group.source)) }
        let run = PageTranslation(tab: tab, webView: webView, document: document, name: Words.list(names), site: site,
                                  source: quiet ? source : groups.first?.source, quiet: quiet)
        let key = ObjectIdentifier(tab)
        guard translations.begin(run, for: key) else { return }
        updateTranslateButton()
        (translationMini(tab)?.overlay ?? root.overlay).addSubview(run.host.view)
        // Another page in the tab, or this one loaded again: it isn't translated, and there's nothing to say. Another
        // route of the same page (pushState) is still this page.
        run.token = tab.changed.observe { [weak self, weak run] change in
            guard let self, let run, change == .document || change == .webView else { return }
            self.endTranslation(run, for: key)
        }
        if !quiet, translationInView(tab) { showTranslating(run, asked: asked) }
        watchTranslation(run, for: key)
        run.host.translate(webView, pieces: pieces, shown: shown, groups: groups, into: target,
                           memory: tab.isPrivate ? TranslationMemory() : .shared, samePage: { [weak run] in run?.onItsPage ?? false },
                           progress: { [weak self, weak run] fraction in
            guard let self, let run, self.translations.isCurrent(run, for: key) else { return }
            run.lastProgress = Date()
            run.fraction = fraction
            guard !run.quiet else { return }
            if let tab = run.tab, self.translationInView(tab) { self.showTranslating(run, announces: false) }
        }, completion: { [weak self, weak run, weak tab] result in
            guard let self, let run, self.translations.isCurrent(run, for: key) else { return }
            self.endTranslation(run, for: key)
            guard let tab, !tab.isClosed, run.onItsPage else { return }
            if run.quiet {
                // On to what's still waiting; a round that failed leaves the rest for the page's next change.
                if case .success = result { self.translateMore(tab, from: run.source) }
                return
            }
            if case .failure(let error) = result, error is TranslationHost.Cancelled { return }
            let inView = self.translationInView(tab)
            switch result {
            case .success:
                tab.isTranslated = true
                if let site = run.site, let source = run.source { self.translatedSites[site] = source }
                self.updateTranslateButton()
                self.followTranslation(tab, webView: webView, from: run.source)
                if self.readerTab === tab { self.readerAwaitsTranslation = true }
                self.readAgain(in: tab)
                // Another toast, like Undo, stays up: the translate button shows it's translated.
                guard inView, !self.showsAnotherToast(than: tab) else { return }
                self.translationToast(tab, String(localized: "Translated from \(run.name)", comment: "Toast after a page is translated. The language is its name, like French."), symbol: "translate",
                                      action: (title: String(localized: "Show Original", comment: "Button in the toast after a page is translated: shows it untranslated again."), run: { [weak self, weak tab] in
                                          if let tab { self?.translatePage(tab: tab) }
                                      }), duration: 4)
            case .failure:
                // Half done is no use to read: the page goes back to how it was.
                if let webView = tab.webView { PageTranslator.restore(in: webView) }
                self.readAgain(in: tab)
                guard inView else { return }
                self.showTranslationFailed(tab, from: groups.map(\.source), into: target)
            }
        })
    }

    /// Shows a translation failure. If macOS's download sheet was closed without downloading, offers Translate again to
    /// reopen it; otherwise suggests retrying.
    private func showTranslationFailed(_ tab: Tab, from sources: [Locale.Language], into target: Locale.Language) {
        Task { @MainActor [weak self, weak tab] in
            let missing = await PageTranslator.notDownloaded(sources, into: target)
            guard let self, let tab, !tab.isClosed, self.translationInView(tab) else { return }
            let message = PageTranslator.failureMessage(notDownloaded: missing)
            guard missing != nil else {
                self.translationToast(tab, message, symbol: "exclamationmark.triangle", duration: 3)
                return
            }
            self.translationToast(tab, message, symbol: "translate",
                                  action: (title: String(localized: "Translate", comment: "Button in the toast that offers to translate a page."), run: { [weak self, weak tab] in
                                      if let tab { self?.translatePage(tab: tab) }
                                  }), duration: 6)
        }
    }

    /// No answer in time: it stops, the page goes back to how it was, and it says it couldn't. While macOS asks
    /// to download the language (its sheet on this window), it waits for you, however long that takes.
    private func watchTranslation(_ run: PageTranslation, for key: ObjectIdentifier, after wait: TimeInterval = translationTimeout) {
        let work = DispatchWorkItem { [weak self, weak run] in
            guard let self, let run, self.translations.isCurrent(run, for: key) else { return }
            guard let tab = run.tab, !tab.isClosed else { self.endTranslation(run, for: key); return }
            // A batch came back since: the limit runs from that one.
            if let left = PageTranslator.waitLeft(lastProgress: run.lastProgress, now: Date(), limit: Self.translationTimeout) {
                self.watchTranslation(run, for: key, after: left)
                return
            }
            if (run.host.view.window ?? self.window)?.attachedSheet != nil {
                if !run.quiet, self.translationInView(tab) { self.showTranslating(run) }
                self.watchTranslation(run, for: key)
                return
            }
            self.endTranslation(run, for: key)
            // A round for new text gives up quietly: what's translated stays.
            guard !run.quiet else { return }
            if let webView = run.webView, run.onItsPage { PageTranslator.restore(in: webView) }
            self.readAgain(in: tab)
            guard self.translationInView(tab) else { return }
            self.showTranslationFailed(tab, from: run.source.map { [$0] } ?? [], into: PageTranslator.readerLanguage)
        }
        run.timeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
    }

    /// Done, given up, or its page gone: its session stops and its toast, if showing, goes.
    private func endTranslation(_ run: PageTranslation, for key: ObjectIdentifier) {
        guard translations.end(run, for: key) else { return }
        run.host.cancel()
        run.host.view.removeFromSuperview()
        run.token = nil
        run.timeout?.cancel()
        if !run.quiet, let webView = run.webView { hideTranslationToast(for: webView) }
        // Failed, timed out or cancelled too: the button leaves the accent.
        updateTranslateButton()
    }

    #if DEBUG
    /// Marks the page translated without Apple's translation, for screenshots.
    func debugMarkTranslated() {
        guard let tab = tabManager.selectedTab else { return }
        tab.isTranslated = true
        if let site = ContentBlocker.site(of: tab.url), let language = tab.foreignLanguage { translatedSites[site] = language }
        updateTranslateButton()
    }
    #endif

    // MARK: Reader

    private var reader: ReaderView?
    #if DEBUG
    var debugReaderWebView: WKWebView? { reader?.webView }
    #endif
    /// One article being read from one page. Reader, its tab or its window closing stops it, and an answer from
    /// another page is never shown (#850).
    private final class ReaderRead {
        let page: Reader.Page
        weak var tab: Tab?
        weak var webView: WKWebView?
        var task: Task<Void, Never>?

        init(page: Reader.Page, tab: Tab, webView: WKWebView) {
            self.page = page
            self.tab = tab
            self.webView = webView
        }

        /// Still the page it was asked for: the same tab, web view, address and document.
        var isCurrent: Bool {
            guard let tab, let webView else { return false }
            return page.isStillShown(in: tab, webView: webView)
        }

        func cancel() {
            task?.cancel()
            task = nil
        }
    }
    private var readerRead: ReaderRead?
    #if DEBUG
    /// For tests: whether an article is still being read, and what reading it answers, so a page can change in between.
    var debugReaderReadPending: Bool { readerRead != nil }
    var debugReaderArticle: (@MainActor (WKWebView) async -> Reader.Article?)?
    #endif
    private weak var readerTab: Tab?
    /// The pane the reading page covers: in a split, the one its tab is in.
    private weak var readerCard: PageCardView?
    var isReaderOpen: Bool { isShowingReader }
    /// Reader is on over the page you're in.
    var isReaderOnHere: Bool { reader != nil && readerTab === tabManager.selectedTab }
    private var readerURL: URL?
    private var readerKeyMonitor: Any?

    /// ⌘+, ⌘− and ⌘0 while Reader is up size its text instead of the page underneath. False when it isn't up.
    func zoomReader(_ delta: Int) -> Bool {
        guard let reader, readerTab === tabManager.selectedTab else { return false }
        let percent = reader.stepTextSize(delta).percent
        Toast.show(String(localized: "Text \(percent)%", comment: "Toast when Reader's text size changes, like Text 120%."), symbol: delta < 0 ? "textformat.size.smaller" : "textformat.size.larger", in: self)
        return true
    }

    /// What Find searches: the article while Reader covers the page you're on, otherwise the page.
    var findableWebView: WKWebView? {
        if let reader, readerTab === tabManager.selectedTab { return reader.webView }
        // The document Quick Look draws, not the empty page under it.
        if let viewer = selectedTab?.quickLookViewer { return viewer.searchedPage }
        return selectedWebView
    }

    /// What Print and Export as PDF take: the article Reader shows, or the page.
    var printableWebView: WKWebView? {
        if let reader, readerTab === tabManager.selectedTab { return reader.webView }
        return selectedWebView
    }

    /// Reader requested while loading: opens when the load finishes (#233).
    private var readerWait: SignalToken?
    private var readerWaitLimit: DispatchWorkItem?
    /// The tab Reader is waiting for.
    private weak var readerWaitTab: Tab?

    func toggleReader() {
        if reader != nil { closeReader(); return }
        // Pressed again on the same tab: cancel. On another tab: the first wait ends and Reader is for this one.
        if readerWait != nil {
            let same = Self.readerPressCancelsWait(waitingFor: readerWaitTab, selected: tabManager.selectedTab)
            endReaderWait()
            if same { return }
        }
        guard let tab = tabManager.selectedTab, let webView = tab.webView, tab.url != nil else { return }
        // Mid-load the content may be missing or the old page: wait. Pages that never finish loading (a stalled image)
        // are read anyway.
        guard !webView.isLoading else {
            Toast.show(String(localized: "Reader opens once the page loads", comment: "Toast when Reader is pressed while the page is still loading."), symbol: "doc.plaintext", duration: 2, in: self)
            readerWait = tab.changed.observe { [weak self, weak tab] change in
                guard case .loading = change, let self, let tab, tab.webView?.isLoading == false else { return }
                self.endReaderWait()
                self.openReader(in: tab)
            }
            let limit = DispatchWorkItem { [weak self, weak tab] in
                guard let self, let tab, self.readerWait != nil else { return }
                self.endReaderWait()
                self.openReader(in: tab)
            }
            readerWaitLimit = limit
            readerWaitTab = tab
            DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: limit)
            return
        }
        openReader(in: tab)
    }

    /// Only a press on the waiting tab cancels the wait.
    static func readerPressCancelsWait(waitingFor: Tab?, selected: Tab?) -> Bool {
        waitingFor != nil && waitingFor === selected
    }

    /// Esc belongs to Reader only when nothing over the article is using it (#918).
    static func readerTakesEscape(inFront: Bool, markedText: Bool) -> Bool { !inFront && !markedText }

    /// The Esc that closes Reader: with you in its half of a split, not the page beside it, nor in a name being typed in
    /// the sidebar. What's in front of it, and mid-word in an input method, have it first.
    func readerTakesEsc(_ event: NSEvent) -> Bool {
        guard event.keyCode == 53, event.window === window, readerHere != nil, !(window?.firstResponder is NSText),
              Self.readerTakesEscape(inFront: escIsForWhatsInFront,
                                     markedText: (window?.firstResponder as? NSTextInputClient)?.hasMarkedText() == true) else { return false }
        // The page's question over the article takes Esc first.
        return !(readerTab?.webView.map { PageDialogSheet.isUp(on: $0) } ?? false)
    }

    private func endReaderWait() {
        readerWait?.cancel()
        readerWait = nil
        readerWaitLimit?.cancel()
        readerWaitLimit = nil
        readerWaitTab = nil
    }

    private func openReader(in tab: Tab) {
        // The tab changed while waiting: skip.
        guard reader == nil, tabManager.selectedTab === tab, let webView = tab.webView,
              let page = Reader.Page(tab: tab, webView: webView) else { return }
        endReaderRead()
        let read = ReaderRead(page: page, tab: tab, webView: webView)
        readerRead = read
        read.task = Task { [weak self, weak read] in
            guard let self else { return }
            let article = await self.readArticle(in: webView)
            // Another read took its place: this answer is for a page Reader no longer waits on.
            guard let read, self.readerRead === read else { return }
            self.readerRead = nil
            // Reader closed, its tab or window closed, or the page moved on: stale.
            guard !Task.isCancelled, read.isCurrent else { return }
            guard let tab = read.tab, let webView = read.webView, self.tabManager.selectedTab === tab, self.reader == nil else { return }
            guard let article else {
                Toast.show(String(localized: "This page doesn’t have an article to read", comment: "Toast when Reader can't find an article on the page."), symbol: "doc.plaintext", duration: 2, in: self)
                return
            }
            self.showReader(article, in: tab, from: page.url, store: webView.configuration.websiteDataStore)
        }
    }

    private func readArticle(in webView: WKWebView) async -> Reader.Article? {
        #if DEBUG
        if let debugReaderArticle { return await debugReaderArticle(webView) }
        #endif
        return await Reader.article(in: webView)
    }

    private func endReaderRead() {
        readerRead?.cancel()
        readerRead = nil
    }

    /// Reader's article was read, or will be, before all of its page was translated: read once more when it is.
    private var readerAwaitsTranslation = false

    /// `tab`'s page was translated, or shows its original again: so does its article, if Reader is up over it.
    private func readAgain(in tab: Tab) {
        guard reader != nil, readerTab === tab, let webView = tab.webView, let page = Reader.Page(tab: tab, webView: webView) else { return }
        endReaderRead()
        let read = ReaderRead(page: page, tab: tab, webView: webView)
        readerRead = read
        read.task = Task { [weak self, weak read] in
            guard let self else { return }
            let article = await self.readArticle(in: webView)
            guard let read, self.readerRead === read else { return }
            self.readerRead = nil
            guard !Task.isCancelled, read.isCurrent, let article else { return }
            self.reader?.replace(article)
        }
    }

    /// Reader over `tab`'s card with `article`, once it's been read from the page.
    func showReader(_ article: Reader.Article, in tab: Tab, from url: URL, store: WKWebsiteDataStore) {
        let view = ReaderView(store: store)
        view.onClose = { [weak self] in self?.closeReader() }
        view.onOptions = { [weak self] in self?.toggleReaderOptions() }
        // The article's links are the page's, wherever they open.
        view.onOpenLink = { [weak self] link in self?.closeReader(); tab.load(link, by: tab.linkSender(wasClicked: true)) }
        view.onPeekLink = { [weak self] link in self?.open(link, disposition: .mini, opener: tab, by: tab.linkSender(wasClicked: true)) }
        view.onBackgroundLink = { [weak self] link in self?.open(link, disposition: .backgroundTab, opener: tab, by: tab.linkSender(wasClicked: true)) }
        view.onForegroundLink = { [weak self] link in
            self?.open(link, disposition: .foregroundTab, opener: tab, allowSwitch: false, by: tab.linkSender(wasClicked: true))
        }
        view.currentSpace = { [weak self] in self?.tabManager.currentSpace }
        view.show(article, from: url, icon: tab.favicon)
        reader = view
        readerTab = tab
        let key = ObjectIdentifier(tab)
        readerAwaitsTranslation = translations.run(for: key) != nil || followingTranslation.contains(key)
        tab.readerWebView = view.webView
        readerURL = url
        let card = readerPane ?? root.card
        readerCard = card
        card.setOverlay(view)
        // Visible from the start (WebKit doesn't paint into a hidden view); the article is local and draws
        // within a few frames, well inside the fade.
        Self.readerTransition(view, entering: true)
        window?.makeFirstResponder(view.webView)
        // Opened again quickly: one listener, never two.
        if let old = readerKeyMonitor { EventMonitors.remove(old) }
        readerKeyMonitor = EventMonitors.add(matching: .keyDown) { [weak self] event in
            guard let self, self.readerTakesEsc(event) else { return event }
            self.closeReader()
            return nil
        }
        updateReaderButton()
        paintTopBar()
        // An open Find follows the article in, and back out to the page.
        findBar.pageChanged()
    }

    /// The pane Reader's page is in now; nil once it's off the screen.
    private var readerPane: PageCardView? {
        readerTab.flatMap(paneIndex).flatMap { root.paneCards.indices.contains($0) ? root.paneCards[$0] : nil }
    }

    /// The panes changed: Reader goes where its page went, and leaves with it.
    private func placeReader() {
        guard let reader else { return }
        guard let card = readerPane else {
            // Its pane is away only while New Split View's bar is open: it waits for it.
            guard newPane != nil, let readerTab, newPane?.before?.contains(readerTab.id) == true else { closeReader(); return }
            readerCard?.setOverlay(nil)
            readerCard = nil
            return
        }
        guard card !== readerCard else { return }
        // Its choices hang under the button that is about to move.
        ReaderOptions.close(for: reader)
        let hadKeys = (window?.firstResponder as? NSView)?.isDescendant(of: reader) == true
        readerCard?.setOverlay(nil)
        card.setOverlay(reader)
        readerCard = card
        if hadKeys { window?.makeFirstResponder(reader.webView) }
    }

    /// The reading page shown now, if Reader is on over the page you're in.
    var readerHere: ReaderView? { readerTab === tabManager.selectedTab ? reader : nil }

    /// Reader's text and colors, under the Aa button in the reading page's top-right corner, its right edge with
    /// the button's and always whole inside the page.
    func toggleReaderOptions() {
        guard let reader = readerHere else { return }
        let overlay = root.overlay
        if !ReaderOptions.isOpen(in: window) { closeFloatingPanels() }
        ReaderOptions.toggle(for: reader, in: overlay) { [weak reader, weak overlay] size in
            guard let reader, let overlay else { return .zero }
            let b = reader.optionsButton.convert(reader.optionsButton.bounds, to: overlay)
            let page = reader.convert(reader.bounds, to: overlay)
            return NSPoint(x: max(page.minX + Tokens.Space.x3, b.maxX - size.width), y: b.maxY + Tokens.Space.x1)
        }
    }

    private func closeReader() {
        endReaderRead()
        guard let view = reader else { return }
        ReaderOptions.close(for: view)
        reader = nil
        readerTab?.readerWebView = nil
        readerTab = nil
        readerURL = nil
        let card = readerCard ?? root.card
        readerCard = nil
        if let monitor = readerKeyMonitor { EventMonitors.remove(monitor) }
        readerKeyMonitor = nil
        Self.readerTransition(view, entering: false) {
            guard card.overlay === view else { view.removeFromSuperview(); return }
            card.setOverlay(nil)
        }
        if pageTakesKeys, let webView = selectedWebView { window?.makeFirstResponder(webView) }
        updateReaderButton()
        paintTopBar()
        findBar.pageChanged()
    }

    /// Reader stands in for the page in place: its paper fades in over `enter` while the text settles up inside it
    /// (the page's own CSS), and fades out over `exit`; with Reduce Motion a crossfade. The view itself never moves
    /// or scales, which stops WebKit drawing into it, nor starts fully transparent (hence 0.01).
    private static func readerTransition(_ view: NSView, entering: Bool, completion: (@MainActor () -> Void)? = nil) {
        if entering { view.alphaValue = 0.01 }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = Tokens.Motion.Role.present.duration(entering: entering) * Tokens.Motion.debugSlowdown
            ctx.timingFunction = Tokens.Motion.easeOut
            view.animator().alphaValue = entering ? 1 : 0.01
        }, completionHandler: Tokens.Motion.completion(completion))
    }

    private func updateReaderButton() {
        // Pressed while Reader is up in this split, as the menu and Site Controls say: a press then closes it.
        sidebar.address.setReader(available: tabManager.selectedTab?.isArticle ?? false, active: isShowingReader)
    }

    private func updateWindowTitle() {
        let tab = tabManager.selectedTab
        // Every title change makes AppKit lay out the title bar again, so skip no-op changes. Setting `representedURL`
        // does too, even to nil, so it's never set: no document icon.
        let title = tab?.displayTitle ?? "Zigzag"
        if window?.title != title { window?.title = title }
        // Lets accessibility clients (1Password, Raycast, Shortcuts) know which page is showing.
        window?.setAccessibilityDocument(tab?.url?.absoluteString)
    }

    /// The standalone Minis this window lists beside Downloads: its profile's, and its own private store's (#304).
    var openMinis: [Tab] { MiniWindowController.switchable(profile: tabManager.profile, privateStore: tabManager.privateStore) }

    /// Minis opened, closed, docked or undocked: the sidebars' Mini button shows how many, or goes.
    private func minisChanged() {
        let count = openMinis.count
        bothSidebars { $0.miniCount = count }
    }

    /// The downloads under way when the sidebars last heard: the check is only for one that has finished since.
    private var underWay: [DownloadItem] = []

    private func downloadsChanged() {
        let manager = DownloadManager.shared
        let mine = manager.items(isPrivate: tabManager.isPrivate)
        let active = mine.filter { $0.state == .downloading }
        let progress = active.isEmpty ? 1 : active.map(\.fractionCompleted).reduce(0, +) / Double(active.count)
        let completed = underWay.contains { $0.state == .finished }
        underWay = active
        bothSidebars { $0.updateDownloads(active: active.count, hasAny: !mine.isEmpty, progress: progress, completed: completed) }
    }

    /// A download done in this window: the panel comes out of the Downloads button on just that file, newest first,
    /// with Show All Downloads for the rest, and tidies itself away a while later (#586). One still flying in is
    /// shown when it lands; nothing opens over the command bar or another panel, or in a window you aren't using.
    private func downloadFinished(_ item: DownloadItem) {
        guard item.isPrivate == tabManager.isPrivate, item.window.map({ $0 === window }) ?? true,
              window?.isKeyWindow == true, !flyingDownloads.contains(item.id) else { return }
        guard !hasFloatingPanel || DownloadsPanel.isOpen(in: window) else { return }
        revealFinished(item)
    }

    #if DEBUG
    /// For a test copy kept behind other apps, whose window is never key: the newest download shown as done.
    func debugRevealFinished() { DownloadManager.shared.items(isPrivate: tabManager.isPrivate).first.map(revealFinished) }
    #endif

    private func revealFinished(_ item: DownloadItem) {
        let sidebarShown = root.chromeSidebarShown || root.isSidebarFloatingVisible
        if !sidebarShown { showFloatingDownloads() }
        sidebar.layoutSubtreeIfNeeded()
        DownloadsPanel.reveal(from: sidebarShown ? sidebar.downloadsAnchor : floatingDownloadsButton, in: self, closingAfter: item, arrival: .pop)
    }

    /// The file's own icon lifts off where you clicked and arcs into the Downloads button, which answers with a
    /// small pulse: you see where it went without a word. With the sidebar hidden, just the pulse is skipped; with
    /// Reduce Motion, just the flight.
    #if DEBUG
    func debugFlyDownload(_ name: String) {
        sidebar.updateDownloads(active: 1, hasAny: true, progress: 0.35)
        flyDownload(DownloadItem(filename: name, sourceURL: nil, isPrivate: false), refresh: false)
    }
    #endif

    /// A landed download opens the panel on it, key window or not (after Ask Each Time's sheet it may not be yet), but
    /// never over another panel or on a row this window doesn't list (#674).
    private func mayRevealStarted(_ item: DownloadItem) -> Bool {
        guard !hasFloatingPanel || DownloadsPanel.isOpen(in: window) else { return false }
        return DownloadManager.shared.items(isPrivate: tabManager.isPrivate).contains { $0 === item }
    }

    /// Downloads on their way to the button: one that finishes mid-flight waits for the landing before it's announced.
    private(set) var flyingDownloads: Set<UUID> = []

    private func flyDownload(_ item: DownloadItem, refresh: Bool = true) {
        if refresh { downloadsChanged() }
        sidebar.layoutSubtreeIfNeeded()
        let overlay = root.overlay
        guard let host = overlay.layer, let window else { return }
        let sidebarShown = root.chromeSidebarShown || root.isSidebarFloatingVisible
        // Sidebar hidden: its Downloads button stands in at the same corner, and the download flies there.
        if !sidebarShown { showFloatingDownloads() }
        let target = sidebarShown ? sidebar.downloadsAnchor : floatingDownloadsButton
        // The landing is one moment: the file goes into the button and the panel opens out of it, showing the file
        // come in, and tidies itself away a while after it's done. The ring on the button says the rest.
        let land = { [weak self] in
            guard let self else { return }
            if refresh, self.mayRevealStarted(item) {
                DownloadsPanel.reveal(from: target, in: self, closingAfter: item)
            } else if !sidebarShown, !DownloadsPanel.isOpen(in: self.window) {
                // Nothing opened from it: it stays a moment so you see where the file went, then goes.
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.hideFloatingDownloads() }
            }
        }
        let ext = (item.filename as NSString).pathExtension
        let icon = NSWorkspace.shared.icon(for: UTType(filenameExtension: ext) ?? .data)
        fly(icon: icon, overlay: overlay, host: host, target: target) { [weak self] in
            self?.flyingDownloads.insert(item.id)
        } land: { [weak self] in
            self?.flyingDownloads.remove(item.id)
            land()
        }
    }

    /// Whether a handoff attempted in `source` flies in this window (#698): only in the window its rule ran in, and
    /// only in the same kind of browsing, so a private handoff's flight never shows in a normal window or the reverse.
    /// One that names no window flies as a download with none does.
    static func showsHandoffFlight(from source: NSWindow?, isPrivate: Bool, in window: NSWindow?,
                                   privateWindow: Bool) -> Bool {
        isPrivate == privateWindow && (source == nil || source === window)
    }

    /// A URL handoff has no download, so nothing flies for it as Zigzag works; it is the one handoff that must be
    /// shown leaving (#698). The link glyph — what the row draws for a handed-off link — arcs to the Downloads button
    /// as it is attempted. The record is made only once the handoff succeeds, after this starts, so the landing opens
    /// the panel on the row only if it is there by then, and otherwise just pulses as a download's does.
    private func flyHandoff(_ request: DownloadHandoff.Request) {
        sidebar.layoutSubtreeIfNeeded()
        let overlay = root.overlay
        guard let host = overlay.layer, let window else { return }
        let sidebarShown = root.chromeSidebarShown || root.isSidebarFloatingVisible
        if !sidebarShown { showFloatingDownloads() }
        let target = sidebarShown ? sidebar.downloadsAnchor : floatingDownloadsButton
        let land = { [weak self] in
            guard let self else { return }
            let record = self.handoffRecord(for: request)
            if let record, self.mayRevealStarted(record) {
                DownloadsPanel.reveal(from: target, in: self, closingAfter: record)
                return
            }
            // No row to open on (yet, or ever, for one that failed): the ring says something was attempted.
            if record == nil { self.bothSidebars { $0.pulseDownloads() } }
            if !sidebarShown, !DownloadsPanel.isOpen(in: self.window) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.hideFloatingDownloads() }
            }
        }
        // The same glyph the panel row draws for a handed-off link, at the size a file's icon flies.
        let size: CGFloat = 44
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .regular)
            .applying(.init(paletteColors: [Tokens.Color.textSecondary]))
        let glyph = NSImage(systemSymbolName: "link", accessibilityDescription: nil)?
            .withSymbolConfiguration(config) ?? NSImage()
        fly(icon: glyph, overlay: overlay, host: host, target: target) { [weak self] in
            self?.flyingHandoffs.insert(request.url.absoluteString)
        } land: { [weak self] in
            self?.flyingHandoffs.remove(request.url.absoluteString)
            land()
        }
    }

    /// The row a handoff just made for this request, if it is listed here: a URL handoff's record has no file, so it
    /// is the `.handedOff` row for the same link, made in the same window.
    private func handoffRecord(for request: DownloadHandoff.Request) -> DownloadItem? {
        DownloadManager.shared.items(isPrivate: request.isPrivate).first {
            $0.state == .handedOff && $0.destination == nil && $0.sourceURL == request.url
                && ($0.window == nil || $0.window === request.window)
        }
    }

    /// Handoffs on their way to the button, by their link: a second attempt for the same one doesn't fly again.
    private(set) var flyingHandoffs: Set<String> = []

    /// The arc itself, shared by a download's file and a handoff's link. With Reduce Motion nothing flies: it lands
    /// at once, so the panel still opens.
    private func fly(icon: NSImage, overlay: NSView, host: CALayer, target: NSView,
                     started: @escaping () -> Void, land: @escaping () -> Void) {
        guard !Tokens.Motion.reduceMotion else { land(); return }
        let card = root.cardFrame
        // From the pointer if it's over the page, otherwise the middle of the page.
        let mouse = overlay.convert(window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil)
        let start = card.contains(mouse) ? mouse : NSPoint(x: card.midX, y: card.midY)
        floatingDownloads.layoutSubtreeIfNeeded()
        let end: NSPoint = !target.isHiddenOrHasHiddenAncestor
            ? overlay.convert(NSPoint(x: target.bounds.midX, y: target.bounds.midY), from: target)
            : NSPoint(x: card.minX + 24, y: card.maxY - 24)
        let size: CGFloat = 56
        let flyer = CALayer()
        flyer.contents = icon
        flyer.contentsGravity = .resizeAspect
        flyer.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        flyer.position = end
        flyer.zPosition = 2000
        // Carried, like a row picked up: the small carry shadow.
        flyer.shadowColor = NSColor.black.cgColor
        flyer.shadowOpacity = 0.14
        flyer.shadowRadius = Tokens.Shadow.carryRadius
        flyer.shadowOffset = CGSize(width: 0, height: Tokens.Shadow.carryDrop)
        flyer.opacity = 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        host.addSublayer(flyer)
        CATransaction.commit()
        // A throw, like a ball: it slows as it rises, hangs at the top for a beat, and speeds up as it drops into
        // the button. Sampled from a real parabola in time, so the speed comes from the arc itself.
        // High enough to read as a throw, never off the top of the page.
        // Started right at the page's top, it still rises a little, so the arc stays an arc.
        let topY = min(min(start.y, end.y) - 40, max(card.minY + 40, min(start.y, end.y) - max(200, min(340, abs(end.x - start.x) * 0.4 + 140))))
        let drop = end.y - start.y, rise = start.y - topY
        // y(t) = a·t² + b·t + y0 through both ends, with its highest point at topY (y grows downward).
        let a = ((2 * drop + 4 * rise) + max(0, (2 * drop + 4 * rise) * (2 * drop + 4 * rise) - 4 * drop * drop).squareRoot()) / 2
        let b = drop - a
        let samples = 36
        var points: [NSValue] = []
        for i in 0...samples {
            let t = CGFloat(i) / CGFloat(samples)
            // Sideways it eases a little, so the throw leaves quickly and settles straight down into the button.
            let side = 1 - pow(1 - t, 1.25)
            points.append(NSValue(point: NSPoint(x: start.x + (end.x - start.x) * side, y: start.y + b * t + a * t * t)))
        }
        // Slow and high, like Arc's: a lob you watch all the way down (`Motion.flight`), the one movement allowed past
        // `large` because it crosses the whole window. The parabola is sampled evenly in time, so its own shape sets
        // the speed: slowing as it rises, hanging at the top, quickening as it drops in.
        let duration = Tokens.Motion.flight * Tokens.Motion.debugSlowdown
        let move = CAKeyframeAnimation(keyPath: "position")
        move.values = points
        move.calculationMode = .linear
        move.timingFunction = CAMediaTimingFunction(name: .linear)
        let scale = CAKeyframeAnimation(keyPath: "transform.scale")
        // Grows to its size as it leaves and shrinks into the button: no overshoot, no tilt.
        scale.values = [0.6, 1.0, 0.5]
        scale.keyTimes = [0, 0.3, 1]
        scale.timingFunctions = [Tokens.Motion.easeOut, CAMediaTimingFunction(name: .linear)]
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 1, 1]
        fade.keyTimes = [0, 0.1, 0.9, 1]
        let group = CAAnimationGroup()
        group.animations = [move, scale, fade]
        group.duration = duration
        started()
        CATransaction.begin()
        CATransaction.setCompletionBlock {
            Tokens.Motion.withoutAnimation { flyer.removeFromSuperlayer() }
            land()
        }
        flyer.add(group, forKey: "fly")
        CATransaction.commit()
    }

    // MARK: Traffic lights

    private var trafficLightsPicture: NSImage?
    #if DEBUG
    var debugTrafficLightsPicture: NSImage? { trafficLightsPicture }
    #endif
    /// Until this moment the sidebar is visually sliding, and the real traffic lights stay hidden.
    private var slideEndsAt = Date.distantPast
    private var isSliding: Bool { Date() < slideEndsAt || sidebarPulled }
    /// While a finger has the sidebar's card, it moves with the finger: the lights' picture rides in it as in a slide.
    private var sidebarPulled = false
    /// Until this moment the sidebar slides under the bar above the page with the lights staying put: its toggle
    /// stays put with them, in the bar, and the sidebar's own (riding with it) is out of sight.
    private var toggleHeldUntil = Date.distantPast
    private var holdsToggle: Bool { Date() < toggleHeldUntil }

    /// While the sidebar slides, the real buttons hide and their picture moves with the sidebar.
    /// Visibility is recomputed from the clock, so nothing can leave the buttons stuck hidden.
    private func sidebarSliding(_ duration: TimeInterval) {
        if !browserWindow.trafficLightsHidden, let image = browserWindow.trafficLightsImage() { trafficLightsPicture = image }
        sidebarMovingUntil = duration > 0 ? Date().addingTimeInterval(duration) : .distantPast
        if !root.isSidebarFloatingVisible { resumeTitlebarRestore() }
        // Docked and in the bar above the page, the lights are in the same spot: they stay put while the sidebar
        // slides out from under them or back, and go straight back to it as the floating sidebar leaves.
        // Beside a sidebar on the right they're in the bar holding the address the whole time, slid out or not; with
        // only a page's tools there, they ride in the sidebar at the window's other edge, and go with it.
        let barKeepsLights = root.sidebarOnRight && root.barHoldsAddress
        // In the bar before and after, as beside the shorter card: they stay put.
        // Framed, the bar's spot is further in than the docked one (#727): they ride with the sidebar instead.
        // Folding to icons or back (#737), the sidebar never leaves: the lights go straight to their new place.
        let stays = root.isRefolding
            || root.chromeBarShown && (barKeepsLights || (!root.sidebarOnRight && !root.isSidebarFloatingVisible && !root.barLightsFramed)
                                       || (lightsInBar && lightsGoInBar))
        // On either side the bar's toggle is where the sidebar's lands (on the right, both at the window's right end).
        if stays, duration > 0 {
            toggleHeldUntil = Date().addingTimeInterval(duration)
            DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.01) { [weak self] in self?.layoutTrafficLights() }
        }
        guard duration > 0, !stays else { slideEndsAt = .distantPast; layoutTrafficLights(); return }
        slideEndsAt = Date().addingTimeInterval(duration)
        layoutTrafficLights()
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.01) { [weak self] in self?.layoutTrafficLights() }
    }

    func layoutTrafficLights() {
        let window = browserWindow
        let metrics = window.chromeMetrics
        let floating = root.isSidebarFloatingVisible
        // The whole sidebar; folded (#737) the lights stand in the column, widened too (#1010), or in the bar as with
        // it hidden.
        let docked = root.showsWholeSidebar
        let folded = root.isFolded
        let sliding = isSliding
        // The picture shows only mid-slide, and only when the sidebar is (or is becoming) visible.
        // Not in full screen: the lights live in the title bar that comes down with the menu bar there, so a picture of
        // them on the sliding sidebar would only flash and vanish.
        let fullScreen = window.styleMask.contains(.fullScreen)
        // With the sidebar hidden, the bar above the page keeps them at its leading end, where they'd be docked.
        // Beside a sidebar on the right, the bar holding the address keeps them there always: the window's top left.
        // Without it they're in the sidebar's top row on either side, the page running up to the top as on the left
        // (#166), and a bar there for a page's tools alone leaves them be, as on the left.
        let onRight = root.sidebarOnRight
        let barKeepsLights = onRight && root.barHoldsAddress
        // An Autohide bar takes them with it as it goes (#359); the shorter card (#538) leaves them in the bar.
        let short = BrowserRootView.shortFloatingSidebar && !docked
        let inBar = lightsGoInBar
        lightsInBar = inBar
        // Without the bar the shorter card has them in its top row, as the full-height one does (#728).
        let shortCard = short && !inBar
        let room = short && inBar ? 0 : Self.trafficLightRoom(fullScreen: fullScreen, barKeepsLights: barKeepsLights, width: metrics.trafficLightsWidth)
        // Their room in the sidebar's row comes at once as it slides out, and goes only once it's out of sight, so
        // nothing in the row moves while it's on screen; until then their picture rides in it.
        if switchingSides || !(sliding && room < sidebar.trafficLightsWidth) { sidebar.trafficLightsWidth = folded && (inBar || fullScreen) ? 0 : room }
        sidebar.showTrafficLightsPicture(sliding && !fullScreen && sidebar.trafficLightsWidth > 0 ? trafficLightsPicture : nil)
        // A finger in use with the sidebar hidden: they show with its toggle, where the docked sidebar has them.
        let withGrabber = !root.isImmersive && root.grabberPlace == .lights && !docked && !floating && !inBar && !folded
        // The column has them only with the address in it: away with an Autohide bar, they'd come down on its tiles.
        window.trafficLightsHidden = sliding || !(docked || floating || inBar || withGrabber || columnKeepsControls)
        let container = root.sidebarContainer.frame
        let lightHeight = metrics.trafficLightHeight
        sidebar.trafficLightSide = lightHeight
        sidebar.trafficLightsStack = metrics.trafficLightsWidth
        // Docked, from where the docked sidebar starts: the window's left edge, or on the right its width in from the
        // right edge.
        let dockedMinX = onRight ? root.bounds.width - root.dockedWidth : 0
        // Put away, the shorter card leaves them where they dock, so the title bar keeps its height.
        let atDock = docked || withGrabber || (shortCard && !floating) || folded
        let barLightsX = root.barLightsX(lightHeight: lightHeight)
        // Folded to icons, one above the other down the column's middle (#737).
        let stacked = columnKeepsControls && !inBar && !fullScreen
        let iconWidth = Tokens.Sidebar.foldedWidth
        let iconX = onRight ? root.bounds.width - iconWidth : 0
        window.trafficLightsColumn = stacked ? (x: iconX, width: iconWidth) : nil
        // The bar starts where the folded column ends; widened, the column starts at its container's edge.
        let x = inBar ? root.topBarFrame.minX + barLightsX : stacked ? iconX + round((iconWidth - lightHeight) / 2)
            : (atDock && !(folded && floating) ? dockedMinX : container.minX) + metrics.lightsX
        // In the bar, on its middle line, wherever the bar starts or Autohide has it: not the sidebar's line, which is
        // still the docked one while it slides away.
        let center = inBar ? root.barTop + root.topBarGeometry.midY : (atDock ? 0 : container.minY) + sidebar.trafficLightCenterY
        let y = center - lightHeight / 2
        window.trafficLightOrigin = NSPoint(x: x, y: y)
        // Not for the folded column, which widens with the lights where they are (#1010).
        if !sliding, !folded, docked || floating || inBar, let image = window.trafficLightsImage() { trafficLightsPicture = image }
        // The lights' room in the bar stays while the sidebar floats over it, so nothing in the bar moves as it does.
        // In full screen it's there only while they're down with the menu bar (#542).
        root.topBar.chrome = WindowChromeMetrics(lightsX: barLightsX,
                                                 trafficLightsWidth: Self.barTrafficLightRoom(barShown: root.chromeBarShown, docked: docked || columnKeepsControls,
                                                                                              barKeepsLights: barKeepsLights,
                                                                                              onScreen: window.trafficLightsOnScreen,
                                                                                              width: metrics.trafficLightsWidth),
                                                 trafficLightHeight: metrics.trafficLightHeight)
        // With the sidebar hidden its toggle goes with it, so the bar above the page has one of its own. While the
        // sidebar slides back in, the bar's stays where the sidebar's lands, and the sidebar's shows once it's there.
        let held = root.chromeBarShown && holdsToggle
        root.topBar.showsSidebarButton = root.chromeBarShown && !docked && !columnKeepsControls && !root.isImmersive
        root.topBar.sidebarOnRight = onRight
        sidebar.isOnRight = onRight
        // The sidebar's own, where the docked sidebar puts it.
        root.topBar.heldSidebarButtonOrigin = held && docked
            ? NSPoint(x: dockedMinX + sidebar.sidebarButton.frame.minX, y: sidebar.trafficLightCenterY - SidebarView.toolbarButton / 2) : nil
        sidebar.sidebarButton.alphaValue = held ? 0 : 1
        sidebar.sidebarButton.toolTip = Shortcuts.tooltip(docked ? String(localized: "Hide Sidebar", comment: "Tooltip of the sidebar button while the sidebar shows.")
                                                                  : String(localized: "Show Sidebar", comment: "Tooltip of the sidebar button while the sidebar is hidden."),
                                                           for: #selector(toggleBrowserSidebar(_:)))
        root.topBar.sidebarButton.toolTip = Shortcuts.tooltip(String(localized: "Show Sidebar", comment: "Tooltip of the sidebar button while the sidebar is hidden."),
                                                              for: #selector(toggleBrowserSidebar(_:)))
        sidebar.backButton.toolTip = Shortcuts.tooltip(String(localized: "Back", comment: "Tooltip of the sidebar's back button."), for: #selector(goBack(_:)))
        sidebar.forwardButton.toolTip = Shortcuts.tooltip(String(localized: "Forward", comment: "Tooltip of the sidebar's forward button."), for: #selector(goForward(_:)))
        sidebar.reloadButton.toolTip = SidebarView.reloadTip(loading: selectedTab?.isLoading ?? false)
        sidebar.downloadsButton.toolTip = Shortcuts.tooltip(String(localized: "Downloads", comment: "Tooltip of the sidebar's downloads button."), for: #selector(showDownloads(_:)))
        sidebar.sidebarButton.isSelected = false
        root.grabber.button.toolTip = root.topBar.sidebarButton.toolTip
        root.attachTitlebarPull()
        if root.isGrabberShown { root.placeGrabber() }
    }

    func windowDidResize(_ notification: Notification) { layoutTrafficLights(); onStateChange?() }
    func windowDidMove(_ notification: Notification) { onStateChange?() }
    func windowDidChangeScreen(_ notification: Notification) {
        root.needsLayout = true
        root.layoutSubtreeIfNeeded()
        layoutTrafficLights()
        onStateChange?()
    }
    func windowDidEndLiveResize(_ notification: Notification) { layoutTrafficLights() }

    // MARK: Full screen in the page (#462)

    /// A page's full screen is the browser's: The Page fills the page's area and leaves the window alone; The Whole
    /// Screen fills that and takes the browser into its own space, with the chrome out of the way. The page never
    /// takes the screen by itself; only the expand button hands it to WebKit's own full screen.
    func tab(_ tab: Tab, pageFullScreenChanged on: Bool) {
        guard on else {
            if tab === pageFullScreenTab { endWholeScreen() }
            return
        }
        // AI apps' pages only ever fill the page: nothing of theirs takes your screen.
        guard !tab.profile.isHeadless else { return }
        let onScreen = tabManager.selectedTab.map { tabManager.panes(of: $0).contains { $0 === tab } } ?? false
        switch Self.pageFullScreenGoes(fill: PageFullScreen.fills(for: tab.url), onScreen: onScreen, inSplit: tabManager.split(for: tab) != nil) {
        case .page: break
        case .browserSpace: beginWholeScreen(tab)
        case .webKit: PageFullScreen.handToWebKit(tab)
        }
    }

    enum PageFullScreenPlace: Equatable { case page, browserSpace, webKit }

    /// Where a page's request goes. The Whole Screen takes the browser's space for a page on its own; a page in a
    /// split fills its pane; one not on screen here (in the mini player) gets WebKit's own full screen, as before.
    nonisolated static func pageFullScreenGoes(fill: PageFullScreen.Fill, onScreen: Bool, inSplit: Bool) -> PageFullScreenPlace {
        guard fill == .screen else { return .page }
        guard onScreen else { return .webKit }
        return inSplit ? .page : .browserSpace
    }

    /// Whether The Whole Screen has to give the browser's space back: the page is no longer the one on screen, or it
    /// is in a split now. A split keeps the page's fill, in its pane; a page that leaves takes its full screen with it.
    nonisolated static func wholeScreenEnds(selectedIsFull: Bool, inSplit: Bool) -> Bool {
        !selectedIsFull || inSplit
    }

    /// Whether the address belongs in the bar above the page: when Settings › Appearance says so, and always while the
    /// page has The Whole Screen (#462).
    nonisolated static func addressBelongsInBar(abovePage: Bool, wholeScreen: Bool) -> Bool {
        abovePage || wholeScreen
    }

    /// The page has The Whole Screen: a windowed browser enters its full-screen space for the duration. The chrome
    /// gets out of the way and comes back from the top. A browser already in a space stays in it.
    private func beginWholeScreen(_ tab: Tab) {
        // On its way out of full screen: the page fills the window, as The Page.
        guard pageFullScreenTab == nil, tab.isInPageFullScreen, browserWindow.fullScreenPhase != .exiting else { return }
        pageFullScreenTab = tab
        root.isImmersive = true
        placeAddress()
        showTopBar()
        // The browser's own space, not a second one for the page. The system gives the windowed frame back.
        if Self.wholeScreenTakesSpace(phase: browserWindow.fullScreenPhase, inFullScreen: browserWindow.styleMask.contains(.fullScreen)) {
            pageFullScreenAskedForSpace = true
            browserWindow.toggleFullScreen(nil)
        }
        layoutTrafficLights()
    }

    /// Whether The Whole Screen enters the browser's space: only from a window that isn't in one or on its way.
    static func wholeScreenTakesSpace(phase: FullScreenPhase, inFullScreen: Bool) -> Bool {
        phase == .windowed && !inFullScreen
    }

    /// The page holds the browser's space, as WebKit's full screen would.
    func hasWholeScreen(_ tab: Tab) -> Bool { pageFullScreenTab === tab }

    /// What a session keeps: a space the page took is the page's, not the window's.
    var savesFullScreen: Bool { Self.savesFullScreen(inFullScreen: browserWindow.styleMask.contains(.fullScreen), pageTookSpace: pageFullScreenAskedForSpace) }

    nonisolated static func savesFullScreen(inFullScreen: Bool, pageTookSpace: Bool) -> Bool { inFullScreen && !pageTookSpace }

    /// Leaving puts the chrome back. If the page took the browser into its space, leaving the page leaves the space,
    /// and macOS gives the window back; one already in a space stays there.
    private func endWholeScreen() {
        guard pageFullScreenTab != nil else { return }
        pageFullScreenTab = nil
        root.isImmersive = false
        placeAddress()
        showTopBar()
        layoutTrafficLights()
        guard pageFullScreenAskedForSpace else { return }
        switch browserWindow.fullScreenPhase {
        case .fullScreen:
            pageFullScreenAskedForSpace = false
            browserWindow.toggleFullScreen(nil)
        case .entering:
            // The space is still coming: leave it as soon as it has arrived.
            pageFullScreenAskedForSpace = false
            pageFullScreenExitAfterEnter = true
        case .windowed, .exiting:
            pageFullScreenAskedForSpace = false
        }
    }

    /// The expand button: the one explicit hand-off to WebKit's own full screen. From The Page it goes straight
    /// there; from The Whole Screen the browser's space is given back first, so WebKit does not open a window inside
    /// a space the browser made for the page.
    func tabDidAskToExpandFullScreen(_ tab: Tab) {
        guard tab === tabManager.selectedTab, tab.isInPageFullScreen, !tab.profile.isHeadless else { return }
        if tab === pageFullScreenTab, pageFullScreenAskedForSpace, browserWindow.fullScreenPhase != .windowed {
            pageFullScreenNativeAfterSpace = tab
            endWholeScreen()
        } else {
            PageFullScreen.expand(tab)
        }
    }

    /// The split ended (or began), the tab changed, or the setting did: a page that was in The Whole Screen and is
    /// no longer alone leaves the space. Only the page's own request takes it.
    private func updatePageFullScreenForLayout() {
        // Closed as the last page here: nothing else would give the space back.
        guard let tab = tabManager.selectedTab else { endWholeScreen(); return }
        if let full = pageFullScreenTab, tabManager.isShownElsewhere(full)
            || Self.wholeScreenEnds(selectedIsFull: tab === full, inSplit: tabManager.split(for: tab) != nil) {
            // A page that leaves the screen takes its full screen with it; a split keeps the fill in its pane, and so
            // does another window that shows the page now (#162).
            if paneIndex(of: full) == nil { PageFullScreen.exit(full) }
            endWholeScreen()
        }
        if let full = pageFullScreenTab, full === tab, PageFullScreen.fills(for: tab.url) == .page {
            // The setting or the site changed under the page: The Whole Screen becomes The Page.
            endWholeScreen()
        }
    }

    /// The room the lights take in the sidebar's top row. In full screen they are in the title bar, not the sidebar,
    /// so the sidebar keeps none for them (#462).
    nonisolated static func trafficLightRoom(fullScreen: Bool, barKeepsLights: Bool, width: CGFloat) -> CGFloat {
        fullScreen || barKeepsLights ? 0 : width
    }

    /// The lights' room at the bar's leading end: none while they're elsewhere or off screen (#542).
    nonisolated static func barTrafficLightRoom(barShown: Bool, docked: Bool, barKeepsLights: Bool, onScreen: Bool, width: CGFloat) -> CGFloat {
        barShown && (!docked || barKeepsLights) && onScreen ? width : 0
    }

    /// The lights sat in the bar at the last layout.
    private var lightsInBar = false

    /// Under a bar for a page's tools alone (Developer Mode's) the folded column keeps its lights and controls, as the
    /// whole sidebar does; the bar has its own only with the address.
    private var columnKeepsControls: Bool { root.isFolded && !root.barHoldsAddress }

    /// Whether the lights go in the bar now.
    private var lightsGoInBar: Bool {
        // The folded column widened keeps them where the column has them (#1010).
        let docked = root.showsWholeSidebar || columnKeepsControls, floating = root.isSidebarFloatingVisible && !root.isFolded
        let barKeepsLights = root.sidebarOnRight && root.barHoldsAddress
        return root.barOnScreen && (barKeepsLights || (!docked && (!floating || BrowserRootView.shortFloatingSidebar)))
    }

    /// The lights came on or off screen: the bar's controls glide to their new place.
    private func trafficLightsOnScreenChanged() {
        guard !browserWindow.fullScreenPhase.isMoving else { return }
        let titlebarShown = browserWindow.isFullScreenTitlebarShown
        if titlebarShown != fullScreenTitlebarWasShown { fullScreenTitlebarVisibilityChanged(titlebarShown) }
        let old = root.topBar.controlPositions
        let width = root.topBar.trafficLightsWidth
        layoutTrafficLights()
        guard root.topBar.trafficLightsWidth != width, root.barOnScreen else { return }
        root.topBar.layoutSubtreeIfNeeded()
        root.topBar.slideControls(from: old, curve: Tokens.Motion.gentle)
    }

    /// AppKit's full-screen title bar came down with the menu bar (`shown`) or went back up. An Autohide bar that
    /// was away returns with it, and goes away with it again unless the person brought it back (#1083).
    func fullScreenTitlebarVisibilityChanged(_ shown: Bool) {
        fullScreenTitlebarWasShown = shown
        guard root.autohidesBar, root.barHoldsAddress, root.showsTopBar, !root.isImmersive else { return }
        if shown {
            for index in 0..<root.autohidePaneCount {
                let offset = root.autohideOffset(at: index)
                guard offset > 0.01 else { continue }
                if titlebarRevealedBars[index] == nil { titlebarRevealedBars[index] = offset }
                reveal(pane: index, keepingContent: true, forTitlebar: true)
            }
        } else if isSidebarSliding() {
            // The title bar can leave partway through a slide that began before the menu opened.
            resumeTitlebarRestore()
        } else {
            restoreTitlebarRevealedBars()
        }
    }

    /// A sheet or sidebar can outlast the title bar. Wait for its layout to finish before moving the page.
    private func resumeTitlebarRestore() {
        guard !titlebarRevealedBars.isEmpty, !fullScreenTitlebarWasShown else { return }
        let remaining = max(0, sidebarMovingUntil.timeIntervalSinceNow)
        DispatchQueue.main.asyncAfter(deadline: .now() + remaining) { [weak self] in self?.restoreTitlebarRevealedBars() }
    }

    func windowDidEndSheet(_ notification: Notification) { resumeTitlebarRestore() }

    private func restoreTitlebarRevealedBars() {
        guard !titlebarRevealedBars.isEmpty, !fullScreenTitlebarWasShown, !windowClosed, !autohideHeld else { return }
        let bars = titlebarRevealedBars
        titlebarRevealedBars.removeAll()
        for (index, offset) in bars where index < root.autohidePaneCount && root.autohideOffset(at: index) <= 0.01 {
            // A pending settle may have fired while the menu held the bar fully open.
            let state = autohidePanes[index]
            let held = state?.gestureActive == true || state?.dragging == true
            let target = held ? offset : Self.settledOffset(offset, travel: root.autohideTravel(at: index))
            moveBarOnItsOwn(to: target, inPane: index, animated: true)
        }
    }

    /// Where a window opened from this one goes: a step on from it, like every Mac app. From full screen, from where it
    /// was before.
    var nextWindowFrame: NSRect? {
        guard let window else { return nil }
        let frame = window.styleMask.contains(.fullScreen) ? windowedFrame : window.frame
        return frame.map { WindowPlace.next(after: $0, in: WindowPlace.areas) }
    }

    /// The window's place before it went full screen: what's saved, so leaving full screen after a relaunch gives
    /// back the window you had, not one the size of the screen.
    private(set) var windowedFrame: NSRect?

    /// In full screen the traffic lights come down with the menu bar, in AppKit's title bar. That bar stays
    /// transparent, so they sit on the bar above the page rather than on a bar of the system's own.
    func windowWillEnterFullScreen(_ notification: Notification) {
        root.hideTopBarPeek()
        windowedFrame = window?.frame
        fullScreenChanged(.willEnter)
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        DebugRecording.record(.windowFullScreenEntered, site: tabManager.selectedTab?.url?.host(), isPrivate: tabManager.isPrivate)
        fullScreenChanged(.didEnter)
        // The page left while the space was coming: give the window back now that it has arrived, unless another
        // page has taken it in the meantime, which then owns the space.
        if pageFullScreenExitAfterEnter {
            pageFullScreenExitAfterEnter = false
            if pageFullScreenTab != nil {
                pageFullScreenAskedForSpace = true
            } else {
                browserWindow.toggleFullScreen(nil)
            }
        }
    }

    /// macOS gave up on full screen: the window is as it was, so its title bar and buttons are too (#401).
    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        DebugRecording.record(.windowFullScreenFailed, "enter", site: tabManager.selectedTab?.url?.host(), isPrivate: tabManager.isPrivate)
        Diagnostics.note("Full screen didn't start")
        windowedFrame = nil
        pageFullScreenAskedForSpace = false
        pageFullScreenExitAfterEnter = false
        // The space never came: the chrome comes back and the page keeps its fill in the window.
        endWholeScreen()
        fullScreenChanged(.didFailToEnter)
        inPageMini.fullScreenTransitionFailed()
        linkPreview?.controller?.parentFullScreenTransitionFailed()
        // The browser's space never came: the page can still go to WebKit's own full screen.
        if let tab = pageFullScreenNativeAfterSpace {
            pageFullScreenNativeAfterSpace = nil
            if tab === tabManager.selectedTab { PageFullScreen.expand(tab) }
        }
    }

    func windowWillExitFullScreen(_ notification: Notification) { fullScreenChanged(.willExit) }

    func windowDidExitFullScreen(_ notification: Notification) {
        DebugRecording.record(.windowFullScreenExited, site: tabManager.selectedTab?.url?.host(), isPrivate: tabManager.isPrivate)
        windowedFrame = nil
        // Leaving the space takes the page out of full screen too: the window is back, with its chrome.
        pageFullScreenAskedForSpace = false
        pageFullScreenExitAfterEnter = false
        if let tab = pageFullScreenTab {
            PageFullScreen.exit(tab)
            endWholeScreen()
        }
        fullScreenChanged(.didExit)
        // The expand button asked for WebKit's own full screen: the browser's space is back, so the hand-off goes.
        if let tab = pageFullScreenNativeAfterSpace {
            pageFullScreenNativeAfterSpace = nil
            if tab === tabManager.selectedTab { PageFullScreen.expand(tab) }
        }
    }

    func windowDidFailToExitFullScreen(_ window: NSWindow) {
        DebugRecording.record(.windowFullScreenFailed, "exit", site: tabManager.selectedTab?.url?.host(), isPrivate: tabManager.isPrivate)
        Diagnostics.note("Full screen didn't end")
        pageFullScreenNativeAfterSpace = nil
        fullScreenChanged(.didFailToExit)
        inPageMini.fullScreenTransitionFailed()
        linkPreview?.controller?.parentFullScreenTransitionFailed()
    }

    /// One place for the title bar through full screen: what each phase wants, and the buttons laid out once AppKit
    /// is done moving them.
    private func fullScreenChanged(_ event: FullScreenPhase.Event) {
        let phase = browserWindow.fullScreenPhase.after(event)
        browserWindow.fullScreenPhase = phase
        if browserWindow.titlebarAppearsTransparent != phase.titlebarAppearsTransparent {
            browserWindow.titlebarAppearsTransparent = phase.titlebarAppearsTransparent
        }
        // Keep the temporary reveal through an attempted exit. If it fails, the lights may already be gone.
        if event == .willEnter || event == .didExit || event == .didFailToEnter {
            titlebarRevealedBars.removeAll()
            fullScreenTitlebarWasShown = false
        }
        if BrowserRootView.topBarCollapsed || root.isRevealingCollapsedTopBar { placeAddress() }
        guard !phase.isMoving else { return }
        trafficLightsOnScreenChanged()
        root.needsLayout = true
    }
    func windowDidResignKey(_ notification: Notification) {
        (window?.firstResponder as? VimNavigationView)?.dismiss()
        root.hideTopBarPeek()
        updateHandoff()
        switcher.windowResignedKey()
        spaceSwitcher.windowResignedKey()
        if root.isImmersive { root.hideTopBar() }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        updateHandoff()
        // Brand moments in other windows (Settings, Passwords) follow the space in front.
        Brand.themeChanged.send(())
        layoutTrafficLights()
        WindowManager.shared.windowBecameKey(self)
        EdgeSidebar.shared.noteFocused(self)
    }

    /// Set as the window closes, for what holds on to this controller past that (Zigzag Mini's source).
    private(set) var windowClosed = false

    /// Whether the window is watching for Esc over a docked Mini, for the off path's sake.
    var hasInPageMiniEscMonitor: Bool { inPageMiniEscMonitor != nil }

    /// Whether the keys are the page's: a docked Mini takes Esc from the page, but the sidebar's picked rows, its
    /// fields and the command bar have Esc's own work to do, so it leaves those to them.
    var inPageMiniPageHasKeyboard: Bool {
        guard let window, let focused = window.firstResponder as? NSView else { return false }
        return root.paneCards.contains { card in
            guard let webView = card.webView else { return false }
            return focused === webView || focused.isDescendant(of: webView)
        }
    }

    private func inPageMiniRecordChanged() {
        if inPageMini.record == nil { removeInPageMiniEscMonitor() } else { installInPageMiniEscMonitor() }
    }

    private func installInPageMiniEscMonitor() {
        guard inPageMiniEscMonitor == nil else { return }
        inPageMiniEscMonitor = EventMonitors.add(matching: .keyDown) { [weak self] event in
            guard let self, event.keyCode == 53, !event.isARepeat,
                  event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
                  self.window?.isKeyWindow == true, self.inPageMini.record != nil,
                  self.inPageMiniPageHasKeyboard, !self.escIsForWhatsInFront else { return event }
            return self.inPageMini.escapePressed(event) ? nil : event
        }
    }

    private func removeInPageMiniEscMonitor() {
        if let monitor = inPageMiniEscMonitor { EventMonitors.remove(monitor) }
        inPageMiniEscMonitor = nil
    }

    /// Closing the AI apps' window while they work hides it again instead (Headless). The pages that close with the
    /// window are asked first, as closing each alone would; Stay keeps it open.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !Headless.parksInsteadOfClosing(self) else { return false }
        var answered: Bool?
        var waiting = false
        Tab.askToLeave(pagesClosing(with: sender)) { leaves in
            guard waiting else { answered = leaves; return }
            if leaves, !self.windowClosed { sender.close() }
        }
        if let answered { return answered }
        waiting = true
        return false
    }

    /// The Mini over the page first, as it would cover a tab's question, then the tabs no other window shows. A private
    /// window's own Minis and pop-ups go with it too. Not the edge preview: it goes with its panel.
    private func pagesClosing(with window: NSWindow) -> [any AsksToLeave] {
        let minis = MiniWindowController.all.filter { $0.source === self && $0.isExtensionWindow && ($0.isDockedInPage || tabManager.isPrivate) }
        let popups = ([window] + minis.compactMap(\.window)).flatMap(PopupWindowController.closing(with:))
        let pages: [any AsksToLeave] = minis
        return pages + (tabManager.isLastView ? tabManager.allTabs : []) + popups
    }

    func windowWillClose(_ notification: Notification) {
        EdgeSidebar.shared.windowClosed(self)
        windowClosed = true
        // The display link stops ticking once the window goes away.
        root.finishTopBarSettle()
        inPageMini.onRecordChanged = nil
        inPageMini.windowClosing()
        removeInPageMiniEscMonitor()
        // A shut folder's panel, and its pointer watch, go with the window.
        folderPeek.hide()
        // So does a tab's preview, and its timers that keep snapshotting the tab.
        previews.hide()
        fadeTimer?.invalidate()
        numberHints?.stop()
        Autofill.shared.forget(windowOf: window)
        // A private window's Zigzag Minis are private too: they go with it.
        if tabManager.isPrivate { MiniWindowController.all.filter { $0.source === self }.forEach { $0.window?.close() } }
        capture.cancel()
        capture.dismissPreview()
        if tabManager.isPrivate { capture.discardPrivateFiles() }
        // The mini player floats in a panel of its own: it goes with the window too.
        miniPlayer.windowClosing()
        // So is a folder's icon picker, and the event monitor it holds.
        iconPicker?.close()
        // Nor does Reader's key monitor outlive it.
        closeReader()
        // Nor the key monitors of the command bar, find and this window's panels, which stay installed until they close.
        commandBar.dismiss(restoringFocus: false)
        if findBar.isVisible { findBar.hide() }
        if SitePanel.isOpen(in: window) { SitePanel.closeCurrent() }
        if DownloadsPanel.isOpen(in: window) { DownloadsPanel.closeCurrent() }
        if MiniListPanel.isOpen(in: window) { MiniListPanel.closeCurrent() }
        closeBookmarkPanel()
        if let editor = SpaceEditorPanel.current, editor.window === window { editor.close() }
        // Nor the zoomed pane's Esc, or Autohide's pointer reveal.
        if let monitor = zoomEscMonitor { EventMonitors.remove(monitor) }
        zoomEscMonitor = nil
        if let monitor = autohidePointerMonitor { EventMonitors.remove(monitor) }
        autohidePointerMonitor = nil
        if let monitor = cardPickMonitor { EventMonitors.remove(monitor) }
        cardPickMonitor = nil
        paneTokens = []
        // An extension's page in the side panel would go on asking in the closed window, with no one to answer.
        root.sidePanel.clear()
        pinnedTilesToken.map(NotificationCenter.default.removeObserver)
        pinnedTilesToken = nil
        privatePinsToken.map(NotificationCenter.default.removeObserver)
        privatePinsToken = nil
        // Its page is no longer on offer to your other devices.
        handoff = HandoffPage.update(handoff, to: nil)
        // Its ⌘Z steps hold the window, which would never go. After the turn: one of them may be what closed it.
        DispatchQueue.main.async { [sidebarUndo] in sidebarUndo.removeAllActions() }
        onClose?(self)
    }

    // MARK: Opening pages

    /// Opens a URL as requested, switching to an existing tab if the page is open. `sender`: who gave the address; a
    /// page's link (⌘-click, Reader) is `.page`. `httpFallback`: `url` is https for a scheme-less address, retried over
    /// http if unreachable (`CommandRanker.Destination`); Zigzag Mini and new windows don't fall back. `profile`: the
    /// one a new tab opens on, in the space on screen if that's on it.
    func open(_ url: URL, disposition: OpenDisposition = .foregroundTab, opener: Tab? = nil, allowSwitch: Bool = true, by sender: Tab.LoadSender = .zigzag,
              httpFallback: Bool = false, keepsToAIApps: Bool = false, profile: Profile? = nil) {
        // A page that comes to the front, say a link from Mail, isn't left under the command bar the empty window opened with.
        if disposition == .foregroundTab || disposition == .currentTab, commandBar.isVisible { commandBar.dismiss(restoringFocus: false) }
        if allowSwitch, disposition == .foregroundTab, let existing = tabManager.existingTab(for: url, atPart: true) {
            tabManager.select(existing)
            leaveOverview()
            return
        }
        let space = profile.flatMap { tabManager.space(for: $0) }
        switch disposition {
        case .currentTab:
            // Use the requesting tab, not the selected one: in a split they differ.
            if let tab = opener ?? tabManager.selectedTab {
                tab.load(url, by: sender, httpFallback: httpFallback)
            } else {
                tabManager.newTab(url: url, by: sender, httpFallback: httpFallback)
            }
        case .foregroundTab:
            tabManager.newTab(url: url, spaceID: space, opener: opener, by: sender, httpFallback: httpFallback, keepsToAIApps: keepsToAIApps)
            leaveOverview()
        case .backgroundTab:
            let tab = tabManager.newTab(url: url, spaceID: space, select: false, opener: opener, by: sender, httpFallback: httpFallback)
            // Background link with the sidebar hidden, on a site or one of Zigzag's own pages: show a note. Not for tabs
            // Zigzag opened itself, which have no opener (guide, restore).
            if sender.isPage || (sender == .zigzag && opener != nil) { newTabNote.show(tab) }
        case .mini:
            openInMini(url, configuration: nil, opener: opener ?? tabManager.selectedTab, by: sender)
        case .newWindow:
            // A private window's links stay private.
            WindowManager.shared.newWindow(url: url, isPrivate: tabManager.isPrivate)
        case .privateWindow:
            WindowManager.shared.newWindow(url: url, showCommandBar: false, isPrivate: true)
        }
    }

    /// A page that has come to the front isn't left under the tab overview, which steps aside as for a card you click.
    func leaveOverview() { if desk.isVisible { desk.hide(openingTab: nil) } }

    /// Whether a Zigzag Mini opened from this window's pages is up, for the getting-started guide.
    var hasMiniFromPage: Bool { MiniWindowController.all.contains { $0.source === self && $0.holdsPage && !$0.openedAsPreview } }

    /// The link preview beside a link in this window's page, or in the Mini over it.
    var linkPreview: LinkPreviewHost? {
        // Not through childWindows: a preview hidden under the sidebar is no longer one.
        inPageMini.record?.tab.webView?.linkPopup ?? tabManager.shownTabs.lazy.compactMap { $0.webView?.linkPopup }.first
    }

    /// A link in Zigzag Mini over this window (⇧-click, Open Link in Zigzag Mini), in its page's profile and privacy.
    @discardableResult
    func openInMini(_ url: URL?, configuration: WKWebViewConfiguration?, opener: Tab?, by sender: Tab.LoadSender = .zigzag) -> WKWebView? {
        commandBar.dismiss(restoringFocus: false)
        return MiniWindowController.open(fromPage: url, configuration: configuration, opener: opener, in: self, by: sender).tab.webView
    }

    /// A side button over a docked Mini goes to the Mini's own history, not the page underneath. Visible, the Mini is
    /// a child window and takes the button itself; this covers the moment it is ordered out under the window's chrome.
    func peekHandlesSideButton(_ side: BrowserWindow.SideButton, at point: NSPoint) -> Bool {
        guard side != .press, let record = inPageMini.record, record.controller.isDockedInPage,
              let frame = record.controller.dockedScreenFrame, let window else { return false }
        let onScreen = window.convertToScreen(NSRect(origin: point, size: .zero)).origin
        guard frame.contains(onScreen) else { return false }
        if side == .back { record.controller.goBack(nil) } else { record.controller.goForward(nil) }
        return true
    }

    /// A shift-click that should appear in the page, if the setting is on and this window can hold it.
    @discardableResult
    func openInPageMini(_ url: URL, configuration: WKWebViewConfiguration?, opener: Tab,
                        by sender: Tab.LoadSender = .page) -> Bool {
        // The setting is checked first: with it off, the command bar closes in `openInMini` on the path that opens one,
        // exactly as it did before.
        guard inPageMini.openURL(url: url, configuration: configuration, opener: opener, by: sender) else { return false }
        commandBar.dismiss(restoringFocus: false)
        return true
    }

    private func sidebarContains(_ event: NSEvent) -> Bool { sidebarTakesScroll(at: event.locationInWindow) }

    #if DEBUG
    /// Whether a scroll at `point` (window terms) goes to the sidebar's space swipe.
    func debugSidebarTakesScroll(at point: NSPoint) -> Bool { sidebarTakesScroll(at: point) }
    #endif

    private func sidebarTakesScroll(at point: NSPoint) -> Bool {
        let container = root.sidebarContainer
        // The folded column too (#737).
        guard root.chromeSidebarShown || root.isSidebarFloatingVisible,
              container.bounds.contains(container.convert(point, from: nil)) else { return false }
        // Only where the sidebar is what's under the pointer: a panel over it (Site Controls, a menu) keeps its own
        // scrolls, which would otherwise switch spaces behind it (#216). The folded column's edge strip is the column's.
        let hit = root.hitTest(root.superview.map { $0.convert(point, from: nil) } ?? point)
        return (root.isFolded && hit === root.resizeHandle) || Self.isInSidebar(hit, container)
    }

    /// Whether the view a point hits is the sidebar's, not something floating over it.
    static func isInSidebar(_ hit: NSView?, _ container: NSView) -> Bool {
        hit?.isDescendant(of: container) ?? false
    }

    // MARK: Event interception

    private func intercept(_ event: NSEvent) -> Bool {
        if (event.type == .keyDown || event.type == .flagsChanged), switcher.handle(event) { return true }
        if spaceSwitcher.handle(event) { return true }
        if typesIntoEmptySearch(event) { commandBar.show(mode: .newTab) }
        // A press on the page where the widened column is still on its way back: the column is there at once (#1010).
        if event.type == .leftMouseDown || event.type == .rightMouseDown || event.type == .otherMouseDown {
            root.pressed(at: root.convert(event.locationInWindow, from: nil))
        }
        // A mouse's side buttons go back and forward (`BrowserWindow.SideButton`). In a split, the page under the
        // pointer is the one that goes, made the one you're in first as a click would, not whichever pane you were
        // last in (#170).
        if BrowserWindow.SideButton(event.type, button: event.buttonNumber) == .press, root.tiles != nil {
            focusPane(at: event.locationInWindow)
        }
        if event.type == .leftMouseDown, root.tiles != nil { focusPane(at: event.locationInWindow) }
        // A click anywhere else finishes a name being typed into a sidebar row, as in Finder: rows don't take focus,
        // so without this the name stays open through drags and ⌘Z keeps going to it.
        if event.type == .leftMouseDown, let editor = window?.firstResponder as? NSTextView, editor.isFieldEditor,
           let field = editor.delegate as? NSTextField, field.isDescendant(of: sidebar.list),
           !field.bounds.contains(field.convert(event.locationInWindow, from: nil)) {
            window?.makeFirstResponder(nil)
            // The page has the keys, as after Return, unless the click gives them to something else.
            commandBarRestoreFocus()
        }
        #if DEBUG
        if event.type == .scrollWheel, sidebarContains(event) { DebugBridge.recordScroll(event) }
        #endif
        // Autohide tells a new swipe from the rest of one by its phases.
        if event.type == .scrollWheel, event.window === window,
           root.cardFrame.contains(root.convert(event.locationInWindow, from: nil)), !sidebarContains(event) {
            let point = root.convert(event.locationInWindow, from: nil)
            noteScrollGesture(event, inPane: root.paneIndex(at: point) ?? 0)
        }
        if event.type == .scrollWheel, !desk.isVisible, sidebarContains(event) {
            let handled = sidebar.handleSwipe(event)
            // A scroll over a window that another window's drag is hovering moves its rows: read its line again.
            sidebar.list.externalScrolled(event)
            if handled { return true }
        }
        if #available(macOS 15.4, *), ExtensionCenter.performCommand(for: event) {
            return true
        }
        return false
    }
}

// MARK: - TabHost

extension BrowserWindowController: TabHost {
    var hostWindow: NSWindow? { window }
    var isUnattended: Bool { Headless.window === self }
    var isOutOfSight: Bool { (window as? BrowserWindow)?.isParked == true }

    /// The page for a pane, woken if it slept; not in an unseen window, where only a tool wakes it.
    private func pageView(of tab: Tab) -> BrowserWebView? {
        isOutOfSight && tab.isAsleep ? nil : tab.ensureWebView()
    }

    func tab(_ tab: Tab, openURL url: URL, disposition: OpenDisposition, by sender: Tab.LoadSender = .page) {
        // A page's link: the page's doing wherever it opens, never yours (Tab sends only links to the web here).
        var disposition = disposition
        if disposition != .currentTab, AgentControl.shared.opensBehind(tab) {
            if tab.keepsToAIApps {
                openForApp(url, from: tab, by: sender)
                return
            }
            disposition = .backgroundTab
        }
        // A result opened from a search page keeps the search one Back away.
        if disposition == .backgroundTab || disposition == .foregroundTab, let current = tab.url, SearchFolding.isSearchResultsPage(current),
           let history = tab.interactionStateForSaving {
            let newTab = tabManager.newTab(url: nil, select: disposition == .foregroundTab, opener: tab, title: url.host(), site: url)
            newTab.restoreHistory(history, thenLoad: url, by: sender)
            if disposition == .backgroundTab { newTabNote.show(newTab, site: url) }
            return
        }
        open(url, disposition: disposition, opener: tab, allowSwitch: false, by: sender)
    }

    func tab(_ tab: Tab, routesLink url: URL, arrival: SiteRoutes.Arrival, inBackground: Bool, by sender: Tab.LoadSender = .page) -> Bool {
        let byApp = AgentControl.shared.opensBehind(tab)
        return openRouted(url, arrival: arrival, from: tab, inBackground: inBackground || byApp, keepsCommandBar: byApp, by: sender)
    }

    @discardableResult
    func tab(_ tab: Tab, openInPageMini url: URL, configuration: WKWebViewConfiguration?, by sender: Tab.LoadSender) -> Bool {
        guard !AgentControl.shared.opensBehind(tab) else { return false }
        return openInPageMini(url, configuration: configuration, opener: tab, by: sender)
    }

    /// A new tab an AI app's click opens from a tab of its own: the app's too, on the same profile and within the same
    /// limits. Nil past them. `configuration`: WebKit's, for a window the page opens.
    @discardableResult
    private func openForApp(_ url: URL?, configuration: WKWebViewConfiguration? = nil, from tab: Tab, by sender: Tab.LoadSender = .zigzag) -> Tab? {
        if let refusal = AgentControl.shared.countNewTab() {
            AgentControl.shared.noteRefusedTab(tab.id, refusal)
            return nil
        }
        let newTab = tabManager.newTab(url: url, select: false, configuration: configuration, opener: tab, by: sender, keepsToAIApps: true)
        AgentControl.shared.noteOpened(newTab)
        return newTab
    }

    func tab(_ tab: Tab, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, features: WKWindowFeatures) -> WKWebView? {
        // Pin Link: WebKit named the link the menu was for; it's pinned, and nothing opens.
        if let text = BrowserWebView.takePendingBookmark(for: tab.webView, to: action.request.url) {
            if let url = action.request.url { bookmark(url, title: text) }
            return nil
        }
        if let pin = BrowserWebView.takePendingPin(for: tab.webView, to: action.request.url) {
            if let url = action.request.url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                saveLinkToPins(url, title: pin.text, shiftHeld: pin.shiftHeld)
            }
            return nil
        }
        // Your own choice from the page's menu is never an app's.
        let byApp = BrowserWebView.pendingDisposition(for: tab.webView) == nil && AgentControl.shared.opensBehind(tab)
        let sender = tab.linkSender(asker: action.sourceFrame.securityOrigin, wasClicked: true)
        // Site routes (#286) apply to Open Link in New Tab and clicked new-tab links. Sized windows (sign-in pop-ups)
        // and Zigzag Mini are skipped.
        if let url = action.request.url, Tab.route(forPageLink: url, from: tab.url) == .load,
           features.width == nil, features.height == nil {
            let pending = BrowserWebView.pendingDisposition(for: tab.webView)
            let clicked = pending == nil && SiteRoutes.newWindowIsClickedLink(
                linkActivated: action.navigationType == .linkActivated, userInitiated: PopupNotice.isUserInitiated(action),
                fromMainFrame: action.sourceFrame.isMainFrame, frameHost: action.sourceFrame.securityOrigin.host, pageHost: tab.url?.host())
            if pending == .foregroundTab || pending == .backgroundTab || clicked {
                let flags = action.modifierFlags
                let background = byApp || pending == .backgroundTab || (clicked && flags.contains(.command) && !flags.contains(.shift))
                if openRouted(url, arrival: .linkNewTab, from: tab, inBackground: background, keepsCommandBar: byApp, by: sender) {
                    _ = BrowserWebView.takePendingDisposition(for: tab.webView)
                    return nil
                }
            }
        }
        if let pending = BrowserWebView.takePendingDisposition(for: tab.webView) {
            if pending == .mini { return openInMini(nil, configuration: configuration, opener: tab, by: .page) }
            // A new window gets its own fresh page, not one tied to this tab (and a private one never shares anything).
            // From a private window, it is private too. Only a link to the web: an app's asks from the page here.
            if pending == .newWindow || pending == .privateWindow, let url = action.request.url {
                if Tab.route(forPageLink: url, from: tab.url) == .load {
                    WindowManager.shared.newWindow(url: url, showCommandBar: false, isPrivate: tabManager.isPrivate || pending == .privateWindow, by: sender)
                } else {
                    tab.openFromPage(url, isClick: true, asker: action.sourceFrame.securityOrigin)
                }
                return nil
            }
            let newTab = tabManager.newTab(url: nil, select: false, configuration: configuration, opener: tab, site: action.request.url)
            if pending == .backgroundTab { newTabNote.show(newTab, site: action.request.url) }
            return newTab.ensureWebView()
        }
        // Search folding: a result that wants a new tab replaces the search instead, so Back returns to it.
        if action.navigationType == .linkActivated, action.modifierFlags.intersection([.command, .shift, .option]).isEmpty,
           features.width == nil, features.height == nil,
           let current = tab.url, SearchFolding.isSearchResultsPage(current), let url = action.request.url {
            tab.openFromPage(url, isClick: PopupNotice.isUserInitiated(action), asker: action.sourceFrame.securityOrigin)
            return nil
        }
        if byApp {
            if tab.keepsToAIApps { return openForApp(action.request.url, configuration: configuration, from: tab)?.ensureWebView() }
            let newTab = tabManager.newTab(url: nil, select: false, configuration: configuration, opener: tab, site: action.request.url)
            newTabNote.show(newTab, site: action.request.url)
            return newTab.ensureWebView()
        }
        // Sized window.open() calls get a small window; with no one there, a tab.
        if !isUnattended, features.width != nil || features.height != nil || features.toolbarsVisibility?.boolValue == false {
            return PopupWindowController.open(configuration: configuration, features: features, parent: window, opener: tab)
        }
        let flags = action.modifierFlags
        let background = flags.contains(.command) && !flags.contains(.shift)
        let newTab = tabManager.newTab(url: nil, select: !background, configuration: configuration, opener: tab, site: action.request.url)
        return newTab.ensureWebView()
    }

    func tabDidRequestClose(_ tab: Tab) {
        tabManager.close(tab)
    }

    /// The page closed: an article still being read for it isn't shown in another's place.
    func tabDidClose(_ tab: Tab) {
        guard readerRead?.tab === tab else { return }
        endReaderRead()
    }

    /// Back with nothing earlier in the tab: it closes, asking first as ⌘W does, and the tab that opened it shows, unless
    /// you've gone to another meanwhile. The tabs opened from it stay.
    func tabWantsToReturnToOpener(_ tab: Tab) {
        let front = tabManager.selectedTab
        tab.askToLeave { [weak self, weak tab, weak front] leaves in
            guard leaves, let self, let tab, !tab.isClosed else { return }
            // The opener may have closed while the page asked.
            let opener = tab.opener.flatMap { $0.isClosed ? nil : $0 }
            let isHere = tabManager.selectedTab === tab || tabManager.selectedTab === front
            if let opener { tabManager.returnPane(of: tab, to: opener) }
            closeWithUndo(tab, alone: true, asking: false)
            if let opener, isHere { tabManager.select(opener) }
        }
    }

    func tabWantsToBeShown(_ tab: Tab) {
        // In AI apps' window only the app picks the tab in front, and the window never comes forward.
        guard !isOutOfSight else { return }
        if EdgeSidebar.shared.pageShowWaits(tab, for: window) { return }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        // The overview would cover the page: it steps aside, as for a card you click.
        if desk.isVisible {
            desk.hide(openingTab: tab)
        } else if tabManager.selectedTab !== tab {
            tabManager.select(tab)
        }
        // Rows picked in the sidebar give the page the keys, so Return and Esc answer it.
        if sidebar.list.marksHaveFocus { window?.makeFirstResponder(selectedWebView) }
    }

    func tabWantsFocus(_ tab: Tab) {
        // Only another pane of the split on screen, unless one is zoomed over the rest (that one is where you are).
        guard let selected = tabManager.selectedTab, selected !== tab, !paneZoom.isZoomed,
              tabManager.partners(of: selected).contains(where: { $0 === tab }) else { return }
        tabManager.select(tab)
    }

    func tab(_ tab: Tab, hoveringLink url: URL?) {
        // Nothing about the page while a panel is over it.
        let url = hasFloatingPanel ? nil : url
        // Either page of a split, each in its own corner.
        if root.tiles != nil, let pane = pageFrame(showing: tab) {
            linkStatus.show(url, in: pane, corner: root.card.currentCornerRadius, for: tab)
            return
        }
        guard tab === tabManager.selectedTab else { return }
        // Edge to edge, the page's corner is the window's own.
        let corner = root.isEdgeToEdge ? PageCardView.attachedRadius(in: window) : root.card.currentCornerRadius
        linkStatus.show(url, in: root.cardFrame, corner: corner, for: tab)
    }

    /// One floating thing at a time: the command bar, site panel, downloads and space editor each close the
    /// others when they open, and previews and the link bubble stay away while any of them is up.
    var hasFloatingPanel: Bool {
        switcher.isActive || commandBar.isVisible || SitePanel.isOpen(in: window) || DownloadsPanel.isOpen(in: window) || ReaderOptions.isOpen(in: window)
            || MiniListPanel.isOpen(in: window) || BookmarkPanel.isOpen(in: window)
            || SpaceEditorPanel.current?.controller === self || desk.isVisible || iconPicker != nil
    }

    /// Something in front of the page has Esc: a panel, the find bar, Capture, a menu or a question. Reader, an enlarged
    /// pane, a docked Mini and a page that fills the window wait for it: key monitors run in no set order.
    var escIsForWhatsInFront: Bool {
        hasFloatingPanel || findBar.isVisible || capture.isActive || MenuPanel.isOpen(in: window) || sheetIsUp
    }

    /// A sheet needing an answer is open over the window: a form, a confirmation, an extension's.
    var sheetIsUp: Bool {
        [window?.contentView, root.overlay].contains { host in
            host?.subviews.contains { $0 is FormSheet || $0 is ConfirmSheet || $0 is ExtensionSheet || $0 is WhatsNewSheet } == true
        }
    }

    /// The sidebar in the window is about to fold, open whole or hide: what hangs from it is put away first, as when it
    /// changes sides. What was opened from anywhere else stays.
    private func closeSidebarPanels() {
        let container = root.sidebarContainer
        guard root.chromeSidebarShown else { return }
        DownloadsPanel.closeCurrent(hangingFrom: container)
        MiniListPanel.closeCurrent(hangingFrom: container)
        if SitePanel.isOpen(in: window), SitePanel.shown?.hangs(from: container) == true { SitePanel.closeCurrent() }
        if SpaceEditorPanel.isOpen(in: window) { SpaceEditorPanel.current?.close() }
        if let iconPicker, iconPicker.row != nil { iconPicker.close() }
    }

    /// A folder's icon picker, when it's open in this window.
    private var iconPicker: IconPickerPanel? {
        IconPickerPanel.current.flatMap { $0.window === window ? $0 : nil }
    }

    /// The panel Bookmark Page… opened in this window, what's in it kept.
    private func closeBookmarkPanel() {
        if BookmarkPanel.isOpen(in: window) { BookmarkPanel.current?.close(keeping: true) }
    }

    func closeFloatingPanels(exceptBookmarkPanel: Bool = false) {
        if commandBar.isVisible { commandBar.dismiss(restoringFocus: false) }
        SitePanel.closeCurrent()
        DownloadsPanel.closeCurrent()
        MiniListPanel.closeCurrent()
        if !exceptBookmarkPanel { closeBookmarkPanel() }
        ReaderOptions.closeCurrent()
        SpaceEditorPanel.current?.close()
        iconPicker?.close()
        RenamePanel.close(in: window)
        previews.hide()
        folderPeek.hide()
        linkStatus.show(nil, in: root.cardFrame)
    }
}

// MARK: - SidebarDelegate

extension BrowserWindowController: SidebarDelegate {
    // Picking one sends a sidebar held out by touch back, as the pointer leaving sends back a hovered one.
    func listSelect(_ tab: Tab) {
        if EdgeSidebar.shared.isShowing { bringForwardForEdge() }
        tabManager.select(tab)
        root.endTouchHold()
    }
    func listOpenBookmark(_ bookmark: Bookmark) {
        if EdgeSidebar.shared.isShowing { bringForwardForEdge() }
        openKept(bookmark)
        root.endTouchHold()
    }

    /// A kept page opened by a click, a key or the command bar. A pinned new tab is New Tab, exactly as ⌘T; any
    /// other page shows.
    func openKept(_ bookmark: Bookmark) {
        if tabManager.isNewTab(bookmark) { showNewTab() } else { tabManager.openBookmark(bookmark) }
    }
    func listClose(_ tab: Tab) { closeWithUndo(tab) }
    func listClose(_ tabs: [Tab]) { closeManyWithUndo(tabs) }

    func listRenameTab(_ tab: Tab, to name: String?) { renameWithUndo(tab, to: name) }

    func listRenameBookmark(_ id: UUID, to name: String) {
        // Pins and favorites are shared by every window: a private one leaves their names alone.
        guard !tabManager.isPrivate, Library.shared.bookmark(id) != nil else { return }
        libraryChange(String(localized: "Rename Pinned Tab", comment: "Undo action name, shown in the Edit menu as Undo Rename Pinned Tab.")) { Library.shared.updateBookmark(id, title: name) }
    }

    // MARK: Undo (⌘Z) for sidebar actions

    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { sidebarUndo }

    /// Settings › Tabs: after closing a pinned tab that went to another page, offer to pin that page instead.
    static var offersToPinWanderedPage: Bool {
        get { UserDefaults.standard.object(forKey: "OffersToPinWanderedPage") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "OffersToPinWanderedPage") }
    }

    /// Closes a tab; ⌘Z brings it back with its history, ⇧⌘Z closes it again. With the tabs under it folded away they
    /// close with it, as one step, and a toast says how many (#155); `alone` closes just this one. A page with changes it
    /// may lose asks first, unless `asking` is false (it already did).
    func closeWithUndo(_ tab: Tab, alone: Bool = false, asking: Bool = true) {
        if !alone {
            let closing = tabManager.closing(tab)
            if closing.count > 1 { closeManyWithUndoToast(closing, asking: asking); return }
        }
        // Back to Opener and closing a popup's source have asked only this page.
        guard asking else { closeApprovedPage(tab, copies: []); return }
        let copies = keptCopies(of: tab).map(\.tab)
        Tab.askToLeave([tab] + copies) { [weak self, weak tab] leaves in
            guard leaves, let self, let tab, !tab.isClosed, tabManager.tab(with: tab.id) === tab else { return }
            closeApprovedPage(tab, copies: copies)
        }
    }

    private func closeApprovedPage(_ tab: Tab, copies approved: [Tab]) {
        defer { refreshRowsAfterClose() }
        // Another window can open a new copy while the leave question is up.
        let copies = approved.isEmpty ? [] : keptCopies(of: tab).filter { copy in approved.contains { $0 === copy.tab } }
        let id = tab.id
        let closedCopies = copies.map { KeptCopy(controller: $0.controller, id: $0.tab.id) }
        func closeCopies() {
            for (controller, copy) in copies where !copy.isClosed { controller.tabManager.close(copy) }
        }
        // A pinned page you'd wandered away from: the pin keeps its own address, and the note offers to keep where
        // you were instead, so the page you were reading isn't simply gone.
        if let bookmarkID = tab.bookmarkID, let here = tab.url, let pin = Library.shared.bookmark(bookmarkID),
           TabManager.normalize(here) != TabManager.normalize(pin.url) {
            tabManager.close(tab)
            closeCopies()
            registerReopenUndo(id, copies: closedCopies)
            // A private window never writes where it's been into your pins, so there's nothing to offer. Nor when you
            // turned the offer off: on a site like DeepSeek every new chat is a new address.
            guard !tabManager.isPrivate, Self.offersToPinWanderedPage else { return }
            // A long page title would stretch the note across the page: the start of it says which pin.
            let name = pin.title.count > 32 ? String(pin.title.prefix(31)).trimmingCharacters(in: .whitespaces) + "…" : pin.title
            Toast.show(String(localized: "\(name) stays pinned to its own page", comment: "Toast after closing a pinned tab that had wandered to another page. The title is the pinned tab's."), symbol: "pin",
                       action: (String(localized: "Pin This Page", comment: "Button in the toast after closing a pinned tab that had wandered: pins the page it was on instead."), { [weak self] in
                self?.libraryChange(String(localized: "Update Pinned Page", comment: "Undo action name, shown in the Edit menu as Undo Update Pinned Page.")) { Library.shared.updateBookmark(bookmarkID, url: here) }
            }), duration: 5, in: self)
            return
        }
        tabManager.close(tab)
        closeCopies()
        registerReopenUndo(id, copies: closedCopies)
    }

    func refreshRowsAfterClose() {
        bothSidebars { $0.list.refreshAfterClose() }
    }

    /// The same kept page's other live copies, in the other windows.
    func keptCopies(of tab: Tab) -> [(controller: BrowserWindowController, tab: Tab)] {
        guard let bookmarkID = tab.bookmarkID else { return [] }
        var controllers = WindowManager.shared.everyController
        for window in NSApp.windows {
            if let controller = window.windowController as? BrowserWindowController,
               !controllers.contains(where: { $0 === controller }) { controllers.append(controller) }
        }
        var seen: Set<ObjectIdentifier> = [ObjectIdentifier(tab)]
        var found: [(controller: BrowserWindowController, tab: Tab)] = []
        for controller in controllers where controller !== self {
            guard controller.tabManager.isPrivate == tabManager.isPrivate,
                  let copy = controller.tabManager.bookmarkTab(for: bookmarkID),
                  !copy.isClosed, seen.insert(ObjectIdentifier(copy)).inserted else { continue }
            found.append((controller, copy))
        }
        return found
    }

    /// A copy in another window, remembered for undo.
    struct KeptCopy {
        weak var controller: BrowserWindowController?
        let id: UUID
    }

    /// ⌘Z after closing a tab, pinned page or favorite: it comes back where it was, beside its partner in a split.
    private func registerReopenUndo(_ id: UUID, copies: [KeptCopy] = []) {
        sidebarUndo.registerUndo(withTarget: self) { controller in
            guard let reopened = controller.tabManager.reopenClosedTab(id) else { return }
            for copy in copies {
                guard let other = copy.controller, other.window != nil else { continue }
                _ = other.tabManager.reopenClosedTab(copy.id, select: false)
            }
            controller.sidebarUndo.registerUndo(withTarget: controller) { controller in
                if let tab = controller.tabManager.tabNow(reopened.id) { controller.closeWithUndo(tab) }
            }
            controller.sidebarUndo.setActionName(String(localized: "Close Tab", comment: "Undo action name, shown in the Edit menu as Undo Close Tab."))
        }
        sidebarUndo.setActionName(String(localized: "Close Tab", comment: "Undo action name, shown in the Edit menu as Undo Close Tab."))
    }

    /// Moves a tab within or between spaces, undoably. Within its space, the tabs nested under it come along; to
    /// another space it goes alone, and they move up a level where they are.
    func moveWithUndo(_ tab: Tab, to index: Int, in spaceID: UUID, nesting: TabManager.Nesting = .fit, grouping: TabManager.Grouping = .fit,
                      then done: (() -> Void)? = nil) {
        // To a space on another profile, an open page reloads there: that's asked first, wherever the move began (a
        // menu, a drag, the command bar).
        confirmProfileCrossing(tabManager.panes(of: tab), to: spaceID) { [weak self] in
            self?.moveNow(tab, to: index, in: spaceID, nesting: nesting, grouping: grouping)
            done?()
        }
    }

    /// Asks before pages that are loaded move to a space on another profile, where they're rebuilt with that
    /// profile's sign-ins and extensions; `move` runs at once when nothing would change profile. Undoing such a
    /// move doesn't ask: it only puts back what was.
    func confirmProfileCrossing(_ tabs: [Tab], to spaceID: UUID, restoreSpace: UUID? = nil, then move: @escaping () -> Void) {
        // Not moved after all: a row dragged there goes back to where it was, and a picked set to the space it left.
        ProfileSheets.confirmCrossing(tabs, to: spaceID, in: root.overlay, cancelled: { [weak self] in
            guard let self else { return }
            if let restoreSpace, restoreSpace != self.tabManager.currentSpaceID { self.showSpaceWhileCarrying(restoreSpace) }
            self.sidebar.list.reload(animated: true)
        }, then: move)
    }

    func moveNow(_ tab: Tab, to index: Int, in spaceID: UUID, nesting: TabManager.Nesting, grouping: TabManager.Grouping) {
        guard tabManager.tab(with: tab.id) === tab else { return }
        let moved = spaceID == tab.spaceID ? [tab] + tabManager.nestedTabs(under: tab) : [tab]
        pageChange(spaceID == tab.spaceID ? String(localized: "Move Tab", comment: "Undo action name, shown in the Edit menu as Undo Move Tab.") : String(localized: "Move to Space", comment: "Undo action name, shown in the Edit menu as Undo Move to Space."),
                   checkingNestedFold: Set(moved.map(\.id))) { [weak self] in
            guard let self else { return }
            let oldSpace = tab.spaceID
            if spaceID == oldSpace { tabManager.move(tab, to: index, nesting: nesting, grouping: grouping) } else { tabManager.moveTabToSpace(tab, spaceID: spaceID, at: index, grouping: grouping) }
            // Dropped into the space a drag opened, with the old page still showing: you're there now, so it's this tab.
            if spaceID != oldSpace, spaceID == tabManager.currentSpaceID, shownTab !== tabManager.selectedTab { tabManager.select(tab) }
        }
    }

    /// Sends a tab to another space. It leaves the screen, so a toast says where it went, with Undo to bring it back.
    func moveToSpaceWithToast(_ tab: Tab, spaceID: UUID) {
        guard let name = Library.shared.space(spaceID)?.name, spaceID != tab.spaceID else { return }
        moveWithUndo(tab, to: 0, in: spaceID) { [weak self] in if tab.spaceID == spaceID { self?.toastMoved(to: name) } }
    }

    /// Picked rows moved to a space: says how many went. One can have closed while Move and Reload was asked.
    func toastMoved(_ items: [SidebarItem], to spaceID: UUID, name: String) {
        let moved = items.filter { item in
            switch item {
            case .tab(let id): tabManager.tab(with: id)?.spaceID == spaceID
            case .bookmark(let id): Library.shared.spaceID(ofBookmark: id) == spaceID
            case .folder(let id): Library.shared.spaceID(ofFolder: id) == spaceID
            case .tabGroup(let id): tabManager.tabs(inGroup: id).first?.spaceID == spaceID
            default: false
            }
        }.count
        guard moved > 0 else { return }
        toastMoved(to: name, count: moved)
    }

    private func toastMoved(to name: String, count: Int = 1) {
        let text = count == 1 ? String(localized: "Moved to \(name)", comment: "Toast after a tab moves to another space. The name is the space's.")
            : String(localized: "Moved \(count) to \(name)", comment: "Toast after moving several picked sidebar rows to another space")
        Toast.show(text, symbol: "arrow.right.square",
                   action: undoButton(for: String(localized: "Move to Space", comment: "Undo action name, shown in the Edit menu as Undo Move to Space.")),
                   duration: Toast.undoDuration, in: self)
    }

    static var pinGroupUndoName: String { String(localized: "Pin Group", comment: "Undo action name, shown in the Edit menu as Undo Pin Group.") }

    /// A tab group's row dropped among the pinned pages (#325): the whole group pins there as one folder, undoably.
    /// `folder`: the folder the gap is in, if any.
    func listPinGroup(_ id: UUID, at index: Int, in spaceID: UUID, folder parent: UUID?) {
        let tabs = tabManager.tabs(inGroup: id)
        guard !tabManager.isPrivate, !tabs.isEmpty else { return }
        confirmProfileCrossing(tabs.flatMap(tabManager.panes(of:)), to: spaceID) { [weak self] in
            guard let self else { return }
            Tutorial.complete("pin")
            pageChange(Self.pinGroupUndoName) { [tabManager] in
                guard let folder = tabManager.pinGroup(id, at: index, in: spaceID), let parent else { return }
                Library.shared.moveFolder(folder.id, to: index, in: spaceID, parent: .some(parent))
            }
        }
    }

    /// A group dropped at the line's own place. Its pages and its folder take the gap the line showed, so a folder row
    /// below the gap cannot pull the new folder past its whole block.
    func listPinGroup(_ id: UUID, to drop: SidebarDrop, in spaceID: UUID) {
        let tabs = tabManager.tabs(inGroup: id)
        guard !tabManager.isPrivate, !tabs.isEmpty else { return }
        confirmProfileCrossing(tabs.flatMap(tabManager.panes(of:)), to: spaceID) { [weak self] in
            guard let self else { return }
            Tutorial.complete("pin")
            pageChange(Self.pinGroupUndoName) { [tabManager] in
                guard let folder = tabManager.pinGroup(id, at: drop.index, in: spaceID) else { return }
                Library.shared.movePinned(.folder(folder.id), to: drop, in: spaceID)
            }
        }
    }

    /// A tab and the tabs under it, pinned as separate pages at the line's place: the tab itself, then the ones nested
    /// under it, in order. A folder the line showed takes them all. One change.
    func listPinTabs(_ pages: [Tab], at drop: SidebarDrop, in spaceID: UUID) {
        guard !tabManager.isPrivate, let first = pages.first else { return }
        // Hovering over a space dot can change the destination while the tabs still belong to their old profile.
        confirmProfileCrossing(pages, to: spaceID, restoreSpace: first.spaceID) { [weak self] in
            self?.pinTabsNow(pages, at: drop, in: spaceID)
        }
    }

    private func pinTabsNow(_ pages: [Tab], at drop: SidebarDrop, in spaceID: UUID) {
        // A tab may have closed or moved to another window while the question was up.
        guard let first = pages.first, tabManager.tab(with: first.id) === first else { return }
        let pages = pages.filter { tabManager.tab(with: $0.id) === $0 && $0.bookmarkID == nil }
        pageChange(SavePath.saveName) { [tabManager] in
            guard first.bookmarkID == nil else { return }
            tabManager.bookmarkTab(first, at: nil, in: spaceID, keepingGroup: false)
            guard let firstMark = first.bookmarkID else { return }
            for page in pages.dropFirst() { tabManager.bookmarkNestedPage(page, in: spaceID) }
            let marks = pages.compactMap(\.bookmarkID)
            _ = Library.shared.movePicked(marks.map { .bookmark($0) }, around: .bookmark(firstMark), to: drop, in: spaceID)
        }
    }

    /// New Tab from the + menu, and ⌘T in the panel: with the panel out its own bar opens over the screen, so the
    /// window behind never comes forward (#560). Otherwise it's the window's bar, as ever.
    func listNewTab() {
        if EdgeSidebar.shared.isShowing {
            EdgeSidebar.shared.showNewTabBar()
            return
        }
        commandBar.show(mode: .newTab)
    }

    func listClearTabs() {
        // The tabs you've drifted away from, else every tab but yours (TabManager.tabsToClear).
        let closing = tabManager.tabsToClear(in: tabManager.currentSpaceID).tabs
        guard !closing.isEmpty else { return }
        closeManyWithUndo(closing, leavingSpaceEmpty: true) { [weak self] in self?.showClosedToast(closing.count) }
    }

    /// "Closed 3 tabs", with an Undo that brings back these tabs, never whatever else was done since.
    func showClosedToast(_ count: Int) {
        Toast.show(String(localized: "Closed \(count) tabs", comment: "Toast after tabs are closed, with Undo."), symbol: "xmark.circle",
                   action: undoButton(for: String(localized: "Close Tabs", comment: "Undo action name, shown in the Edit menu as Undo Close Tabs.")),
                   duration: Toast.undoDuration, in: self)
    }
    func listHover(_ tab: Tab?, row: NSView?, bookmark: Bookmark?) {
        // Lit as a menu or panel over it closed: its card waits for the pointer to come onto it.
        if row != nil, HoverHold.isStill { return }
        // The edge panel's rows preview the page beside the panel; the window's card would show behind another app.
        if let row, EdgeSidebar.shared.isPanel(row.window) {
            EdgeSidebar.shared.rowHovered(tab, bookmark: bookmark, in: self)
            return
        }
        if tab == nil { EdgeSidebar.shared.rowHovered(nil, in: self) }
        guard row?.window === window || tab == nil else { return }
        previews.hover(tab, row: row, bookmark: bookmark)
    }
    func listHoverFolder(_ id: UUID?, row: NSView?) {
        // The window's own sidebar only: the screen edge's panel has no page to open it over.
        guard row == nil || row?.window === window, id == nil || !HoverHold.isStill else { return }
        folderPeek.hover(id, row: row)
    }
    func listFolderClicked(_ id: UUID, byMouse: Bool) { folderPeek.clicked(id, byMouse: byMouse) }
    func listDragHoverSpace(at windowPoint: NSPoint) -> UUID? {
        // The same dot holds still: only a move onto another one, or off them, changes what is lit. Read from the dot as
        // it is now, so dots that moved or were made again mid-drag are never answered from where they were.
        if let dragDot, let dot = sidebar.dot(for: dragDot) as? SpaceDotView, dot.isDropTarget,
           sidebar.isDot(dot, at: windowPoint) { return dragDot }
        dragDot = sidebar.spaceDot(at: windowPoint)
        return dragDot
    }
    func listDragEnded() {
        dragDot = nil
        dragPageDrop = nil
        sidebar.clearDropTargets()
        sidebar.favorites.isDropTarget = false
        sidebar.pinnedTiles.isDropTarget = false
        sidebar.pinnedTiles.clearAim()
        edgeSidebar?.pinnedTiles.isDropTarget = false
        edgeSidebar?.pinnedTiles.clearAim()
        root.splitDropHint.show(nil)
    }
    func listFavoriteTile(for bookmarkID: UUID) -> NSView? { sidebar.tile(for: bookmarkID) }
    /// A drag that opened another space kept the page on screen. Dropped in that space, you stay there, with its
    /// own page, as if you'd switched to it; dropped back home, the page you were on stays in front. Either way the
    /// selection matches what's showing, so ⌘W closes the page you see.
    func listDropFinished() {
        // A favorite chosen in both spaces is on screen already, and still comes along.
        guard shownTab !== tabManager.selectedTab || shownTab?.isFavorite == true && shownTab?.spaceID != tabManager.currentSpaceID else { return }
        if let shown = shownTab, tabManager.tab(with: shown.id) != nil, shown.spaceID == tabManager.currentSpaceID {
            tabManager.select(shown)
        } else {
            tabManager.settleInShownSpace()
            showSelectedTab()
        }
    }
    /// A pinned page or folder dropped where the drag resolved: the place transaction changes the pages and every
    /// folder's place together, so one ⌘Z takes it all back. A drop that leaves the rows as they were records nothing.
    func listMovePinned(_ item: SidebarItem, to drop: SidebarDrop, in spaceID: UUID) {
        guard !tabManager.isPrivate else { return }
        if case .bookmark(let id) = item {
            move(.pinned(id), to: drop.folder == nil ? .pinned : .folder, folder: drop.folder, at: TabManager.ItemLanding(space: spaceID, index: drop.index, gap: drop))
            return
        }
        let name = drop.folder == nil
            ? String(localized: "Move Folder", comment: "Undo action name, shown in the Edit menu as Undo Move Folder.")
            : String(localized: "Move into Folder", comment: "Undo action name, shown in the Edit menu as Undo Move into Folder.")
        pageChange(name) { _ = Library.shared.movePinned(item, to: drop, in: spaceID) }
    }
    /// Several picked rows dropped among the pinned rows: the primary row at the drop, the rest around it in list
    /// order, all in one change. A picked folder carries its pages and subfolders; a picked tab pins on the way.
    func listMovePicked(_ items: [SidebarItem], around dragged: SidebarItem, to drop: SidebarDrop, in spaceID: UUID,
                        from originSpace: UUID? = nil) {
        guard !tabManager.isPrivate, drop.section == .bookmarks else { return }
        // A live folder fills itself: a picked set never files pages into one.
        if let folder = drop.folder, Library.shared.folder(folder)?.live != nil { return }
        let from = originSpace ?? sourceSpace(of: items) ?? tabManager.currentSpaceID
        let items = from == tabManager.currentSpaceID ? sidebarOrdered(items) : items
        // Every open page behind the picked rows: their tabs, their pinned pages (a split's other half included) and
        // the pages inside a picked folder, which the folder carries with it. The question is asked once for all of
        // them, as a single pinned page asks it for its own open pages.
        let open = pickedOpenPages(items, from: self)
        confirmProfileCrossing(open, to: spaceID, restoreSpace: originSpace) { [weak self] in
            self?.movePickedNow(items, around: dragged, to: drop, in: spaceID)
        }
    }

    /// A picked selection dropped in the Tabs section after the dot switched the window: one profile question for the
    /// whole set, then every item becomes a tab there in the carried order, one change.
    func listMovePickedToTabs(_ items: [SidebarItem], at index: Int, in spaceID: UUID, from originSpace: UUID?,
                              group: UUID?, under parent: UUID?) {
        listMovePickedToTabs(items, at: index, in: spaceID, from: originSpace,
                             group: group, under: parent, expandingRuns: true)
    }

    func listMovePickedToTabs(_ items: [SidebarItem], at index: Int, in spaceID: UUID, from originSpace: UUID?,
                              group: UUID? = nil, under parent: UUID? = nil, expandingRuns: Bool = true) {
        guard !tabManager.isPrivate else { return }
        let from = originSpace ?? sourceSpace(of: items) ?? tabManager.currentSpaceID
        let items = from == tabManager.currentSpaceID ? sidebarOrdered(items) : items
        let open = pickedOpenPages(items, from: self)
        confirmProfileCrossing(open, to: spaceID, restoreSpace: originSpace) { [weak self] in
            self?.movePickedToTabs(items, at: index, in: spaceID, group: group, under: parent,
                                   nestEach: true, expandingRuns: expandingRuns)
        }
    }

    /// A picked selection dropped on a space's dot: one profile question for all its open pages, then every row
    /// moves to that space in one change. `originSpace` is where the drag began: the dot's own switch may already
    /// have made the target current, and that must not turn a profile crossing into a silent move. A picked tab
    /// takes every tab nested under it, in the source list's order, as a drop into another window does.
    func listMovePickedToSpace(_ items: [SidebarItem], spaceID: UUID, from originSpace: UUID? = nil,
                               at index: Int? = nil, select: Bool = false, expandingRuns: Bool = true) {
        movePickedToSpace(items, spaceID: spaceID, from: originSpace, at: index, select: select,
                          expandingRuns: expandingRuns,
                          undoName: String(localized: "Move Picked Rows", comment: "Undo action name, shown in the Edit menu as Undo Move Picked Rows."),
                          toast: false)
    }

    private func movePickedToSpace(_ items: [SidebarItem], spaceID: UUID, from originSpace: UUID?,
                                   at index: Int?, select: Bool, expandingRuns: Bool,
                                   undoName: String, toast: Bool) {
        guard !tabManager.isPrivate else { return }
        let from = originSpace ?? sourceSpace(of: items) ?? tabManager.currentSpaceID
        // A drag that has already switched this window keeps the order it was carried in. A menu or a test that
        // moves from the space it is showing reads the sidebar's order now.
        let items = from == tabManager.currentSpaceID ? sidebarOrdered(items) : items
        let run = nestedRun(items, in: from, expandingRuns: expandingRuns)
        let open = pickedOpenPages(items, from: self)
        let movesGroup = items.contains { if case .tabGroup = $0 { true } else { false } }
        var nestedFoldIDs = Set(run.map(\.id))
        for item in items {
            if case .tabGroup(let id) = item { nestedFoldIDs.formUnion(tabManager.tabs(inGroup: id).map(\.id)) }
        }
        let landingIndex = index ?? (items.count == 1 && !run.isEmpty ? 0 : Int.max)
        confirmProfileCrossing(open, to: spaceID, restoreSpace: originSpace) { [weak self] in
            guard let self else { return }
            let change = {
                // Favorites are per profile: they join the target profile's Favorites after the ones there. A space
                // in the same profile already shows them, so nothing moves.
                let targetProfile = Library.shared.profileID(ofSpace: spaceID)
                let movingFavorites = self.pickedFavoriteIDs(in: items).filter {
                    Library.shared.profileID(ofFavorite: $0) != targetProfile
                }
                if !movingFavorites.isEmpty {
                    let slot = Library.shared.favoriteTiles(in: targetProfile).count
                    Library.shared.moveFavorites(movingFavorites, to: slot, in: targetProfile)
                }
                var movedRun = false
                for item in items {
                    switch item {
                    case .tab(let id):
                        if !movedRun, !run.isEmpty {
                            self.tabManager.moveRun(run, to: spaceID, at: landingIndex)
                            movedRun = true
                        } else if movedRun {
                            continue
                        } else if let tab = self.tabManager.tab(with: id), tab.spaceID != spaceID {
                            self.tabManager.moveTabToSpace(tab, spaceID: spaceID, at: landingIndex)
                        }
                    case .bookmark(let id):
                        if Library.shared.isFavorite(id) {
                            // Moved to the target profile's Favorites above, not down as a tab.
                        } else if Library.shared.spaceID(ofBookmark: id) != spaceID {
                            Library.shared.moveBookmark(id, to: Int.max, in: spaceID)
                        }
                    case .folder(let id):
                        if !Library.shared.folders(in: spaceID).contains(where: { $0.id == id }) {
                            Library.shared.moveFolder(id, to: Int.max, in: spaceID, parent: nil)
                        }
                    case .tabGroup(let id):
                        if self.tabManager.tabs(inGroup: id).first?.spaceID != spaceID {
                            self.tabManager.moveGroup(id, to: Int.max, in: spaceID)
                        }
                    default: break
                    }
                }
                // Dropped into the space a drag opened, with the old page still showing: you're there now, so it's
                // the tab you let go of.
                if select, spaceID == self.tabManager.currentSpaceID, let first = run.first,
                   self.shownTab !== self.tabManager.selectedTab {
                    self.tabManager.select(first)
                }
            }
            self.pageChange(undoName,
                            checkingGroupFold: movesGroup, checkingNestedFold: nestedFoldIDs) {
                self.tabManager.leaveTogether { Library.shared.together(change) }
            }
            if toast, let name = Library.shared.space(spaceID)?.name {
                self.toastMoved(items, to: spaceID, name: name)
            }
        }
    }

    private func movePickedNow(_ items: [SidebarItem], around dragged: SidebarItem, to drop: SidebarDrop, in spaceID: UUID) {
        var nestedFoldIDs: Set<UUID> = []
        for item in items {
            guard case .tab(let id) = item, let tab = tabManager.tab(with: id) else { continue }
            nestedFoldIDs.insert(id)
            nestedFoldIDs.formUnion(tabManager.nestedTabs(under: tab).map(\.id))
        }
        pageChange(String(localized: "Move Picked Rows", comment: "Undo action name, shown in the Edit menu as Undo Move Picked Rows."),
                   checkingNestedFold: nestedFoldIDs) { [self] in
            tabManager.together { performPickedMove(items, around: dragged, to: drop, in: spaceID) }
        }
    }

    /// The rows themselves, without an undo step of their own: the caller wraps them in the window whose undo should
    /// take the move back.
    private func performPickedMove(_ items: [SidebarItem], around dragged: SidebarItem, to drop: SidebarDrop, in spaceID: UUID) {
        Library.shared.together {
            var pinned: [SidebarItem] = []
            var primary = dragged
            for item in items {
                switch item {
                case .bookmark(let id):
                    // A favourite card leaves Favorites to become a pinned page at the line.
                    if Library.shared.isFavorite(id) {
                        Library.shared.pinFavorite(id, in: spaceID, at: Library.shared.bookmarks(in: spaceID).count)
                    }
                    bring(item, to: spaceID)
                    pinned.append(item)
                case .folder:
                    bring(item, to: spaceID)
                    pinned.append(item)
                case .tab(let id):
                    guard let tab = tabManager.tab(with: id) else { continue }
                    if tab.spaceID != spaceID { tabManager.moveTabToSpace(tab, spaceID: spaceID, at: 0) }
                    if tab.bookmarkID == nil { tabManager.bookmarkTab(tab, at: Int.max, in: spaceID, keepingGroup: false) }
                    guard let bookmarkID = tab.bookmarkID else { continue }
                    let row = SidebarItem.bookmark(bookmarkID)
                    pinned.append(row)
                    if item == dragged { primary = row }
                case .tabGroup(let id):
                    // A picked group pins as one folder, and the place transaction moves it with the rest.
                    guard tabManager.group(id) != nil,
                          let folder = tabManager.pinGroup(id, at: Library.shared.bookmarks(in: spaceID).count,
                                                           in: spaceID) else { continue }
                    let row = SidebarItem.folder(folder.id)
                    pinned.append(row)
                    if item == dragged { primary = row }
                default:
                    continue
                }
            }
            guard let primaryRow = pinned.first(where: { $0 == primary }) else { return }
            _ = Library.shared.movePicked(pinned, around: primaryRow, to: drop, in: spaceID)
            Library.shared.landedAmongRows(markedPinRows(pinned))
        }
    }

    /// A picked page or folder from another space comes into this one first, so the one place transaction can put it
    /// where the line showed.
    private func bring(_ item: SidebarItem, to spaceID: UUID) {
        switch item {
        case .bookmark(let id):
            if Library.shared.spaceID(ofBookmark: id) != spaceID { Library.shared.moveBookmark(id, to: Int.max, in: spaceID) }
        case .folder(let id):
            if !Library.shared.folders(in: spaceID).contains(where: { $0.id == id }) {
                Library.shared.moveFolder(id, to: Int.max, in: spaceID, parent: nil)
            }
        case .tabGroup(let id):
            if tabManager.tabs(inGroup: id).first?.spaceID != spaceID {
                tabManager.moveGroup(id, to: Int.max, in: spaceID)
            }
        default:
            break
        }
    }

    /// The rows as the sidebar draws them, for ordering a picked set.
    func sidebarOrdered(_ items: [SidebarItem]) -> [SidebarItem] {
        sidebar.list.sidebarOrdered(items)
    }

    /// The whole pick a right-click acts on, in sidebar order. The clicked row starts over unless it is already
    /// picked, as a drag from it does.
    func pickedSidebarItems(including item: SidebarItem) -> [SidebarItem] {
        var items = cardPick.ids.map(SidebarItem.bookmark)
        for row in sidebar.list.marked where !items.contains(row) { items.append(row) }
        guard items.count > 1, items.contains(item) else { return [item] }
        return sidebarOrdered(items)
    }

    /// The picked rows plus every picked card, in sidebar order. A menu that already knows its rows are picked.
    func pickedSidebarItems(with rows: [SidebarItem]) -> [SidebarItem] {
        var items = rows
        for card in cardPick.ids.map(SidebarItem.bookmark) where !items.contains(card) { items.append(card) }
        return sidebarOrdered(items)
    }

    /// A right-clicked picked set to another space: every card, row, folder and group, one profile question and one
    /// undo, exactly as dragging the set to a space's dot does. The caller passes the whole pick, so an unmarked
    /// element still starts over.
    func movePickedSidebarSet(_ items: [SidebarItem], to spaceID: UUID) {
        guard !tabManager.isPrivate else { return }
        let all = sidebarOrdered(items)
        guard !all.isEmpty else { return }
        // The drag's own path, so a tab takes its nested run and keeps every parent. A single tab goes to the top,
        // as dragging it to the dot does; a picked set appends, and one row acts like a plain drag.
        let singleTab: Bool = if all.count == 1, case .tab = all[0] { true } else { false }
        let undoName = String(localized: "Move to Space", comment: "Undo action name, shown in Edit › Undo.")
        movePickedToSpace(all, spaceID: spaceID, from: tabManager.currentSpaceID,
                          at: singleTab ? 0 : Int.max, select: singleTab, expandingRuns: all.count == 1,
                          undoName: undoName, toast: true)
    }

    /// A right-clicked picked set into the tabs: every picked page and folder comes down as tabs in order, one undo.
    func movePickedSidebarSetToTabs(_ items: [SidebarItem]) {
        guard !tabManager.isPrivate else { return }
        let all = sidebarOrdered(items)
        guard !all.isEmpty else { return }
        movePickedToTabs(all, at: tabManager.tabs(in: tabManager.currentSpaceID).count, in: tabManager.currentSpaceID)
    }

    /// `place`: where the next one goes, asked again as the list shifts under them; without it, from `index` on.
    /// `group` and `under parent` come from the line the drop showed, so a set over another window's group joins it
    /// as the row it was dropped on would. A picked parent carries its whole nested run.
    private func movePickedToTabs(_ items: [SidebarItem], at index: Int, in space: UUID,
                                  place: (() -> Int)? = nil, group: UUID? = nil, under parent: UUID? = nil,
                                  nestEach: Bool = false, expandingRuns: Bool = true) {
        let movesGroup = items.contains { if case .tabGroup = $0 { true } else { false } }
        let sourceSpace = items.compactMap { item -> UUID? in
            guard case .tab(let id) = item else { return nil }
            return tabManager.tab(with: id)?.spaceID
        }.first
        let run = sourceSpace.map { nestedRun(items, in: $0, expandingRuns: expandingRuns) } ?? []
        let runCrosses = run.first.map { $0.spaceID != space } ?? false
        var nestedFoldIDs = Set(run.map(\.id))
        for item in items {
            if case .tabGroup(let id) = item { nestedFoldIDs.formUnion(tabManager.tabs(inGroup: id).map(\.id)) }
        }
        pageChange(String(localized: "Move Picked Rows", comment: "Undo action name, shown in the Edit menu as Undo Move Picked Rows."),
                   checkingGroupFold: movesGroup, checkingNestedFold: nestedFoldIDs) { [self] in
            // A folder dropped among the tabs opens its pages there, in its own order, and leaves Pinned.
            let rows = items.map { item -> (item: SidebarItem, pins: [UUID]) in
                switch item {
                case .bookmark(let id): (item, [id])
                case .folder(let id): (item, Library.shared.allBookmarkIDs(inFolder: id))
                default: (item, [])
                }
            }
            // Pages from another space come into this one first: an open one follows its pin only once the library says so.
            Library.shared.together {
                for id in rows.flatMap({ $0.pins }) where !Library.shared.isFavorite(id) && Library.shared.spaceID(ofBookmark: id) != space {
                    Library.shared.moveBookmark(id, to: Int.max, in: space)
                }
            }
            // One redraw for them all, not one for each row.
            tabManager.together {
                Library.shared.together {
                    var next = index
                    var at: Int { place?() ?? next }
                    var first = true
                    var movedRun = false
                    for (item, pins) in rows {
                        if case .tab(let id) = item, let tab = tabManager.tab(with: id) {
                            if runCrosses {
                                guard !movedRun else { continue }
                                tabManager.moveRun(run, to: space, at: at, group: group)
                                next += run.count
                                movedRun = true
                                continue
                            }
                            if tab.spaceID == space {
                                // `place` counts the tab still in the list; a move within the list counts without it.
                                let to = at, isAbove = place != nil && tabManager.tabs(in: space).prefix(to).contains { $0 === tab }
                                let children = tabManager.nestedTabs(under: tab).count
                                tabManager.move(tab, to: isAbove ? to - 1 : to, grouping: group.map { .into($0) } ?? .fit)
                                next += 1 + children
                            } else {
                                let run = [tab] + tabManager.nestedTabs(under: tab)
                                tabManager.moveRun(run, to: space, at: at, group: group)
                                next += run.count
                            }
                        }
                        for id in pins {
                            // One pin may bring down a whole group. Its subfolders' pages go after the group.
                            let before = tabManager.tabs(in: space).count
                            if tabManager.unbookmark(id, toIndex: at, under: (nestEach || first) ? parent : nil, group: group) != nil {
                                next += tabManager.tabs(in: space).count - before
                                first = false
                            }
                        }
                        if case .folder(let id) = item { Library.shared.removeFolder(id) }
                        if case .tabGroup(let id) = item {
                            let members = tabManager.tabs(inGroup: id)
                            guard !members.isEmpty else { continue }
                            tabManager.moveGroup(id, to: at, in: space)
                            next += members.count
                        }
                    }
                }
            }
        }
    }

    /// A whole picked selection dropped into this window's pinned rows from another window: every row lands in the
    /// place that line showed, in one change, after the one profile question for the open pages behind it.
    func listMovePickedToWindow(_ items: [SidebarItem], around dragged: SidebarItem, to drop: SidebarDrop,
                                from source: BrowserWindowController) -> NSView? {
        guard !items.isEmpty, !tabManager.isPrivate, !source.tabManager.isPrivate,
              drop.section == .bookmarks || drop.section == .tabs else { return nil }
        // A live folder fills itself: a picked set never files pages into one.
        if let folder = drop.folder, Library.shared.folder(folder)?.live != nil { return nil }
        let items = source.sidebarOrdered(items)
        let space = tabManager.currentSpaceID
        window?.makeKeyAndOrderFront(nil)
        let open = pickedOpenPages(items, from: source)
        // A picked folder goes with every page inside it.
        let pinned: [UUID] = items.flatMap { item -> [UUID] in
            switch item {
            case .bookmark(let id): [id]
            case .folder(let id): Library.shared.allBookmarkIDs(inFolder: id)
            default: []
            }
        }
        let change = { [weak self] in
            guard let self else { return }
            // Windows that don't share a store hand their tabs over first; a shared one already has them.
            let tabs = self.nestedRun(items, in: source.tabManager.currentSpaceID, from: source.tabManager)
            // Among the tabs, they go in front of the first one at the line that isn't coming along itself.
            let listed = self.tabManager.tabs(in: space), coming = Set(tabs.flatMap(source.tabManager.panes(of:)).map(\.id))
            let next = drop.section == .tabs ? listed.dropFirst(drop.index).first { !coming.contains($0.id) } : nil
            let place = { [tabManager = self.tabManager] in
                let now = tabManager.tabs(in: space)
                return next.flatMap { tab in now.firstIndex { $0 === tab } } ?? now.count
            }
            if self.tabManager.store !== source.tabManager.store, !tabs.isEmpty {
                let run = Set(tabs.map(\.id))
                let roots = drop.section == .tabs ? tabs.filter { $0.parentID == nil || !run.contains($0.parentID!) }.map(\.id) : []
                var nearestMoving: [UUID: UUID] = [:]
                for tab in tabs {
                    var ancestor = tab.parentID
                    var seen: Set<UUID> = []
                    while let above = ancestor, seen.insert(above).inserted {
                        if run.contains(above) { nearestMoving[tab.id] = above; break }
                        ancestor = source.tabManager.tab(with: above)?.parentID
                    }
                }
                source.move(tabs, to: self, at: drop.section == .tabs ? place() : 0, joining: drop.group)
                if drop.section == .tabs {
                    for tab in tabs where self.tabManager.tab(with: tab.id) === tab {
                        if let parent = nearestMoving[tab.id] { tab.parentID = parent }
                        else if let current = tab.parentID, !run.contains(current) { tab.parentID = nil }
                    }
                    self.tabManager.structureChanged()
                }
                if let parent = drop.folder {
                    for id in roots { self.tabManager.tab(with: id)?.parentID = parent }
                    self.tabManager.tab(with: parent)?.isCollapsed = false
                    // Parent IDs are outside the move's own change: redraw after restoring them, or the target list
                    // keeps the level the tab had before it went under this parent.
                    self.tabManager.structureChanged()
                }
                // Tabs alone are where they go with that, in one change.
                if drop.section == .tabs, items.allSatisfy({ if case .tab = $0 { true } else { false } }),
                   tabs.allSatisfy({ $0.spaceID == space }) { return }
            }
            // The open pages behind picked pinned pages come along too, so unpinning turns the same tab into a regular
            // tab here and leaves no copy behind in the other window. A page open in both is kept here only.
            if drop.section == .tabs, self.tabManager.store !== source.tabManager.store {
                for id in pinned {
                    if self.tabManager.bookmarkTab(for: id) != nil {
                        if let live = source.tabManager.bookmarkTab(for: id) { source.tabManager.close(live) }
                    } else if let live = source.tabManager.detachBookmarkTab(id) {
                        self.tabManager.insertBookmarkTab(live, bookmarkID: id)
                    }
                }
            }
            if drop.section == .bookmarks {
                let hasTabs = items.contains { if case .tab = $0 { true } else { false } }
                if hasTabs {
                    self.movePickedNow(items, around: dragged, to: drop, in: space)
                } else {
                    let name = String(localized: "Move Picked Rows", comment: "Undo action name, shown in the Edit menu as Undo Move Picked Rows.")
                    let before = Library.shared.snapshot
                    self.performPickedMove(items, around: dragged, to: drop, in: space)
                    guard before != Library.shared.snapshot else { return }
                    self.registerPinnedUndo(name: name, before: before, with: source)
                }
            } else {
                self.movePickedToTabs(items, at: drop.index, in: space, place: place,
                                      group: drop.group, under: drop.folder)
            }
        }
        // Its other copy closes, asking first if it has changes it may lose.
        askToLeave(drop.section == .tabs ? openInBoth(pinned, with: source) : []) { [weak self] in
            self?.confirmProfileCrossing(open, to: space, then: change)
        }
        return landingRow(for: dragged)
    }

    /// A picked set of pinned rows only, dropped into this window's space from another window: every row moves to
    /// that space's Pinned in the selection's order, in one change. It moves each row itself, so no row can be lost to
    /// a place transaction worked out before the profile question.
    func listMovePinnedSetToWindow(_ items: [SidebarItem], from source: BrowserWindowController) -> NSView? {
        guard items.count > 1, !tabManager.isPrivate, !source.tabManager.isPrivate else { return nil }
        let space = tabManager.currentSpaceID
        window?.makeKeyAndOrderFront(nil)
        let open = pickedOpenPages(items, from: source)
        confirmProfileCrossing(open, to: space) { [weak self] in
            guard let self else { return }
            let name = String(localized: "Move Picked Rows", comment: "Undo action name, shown in the Edit menu as Undo Move Picked Rows.")
            let before = Library.shared.snapshot
            Library.shared.together {
                for item in items {
                    switch item {
                    case .bookmark(let id):
                        if Library.shared.spaceID(ofBookmark: id) != space {
                            Library.shared.moveBookmark(id, to: Int.max, in: space)
                            Library.shared.landedAmongRows([id])
                        }
                    case .folder:
                        self.bring(item, to: space)
                    default:
                        break
                    }
                }
            }
            guard before != Library.shared.snapshot else { return }
            self.registerPinnedUndo(name: name, before: before, with: source)
        }
        return nil
    }

    /// One pinned move across windows, undone from either window that took part.
    private func registerPinnedUndo(name: String, before: Library.Snapshot, with other: BrowserWindowController) {
        let shared = CrossWindowPinnedUndo(before: before, after: Library.shared.snapshot)
        for controller in [self, other] {
            controller.sidebarUndo.registerUndo(withTarget: controller) { target in
                guard !shared.used, target.libraryUnchanged(since: shared.after) else { return }
                shared.used = true
                Library.shared.restore(shared.before, undoing: shared.after)
                target.sidebarUndo.setActionName(name)
            }
            controller.sidebarUndo.setActionName(name)
        }
    }

    /// The open pages behind these pinned pages, looked for in both windows.
    private func openPages(_ ids: [UUID], from source: BrowserWindowController) -> [Tab] {
        var found: [Tab] = []
        var seen = Set<UUID>()
        for id in ids {
            for tab in [tabManager.bookmarkTab(for: id), source.tabManager.bookmarkTab(for: id)].compactMap({ $0 })
            where seen.insert(tab.id).inserted { found.append(tab) }
        }
        return found
    }

    /// The loaded pages that move with an item. Carried from another window (`source`), a kept page counts once for the
    /// two, even loaded in both. `asTab`: it's to be a tab (`TabManager.loadedKept`).
    private func loadedPages(of page: TabManager.RowPage, from source: BrowserWindowController?, asTab: Bool = false) -> [Tab] {
        if case .tab(let id) = page, let source, source.tabManager.tab(with: id) != nil {
            return source.tabManager.loadedPages(of: page, alone: true, asTab: asTab)
        }
        guard let source, case .pinned(let id) = page else { return tabManager.loadedPages(of: page, alone: true, asTab: asTab) }
        let ids = Library.shared.pinnedSplit(containing: id)?.ids ?? [id]
        let both = Set(openPages(ids, from: source).map(\.id))
        return ids.compactMap { id in openPages([id], from: source).first { $0.webView != nil } }
            + tabManager.loadedKept(ids, asTab: asTab).filter { !both.contains($0.id) }
    }

    /// The open pages behind a picked selection: its tabs, its pinned pages (a split's other half included) and every
    /// page inside a picked folder, looked for in every window: from another space, they go there in all of them, among
    /// the tabs too.
    private func pickedOpenPages(_ items: [SidebarItem], from source: BrowserWindowController) -> [Tab] {
        var ids: [UUID] = []
        for item in items {
            switch item {
            case .bookmark(let id):
                ids += Library.shared.pinnedSplit(containing: id).map(\.ids) ?? [id]
            case .folder(let id):
                ids += Library.shared.allBookmarkIDs(inFolder: id)
            default:
                break
            }
        }
        var found = openPages(ids, from: source)
        var seen = Set(found.map(\.id))
        found += tabManager.loadedKept(ids).filter { seen.insert($0.id).inserted }
        for item in items {
            guard case .tab(let id) = item else { continue }
            for manager in [source.tabManager, tabManager] {
                guard let tab = manager.tab(with: id) else { continue }
                for page in [tab] + manager.nestedTabs(under: tab) {
                    for pane in manager.panes(of: page) where seen.insert(pane.id).inserted { found.append(pane) }
                }
            }
        }
        for item in items {
            guard case .tabGroup(let id) = item else { continue }
            for tab in groupOpenPages(id, from: source) where seen.insert(tab.id).inserted {
                found.append(tab)
            }
        }
        return found
    }

    /// Every pane of a group, looked for in both windows: what a group move asks about before it changes profile.
    /// The sheet itself keeps only the loaded panes whose profile changes.
    func groupOpenPages(_ id: UUID, from source: BrowserWindowController) -> [Tab] {
        var found: [Tab] = []
        var seen = Set<UUID>()
        for manager in [source.tabManager, tabManager] {
            for tab in manager.tabs(inGroup: id) {
                for pane in manager.panes(of: tab) where seen.insert(pane.id).inserted { found.append(pane) }
            }
        }
        return found
    }

    /// The row a picked row has in this window after a move: its pinned row, its folder's row, or a tab's pinned row.
    private func landingRow(for item: SidebarItem) -> NSView? {
        switch item {
        case .bookmark(let id):
            return sidebar.list.row(forBookmark: id)
        case .folder(let id):
            return sidebar.list.folderRow(id)
        case .tab(let id):
            return tabManager.tab(with: id)?.bookmarkID.flatMap { sidebar.list.row(forBookmark: $0) }
        default:
            return nil
        }
    }

    func listMoveFolder(_ id: UUID, to index: Int, in spaceID: UUID, parent: UUID?) {
        guard !tabManager.isPrivate else { return }
        let name = parent == nil
            ? String(localized: "Move Folder", comment: "Undo action name, shown in the Edit menu as Undo Move Folder.")
            : String(localized: "Move into Folder", comment: "Undo action name, shown in the Edit menu as Undo Move into Folder.")
        let open = pickedOpenPages([.folder(id)], from: self)
        confirmProfileCrossing(open, to: spaceID) { [weak self] in
            self?.pageChange(name) { Library.shared.moveFolder(id, to: index, in: spaceID, parent: .some(parent)) }
        }
    }
    func listSetFolderOpen(_ id: UUID, _ open: Bool) {
        // Opening and closing isn't an edit to undo. Shut on purpose, it hides its pages that are open now, in any
        // window, as well as the rest (#154).
        let folders = Library.shared.spaces.first { $0.folders?.contains { $0.id == id } == true }?.folders ?? []
        let pages = open ? [] : folders.pages(in: id)
        let tucking = pages.filter { page in WindowManager.shared.controllers.contains { $0.tabManager.bookmarkTab(for: page) != nil } }
        forgetHeldPins(folders.pages(in: id))
        Library.shared.setFolderOpen(id, open, tucking: tucking)
    }
    /// Expand All / Collapse All for a folder and its subfolders (#343).
    func setFolderTreeOpen(_ id: UUID, _ open: Bool) {
        let pages = open ? [] : Library.shared.allBookmarkIDs(inFolder: id)
        let shown = pages.filter { page in WindowManager.shared.controllers.contains { $0.tabManager.bookmarkTab(for: page) != nil } }
        forgetHeldPins(Library.shared.allBookmarkIDs(inFolder: id))
        Library.shared.setFolderTreeOpen(id, open, shown: Set(shown))
    }
    /// Collapse All Folders / Expand All Folders for a space's pinned folders (#343).
    func setAllFoldersOpen(in spaceID: UUID, _ open: Bool) {
        let pages = open ? [] : Library.shared.bookmarks(in: spaceID).map(\.id)
        let shown = pages.filter { page in WindowManager.shared.controllers.contains { $0.tabManager.bookmarkTab(for: page) != nil } }
        forgetHeldPins(Library.shared.bookmarks(in: spaceID).map(\.id))
        Library.shared.setAllFoldersOpen(in: spaceID, open, shown: Set(shown))
    }
    /// A folder opened or shut: the rows it held for pages closed under the pointer go, in every window.
    private func forgetHeldPins(_ ids: some Sequence<UUID>) {
        let ids = Array(ids)
        bothSidebars { $0.list.forgetHeldPins(ids) }
        for controller in WindowManager.shared.controllers where controller !== self { controller.bothSidebars { $0.list.forgetHeldPins(ids) } }
    }
    /// Sorts a space's pinned folders and pages by name, at every level: one change, one undo step. A private window
    /// keeps its pins as they are.
    func sortPinnedTabs(in spaceID: UUID) {
        guard !tabManager.isPrivate else { return }
        let name = String(localized: "Sort Alphabetically", comment: "Undo action name, shown in the Edit menu as Undo Sort Alphabetically.")
        let before = Library.shared.snapshot
        Library.shared.sortPinnedTabs(in: spaceID)
        // Already in order: nothing moved, so no undo step that would do nothing.
        guard Library.shared.snapshot != before else { return }
        recordLibraryUndo(name, before: before)
    }
    /// Whether any of the space's pinned folders is open (or shut, for `open` false).
    static func hasFolders(in spaceID: UUID, isOpen open: Bool) -> Bool {
        Library.shared.folders(in: spaceID).contains { $0.isOpen == open }
    }
    /// Open All in Tabs confirms above this many pages.
    static let openAllAsksPast = 10
    /// The pages this window lists in the folder and its subfolders, in list order.
    func pagesListed(inFolder id: UUID) -> [Bookmark] {
        guard let space = Library.shared.spaceID(ofFolder: id) else { return [] }
        let pins = Library.shared.pins(in: space, isPrivate: tabManager.isPrivate)
        let inside = pins.folders.pages(in: id)
        return pins.pages.filter { inside.contains($0.id) }
    }
    /// Opens every page in the folder and its subfolders as new tabs, in list order, where new tabs go; the first
    /// shows (#343). The pinned pages stay as they are. ⌘Z closes the new tabs again.
    func openAllInTabs(_ folderID: UUID) {
        guard let folder = Library.shared.folder(folderID) else { return }
        let pages = pagesListed(inFolder: folderID)
        guard !pages.isEmpty else { return }
        let open = { [weak self] in
            guard let self else { return }
            self.pageChange(String(localized: "Open All in Tabs", comment: "Item in a folder's context menu in the sidebar: opens every page in the folder and the folders inside it as new tabs.")) { [tabManager] in
                tabManager.newTabs(pages.map { ($0.pageURL, $0.pageTitle) })
            }
        }
        guard pages.count > Self.openAllAsksPast else { open(); return }
        let message = Library.shared.subfolderIDs(of: folderID).isEmpty
            ? String(localized: "Each page in “\(folder.name)” opens in a new tab.", comment: "Message of the sheet that asks before Open All in Tabs opens many tabs at once, from a folder with no folders inside. The folder's name.")
            : String(localized: "Each page in “\(folder.name)” and the folders inside it opens in a new tab.", comment: "Message of the sheet that asks before Open All in Tabs opens many tabs at once. The folder's name.")
        ConfirmSheet.show(in: root.overlay, title: String(localized: "Open \(pages.count) tabs?", comment: "Title of the sheet that asks before Open All in Tabs opens many tabs from a folder at once (more than 10)."),
                          message: message,
                          confirmTitle: String(localized: "Open All", comment: "Button in the sheet that asks before Open All in Tabs opens many tabs from a folder at once.")) { confirmed in
            if confirmed { open() }
        }
    }
    func listSetGroupOpen(_ id: UUID, _ open: Bool) {
        // Folding isn't undoable, as for folders.
        tabManager.setGroupOpen(id, open)
    }
    func listRenameGroup(_ id: UUID, to name: String) {
        pageChange(String(localized: "Rename Group", comment: "Undo action name, shown in the Edit menu as Undo Rename Group.")) { [tabManager] in tabManager.renameGroup(id, to: name) }
    }
    func listMoveGroup(_ id: UUID, to index: Int, in spaceID: UUID) { moveGroup(id, to: index, in: spaceID) }
    /// The group menu's Move to Space: says where it went, with Undo.
    func moveGroupToSpace(_ id: UUID, to spaceID: UUID) {
        let name = Library.shared.space(spaceID)?.name ?? ""
        moveGroup(id, to: Int.max, in: spaceID) { [weak self] in self?.toastMoved([.tabGroup(id)], to: spaceID, name: name) }
    }
    private func moveGroup(_ id: UUID, to index: Int, in spaceID: UUID, then done: (() -> Void)? = nil) {
        let tabs = tabManager.tabs(inGroup: id)
        var nestedFoldIDs = Set(tabs.map(\.id))
        for tab in tabs { nestedFoldIDs.formUnion(tabManager.nestedTabs(under: tab).map(\.id)) }
        confirmProfileCrossing(tabs.flatMap(tabManager.panes(of:)), to: spaceID) { [weak self] in
            guard let self else { return }
            pageChange(spaceID == tabs.first?.spaceID ? String(localized: "Move Group", comment: "Undo action name, shown in the Edit menu as Undo Move Group.")
                       : String(localized: "Move to Space", comment: "Undo action name, shown in the Edit menu as Undo Move to Space."),
                       checkingGroupFold: true, checkingNestedFold: nestedFoldIDs) { [tabManager] in
                tabManager.moveGroup(id, to: index, in: spaceID)
            }
            done?()
        }
    }
    func listAddToGroup(_ tabs: [Tab], group: UUID) {
        let space = tabManager.tabs(inGroup: group).first?.spaceID ?? tabManager.currentSpaceID
        confirmProfileCrossing(tabs.filter { $0.spaceID != space }.flatMap(tabManager.panes(of:)), to: space) { [weak self] in
            guard let self else { return }
            var nestedFoldIDs = Set(tabs.map(\.id))
            for tab in tabs { nestedFoldIDs.formUnion(tabManager.nestedTabs(under: tab).map(\.id)) }
            pageChange(String(localized: "Add to Group", comment: "Undo action name, shown in Edit › Undo."),
                       checkingNestedFold: nestedFoldIDs) { [tabManager] in
                for tab in tabs where tab.bookmarkID == nil {
                    // From another space: move it into the group's first spot.
                    if tab.spaceID != space { tabManager.moveTabToSpace(tab, spaceID: space, at: 0) }
                    tabManager.setGroup(of: tab, to: group)
                }
            }
        }
    }
    func listRenameFolder(_ id: UUID, to name: String) {
        guard !tabManager.isPrivate else { return }
        libraryChange(String(localized: "Rename Folder", comment: "Undo action name, shown in the Edit menu as Undo Rename Folder.")) { Library.shared.renameFolder(id, to: name) }
    }
    func listAsOne(_ name: String, _ body: @escaping () -> Void) { pageChange(name, body) }
    /// A new folder in the current space, holding these pinned pages (or none), named right away in the sidebar.
    /// `inside`: the folder it goes in; left out, the folder its pages share, if any.
    func newFolder(with bookmarkIDs: [UUID] = [], inside: UUID? = nil) {
        guard !tabManager.isPrivate else { return }
        var made: BookmarkFolder?
        libraryChange(String(localized: "New Folder", comment: "Undo action name, shown in the Edit menu as Undo New Folder.")) {
            made = Library.shared.addFolder(named: String(localized: "New Folder", comment: "Name a new folder of pinned tabs gets, until it's renamed."), with: bookmarkIDs, in: tabManager.currentSpaceID,
                                            parent: inside.map { .some($0) } ?? .none)
        }
        guard let made else { return }
        revealNewFolder(made.id)
    }

    /// A folder just made shows, with its name ready to type. From the edge panel it shows in the panel's list, not
    /// the window behind it.
    func revealNewFolder(_ id: UUID) {
        if SidebarListView.isCollapsed(tabManager.currentSpaceID) { SidebarListView.setCollapsed(tabManager.currentSpaceID, false) }
        if EdgeSidebar.shared.isShowing, let mirror = edgeSidebar {
            sidebar.list.reload(animated: false)
            mirror.list.reload(animated: true)
            DispatchQueue.main.async { [weak mirror] in mirror?.list.renameFolder(id) }
            return
        }
        sidebar.list.reload(animated: true)
        DispatchQueue.main.async { [weak self] in self?.sidebar.list.renameFolder(id) }
    }

    /// The list that shows a folder just made or changed: the edge panel's when it is out, and the window's.
    func reloadFolderList() {
        sidebar.list.reload(animated: true)
        if EdgeSidebar.shared.isShowing { edgeSidebar?.list.reload(animated: true) }
    }
    func listMove(_ page: TabManager.RowPage, to place: TabManager.ItemPlace, folder: UUID?, at landing: TabManager.ItemLanding) {
        move(page, to: place, folder: folder, at: landing)
    }
    func listMovePicked(_ tabs: [Tab], around dragged: Tab, to index: Int, in spaceID: UUID, parent: UUID?, group: UUID?) {
        pageChange(String(localized: "Move Picked Rows", comment: "Undo action name, shown in the Edit menu as Undo Move Picked Rows.")) { [tabManager] in
            // `index` comes from the list with only the dragged tab taken out; `movePickedTabs` wants where the
            // dragged tab lands with the whole picked block taken out.
            let full = tabManager.tabs(in: spaceID)
            let movingIDs = Set(tabs.map(\.id))
            let rest = full.filter { !movingIDs.contains($0.id) }
            let withoutDragged = full.filter { $0.id != dragged.id }
            let restIndex: Int
            if index <= 0 {
                restIndex = 0
            } else if index >= withoutDragged.count {
                restIndex = rest.count
            } else {
                let nextID = withoutDragged[index].id
                let cut = full.firstIndex { $0.id == nextID } ?? full.count
                restIndex = rest.filter { tab in
                    (full.firstIndex { $0.id == tab.id } ?? 0) < cut
                }.count
            }
            let block = full.filter { movingIDs.contains($0.id) }
            let offset = block.firstIndex { $0 === dragged } ?? 0
            tabManager.movePickedTabs(tabs, around: dragged, to: restIndex + offset, parent: parent, group: group)
        }
    }
    func listSetNestedTabsCollapsed(_ tab: Tab, _ collapsed: Bool) { tabManager.setNestedTabsCollapsed(tab, collapsed) }
    /// A tab in a window of its own, a little down and to the right of this one, so both stay in view.
    func moveToNewWindow(_ tab: Tab) {
        guard !tabManager.isPrivate, window != nil else { return }
        let target = WindowManager.shared.newWindow(spaceID: tab.spaceID, showCommandBar: false)
        if let frame = nextWindowFrame { target.window?.setFrame(frame, display: true) }
        move([tab], to: target, at: 0)
    }

    /// Open in Zigzag Mini: the tab's page, live, goes into a Zigzag Mini window over this one (or where the tab was
    /// let go, `point`), and the tab leaves the list, as if the page had been opened there. ⌘O there brings it back
    /// as a new tab; ⌘Z here puts it back in its place.
    func openInMini(_ tab: Tab, at point: NSPoint? = nil) {
        guard tabManager.canOpenInMini(tab), let place = tabManager.release(tab) else { return }
        let mini = MiniWindowController.open(moving: tab, from: window, at: point)
        sidebarUndo.registerUndo(withTarget: self) { [weak mini] controller in
            guard let tab = mini?.handBack() else { return }
            controller.tabManager.putBack(tab, at: place)
            controller.window?.makeKeyAndOrderFront(nil)
            controller.sidebarUndo.registerUndo(withTarget: controller) { $0.openInMini(tab) }
            controller.sidebarUndo.setActionName(Self.openInMiniName)
        }
        sidebarUndo.setActionName(Self.openInMiniName)
    }

    /// What ⌘Z says after Open in Zigzag Mini.
    static var openInMiniName: String {
        String(localized: "Open in Zigzag Mini", comment: "Undo action name, shown in the Edit menu as Undo Open in Zigzag Mini.")
    }

    /// Tabs into another window's list at `index` (#167), pages and all, as they are: the window they land in shows
    /// the first and comes forward, and one ⌘Z there sends them back to where they were. A window the move leaves
    /// with no tabs closes, as in Chrome (`closeIfEmptied`). `alone`: the tab leaves its split or group for it, and
    /// that ⌘Z puts it back in. `whole`: the tab group they are, which goes along, name and all. `placement`: a window
    /// opened behind or in the Dock stays there.
    func move(_ tabs: [Tab], to target: BrowserWindowController, at index: Int, alone: Bool = false, joining group: UUID? = nil,
              whole: UUID? = nil, placement: WindowManager.Placement = .front) {
        let moving = tabs.filter { !$0.isClosed && $0.bookmarkID == nil && tabManager.tab(with: $0.id) === $0 }
        guard target !== self, let first = moving.first else { return }
        // Sharing windows (#162) already have them; show the first.
        if target.tabManager.store === tabManager.store {
            hand(first, to: target, placement: placement)
            return
        }
        let left = TabManager.Left()
        let home = moveHome
        home.window = self
        home.frame = window?.frame
        home.space = tabManager.currentSpaceID
        // Each in at the same place, last first, so they keep their order.
        transfer(moving.reversed().map { ($0, index) }, to: target, alone: alone, joining: group, whole: whole.flatMap(tabManager.group), noting: left)
        // The first is the one on screen there, whatever came in after it.
        if target.tabManager.selectedTab !== first { target.tabManager.select(first) }
        if placement == .front { target.window?.makeKeyAndOrderFront(nil) }
        let moveName = String(localized: "Move to Window", comment: "Undo action name, shown in the Edit menu as Undo Move to Window.")
        let movedIDs = moving.map(\.id)
        let folds = target.nestedFoldStates(Set(movedIDs))
        target.sidebarUndo.registerUndo(withTarget: target) { target in
            guard target.tabManager.has(anyOf: left) else { return }
            // Its window closed when they left: they come back in a window where it was, and so do tabs a later ⌘Z
            // sends back to it.
            let source: BrowserWindowController
            if let open = home.window, !open.windowClosed {
                source = open
            } else {
                source = WindowManager.shared.newWindow(spaceID: home.space, showCommandBar: false)
                if let frame = home.frame { source.window?.setFrame(frame, display: true) }
                source.moveHome = home
                home.window = source
            }
            // Closing and reopening a moved page gives it a new id. Redo follows the pages that actually came back.
            let returning = movedIDs.compactMap { target.tabManager.tabNow($0) }.filter { $0.bookmarkID == nil }.map(\.id)
            source.tabManager.takeBack(left, from: target.tabManager, playing: target.playingUnfolded, landed: target.landed)
            source.miniPlayer.soundChanged()
            source.window?.makeKeyAndOrderFront(nil)
            let restoredFolds = source.nestedFoldStates(Set(returning))
            target.sidebarUndo.registerUndo(withTarget: target) { [weak source] target in
                guard let source else { return }
                let tabs = returning.compactMap { source.tabManager.tabNow($0) }
                source.move(tabs, to: target, at: index, alone: alone, joining: group, whole: whole, placement: placement)
                target.sidebarUndo.setActionName(moveName)
            }
            target.sidebarUndo.checkBeforeReplay { [weak source] in
                source?.movedTabFoldsUnchanged(restoredFolds) ?? true
            }
            target.closeIfEmptied()
        }
        target.sidebarUndo.setActionName(moveName)
        target.sidebarUndo.checkBeforeReplay { [weak target] in
            target?.movedTabFoldsUnchanged(folds) ?? true
        }
        closeIfEmptied()
    }

    /// As in takeBack, a reopened tab counts under its new id and a page no longer here stays where it went.
    private func movedTabFoldsUnchanged(_ states: [UUID: Bool]) -> Bool {
        states.allSatisfy { id, folded in
            guard let tab = tabManager.tabNow(id), tab.bookmarkID == nil else { return true }
            return tab.isCollapsed == folded
        }
    }

    /// Shows `tab`'s page in `target`, a sharing window (#162), and brings it forward; this window selects another tab.
    private func hand(_ tab: Tab, to target: BrowserWindowController, placement: WindowManager.Placement = .front) {
        guard target !== self, target.tabManager.store === tabManager.store, !tab.isClosed else { return }
        target.tabManager.select(tab)
        tabManager.moveOn(from: tab)
        if placement == .front { target.window?.makeKeyAndOrderFront(nil) }
    }

    /// Tabs into another window's list, each at its place (`TabManager.take`); extensions hear them leave this window for
    /// that one.
    private func transfer(_ tabs: [(tab: Tab, at: Int)], to target: BrowserWindowController, alone: Bool, joining group: UUID?, whole: TabGroup?,
                          noting left: TabManager.Left) {
        guard tabs.count > 1 || whole != nil else {
            guard let (tab, index) = tabs.first else { return }
            for (page, place) in target.tabManager.take(tab, from: tabManager, at: index, alone: alone, joining: group, noting: left) { landed(page, from: place) }
            return
        }
        target.tabManager.take(tabs, from: tabManager, playing: playingUnfolded, joining: group, whole: whole, noting: left) { landed($0, from: $1) }
        // One playing sound that came along unseen stays in the window, as one you leave playing does.
        target.miniPlayer.soundChanged()
    }

    /// The tab in the mini player. A video folded into its row stays out of sight where its tab goes too.
    private var playingUnfolded: Tab? { miniPlayer.isFolded ? nil : miniPlayer.tab }

    /// A page of this window's is in another's list now; `place`: its place among this one's.
    private func landed(_ page: Tab, from place: Int) {
        if #available(macOS 15.4, *) { ExtensionCenter.tabMoved(page, from: place, in: self) }
    }

    /// ⌘Z in a window opened for `pages`, which this one has anyway as they share their tabs (#162): the window never
    /// runs out of tabs, so it closes while it's still on one of them.
    private func closeIfStillOn(_ pages: [Tab]) {
        guard pages.contains(where: { tabManager.isShowing($0) }),
              WindowManager.shared.controllers.contains(where: { $0 !== self }) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.windowClosed else { return }
            self.window?.close()
        }
    }

    /// Left with no tabs in any space by tabs moving out, the window closes, as in Chrome; pinned tabs and favorites
    /// are every window's, so they don't keep it. Not the only window: that one stays, as an empty window would.
    func closeIfEmptied() {
        guard !tabManager.isPrivate, !tabManager.hasTabs, WindowManager.shared.controllers.contains(where: { $0 !== self }) else { return }
        // After the drag or menu that moved them is done with this window.
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.windowClosed, !self.tabManager.hasTabs else { return }
            self.window?.close()
        }
    }

    /// `group`: the tab group `tabs` are, carried by its name.
    func listDropOutside(_ page: TabManager.RowPage, tabs: [Tab], group: UUID?, at screenPoint: NSPoint) -> Bool {
        guard !tabManager.isPrivate else { return false }
        let over = SidebarListView.window(at: screenPoint)
        let tab = tabManager.place(of: page) == .tabs ? tabs.first : nil
        // Let go with ⌥ held, one tab becomes a Zigzag Mini window there instead of a browser window.
        if let tab, NSEvent.modifierFlags.contains(.option), tabs.count == 1, tabManager.canOpenInMini(tab), isOutsideEveryWindow(screenPoint) {
            openInMini(tab, at: screenPoint)
            return true
        }
        // Onto another window's page: the tabs go there, the first on screen.
        if let over, over !== self {
            guard tab != nil, !over.tabManager.isPrivate else { return false }
            over.window?.makeKeyAndOrderFront(nil)
            over.confirmProfileCrossing(tabs.flatMap(tabManager.panes(of:)), to: over.tabManager.currentSpaceID) { [weak self, weak over] in
                guard let self, let over else { return }
                self.move(tabs, to: over, at: 0, whole: group)
            }
            return true
        }
        guard over == nil else { return false }
        return openInNewWindow(page, along: tabs, group: group, at: screenPoint)
    }

    /// Whether a point on screen is outside every browser window you can see.
    func isOutsideEveryWindow(_ screenPoint: NSPoint) -> Bool {
        window?.frame.contains(screenPoint) != true
            && !WindowManager.shared.controllers.contains { $0.window.map { $0.isInView && $0.frame.contains(screenPoint) } == true }
    }

    /// An item, or one page of its split or group (`alone`), let go outside every window: a new browser window,
    /// roughly where it was let go and whole on that display, shows it. A tab moves there, with the tabs picked with
    /// it (`tabs`) or as the tab group they are (`group`); a pinned page or favorite opens there and stays kept where
    /// it is. One ⌘Z in the new window puts everything back.
    @discardableResult
    func openInNewWindow(_ page: TabManager.RowPage, alone: Bool = false, along tabs: [Tab] = [], group: UUID? = nil, at screenPoint: NSPoint) -> Bool {
        let page = tabManager.resolved(page)
        guard !tabManager.isPrivate, let place = tabManager.place(of: page), !alone || canPullOut(page) else { return false }
        let tab = place == .tabs ? tabManager.liveTab(of: page) : nil
        // A magnet link has no page to show.
        guard tab != nil || (place != .tabs && Library.shared.bookmark(page.id)?.url.scheme?.lowercased() != "magnet") else { return false }
        let target = WindowManager.shared.newWindow(spaceID: tabManager.space(of: page), showCommandBar: false)
        if let window = target.window {
            var frame = window.frame
            frame.origin = NSPoint(x: screenPoint.x - 120, y: screenPoint.y - frame.height + 40)
            if let screen = NSScreen.screens.first(where: { NSMouseInRect(screenPoint, $0.frame, false) }) {
                frame = WindowPlace.fitted(frame, in: screen.visibleFrame)
            }
            window.setFrame(frame, display: true)
        }
        if let tab {
            let front = tabManager.isShowing(tab) ? tabManager.selectedTab : nil
            move(alone || tabs.isEmpty ? [tab] : tabs, to: target, at: 0, alone: alone, whole: group)
            // Sharing windows (#162) only show it: ⌘Z goes back to it here, and closes the window.
            if target.tabManager.store === tabManager.store {
                target.sidebarUndo.registerUndo(withTarget: target) { [weak self] target in
                    target.closeIfStillOn([tab])
                    guard let self, !self.windowClosed else { return }
                    if let front, self.tabManager.tab(with: front.id) === front { self.tabManager.select(front) }
                    self.window?.makeKeyAndOrderFront(nil)
                }
                target.sidebarUndo.setActionName(Self.openInNewWindowName)
            }
        } else {
            showKept(page.id, alone: alone, in: target)
        }
        return true
    }

    /// A pinned page or favorite, or one page of its split (`alone`), shown in `target`, a window made for it: its
    /// open pages go along, as into a window it's carried to, and it opens there as a click opens it. One ⌘Z there
    /// gives those pages back, closes what it opened and closes the window if that leaves it with no tabs.
    private func showKept(_ id: UUID, alone: Bool, in target: BrowserWindowController) {
        guard let mark = Library.shared.bookmark(id) else { return }
        let ids = alone ? [id] : Library.shared.pinnedSplit(containing: id)?.ids ?? [id]
        var came: [(tab: Tab, space: UUID)] = []
        var splits: [TabManager.SplitPair] = []
        let front = tabManager.selectedTab
        // Sharing windows have the same pages (#162): nothing to bring over, and those open already stay open.
        let shares = target.tabManager.store === tabManager.store
        let stay = Set(shares ? ids.filter { tabManager.bookmarkTab(for: $0) != nil } : [])
        if !shares {
            let open = ids.compactMap { tabManager.bookmarkTab(for: $0) }
            for pair in open.compactMap(tabManager.split(for:)) where !splits.contains(pair) { splits.append(pair) }
            for id in ids {
                guard let live = tabManager.bookmarkTab(for: id) else { continue }
                came.append((live, live.spaceID))
                if let live = tabManager.detachBookmarkTab(id) { target.tabManager.insertBookmarkTab(live, bookmarkID: id) }
            }
        }
        if alone { target.tabManager.openBookmark(mark, alone: true) } else { target.openKept(mark) }
        target.window?.makeKeyAndOrderFront(nil)
        target.sidebarUndo.registerUndo(withTarget: target) { [weak self] target in
            let source = self.flatMap { $0.windowClosed ? nil : $0 }
            if shares { target.closeIfStillOn(ids.compactMap { target.tabManager.bookmarkTab(for: $0) }) }
            for id in ids where !stay.contains(id) {
                guard let live = target.tabManager.bookmarkTab(for: id) else { continue }
                if let source, let home = came.first(where: { $0.tab === live }), source.tabManager.bookmarkTab(for: id) == nil,
                   let live = target.tabManager.detachBookmarkTab(id) {
                    source.tabManager.insertBookmarkTab(live, bookmarkID: id, space: home.space)
                } else {
                    target.tabManager.close(live)
                }
            }
            if let source {
                splits.forEach(source.tabManager.restoreSplit)
                if let front, came.contains(where: { $0.tab === front }) || front.bookmarkID.map(stay.contains) == true,
                   source.tabManager.tab(with: front.id) === front { source.tabManager.select(front) }
                source.window?.makeKeyAndOrderFront(nil)
            }
            target.closeIfEmptied()
        }
        target.sidebarUndo.setActionName(Self.openInNewWindowName)
    }

    private static var openInNewWindowName: String {
        String(localized: "Open in New Window", comment: "Undo action name, shown in the Edit menu as Undo Open in New Window.")
    }

    func listDragOverFavorites(at windowPoint: NSPoint?, carrying: TabManager.RowPage?) -> Bool {
        listDragOverFavorites(at: windowPoint, carrying: carrying, multiple: false)
    }

    func listDragOverFavorites(at windowPoint: NSPoint?, carrying: TabManager.RowPage?, multiple: Bool) -> Bool {
        // The drag has left the cards: nothing stays lit.
        guard let windowPoint else {
            clearCardDropTargets()
            return false
        }
        // The favorites first: the first one's place opening or going moves the tiles under it.
        let over = dragOverFavoritesGrid(at: windowPoint, carrying: carrying, multiple: multiple)
        let overTiles = dragOverPinnedTiles(at: over ? nil : windowPoint, carrying: carrying, multiple: multiple)
        return over || overTiles
    }

    /// Carried over the favorites' tiles, or the band where the first would go.
    func dragOverFavoritesGrid(at windowPoint: NSPoint?, carrying: TabManager.RowPage?, multiple: Bool = false) -> Bool {
        let favorites = sidebar.favorites
        // Favorites are shared by every window: a private one doesn't change them.
        let over = !tabManager.isPrivate && windowPoint.map(favorites.takes) == true
        let moves = favorites.tileIDs.isEmpty && favorites.isDropTarget != over
        favorites.isDropTarget = over
        // Settled at once, so what's under the pointer is read where it now is.
        if moves { sidebar.layoutSubtreeIfNeeded() }
        if over, let windowPoint {
            sidebar.pinnedTiles.clearAim()
            favorites.hoverDrop(at: windowPoint, carrying: carrying, multiple: multiple)
        } else {
            favorites.clearAim()
        }
        return over
    }

    func listDropOnFavorites(_ items: [SidebarItem], dragged: SidebarItem) -> Bool { listDropOnFavorites(items, dragged: dragged, from: nil) }

    /// `source`: the other window the rows are carried from.
    func listDropOnFavorites(_ incoming: [SidebarItem], dragged: SidebarItem, from source: BrowserWindowController?) -> Bool {
        guard incoming.allSatisfy(\.canBeFavorite) else { return false }
        let items = expandedCardItems(incoming, in: source?.tabManager ?? tabManager)
        guard let target = takeGridTarget(single: items.count == 1), let page = SidebarListView.rowPage(dragged) else { return false }
        drop(items.compactMap(SidebarListView.rowPage), dragged: page, on: target, from: source)
        return true
    }

    /// Where a grid's hover would put what's carried: among the favorites or the pinned tiles, at a slot or (one
    /// page carried) on a tile's middle.
    private struct GridTarget {
        var tiles: Bool
        var slot: Int?
        var split: (id: UUID, onRight: Bool)?
    }

    /// The grid's offer, taken down as it's read; nil when neither grid is offering.
    private func takeGridTarget(single: Bool) -> GridTarget? {
        let tiles = pinnedTilesTakeDrop
        let grid = tiles ? sidebar.pinnedTiles : sidebar.favorites
        guard grid.isDropTarget, !tabManager.isPrivate else { return nil }
        let target = GridTarget(tiles: tiles, slot: grid.dropIndex, split: single ? grid.splitTarget : nil)
        grid.isDropTarget = false
        return target
    }

    /// Items let go on a grid: the dragged one alone on a tile's middle, or each a tile where the bar showed, after
    /// the one before (a split's pages make one), in list order. One ⌘Z. `source`: the other window they're from.
    private func drop(_ pages: [TabManager.RowPage], dragged: TabManager.RowPage, on target: GridTarget, from source: BrowserWindowController? = nil) {
        let loaded = pages.flatMap { loadedPages(of: $0, from: source) }
        // The sheet hears keys only in the key window.
        if source != nil, loaded.contains(where: { $0.webView != nil && $0.profile !== tabManager.profile }) { window?.makeKeyAndOrderFront(nil) }
        if let split = target.split {
            askCrossing(loaded, to: tabManager.space(of: .pinned(split.id))) { [self] in
                dropOnMiddle(dragged, onto: .pinned(split.id), onRight: split.onRight)
            }
            return
        }
        let tiles = target.tiles
        let count = { [self] in tiles ? shownPinnedTiles.count : Library.shared.favoriteTiles(in: tabManager.profile.id).count }
        let space = tabManager.currentSpaceID
        askCrossing(loaded, to: space) { [self] in
            pageChange(tiles ? SavePath.saveName : String(localized: "Add to Favorites", comment: "Undo action name, shown in the Edit menu as Undo Add to Favorites.")) { [self] in
                var at = target.slot
                for page in pages {
                    let before = count()
                    move(page, to: tiles ? .pinned : .favorites, at: TabManager.ItemLanding(space: space, index: at, asTile: tiles, alone: true))
                    at = at.map { $0 + max(1, count() - before) }
                }
            }
        }
    }

    /// The icon grid beside the sidebar, level with the folder's row; each pick shows at once and can be undone.
    func chooseFolderIcon(_ id: UUID) {
        guard !tabManager.isPrivate else { return }
        guard let folder = Library.shared.folder(id), let row = sidebar.list.folderRow(id) else { return }
        closeFloatingPanels()
        let panel = IconPickerPanel.forFolder(selected: folder.icon) { [weak self] icon in
            self?.libraryChange(String(localized: "Change Icon", comment: "Undo action name, shown in the Edit menu as Undo Change Icon.")) { Library.shared.setIcon(icon, forFolder: id) }
        }
        panel.itemExists = { Library.shared.folder(id) != nil }
        panel.show(beside: row, in: root.overlay, x: root.besideSidebar(width: panel.preferredWidth))
    }

    /// The icon grid beside a tab's row, as for a folder; its plain choice is the site's own icon. A private window's
    /// tabs take one too: it lasts as long as the tab.
    func chooseIcon(for tab: Tab) {
        guard let row = sidebar.list.tabRow(tab.id) else { return }
        closeFloatingPanels()
        let id = tab.id
        // The plain choice is the site's own icon, shown as it is.
        let siteIcon = tab.favicon ?? tab.url.flatMap { FaviconStore.shared.cachedIcon(for: $0) }
        let panel = IconPickerPanel(noneSymbol: "globe", noneImage: siteIcon, noneToolTip: SidebarMenus.useSiteIconTitle, selected: tab.customIcon,
                                    onChooseImage: { [weak self] in if let self, let tab = self.tabManager.tab(with: id) { self.chooseImageIcon(for: tab) } }) { [weak self] icon in
            guard let self, let tab = self.tabManager.tab(with: id) else { return }
            self.setIconWithUndo(icon, for: tab)
        }
        panel.itemExists = { [weak self] in self?.tabManager.tab(with: id) != nil }
        panel.show(beside: row, in: root.overlay, x: root.besideSidebar(width: panel.preferredWidth))
    }

    /// The icon grid beside a pinned page's row or a favorite's tile. Kept in the library, so never from a private
    /// window.
    func chooseIcon(forBookmark id: UUID) {
        guard !tabManager.isPrivate, let bookmark = Library.shared.bookmark(id) else { return }
        let anchor = Library.shared.isFavorite(id) ? sidebar.favorites.tile(for: id) : sidebar.list.bookmarkRow(id)
        guard let anchor else { return }
        closeFloatingPanels()
        let siteIcon = tabManager.bookmarkTab(for: id)?.favicon ?? FaviconStore.shared.cachedIcon(for: bookmark.url)
        let panel = IconPickerPanel(noneSymbol: "globe", noneImage: siteIcon, noneToolTip: SidebarMenus.useSiteIconTitle, selected: bookmark.icon,
                                    onChooseImage: { [weak self] in self?.chooseImageIcon(forBookmark: id) }) { [weak self] icon in
            self?.setIconWithUndo(icon, forBookmark: id)
        }
        panel.itemExists = { Library.shared.bookmark(id) != nil }
        panel.show(beside: anchor, in: root.overlay, x: root.besideSidebar(width: panel.preferredWidth))
    }

    /// Choose Image… in the icon grid: uses an image file as the tab's icon (#303), copied into Zigzag's folder.
    func chooseImageIcon(for tab: Tab) {
        let id = tab.id
        pickPageImage { [weak self] icon in
            guard let self, let tab = self.tabManager.tab(with: id) else { return }
            self.setIconWithUndo(icon, for: tab)
        }
    }

    /// Choose Image… for a pinned page or a favorite.
    func chooseImageIcon(forBookmark id: UUID) {
        guard !tabManager.isPrivate, Library.shared.bookmark(id) != nil else { return }
        pickPageImage { [weak self] icon in self?.setIconWithUndo(icon, forBookmark: id) }
    }

    /// The icon grid for a site, from Site Controls (#310): every tab, pinned page and favorite on the site uses it
    /// unless it has its own. Use Site Icon reverts. Private windows keep it only for the window.
    func chooseSiteIcon(for tab: Tab, at point: NSPoint, besideSidebar: Bool) {
        guard let site = SiteIcons.site(of: tab.url) else { return }
        closeFloatingPanels()
        let store = tabManager.privateStore
        let siteIcon = tab.favicon ?? tab.url.flatMap { FaviconStore.shared.cachedIcon(for: $0) }
        let set: (String?) -> Void = { icon in SiteIcons.set(icon, forSite: site, privateStore: store) }
        let panel = IconPickerPanel(noneSymbol: "globe", noneImage: siteIcon, noneToolTip: SidebarMenus.useSiteIconTitle,
                                    selected: SiteIcons.icon(forSite: site, privateStore: store),
                                    onChooseImage: { [weak self] in self?.pickPageImage(forSite: true, set) }, onPick: set)
        if besideSidebar {
            let x = root.besideSidebar(width: panel.preferredWidth)
            panel.show(at: NSPoint(x: x, y: point.y), in: root.overlay, growsFrom: CGPoint(x: root.sidebarOnRight ? 1 : 0, y: 0.1))
        } else {
            panel.show(at: point, in: root.overlay, growsFrom: CGPoint(x: 0.5, y: 0))
        }
    }

    private func pickPageImage(forSite: Bool = false, _ done: @escaping (String) -> Void) {
        guard let window else { return }
        closeFloatingPanels()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = PageImageIcon.types
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Choose", comment: "Button of the panel that picks an image file as a tab's, pinned tab's or favorite's icon.")
        panel.message = forSite
            ? String(localized: "Choose an image to use as this site’s icon.", comment: "Message of the panel that picks an image file (SVG, PNG and others) as a whole site's icon, from Choose Image… under the icon choices Site Controls opens.")
            : String(localized: "Choose an image to use as this page’s icon.", comment: "Message of the panel that picks an image file (SVG, PNG and others) as a tab's, pinned tab's or favorite's icon, from Choose Image… under its icon choices.")
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.usePageImage(url, done)
        }
    }

    /// Reads the file into an icon, or shows why it can't.
    func usePageImage(_ url: URL, _ done: @escaping (String) -> Void) {
        Task { [weak self] in
            do throws(PageImageIcon.Failure) {
                done(try await PageImageIcon.store(url))
            } catch {
                guard let host = self?.window?.contentView else { return }
                ConfirmSheet.notice(in: host, title: String(localized: "Couldn’t use this picture", comment: "Title of the notice when an image file chosen as a page's icon can't be used."),
                                    message: Self.pageImageFailure(error))
            }
        }
    }

    static func pageImageFailure(_ failure: PageImageIcon.Failure) -> String {
        switch failure {
        case .tooLarge:
            String(localized: "That file is larger than 1 MB. Choose a smaller image.", comment: "Message of the notice when an image file chosen as a page's icon is too big.")
        case .unreadable:
            String(localized: "Zigzag can’t read that file as an image. Choose an SVG, PNG, JPEG, HEIC, PDF or ICNS file.", comment: "Message of the notice when an image file chosen as a page's icon can't be read.")
        }
    }

    func listDropOnMiddle(_ page: TabManager.RowPage, onto target: TabManager.RowPage, onRight: Bool) { dropOnMiddle(page, onto: target, onRight: onRight) }
    func listZoomPane(_ tab: Tab) { toggleZoom(tab) }

    func listDragOverPage(at windowPoint: NSPoint?, item: SidebarItem) {
        // Over the bookmarks bar: bookmarked where the line shows, not opened beside the page.
        if root.bookmarksBar.carry(bookmarkable(item) != nil ? windowPoint : nil) {
            dragPageDrop = nil
            root.splitDropHint.show(nil)
            return
        }
        let hint = root.splitDropHint
        // Only where the one rule takes the page (`TabManager.middleDrop`).
        guard let windowPoint, let page = SidebarListView.rowPage(item), let current = shownTab ?? tabManager.selectedTab,
              let drop = hint.drop(at: windowPoint, shape: tabManager.split(for: current)?.shape, gap: root.paneGap),
              tabManager.middleDrop(page, onto: .tab(current.id), at: .area(drop.kind)) != nil else {
            dragPageDrop = nil
            hint.show(nil)
            return
        }
        hint.incoming = carried(item)
        // The same place on the page is the same offer: the hint keeps its zone, and only the pill under the pointer
        // can move. A new place on it shows the new offer, and taps once.
        hint.follow(windowPoint)
        guard drop != dragPageDrop else { return }
        dragPageDrop = drop
        if drop.kind != hint.drop?.kind { Haptics.snap() }
        hint.show(drop)
    }

    /// The icon and title of a row carried over the page, as its row shows them.
    func carried(_ item: SidebarItem) -> (icon: NSImage?, title: String)? {
        switch item {
        case .tab(let id):
            return tabManager.tab(with: id).map { ($0.displayIcon, $0.displayTitle) }
        case .bookmark(let id):
            if let tab = tabManager.bookmarkTab(for: id) { return (tab.displayIcon, tab.displayTitle) }
            return Library.shared.bookmark(id).map { ($0.displayIcon, $0.title) }
        default:
            return nil
        }
    }

    /// Where a tab let go at a window point would open beside `current` and the pages with it (#160): the hint over
    /// that half or quarter, with a tick as it moves to another.
    func showDropHint(at windowPoint: NSPoint, beside current: Tab) {
        root.splitDropHint.follow(windowPoint)
        let drop = root.splitDropHint.drop(at: windowPoint, shape: tabManager.split(for: current)?.shape, gap: root.paneGap)
        if let drop, drop.kind != root.splitDropHint.drop?.kind { Haptics.snap() }
        root.splitDropHint.show(drop)
    }

    func listDropOnPage(_ item: SidebarItem) -> Bool {
        if let page = bookmarkable(item), root.bookmarksBar.dropCarried(page.url, title: page.title) { return true }
        let drop = root.splitDropHint.drop
        root.splitDropHint.show(nil)
        // The page showing, which after a space flip mid-drag isn't that space's selected tab.
        guard let drop, let page = SidebarListView.rowPage(item), let current = shownTab ?? tabManager.selectedTab,
              tabManager.middleDrop(page, onto: .tab(current.id), at: .area(drop.kind)) != nil else { return false }
        // A pinned page not loaded yet opens as part of the change, so ⌘Z puts it back unloaded.
        dropOnMiddle(page, onto: .tab(current.id), at: .area(drop.kind))
        return true
    }

    func listMoveToWindow(_ tabs: [Tab], controller: BrowserWindowController, index: Int, joining group: UUID?) -> Bool {
        listMoveToWindow(tabs, controller: controller, index: index, joining: group, under: nil)
    }

    func listMoveToWindow(_ tabs: [Tab], controller: BrowserWindowController, index: Int, joining group: UUID?,
                          under parent: UUID? = nil) -> Bool {
        guard !tabManager.isPrivate, !controller.tabManager.isPrivate else { return false }
        controller.window?.makeKeyAndOrderFront(nil)
        let space = controller.tabManager.currentSpaceID
        let movingIDs = Set(tabs.map(\.id))
        let roots = tabs.filter { $0.parentID == nil || !movingIDs.contains($0.parentID!) }.map(\.id)
        controller.confirmProfileCrossing(tabs.flatMap(tabManager.panes(of:)), to: space) { [weak self, weak controller] in
            guard let self, let controller else { return }
            guard controller.tabManager.store === self.tabManager.store, let first = tabs.first else {
                self.move(tabs, to: controller, at: index, joining: group)
                if let parent {
                    for id in roots { controller.tabManager.tab(with: id)?.parentID = parent }
                    controller.tabManager.tab(with: parent)?.isCollapsed = false
                    // The move notified while the tab was still at the group's top level. Put the new level on
                    // screen after restoring its parent.
                    controller.tabManager.structureChanged()
                }
                return
            }
            // Sharing windows (#162): move to the same list position in that window's space and show the first.
            controller.pageChange(String(localized: "Move to Window", comment: "Undo action name, shown in the Edit menu as Undo Move to Window.")) {
                let grouping: TabManager.Grouping = group.map { .into($0) } ?? .fit
                // Insert last first at one index to keep their order.
                for tab in tabs.reversed() where !tab.isClosed && tab.bookmarkID == nil {
                    // Index counted with the tab still in the list, as the other window draws it; moves count without.
                    let at = controller.tabManager.tabs(in: space).firstIndex { $0 === tab } ?? Int.max
                    if tab.spaceID == space { controller.tabManager.move(tab, to: at < index ? index - 1 : index, grouping: grouping) } else { controller.tabManager.move(tab, to: index, in: space, grouping: grouping) }
                }
                if let parent {
                    for id in roots { controller.tabManager.tab(with: id)?.parentID = parent }
                    controller.tabManager.tab(with: parent)?.isCollapsed = false
                    controller.tabManager.structureChanged()
                }
            }
            self.hand(first, to: controller)
        }
        return true
    }

    /// The PR 9 call spelling: a destination group and the tab the dropped rows nest under.
    func listMoveToWindow(_ tabs: [Tab], controller: BrowserWindowController, index: Int,
                          group: UUID?, parent: UUID?) -> Bool {
        listMoveToWindow(tabs, controller: controller, index: index, joining: group, under: parent)
    }

    func listMovePinnedToWindow(_ bookmarkID: UUID, controller: BrowserWindowController, to drop: SidebarDrop?,
                                at screenPoint: NSPoint) -> NSView? {
        guard !tabManager.isPrivate, !controller.tabManager.isPrivate else { return nil }
        return controller.takePinned(bookmarkID, from: self, to: drop, at: screenPoint)
    }

    /// Tabs from another window dropped among this window's pinned rows: each becomes a pinned page here, at the gap or
    /// in the folder the line showed. This window comes forward, and one undo takes the pins back.
    func listPinTabToWindow(_ tabs: [Tab], from source: BrowserWindowController, at drop: SidebarDrop) -> NSView? {
        guard let tab = tabs.first, !tabManager.isPrivate, !source.tabManager.isPrivate else { return nil }
        let space = tabManager.currentSpaceID
        window?.makeKeyAndOrderFront(nil)
        confirmProfileCrossing(tabs, to: space) { [weak self, weak source] in
            guard let self else { return }
            // Another window's own list: the tabs come here first, then pin. Shared windows already have them.
            if self.tabManager.tab(with: tab.id) !== tab { source?.move(tabs, to: self, at: 0) }
            self.pinTabsNow(tabs, at: drop, in: space)
        }
        guard let bookmarkID = tab.bookmarkID else { return nil }
        return sidebar.list.row(forBookmark: bookmarkID)
    }

    /// A single tab from another window dropped among this window's pinned rows.
    func listPinTabToWindow(_ tab: Tab, from source: BrowserWindowController, at drop: SidebarDrop) -> NSView? {
        listPinTabToWindow([tab], from: source, at: drop)
    }

    func listSwitchSpaceDuringDrag(_ spaceID: UUID) {
        // Switch without changing the selected tab, so the page doesn't jump while you drag.
        showSpaceWhileCarrying(spaceID)
    }

    func listMenu(forMarked items: [SidebarItem]) -> NSMenu? { SidebarMenus.markedMenu(for: items, controller: self) }

    /// Pinned pages for picked rows, pinning the tabs among them (in order) first.
    func pinnedIDs(for items: [SidebarItem]) -> [UUID] {
        items.compactMap { item in
            switch item {
            case .bookmark(let id): return id
            case .tab(let id):
                guard let tab = tabManager.tab(with: id) else { return nil }
                if tab.bookmarkID == nil { move(.tab(id), to: .pinned, at: TabManager.ItemLanding(alone: true)) }
                return tab.bookmarkID
            default: return nil
            }
        }
    }

    /// A part of a split row gets its own page's menu: a tab's, or a pinned page's.
    func listMenu(for item: SidebarItem, page: Tab?) -> NSMenu? {
        if let page { return SidebarMenus.itemMenu(for: .tab(page.id), controller: self) }
        return listMenu(for: item)
    }

    func listShowProfiles() {
        if EdgeSidebar.shared.isShowing { bringForwardForEdge() }
        SettingsPage.open(.profiles, in: self)
    }

    func listMenu(for item: SidebarItem) -> NSMenu? {
        switch item {
        case .header: return sidebarSpaceMenu(for: tabManager.currentSpaceID, anchor: sidebar.list.headerView)
        case .tab(let id): return tabManager.tab(with: id).map { _ in SidebarMenus.itemMenu(for: .tab(id), controller: self) }
        case .bookmark(let id): return Library.shared.bookmark(id).map { _ in SidebarMenus.itemMenu(for: .pinned(id), controller: self) }
        case .folder(let id): return Library.shared.folder(id).map { SidebarMenus.folderMenu(for: $0, controller: self) }
        case .tabGroup(let id): return tabManager.group(id).map { SidebarMenus.groupMenu(for: $0, controller: self) }
        default: return nil
        }
    }

    func sidebarOpenCommandBar() {
        if EdgeSidebar.shared.isShowing { bringForwardForEdge() }
        if editsWidenedAddress() { return }
        commandBar.show(mode: .editCurrent)
    }

    /// The folded column widened shows the address: it's edited there, in place, the column staying out (#1010).
    func editsWidenedAddress() -> Bool {
        guard root.isFolded, root.isSidebarFloatingVisible, !sidebar.address.isHiddenOrHasHiddenAncestor else { return false }
        opensOnWidenedAddress = true
        defer { opensOnWidenedAddress = false }
        commandBar.show(mode: .editCurrent, anchor: sidebar.address)
        return true
    }
    func sidebarSwitchSpace(_ id: UUID) { tabManager.switchToSpace(id) }

    func sidebarAddMenu() -> [MenuPanel.Entry] { SidebarMenus.addPanel(controller: self) }
    /// The folded column's space key (#737): your spaces with their ⌃ keys, the one you're in checked, then the +'s.
    func foldedSpaceMenu() -> [MenuPanel.Entry] {
        let current = tabManager.currentSpaceID
        var entries: [MenuPanel.Entry] = sidebar.listedSpaces().enumerated().map { i, space in
            // Its icon, or its name's first letter, as on the key.
            .item(MenuPanel.Item(title: space.name, image: space.icon.map { IconChoice.mark($0, side: Tokens.Sidebar.favicon) } ?? IconChoice.initial(of: space.name, side: Tokens.Sidebar.favicon),
                                 shortcut: i < 9 ? "⌃\(i + 1)" : "", isCurrent: space.id == current) { [weak self] in
                self?.sidebarSwitchSpace(space.id)
            })
        }
        let add = sidebarAddMenu()
        if !add.isEmpty { entries += [.separator] + add }
        return entries
    }
    func sidebarBlankMenu() -> [MenuPanel.Entry] { SidebarMenus.blankPanel(controller: self) }
    /// Same as ⌘T: the new tab command bar, or an extension's new tab page.
    func sidebarDoubleClickedBlank() {
        // In the panel, its own bar, over the app in front.
        if EdgeSidebar.shared.isShowing { listNewTab(); return }
        if !(commandBar.isVisible && commandBar.mode == .newTab) { newTab(nil) }
    }
    func sidebarShowDownloads(from view: NSView) {
        // In the panel, the list opens over the panel in place: bringing the whole browser forward to show a
        // downloads list takes the user out of what they were doing and hides the panel they asked from.
        if EdgeSidebar.shared.isShowing {
            EdgeSidebar.shared.showDownloads(from: view, in: self)
            return
        }
        DownloadsPanel.show(from: view, in: self)
    }
    func sidebarShowMinis(from view: NSView) {
        // In the edge panel, over the panel in place, as Downloads.
        if EdgeSidebar.shared.isShowing {
            EdgeSidebar.shared.showMinis(from: view, in: self)
            return
        }
        MiniListPanel.show(from: view, in: self)
    }
    /// A space dot's menu: Edit Space… opens at the dot.
    func sidebarSpaceMenu(for id: UUID) -> NSMenu? {
        sidebarSpaceMenu(for: id, anchor: (EdgeSidebar.shared.isShowing ? edgeSidebar : sidebar)?.dot(for: id))
    }

    private func sidebarSpaceMenu(for id: UUID, anchor: NSView?) -> NSMenu? {
        let menu = SidebarMenus.spaceMenu(for: id, controller: self, anchor: anchor)
        return menu.items.isEmpty ? nil : menu
    }
}

// MARK: - Debug hooks

#if DEBUG
extension BrowserWindowController {
    /// The set a card drag froze at its first move.
    func debugCardDragItems() -> [SidebarItem] { cardDragItems ?? [] }

    func debugHover(index: Int) {
        let tabs = tabManager.currentTabs
        guard tabs.indices.contains(index), let row = sidebar.list.row(for: tabs[index]) else { previews.debugRow = nil; return }
        previews.debugRow = row
        previews.hover(tabs[index], row: row, bookmark: nil)
    }
    func debugSwitcher() {
        let down = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control], timestamp: 0, windowNumber: window?.windowNumber ?? 0,
                                    context: nil, characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48)!
        _ = switcher.handle(down)
    }
    func debugSpaceSwitcher(_ arg: String) {
        if arg.hasPrefix("state ") {
            try? spaceSwitcher.debugState.write(toFile: String(arg.dropFirst(6)), atomically: true, encoding: .utf8)
            return
        }
        // "again" and "back": ⌥⌘S and ⇧⌥⌘S pressed while it's up, as the window hands them over.
        let keys: [String: (UInt16, String, NSEvent.ModifierFlags)] = [
            "down": (125, "", []), "up": (126, "", []), "tab": (48, "\t", []), "return": (36, "\r", []), "esc": (53, "\u{1b}", []),
            "again": (1, "s", [.command, .option]), "back": (1, "S", [.command, .option, .shift]),
        ]
        guard let (code, chars, flags) = keys[arg] ?? Int(arg).map({ (UInt16(18), String($0), []) }) else { showSpaceSwitcher(nil); return }
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window?.windowNumber ?? 0,
                                     context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
        _ = spaceSwitcher.handle(event)
    }
}
#endif

// MARK: - The sidebar at the screen's edge (#363)

extension BrowserWindowController {
    /// Runs a change on the window's sidebar and, once the edge has made it, on the edge's.
    fileprivate func bothSidebars(_ change: (SidebarView) -> Void) {
        change(sidebar)
        if let edgeSidebar { change(edgeSidebar) }
    }

    /// The sidebar's width now, which the edge's card takes.
    var edgeSidebarWidth: CGFloat { max(root.sidebarWidth, Tokens.Metric.sidebarMinWidth) }
    var edgeSidebarOnRight: Bool { root.sidebarOnRight }

    /// The edge's sidebar, up to date with this window's, ready to show.
    func prepareEdgeSidebar() -> SidebarContainer {
        let (mirror, container) = edgeSidebarViews()
        mirror.isPrivate = tabManager.isPrivate
        mirror.isOnRight = root.sidebarOnRight
        mirror.currentSpaceID = tabManager.currentSpaceID
        mirror.reloadSpaces(current: tabManager.currentSpaceID)
        mirror.list.reload(animated: false)
        mirror.setUpdateCard(Updater.shared.cardState)
        reloadFavorites()
        downloadsChanged()
        minisChanged()
        updateNowPlaying()
        copyEdgeLook()
        return container
    }

    /// The setting went off: the edge's sidebar goes rather than taking updates until restart.
    func discardEdgeSidebar() {
        edgeContainer?.removeFromSuperview()
        edgeSidebar = nil
        edgeContainer = nil
    }

    /// The edge's card wears the space's look, as the window's floating sidebar does.
    fileprivate func copyEdgeLook() {
        guard let edgeContainer else { return }
        let own = root.sidebarContainer
        edgeContainer.isFloating = true
        edgeContainer.tint = own.tint
        edgeContainer.gradient = own.gradient
        edgeContainer.grain = own.grain
        edgeContainer.texture = own.texture
        edgeContainer.windowGlass = own.windowGlass
        edgeContainer.appearance = window?.contentView?.effectiveAppearance
    }

    /// A space's key moved along the bar at the bottom, in the window's sidebar and the edge's: one ⌘Z.
    private func wireSpaceMoves(_ bar: SidebarView) {
        bar.onMoveSpace = { [weak self] id, index in
            guard let self, !self.tabManager.isPrivate else { return }
            // The bar leaves out spaces this window doesn't list, like AI Apps', so its places aren't the library's.
            let others = self.tabManager.listedSpaces.map(\.id).filter { $0 != id }
            let next = SpaceReorder.next(id, at: index, among: others, in: Library.shared.spaces.map(\.id))
            self.libraryChange(String(localized: "Move Space", comment: "What Edit › Undo undoes after a space is dragged to a new place.")) {
                Library.shared.moveSpace(id, before: next)
            }
        }
    }

    private func edgeSidebarViews() -> (SidebarView, SidebarContainer) {
        if let edgeSidebar, let edgeContainer { return (edgeSidebar, edgeContainer) }
        let mirror = SidebarView(frame: .zero)
        mirror.delegate = self
        // A list to pick from: the address row stays in the window, and rows and tiles don't drag out of the panel.
        mirror.showsAddressRow = false
        mirror.list.allowsDragging = false
        mirror.favorites.allowsDragging = false
        mirror.pinnedTiles.allowsDragging = false
        mirror.hoversWhileInactive = true
        mirror.onEditSpace = { [weak self, weak mirror] id in self?.openSpaceEditor(id, anchor: mirror?.dot(for: id)) }
        wireSpaceMoves(mirror)
        mirror.onSwipeSpace = { [weak self, weak mirror] offset in
            self?.swipeSpace(by: offset, from: mirror) ?? false
        }
        mirror.listedSpaces = { [weak tabManager] in tabManager?.listedSpaces ?? Library.shared.yourSpaces }
        mirror.showsTheirSpace = { [weak self] in self.map { Headless.switcherShowsTheirSpace(in: $0.tabManager) } ?? false }
        mirror.onShowTheirSpace = { [weak self] in Headless.showWindow(over: self) }
        mirror.onSwipeLook = { [weak self] space, share, side in self?.swipeLook(toward: space, share: share, side: side) }
        mirror.onSwipeSettle = { [weak self] id, settle in self?.landSwipeLook(on: id, like: settle) }
        mirror.selectedFavorite = { [weak self] space in self?.selectedFavorite(in: space) }
        mirror.selectedTab = { [weak self] space in self?.tabManager.selectedTab(in: space) }
        mirror.favorites.onOpen = { [weak self] favorite in
            self?.bringForwardForEdge()
            self?.openKept(favorite)
        }
        mirror.favorites.onMenu = { [weak self] favorite in
            guard let self else { return nil }
            return SidebarMenus.itemMenu(for: .pinned(favorite.id), controller: self)
        }
        mirror.pinnedTiles.onOpen = { [weak self] page in self?.listOpenBookmark(page) }
        mirror.pinnedTiles.onMenu = { [weak self] page in self?.listMenu(for: .bookmark(page.id)) }
        wireTilePreview(mirror.favorites)
        wireTilePreview(mirror.pinnedTiles)
        wireTileClosing(mirror.favorites)
        wireTileClosing(mirror.pinnedTiles)
        mirror.list.onFold = { [weak self] in self?.reloadPinnedTiles() }
        mirror.onNowPlayingShow = { [weak self] tab in
            self?.bringForwardForEdge()
            self?.tabManager.select(tab)
        }
        // Play and pause stay over the app in front.
        mirror.onNowPlayingToggle = { [weak self] tab in self?.toggleNowPlaying(tab) }
        mirror.onNowPlayingHide = { [weak self] tab in self?.hideNowPlaying(tab) }
        mirror.onNowPlayingMenu = { [weak self] tab in self?.nowPlayingMenu(for: tab) }
        // Only Show Video is offered there: the edge's sidebar has no dock.
        mirror.onNowPlayingDock = { [weak self] tab in
            if self?.miniPlayer.dockControl(for: tab) == .show { self?.miniPlayer.pressDockControl(for: tab) }
        }
        mirror.updateCard.onRestart = { Updater.shared.restartToUpdate() }
        mirror.updateCard.onHide = { Updater.shared.dismissCard() }
        mirror.updateCard.onUpdate = { Updater.shared.getUpdate() }
        mirror.updateCard.onSkip = { Updater.shared.skipOffered() }
        let container = SidebarContainer(sidebar: mirror)
        edgeSidebar = mirror
        edgeContainer = container
        return (mirror, container)
    }

    /// Something picked in the edge's panel: the panel goes and this window comes forward, as from the Dock.
    func bringForwardForEdge() {
        EdgeSidebar.shared.hide(animated: false)
        guard let window else { return }
        ComingForward.asks("a pick in the edge sidebar")
        if NSApp.isHidden { NSApp.unhide(nil) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    /// A menu item from the edge's panel acts on this window's sidebar: rename, a new folder, the space editor.
    func revealSidebarForEdge() {
        if !root.chromeSidebarShown && !root.isSidebarFloatingVisible { root.reveal(true) }
    }
}

// MARK: - The command bar in a browser window

extension BrowserWindowController: CommandBarHost {
    var commandBarOverlay: NSView { root.overlay }
    var commandBarPageFrame: NSRect { root.cardFrame }
    /// With New Split View's empty pane, the pages' strips up in the bar too: they're the panes'.
    var commandBarClickArea: NSRect {
        newPane == nil ? root.cardFrame : root.tileTargets.reduce(root.cardFrame) { $0.union($1) }
    }
    /// A split pane's address when asked for; else the address above the page, or the sidebar's while the sidebar
    /// shows docked; with neither, where the bar's address would be (#733).
    func commandBarAnchor(asked: NSView?) -> NSView? {
        if let asked { return asked }
        // In split view under the bar, the bar's address steps aside: the address of the pane you're in, as ⌘L edits
        // that pane's page.
        if root.stripsInBar { return focusedPaneAddress.isHidden ? nil : focusedPaneAddress }
        // With the top bar, the site pill opens in place, as in panes.
        if root.chromeBarShown, root.topBar.holdsAddress { return root.topBar.pill.isHidden ? nil : root.topBar.pill }
        if root.showsWholeSidebar && !root.isSidebarFloatingVisible { return sidebar.address }
        return placedAddressStandIn()
    }

    /// The bar's address row, at the top of the page you're in, clear of the traffic lights.
    private func placedAddressStandIn() -> NSView {
        let overlay = root.overlay
        if addressStandIn.superview !== overlay {
            addressStandIn.isHidden = true
            overlay.addSubview(addressStandIn)
        }
        let page = focusedPaneFrame
        let row = root.topBarFrame
        let height = Tokens.Sidebar.addressHeight
        let y = round(row.minY + root.topBarGeometry.midY - height / 2)
        var lead = page.minX + Tokens.Space.x8
        let trail = page.maxX - Tokens.Space.x8
        if let zoom = browserWindow.standardWindowButton(.zoomButton), !zoom.isHiddenOrHasHiddenAncestor, browserWindow.trafficLightsOnScreen {
            let lights = zoom.convert(zoom.bounds, to: overlay)
            if lights.maxY > y, lights.minY < y + height { lead = max(lead, lights.maxX + Tokens.Space.x4) }
        }
        let width = max(0, min(Tokens.Metric.commandBarWidth, trail - lead))
        let x = min(max(round(page.midX - width / 2), lead), trail - width)
        addressStandIn.frame = NSRect(x: x, y: y, width: width, height: height)
        return addressStandIn
    }
    var commandBarTabs: TabManager? { tabManager }
    var commandBarIsMovable: Bool { true }
    var commandBarStandsOnField: Bool { root.hasEmptySearch }
    var commandBarProfile: Profile { tabManager.profile }
    var commandBarTab: Tab? { tabManager.selectedTab }
    var commandBarSpace: SpaceInfo? { tabManager.currentSpace }
    var commandBarIsPrivate: Bool { tabManager.isPrivate }

    /// One floating thing at a time. Over the tab overview, the overview steps aside: whatever you open or search for
    /// shows in the window, not behind the overview.
    func commandBarWillShow() {
        root.emptySearchGivesWay = true
        if desk.isVisible { desk.hide(openingTab: nil) }
        // Out over the folded column, the sidebar goes back: the bar is on the window, not on it (#1010). Opened on
        // the widened column's own address, it stays.
        if root.isFolded, root.isSidebarFloatingVisible, !opensOnWidenedAddress { root.reveal(false) }
        // Typing goes to the bar, not to Capture's keys.
        capture.cancel()
        // Nor to a panel left open: its Return and Esc are the bar's now.
        closeFloatingPanels()
        // Windows of their own, they would cover the bar: Look Up goes, a Mini over the page comes back after it.
        linkPreview?.dismiss()
        commandBarIsOut = true
        inPageMini.browserLayoutChanged()
        // The sidebar slid out over the page steps aside too: the bar would open over its edge, and typing is no
        // time for it. Not while something holds it out (the guide pointing into it), nor when the bar opens on the
        // widened column's own address.
        if !opensOnWidenedAddress { root.reveal(false) }
    }

    func commandBarRestoreFocus() {
        // Reader's article, while it covers the page.
        if let page = findableWebView { window?.makeFirstResponder(page) }
    }

    /// The Whole Screen's bar came down for the command bar; it goes with it. A question that waited comes up.
    func commandBarDidHide() {
        root.emptySearchGivesWay = false
        commandBarIsOut = false
        if root.isImmersive { root.hideTopBar() }
        inPageMini.browserLayoutChanged()
        PageQuestions.barClosed(in: self)
        restoreTitlebarRevealedBars()
    }
}

/// Which page Handoff offers to your other devices, and the one activity that offers it.
enum HandoffPage: Equatable {
    case page(url: URL, title: String)

    /// A web page another device can open: http or https, not private, not an error page, not on this Mac, no
    /// password in its address. Zigzag Mini and web apps never offer theirs, as Safari's web apps don't.
    static func advertised(url: URL?, title: String, isPrivate: Bool, errorPage: Bool) -> HandoffPage? {
        guard !isPrivate, !errorPage, let url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host(), !host.isEmpty, !LocalReceivers.isLoopback(host: host),
              url.user() == nil, url.password() == nil else { return nil }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return .page(url: url, title: trimmed.isEmpty ? host : trimmed)
    }

    /// The activity kept current for `page`, reusing `activity`; nil invalidates it.
    static func update(_ activity: NSUserActivity?, to page: HandoffPage?) -> NSUserActivity? {
        guard case let .page(url, title)? = page else {
            activity?.invalidate()
            return nil
        }
        let current = activity ?? NSUserActivity(activityType: NSUserActivityTypeBrowsingWeb)
        if current.webpageURL != url { current.webpageURL = url }
        if current.title != title { current.title = title }
        current.becomeCurrent()
        return current
    }
}

// MARK: - Pinned tabs as tiles (#539)

extension BrowserWindowController {
    /// The space's pinned tiles as shown: folded, only open ones (not asleep or waiting since a relaunch) and the page you're on, as rows would be.
    var shownPinnedTiles: [(Bookmark, partners: [Bookmark])] {
        guard SidebarView.showsSavedPages(isPrivate: tabManager.isPrivate) else { return [] }
        let space = tabManager.currentSpaceID
        let tiles = Library.shared.pinnedTiles(in: space)
        guard SidebarListView.isCollapsed(space) else { return tiles }
        let current = tabManager.selectedTab?.bookmarkID
        return tiles.filter { tile in ([tile.0] + tile.partners).contains { $0.id == current || tabManager.bookmarkTab(for: $0.id).map(SidebarListView.isRunning) == true } }
    }

    func reloadPinnedTiles() {
        let tiles = shownPinnedTiles
        let ids = tiles.flatMap { [$0.0.id] + $0.partners.map(\.id) }
        let tabs = Dictionary(ids.compactMap { id in tabManager.bookmarkTab(for: id).map { (id, $0) } }, uniquingKeysWith: { a, _ in a })
        let selected = tabManager.selectedTab?.bookmarkID.flatMap { ids.contains($0) ? $0 : nil }
        (cardPick.pinned, cardPick.pinnedAnchor) = CardPick.visible(cardPick.pinned, anchor: cardPick.pinnedAnchor, in: tiles)
        bothSidebars {
            $0.pinnedTiles.reload(favorites: tiles, selectedID: selected, tabs: tabs, marked: cardPick.pinned)
            $0.tilesReloaded(for: tabManager.currentSpaceID)
        }
    }

    /// Let the same hover rules as a pinned row choose the window or screen-edge preview.
    fileprivate func wireTilePreview(_ grid: FavoritesView) {
        grid.onHoverPage = { [weak self] page, tile in
            guard let self else { return }
            guard let page else { return self.listHover(nil, row: nil, bookmark: nil) }
            self.listHover(self.tabManager.bookmarkTab(for: page.id), row: tile, bookmark: page)
        }
    }

    /// A page's × or a middle-click on its part unloads its open page, or every open page of its split or pinned
    /// group, as on a row: the window's tiles and the screen-edge sidebar's (#1031).
    fileprivate func wireTileClosing(_ grid: FavoritesView) {
        grid.onClosePage = { [weak self] page in
            guard let self else { return }
            let pages = self.pickedUnloadPages([.bookmark(page.id)])
            guard !pages.isEmpty else { return }
            self.closeManyWithUndo(pages)
        }
    }

    /// A favorite let go over this window's list: a pinned tab among the pinned ones (in a folder, if it's let go
    /// among a folder's pages), or a regular tab among the tabs, right where it was dropped. Returns its new row.
    @discardableResult
    func dropFavorite(_ favorite: Bookmark, at screenPoint: NSPoint, to drop: SidebarDrop? = nil) -> NSView? {
        guard let resolved = drop ?? sidebar.list.externalDropTarget else { return nil }
        let landing = (section: resolved.section, index: resolved.index, folder: resolved.folder)
        let space = tabManager.currentSpaceID
        if landing.section == .bookmarks {
            move(.pinned(favorite.id), to: landing.folder == nil ? .pinned : .folder, folder: landing.folder,
                 at: TabManager.ItemLanding(space: space, index: landing.index, gap: resolved))
            return sidebar.list.row(forBookmark: favorite.id)
        }
        move(.pinned(favorite.id), to: .tabs, at: TabManager.ItemLanding(space: space, index: landing.index))
        let tabs = tabManager.tabs(in: space)
        return tabs.indices.contains(landing.index) ? sidebar.list.row(for: tabs[landing.index]) : nil
    }

    /// A card can have an open page in both windows. As with a row, the destination's copy stays.
    /// Ask before discarding the source's copy, and move no part of a split if any page stays.
    private func takeCardPages(_ ids: [UUID], from source: BrowserWindowController, into space: UUID,
                               asTab: Bool = false, then land: @escaping () -> Void) {
        let pages = ids.map { id in
            (id: id, here: tabManager.bookmarkTab(for: id), there: source.tabManager.bookmarkTab(for: id))
        }
        let shared = source.tabManager.store === tabManager.store
        let closing = openInBoth(ids, with: source)
        let views = closing.map { $0.webView }
        // Either window may have opened a different page while a sheet was up.
        @MainActor func stillCurrent(_ target: BrowserWindowController, _ origin: BrowserWindowController) -> Bool {
            guard !origin.windowClosed, !target.windowClosed, target.tabManager.currentSpaceID == space,
                  shared == (origin.tabManager.store === target.tabManager.store),
                  zip(closing, views).allSatisfy({ $0.webView === $1 }) else { return false }
            return pages.allSatisfy { page in
                Library.shared.bookmark(page.id) != nil &&
                target.tabManager.bookmarkTab(for: page.id) === page.here &&
                origin.tabManager.bookmarkTab(for: page.id) === page.there
            }
        }
        // A kept page can reload in a third window even when neither drag window has opened it.
        let open = openPages(ids, from: source)
        let seen = Set(open.map(\.id))
        let elsewhere = tabManager.loadedKept(ids, asTab: asTab).filter { !seen.contains($0.id) }
        confirmProfileCrossing(open + elsewhere, to: space) { [weak self, weak source] in
            guard let self, let source, stillCurrent(self, source) else { return }
            self.askToLeave(closing) { [weak self, weak source] in
                guard let self, let source, stillCurrent(self, source) else { return }
                if !shared {
                    for page in pages {
                        if let live = page.there, page.here != nil {
                            source.tabManager.close(live)
                        } else if let live = source.tabManager.detachBookmarkTab(page.id) {
                            self.tabManager.insertBookmarkTab(live, bookmarkID: page.id, space: space)
                        }
                    }
                }
                land()
            }
        }
    }

    /// A pinned page carried over from another window: another window's grids take it at the slot or split they
    /// showed, otherwise it lands on this window's list as its row would.
    func takePinned(_ bookmarkID: UUID, from source: BrowserWindowController, to drop: SidebarDrop? = nil,
                    at screenPoint: NSPoint) -> NSView? {
        guard !tabManager.isPrivate, !source.tabManager.isPrivate else {
            sidebar.list.externalHover(at: nil)
            clearCardDropTargets()
            return nil
        }
        let overFavorites = sidebar.favorites.isDropTarget
        let overPinnedTiles = pinnedTilesTakeDrop
        guard overFavorites || overPinnedTiles else {
            return take(bookmarkID, from: source, to: drop, at: screenPoint)
        }
        let favoriteSlot = sidebar.favorites.dropIndex
        let tileTarget = overPinnedTiles
            ? TileTarget(slot: sidebar.pinnedTiles.dropIndex, split: sidebar.pinnedTiles.splitTarget) : nil
        let ids = Library.shared.pinnedSplit(containing: bookmarkID).map(\.ids) ?? [bookmarkID]
        sidebar.list.externalHover(at: nil)
        let space = tabManager.currentSpaceID
        window?.makeKeyAndOrderFront(nil)
        clearCardDropTargets()
        takeCardPages(ids, from: source, into: space) { [weak self] in
            guard let self else { return }
            if overFavorites {
                self.pageChange(String(localized: "Add to Favorites", comment: "Undo action name, shown in the Edit menu as Undo Add to Favorites.")) { [tabManager = self.tabManager] in
                    tabManager.favoriteBookmark(bookmarkID, at: favoriteSlot)
                }
                return
            }
            _ = self.dropOnPinnedTiles([.bookmark(bookmarkID)], dragged: .bookmark(bookmarkID), tile: tileTarget)
        }
        return nil
    }

    /// A favorite carried over from another window's Favorites: its open pages come along (one already open here
    /// stays instead), it lands as it would from this window's own, and this window comes forward.
    @discardableResult
    func takeFavorite(_ favorite: Bookmark, from source: BrowserWindowController, at screenPoint: NSPoint) -> NSView? {
        guard !tabManager.isPrivate, !source.tabManager.isPrivate else {
            sidebar.list.externalHover(at: nil)
            clearCardDropTargets()
            return nil
        }
        let ids = Library.shared.favoriteSplits.first { $0.contains(favorite.id) }.map(\.ids) ?? [favorite.id]
        let overFavorites = sidebar.favorites.isDropTarget
        let overPinnedTiles = pinnedTilesTakeDrop
        let favoriteSlot = sidebar.favorites.dropIndex
        let tileTarget = overPinnedTiles
            ? TileTarget(slot: sidebar.pinnedTiles.dropIndex, split: sidebar.pinnedTiles.splitTarget) : nil
        let resolved = sidebar.list.externalDropTarget
        let space = tabManager.currentSpaceID
        let profile = tabManager.profile.id
        guard overFavorites || overPinnedTiles || resolved != nil else { return nil }
        window?.makeKeyAndOrderFront(nil)
        clearCardDropTargets()
        let asTab = !overFavorites && !overPinnedTiles && resolved?.section == .tabs
        takeCardPages(ids, from: source, into: space, asTab: asTab) { [weak self] in
            guard let self else { return }
            self.isCrossingAnswered = true
            defer { self.isCrossingAnswered = false }
            if overFavorites {
                let index = favoriteSlot ?? Library.shared.favoriteTiles(in: profile).count
                self.pageChange(String(localized: "Move Favorite", comment: "Undo action name, shown in the Edit menu as Undo Move Favorite.")) {
                    Library.shared.moveFavorite(favorite.id, to: index, in: profile)
                }
                return
            }
            if overPinnedTiles {
                _ = self.dropFavoriteOnPinnedTiles(favorite, tile: tileTarget)
                return
            }
            _ = self.dropFavorite(favorite, at: screenPoint, to: resolved)
        }
        return nil
    }

    /// Where a drop on the pinned tiles landed: the bar's slot, or the tile whose middle takes a split. Read before
    /// a profile question, because the grid clears its target as the drag ends.
    private struct TileTarget {
        var slot: Int?
        var split: (id: UUID, onRight: Bool)?
    }

    /// The tile a slot names, read before anything moves: the tile at the slot, or the last tile for the slot after it.
    /// A slot past the last tile is after that tile, not the end of every pinned page.
    private func tileLanding(slot: Int?, in space: UUID, moving: Set<UUID> = []) -> (anchor: UUID, after: Bool)? {
        let tiles = shownPinnedTiles.filter { !moving.contains($0.0.id) }
        guard !tiles.isEmpty else { return nil }
        let at = min(max(0, slot ?? tiles.count), tiles.count)
        if at >= tiles.count { return (tiles[tiles.count - 1].0.id, true) }
        return (tiles[at].0.id, false)
    }

    /// A top-level gap at a tile, or after it, for the pinned place transaction. `moving` leaves the carried page out of
    /// the anchor's place in the page order. A slot names a tile, never a folder's page.
    private func tileDrop(anchor: UUID, after: Bool, in space: UUID, moving: Set<UUID>) -> SidebarDrop {
        let order = Library.shared.bookmarks(in: space).map(\.id).filter { !moving.contains($0) }
        let ids = Library.shared.pinnedSplit(containing: anchor).map(\.ids) ?? [anchor]
        let placed = ids.filter { order.contains($0) }
        let first = placed.compactMap { order.firstIndex(of: $0) }.min() ?? 0
        let index = after ? first + max(placed.count, 1) : first
        let place: SidebarDropPlace = after
            ? .gap(above: .bookmark(anchor), below: nil, depth: 0)
            : .gap(above: nil, below: .bookmark(anchor), depth: 0)
        return SidebarDrop(section: .bookmarks, index: min(max(0, index), order.count), folder: nil, place: place)
    }

    /// Joins a pinned page to the tile's split, creating the split when needed.
    private func joinPinnedPage(_ id: UUID, onto target: UUID, onRight: Bool) {
        guard let page = Library.shared.bookmark(id),
              let drop = tabManager.middleDrop(.pinned(id), onto: .pinned(target), onRight: onRight) else { return }
        Library.shared.joinKept(page, onto: target, drop)
        tabManager.openBookmark(page)
    }

    /// A regular tab dropped into this window's pinned-card grid: it moves here and is pinned at the bar's slot, or
    /// beside the tile whose middle it took.
    func listPinTabInWindowToTiles(_ tab: Tab, from source: BrowserWindowController) -> Bool {
        guard !tabManager.isPrivate, !source.tabManager.isPrivate, pinnedTilesTakeDrop else { return false }
        let space = tabManager.currentSpaceID
        let split = sidebar.pinnedTiles.splitTarget
        let landing = tileLanding(slot: sidebar.pinnedTiles.dropIndex, in: space)
        window?.makeKeyAndOrderFront(nil)
        confirmProfileCrossing([tab], to: space) { [weak self, weak source] in
            guard let self else { return }
            self.clearCardDropTargets()
            if self.tabManager.tab(with: tab.id) !== tab { source?.move([tab], to: self, at: 0) }
            if let split {
                self.pageChange(SavePath.saveName) { [tabManager = self.tabManager] in
                    if tab.spaceID != space { tabManager.moveTabToSpace(tab, spaceID: space, at: 0) }
                    if tab.bookmarkID == nil { tabManager.bookmarkTab(tab, at: Library.shared.bookmarks(in: space).count, in: space, keepingGroup: false) }
                    if let mark = tab.bookmarkID { self.joinPinnedPage(mark, onto: split.id, onRight: split.onRight) }
                }
                return
            }
            self.pageChange(SavePath.saveName) {
                self.tabManager.bookmarkTab(tab, at: Library.shared.bookmarks(in: space).count, in: space, keepingGroup: false)
                if let bookmarkID = tab.bookmarkID, let landing {
                    Library.shared.movePinned(.bookmark(bookmarkID),
                                              to: self.tileDrop(anchor: landing.anchor, after: landing.after, in: space,
                                                                moving: [bookmarkID]), in: space)
                }
            }
        }
        return true
    }

    /// A regular tab dropped into this window's favorite grid: it moves here and becomes a favorite card.
    func listFavoriteTabInWindow(_ tab: Tab, controller: BrowserWindowController) -> Bool {
        guard !tabManager.isPrivate, !controller.tabManager.isPrivate else { return false }
        let index = sidebar.favorites.dropIndex
        let space = tabManager.currentSpaceID
        window?.makeKeyAndOrderFront(nil)
        // The tab leaves its window for this one, so a profile crossing is asked before it moves.
        confirmProfileCrossing([tab], to: space) { [weak self, weak controller] in
            guard let self, let controller else { return }
            self.sidebar.favorites.isDropTarget = false
            controller.move([tab], to: self, at: 0)
            self.move(.tab(tab.id), to: .favorites, at: TabManager.ItemLanding(space: space, index: index))
        }
        return true
    }

    /// Rows let go over the pinned tiles: pinned at the bar, out of folders, or split with a tile. `tile`: the target
    /// read before a profile question, when there was one.
    @discardableResult
    private func dropOnPinnedTiles(_ items: [SidebarItem], dragged: SidebarItem,
                                   tile: TileTarget? = nil) -> Bool {
        let grid = sidebar.pinnedTiles
        let target = tile ?? TileTarget(slot: grid.dropIndex, split: grid.splitTarget)
        let slot = target.slot
        // A picked set never splits, even if a split target was read before the drag knew its size.
        let split = items.count > 1 ? nil : target.split
        clearCardDropTargets()
        guard !tabManager.isPrivate, !items.isEmpty else { return false }
        let space = tabManager.currentSpaceID
        if let split {
            switch dragged {
            case .tab(let id):
                guard let tab = tabManager.tab(with: id) else { return true }
                pageChange(SavePath.saveName) { [tabManager] in
                    if tab.spaceID != space { tabManager.moveTabToSpace(tab, spaceID: space, at: 0) }
                    if tab.bookmarkID == nil { tabManager.bookmarkTab(tab, at: Library.shared.bookmarks(in: space).count, in: space, keepingGroup: false) }
                    if let mark = tab.bookmarkID { self.joinPinnedPage(mark, onto: split.id, onRight: split.onRight) }
                }
            case .bookmark(let id):
                pageChange(String(localized: "Split View", comment: "Undo action name, shown in the Edit menu as Undo Split View.")) { [tabManager] in
                    if Library.shared.isFavorite(id) {
                        Library.shared.pinFavorite(id, in: space, at: Library.shared.bookmarks(in: space).count)
                    } else if Library.shared.spaceID(ofBookmark: id) != space {
                        Library.shared.moveBookmark(id, to: Int.max, in: space, folder: .some(nil))
                    }
                    self.joinPinnedPage(id, onto: split.id, onRight: split.onRight)
                }
            default: break
            }
            return true
        }
        // The tile a slot names, read before anything moves. The whole drop goes through the pinned place
        // transaction at a top-level gap, so a folder's pages never decide where the tile goes.
        let movingTiles = Set(items.flatMap { item -> [UUID] in
            switch item {
            case .bookmark(let id):
                return Library.shared.pinnedSplit(containing: id)?.ids ?? [id]
            case .tab(let id):
                guard let mark = tabManager.tab(with: id)?.bookmarkID else { return [] }
                return Library.shared.pinnedSplit(containing: mark)?.ids ?? [mark]
            default:
                return []
            }
        })
        let landing = tileLanding(slot: slot, in: space, moving: movingTiles)
        listAsOne(SavePath.saveName) { [weak self, tabManager] in
            guard let self else { return }
            var previous: UUID?
            for item in items {
                let bookmarkID: UUID?
                switch item {
                case .tab(let id):
                    guard let tab = tabManager.tab(with: id) else { continue }
                    if tab.spaceID != space { tabManager.moveTabToSpace(tab, spaceID: space, at: 0) }
                    if tab.bookmarkID == nil { tabManager.bookmarkTab(tab, at: Library.shared.bookmarks(in: space).count, in: space, keepingGroup: false) }
                    bookmarkID = tab.bookmarkID
                case .bookmark(let id):
                    bookmarkID = id
                    // A favourite becomes a pin of this space; a pinned page from another space comes here first.
                    if Library.shared.isFavorite(id) {
                        Library.shared.pinFavorite(id, in: space, at: Library.shared.bookmarks(in: space).count)
                    } else if Library.shared.spaceID(ofBookmark: id) != space {
                        Library.shared.moveBookmark(id, to: Int.max, in: space, folder: .some(nil))
                    }
                default:
                    bookmarkID = nil
                }
                guard let bookmarkID, let anchor = previous ?? landing?.anchor else { continue }
                let after = previous != nil || landing?.after == true
                let moving = Set(Library.shared.pinnedSplit(containing: bookmarkID)?.ids ?? [bookmarkID])
                Library.shared.movePinned(.bookmark(bookmarkID),
                                         to: self.tileDrop(anchor: anchor, after: after, in: space, moving: moving), in: space)
                Library.shared.showAsTile(true, [bookmarkID])
                previous = bookmarkID
            }
        }
        return true
    }

    /// A favorite let go over the pinned tiles: pinned where the bar is, or beside the tile whose middle it took.
    /// It leaves Favorites and becomes a pin of this space. `tile`: the target read before a profile question.
    private func dropFavoriteOnPinnedTiles(_ favorite: Bookmark, tile: TileTarget? = nil) -> NSView? {
        let target = tile ?? TileTarget(slot: sidebar.pinnedTiles.dropIndex, split: sidebar.pinnedTiles.splitTarget)
        let slot = target.slot, split = target.split
        clearCardDropTargets()
        let space = tabManager.currentSpaceID
        let index = pinnedIndex(forTile: slot, moving: [])
        if let split {
            pageChange(String(localized: "Split View", comment: "Undo action name, shown in the Edit menu as Undo Split View.")) { [tabManager] in
                Library.shared.pinFavorite(favorite.id, in: space, at: index)
                self.joinPinnedPage(favorite.id, onto: split.id, onRight: split.onRight)
            }
            return sidebar.pinnedTiles.tile(for: split.id) ?? sidebar.pinnedTiles.tile(for: favorite.id)
        }
        let landing = tileLanding(slot: slot, in: space)
        pageChange(SavePath.saveName) {
            Library.shared.pinFavorite(favorite.id, in: space, at: Library.shared.bookmarks(in: space).count)
            if let landing {
                Library.shared.movePinned(.bookmark(favorite.id),
                                          to: self.tileDrop(anchor: landing.anchor, after: landing.after, in: space,
                                                            moving: [favorite.id]), in: space)
            }
            Library.shared.showAsTile(true, [favorite.id])
        }
        return sidebar.pinnedTiles.tile(for: favorite.id)
    }

    /// Another window's two card grids, at a screen point: the favorites and the pinned tiles.
    func hoverCardTargets(at screenPoint: NSPoint, carrying: TabManager.RowPage, multiple: Bool = false) -> Bool {
        guard let window else { return false }
        let local = window.convertPoint(fromScreen: screenPoint)
        if dragOverPinnedTiles(at: local, carrying: carrying, multiple: multiple) {
            sidebar.favorites.isDropTarget = false
            sidebar.favorites.clearAim()
            return true
        }
        return dragOverFavoritesGrid(at: local, carrying: carrying, multiple: multiple)
    }

    func clearCardDropTargets() {
        sidebar.favorites.isDropTarget = false
        sidebar.pinnedTiles.isDropTarget = false
        sidebar.favorites.clearAim()
        sidebar.pinnedTiles.clearAim()
    }

    /// Whether the pinned tiles grid is taking a drop itself, rather than the list taking it at a gap.
    var pinnedTilesTakeDrop: Bool { sidebar.pinnedTiles.isDropTarget }

    /// A grid of tiles asks the one rule whether a middle takes the page carried, and hands the drop to it.
    fileprivate func wireMiddleDrops(_ grid: FavoritesView) {
        wireTileClosing(grid)
        grid.canJoin = { [weak self] page, target, onRight in
            guard let self else { return false }
            if case .tab(let id) = page, self.tabManager.tab(with: id) == nil {
                guard !self.tabManager.isPrivate, Library.shared.bookmark(target) != nil else { return false }
                if let kept = Library.shared.pinnedSplit(containing: target) {
                    return TileShape.joining(kept.shape.regions, onRight: onRight) != nil
                }
                return true
            }
            return self.tabManager.middleDrop(page, onto: .pinned(target), at: .half(onRight: onRight), leaving: page == self.pulledPage) != nil
        }
        grid.onJoin = { [weak self] page, target, onRight in self?.dropOnMiddle(.pinned(page.id), onto: .pinned(target), onRight: onRight) }
    }

    /// A tile does what its row does: click, right-click and drag.
    fileprivate func wirePinnedTiles() {
        let grid = sidebar.pinnedTiles
        grid.onOpen = { [weak self] page in self?.listOpenBookmark(page) }
        grid.onMenu = { [weak self] page in self?.listMenu(for: .bookmark(page.id)) }
        grid.onReorder = { [weak self] page, slot in
            self?.move(.pinned(page.id), to: .pinned, at: TabManager.ItemLanding(index: slot, asTile: true))
        }
        wireTilePreview(grid)
        wireTileDrags(grid)
        sidebar.list.onFold = { [weak self] in self?.reloadPinnedTiles() }
        pinnedTilesToken = NotificationCenter.default.addObserver(forName: SidebarView.pinnedTilesChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.bothSidebars { $0.list.reload(animated: self.window?.isVisible == true) }
                self.reloadPinnedTiles()
                self.numberHints?.placesChanged()
            }
        }
        // Only a private window's sidebar changes.
        privatePinsToken = NotificationCenter.default.addObserver(forName: SidebarView.privatePinsChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.tabManager.isPrivate else { return }
                self.bothSidebars { $0.list.reload(animated: false) }
                self.reloadFavorites()
                self.numberHints?.placesChanged()
            }
        }
    }

    /// Where a tile's slot among the tiles is in the space's pinned pages, without what's carried.
    func pinnedIndex(forTile slot: Int?, moving: Set<UUID>) -> Int {
        let order = Library.shared.bookmarks(in: tabManager.currentSpaceID).map(\.id).filter { !moving.contains($0) }
        let tiles = shownPinnedTiles.map { [$0.0.id] + $0.partners.map(\.id) }
        return Library.pinnedIndex(forTile: slot ?? tiles.count, tiles: tiles, order: order)
    }

    /// Carried over the pinned tiles: a bar shows where it lands, a tile's middle offers a split.
    func dragOverPinnedTiles(at windowPoint: NSPoint?, carrying: TabManager.RowPage?, multiple: Bool = false) -> Bool {
        let grid = sidebar.pinnedTiles
        let over = !tabManager.isPrivate && !grid.isHidden && windowPoint.map(grid.takes) == true
        grid.isDropTarget = over
        if over, let windowPoint {
            sidebar.favorites.clearAim()
            grid.hoverDrop(at: windowPoint, carrying: carrying, multiple: multiple)
        } else {
            grid.clearAim()
        }
        return over
    }

    /// A tile carried out of its grid, or one page pulled out of its row or tile (`pulled`), is at a point on screen:
    /// the list's line or a row's half, a grid's bar or a tile's half, or a space's dot shows where it would land.
    /// True while over a list, where a tile's copy turns into a row.
    private func carried(_ page: TabManager.RowPage, to point: NSPoint, pulled: Bool) -> Bool {
        guard let window, pulled || !tabManager.isPrivate else { return false }
        if favoriteDragOrigin == nil { favoriteDragOrigin = tabManager.currentSpaceID }
        // Over another window's list, the line shows there instead. A pulled page stays in its window.
        let other = pulled ? nil : otherWindowForFavorite(at: point)
        if favoriteDropWindow !== other {
            favoriteDropWindow?.sidebar.list.externalHover(at: nil)
            favoriteDropWindow?.clearCardDropTargets()
        }
        favoriteDropWindow = other
        let favorite = tabManager.place(of: page) == .favorites
        let overOtherCards = other?.hoverCardTargets(at: point, carrying: page) ?? false
        if overOtherCards {
            other?.sidebar.list.externalHover(at: nil)
        } else {
            other?.sidebar.list.externalHover(at: point, allowsPinned: true, carrying: page.sidebarItem, joining: page)
        }
        let local = other == nil ? window.convertPoint(fromScreen: point) : nil
        // A tile carried whole is its own grid's to place. In the other grid it would be kept there: a favorite
        // pinned among the tiles (#539), a tile a favorite. So would a pinned tile in the tiles of a space it isn't in,
        // opened while it's carried.
        let own: FavoritesView? = pulled ? nil : favorite ? sidebar.favorites : sidebar.pinnedTiles.tile(for: page.id) == nil ? nil : sidebar.pinnedTiles
        let overFavorites = own !== sidebar.favorites && dragOverFavoritesGrid(at: local, carrying: page)
        let overTiles = own !== sidebar.pinnedTiles && dragOverPinnedTiles(at: overFavorites ? nil : local, carrying: page)
        let overOwn = local.map { own?.takes($0) == true } ?? false
        let over = other == nil && !overTiles && !overFavorites && !overOwn && isOverList(point)
        sidebar.list.externalHover(at: over ? point : nil, allowsPinned: !tabManager.isPrivate, carrying: pulled ? nil : page.sidebarItem, joining: page, leaving: pulled,
                                   nestX: pulled ? nil : cardNestX(for: point))
        // Over the page, a whole tile is offered a place beside it, or on the bookmarks bar, as its row is.
        if !pulled { listDragOverPage(at: other == nil && isOverPage(point) ? local : nil, item: page.sidebarItem) }
        favoriteSpring(at: local)
        sidebar.list.carryToEdge(at: other == nil ? point : nil)
        return over || other != nil
    }

    /// Over this window, off its sidebar.
    private func isOverPage(_ point: NSPoint) -> Bool {
        SidebarListView.window(at: point) === self && SidebarListView.list(at: point) == nil
    }

    /// The row or tile a page shows as.
    private func shownView(of page: TabManager.RowPage) -> NSView? {
        let live = tabManager.liveTab(of: page)
        if let live, live.bookmarkID == nil { return sidebar.list.row(for: live) }
        let id = live?.bookmarkID ?? page.id
        return sidebar.tile(for: id) ?? sidebar.list.row(forBookmark: id)
    }

    /// Let go where `carried` showed: into another window, on a row's or tile's middle, in a grid, on a space's dot or
    /// in a gap of this window's list. A pulled page leaves its split and lands as one change. Outside every window,
    /// what's carried opens in a new one (`openInNewWindow`).
    private func dropped(_ page: TabManager.RowPage, at point: NSPoint, pulled: Bool) -> (handled: Bool, landing: NSView?) {
        guard let window, pulled || !tabManager.isPrivate else { return (false, nil) }
        if !pulled, let other = otherWindowForFavorite(at: point) {
            // Over a live folder, which fills itself: it goes back to its tile.
            if other.sidebar.list.externalRefused { return (true, shownView(of: page)) }
            if case .pinned(let id) = page, Library.shared.isFavorite(id), let favorite = Library.shared.bookmark(id) {
                return (true, other.takeFavorite(favorite, from: self, at: point))
            }
            return (true, other.takePinned(page.id, from: self, at: point))
        }
        func change(to space: UUID?, asTab: Bool, _ land: @escaping () -> Void) {
            if pulled { pullOut(page, to: space, asTab: asTab) { _ in land() } } else { land() }
        }
        if let split = sidebar.list.externalSplitTarget {
            change(to: tabManager.space(of: split.page), asTab: tabManager.resolved(split.page).isTab) { [self] in dropOnMiddle(page, onto: split.page, onRight: split.onRight) }
            return (true, shownView(of: split.page))
        }
        if let target = takeGridTarget(single: true) {
            change(to: tabManager.currentSpaceID, asTab: false) { [self] in drop([page], dragged: page, on: target) }
            return (true, shownView(of: page))
        }
        if let dot = sidebar.spaceDot(at: window.convertPoint(fromScreen: point)) {
            change(to: dot, asTab: true) { [self] in
                switch tabManager.place(of: page) {
                // A favorite has no space: on a dot it's a tab there, at the top, as a tab is.
                case .tabs, .favorites: move(page, to: .tabs, at: TabManager.ItemLanding(space: dot, index: 0))
                case .pinned, .folder: if Library.shared.spaceID(ofBookmark: page.id) != dot { move(page, to: .pinned, at: TabManager.ItemLanding(space: dot)) }
                case nil: break
                }
            }
            return (true, nil)
        }
        if !pulled, isOverPage(point), listDropOnPage(page.sidebarItem) { return (true, shownView(of: page)) }
        if isOutsideEveryWindow(point) { return (openInNewWindow(page, alone: pulled, at: point), shownView(of: page)) }
        guard isOverList(point), !sidebar.list.externalRefused else { return (false, nil) }
        guard pulled else { return (true, dropOnList(page, at: listLanding(of: page, to: sidebar.list.externalDropTarget, at: point))) }
        pullOut(page, toListAt: sidebar.list.dropTarget(at: point, allowsPinned: !tabManager.isPrivate), joining: sidebar.list.externalDropTarget?.group)
        return (true, shownView(of: page))
    }

    /// The wheel or trackpad while it's carried: the list under it moves, this window's or the other's.
    private func carryScrolled(by delta: CGFloat) {
        guard delta != 0 else { return }
        (favoriteDropWindow?.sidebar.list ?? sidebar.list).externalScroll(by: delta)
    }

    private func carryEnded(cancelled: Bool) {
        finishCardDragEnd()
        // A drop that landed lets the card marks go; Esc keeps them as it calls the drag off.
        if !cancelled { clearCardPick() }
        favoriteSpring(at: nil)
        sidebar.list.carryToEdge(at: nil)
        sidebar.clearDropTargets()
        clearCardDropTargets()
        root.bookmarksBar.carry(nil)
        dragPageDrop = nil
        root.splitDropHint.show(nil)
        // Called off: back to the space it started in, as if it had never moved.
        if cancelled, let origin = favoriteDragOrigin { showSpaceWhileCarrying(origin) }
        favoriteDragOrigin = nil
        cardDragItems = nil
        cardDragStartX = nil
        listDropFinished()
    }

    /// A tile carried out of its grid does what its row does carried out of the list, and a part of it pressed with
    /// ⌥ is pulled out alone.
    fileprivate func wireTileDrags(_ grid: FavoritesView) {
        wireMiddleDrops(grid)
        let isFavoriteGrid = grid === sidebar.favorites
        grid.onPick = { [weak self] id, event in self?.cardClicked(isFavorite: isFavoriteGrid, id: id, event: event) ?? false }
        grid.onClearPicks = { [weak self] in
            guard let self else { return }
            self.clearCardPick()
            self.sidebar.list.clearMarks()
        }
        grid.onReorderSet = { [weak self] ids, slot in
            guard let self else { return }
            if isFavoriteGrid { self.moveFavoriteSet(ids, toSlot: slot) } else { self.movePinnedTileSet(ids, toSlot: slot) }
        }
        grid.additionalPick = { [weak self] in
            guard let self else { return (0, true) }
            let rows = self.expandedCardItems(self.sidebar.list.marked, in: self.tabManager)
            let other = isFavoriteGrid ? self.cardPick.pinned.count : self.cardPick.favorites.count
            let count = rows.reduce(other) { count, item in
                if case .tabGroup(let id) = item { return count + self.tabManager.tabs(inGroup: id).count }
                return count + 1
            }
            return (count, rows.allSatisfy(\.canBeFavorite))
        }
        grid.onDragBegin = { [weak self, weak grid] page, start in
            guard let self, let grid else { return }
            self.cardDragBegan(grid, primary: page.id, at: start)
        }
        grid.onDragMove = { [weak self, weak grid] page, point in
            guard let self, let grid else { return false }
            let items = self.cardDragItems ?? self.sidebarOrdered(self.cardSetItems(grid, primary: page.id))
            if items.count > 1 {
                return self.carriedCardSet(items, from: grid, primary: page.id, to: point)
            }
            return self.carried(.pinned(page.id), to: point, pulled: false)
        }
        grid.onDrop = { [weak self, weak grid] page, point in
            guard let self, let grid else { return (false, nil) }
            let items = self.cardDragItems ?? self.sidebarOrdered(self.cardSetItems(grid, primary: page.id))
            if items.count > 1 { return self.dropCardSet(items, primary: page.id, at: point) }
            return self.dropped(.pinned(page.id), at: point, pulled: false)
        }
        grid.onDragScroll = { [weak self] in self?.carryScrolled(by: $0) }
        grid.onDragEnd = { [weak self] cancelled in self?.carryEnded(cancelled: cancelled) }
        grid.onDragPart = { [weak self] page, tile, faint, event in self?.dragPart(.pinned(page.id), from: tile, faint: faint, event: event) ?? false }
    }

    /// A picked card set carried over the windows: the target list's line and grids show where it would land.
    private func carriedCardSet(_ items: [SidebarItem], from grid: FavoritesView, primary: UUID, to point: NSPoint) -> Bool {
        if favoriteDragOrigin == nil {
            favoriteDragOrigin = tabManager.currentSpaceID
        }
        let page = TabManager.RowPage.pinned(primary)
        let multiple = items.count > 1
        let canLandOnGrid = items.allSatisfy(\.canBeFavorite)
        let other = otherWindowForFavorite(at: point)
        if favoriteDropWindow !== other { favoriteDropWindow?.sidebar.list.externalHover(at: nil) }
        favoriteDropWindow = other
        if let other, let window = other.window {
            let local = window.convertPoint(fromScreen: point)
            let overCards = canLandOnGrid && other.hoverCardTargets(at: point, carrying: page, multiple: multiple)
            if overCards || (!canLandOnGrid && other.sidebar.list.favoritesGrid(at: local) != nil) {
                other.sidebar.list.externalHover(at: nil)
            } else {
                other.sidebar.list.externalHover(at: point, allowsPinned: true, carrying: .bookmark(primary))
            }
            favoriteSpring(at: nil)
            sidebar.list.carryToEdge(at: nil)
            return false
        }
        let local = window?.convertPoint(fromScreen: point)
        var overCards = false
        if !canLandOnGrid {
            clearCardDropTargets()
        } else if grid === sidebar.favorites {
            overCards = dragOverPinnedTiles(at: local, carrying: page, multiple: multiple)
        } else {
            overCards = dragOverFavoritesGrid(at: local, carrying: page, multiple: multiple)
        }
        let overList = !overCards && (canLandOnGrid || local.flatMap { sidebar.list.favoritesGrid(at: $0) } == nil) && !tabManager.isPrivate && isOverList(point)
        sidebar.list.externalHover(at: overList ? point : nil, allowsPinned: true, carrying: .bookmark(primary),
                                   nestX: cardNestX(for: point))
        favoriteSpring(at: local)
        sidebar.list.carryToEdge(at: overList ? point : nil)
        return overList
    }

    func listDragPart(_ page: TabManager.RowPage, from view: NSView, faint: @escaping (Bool) -> Void, event: NSEvent) -> Bool {
        dragPart(page, from: view, faint: faint, event: event)
    }

    /// One page of a split or group, pressed with ⌥ on its part of the row or tile and dragged: it alone is carried,
    /// as the row it would be, its part faint meanwhile (`faint`). Let go in a gap it lands there on its own; on
    /// another item's middle it joins it; the rest close up as Remove from Split View leaves them. Esc, or let go
    /// nowhere, changes nothing. By the mouse or, picked up by a finger (`TouchCarry.starting`), by that finger.
    /// Returns whether it was picked up.
    @discardableResult
    func dragPart(_ page: TabManager.RowPage, from view: NSView, faint: @escaping (Bool) -> Void, event: NSEvent) -> Bool {
        let page = tabManager.resolved(page)
        guard let window, view.window === window, canPullOut(page), let name = tabManager.address(of: page)?.title else { return false }
        previews.hover(nil, row: nil, bookmark: nil)
        let icon = tabManager.liveTab(of: page)?.displayIcon ?? Library.shared.bookmark(page.id)?.displayIcon
        let row = TabRowView.carried(named: name, icon: icon)
        let size = NSSize(width: sidebar.list.bounds.width, height: Tokens.Sidebar.rowHeight)
        // Held just past its icon, as a tile's row is.
        let grab = NSPoint(x: Tokens.Sidebar.rowInset + Tokens.Sidebar.favicon + Tokens.Space.x1, y: size.height / 2)
        var last = window.convertPoint(toScreen: event.locationInWindow)
        let copy = CarriedCopy(picture: nil, size: size, grab: grab, at: last, appearance: view.effectiveAppearance, ground: Tokens.Color.panelBackground,
                               radius: Tokens.Sidebar.rowRadius, theme: Brand.Theme.for(view), alternate: (row, size, grab, Tokens.Sidebar.rowRadius))
        copy.showsAlternate = true
        faint(true)
        copy.lift()
        pulledPage = page
        CarriedCopy.carry(in: window, scrolls: true, moved: { [weak self] event in
            if event.type == .scrollWheel {
                self?.carryScrolled(by: DragScroll.step(for: event))
                return
            }
            last = window.convertPoint(toScreen: event.locationInWindow)
            copy.follow(last)
            _ = self?.carried(page, to: last, pulled: true)
            // Over the tree's line, the card keeps its fixed lead, so the line's indent shows.
            if let (_, list) = SidebarListView.list(at: last), list.lineScreenRect != nil { copy.hangClearOfLine() }
        }) { [weak self] released in
            let landing = released == nil ? nil : self?.dropped(page, at: last, pulled: true).landing
            self?.carryEnded(cancelled: released == nil)
            self?.pulledPage = nil
            faint(false)
            copy.land(on: landing)
        }
        return true
    }
}

extension BrowserWindowController {
    // MARK: Tab groups across windows

    /// Where a tab group was, to put it back: its name and fold state, its space and the place of its first tab,
    /// and how its tabs were nested. A pinned folder keeps its pages and their order but not their parents, so the
    /// way back reads the nesting from the group as it was before the move.
    private struct GroupOrigin {
        let group: TabGroup
        let space: UUID
        let index: Int
        /// Every tab that moved with the group, including ones folded away.
        let members: Set<UUID>
        /// Each tab's parent, by tab id.
        let parents: [UUID: UUID]
        /// The tabs that were folded over their own nested tabs.
        let collapsed: Set<UUID>
    }

    private func groupOrigin(_ id: UUID, in manager: TabManager) -> GroupOrigin? {
        guard let group = manager.group(id), let first = manager.tabs(inGroup: id).first else { return nil }
        let space = first.spaceID
        let members = manager.tabs(inGroup: id)
        return GroupOrigin(group: group, space: space,
                           index: manager.tabs(in: space).firstIndex { $0 === first } ?? 0,
                           members: Set(members.map(\.id)),
                           parents: Dictionary(members.compactMap { tab in tab.parentID.map { (tab.id, $0) } },
                                               uniquingKeysWith: { first, _ in first }),
                           collapsed: Set(members.filter(\.isCollapsed).map(\.id)))
    }

    private func receiveRows(_ tabs: [Tab], from source: BrowserWindowController, at index: Int, in space: UUID,
                             group: GroupOrigin? = nil) {
        let landing = TabManager.RowLanding(space: space, parents: group?.parents, collapsed: group?.collapsed ?? [])
        tabManager.take(tabs.reversed().map { ($0, index) }, from: source.tabManager, playing: source.playingUnfolded,
                        whole: group?.group, landing: landing, landed: source.landed)
        miniPlayer.soundChanged()
    }

    @discardableResult
    private func receiveGroup(_ origin: GroupOrigin, from source: BrowserWindowController, at index: Int, in space: UUID) -> Bool {
        let id = origin.group.id
        let members = source.tabManager.tabs(inGroup: id)
        guard source !== self, !members.isEmpty else { return false }
        if tabManager.store === source.tabManager.store {
            tabManager.moveGroup(id, to: index, in: space)
            if origin.group.isOpen, let first = members.first { tabManager.select(first) }
        } else {
            receiveRows(members, from: source, at: index, in: space, group: origin)
        }
        return true
    }

    /// Undo transfers the whole group, so it must still contain exactly the tabs that arrived.
    private func canReturnGroup(_ origin: GroupOrigin, in space: UUID) -> Bool {
        let id = origin.group.id
        let tabs = tabManager.tabs(inGroup: id)
        return tabManager.group(id)?.name == origin.group.name && tabs.first?.spaceID == space
            && Set(tabs.map(\.id)) == origin.members
    }

    /// One cross-window group move undone once from either window that took part, as `CrossWindowPinnedUndo` does for
    /// the pinned rows.
    private final class CrossWindowGroupUndo {
        var used = false
        /// False once the group's fold or the pinned rows changed after it landed, as for a pinned folder's undo.
        var allowed: (() -> Bool)?
    }

    /// The nested-fold state of the tabs a move carried, to refuse its undo after any of them was folded or opened.
    private func nestedFoldStates(_ ids: Set<UUID>) -> [UUID: Bool] {
        return Dictionary(uniqueKeysWithValues: ids.compactMap { id in
            tabManager.tab(with: id).map { (id, $0.isCollapsed) }
        })
    }

    private func nestedFoldsUnchanged(_ states: [UUID: Bool]) -> Bool {
        states.allSatisfy { id, folded in tabManager.tab(with: id)?.isCollapsed == folded }
    }

    /// A tab group from another window, dropped where that window's line showed: among the tabs as one group with its
    /// name, fold state, order and nested tabs, or among the pinned rows as one folder with its pages in order. One
    /// change and one undo in both windows.
    @discardableResult
    func takeGroup(_ id: UUID, from source: BrowserWindowController, to drop: SidebarDrop,
                   at screenPoint: NSPoint) -> NSView? {
        guard !tabManager.isPrivate, !source.tabManager.isPrivate,
              drop.section == .tabs || drop.section == .bookmarks,
              let origin = groupOrigin(id, in: source.tabManager) else { return nil }
        // A live folder fills itself: a group never files pages into one.
        if drop.section == .bookmarks, let folder = drop.folder, Library.shared.folder(folder)?.live != nil { return nil }
        let members = source.tabManager.tabs(inGroup: id)
        guard !members.isEmpty else { return nil }
        let space = tabManager.currentSpaceID
        window?.makeKeyAndOrderFront(nil)
        // The profile question is asked once, for every open page in the group.
        confirmProfileCrossing(groupOpenPages(id, from: source), to: space) { [weak self] in
            guard let self else { return }
            self.landGroup(id, from: source, origin: origin, to: drop, in: space)
        }
        return drop.section == .tabs ? sidebar.list.groupRow(id) : nil
    }

    private func landGroup(_ id: UUID, from source: BrowserWindowController, origin: GroupOrigin,
                           to drop: SidebarDrop, in space: UUID) {
        let separate = tabManager.store !== source.tabManager.store
        var folderID: UUID?
        if drop.section == .bookmarks {
            // The tabs come over first, then pin as one folder at the place the line showed.
            if separate {
                guard receiveGroup(origin, from: source, at: tabManager.tabs(in: space).count, in: space) else { return }
            }
            guard let folder = tabManager.pinGroup(id, at: drop.index, in: space) else {
                if separate {
                    source.receiveGroup(origin, from: self, at: origin.index, in: origin.space)
                }
                return
            }
            // The drop's own place, so the new folder's rank is the line's too. moveFolder alone left the rank
            // after the next folder's block.
            Library.shared.movePinned(.folder(folder.id), to: drop, in: space)
            folderID = folder.id
        } else {
            guard receiveGroup(origin, from: source, at: drop.index, in: space) else { return }
        }
        let name = drop.section == .bookmarks
            ? Self.pinGroupUndoName
            : String(localized: "Move Group", comment: "Undo action name, shown in the Edit menu as Undo Move Group.")
        let token = CrossWindowGroupUndo()
        let folds = nestedFoldStates(origin.members)
        if drop.section == .bookmarks {
            let after = Library.shared.snapshot
            token.allowed = { [weak self] in
                Library.shared.snapshot == after && self?.nestedFoldsUnchanged(folds) == true
            }
        } else {
            token.allowed = { [weak self] in
                guard let self, let group = self.tabManager.group(id) else { return false }
                return group.isOpen == origin.group.isOpen && nestedFoldsUnchanged(folds)
            }
        }
        let undo = { [weak self, weak source] in
            guard let self, let source else { return }
            if folderID == nil, !self.canReturnGroup(origin, in: space) { self.sayTabsChanged(); return }
            if let folderID, let page = Library.shared.allBookmarkIDs(inFolder: folderID).first {
                _ = self.tabManager.unbookmark(page, toIndex: 0, in: space)
            }
            // The nesting the folder could not keep comes back with the group as it was.
            source.receiveGroup(origin, from: self, at: origin.index, in: origin.space)
        }
        registerGroupUndo(name: name, token: token, with: source, undo: undo)
    }

    /// A picked set with a tab group in it, carried in from another window: the group stays one group, the other rows
    /// land around it in the list's order, and one undo takes the whole step back in either window.
    @discardableResult
    func listMovePickedWithGroupToWindow(_ items: [SidebarItem], around dragged: SidebarItem, to drop: SidebarDrop,
                                         from source: BrowserWindowController) -> NSView? {
        guard !tabManager.isPrivate, !source.tabManager.isPrivate,
              drop.section == .tabs || drop.section == .bookmarks else { return nil }
        if let folder = drop.folder, Library.shared.folder(folder)?.live != nil { return nil }
        let space = tabManager.currentSpaceID
        window?.makeKeyAndOrderFront(nil)
        let open = pickedOpenPages(items, from: source)
        confirmProfileCrossing(open, to: space) { [weak self] in
            guard let self else { return }
            if drop.section == .tabs {
                self.landPickedWithGroupInTabs(items, to: drop, from: source, in: space)
            } else {
                self.landPickedWithGroupInPinned(items, around: dragged, to: drop, from: source, in: space)
            }
        }
        return landingRow(for: dragged)
    }

    private func landPickedWithGroupInTabs(_ items: [SidebarItem], to drop: SidebarDrop,
                                           from source: BrowserWindowController, in space: UUID) {
        let before = Library.shared.snapshot
        let sourceTabsBefore = source.tabManager.arrangement
        var at = drop.index
        var groups: [GroupOrigin] = []
        var tabs: [(tab: Tab, space: UUID, index: Int, parent: UUID?)] = []
        var unpinned: [(tab: Tab, bookmarkID: UUID)] = []
        var movedIDs: Set<UUID> = []
        for item in items {
            switch item {
            case .tabGroup(let id):
                guard let origin = groupOrigin(id, in: source.tabManager) else { continue }
                guard receiveGroup(origin, from: source, at: at, in: space) else { continue }
                groups.append(origin)
                movedIDs.formUnion(origin.members)
                at += tabManager.tabs(inGroup: id).count
            case .tab(let id):
                guard let tab = source.tabManager.tab(with: id) ?? tabManager.tab(with: id) else { continue }
                let home = tab.spaceID
                let run = nestedRun([.tab(id)], in: home, from: source.tabManager)
                let moving = run.isEmpty ? [tab] : run
                let owners = tabManager.store !== source.tabManager.store
                if owners, source.tabManager.tab(with: id) === tab {
                    let sourceTabs = source.tabManager.tabs(in: home)
                    let places = Dictionary(uniqueKeysWithValues: moving.map { tab in
                        (tab.id, sourceTabs.firstIndex { $0 === tab } ?? at)
                    })
                    let parents = Dictionary(uniqueKeysWithValues: moving.compactMap { tab in
                        tab.parentID.map { (tab.id, $0) }
                    })
                    receiveRows(moving, from: source, at: at, in: space)
                    tabs.append(contentsOf: moving.map { (tab: $0, space: home, index: places[$0.id] ?? at,
                                                             parent: parents[$0.id]) })
                    movedIDs.formUnion(moving.map(\.id))
                    at += moving.count
                } else {
                    let index = source.tabManager.tabs(in: home).firstIndex { $0 === tab } ?? at
                    let parent = tab.parentID
                    if tabManager.tab(with: tab.id) !== tab {
                        if owners {
                            receiveRows([tab], from: source, at: at, in: space)
                        } else if tab.spaceID != space {
                            tabManager.moveTabToSpace(tab, spaceID: space, at: at)
                        }
                    } else if tab.spaceID == space {
                        tabManager.move(tab, to: at)
                    } else {
                        tabManager.moveTabToSpace(tab, spaceID: space, at: at)
                    }
                    tabs.append((tab, home, index, parent))
                    movedIDs.insert(tab.id)
                    at += 1
                }
            case .bookmark(let id):
                if Library.shared.spaceID(ofBookmark: id) != space { Library.shared.moveBookmark(id, to: Int.max, in: space) }
                if let tab = tabManager.unbookmark(id, toIndex: at) {
                    unpinned.append((tab, id))
                    at += 1
                }
            case .folder(let id):
                for page in Library.shared.allBookmarkIDs(inFolder: id) {
                    if Library.shared.spaceID(ofBookmark: page) != space { Library.shared.moveBookmark(page, to: Int.max, in: space) }
                    if let tab = tabManager.unbookmark(page, toIndex: at) {
                        unpinned.append((tab, page))
                        at += 1
                    }
                }
                Library.shared.removeFolder(id)
            default:
                continue
            }
        }
        // Each take notified while the moved tabs were briefly parentless. Tell the list once more after putting
        // their nested parents back, or it keeps drawing the flat temporary tree.
        tabManager.structureChanged()
        let token = CrossWindowGroupUndo()
        let sourceTabsAfter = source.tabManager.arrangement
        let after = Library.shared.snapshot
        let folds = nestedFoldStates(movedIDs)
        token.allowed = { [weak self] in
            guard let self else { return false }
            return groups.allSatisfy { self.tabManager.group($0.group.id)?.isOpen == $0.group.isOpen }
                && nestedFoldsUnchanged(folds)
        }
        let undo = { [weak self, weak source] in
            guard let self, let source, self.libraryUnchanged(since: after) else { return }
            guard source.tabManager.isUnchanged(since: sourceTabsAfter) else { source.sayTabsChanged(); return }
            guard groups.allSatisfy({ self.canReturnGroup($0, in: space) }) else { self.sayTabsChanged(); return }
            for origin in groups {
                source.receiveGroup(origin, from: self, at: origin.index, in: origin.space)
            }
            for record in tabs.sorted(by: { $0.index < $1.index })
            where self.tabManager.tab(with: record.tab.id) === record.tab {
                if self.tabManager.store !== source.tabManager.store {
                    source.receiveRows([record.tab], from: self, at: record.index, in: record.space)
                } else if record.tab.spaceID != record.space {
                    self.tabManager.moveTabToSpace(record.tab, spaceID: record.space, at: record.index)
                }
            }
            // The parents went with the group or the run, not in the tab records' one-row transfers.
            for record in tabs {
                if let parent = record.parent, source.tabManager.tab(with: parent) != nil {
                    source.tabManager.tab(with: record.tab.id)?.parentID = parent
                }
            }
            source.tabManager.structureChanged()
            source.tabManager.restore(sourceTabsBefore, undoing: sourceTabsAfter)
            if before != after { Library.shared.restore(before, undoing: after) }
            for record in unpinned where self.tabManager.tab(with: record.tab.id) === record.tab {
                _ = self.tabManager.release(record.tab, toWindow: true)
                // The other window may already show the pinned page again: one page, never two.
                if source.tabManager.bookmarkTab(for: record.bookmarkID) == nil {
                    source.tabManager.insertBookmarkTab(record.tab, bookmarkID: record.bookmarkID)
                }
            }
        }
        registerGroupUndo(name: String(localized: "Move Picked Rows", comment: "Undo action name, shown in the Edit menu as Undo Move Picked Rows."),
                          token: token, with: source, undo: undo)
    }

    private func landPickedWithGroupInPinned(_ items: [SidebarItem], around dragged: SidebarItem, to drop: SidebarDrop,
                                             from source: BrowserWindowController, in space: UUID) {
        let before = Library.shared.snapshot
        let sourceTabsBefore = source.tabManager.arrangement
        var groups: [(origin: GroupOrigin, folder: UUID)] = []
        var tabs: [(bookmarkID: UUID, space: UUID, index: Int)] = []
        var carried: [(tab: Tab, space: UUID, index: Int, parent: UUID?)] = []
        var rows: [(from: SidebarItem, to: SidebarItem)] = []
        var movedIDs: Set<UUID> = []
        for item in items {
            switch item {
            case .tabGroup(let id):
                guard let origin = groupOrigin(id, in: source.tabManager) else { continue }
                if tabManager.store !== source.tabManager.store {
                    guard receiveGroup(origin, from: source, at: tabManager.tabs(in: space).count, in: space) else { continue }
                }
                guard let folder = tabManager.pinGroup(id, at: Int.max, in: space) else { continue }
                groups.append((origin, folder.id))
                movedIDs.formUnion(origin.members)
                rows.append((item, .folder(folder.id)))
            case .bookmark(let id):
                if Library.shared.spaceID(ofBookmark: id) != space { Library.shared.moveBookmark(id, to: Int.max, in: space) }
                rows.append((item, .bookmark(id)))
            case .folder(let id):
                if !Library.shared.folders(in: space).contains(where: { $0.id == id }) {
                    Library.shared.moveFolder(id, to: Int.max, in: space, parent: nil)
                }
                rows.append((item, .folder(id)))
            case .tab(let id):
                guard let tab = source.tabManager.tab(with: id) ?? tabManager.tab(with: id) else { continue }
                let home = tab.spaceID
                let run = nestedRun([.tab(id)], in: home, from: source.tabManager)
                let moving = run.isEmpty ? [tab] : run
                let owners = tabManager.store !== source.tabManager.store
                if owners, source.tabManager.tab(with: id) === tab {
                    let sourceTabs = source.tabManager.tabs(in: home)
                    let places = Dictionary(uniqueKeysWithValues: moving.map { tab in
                        (tab.id, sourceTabs.firstIndex { $0 === tab } ?? 0)
                    })
                    let parents = Dictionary(uniqueKeysWithValues: moving.compactMap { tab in
                        tab.parentID.map { (tab.id, $0) }
                    })
                    let landing = tabManager.tabs(in: space).count
                    receiveRows(moving, from: source, at: landing, in: space)
                    carried.append(contentsOf: moving.map { (tab: $0, space: home, index: places[$0.id] ?? 0,
                                                              parent: parents[$0.id]) })
                    movedIDs.formUnion(moving.map(\.id))
                } else {
                    let index = source.tabManager.tabs(in: home).firstIndex { $0 === tab } ?? 0
                    let parent = tab.parentID
                    if tabManager.tab(with: tab.id) !== tab, owners {
                        receiveRows([tab], from: source, at: tabManager.tabs(in: space).count, in: space)
                    } else if tab.spaceID != space {
                        tabManager.moveTabToSpace(tab, spaceID: space, at: tabManager.tabs(in: space).count)
                    }
                    carried.append((tab, home, index, parent))
                    movedIDs.insert(tab.id)
                }
                let index = carried.last(where: { $0.tab === tab })?.index ?? 0
                if tab.bookmarkID == nil { tabManager.bookmarkTab(tab, at: Int.max, in: space, keepingGroup: false) }
                guard let mark = tab.bookmarkID else { continue }
                tabs.append((mark, home, index))
                rows.append((item, .bookmark(mark)))
            default:
                continue
            }
        }
        tabManager.structureChanged()
        guard let primary = rows.first(where: { $0.from == dragged })?.to ?? rows.first?.to else { return }
        _ = Library.shared.movePicked(rows.map(\.to), around: primary, to: drop, in: space)
        let token = CrossWindowGroupUndo()
        let sourceTabsAfter = source.tabManager.arrangement
        let after = Library.shared.snapshot
        let folds = nestedFoldStates(movedIDs)
        token.allowed = { [weak self] in
            Library.shared.snapshot == after && self?.nestedFoldsUnchanged(folds) == true
        }
        let undo = { [weak self, weak source] in
            guard let self, let source, self.libraryUnchanged(since: after) else { return }
            guard source.tabManager.isUnchanged(since: sourceTabsAfter) else { source.sayTabsChanged(); return }
            for record in groups {
                if let page = Library.shared.allBookmarkIDs(inFolder: record.folder).first {
                    _ = self.tabManager.unbookmark(page, toIndex: 0, in: space)
                }
                source.receiveGroup(record.origin, from: self, at: record.origin.index, in: record.origin.space)
            }
            for record in tabs {
                _ = self.tabManager.unbookmark(record.bookmarkID, toIndex: 0, in: space)
            }
            for record in carried.sorted(by: { $0.index < $1.index })
            where self.tabManager.tab(with: record.tab.id) === record.tab {
                if self.tabManager.store !== source.tabManager.store {
                    source.receiveRows([record.tab], from: self, at: record.index, in: record.space)
                } else if record.tab.spaceID != record.space {
                    self.tabManager.moveTabToSpace(record.tab, spaceID: record.space, at: record.index)
                }
            }
            for record in carried {
                if let parent = record.parent, source.tabManager.tab(with: parent) != nil {
                    source.tabManager.tab(with: record.tab.id)?.parentID = parent
                }
            }
            source.tabManager.structureChanged()
            source.tabManager.restore(sourceTabsBefore, undoing: sourceTabsAfter)
            if before != after { Library.shared.restore(before, undoing: after) }
        }
        registerGroupUndo(name: String(localized: "Move Picked Rows", comment: "Undo action name, shown in the Edit menu as Undo Move Picked Rows."),
                          token: token, with: source, undo: undo)
    }

    private func registerGroupUndo(name: String, token: CrossWindowGroupUndo, with other: BrowserWindowController,
                                   undo: @escaping () -> Void) {
        for controller in [self, other] {
            controller.sidebarUndo.registerUndo(withTarget: controller) { target in
                guard !token.used, token.allowed?() ?? true else { return }
                token.used = true
                undo()
                target.sidebarUndo.setActionName(name)
            }
            controller.sidebarUndo.setActionName(name)
            controller.sidebarUndo.checkBeforeReplay { [weak self, weak other] in
                guard self != nil, other != nil, !token.used else { return true }
                return token.allowed?() ?? true
            }
        }
    }

    /// The tabs a picked set takes with it to another space. A plain drag carries each picked tab and the whole run
    /// under a picked tab that has no picked tab above it and none below it. A pick the user built
    /// (`expandingRuns` false) takes exactly the marked tabs, plus the run hidden under a picked folded tab.
    private func nestedRun(_ items: [SidebarItem], in spaceID: UUID, from source: TabManager? = nil,
                           expandingRuns: Bool = true) -> [Tab] {
        let manager = source ?? tabManager
        let picked = Set(items.compactMap { item -> UUID? in
            if case .tab(let id) = item { return id }
            return nil
        })
        let ids = manager.pickedRunIDs(picked, expandingRuns: expandingRuns)
        guard !ids.isEmpty else { return [] }
        // The source lists parents before children. Keep each moving tree in that order,
        // including across an unpicked intermediate parent, then emit trees in pick order.
        var roots: [UUID: UUID] = [:]
        var runs: [UUID: [Tab]] = [:]
        for tab in manager.tabs(in: spaceID) {
            let inherited = tab.parentID.flatMap { roots[$0] }
            if ids.contains(tab.id) {
                let root = inherited ?? tab.id
                roots[tab.id] = root
                runs[root, default: []].append(tab)
            } else if let inherited {
                roots[tab.id] = inherited
            }
        }
        var ordered: [Tab] = []
        for case .tab(let id) in items {
            if let root = roots[id], let run = runs.removeValue(forKey: root) {
                ordered.append(contentsOf: run)
            }
        }
        return ordered
    }
}
