# Site Controls

## The first page
- Site Controls on a web page → top down: the site's name, its connection on a row under it, the page's actions, This Site, the lines into its other pages, then your extensions.
  Test: SitePanelLayoutTests.theFirstPageReadsTopDown
- This Site → Zoom, Ad blocking, Cookie banners, Dark page, Keep cookies and Always translate where they apply, then Compatibility mode last while it's on for the site.
  Test: SitePanelRowsTests.everydaySwitchesFirstAndTheRestOnMore
- ⌘+, ⌘− or ⌘0 with the panel open → its Zoom row says the new zoom, and + and − go on from there.
  Test: SitePanelLayoutTests.theZoomRowFollowsThePage
- Zoom in a Mini showing part of a page → sizes that part, as ⌘+, ⌘− and ⌘0 do there; the site's own zoom stays as it is.
  Test: MiniFromPageTests.theZoomRowSizesPartOfAPage
- Esc while typing a zoom → drops the number and leaves the panel open.
  Test: ZoomStepperTests.escDropsATypedPercentage
- Switch tabs while cookies are being cleared → only the original page reloads, if it is still there.
  Test: SiteControlTests.clearingCookiesReloadsThePageThatAskedEvenAfterSwitchingTabs
- Close a tab while clearing one site's data → the tab stays closed.
  Test: SiteControlTests.clearingOneSiteDoesNotReopenAClosedTab
- The panel closes → the page has the keyboard again, unless you put it somewhere else since.
  Test: SitePanelLayoutTests.closingGivesThePageTheKeyboard
- Cookie banners turned off on a site Zigzag already said no to → the line under it says to clear the site's cookies to be asked again, since the site remembers the answer; turned on again, it says Rejected on this site as before.
  Test: CookieBannersTests.turnedOffAfterANoTheRowSaysHowToBeAskedAgain
- A permission the site asked for → its row on the Permissions page, and the Permissions line's summary counts it.
  Test: SitePanelLayoutTests.anAskedPermissionIsOnThePermissionsPage
- JavaScript or Extensions turned off on the Permissions page → its line on the first page counts it at once, and the extensions' tiles dim.
  Test: SitePanelLayoutTests.theJavaScriptChoiceIsInThePermissionsLine
  Test: SiteExtensionTilesTests.aTileFollowsItsExtension
- The page goes on to another on the same site with the panel open → Copy Link and Share take the one that's there now.
  Test: SitePanelLayoutTests.theLinkIsThePagesOwnNow
- Opened by a finger → its rows 44 points tall; opened by the mouse, as before.
  Test: SitePanelLayoutTests.aFingerGetsTallRows
- Secure connection on an https page WebKit showed without a certificate (a service worker's, as on Discourse sites like linux.do) → still opens the certificate, asked of the site once while the panel is open; if it can't be had, the page says so.
  Test: CertificateTrustTests.siteControlsAskTheSiteForACertificateWebKitDidntReport
- The certificate page while it's checking, or with no certificate to be had → its message alone, with no empty line under it; opened with a finger, the chain's rows are as tall as the panel's others.
  Test: CertificateDetailsTests.theCertificatePageHasNoEmptyLine
- View › Site Controls… or the command bar's Site Controls… on a web page → the panel opens for the page in front, as from the button by its address; off on a page that isn't on the web.
  Test: MenuShortcutsTests.siteControlsOpensFromTheMenuAndTheCommandBar
- The same with the sidebar folded to its icons, where no address shows → the panel opens in the page's corner beside the column, on either side.
  Test: MenuShortcutsTests.siteControlsOpensBesideTheFoldedSidebar

## More for This Site
- Keep tabs awake, User agent, Keep full screen in the window, Apps on this Mac, Open in and Compatibility mode while it's off → on More for This Site, a page of the panel with a way back, its line on the first page whenever one of them applies.
  Test: SitePanelLayoutTests.theRareChoicesAreOnTheirOwnPage
- A switch or choice there → kept for the site at once, as on the first page.
  Test: SitePanelLayoutTests.eachControlOnMoreStillWorks

## Extensions
- Your extensions in Site Controls → pinned ones first, then those that work on this site, then the rest, by name in each.
  Test: SiteExtensionsTests.pinnedAndWorkingOnesComeFirst
- Pinned extensions the address bar has no spot for → before the other pinned ones, the last to fall out of the bar first.
  Test: SiteExtensionsTests.pinsOutOfTheBarComeFirst
- An extension turned off, or excluded on this site, from its tile's menu → its tile goes or dims while the panel is open.
  Test: SiteExtensionTilesTests.aTileFollowsItsExtension
- A new tab in a private window where no extension is allowed → Get Extensions and Manage Extensions, as in any window.
  Test: SiteExtensionTilesTests.aPrivateNewTabsPanelIsNeverEmpty
