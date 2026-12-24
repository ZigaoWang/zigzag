import AppKit

/// Settings › General › Sync with iCloud: the switch, and under it how sync is doing.
final class SyncSettingsRows {
    let toggle = Toggle()
    let row: FormRow
    let statusRow: FormRow
    private let action = PillButton(title: "")
    private let secondAction = PillButton(title: "")
    /// Sync details, folded under the status line: what's in iCloud, what waits, what couldn't go up, and Sync Now.
    let detailsRow: FormRow
    private let disclosure = DisclosureRow(title: String(localized: "Sync details", comment: "A disclosure under the status of Sync with iCloud in Settings › General: shows when it last synced, what's in iCloud and what couldn't sync."))
    private let syncNow = PillButton(title: String(localized: "Sync Now", comment: "Button in Sync details under Sync with iCloud in Settings › General: fetches and sends at once."))
    private var detailsOpen = false
    /// What syncs (#595): a switch for each kind, shown while sync is on.
    let choiceRows: [FormRow]
    private var choiceToggles: [SyncChoices.Kind: Toggle] = [:]
    /// The page lays itself out again when the status line changes size.
    var onLayout: (() -> Void)?
    private var token: SignalToken?
    private var timer: Timer?
    private let sync: ICloudSync

    init(sync: ICloudSync = .shared) {
        self.sync = sync
        row = FormRow(title: String(localized: "Sync with iCloud", comment: "A setting in Settings › General: syncs spaces, pinned tabs, favorites and settings between your Macs through iCloud."),
                      detail: String(localized: "Your spaces, pinned tabs, favorites and settings on every Mac signed in to your iCloud.",
                                     comment: "Explanation under “Sync with iCloud” in Settings › General."),
                      control: toggle)
        row.keywords = String(localized: "icloud sync cloud macs devices mac computers", comment: "Words that find the Sync with iCloud setting with Find a setting in Settings. Not shown.")
        // In a stack, so the line has the whole row when there's no button.
        statusRow = FormRow(title: "", control: NSStackView(views: [disclosure, secondAction, action]))
        statusRow.isIndented = true
        var rows: [FormRow] = []
        var toggles: [SyncChoices.Kind: Toggle] = [:]
        for kind in SyncChoices.Kind.allCases {
            let toggle = Toggle()
            let words = SyncSettingsRows.choiceWords(kind)
            let row = FormRow(title: words.title, detail: words.detail, control: toggle)
            row.isIndented = true
            toggle.onChange = { [weak sync] on in sync?.setChoice(kind, on) }
            toggles[kind] = toggle
            rows.append(row)
        }
        choiceRows = rows
        choiceToggles = toggles
        statusRow.titleColor = Tokens.Color.textSecondary
        detailsRow = FormRow(title: "", control: syncNow)
        detailsRow.isIndented = true
        detailsRow.titleColor = Tokens.Color.textSecondary
        detailsRow.isAvailable = false
        disclosure.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([disclosure.widthAnchor.constraint(equalToConstant: disclosure.fittingWidth),
                                     disclosure.heightAnchor.constraint(equalToConstant: Tokens.Space.x6)])
        disclosure.onClick = { [weak self] _ in
            guard let self else { return }
            self.detailsOpen.toggle()
            self.disclosure.isOpen = self.detailsOpen
            self.refresh()
        }
        syncNow.onClick = { [weak self] _ in
            self?.sync.syncNow()
            self?.refresh()
        }
        toggle.isOn = sync.isOn
        toggle.onChange = { [weak self] on in self?.switched(on) }
        action.onClick = { [weak self] _ in self?.act() }
        secondAction.onClick = { [weak self] _ in self?.confirmRemoveEverywhere() }
        token = sync.changed.observe { [weak self] in self?.refresh() }
        // "Last synced 2 minutes ago" keeps its minutes.
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        refresh()
    }

    isolated deinit { timer?.invalidate() }

    private var host: NSView? { row.window?.contentView }

