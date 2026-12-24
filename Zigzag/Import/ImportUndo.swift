import AppKit

/// What an import has written so far, kept so a stopped import can take it back ("Undo It").
///
/// Each store is recorded as it is written, never as one picture taken when import began: the browser stays
/// usable while an import runs, so a bookmark or a password changed meanwhile must not be mistaken for the
/// import's and thrown away with it. What changed since is left as it is, and the report says so.
@MainActor
final class ImportUndo {
    /// What "Undo It" took back, and what it had to leave.
    struct Report {
        /// Lists of what came back out, like "214 passwords" or "3 spaces".
        var takenBack: [String] = []
        /// Notes on what couldn't, for the person to see.
        var stayed: [String] = []
        /// Pinned pages, favorites and bookmarks, said as one number.
        fileprivate var bookmarks = 0
        var tookAnythingBack: Bool { !takenBack.isEmpty }
    }

    private struct LibraryWrite {
        let before: Library.Contents
        let after: Library.Contents
    }

    private struct BookmarkItemWrite {
        let id: UUID
        let item: BookmarkItem
        let parent: UUID
    }

    private struct BookmarkWrite {
        let profile: UUID
        let pages: [BookmarkItemWrite]
        let folders: [BookmarkItemWrite]
    }

    private struct HistoryWrite {
        let profile: UUID
        let visits: [ImportedVisit]
    }

    private struct PasswordUpdate {
        let before: Credential
        let was: SecretString
        let after: Credential
        let now: SecretString
    }

    private var libraries: [LibraryWrite] = []
    private var bookmarks: [BookmarkWrite] = []
    private var history: [HistoryWrite] = []
    private var passwordsAdded: [Credential] = []
    private var passwordsUpdated: [PasswordUpdate] = []
    /// Updates whose old password couldn't be read, so they can't be put back.
    private var passwordsUnread = 0
    private var signIns: [(profile: UUID, cookies: [SignInImporter.Cookie])] = []
    private var extensions: [(profile: UUID, id: String)] = []
    /// Each tab the import opened, with the page it opened on.
    private var addedTabs: [UUID: URL?] = [:]
    private var addedProfiles: Set<UUID> = []
    private var settingsCame = false
    /// What Autofill remembered before the import, put back if its passwords are.
    private let importedDefaults: (on: Any?, at: Any?)
    /// Where passwords were written; tests hand in a vault of their own.
    private let store: PasswordStore

    init(passwords: PasswordStore = .shared) {
        store = passwords
        importedDefaults = (UserDefaults.standard.object(forKey: Autofill.importedKey),
                            UserDefaults.standard.object(forKey: Autofill.importedAtKey))
    }

    // MARK: Marks

    /// The state before a write, to be handed back to `record(since:)` once it has run.
    struct Marks {
        fileprivate let library: Library.Contents
        fileprivate let tabs: Set<UUID>
        fileprivate let profiles: Set<UUID>
    }

    func mark() -> Marks {
        Marks(library: Library.shared.contents, tabs: Self.openTabIDs(), profiles: Set(Library.shared.profiles.map(\.id)))
    }

    /// Records what the write since `mark` added to the library, the tabs it opened and the profiles it made.
    func record(since mark: Marks?) {
        guard let mark else { return }
        let after = Library.shared.contents
        if !Self.sameLibrary(mark.library, after) { libraries.append(LibraryWrite(before: mark.library, after: after)) }
        for controller in WindowManager.shared.controllers {
            for tab in controller.tabManager.allTabs where !mark.tabs.contains(tab.id) { addedTabs[tab.id] = tab.url }
        }
        addedProfiles.formUnion(Set(Library.shared.profiles.map(\.id)).subtracting(mark.profiles))
    }

    /// Records the exact pages and folders an import added to `profile`'s bookmarks, as they were created and where
    /// they were put, so Undo It can take back only those still unchanged.
    func recordBookmarks(profile: UUID, added: BookmarkExchange.Added) {
        let tree = BookmarkStore.shared.tree(profile)
        func writes(_ ids: [UUID]) -> [BookmarkItemWrite] {
            ids.compactMap { id in
                guard let item = tree[id], let parent = tree.parent(of: id) else { return nil }
                return BookmarkItemWrite(id: id, item: item, parent: parent)
            }
        }
        let pages = writes(added.pages), folders = writes(added.folders)
        guard !pages.isEmpty || !folders.isEmpty else { return }
        bookmarks.append(BookmarkWrite(profile: profile, pages: pages, folders: folders))
    }

