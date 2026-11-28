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
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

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
            for id in profile.installs.installedIDs where !ExtensionStore.isUnpacked(id) {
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
        let new = target.offers.filter { !asked.contains($0.key) }
        guard !new.isEmpty else { return }
        asked.formUnion(new.map(\.key))
        offer(new)
    }

    /// What the toast says for extensions other Macs have and this one doesn't, and its button.
    static func offerToast(_ offers: [SyncExtension]) -> (text: String, action: String) {
        let text = offers.count == 1
            ? String(localized: "\(offers[0].name) from your other Macs isn’t on this Mac.",
                     comment: "Toast when Sync with iCloud syncs extensions and another Mac has one this Mac doesn't. The placeholder is the extension's name. Get opens its store page.")
            : String(localized: "\(offers.count) extensions from your other Macs aren’t on this Mac.",
                     comment: "Toast when Sync with iCloud syncs extensions and other Macs have some this Mac doesn't. The placeholder is how many (more than one). Get opens their store pages.")
        return (text, String(localized: "Get", comment: "Button in the toast about extensions from your other Macs: opens each one's page in its store, where it can be added."))
    }

    private func offer(_ offers: [SyncExtension]) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard let controller = WindowManager.shared.keyController ?? WindowManager.shared.controllers.first(where: { !$0.tabManager.isPrivate }) else { return }
            let toast = Self.offerToast(offers)
            let pages = offers.compactMap { offer in offer.storePage.map { (url: $0, title: offer.name) } }
            controller.promptToast(toast.text, symbol: "puzzlepiece.extension", duration: 12, action: (title: toast.action, run: {
                _ = controller.tabManager.newTabs(pages)
            }))
        }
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
        isOn && choice(.extensions) && !profile.isHeadless && !ExtensionStore.isUnpacked(id)
    }
}
