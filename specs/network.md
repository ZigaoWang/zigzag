# Network

## Proxies
- No extension setting a proxy → pages go by the Mac's proxy settings, as in Safari: the HTTP, HTTPS or SOCKS proxy, around it for the bypass list, and by a PAC file.
  Test: ProxyFailureTests.theMacsKindOfSettingsRouteAsInSafari
- A page that fails through a proxy on this Mac (Clash and the like) → its error page names the proxy's address and says to check the address and that the proxy app is running; a connection the proxy cut is never called offline or a typo.
  Test: ProxyCheckTests.theErrorPageNamesTheProxy
- A server, or something on the way, that hangs up without an answer, no proxy in between → the error page says the connection dropped, never that you're offline; for a server on this Mac, to check that it's running. If the Mac did go offline, the page loads again once it's back.
  Test: ErrorPageTests.aDroppedConnectionIsNotCalledOffline
- An address on the Mac's bypass list, a simple host name, or one a PAC file decides → never blamed on a proxy.
  Test: ProxyCheckTests.theBypassListIsntBlamed
- A page that fails through an extension's proxy → its error page names the extension and the proxy's address; an address the extension sends around its proxy isn't blamed on it.
  Test: ProxyFailureTests.aFailingExtensionProxyIsNamed
- An extension that set a proxy Zigzag can't use (auto-detection) → a page that fails says the extension's proxy isn't in use and pages go by the Mac's settings, until the extension sets one Zigzag can use, clears it, or is turned off.
  Test: ProxyFailureTests.aProxyZigzagCantUseIsNamed
- An extension's proxy that asks for a name and password its extension didn't give → Zigzag asks in a sheet, as Chrome does, and the page loads through the proxy; with no window, it's left to the system.
  Test: ProxyFailureTests.aProxyThatWantsAPasswordIsAskedFor
  Test: ProxyFailureTests.aProxySignInWithNoWindowIsLeftToTheSystem
- A proxy that asks for a name and password it isn't given → the page says so and where the Mac keeps them, never a blank page.
  Test: ProxyCheckTests.aProxySignInIsSaidPlainly
- Help › Report a Problem → says which of the Mac's proxies are on and at which port on this Mac, and any extension's proxy; a proxy elsewhere is only "elsewhere".
  Test: ProxyCheckTests.theReportSaysWhichProxiesAreOn
- A profile's Proxy in Settings › Network → System unless you change it, so the lines above hold as they are. With Direct or Manual, where they say pages go by the Mac's settings, they go by the profile's setting.
  Test: ProfileProxyTests.systemLeavesTheStoresProxiesEmpty
- The profile shown in Settings › Network is deleted → the rows show the profile that's shown instead, and a change there is that profile's.
  Test: SettingsPageTests.aDeletedProfilesProxyRowsGoToTheProfileShown
- Proxy or Secure DNS changed in another window's Settings → an open Settings › Network shows it at once, and a change made there keeps it. What's being typed there stays.
  Test: SettingsPageTests.aProxyChangedInAnotherWindowShowsHereAtOnce
- Direct → pages connect without a proxy, even one the Mac's settings name.
  Test: ProfileProxyTests.switchingToDirectDoesNotRetryThroughThePreviousProxy
  Check system settings on a disposable Mac with a logging HTTP and HTTPS proxy. Verify System reaches it before and after Direct, and Direct sends it no requests when a destination cannot be reached.
- Manual → pages go through the HTTP, HTTPS or SOCKS5 server entered, signing in with the username and password kept in this Mac's Keychain. A host or port Zigzag can't use is marked and not kept; until there's a server, pages go by the Mac's settings.
  Test: ProfileProxyTests.manualHTTPAndSOCKS5CarryPages
  Test: ProfileProxyTests.theSignInComesFromTheKeychainTestVault
  Test: ProfileProxyTests.hostsAndPortsAreChecked
  Test: SettingsPageTests.theNetworkPaneShowsTheProxyRows
