import AppKit

/// The menu bar. Every action in the app is here, with its shortcut shown. Shortcuts follow Arc where it had one.
enum MainMenu {
    private static func item(_ title: String, _ action: Selector?, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = [.command], tag: Int = 0) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.tag = tag
        return item
    }

    private static func alternate(_ item: NSMenuItem) -> NSMenuItem {
        item.isAlternate = false
        item.isHidden = true
        item.allowsKeyEquivalentWhenHidden = true
        return item
    }

    private static func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let menu = NSMenu(title: title)
        items.forEach { menu.addItem($0) }
        let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        top.submenu = menu
        return top
    }

    /// View › Sidebar: Open, Folded and Hidden, the window's form checked, as the sidebar button's menu lists them (#1010).
    private static func sidebarFormsItem() -> NSMenuItem {
        submenu(String(localized: "menu.view.sidebar", defaultValue: "Sidebar", comment: "View menu submenu: Open, Folded and Hidden, the sidebar's three forms, the window's checked."),
                BrowserRootView.SidebarForm.allCases.map { form in
                    item(form.title, #selector(BrowserWindowController.chooseSidebarForm(_:)), "", [], tag: form.rawValue)
                })
    }

    /// Marks the items Developer tools adds to View › Developer (#141), the line before them included.
    private static let developerToolID = NSUserInterfaceItemIdentifier("ZigzagDeveloperTool")

    /// Puts the developer tools' items into View › Developer, after the ones always there, or takes them out:
    /// with Developer tools off they aren't in the menu bar at all, so Settings › Shortcuts doesn't list them and
    /// their keys do nothing. True when the menu changed.
    @discardableResult
    static func setDeveloperTools(_ on: Bool, in main: NSMenu?) -> Bool {
        func find(_ menu: NSMenu) -> NSMenu? {
            if menu.items.contains(where: { $0.action == #selector(BrowserWindowController.viewSource(_:)) }) { return menu }
            return menu.items.lazy.compactMap { $0.submenu.flatMap(find) }.first
        }
        guard let menu = main.flatMap(find) else { return false }
        let ours = menu.items.filter { $0.identifier == developerToolID }
        guard on == ours.isEmpty else { return false }
        guard on else { ours.forEach(menu.removeItem); return true }
        let line = NSMenuItem.separator()
        line.identifier = developerToolID
        menu.addItem(line)
        // A tool that's a choice or a part of one thing (a look, a size, a browser) goes in that thing's submenu,
        // under its short name; a line there sets the choices apart from the rest.
        var submenus: [DeveloperTool.Group: NSMenu] = [:]
        for tool in DeveloperTool.menuItems {
            guard let group = tool.group else {
                let added = item(tool.title, tool.action, tool.key?.0 ?? "", tool.key?.1 ?? [.command])
                added.identifier = developerToolID
                menu.addItem(added)
                continue
            }
            let inside: NSMenu
            if let made = submenus[group] {
                inside = made
            } else {
                let top = submenu(group.title, [])
                top.identifier = developerToolID
                menu.addItem(top)
                inside = top.submenu ?? NSMenu()
                submenus[group] = inside
            }
            if let last = inside.items.last, !last.isSeparatorItem,
               DeveloperTool(action: last.action)?.isChoice != tool.isChoice { inside.addItem(.separator()) }
            inside.addItem(item(tool.shortTitle, tool.action, tool.key?.0 ?? "", tool.key?.1 ?? [.command]))
        }
        refreshPageSizes(in: main)
        return true
    }

    /// Marks the listed sizes in View › Developer › Page Size. They follow the list in Settings › Developer and aren't
    /// in Settings › Shortcuts: a key belongs to Toggle Page Size, not to a size that may be removed.
    static let pageSizeItemID = NSUserInterfaceItemIdentifier("ZigzagDeveloperPageSize")

    /// Puts the sizes listed in Settings › Developer into View › Developer › Page Size, after Fill the Window, in the
    /// list's order, or takes them out with Developer tools. Each says which it is by its place (`tag`).
    static func refreshPageSizes(in main: NSMenu?) {
        func find(_ menu: NSMenu) -> NSMenu? {
            if menu.items.contains(where: { $0.action == DeveloperTool.sizeFill.action }) { return menu }
            return menu.items.lazy.compactMap { $0.submenu.flatMap(find) }.first
        }
        guard let menu = main.flatMap(find) else { return }
        menu.items.filter { $0.identifier == pageSizeItemID }.forEach(menu.removeItem)
        guard let fill = menu.items.firstIndex(where: { $0.action == DeveloperTool.sizeFill.action }) else { return }
        for (i, size) in PageSizes.all.enumerated() {
            let added = item(PageSizes.menuTitle(size), #selector(BrowserWindowController.pageSizeListed(_:)), "")
            added.tag = i
            added.identifier = pageSizeItemID
            menu.insertItem(added, at: fill + 1 + i)
        }
    }

    static func build() -> NSMenu {
        let main = NSMenu()
        typealias C = BrowserWindowController

        main.addItem(submenu("Zigzag", [
            item(String(localized: "About Zigzag", comment: "Zigzag menu item."), #selector(AppDelegate.showAbout(_:)), ""),
            item(String(localized: "Check for Updates…", comment: "Zigzag menu item."), #selector(AppDelegate.checkForUpdates(_:)), ""),
            .separator(),
            item(String(localized: "Settings…", comment: "Zigzag menu item, and a command in the command bar."), #selector(AppDelegate.showSettings(_:)), ","),
            item(String(localized: "Passwords", comment: "Zigzag menu item."), #selector(AppDelegate.showPasswords(_:)), "k", [.command, .option]),
            item(String(localized: "Set as Default Browser", comment: "Zigzag menu item."), #selector(AppDelegate.makeDefaultBrowser(_:)), ""),
            item(String(localized: "Install Command Line Tool…", comment: "Zigzag menu item: links the zigzag command, for coding agents in a terminal, into ~/.local/bin after asking."), #selector(AppDelegate.installCommandLineTool(_:)), ""),
            .separator(),
            servicesItem(),
            .separator(),
            item(String(localized: "Hide Zigzag", comment: "Zigzag menu item."), #selector(NSApplication.hide(_:)), "h"),
            item(String(localized: "Hide Others", comment: "Zigzag menu item."), #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item(String(localized: "Show All", comment: "Zigzag menu item."), #selector(NSApplication.unhideAllApplications(_:)), ""),
            .separator(),
            item(String(localized: "Quit Zigzag", comment: "Zigzag menu item."), #selector(AppDelegate.quitFromMenu(_:)), "q"),
        ]))

        let file = submenu(String(localized: "File", comment: "A menu in the menu bar."), [
            item(String(localized: "New Tab", comment: "File menu item."), #selector(C.newTab(_:)), "t"),
            item(String(localized: "New Window", comment: "File menu item."), #selector(AppDelegate.newWindow(_:)), "n"),
            item(String(localized: "New Private Window", comment: "File menu item."), #selector(AppDelegate.newPrivateWindow(_:)), "n", [.command, .shift]),
            // Arc's Little Arc was ⌥⌘N, which is New Space here.
            item(String(localized: "New Zigzag Mini", comment: "File menu item: opens the command bar on its own, for a page in Zigzag Mini (a small window for one page, without the sidebar). Zigzag Mini is a name, kept in Latin letters."), #selector(AppDelegate.newMiniWindow(_:)), "n", [.command, .control]),
            item(String(localized: "Open Location…", comment: "File menu item."), #selector(C.openLocation(_:)), "l"),
            item(String(localized: "Open File…", comment: "File menu item."), #selector(C.openDocument(_:)), "o"),
            .separator(),
            item(String(localized: "Pin Tab", comment: "File menu item, with ⌘D: pins the page you're on, into the space you're in, without asking."), #selector(C.toggleBookmark(_:)), "d"),
            item(String(localized: "Pin Tab to Folder…", comment: "File menu item, with ⇧⌘D: pins the page you're on, asking which folder of the space it goes in and what it's called."), #selector(C.savePageToFolder(_:)), "d", [.command, .shift]),
            item(String(localized: "Add to Favorites", comment: "File menu item."), #selector(C.addToFavorites(_:)), ""),
            item(WebAppInstallSheet.title, #selector(C.installAsApp(_:)), ""),
            .separator(),
            item(String(localized: "Close Tab", comment: "File menu item."), #selector(C.closeTab(_:)), "w"),
            item(String(localized: "Close Other Tabs", comment: "File menu item."), #selector(C.closeOtherTabs(_:)), "w", [.command, .option]),
            item(String(localized: "Close Window", comment: "File menu item."), #selector(NSWindow.performClose(_:)), "w", [.command, .shift]),
            .separator(),
            item(String(localized: "Share…", comment: "File menu item."), #selector(C.sharePage(_:)), ""),
            item(String(localized: "Save Page As…", comment: "File menu item."), #selector(C.savePageAs(_:)), "s"),
            item(String(localized: "Export as PDF…", comment: "File menu item."), #selector(C.exportAsPDF(_:)), ""),
            item(String(localized: "Capture…", comment: "File menu item, with ⇧⌘2: a mode over the page to take a picture of an area, an element, the whole page or what's on screen."), #selector(C.takePageScreenshot(_:)), "2", [.command, .shift]),
            item(String(localized: "Print…", comment: "File menu item."), #selector(C.printPage(_:)), "p"),
            .separator(),
            item(String(localized: "Import from Another Browser…", comment: "File menu item."), #selector(AppDelegate.importFromBrowser(_:)), "i", [.command, .shift]),
            item(DataExport.title, #selector(AppDelegate.exportData(_:)), ""),
        ])
        // Close Window says Hide AI Apps Window while theirs is in front (Headless.CloseTitle).
        file.submenu?.delegate = Headless.CloseTitle.shared
        main.addItem(file)

        main.addItem(submenu(String(localized: "Edit", comment: "A menu in the menu bar."), editItems(browser: true, finds: true)))

        // The everyday core stays in View; tabs, spaces and splits each have a submenu, as Safari's Develop does for
        // its tools (#585). Keys work from a submenu as from the menu itself.
        let down = String(UnicodeScalar(NSDownArrowFunctionKey)!), up = String(UnicodeScalar(NSUpArrowFunctionKey)!)
        let right = String(UnicodeScalar(NSRightArrowFunctionKey)!), left = String(UnicodeScalar(NSLeftArrowFunctionKey)!)
        var viewItems: [NSMenuItem] = [
            item(String(localized: "Hide Sidebar", comment: "View menu item."), #selector(C.toggleBrowserSidebar(_:)), "s", [.control]),
            sidebarFormsItem(),
            item(String(localized: "Move Sidebar to Right", comment: "View menu item: puts the sidebar along the window's right edge."), #selector(C.toggleSidebarSide(_:)), ""),
            item(String(localized: "Show All Tabs", comment: "View menu item."), #selector(C.toggleDeskView(_:)), "\\", [.command, .shift]),
            item(VimKeys.title, #selector(C.toggleVimNavigation(_:))),
            item(String(localized: "Show Top Bar", comment: "View menu item: brings the collapsed bar above the page back."), #selector(C.restoreTopBar(_:)), ""),
            .separator(),
            item(String(localized: "Back", comment: "View menu item."), #selector(C.goBack(_:)), "["),
            item(String(localized: "Forward", comment: "View menu item."), #selector(C.goForward(_:)), "]"),
            item(String(localized: "Reload Page", comment: "View menu item."), #selector(C.reloadPage(_:)), "r"),
            // Chrome's and Arc's keys; Reader has ⌥⌘R.
            item(DeveloperTool.reloadIgnoringCache.title, #selector(C.reloadPageFromOrigin(_:)), "r", [.command, .shift]),
            item(String(localized: "Stop", comment: "View menu item."), #selector(C.stopLoading(_:)), "."),
            .separator(),
            item(String(localized: "Actual Size", comment: "View menu item."), #selector(C.actualSize(_:)), "0"),
            item(String(localized: "Zoom In", comment: "View menu item."), #selector(C.zoomIn(_:)), "+"),
            item(String(localized: "Zoom Out", comment: "View menu item."), #selector(C.zoomOut(_:)), "-"),
            .separator(),
            item(String(localized: "Show Reader", comment: "View menu item."), #selector(C.toggleReader(_:)), "r", [.command, .option]),
            item(String(localized: "Reader Text and Colors", comment: "View menu item: opens Reader's text size, typeface, column width and color choices."), #selector(C.showReaderOptions(_:)), ""),
            item(String(localized: "Translate Page", comment: "View menu item."), #selector(C.translatePage(_:)), "t", [.command, .option]),
            item(BrowserWindowController.siteControlsMenuTitle, #selector(C.showSiteControls(_:)), ""),
            item(String(localized: "Mute Tab", comment: "View menu item."), #selector(C.toggleMute(_:)), "m", [.command, .shift]),
            item(String(localized: "Picture in Picture", comment: "View menu item."), #selector(C.togglePictureInPicture(_:)), "p", [.command, .option]),
            .separator(),
            submenu(String(localized: "Tabs", comment: "Submenu of the View menu: going through, moving and arranging tabs."), [
                item(String(localized: "Next Tab", comment: "View menu item."), #selector(C.selectNextTab(_:)), down, [.command, .option]),
                item(String(localized: "Previous Tab", comment: "View menu item."), #selector(C.selectPreviousTab(_:)), up, [.command, .option]),
                .separator(),
                item(String(localized: "Move Tab Up", comment: "View menu item."), #selector(C.moveTabUp(_:)), up, [.control, .shift]),
                item(String(localized: "Move Tab Down", comment: "View menu item."), #selector(C.moveTabDown(_:)), down, [.control, .shift]),
                item(String(localized: "Nest Tab", comment: "View menu item: puts the tab you're on under the tab above it in the sidebar."), #selector(C.nestTab(_:)), right, [.control, .shift]),
                item(String(localized: "Unnest Tab", comment: "View menu item: moves the tab you're on out from under the tab it's nested under in the sidebar."), #selector(C.unnestTab(_:)), left, [.control, .shift]),
                .separator(),
                // No key: ⌥⌘D belongs to macOS (hide the Dock) and always wins.
                item(String(localized: "Duplicate Tab", comment: "View › Tabs menu item."), #selector(C.duplicateTab(_:)), ""),
                item(String(localized: "Move Tab to New Window", comment: "View › Tabs menu item."), #selector(C.moveTabToNewWindow(_:)), ""),
                item(String(localized: "Suspend Page", comment: "View › Tabs menu item: puts the tab's page to sleep; it loads again when you click the tab."), #selector(C.suspendPage(_:)), ""),
                item(SidebarMenus.suspendOthersTitle, #selector(C.suspendOtherTabs(_:)), ""),
                .separator(),
                item(SidebarMenus.collapseAllFoldersTitle, #selector(C.collapseAllFolders(_:)), ""),
                item(SidebarMenus.expandAllFoldersTitle, #selector(C.expandAllFolders(_:)), ""),
            ]),
            submenu(String(localized: "Spaces", comment: "Submenu of the View menu: going to, making and editing spaces."), [
                item(String(localized: "Next Space", comment: "View menu item."), #selector(C.nextSpace(_:)), right, [.command, .option]),
                item(String(localized: "Previous Space", comment: "View menu item."), #selector(C.previousSpace(_:)), left, [.command, .option]),
                item(String(localized: "Switch Space…", comment: "View menu item: lists the spaces to pick one with the arrow keys."), #selector(C.showSpaceSwitcher(_:)), "s", [.command, .option]),
                .separator(),
                item(String(localized: "New Space", comment: "View menu item."), #selector(C.newSpace(_:)), "n", [.command, .option]),
                item(String(localized: "Edit Space…", comment: "View menu item."), #selector(C.renameSpace(_:)), ""),
            ]),
            submenu(String(localized: "Split View", comment: "Submenu of the View menu: the choices for two or more pages shown side by side."), [
                // Arc's keys (#931).
                item(String(localized: "New Split View", comment: "View › Split View menu item: opens the command bar, and the page you pick or type opens beside the current one."), #selector(C.newSplitView(_:)), "=", [.control, .shift]),
                .separator(),
                item(String(localized: "Stack Vertically", comment: "View menu item."), #selector(C.toggleSplitOrientation(_:)), ""),
                item(String(localized: "Separate Tabs", comment: "View menu item."), #selector(C.closeSplitView(_:)), "\\", [.control, .command]),
                item(PaneHeaderView.zoomTitle(false), #selector(C.zoomPane(_:)), "\r", [.command, .shift]),
                .separator(),
                // Beside ⌃⌘\ (Separate Tabs); ⌘[ and ⌘] are Back and Forward.
                item(String(localized: "Next Tab in Pane", comment: "View › Split View menu item: the next tab in the sidebar takes the place of the page in the pane you're in; that page goes back to being a tab."), #selector(C.showNextTabInPane(_:)), "]", [.control, .command]),
                item(String(localized: "Previous Tab in Pane", comment: "View › Split View menu item: the previous tab in the sidebar takes the place of the page in the pane you're in; that page goes back to being a tab."), #selector(C.showPreviousTabInPane(_:)), "[", [.control, .command]),
            ]),
            submenu(String(localized: "Developer", comment: "Submenu of the View menu."), inspectorItems() + [
                item(DeveloperTool.viewSource.title, #selector(C.viewSource(_:)), "u", [.command, .option]),
                item(C.developerBarTitle(shown: true), #selector(C.toggleDeveloperBar(_:)), ""),
            ]),
            .separator(),
            item(String(localized: "Enter Full Screen", comment: "View menu item."), #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ]
        // Shortcuts that don't need a visible menu line: they work, they just don't clutter the menu.
        viewItems += [
            alternate(item(String(localized: "Zoom In", comment: "Hidden View menu item, named in Settings › Shortcuts."), #selector(C.zoomIn(_:)), "=")),
            alternate(item(String(localized: "Back", comment: "Hidden View menu item, named in Settings › Shortcuts."), #selector(C.goBack(_:)), String(UnicodeScalar(NSLeftArrowFunctionKey)!))),
            alternate(item(String(localized: "Forward", comment: "Hidden View menu item, named in Settings › Shortcuts."), #selector(C.goForward(_:)), String(UnicodeScalar(NSRightArrowFunctionKey)!))),
            alternate(item(String(localized: "Next Tab", comment: "Hidden View menu item, named in Settings › Shortcuts."), #selector(C.selectNextTab(_:)), "}", [.command, .shift])),
            alternate(item(String(localized: "Previous Tab", comment: "Hidden View menu item, named in Settings › Shortcuts."), #selector(C.selectPreviousTab(_:)), "{", [.command, .shift])),
            alternate(item(String(localized: "Close Tabs Below", comment: "Hidden View menu item, named in Settings › Shortcuts."), #selector(C.closeTabsBelow(_:)), "")),
            inspectorF12(),
        ]
        for n in 1...9 {
            viewItems.append(alternate(item(n == 9 ? String(localized: "Last Tab", comment: "Hidden View menu item, named in Settings › Shortcuts.")
                                                     : String(localized: "Tab \(n)", comment: "Hidden View menu item that goes to the tab with this number."), #selector(C.selectTabByNumber(_:)), "\(n)", tag: n)))
            viewItems.append(alternate(item(String(localized: "Space \(n)", comment: "Hidden View menu item, named in Settings › Shortcuts."), #selector(C.selectSpaceByNumber(_:)), "\(n)", [.control], tag: n)))
        }
        main.addItem(submenu(String(localized: "View", comment: "A menu in the menu bar."), viewItems))

        let history = submenu(String(localized: "History", comment: "A menu in the menu bar."), [
            // One History, as in Chrome: the window, with its own search.
            item(String(localized: "Show History", comment: "History menu item."), #selector(AppDelegate.showHistory(_:)), "y"),
            // Arc's Archive, beside History.
            item(String(localized: "Show Archive", comment: "History menu item, and a command in the command bar: opens the Archive page, the list of archived tabs."), #selector(AppDelegate.showArchive(_:)), ""),
            item(String(localized: "Reopen Closed Tab", comment: "History menu item."), #selector(C.reopenClosedTab(_:)), "t", [.command, .shift]),
            item(String(localized: "Reopen Closed Window", comment: "History menu item."), #selector(AppDelegate.reopenClosedWindow(_:)), ""),
            // What a fresh start passed over at launch (#433), as in Safari.
            item(String(localized: "Reopen Last Session", comment: "History menu item: brings back the windows and tabs a fresh start at launch passed over. Shown when On launch is Start Fresh."), #selector(AppDelegate.reopenLastSession(_:)), ""),
            // Recently closed tabs and windows, and pages by day (#271).
            HistoryMenu.makeRecentlyClosedItem(),
            .separator(),
            item(String(localized: "Clear History…", comment: "History menu item."), #selector(C.clearHistory(_:)), ""),
            item(String(localized: "Clear Cache…", comment: "History menu item."), #selector(C.clearCache(_:)), ""),
            item(String(localized: "Clear Cookies…", comment: "History menu item."), #selector(C.clearCookies(_:)), ""),
        ])
        history.submenu?.delegate = HistoryMenu.shared
        main.addItem(history)

        // Chrome's and Safari's keys for the bar (⇧⌘B) and the page (⌥⌘B). Saving is ⌘D's, Pin Tab: Bookmark Page… has
        // no keys of its own, so there's one obvious way to keep a page (#630).
        main.addItem(submenu(BookmarksPage.title, [
            item(C.bookmarkPageTitle, #selector(C.bookmarkPage(_:)), ""),
            item(BookmarksPage.showTitle, #selector(AppDelegate.showBookmarks(_:)), "b", [.command, .option]),
            item(BookmarksBar.menuTitle(shown: false), #selector(AppDelegate.toggleBookmarksBar(_:)), "b", [.command, .shift]),
            .separator(),
            item(BookmarkExchange.importTitle, #selector(C.importBookmarks(_:)), ""),
            item(BookmarkExchange.exportTitle, #selector(C.exportBookmarks(_:)), ""),
        ]))

        let window = submenu(String(localized: "Window", comment: "A menu in the menu bar."), [
            item(String(localized: "Minimize", comment: "Window menu item."), #selector(NSWindow.performMiniaturize(_:)), "m"),
            item(String(localized: "Zoom", comment: "Window menu item."), #selector(NSWindow.performZoom(_:)), ""),
            // No key: ⌥⌘T is Translate Page, and there's no common one for this.
            item(KeepOnTop.title, #selector(AppDelegate.toggleKeepOnTop(_:)), ""),
            .separator(),
            item(String(localized: "Downloads", comment: "Window menu item."), #selector(C.showDownloads(_:)), "l", [.command, .option]),
            // Only while AI apps work in the background (AppDelegate.validateMenuItem).
            item(Headless.showTitle, #selector(AppDelegate.showHeadlessWindow(_:)), ""),
            .separator(),
            item(String(localized: "Bring All to Front", comment: "Window menu item."), #selector(NSApplication.arrangeInFront(_:)), ""),
        ])
        main.addItem(window)
        NSApp.windowsMenu = window.submenu

        let help = submenu(String(localized: "Help", comment: "A menu in the menu bar."), [
            item(String(localized: "Getting Started", comment: "Help menu item."), #selector(C.showGettingStarted(_:)), ""),
            item(String(localized: "Keyboard Shortcuts", comment: "Help menu item: opens Settings › Shortcuts."), #selector(AppDelegate.showKeyboardShortcuts(_:)), ""),
            item(String(localized: "What’s New in Zigzag", comment: "Help menu item."), #selector(C.showWhatsNew(_:)), ""),
            item(String(localized: "Send Feedback…", comment: "Help menu item."), #selector(C.sendFeedback(_:)), ""),
            item(String(localized: "Report a Problem…", comment: "Help menu item."), #selector(C.reportProblem(_:)), ""),
            item(AppDelegate.startDebugRecordingTitle, #selector(AppDelegate.startDebugRecording(_:)), ""),
            .separator(),
            item(String(localized: "Zigzag on GitHub", comment: "Help menu item."), #selector(AppDelegate.showSourceCode(_:)), ""),
        ])
        main.addItem(help)
        NSApp.helpMenu = help.submenu
        setDeveloperTools(DeveloperTools.isOn, in: main)
        return main
    }

    /// The Web Inspector's items in View › Developer.
    private static func inspectorItems() -> [NSMenuItem] {
        typealias C = BrowserWindowController
        return [
            item(String(localized: "Web Inspector", comment: "View › Developer menu item."), #selector(C.showWebInspector(_:)), "i", [.command, .option]),
            // Chrome's keys, so its habits work here too.
            item(DeveloperTool.console.title, #selector(C.showJavaScriptConsole(_:)), "j", [.command, .option]),
            item(DeveloperTool.inspect.title, #selector(C.inspectElement(_:)), "c", [.command, .option]),
        ]
    }

    /// F12 for the Web Inspector, with no menu line of its own.
    private static func inspectorF12() -> NSMenuItem {
        alternate(item(String(localized: "Web Inspector", comment: "View › Developer menu item."), #selector(BrowserWindowController.showWebInspector(_:)),
                       String(UnicodeScalar(NSF12FunctionKey)!), []))
    }

    /// The menu bar while an installed app's window is in front (#165): the app's own, as in any Mac app, so ⌘Q quits
    /// that app and not Zigzag, ⌘H hides it, and nothing in it opens a tab or a browser window by surprise. Its menus
    /// for the Window menu and Services are the returned ones, for `NSApp` to use while it shows. A pop-up over that
    /// window (`isPopup`) keeps its own commands: Find, Open in New Tab and the Web Inspector.
    static func buildWebApp(name: String, isPopup: Bool = false) -> (menu: NSMenu, windows: NSMenu, services: NSMenu) {
        typealias C = BrowserWindowController
        typealias W = WebAppWindowController
        let main = NSMenu()
        let services = NSMenu(title: String(localized: "Services", comment: "Submenu of the Zigzag menu, filled by macOS."))
        let servicesItem = NSMenuItem(title: services.title, action: nil, keyEquivalent: "")
        servicesItem.submenu = services
        main.addItem(submenu(name, [
            item(String(localized: "Settings…", comment: "Zigzag menu item, and a command in the command bar."), #selector(AppDelegate.showSettings(_:)), ","),
            .separator(),
            servicesItem,
            .separator(),
            item(String(localized: "Hide \(name)", comment: "First menu of an installed app's window: hides the app. The placeholder is the app's name, like Wikipedia."), #selector(W.hideWebApp(_:)), "h"),
            item(String(localized: "Hide Others", comment: "Zigzag menu item."), #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item(String(localized: "Show All", comment: "Zigzag menu item."), #selector(NSApplication.unhideAllApplications(_:)), ""),
            .separator(),
            item(String(localized: "Quit \(name)", comment: "First menu of an installed app's window: quits the app, and only it. The placeholder is the app's name, like Wikipedia."), #selector(W.quitWebApp(_:)), "q"),
        ]))
        let close = String(localized: "Close Window", comment: "File menu item.")
        // A pop-up closes with the keys of both Close Tab and Close Window, as over a browser window.
        let closeItems = isPopup
            ? [item(close, #selector(C.closeTab(_:)), "w"), alternate(item(close, #selector(NSWindow.performClose(_:)), "w", [.command, .shift]))]
            : [item(close, #selector(NSWindow.performClose(_:)), "w")]
        main.addItem(submenu(String(localized: "File", comment: "A menu in the menu bar."), [
            isPopup ? item(PopupWindowController.openInTabTitle, #selector(C.openDocument(_:)), "o")
                : item(String(localized: "Open in Zigzag", comment: "File menu item of an installed app's window: opens the page it shows in a tab of a Zigzag window."), #selector(W.openInBrowser(_:)), ""),
            item(String(localized: "Show in Finder", comment: "File menu item of an installed app's window: shows the app itself, selected in its folder in Finder."), #selector(W.showAppInFinder(_:)), ""),
            .separator(),
        ] + closeItems + [
            .separator(),
            item(String(localized: "Print…", comment: "File menu item."), #selector(W.printPage(_:)), "p"),
        ]))
        main.addItem(submenu(String(localized: "Edit", comment: "A menu in the menu bar."), editItems(browser: false, finds: isPopup)))
        var viewItems: [NSMenuItem] = [
            item(W.toolbarTitle(showing: true), #selector(W.toggleToolbar(_:)), ""),
            .separator(),
            item(String(localized: "Back", comment: "View menu item."), #selector(W.goBack(_:)), "["),
            item(String(localized: "Forward", comment: "View menu item."), #selector(W.goForward(_:)), "]"),
            item(String(localized: "Reload Page", comment: "View menu item."), #selector(W.reloadPage(_:)), "r"),
            item(String(localized: "Reload Ignoring Cache", comment: "View menu item."), #selector(W.reloadPageFromOrigin(_:)), "r", [.command, .shift]),
            item(String(localized: "Stop", comment: "View menu item."), #selector(W.stopLoading(_:)), "."),
            .separator(),
            item(String(localized: "Actual Size", comment: "View menu item."), #selector(W.actualSize(_:)), "0"),
            item(String(localized: "Zoom In", comment: "View menu item."), #selector(W.zoomIn(_:)), "+"),
            item(String(localized: "Zoom Out", comment: "View menu item."), #selector(W.zoomOut(_:)), "-"),
            .separator(),
        ]
        if isPopup {
            viewItems += [submenu(String(localized: "Developer", comment: "Submenu of the View menu."), inspectorItems()), inspectorF12(), .separator()]
        }
        viewItems += [
            item(String(localized: "Enter Full Screen", comment: "View menu item."), #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
            alternate(item(String(localized: "Zoom In", comment: "Hidden View menu item, named in Settings › Shortcuts."), #selector(W.zoomIn(_:)), "=")),
            alternate(item(String(localized: "Back", comment: "Hidden View menu item, named in Settings › Shortcuts."), #selector(W.goBack(_:)), String(UnicodeScalar(NSLeftArrowFunctionKey)!))),
            alternate(item(String(localized: "Forward", comment: "Hidden View menu item, named in Settings › Shortcuts."), #selector(W.goForward(_:)), String(UnicodeScalar(NSRightArrowFunctionKey)!))),
        ]
        main.addItem(submenu(String(localized: "View", comment: "A menu in the menu bar."), viewItems))
        let window = submenu(String(localized: "Window", comment: "A menu in the menu bar."), [
            item(String(localized: "Minimize", comment: "Window menu item."), #selector(NSWindow.performMiniaturize(_:)), "m"),
            item(String(localized: "Zoom", comment: "Window menu item."), #selector(NSWindow.performZoom(_:)), ""),
            item(KeepOnTop.title, #selector(AppDelegate.toggleKeepOnTop(_:)), ""),
            .separator(),
            item(String(localized: "Bring All to Front", comment: "Window menu item."), #selector(NSApplication.arrangeInFront(_:)), ""),
        ])
        main.addItem(window)
        return (main, window.submenu!, services)
    }

    /// The Edit menu: a browser window's, or an installed app's, which has no Markdown link and only finds in its pop-ups.
    private static func editItems(browser: Bool, finds: Bool) -> [NSMenuItem] {
        typealias C = BrowserWindowController
        var items: [NSMenuItem] = [
            item(String(localized: "Undo", comment: "Edit menu item."), #selector(BrowserWebView.undo(_:)), "z"),
            item(String(localized: "Redo", comment: "Edit menu item."), #selector(BrowserWebView.redo(_:)), "z", [.command, .shift]),
            .separator(),
            item(String(localized: "Cut", comment: "Edit menu item."), #selector(NSText.cut(_:)), "x"),
            item(String(localized: "Copy", comment: "Edit menu item."), #selector(NSText.copy(_:)), "c"),
            item(String(localized: "Paste", comment: "Edit menu item."), #selector(NSText.paste(_:)), "v"),
            item(String(localized: "Paste and Match Style", comment: "Edit menu item."), #selector(NSTextView.pasteAsPlainText(_:)), "v", [.command, .option, .shift]),
            item(String(localized: "Select All", comment: "Edit menu item."), #selector(NSText.selectAll(_:)), "a"),
            .separator(),
            item(String(localized: "Copy Link", comment: "Edit menu item."), #selector(C.copyPageURL(_:)), "c", [.command, .shift]),
            item(String(localized: "Copy Link as Markdown", comment: "Edit menu item."), #selector(C.copyPageURLAsMarkdown(_:)), "c", [.command, .shift, .option]),
            .separator(),
            submenu(String(localized: "Find", comment: "Submenu of the Edit menu."), [
                item(String(localized: "Find…", comment: "Edit › Find menu item."), #selector(C.showFindBar(_:)), "f"),
                item(String(localized: "Find Next", comment: "Edit › Find menu item."), #selector(C.findNextMatch(_:)), "g"),
                item(String(localized: "Find Previous", comment: "Edit › Find menu item."), #selector(C.findPreviousMatch(_:)), "g", [.command, .shift]),
                item(String(localized: "Use Selection for Find", comment: "Edit › Find menu item."), #selector(C.useSelectionForFind(_:)), "e"),
                item(String(localized: "Jump to Selection", comment: "Edit › Find menu item."), #selector(C.jumpToSelection(_:)), "j"),
            ]),
            submenu(String(localized: "Spelling and Grammar", comment: "Submenu of the Edit menu."), [
                item(String(localized: "Show Spelling and Grammar", comment: "Edit › Spelling and Grammar menu item."), #selector(NSText.showGuessPanel(_:)), ":"),
                item(String(localized: "Check Document Now", comment: "Edit › Spelling and Grammar menu item."), #selector(NSText.checkSpelling(_:)), ";"),
                .separator(),
                item(String(localized: "Check Spelling While Typing", comment: "Edit › Spelling and Grammar menu item."), #selector(NSTextView.toggleContinuousSpellChecking(_:)), ""),
                item(String(localized: "Check Grammar With Spelling", comment: "Edit › Spelling and Grammar menu item."), #selector(NSTextView.toggleGrammarChecking(_:)), ""),
                item(String(localized: "Correct Spelling Automatically", comment: "Edit › Spelling and Grammar menu item."), #selector(NSTextView.toggleAutomaticSpellingCorrection(_:)), ""),
            ]),
            submenu(String(localized: "Substitutions", comment: "Submenu of the Edit menu."), [
                item(String(localized: "Show Substitutions", comment: "Edit › Substitutions menu item."), #selector(NSTextView.orderFrontSubstitutionsPanel(_:)), ""),
                .separator(),
                item(String(localized: "Smart Copy/Paste", comment: "Edit › Substitutions menu item."), #selector(NSTextView.toggleSmartInsertDelete(_:)), ""),
                item(String(localized: "Smart Quotes", comment: "Edit › Substitutions menu item."), #selector(NSTextView.toggleAutomaticQuoteSubstitution(_:)), ""),
                item(String(localized: "Smart Dashes", comment: "Edit › Substitutions menu item."), #selector(NSTextView.toggleAutomaticDashSubstitution(_:)), ""),
                item(String(localized: "Smart Links", comment: "Edit › Substitutions menu item."), #selector(NSTextView.toggleAutomaticLinkDetection(_:)), ""),
                item(String(localized: "Text Replacement", comment: "Edit › Substitutions menu item."), #selector(NSTextView.toggleAutomaticTextReplacement(_:)), ""),
            ]),
            submenu(String(localized: "Transformations", comment: "Submenu of the Edit menu."), [
                item(String(localized: "Make Upper Case", comment: "Edit › Transformations menu item."), #selector(NSResponder.uppercaseWord(_:)), ""),
                item(String(localized: "Make Lower Case", comment: "Edit › Transformations menu item."), #selector(NSResponder.lowercaseWord(_:)), ""),
                item(String(localized: "Capitalize", comment: "Edit › Transformations menu item."), #selector(NSResponder.capitalizeWord(_:)), ""),
            ]),
            submenu(String(localized: "Speech", comment: "Submenu of the Edit menu."), [
                item(String(localized: "Start Speaking", comment: "Edit › Speech menu item."), #selector(NSTextView.startSpeaking(_:)), ""),
                item(String(localized: "Stop Speaking", comment: "Edit › Speech menu item."), #selector(NSTextView.stopSpeaking(_:)), ""),
            ]),
        ]
        if !browser { items.removeAll { $0.action == #selector(C.copyPageURLAsMarkdown(_:)) } }
        if !finds { items.removeAll { $0.submenu?.items.contains { $0.action == #selector(C.showFindBar(_:)) } == true } }
        return items
    }

    private static func servicesItem() -> NSMenuItem {
        let title = String(localized: "Services", comment: "Submenu of the Zigzag menu, filled by macOS.")
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        item.submenu = menu
        NSApp.servicesMenu = menu
        return item
    }
}