    /// Each kind's switch under What syncs: its name and what it says under it.
    static func choiceWords(_ kind: SyncChoices.Kind) -> (title: String, detail: String?) {
        switch kind {
        case .spaces:
            (String(localized: "Spaces and pinned tabs", comment: "A switch under Sync with iCloud in Settings › General: whether spaces, profiles, pinned tabs and folders sync."), nil)
        case .favorites:
            (String(localized: "Favorites", comment: "A switch under Sync with iCloud in Settings › General: whether favorites sync."), nil)
        case .settings:
            (String(localized: "Settings", comment: "A switch under Sync with iCloud in Settings › General: whether Zigzag's settings sync."), nil)
        case .openTabs:
            (String(localized: "Open tabs", comment: "A switch under Sync with iCloud in Settings › General: whether each space's open tabs sync."),
             String(localized: "Each space’s open tabs on all your Macs. A tab you close closes everywhere. Needs spaces and pinned tabs.",
                    comment: "Explanation under the Open tabs switch under Sync with iCloud in Settings › General."))
        case .extensions:
            (String(localized: "Extensions", comment: "A switch under Sync with iCloud in Settings › General: whether the list of extensions syncs."),
             String(localized: "Your other Macs offer the extensions you add here. Nothing is added without you.",
                    comment: "Explanation under the Extensions switch under Sync with iCloud in Settings › General."))
        }
    }

    private func switched(_ on: Bool) {
        guard on else { sync.turnOff(); refresh(); return }
        guard let host else { toggle.isOn = false; return }
        let sheet = Self.turnOnSheet(again: sync.hasCopy)
        ConfirmSheet.show(in: host, title: sheet.title, message: sheet.message, confirmTitle: sheet.confirm) { [weak self] confirmed in
            guard let self else { return }
            if confirmed { self.sync.turnOn() } else { self.toggle.isOn = false }
            self.refresh()
        }
    }

    typealias Sheet = (title: String, message: String, confirm: String)

    /// Turning it on: what syncs, what doesn't, and that it merges. A first sync keeps iCloud's version of what's in both;
    /// turned on `again`, the later edit is kept (specs/sync.md).
    static func turnOnSheet(again: Bool) -> Sheet {
        let message = again
            ? String(localized: "Your spaces, profiles, pinned tabs, folders, favorites, live folders and settings sync through your own iCloud. Open tabs and extensions can sync too: turn them on under Sync with iCloud. History, bookmarks, website data and downloads stay on this Mac. Passwords sync separately, through iCloud Keychain. What’s here and what’s in iCloud are put together: where something is in both, the newer edit wins, and nothing is removed without asking. A backup is saved first.",
                     comment: "Message of the sheet shown when Sync with iCloud is turned on again in Settings › General, after it was turned off.")
            : String(localized: "Your spaces, profiles, pinned tabs, folders, favorites, live folders and settings sync through your own iCloud. Open tabs and extensions can sync too: turn them on under Sync with iCloud. History, bookmarks, website data and downloads stay on this Mac. Passwords sync separately, through iCloud Keychain. What’s here and what’s in iCloud are put together: where something is in both, iCloud’s version is kept, and nothing is removed without asking. A backup is saved first.",
                     comment: "Message of the sheet shown when Sync with iCloud is turned on for the first time in Settings › General.")
        return (String(localized: "Sync with iCloud?", comment: "Title of the sheet shown when Sync with iCloud is turned on in Settings › General."), message,
                String(localized: "Continue", comment: "Button of the sheet shown when Sync with iCloud is turned on: turns it on."))
    }

    static var removeSheet: Sheet {
        (String(localized: "Remove your library from iCloud?", comment: "Title of the sheet behind Remove from iCloud… in Settings › General."),
         String(localized: "Your spaces, pinned tabs, favorites and settings are removed from iCloud and stop syncing on all your Macs. Everything on this Mac stays as it is.",
                comment: "Message of the sheet behind Remove from iCloud… in Settings › General."),
         String(localized: "Remove", comment: "Button of the sheet behind Remove from iCloud… in Settings › General: removes the synced library from iCloud."))
    }

    #if DEBUG
    static var sheets: [(name: String, sheet: Sheet)] {
        [("turn on", turnOnSheet(again: false)), ("turn on again", turnOnSheet(again: true)), ("remove", removeSheet), ("remove everywhere", removeEverywhereSheet([.page: 16, .space: 1]))]
    }
    #endif

    private func confirmRemoveEverywhere() {
        guard case .removalsHeld(let counts, _) = sync.status, let host else { return }
        let sheet = Self.removeEverywhereSheet(counts)
        ConfirmSheet.show(in: host, title: sheet.title, message: sheet.message, confirmTitle: sheet.confirm, destructive: true) { [weak self] confirmed in
            guard confirmed, let self else { return }
            self.sync.sendRemovals()
            self.refresh()
        }
    }

