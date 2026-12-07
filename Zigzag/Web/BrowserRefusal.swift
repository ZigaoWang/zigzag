import Foundation

/// A page that turned Zigzag away because its user agent is old, said in Zigzag's own words with the way out (#721).
///
/// A 403 alone doesn't mean the browser: of fifteen sites tried, five refused Safari 18.6 and four of those were bot
/// checks or ad-block walls ("Just a moment…", "Please enable JS"). What separates them is the page saying so, which is
/// why the rule is `browser` AND one of `support` or `date`. `browser` anchors it — it is rare on a page that isn't
/// about the browser — and `support` catches "not supported", `date` catches "outdated" and "update".
enum BrowserRefusal {
    /// The refusal Zigzag answers for: a 4xx main frame whose words say the browser is too old.
    nonisolated static func isAboutTheBrowser(status: Int, text: String) -> Bool {
        guard (400...499).contains(status) else { return false }
        let said = text.lowercased()
        guard said.contains("browser") else { return false }
        return said.contains("support") || said.contains("date")
    }
}