    func record(history visits: [ImportedVisit], in profile: UUID) {
        guard !visits.isEmpty else { return }
        history.append(HistoryWrite(profile: profile, visits: visits))
    }

    func record(passwordAdded credential: Credential) {
        passwordsAdded.append(credential)
    }

    /// `before`: the login as it was, `was`: its password then, `after`: what the import wrote.
    func record(passwordUpdated before: Credential, was: SecretString, after: Credential, now: SecretString) {
        passwordsUpdated.append(PasswordUpdate(before: before, was: was, after: after, now: now))
    }

    func record(passwordUnread number: Int) {
        passwordsUnread += number
    }

    func record(signIns cookies: [SignInImporter.Cookie], in profile: UUID) {
        guard !cookies.isEmpty else { return }
        signIns.append((profile, cookies))
    }

    func record(extensions ids: [String], in profile: UUID) {
        extensions.append(contentsOf: ids.map { (profile, $0) })
    }

    /// A Zigzag backup carried settings, which aren't kept to be put back.
    func record(settingsCame: Bool) { if settingsCame { self.settingsCame = true } }

    // MARK: Undoing

    /// Takes back what was written, newest first, and says what had to stay.
    func undo() async -> Report {
        var report = Report()
        // Tabs first, so pages opened by the import don't outlive the spaces they were opened in.
        takeBackTabs(&report)
        if !extensions.isEmpty { await takeBackExtensions(&report) }
        if !signIns.isEmpty { await takeBackSignIns(&report) }
        if !passwordsAdded.isEmpty || !passwordsUpdated.isEmpty || passwordsUnread > 0 { await takeBackPasswords(&report) }
        if !bookmarks.isEmpty { takeBackBookmarks(&report) }
        if !libraries.isEmpty { takeBackLibrary(&report) }
        // After what's done at once: a long history takes a while, and Zigzag can be used or quit meanwhile.
        if !history.isEmpty { await takeBackHistory(&report) }
        if !addedProfiles.isEmpty { await takeBackProfiles(&report) }
        if report.bookmarks > 0 {
            report.takenBack.append(String(localized: "\(report.bookmarks) bookmarks",
                                           comment: "Item in a list of what a browser holds or what came over, in the Import window."))
        }

        if settingsCame {
            report.stayed.append(String(localized: "The backup’s settings stay as they are.",
                                        comment: "Import window after Undo It on a stopped backup restore: its settings aren't put back."))
        }
        return report
    }

    private func takeBackTabs(_ report: inout Report) {
        var closed = 0
        for controller in WindowManager.shared.controllers {
            // A tab gone somewhere else since is the person's now: it stays.
            let tabs = controller.tabManager.allTabs.filter { tab in addedTabs[tab.id].map { $0 == tab.url } ?? false }
            if !tabs.isEmpty { closed += controller.tabManager.close(tabs).count }
        }
        if closed > 0 {
            report.takenBack.append(String(localized: "\(closed) open tabs",
                                           comment: "Item in the list of what a stopped import took back, in the Import window: open tabs."))
        }
    }

    private func takeBackExtensions(_ report: inout Report) async {
        var removed = 0, left = 0
        for (profileID, id) in extensions.reversed() {
            guard let profile = Profiles.shared.listed(profileID), profile.installs.installedIDs.contains(id) else { continue }
            ExtensionStore.uninstall(id, from: profile)
            if profile.installs.installedIDs.contains(id) { left += 1 } else { removed += 1 }
        }
        if removed > 0 {
            report.takenBack.append(String(localized: "\(removed) extensions",
                                           comment: "Item in the list of what a stopped import took back, in the Import window: extensions."))
        }
        if left > 0 {
            report.stayed.append(String(localized: "An extension added by the import stays.",
                                        comment: "Import window after Undo It on a stopped import: an extension it added couldn't be removed."))
        }
    }

    private func takeBackSignIns(_ report: inout Report) async {
        var removed = 0
        var sites: Set<String> = []
        for (profileID, cookies) in signIns.reversed() {
            guard let profile = Profiles.shared.listed(profileID) else { continue }
            let back = await SignInImporter.takeBack(cookies, from: profile.store.httpCookieStore)
            removed += back.cookies
            sites.formUnion(back.sites)
        }
        if removed > 0 {
            report.takenBack.append(String(localized: "\(sites.count) sites with sign-ins",
                                           comment: "Item in the list of what a stopped import took back, in the Import window: sites whose sign-ins came over."))
        }
        if removed < signIns.reduce(0, { $0 + $1.cookies.count }) {
            report.stayed.append(String(localized: "Some sign-ins changed while the import ran, so they stayed.",
                                        comment: "Import window after Undo It on a stopped import: some of the sites' sign-ins couldn't be taken back."))
        }
    }