    private enum Action { case none, openSettings, remove, bringBack }
    private var current: Action = .none

    private func act() {
        switch current {
        case .openSettings:
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings")!)
        case .remove:
            guard let host else { return }
            let sheet = Self.removeSheet
            ConfirmSheet.show(in: host, title: sheet.title, message: sheet.message, confirmTitle: sheet.confirm, destructive: true) { [weak self] confirmed in
                guard confirmed, let self else { return }
                Task {
                    _ = await self.sync.removeFromICloud()
                    self.refresh()
                }
            }
        case .bringBack:
            sync.bringBackRemovals()
            refresh()
        case .none:
            break
        }
    }

    /// The status line and its button for what sync is doing now. Removals held come first, with what else is going on.
    /// `tooBig`: what stays on this Mac because it's too big for iCloud, said under Last synced. `notYet`: record types
    /// iCloud's schema doesn't have yet, said there too.
    static func describe(_ status: ICloudSync.Status, hasCopy: Bool, now: Date = Date(), tooBig: SyncTooBig = SyncTooBig(),
                         notYet: Set<String> = []) -> (text: String, detail: String, action: String?, second: String?) {
        guard case .removalsHeld(let counts, let other) = status else {
            let shown = describeOne(status, hasCopy: hasCopy, now: now)
            let syncing = switch status { case .synced, .syncing: true; default: false }
            return (shown.text, syncing ? Words.sentences(Words.sentences(shown.detail, describe(tooBig)), describe(notYet: notYet)) : shown.detail, shown.action, nil)
        }
        let held = String(localized: "Removed on this Mac at once: \(SyncKind.list(counts))",
                          comment: "Status under Sync with iCloud in Settings › General, and a toast, when many spaces, pinned tabs or favorites went missing at once at launch or when sync was turned on (an old copy of the library put back, say). The placeholder lists them, like “16 pinned tabs and 1 space”.")
        let explanation = String(localized: "They’re hidden here and stay in iCloud until you choose. Restore brings them back here; Remove Everywhere removes them from iCloud and your other Macs too.",
                                 comment: "Explanation under “Removed on this Mac at once” in Settings › General. Restore and Remove Everywhere are the two buttons beside it. The rest keeps syncing.")
        var besides = ""
        switch other {
        case .notSignedIn, .otherAccount, .restricted, .full, .offline, .notEntitled, .failed: besides = describeOne(other, hasCopy: hasCopy, now: now).text
        default: break
        }
        return (held, Words.sentences(Words.sentences(besides, explanation), describe(tooBig)),
                String(localized: "Restore", comment: "Button beside “Removed on this Mac at once” in Settings › General: brings them back from iCloud."),
                String(localized: "Remove Everywhere", comment: "Button beside “Removed on this Mac at once” in Settings › General: removes them from iCloud and the other Macs too, after asking."))
    }

    /// What stays on this Mac because it's too big for iCloud, or nil when nothing does.
    static func describe(_ tooBig: SyncTooBig) -> String? {
        guard !tooBig.isEmpty else { return nil }
        let settings = tooBig.settings || tooBig.other
        guard !tooBig.kinds.isEmpty else {
            if tooBig.settings {
                return String(localized: "Settings are too big to sync from this Mac. Pins and spaces still sync.",
                              comment: "Under “Last synced” in Settings › General › Sync with iCloud, when this Mac's preferences together are more than an iCloud record holds (styles or icons for thousands of sites, say), so they aren't sent; pinned tabs, spaces, folders and favorites still sync, and other Macs' settings still arrive.")
            }
            return String(localized: "Some of what syncs is too big to send from this Mac. Pins and spaces still sync.",
                          comment: "Under “Last synced” in Settings › General › Sync with iCloud, when a record that isn't one pinned tab or space (the site rules, or the list of what was removed lately) is more than iCloud takes, so it isn't sent; pinned tabs, spaces, folders and favorites still sync.")
        }
        let list = SyncKind.list(tooBig.kinds)
        if settings {
            return String(localized: "Too big for iCloud, so kept on this Mac only: \(list), and some settings. Everything else syncs.",
                          comment: "Under “Last synced” in Settings › General › Sync with iCloud. The placeholder lists pinned tabs or favorites too big for an iCloud record (a very long data: address, say), like “1 pinned tab”; preferences are too big as well.")
        }
        return String(localized: "Too big for iCloud, so kept on this Mac only: \(list). Everything else syncs.",
                      comment: "Under “Last synced” in Settings › General › Sync with iCloud. The placeholder lists pinned tabs or favorites too big for an iCloud record (a very long data: address, say), like “1 pinned tab”.")
    }