- An address on Manual's bypass list → goes around the proxy, by the Mac's settings, and its error page doesn't blame the proxy.
  Test: ProfileProxyTests.bypassedAddressesGoAroundTheProxy
- A range on it, like 192.168.0.0/16 or 10.* → the field is marked and the line under it names what isn't used; the rest of the list works.
  Test: SettingsPageTests.aRangeOnTheBypassListIsNamedAsNotUsed
- Another profile chosen while you type in a field → what you typed is kept for the profile you typed it for.
  Test: SettingsPageTests.whatsBeingTypedIsKeptForItsOwnProfile
- An extension that sets a proxy → in control over the profile's own setting, as in Chrome, and Settings › Network names the extension. Once it's turned off, removed or clears its setting, the profile's setting applies again.
  Test: ProfileProxyTests.anExtensionsProxyWinsOverTheProfiles
- Zigzag's own fetches for a page (site icons, dark pages, certificate details, installed sites' icons, extensions' requests and sockets) → go the way the profile's pages go.
  Test: ProfileProxyTests.zigzagsOwnFetchesFollowTheSetting
- With Direct, Secure DNS or a proxy script on, the Mac changes network → a connection left with no network for 2 seconds ends, and the page connects again on the new one.
  Test: ProxyTunnelTests.aConnectionWithoutANetworkEnds
- A PDF Zigzag fetches again for a page → goes the way the page's store goes: an extension's proxy, Manual, or Direct and Secure DNS; with no proxy set it's unchanged.
  Test: ProfileProxyTests.aPDFRefetchGoesThroughTheProfilesProxy
  Test: ProfileProxyTests.anExtensionsProxyCarriesAPDFRefetch
  Test: ProfileProxyTests.anExtensionsProxyNeverCarriesAPrivatePDFRefetch
- Zigzag's own fetches that only know the profile (suggestions, live folders, notification pictures, site search descriptions, extension installs, icons with no page) → take the profile's Manual proxy as they take its Secure DNS.
  Test: ProfileProxyTests.aProfilesOwnFetchesTakeItsManualProxy
- With Direct, those fetches and private search suggestions use the same direct tunnel as the profile’s pages, even with Secure DNS off. An extension’s proxy in control takes precedence instead (below), and for private suggestions only while the extension is allowed in private windows.
  Test: ProfileProxyTests.directAlsoAppliesToFetchesWithoutAPage
  Test: ProfileProxyTests.privateSuggestionsStayDirectWhenAnExtensionControlsOtherWindows
- A live folder, or an extension's update check, in a profile nothing has opened since launch → goes by that profile's proxy or Secure DNS from the first fetch.
  Test: ProfileProxyTests.aLiveFolderTakesItsProfilesProxyBeforeAnythingOpensThere
- Those fetches while an extension's proxy is in control of the profile → go through the extension's proxy, ahead of Secure DNS and Manual, so they don't leave by the Mac's own address while its pages go through the proxy. Once the extension is turned off, removed or clears its setting, they go back to the profile's setting.
  Test: ProfileProxyTests.anExtensionsProxyCarriesAProfilesOwnFetches
  Test: ProfileProxyTests.fetchesGoBackToTheProfilesSettingWhenTheExtensionIsOff
- A private window → follows the extension's proxy while one is in control, its scope is `regular`, and the extension is allowed in private windows; otherwise it uses the profile's own setting. A `regular_only` setting never reaches it.
  Test: ProfileProxyTests.privateWindowsUseTheirProfilesSetting
  Test: ProfileProxyTests.privateWindowsInheritAnExtensionsProxyWhileAllowed
  Test: ProfileProxyTests.restoredProxyRespectsItsSavedScope
  Test: ProfileProxyTests.aPrivateStoreFollowsOnlyItsCurrentProfilesProxy
  Test: ProfileProxyTests.privateProxyQueriesOnlyDescribeAnInheritedSetting
