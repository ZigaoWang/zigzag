import AppKit

/// This Mac's extensions, for sync (#595): read into `SyncExtensionsHere`, turned on or off and removed as another Mac
/// did, and what this Mac doesn't have offered once in a toast, never installed without you.
final class SyncExtensionsHost {
    static let shared = SyncExtensionsHost()

    /// Removed here with Remove from All Macs, and when (this Mac's own).
    static let removedKey = "SyncWithICloudExtensionsRemoved"
    /// Offered here once, or removed from this Mac only: never offered again here.
    static let askedKey = "SyncWithICloudExtensionsAsked"

    private let defaults: UserDefaults
    /// Where a window coming forward is heard; tests give their own, so no system view hears their fake one.
    private let notifications: NotificationCenter
    init(defaults: UserDefaults = .standard, notifications: NotificationCenter = .default) {
        self.defaults = defaults
        self.notifications = notifications
    }

    private var removed: [String: Date] {
        get { defaults.dictionary(forKey: Self.removedKey) as? [String: Date] ?? [:] }
        set { defaults.set(newValue.filter { Date().timeIntervalSince($0.value) < SyncExtensions.removalsKept }, forKey: Self.removedKey) }
    }

    private var asked: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.askedKey) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Self.askedKey) }
    }

    /// Removing one: from this Mac only, it isn't offered here again; from all Macs, every Mac that has it removes it.
    func removed(_ id: String, from profile: Profile, everywhere: Bool) {
        let key = SyncExtension.key(profile: profile.id, id: id)
        if everywhere { removed[key] = Date() } else { asked.insert(key) }
    }

    private static func name(_ id: String, in profile: Profile) -> String {
        if #available(macOS 15.4, *), let host = profile.startedExtensions {
            let name = host.displayName(for: id)
            if !name.isEmpty { return name }
        }
        let name = ExtensionStore.manifest(for: id)?["name"] as? String ?? ""
        return name.hasPrefix("__MSG_") ? id : name
    }

    func read() -> SyncExtensionsHere {
        var here = SyncExtensionsHere(removedEverywhere: removed, asked: asked)
        for profile in Profiles.shared.all where !profile.isHeadless {
            for id in profile.installs.installedIDs {
                // Its files are this Mac's: not listed, and not offered back here from an older entry.
                if ExtensionStore.staysOnThisMac(id) { here.local.insert(SyncExtension.key(profile: profile.id, id: id)); continue }
                let package = ExtensionStore.package(id)
                let entry = SyncExtension(id: id, kind: package?.kind ?? ExtensionKind.chromium.rawValue, firefoxID: package?.firefoxID,
                                          name: Self.name(id, in: profile), enabled: profile.installs.isEnabled(id), profile: profile.id,
                                          modified: Date())
                guard entry.storePage != nil else { continue }
                here.installed[entry.key] = entry
            }
        }
        // Installed again after it was removed from all Macs: it's back.
        let back = here.removedEverywhere.keys.filter { here.installed[$0] != nil }
        if !back.isEmpty { removed = removed.filter { !back.contains($0.key) } }
        here.removedEverywhere = here.removedEverywhere.filter { here.installed[$0.key] == nil }
        return here
    }

    func write(_ target: SyncExtensionsHere, over before: SyncExtensionsHere) {
        guard #available(macOS 15.4, *) else { return }
        for (key, mine) in before.installed {
            let profile = Profiles.shared.profile(mine.profile)
            if let wanted = target.installed[key] {
                if wanted.enabled != mine.enabled { profile.installs.setEnabled(mine.id, wanted.enabled) }
            } else {
                ExtensionStore.uninstall(mine.id, from: profile)
            }
        }
        let new = target.offers.filter { offer in !asked.contains(offer.key) && !pending.contains { $0.key == offer.key } }
        guard !new.isEmpty else { return }
        pending += new
        offerPending()
    }

    /// Shows offers in an everyday window after a moment, and says whether it could; tests give their own.
    var present: (_ offers: [SyncExtension], _ shown: @escaping (Bool) -> Void) -> Void = { offers, shown in
        SyncExtensionsHost.offer(offers, shown: shown)
    }
    /// Offers not shown yet: marked asked only once a toast has shown them.
    private var pending: [SyncExtension] = []
    private var presenting = false
    private var windowObserver: NSObjectProtocol?

    private func offerPending() {
        guard !presenting, !pending.isEmpty else { return }
        presenting = true
        let offers = pending
        present(offers) { [weak self] shown in
            guard let self else { return }
            presenting = false
            guard shown else { waitForWindow(); return }
            asked.formUnion(offers.map(\.key))
            pending.removeAll { offer in offers.contains { $0.key == offer.key } }
            offerPending()
        }
    }

    /// No everyday window to show them in: tried again when a window comes forward.
    private func waitForWindow() {
        guard windowObserver == nil else { return }
        windowObserver = notifications.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let observer = self.windowObserver else { return }
                self.notifications.removeObserver(observer)
                self.windowObserver = nil
                self.offerPending()
            }
        }
    }

    static var getTitle: String {
        String(localized: "Get", comment: "Button in the toast about extensions from your other Macs: opens each one's page in its store, where it can be added.")
    }

    /// What the toast says for extensions other Macs have and this one doesn't, and its button: Get for one, which
    /// opens its store page; Show for more, which lists them.
    static func offerToast(_ offers: [SyncExtension]) -> (text: String, action: String) {
        guard offers.count > 1 else {
            return (String(localized: "\(offers.first?.name ?? "") from your other Macs isn’t on this Mac.",
                           comment: "Toast when Sync with iCloud syncs extensions and another Mac has one this Mac doesn't. The placeholder is the extension's name. Get opens its store page."), getTitle)
        }
        return (String(localized: "\(offers.count) extensions from your other Macs aren’t on this Mac.",
                       comment: "Toast when Sync with iCloud syncs extensions and other Macs have some this Mac doesn't. The placeholder is how many (more than one). Get opens their store pages."),
                String(localized: "Show", comment: "Button in the toast about extensions from your other Macs: lists them, each with Get."))
    }

    private static func offer(_ offers: [SyncExtension], shown: @escaping (Bool) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            let everyday = { (controller: BrowserWindowController) in !controller.tabManager.isPrivate }
            guard let controller = WindowManager.shared.keyController.flatMap({ everyday($0) ? $0 : nil })
                    ?? WindowManager.shared.controllers.first(where: everyday) else { shown(false); return }
            shown(true)
            let toast = Self.offerToast(offers)
            controller.promptToast(toast.text, symbol: "puzzlepiece.extension", duration: 12, action: (title: toast.action, run: { [weak controller] in
                guard let controller else { return }
                if offers.count == 1 { Self.get(offers[0], in: controller.tabManager, select: true) } else { Self.list(offers, in: controller) }
            }))
        }
    }

    /// Its store page, in a space of the profile it's for, so it's added there.
    @discardableResult
    static func get(_ offer: SyncExtension, in manager: TabManager, select: Bool) -> Tab? {
        guard let url = offer.storePage else { return nil }
        let own = manager.space(for: Profiles.shared.profile(offer.profile)).flatMap { manager.mayShowSpace($0) ? $0 : nil }
        return manager.newTab(url: url, spaceID: own ?? manager.currentSpaceID, select: select)
    }

    /// What a row of the list says: the extension's name, and its profile's when they're for more than one.
    static func listLabel(_ offer: SyncExtension, among offers: [SyncExtension]) -> String {
        guard Set(offers.map(\.profile)).count > 1, let profile = Library.shared.contents.directory.profile(offer.profile) else { return offer.name }
        return String(localized: "\(offer.name) in \(profile.displayName)",
                      comment: "A row in the list of extensions from your other Macs, when they're for more than one profile. The placeholders are the extension's name and its profile's.")
    }

    /// Many at once: one list, each with Get, which opens its store page behind the list, one at a time as you choose.
    static func list(_ offers: [SyncExtension], in controller: BrowserWindowController) {
        showList(offers, in: controller.root.overlay) { [weak controller] offer in
            guard let controller else { return }
            Self.get(offer, in: controller.tabManager, select: false)
        }
    }

    @discardableResult
    static func showList(_ offers: [SyncExtension], in host: NSView, get: @escaping (SyncExtension) -> Void) -> FormSheet {
        let rows = offers.map { offer in
            let row = OfferRow(name: listLabel(offer, among: offers), icon: icon(for: offer.id), action: getTitle)
            // Said plainly once it's opened, and it can open the page again.
            row.button.onClick = { [weak row] _ in
                get(offer)
                row?.opened(title: openedTitle)
            }
            return FormSheet.Row(label: nil, view: row)
        }
        return FormSheet.show(in: host, title: listTitle, symbol: "puzzlepiece.extension", message: listMessage, rows: rows,
                              confirmTitle: String(localized: "Done", comment: "Button that closes the sheet listing extensions from your other Macs."),
                              showsCancel: false) { _ in }
    }

    static var openedTitle: String {
        String(localized: "Opened", comment: "A row's button in the list of extensions from your other Macs, once its store page is open. It opens the page again.")
    }

    /// Its own icon, when its files are on this Mac (another profile has it); nil for the puzzle piece.
    static func icon(for id: String) -> NSImage? {
        guard #available(macOS 15.4, *) else { return nil }
        let size = NSSize(width: OfferRow.iconSide, height: OfferRow.iconSide)
        return Profiles.shared.all.lazy.compactMap { $0.startedExtensions?.context(for: id)?.webExtension.icon(for: size) }.first
    }

    static var listTitle: String {
        String(localized: "Extensions from Your Other Macs", comment: "Title of the sheet listing extensions your other Macs have and this Mac doesn't, from the toast's Show.")
    }

    static var listMessage: String {
        String(localized: "Get opens its page in the store, where you add it as usual. Nothing is added without you.",
               comment: "Under the title of the sheet listing extensions from your other Macs. Get is the button on each row.")
    }
}