    private func takeBackPasswords(_ report: inout Report) async {
        var restored = 0, skipped = passwordsUnread
        if let all = try? await store.all() {
            for credential in passwordsAdded {
                guard let current = all.first(where: { $0.id == credential.id }), current == credential else {
                    skipped += 1
                    continue
                }
                if (try? await store.delete(credential.id)) != nil { restored += 1 } else { skipped += 1 }
            }
            for update in passwordsUpdated {
                guard let current = all.first(where: { $0.id == update.after.id }), current == update.after,
                      let saved = try? await store.password(for: update.after.id), saved.matches(update.now) else {
                    skipped += 1
                    continue
                }
                if (try? await store.replaceImported(update.before, password: update.was)) != nil { restored += 1 } else { skipped += 1 }
            }
        } else {
            skipped += passwordsAdded.count + passwordsUpdated.count
        }
        if restored > 0 {
            await store.announceChanges()
            // The import turned Autofill on to offer what it brought; what was there before it is back.
            if let on = importedDefaults.on { UserDefaults.standard.set(on, forKey: Autofill.importedKey) } else { UserDefaults.standard.removeObject(forKey: Autofill.importedKey) }
            if let at = importedDefaults.at { UserDefaults.standard.set(at, forKey: Autofill.importedAtKey) } else { UserDefaults.standard.removeObject(forKey: Autofill.importedAtKey) }
            report.takenBack.append(String(localized: "\(restored) passwords",
                                           comment: "Item in a list of what a browser holds or what came over, in the Import window."))
        }
        if skipped > 0 {
            report.stayed.append(String(localized: "Some passwords changed while the import ran, so they stayed.",
                                        comment: "Import window after Undo It on a stopped import: some of the passwords it brought couldn't be taken back."))
        }
    }

    private func takeBackHistory(_ report: inout Report) async {
        var restored = 0, skipped = 0
        for write in history.reversed() {
            guard let profile = Profiles.shared.listed(write.profile) else { skipped += write.visits.count; continue }
            let back = await profile.history.undoImport(write.visits)
            restored += back.restored
            skipped += back.skipped
        }
        if restored > 0 {
            report.takenBack.append(String(localized: "\(restored) pages of history",
                                           comment: "Item in the list of what a stopped import took back, in the Import window: pages of history."))
        }
        if skipped > 0 {
            report.stayed.append(String(localized: "Some history was visited again while the import ran, so it stayed.",
                                        comment: "Import window after Undo It on a stopped import: some pages it brought couldn't be taken back."))
        }
    }

    private func takeBackBookmarks(_ report: inout Report) {
        let store = BookmarkStore.shared
        var restored = 0, skipped = 0
        for write in bookmarks.reversed() {
            var tree = store.tree(write.profile)
            let before = tree
            // Pages first; then folders deepest-first, since a folder can be removed only once empty.
            for record in write.pages {
                guard let current = tree[record.id], Self.sameBookmark(current, record.item),
                      tree.parent(of: record.id) == record.parent else {
                    skipped += 1
                    continue
                }
                tree.remove([record.id])
                restored += 1
            }
            for record in write.folders.reversed() {
                guard let current = tree[record.id], Self.sameBookmark(current, record.item),
                      tree.parent(of: record.id) == record.parent else {
                    skipped += 1
                    continue
                }
                // Something else was put in this folder since (a later bookmark or an edited one): keep it whole.
                guard (current.children ?? []).isEmpty else {
                    skipped += 1
                    continue
                }
                tree.remove([record.id])
            }
            if tree != before { store.set(tree, for: write.profile) }
        }
        report.bookmarks += restored
        if skipped > 0 {
            report.stayed.append(String(localized: "Some bookmarks changed while the import ran, so they stayed.",
                                        comment: "Import window after Undo It on a stopped import: some bookmarks it brought couldn't be taken back."))
        }
    }

    /// Whether a bookmark is still as the import created it. A folder's children aren't part of this: they come and go
    /// as pages are taken back or new ones are added.
    private static func sameBookmark(_ current: BookmarkItem, _ created: BookmarkItem) -> Bool {
        current.id == created.id && current.title == created.title && current.url == created.url
            && current.added == created.added && current.isFolder == created.isFolder
    }