- An older proxy file without a saved scope → only regular windows use it until the extension sets the proxy again.
  Test: ProxyRulesTests.onlyAnExplicitSavedRegularScopeCanReachPrivateWindows
- A private window's search suggestions → follow its route: an allowed extension's proxy with `regular` scope, otherwise the profile's own setting.
  Test: ProfileProxyTests.aPrivateWindowsSuggestionsNeverTakeAnExtensionsProxy
  Test: ProfileProxyTests.privateWindowsInheritAnExtensionsProxyWhileAllowed
- A private window's search suggestions → take the profile's Secure DNS tunnel while it's in use, as its pages do, even while an extension's proxy is in control of the normal window and isn't allowed in private windows; Manual first, then Secure DNS.
  Test: ProfileProxyTests.aPrivateWindowsSuggestionsTakeSecureDNSNeverAnExtensionsProxy
- The setting → kept on this Mac and in use from launch, before any page loads.
  Test: ProfileProxyTests.theSettingSurvivesARelaunch
- A page that fails through the Manual proxy → its error page says the proxy set in Settings › Network and its address.
  Test: ProxyCheckTests.theManualProxyIsNamed
- Help › Report a Problem → also says which mode is on: the first profile's, and any other profile's that isn't System, never its name, a server elsewhere or the sign-in.
  Test: ProfileProxyTests.theReportSaysWhichModeIsOn

## Secure DNS
- A profile's Secure DNS in Settings › Network → Off unless you change it, so everything above holds as it is: pages and Zigzag's own fetches look names up by the Mac's settings.
  Test: ProfileProxyTests.offLeavesPagesAsTheyWere
- Cloudflare, Google, Quad9 or Custom, with Proxy on Direct, or on System with no proxy in the Mac's settings → pages go through Zigzag's direct tunnel, which looks each name up only through that DNS over HTTPS server, encrypted. A name it can't look up fails the page; it never falls back to plain DNS. This Mac's own names, .local names and addresses aren't sent to it.
  Test: ProfileProxyTests.secureDNSAsksOnlyItsResolverAndFailsClosed
  Test: ProfileProxyTests.secureDNSCarriesThePagesOnSystemAndDirect
- The Secure DNS server can't be reached or won't answer → a name still being looked up after a moment fails within a few seconds, not at the 30 second timeout, and never by plain DNS. The server is checked once for all of a page's connections, so they fail together, and WebKit's tries again at the same site fail at once. A lookup the server is answering, and a site that's slow to connect once its name is known, keep the normal timeout.
  Test: ProfileProxyTests.anUnreachableResolverFailsInSeconds
  Test: ProfileProxyTests.aResolverThatCanBeReachedKeepsTheNormalTimeout
- A page that fails that way → its error page says the profile's Secure DNS server can't be reached and points to Settings › Network, naming it: Cloudflare, Google, Quad9, or a custom server's host alone, never its whole address. Help › Report a Problem doesn't name it.
  Test: ProxyFailureTests.anUnreachableSecureDNSServerIsNamed
- The Mac's own encrypted DNS (a DNS profile, or iCloud Private Relay) → used in place of the server chosen, as macOS gives it precedence.
- Custom → takes an https address with a host; one Zigzag can't use is marked and not kept, and until there's one, Secure DNS is off.
  Test: ProfileProxyTests.customAddressesAreChecked
  Test: SettingsPageTests.theNetworkPaneShowsSecureDNS
- A proxy that looks names up itself (the Mac's on System, Manual's server, or an extension's) → Secure DNS doesn't apply and nothing is tunneled for it, and Settings › Network says so. When the Mac's proxy settings change, System checks again.
  Test: ProfileProxyTests.aProxyThatLooksNamesUpTakesOver
- Zigzag's own fetches for the profile (search suggestions, a private window's too, site icons, dark pages, certificate details, PDFs, live folders, site search descriptions, notification pictures, extension installs, update checks and requests) → go through the same tunnel while Secure DNS is in use. Icons fetched with no page take the first profile's; an extension's update check takes that of the first profile that has it.
  Test: ProfileProxyTests.zigzagsOwnFetchesTakeSecureDNS