extension SyncExtensionsHost {
    /// Removing an extension that syncs: what the sheet says, and its two ways forward.
    static var removeSheet: (message: String, here: String, everywhere: String) {
        (String(localized: "Its settings and data on this Mac are deleted too. Remove it from your other Macs as well, or keep it there.",
                comment: "Message of the sheet that asks before removing an extension while Sync with iCloud syncs extensions."),
         String(localized: "Remove from This Mac", comment: "Button of the sheet that asks before removing an extension that syncs: removes it here only; your other Macs keep it."),
         String(localized: "Remove from All Macs", comment: "Button of the sheet that asks before removing an extension that syncs: removes it here and on your other Macs."))
    }
}

extension ICloudSync {
    /// Whether removing this extension can reach other Macs: sync and its Extensions switch are on, and it's one a
    /// store has.
    func syncsExtension(_ id: String, in profile: Profile) -> Bool {
        isOn && choice(.extensions) && !profile.isHeadless && !ExtensionStore.staysOnThisMac(id)
    }
}

/// A row of the list of extensions from your other Macs: its icon (the puzzle piece without one), its name, and Get
/// at the end.
final class OfferRow: NSView {
    static let iconSide: CGFloat = 16
    let icon = NSImageView()
    let name: Label
    let button: PillButton