    private func takeBackLibrary(_ report: inout Report) {
        var spaces = 0, books = 0, skipped = false
        for write in libraries.reversed() {
            let back = Self.takeBack(write.before, after: write.after)
            spaces += back.spaces
            books += back.bookmarks
            skipped = skipped || back.skipped
        }
        if spaces > 0 {
            report.takenBack.append(String(localized: "\(spaces) spaces",
                                           comment: "Item in the list of what came over, in the Import window."))
        }
        report.bookmarks += books
        if skipped {
            report.stayed.append(String(localized: "Some spaces changed while the import ran, so they stayed.",
                                        comment: "Import window after Undo It on a stopped import: some spaces it brought couldn't be taken back."))
        }
    }

    /// Profiles an import made for Arc's own, once nothing it brought is left in them.
    private func takeBackProfiles(_ report: inout Report) async {
        await withCheckedContinuation { done in BookmarkStore.shared.whenLoaded { done.resume() } }
        for id in addedProfiles {
            guard Library.shared.spaces(in: id).isEmpty, Library.shared.favorites(in: id).isEmpty, BookmarkStore.shared.tree(id).count == 0 else { continue }
            guard Profiles.shared.listed(id) != nil else { continue }
            // Bookmarks still in it aren't the import's, and they'd be deleted with it.
            let removed = BookmarkStore.shared.tree(id).count == 0 ? await Profiles.shared.remove(id) : false
            if !removed {
                report.stayed.append(String(localized: "A profile made for the import stays.",
                                            comment: "Import window after Undo It on a stopped import: a profile the import made couldn't be removed."))
            }
        }
    }

    // MARK: The library

    /// Puts `current` back to what `before` had, for the parts this write touched: spaces and favorites it added
    /// go, spaces it changed get their old look, and a first space it replaced comes back. A part changed since is
    /// left as it is, so nothing of the person's own goes with the import's.
    private static func takeBack(_ before: Library.Contents, after: Library.Contents) -> (spaces: Int, bookmarks: Int, skipped: Bool) {
        var current = Library.shared.contents
        var spaces = 0, books = 0, skipped = false
        let old = Dictionary(before.spaces.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let afterIDs = Set(after.spaces.map(\.id))

        for space in after.spaces where old[space.id] == nil {
            guard let i = current.spaces.firstIndex(where: { $0.id == space.id }) else { continue }
            guard current.spaces[i] == space else { skipped = true; continue }
            books += space.bookmarks.count
            current.spaces.remove(at: i)
            spaces += 1
        }
        for space in after.spaces {
            guard let was = old[space.id], was != space,
                  let i = current.spaces.firstIndex(where: { $0.id == space.id }) else { continue }
            guard current.spaces[i] == space else { skipped = true; continue }
            let had = Set(was.bookmarks.map(\.id))
            books += space.bookmarks.filter { !had.contains($0.id) }.count
            current.spaces[i] = was
        }
        // A fresh install's one empty space gives way to the import's; stopping takes it back.
        for (index, space) in before.spaces.enumerated() where !afterIDs.contains(space.id) && !current.spaces.contains(where: { $0.id == space.id }) {
            current.spaces.insert(space, at: min(index, current.spaces.count))
        }

        let oldFavorites = Set(before.favorites.map(\.id))
        for favorite in after.favorites where !oldFavorites.contains(favorite.id) {
            guard let i = current.favorites.firstIndex(where: { $0.id == favorite.id }) else { continue }
            guard current.favorites[i] == favorite else { skipped = true; continue }
            current.favorites.remove(at: i)
            books += 1
        }
        let oldSplits = Set(before.favoriteSplits.map { Set($0.ids) })
        for split in after.favoriteSplits where !oldSplits.contains(Set(split.ids)) {
            current.favoriteSplits.removeAll { Set($0.ids) == Set(split.ids) }
        }
        let oldRoutes = Set(before.siteRoutes.map(\.id))
        for route in after.siteRoutes where !oldRoutes.contains(route.id) {
            current.siteRoutes.removeAll { $0.id == route.id }
        }

        if current.spaces != Library.shared.spaces || current.favorites != Library.shared.favorites
            || current.favoriteSplits.map(\.ids) != Library.shared.favoriteSplits.map(\.ids) || current.siteRoutes != Library.shared.siteRoutes {
            Library.shared.replaceContents(current)
        }
        return (spaces, books, skipped)
    }

    private static func sameLibrary(_ a: Library.Contents, _ b: Library.Contents) -> Bool {
        a.spaces == b.spaces && a.favorites == b.favorites
            && a.favoriteSplits.map(\.ids) == b.favoriteSplits.map(\.ids) && a.siteRoutes == b.siteRoutes
    }

    // MARK: Helpers

    private static func openTabIDs() -> Set<UUID> {
        Set(WindowManager.shared.controllers.flatMap { $0.tabManager.allTabs.map(\.id) })
    }
}
