import Foundation

/// Settings › Automation › AI apps can use (#607): all your tabs, only tabs you give them, or their own window in the
/// background. Kept as `RunsAIAppsInBackground` (the background choice, which `--headless` reads) and `AIAppsCanUse`
/// (which of the other two).
nonisolated enum AIAppsUse: String, CaseIterable, Sendable {
    case allTabs = "all"
    case givenTabs = "given"
    case ownWindow = "background"

    static let key = "AIAppsCanUse"
    static let backgroundKey = "RunsAIAppsInBackground"
    static let accessKey = "AllowsAIApps"

    /// The choice as kept. Someone who had AI apps on before keeps what they had: the background switch on is their
    /// own window, off is all your tabs. Someone who never turned AI apps on starts on the tabs they give.
    static func read(_ defaults: UserDefaults = .standard) -> AIAppsUse {
        if defaults.bool(forKey: backgroundKey) { return .ownWindow }
        if let raw = defaults.string(forKey: key), let use = AIAppsUse(rawValue: raw), use != .ownWindow { return use }
        return defaults.object(forKey: accessKey) == nil ? .givenTabs : .allTabs
    }

    static func write(_ use: AIAppsUse, to defaults: UserDefaults = .standard) {
        defaults.set(use == .ownWindow, forKey: backgroundKey)
        if use != .ownWindow { defaults.set(use.rawValue, forKey: key) }
    }

    /// Before AI apps are turned on for the first time: the choice they start on is written down, so turning them on
    /// doesn't change it to all your tabs.
    static func settleBeforeFirstTurnOn(_ defaults: UserDefaults = .standard) {
        guard defaults.object(forKey: accessKey) == nil, defaults.string(forKey: key) == nil, !defaults.bool(forKey: backgroundKey) else { return }
        defaults.set(givenTabs.rawValue, forKey: key)
    }

    /// The choice now, read from anywhere (the server's queue lists tools by it).
    static var current: AIAppsUse { read() }

    var title: String {
        switch self {
        case .allTabs: String(localized: "All Your Tabs", comment: "A choice for “AI apps can use” in Settings › Automation: AI apps can use every tab of your windows but private ones.")
        case .givenTabs: String(localized: "Only Tabs You Give Them", comment: "A choice for “AI apps can use” in Settings › Automation: AI apps see only tabs you give them from the tab's menu, and the tabs they open.")
        case .ownWindow: String(localized: "Their Own Window, in the Background", comment: "A choice for “AI apps can use” in Settings › Automation: AI apps get a hidden window of their own, on the AI Apps profile, and can't see your windows.")
        }
    }

    var detail: String {
        switch self {
        case .allTabs: String(localized: "They can list and use every tab in your windows. Never private windows.", comment: "Explanation under “AI apps can use” in Settings › Automation, with All Your Tabs chosen.")
        case .givenTabs: String(localized: "Give a tab from its menu in the sidebar. They see only tabs you gave them and tabs they opened, and you take one back with a click.", comment: "Explanation under “AI apps can use” in Settings › Automation, with Only tabs you give them chosen.")
        case .ownWindow: String(localized: "They get a hidden window of their own, on the AI Apps profile, and can’t see your windows or tabs. With this on, opening Zigzag with --headless runs it for them alone.", comment: "Explanation under “AI apps can use” in Settings › Automation, with Their own window chosen. --headless is how Zigzag is opened from Terminal for it: not translated.")
        }
    }
}

/// The choice, and what changing it does: their window opens or closes, and tabs given end with the choice.
@MainActor
enum AIAppsSetting {
    static let changed = Signal<Void>()

    static var use: AIAppsUse {
        get { AIAppsUse.read() }
        set {
            let before = use
            AIAppsUse.write(newValue)
            guard newValue != before else { return }
            // Nothing an app had goes on under the new choice: tabs it was using or was given are let go, and a sign-in
            // asked for in the background is answered Don't Allow.
            AgentControl.shared.reset()
            if before == .ownWindow { SignInRequests.shared.declineAll() }
            // Each choice lists its own tools.
            MCPService.endSessions()
            Headless.refresh()
            changed.send()
        }
    }

    /// Only tabs you give them, with AI apps on.
    static var isGivenOnly: Bool { MCPService.isOn && use == .givenTabs }
}