    init(name text: String, icon image: NSImage?, action: String) {
        name = Label(text)
        button = PillButton(title: action)
        super.init(frame: .zero)
        icon.imageScaling = .scaleProportionallyUpOrDown
        if let image {
            icon.image = image
        } else {
            icon.image = Tokens.Symbol.image("puzzlepiece.extension", size: Tokens.TypeSize.body)
            icon.contentTintColor = Tokens.Color.icon
        }
        [icon, name, button].forEach(addSubview)
    }

    /// Its page is open: the button says so, at full contrast, and opens it again.
    func opened(title: String) {
        button.symbol = "checkmark"
        button.title = title
        needsLayout = true
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let width = max(button.fittingWidth, Tokens.Dialog.minButtonWidth)
        button.frame = NSRect(x: bounds.width - width, y: 0, width: width, height: bounds.height)
        let side = Self.iconSide
        icon.frame = NSRect(x: 0, y: ((bounds.height - side) / 2).rounded(), width: side, height: side)
        let x = icon.frame.maxX + Tokens.Space.x2 - 2
        let lineHeight = ceil(name.intrinsicContentSize.height)
        name.frame = NSRect(x: x, y: name.centeredY(in: bounds.height), width: max(0, button.frame.minX - Tokens.Space.x3 - x), height: lineHeight)
    }
}