    /// What can't sync yet because iCloud's schema doesn't have its record type, or nil when everything can.
    static func describe(notYet types: Set<String>) -> String? {
        guard !types.isEmpty else { return nil }
        switch types {
        case [SyncOpenTabs.type]:
            return String(localized: "Open tabs can’t sync yet. The rest of sync is working.",
                          comment: "Under “Last synced” in Settings › General › Sync with iCloud, when iCloud doesn't take open tabs yet (its records are new to iCloud); they're tried again later on their own, and everything else syncs.")
        case [SyncExtensions.type]:
            return String(localized: "Extensions can’t sync yet. The rest of sync is working.",
                          comment: "Under “Last synced” in Settings › General › Sync with iCloud, when iCloud doesn't take the list of extensions yet (its record is new to iCloud); it's tried again later on its own, and everything else syncs.")
        case [SyncOpenTabs.type, SyncExtensions.type]:
            return String(localized: "Open tabs and extensions can’t sync yet. The rest of sync is working.",
                          comment: "Under “Last synced” in Settings › General › Sync with iCloud, when iCloud doesn't take open tabs and the list of extensions yet (their records are new to iCloud); they're tried again later on their own, and everything else syncs.")
        default:
            return String(localized: "Some of what syncs can’t sync yet. The rest of sync is working.",
                          comment: "Under “Last synced” in Settings › General › Sync with iCloud, when iCloud doesn't take a kind of record yet (new to iCloud); it's tried again later on its own, and everything else syncs.")
        }
    }

    /// Asked before Remove Everywhere: how many of what.
    static func removeEverywhereSheet(_ counts: [SyncKind: Int]) -> Sheet {
        (String(localized: "Remove \(SyncKind.list(counts)) from iCloud and every Mac?",
                comment: "Title of the sheet behind Remove Everywhere in Settings › General. The placeholder lists what was removed on this Mac at once, like “16 pinned tabs and 1 space”."),
         String(localized: "This can’t be undone.", comment: "Message of the sheet behind Remove Everywhere in Settings › General."),
         String(localized: "Remove", comment: "Button of the sheet behind Remove Everywhere in Settings › General: removes them from iCloud and every Mac."))
    }

