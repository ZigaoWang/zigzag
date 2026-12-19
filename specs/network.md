# Network

## Proxies
- No extension setting a proxy → pages go by the Mac's proxy settings, as in Safari: the HTTP, HTTPS or SOCKS proxy, around it for the bypass list, and by a PAC file.
  Test: ProxyFailureTests.theMacsKindOfSettingsRouteAsInSafari
- A page that fails through a proxy on this Mac (Clash and the like) → its error page names the proxy's address and says to check the address and that the proxy app is running; a connection the proxy cut is never called offline or a typo.
  Test: ProxyCheckTests.theErrorPageNamesTheProxy
- An address on the Mac's bypass list, a simple host name, or one a PAC file decides → never blamed on a proxy.
  Test: ProxyCheckTests.theBypassListIsntBlamed
- A page that fails through an extension's proxy → its error page names the extension and the proxy's address; an address the extension sends around its proxy isn't blamed on it.
  Test: ProxyFailureTests.aFailingExtensionProxyIsNamed
- An extension that set a proxy Zigzag can't use (a PAC script) → a page that fails says the extension's proxy isn't in use and pages go by the Mac's settings, until the extension sets one Zigzag can use, clears it, or is turned off.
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
- Direct → pages connect without a proxy, even one the Mac's settings name.
  Test: ProfileProxyTests.directSetsNoProxyAndIgnoresTheMacs
- Manual → pages go through the HTTP, HTTPS or SOCKS5 server entered, signing in with the username and password kept in this Mac's Keychain. A host or port Zigzag can't use is marked and not kept; until there's a server, pages go by the Mac's settings.
  Test: ProfileProxyTests.manualHTTPAndSOCKS5CarryPages
  Test: ProfileProxyTests.theSignInComesFromTheKeychainTestVault
  Test: ProfileProxyTests.hostsAndPortsAreChecked
  Test: SettingsPageTests.theNetworkPaneShowsTheProxyRows
- An address on Manual's bypass list → goes around the proxy, by the Mac's settings, and its error page doesn't blame the proxy.
  Test: ProfileProxyTests.bypassedAddressesGoAroundTheProxy
- An extension that sets a proxy → in control over the profile's own setting, as in Chrome, and Settings › Network names the extension. Once it's turned off, removed or clears its setting, the profile's setting applies again.
  Test: ProfileProxyTests.anExtensionsProxyWinsOverTheProfiles
- Zigzag's own fetches for a page (site icons, dark pages, certificate details, installed sites' icons, extensions' requests and sockets) → go the way the profile's pages go.
  Test: ProfileProxyTests.zigzagsOwnFetchesFollowTheSetting
- A private window → uses the setting of the profile of the space it shows; never an extension's proxy.
  Test: ProfileProxyTests.privateWindowsUseTheirProfilesSetting
- The setting → kept on this Mac and in use from launch, before any page loads.
  Test: ProfileProxyTests.theSettingSurvivesARelaunch
- A page that fails through the Manual proxy → its error page says the proxy set in Settings › Network and its address.
  Test: ProxyCheckTests.theManualProxyIsNamed
- Help › Report a Problem → also says which mode is on: the first profile's, and any other profile's that isn't System, never its name, a server elsewhere or the sign-in.
  Test: ProfileProxyTests.theReportSaysWhichModeIsOn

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