- An icon, a style sheet for dark pages or a notification's picture while Secure DNS is in use, for a tab that has closed since too → its name and its page's are never looked up by the Mac's DNS to check where they lead. The tunnel checks the address it connects to instead, before anything is sent: only a public one, or, for a page on the Mac's network, its own site's icons there. With no answer there's no icon.
  Test: ProfileProxyTests.whatAPageNamesIsNeverLookedUpPlainly
  Test: ProfileProxyTests.aClosedTabsIconIsNeverLookedUpPlainly
  Test: ProfileProxyTests.whatAPageNamesIsOpenedOnlyAtAPublicAddress
  Test: ProfileProxyTests.onlyAnIntranetPagesOwnSiteIsOpenedOnItsNetwork
- Fetches that aren't any profile's (the update feed, ad-filter and scriptlet lists, the icons shown while setting up), download rules' services and devices on the local network → by the Mac's settings.
- The setting → kept on this Mac and in use from launch, before any page loads.
  Test: ProfileProxyTests.theSecureDNSSettingSurvivesARelaunch
- Help › Report a Problem → says the Secure DNS mode of the first profile, and of any other profile where it isn't off, and when a proxy keeps it from applying; never a custom address or a profile's name.
  Test: ProfileProxyTests.theReportSaysTheSecureDNSModeNeverTheAddress
- Known gaps → WebRTC looks up its STUN and TURN servers outside any proxy, by the Mac's DNS. DNS prefetching for a page's links may still use the Mac's DNS on some macOS versions. There's no HTTP/3 while pages go through the tunnel, as with any proxy.

## Site icons
- A page's site icon → fetched by Zigzag only over http or https to a public address, by what its name resolves to, so an icon link can't make Zigzag reach this Mac or a device on the page's network; a redirect is checked the same way, and behind a fake-IP proxy the icon still comes through the proxy.
  Test: FaviconSourceTests.aPageOnTheWebGetsNoIconFromThisMacOrItsNetwork
  Test: FaviconSourceTests.aRedirectIsCheckedAsTheIconItself
  Test: FaviconSourceTests.anIconNameOnlyTheProxyCanAnswerIsFetchedThroughIt
- A page whose name resolves to this Mac's network (an intranet's jira.company.com at 10.x) → its own site's icons come from there too; another site's, this Mac's, or any on the network for a page on the web or behind a fake-IP proxy are still refused.
  Test: FaviconSourceTests.anIntranetPageGetsItsOwnSitesIconsFromItsNetwork

## Transport security
- A page's loads and the fetches Zigzag makes for a page or the person (icons, PDFs, live folders, extensions, suggestions) → App Transport Security as a browser meets it: web views may load plain http (`NSAllowsArbitraryLoadsInWebContent`), and services on this Mac or its network work (`NSAllowsLocalNetworking`).
- Zigzag's own services, the update feed and its ad-filter and scriptlet lists → https only; a plain http address is refused in code.
  Test: ServiceTransportTests.zigzagsOwnServicesAreHTTPSOnly
- Ad-filter and scriptlet downloads, and the icons fetched while setting up → sent with the user agent a page here sends, never the app's name.
  Test: AdFiltersTests.listDownloadsSendThePageUserAgent
- An ad-filter list that can't be downloaded, as when Zigzag first opens with no network → asked for again after a while, longer each time, and as soon as the network is back.
  Test: AdFiltersTests.listsThatDidntComeAreAskedForAgain
- Until it comes → the lists that are here run: Zigzag's own always, uBlock Origin's only with its unbreak list among them.
  Test: AdFiltersTests.aMissingListLeavesTheOthersRunning
- Quit after newer lists came and before they were ready to use → the next launch has the last ones until the newer are.
  Test: AdFiltersTests.theLastListsBuiltServeUntilTheNewOnesAre