    private static func describeOne(_ status: ICloudSync.Status, hasCopy: Bool, now: Date) -> (text: String, detail: String, action: String?) {
        let remove = String(localized: "Remove from iCloud…", comment: "Button beside the status of Sync with iCloud in Settings › General: removes the synced library from iCloud, after asking.")
        switch status {
        case .off:
            return hasCopy ? (String(localized: "Not syncing", comment: "Status under Sync with iCloud in Settings › General while it's off and iCloud still has a copy."), "", remove) : ("", "", nil)
        case .syncing:
            return (String(localized: "Syncing…", comment: "Status under Sync with iCloud in Settings › General."), "", remove)
        case .synced(let date):
            let date = date ?? now
            let age = now.timeIntervalSince(date)
            guard age >= 60 else {
                return (String(localized: "Last synced just now", comment: "Status under Sync with iCloud in Settings › General: the last sync was less than a minute ago."), "", remove)
            }
            let when: String
            if age < 24 * 60 * 60 {
                let formatter = RelativeDateTimeFormatter()
                formatter.locale = Words.locale
                formatter.dateTimeStyle = .named
                formatter.unitsStyle = .full
                when = formatter.localizedString(for: date, relativeTo: now)
            } else {
                when = date.formatted(Date.FormatStyle(locale: Words.locale).month(.abbreviated).day().hour().minute())
            }
            return (String(localized: "Last synced \(when)", comment: "Status under Sync with iCloud in Settings › General. The placeholder says when: how long ago, like “2 minutes ago”, or for more than a day, a date and time, like “Nov 24 at 6:53 AM”."), "", remove)
        case .notSignedIn:
            return (String(localized: "Not signed in to iCloud", comment: "Status under Sync with iCloud in Settings › General."), "",
                    String(localized: "Open System Settings", comment: "Button beside “Not signed in to iCloud” in Settings › General: opens Apple Account in System Settings."))
        case .otherAccount:
            return (String(localized: "Signed in to a different iCloud account", comment: "Status under Sync with iCloud in Settings › General: this Mac's iCloud account changed since sync was turned on."),
                    String(localized: "Turn sync off and on again to merge with this account. Nothing on this Mac has changed.", comment: "Explanation under “Signed in to a different iCloud account” in Settings › General."), nil)
        case .restricted:
            return (String(localized: "iCloud isn’t available on this Mac", comment: "Status under Sync with iCloud in Settings › General: iCloud is turned off by a profile or Screen Time."), "", nil)
        case .full:
            return (String(localized: "iCloud is full", comment: "Status under Sync with iCloud in Settings › General: the iCloud storage is used up."),
                    String(localized: "Changes wait on this Mac until there’s room.", comment: "Explanation under “iCloud is full” in Settings › General."), remove)
        case .offline:
            return (String(localized: "Can’t reach iCloud. Zigzag tries again.", comment: "Status under Sync with iCloud in Settings › General: no connection, or iCloud is busy."), "", nil)
        case .removedElsewhere:
            return (String(localized: "Removed from iCloud on another Mac", comment: "Status under Sync with iCloud in Settings › General."),
                    String(localized: "Sync is off. Everything on this Mac stays as it is.", comment: "Explanation under “Removed from iCloud on another Mac” in Settings › General."), nil)
        case .backupFailed:
            return (String(localized: "Couldn’t save a backup first, so sync is still off.", comment: "Status under Sync with iCloud in Settings › General, when turning it on couldn't save the backup it makes first (the disk is full, say)."), "", nil)
        case .notEntitled:
            return (String(localized: "This copy of Zigzag can’t use iCloud", comment: "Status under Sync with iCloud in Settings › General, for a build signed without iCloud."), "", nil)
        case .failed(let message):
            return (String(localized: "iCloud couldn’t sync: \(message)", comment: "Status under Sync with iCloud in Settings › General. The placeholder is iCloud's own explanation."), "", remove)
        case .removalsHeld(_, let other):
            return describeOne(other, hasCopy: hasCopy, now: now)
        }
    }

    func refresh() { show(sync.status, isOn: sync.isOn, hasCopy: sync.hasCopy, tooBig: sync.tooBig, details: sync.details, notYet: Set(sync.missingTypes.keys)) }

    /// Sync details: what's in iCloud by kind as the title, then when it last synced, what waits to be sent and what
    /// couldn't go up, a line each.
    static func describe(_ details: SyncDetails) -> (title: String, detail: String) {
        let title = details.inICloud.isEmpty
            ? String(localized: "Nothing in iCloud yet", comment: "Title of Sync details under Sync with iCloud in Settings › General, before anything has gone up.")
            : String(localized: "In iCloud: \(SyncKind.list(details.inICloud))", comment: "Title of Sync details under Sync with iCloud in Settings › General. The placeholder lists what's in iCloud, like “120 pinned tabs, 4 spaces and 1 profile”.")
        var lines: [String] = []
        if let date = details.lastSynced {
            let when = date.formatted(Date.FormatStyle(locale: Words.locale).month(.abbreviated).day().hour().minute().second())
            lines.append(String(localized: "Last synced \(when)", comment: "Status under Sync with iCloud in Settings › General. The placeholder says when: how long ago, like “2 minutes ago”, or for more than a day, a date and time, like “Nov 24 at 6:53 AM”."))
        }
        lines.append(details.waiting > 0
            ? String(localized: "\(details.waiting) changes waiting to send", comment: "In Sync details under Sync with iCloud in Settings › General: changes made on this Mac that iCloud hasn't confirmed yet.")
            : String(localized: "Nothing waiting to send", comment: "In Sync details under Sync with iCloud in Settings › General: every change made on this Mac is in iCloud."))
        if details.refused > 0 {
            lines.append(String(localized: "iCloud refused \(details.refused) changes. Zigzag sends them again later.",
                                comment: "In Sync details under Sync with iCloud in Settings › General: iCloud wouldn't take some changes (an error on its side); they stay on this Mac and go up again with the next sync."))
        }
        // What's too big for iCloud is said once, on the line above.
        return (title, lines.joined(separator: "\n"))
    }

