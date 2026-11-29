import AppKit

/// Only tabs you give them (#607): giving a tab from its sidebar menu or the command bar, and taking it back.
extension BrowserWindowController {
    /// The first give says once what it means; after that a tab is given at once.
    static let explainedGivingKey = "ExplainedGivingTabsToAIApps"

    /// Offered while AI apps may use only tabs you give them, on a website in a window that isn't private.
    func mayGiveToAIApps(_ tab: Tab) -> Bool {
        AIAppsSetting.isGivenOnly && !AgentControl.shared.isGiven(tab.id) && AgentControl.canGive(tab, isPrivate: tabManager.isPrivate)
    }

    func giveToAIApps(_ tab: Tab) {
        guard mayGiveToAIApps(tab) else { return }
        guard UserDefaults.standard.bool(forKey: Self.explainedGivingKey) else {
            ConfirmSheet.show(in: root.overlay, title: GivenTabsWords.firstTitle, message: GivenTabsWords.firstMessage,
                              confirmTitle: GivenTabsWords.giveButton) { [weak self] confirmed in
                guard confirmed, let self else { return }
                UserDefaults.standard.set(true, forKey: Self.explainedGivingKey)
                AgentControl.shared.give(tab, isPrivate: self.tabManager.isPrivate)
            }
            return
        }
        AgentControl.shared.give(tab, isPrivate: tabManager.isPrivate)
    }
}

enum GivenTabsWords {
    /// AI apps' own glyph, as on their space's key and the menu bar item.
    static var symbol: String { Headless.spaceSymbol }

    static var give: String {
        String(localized: "Give to AI Apps", comment: "Item in a tab's context menu in the sidebar, while AI apps may use only tabs you give them: lets AI apps you connected use this tab.")
    }
    static var takeBack: String {
        String(localized: "Take Back from AI Apps", comment: "Item in a tab's context menu in the sidebar, for a tab you gave to AI apps: the tab is yours alone again.")
    }
    static var giveCommand: String {
        String(localized: "Give This Tab to AI Apps", comment: "A command in the command bar, while AI apps may use only tabs you give them: lets AI apps use the tab you're on.")
    }
    static var takeBackCommand: String {
        String(localized: "Take This Tab Back from AI Apps", comment: "A command in the command bar, for the tab you're on when you gave it to AI apps.")
    }
    static var takeBackAllCommand: String {
        String(localized: "Take Back All Tabs from AI Apps", comment: "A command in the command bar: every tab you gave to AI apps, and every tab they opened, is yours alone again.")
    }
    static var firstTitle: String {
        String(localized: "Give this tab to AI apps?", comment: "Title of the sheet shown the first time you give a tab to AI apps.")
    }
    static var firstMessage: String {
        String(localized: "Apps you connected can read and use this tab, and take it to other sites. It stays signed in as you, so on any site it goes to, the app can do what you can. Your other tabs stay out of their reach.",
               comment: "Message of the sheet shown the first time you give a tab to AI apps.")
    }
    static var giveButton: String {
        String(localized: "Give Tab", comment: "Button of the sheet shown the first time you give a tab to AI apps.")
    }
    /// VoiceOver's name for the glyph on a given tab's row, and what clicking it does.
    static var glyphLabel: String {
        String(localized: "Given to AI apps, Take Back", comment: "VoiceOver label of the small glyph on the sidebar row of a tab you gave to AI apps. Clicking it takes the tab back.")
    }
}
