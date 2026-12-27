import Foundation

/// AppleScript names individual tabs. The sidebar can move a whole row or tree with one of them,
/// so check the entire selection before letting TabManager change anything (#1077).
@MainActor
enum ScriptTabGroups {
    nonisolated enum Failure: Error, Equatable {
        case missingTab, missingGroup, differentSpace, unsupportedTab, emptySelection, invalidName
    }

    static func create(_ tabs: [Tab], name: String, in manager: TabManager) throws(Failure) -> UUID {
        try check(tabs, in: manager)
        let title = try groupName(name)
        guard let id = manager.makeGroup(with: tabs, name: title) else { throw .missingTab }
        return id
    }

    static func setGroup(of tab: Tab, to id: UUID?, in manager: TabManager) throws(Failure) {
        try check([tab], in: manager)
        if let id, try space(of: id, in: manager) != tab.spaceID { throw .differentSpace }
        manager.setGroup(of: tab, to: id)
    }

    static func rename(_ id: UUID, to name: String, in manager: TabManager) throws(Failure) {
        _ = try space(of: id, in: manager)
        manager.renameGroup(id, to: try groupName(name))
    }

    private static func groupName(_ name: String) throws(Failure) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .invalidName }
        return trimmed
    }

    private static func visible(_ tab: Tab, in manager: TabManager) -> Bool {
        guard !manager.isInvalidated, manager.mayShowSpace(tab.spaceID), !tab.isPrivate, !tab.isClosed,
              manager.tab(with: tab.id) === tab else { return false }
        return !manager.store.isShared || (manager.host as? BrowserWindowController)?.holds(tab) == true
    }

    private static func space(of id: UUID, in manager: TabManager) throws(Failure) -> UUID {
        guard manager.group(id) != nil,
              let member = manager.tabs(inGroup: id).first(where: { visible($0, in: manager) }) else { throw .missingGroup }
        return member.spaceID
    }

    private static func check(_ tabs: [Tab], in manager: TabManager) throws(Failure) {
        guard let space = tabs.first?.spaceID else { throw .emptySelection }
        for tab in tabs {
            guard visible(tab, in: manager) else { throw .missingTab }
            guard tab.spaceID == space else { throw .differentSpace }
            guard tab.bookmarkID == nil, !tab.isFavorite, tab.parentID == nil else { throw .unsupportedTab }
        }
        let picked = Set(tabs.map(\.id))
        guard !manager.tabs(in: space).contains(where: { $0.parentID.map(picked.contains) == true }),
              !manager.splits.contains(where: { !picked.isDisjoint(with: $0.ids) }) else { throw .unsupportedTab }
    }
}