    /// The rows for a status: the switch, the line under it and its button.
    func show(_ status: ICloudSync.Status, isOn: Bool, hasCopy: Bool, tooBig: SyncTooBig = SyncTooBig(), details: SyncDetails = SyncDetails(),
              notYet: Set<String> = []) {
        let shown = Self.describe(status, hasCopy: hasCopy, tooBig: tooBig, notYet: notYet)
        toggle.isOn = isOn
        let choicesWere = choiceRows.map(\.isAvailable)
        for row in choiceRows { row.isAvailable = isOn }
        for (kind, toggle) in choiceToggles { toggle.isOn = sync.choice(kind) }
        choiceToggles[.openTabs]?.isEnabled = sync.choice(.spaces)
        if choicesWere != choiceRows.map(\.isAvailable) { onLayout?() }
        let was = (statusRow.isAvailable, statusRow.titleText, statusRow.detailText, action.isHidden, secondAction.isHidden)
        let detailsWere = (detailsRow.isAvailable, detailsRow.titleText, detailsRow.detailText)
        disclosure.isHidden = !isOn
        detailsRow.isAvailable = isOn && detailsOpen
        if detailsRow.isAvailable {
            let described = Self.describe(details)
            detailsRow.titleText = described.title
            detailsRow.detailText = described.detail
        }
        statusRow.isAvailable = !shown.text.isEmpty
        statusRow.titleText = shown.text
        statusRow.detailText = shown.detail
        action.isHidden = shown.action == nil
        if let title = shown.action { action.title = title }
        secondAction.isHidden = shown.second == nil
        if let title = shown.second { secondAction.title = title }
        let held = if case .removalsHeld = status { true } else { false }
        current = shown.action == nil ? .none : status == .notSignedIn ? .openSettings : held ? .bringBack : .remove
        if was != (statusRow.isAvailable, statusRow.titleText, statusRow.detailText, action.isHidden, secondAction.isHidden)
            || detailsWere != (detailsRow.isAvailable, detailsRow.titleText, detailsRow.detailText) { onLayout?() }
    }

    #if DEBUG
    /// Sync details opened, for the pictures.
    func openDetails() {
        detailsOpen = true
        disclosure.isOpen = true
    }

    /// Every status the line can show, for the layout tests and pictures.
    static let everyStatus: [(name: String, status: ICloudSync.Status, isOn: Bool, hasCopy: Bool)] = [
        ("off", .off, false, false), ("off with a copy", .off, false, true), ("syncing", .syncing, true, true),
        ("just synced", .synced(Date()), true, true), ("last synced", .synced(Date().addingTimeInterval(-120)), true, true),
        ("last synced days ago", .synced(Date().addingTimeInterval(-3 * 86400)), true, true),
        ("not signed in", .notSignedIn, true, true), ("other account", .otherAccount, true, true), ("restricted", .restricted, true, true),
        ("full", .full, true, true), ("offline", .offline, true, true), ("removed elsewhere", .removedElsewhere, false, false),
        ("not entitled", .notEntitled, true, false), ("backup failed", .backupFailed, false, false), ("failed", .failed("The request timed out."), true, true),
        ("removals held", .removalsHeld([.page: 16, .space: 1], .synced(Date())), true, true),
        ("removals held, offline", .removalsHeld([.page: 16, .folder: 2], .offline), true, true),
    ]

    /// What's too big for iCloud, as the line can say it, for the layout tests and pictures.
    static let everyTooBig: [(name: String, tooBig: SyncTooBig)] = [
        ("settings too big", SyncTooBig(settings: true)), ("rules too big", SyncTooBig(other: true)), ("pins too big", SyncTooBig(kinds: [.page: 1])),
        ("pins and settings too big", SyncTooBig(settings: true, kinds: [.page: 2, .favorite: 1])),
    ]

    /// What can't sync yet, as the line can say it, for the layout tests and pictures.
    static let everyNotYet: [(name: String, types: Set<String>)] = [
        ("open tabs not yet", [SyncOpenTabs.type]), ("extensions not yet", [SyncExtensions.type]),
        ("both not yet", [SyncOpenTabs.type, SyncExtensions.type]), ("other not yet", ["Later"]),
    ]
    #endif
}
