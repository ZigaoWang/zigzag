# Site Controls

## The first page
- Site Controls on a web page → top down: the site's name, its connection on a row under it, the page's actions, This Site, the lines into its other pages, then your extensions.
  Test: SitePanelLayoutTests.theFirstPageReadsTopDown
- This Site → Zoom, Ad blocking, Cookie banners, Dark page, Keep cookies and Always translate where they apply, then Compatibility mode last while it's on for the site.
  Test: SitePanelRowsTests.everydaySwitchesFirstAndTheRestOnMore
- A permission row → shows once the site has asked this session or has an answer kept; camera, microphone, location, notifications and screen sharing offer Ask, For One Day, Allow and Block. Host rows cover site and embedded temporary grants: an active one-day grant shows dropdown `For One Day` with the single localized status `Allowed until …` (earliest expiry across the site/embed temporary set), a public `Revoke One-Day Grant` action, and the summary/choice counts it allowed. Choosing For One Day explicitly replaces a kept Allow or Block with a one-day grant; Revoke, Ask, Forget or Reset removes every site and embedded temporary key for that permission, preserving each key's own expiry when For One Day is re-selected. Expiry/revoke signals `temporaryEnded` once per removed key whose exact key has no permanent answer remaining.
  Test: SitePanelLayoutTests.anAskedPermissionIsOnThePermissionsPage
  Test: SitePanelLayoutTests.aOneDayGrantShowsExpiryAndRevokesToAsk
  Test: SitePanelLayoutTests.aEmbeddedTempGrantShowsInHostRowAndRevokes
  Test: SiteControlsPermissionTests.aExplicitOneDayRowReplacesAKeptBlockWhilePromptRefuses
  Test: SitePermissionsPolicyTests.aEmbeddedTempGrantShowsInHostRowAndRevokes
- A private-window permission row → offers Ask, Allow and Block only; an active profile one-day grant follows into the private window as effective Allow with the single localized status `Allowed until …` (never Ask while allowed), with no `For One Day` option, no `Revoke One-Day Grant` action, and read-only while that temp is active: the dropdown is disabled and debug selection for ask/allow/block/oneday/revoke does not change the display, which stays Allow + expiry; private rows cannot write or revoke a one-day grant.
  Test: SiteControlsPermissionTests.aPrivateWindowOffersNoOneDayChoice
  Test: SiteControlsPermissionTests.aPrivateWindowCannotWriteTemp
  Test: SitePanelLayoutTests.aPrivateWindowRowFollowsProfileTempUntilExpiry
- A one-day grant that lapses → the row returns to Ask (or the kept answer) only when `noteAsked`/another kept choice exists, otherwise a temp-only row goes; open Site Controls and Settings rows refresh on expiry and revoke (Settings row changed there stays Ask until Settings closes). A removed embedded-only temporary grant clears only that embedded frame's page-only answer without cutting host or embedded active use; per-key `temporaryEnded` signals check only that exact key's permanent answer.
  Test: SiteControlsPermissionTests.aOneDayChoiceIsKeptAndExpiresToAsk
  Test: SitePanelLayoutTests.aOneDayGrantExpiryRemovesRowWhenNotAsked
  Test: SitePanelLayoutTests.aOneDayGrantExpiryRefreshesOpenPanelToAskWhenAsked
  Test: SettingsSitePermissionsTests.aOneDayGrantExpiryRemovesSiteFromOpenSettings
  Test: SettingsSitePermissionsTests.aOneDayGrantExpiryRefreshesOpenSettingsRowWhenAnotherChoiceExists
  Test: SettingsSitePermissionsTests.aOneDayGrantExpiryRefreshesChangedRowToAsk
- Opened by a finger → its rows 44 points tall; opened by the mouse, as before.
  Test: SitePanelLayoutTests.aFingerGetsTallRows
- Secure connection on an https page WebKit showed without a certificate (a service worker's, as on Discourse sites like linux.do) → still opens the certificate, asked of the site once while the panel is open; if it can't be had, the page says so.
  Test: CertificateTrustTests.siteControlsAskTheSiteForACertificateWebKitDidntReport
- View › Site Controls… or the command bar's Site Controls… on a web page → the panel opens for the page in front, as from the button by its address; off on a page that isn't on the web.
  Test: MenuShortcutsTests.siteControlsOpensFromTheMenuAndTheCommandBar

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
