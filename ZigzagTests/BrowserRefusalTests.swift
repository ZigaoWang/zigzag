import Foundation
import Testing
@testable import Zigzag

/// A refusal Zigzag offers a way out of, read from the page's own words (#721). The samples are the pages measured when
/// the rule was chosen: five sites that refused Safari 18.6, and the phrases most likely to catch it wrongly.
@Suite struct BrowserRefusalTests {
    private let slack = "We're very sorry, but your browser is not supported! Please upgrade to a supported browser, or try one of our apps."

    @Test func aSiteSayingTheBrowserIsOldIsAnswered() {
        #expect(BrowserRefusal.isAboutTheBrowser(status: 403, text: slack))
        #expect(BrowserRefusal.isAboutTheBrowser(status: 403, text: "Unsupported browser. Please use a newer one."))
        #expect(BrowserRefusal.isAboutTheBrowser(status: 403, text: "Your browser is outdated, please update it."))
        #expect(BrowserRefusal.isAboutTheBrowser(status: 403, text: "This browser is no longer supported."))
    }

    /// The four refusals that weren't about the browser, as measured: bot checks and ad-block walls.
    @Test func aRefusalAboutSomethingElseIsLeftAlone() {
        #expect(!BrowserRefusal.isAboutTheBrowser(status: 403, text: "Just a moment... Checking your browser before accessing stackoverflow.com. This process is automatic."))
        #expect(!BrowserRefusal.isAboutTheBrowser(status: 403, text: "nytimes.com Please enable JS and disable any ad blocker"))
        #expect(!BrowserRefusal.isAboutTheBrowser(status: 403, text: "Security check - indeed.com"))
        #expect(!BrowserRefusal.isAboutTheBrowser(status: 403, text: "Just a moment..."))
    }

    /// The words on their own are not enough: "support" and "date" are ordinary on pages that aren't about a browser.
    @Test func theWordsAloneAreNotEnough() {
        #expect(!BrowserRefusal.isAboutTheBrowser(status: 404, text: "Page not found. Support | Careers | Contact | Updated 12 March 2024"))
        #expect(!BrowserRefusal.isAboutTheBrowser(status: 403, text: "Invalid request. Please validate the date of birth and try again."))
        // Said without the word "browser", so the rule stays quiet: a card that shouldn't be there costs a click, a wrong
        // card on every bot check costs the feature.
        #expect(!BrowserRefusal.isAboutTheBrowser(status: 403, text: "This site no longer supports your version, please update."))
    }

    /// Only a refusal counts, and only the range a server uses for one.
    @Test func onlyARefusalCounts() {
        #expect(!BrowserRefusal.isAboutTheBrowser(status: 200, text: slack))
        #expect(!BrowserRefusal.isAboutTheBrowser(status: 500, text: slack))
        #expect(BrowserRefusal.isAboutTheBrowser(status: 418, text: slack))
    }
}
