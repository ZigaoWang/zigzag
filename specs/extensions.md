# Extensions

## Installing
- Remove an extension → asks first; only one that came from the Chrome Web Store says it can be added again from there.
  Test: LocalizationTests.removingAnExtensionNamesTheStoreItCameFrom
- A Chrome Web Store listing → its button reads Add to Zigzag, or Remove from Zigzag once it's in, in any language.
  Test: WebStoreButtonTests.theButtonSaysZigzagsOwnWordsByWhichButtonItIs
- Add to Zigzag there → Zigzag downloads it, shows its review sheet and installs it, and the store hears it was added.
  Test: WebStoreButtonTests.addingAnswersAsChromeDoesAndTellsTheStore
- The store's own message once an extension is removed → says Zigzag where it said Chrome, and the extension keeps its name, with Chrome in it too.
  Test: WebStoreButtonTests.theRemovalMessageKeepsTheExtensionsName
- Only the store's own page, in the tab itself → can add or remove; a frame or another site gets no answer.
  Test: WebStoreButtonTests.onlyTheStoresOwnPageIsHeard
- The store in a private window → gets no answer and can't install.
  Test: WebStoreButtonTests.privateWindowsGetNoAnswer
- A Firefox Add-ons listing → Add to Firefox reads Add to Zigzag; themes and other buttons keep their words.
  Test: AddonsStoreButtonTests.theInstallButtonSaysZigzagAndNothingElseChanges
- An add-on added from Firefox Add-ons → the window says Added and its name, as from the Chrome Web Store.
  Test: AddonsStoreButtonTests.anAddOnThatsInIsSaidInItsWindow
- Get Extensions → Chrome Web Store, Firefox Add-ons, then Safari Extensions, Apple's list of Mac Safari extensions on apps.apple.com.
  Test: AddonsStoreButtonTests.getExtensionsOffersBothStoresAndApplesSafariList
- Safari Extensions → opens in the storefront of the Mac's region, or the US one when the region isn't a country.
  Test: AddonsStoreButtonTests.applesSafariListOpensInTheMacsStorefront
- Click Add to Zigzag there → it counts only as a real click on that store's page, for the store's own file.
  Test: AddonsMozillaPageTests.theClickIsReadFromThePageItWasMadeOn
- The file that click starts → installs only if it's the current file the store names and matches the hash it publishes; another file is a plain download.
  Test: AddonsMozillaPageTests.anAMOPackageMustMatchTheHashTheStorePublishes
- That click → skips the download question and goes straight to the install sheet; a kept download Block for the site still stops it.
  Test: AddonsMozillaPageTests.aCheckedClickAsksOnlyInTheInstallSheet
- Install from File… in Settings › Extensions → takes a .xpi file, a .crx file or a folder with a manifest.json.
  Test: FirefoxInstallTests.installingAnXPIRecordsItsKindGeckoIDAndOpaqueID
- A .crx file → installs under the ID its developer's key gives it, as in Chrome, when that key's signature covers the file; the Chrome Web Store's signature isn't needed.
  Test: CRXPackageTests.aFileIsCheckedByItsDevelopersKeyAlone
  Test: CRXFileInstallTests.aCRXFileInstallsUnderItsKeysIDAndIsntUpdatedFromTheStore
- A .crx's sheet → says it isn't from the Chrome Web Store (or, signed by the store, that Zigzag won't update it from there) above the usual permission list; Add is never the default, Return does nothing, Escape cancels.
  Test: CRXFileInstallTests.aCRXFileInstallsUnderItsKeysIDAndIsntUpdatedFromTheStore
- A picked .xpi's sheet → says it's a Firefox extension and nothing about the Chrome Web Store; Add isn't the default there either.
  Test: CRXFileInstallTests.aFileInstallStaysOnThisMacForSync
- A damaged or changed .crx, an old CRX2 one, or a file that isn't a package → not installed, and a notice says which.
  Test: CRXFileInstallTests.aBrokenOrTamperedCRXFileIsRefusedAndSaysWhy
- A .xpi or .crx file over 512 MB → not installed, and never read in whole.
  Test: FirefoxInstallTests.aPackageFileTooLargeIsRefusedUnread
- A package entry whose stated size isn't its real one → not installed; only what it really unpacks to is ever held, never the size it claims.
  Test: ExtensionSecurityTests.anEntryWhoseSizeLiesIsRefusedWithoutReservingIt
- A .crx of an extension already installed → its sheet says it replaces the installed version (2.0 → 1.0); once added, it is the file's, and installing from the store again makes it the store's.
  Test: CRXFileInstallTests.anOlderFileOverAStoreInstallSaysSoAndLeavesTheStore
- A .crx or .xpi dropped on Settings › Extensions, or a .crx opened with Zigzag from Finder → the same sheet as Install from File….
  Test: CRXFileInstallTests.aCRXOpenedWithZigzagGoesToItsInstallSheet
- A .xpi that asks for the proxy permission → its sheet and its row in Settings say Firefox's proxy API won't work in Zigzag.
  Test: FirefoxLimitTests.aFirefoxProxyExtensionSaysItsProxyWontWork

## Addresses
- A Chrome extension added now (Chrome Web Store, .crx file or folder) → its pages are at chrome-extension://<id>/, as in Chrome, under the same ID Chrome gives it, so a site that allows that extension to frame it can recognize its origin (#668).
  Test: ExtensionOriginTests.aNewChromeExtensionIsAtChromesAddressAndOneFromBeforeKeepsWebKits
  Test: ExtensionOriginTests.aSiteThatAllowsOnlyChromesExtensionLoadsInItsPagesAtChromesAddress
- A side panel embeds a site that permits the extension to frame it → the panel and the frame can exchange messages with exact target origins while the frame is inert. Both receive the expected source window and origin.
  Test: ExtensionOriginTests.sidePanelExchangesMessagesWithAnInertFrameAtExactOrigins
- An extension added before #668 → keeps its webkit-extension://<id>/ address, and an update keeps it there, with everything it stored.
  Test: ExtensionOriginTests.anUpdateKeepsTheAddressAndWhatWasStoredAndAReinstallStartsAtChromesAddress
- Removed and added again → it's at chrome-extension://<id>/, and what it kept in extension storage is gone, as a reinstall in Chrome starts afresh. One still in another profile keeps its address in every profile.
  Test: ExtensionOriginTests.anUpdateKeepsTheAddressAndWhatWasStoredAndAReinstallStartsAtChromesAddress
- Removed from a profile → what its pages kept there (localStorage, IndexedDB) goes with its extension storage, at either address, as in Chrome, so adding it again starts empty.
  Test: ExtensionOriginTests.removingAnExtensionRemovesWhatItsPagesStored
- An update, or turning it off and on → keeps what its pages kept; removing it from one profile leaves another profile's copy and what that copy kept.
  Test: ExtensionOriginTests.anUpdateTurningOffOrAnotherProfileKeepsWhatItsPagesStored
- Firefox add-ons and Safari extensions → stay at webkit-extension://<id>/.
  Test: ExtensionOriginTests.firefoxAddOnsStayAtWebKitsAddress
- A folder whose manifest has a "key" → takes the ID Chrome gives that key; a folder loaded before by its path, or a key another extension here already has, keeps its path's ID.
  Test: ExtensionOriginTests.aFolderWithAKeyTakesChromesIDUnlessLoadedBefore
- At either address → its pages, background messaging (sender.url, sender.origin), getURL, content scripts and popups work the same, with the same powers.
  Test: ExtensionOriginTests.pagesMessagingAndContentScriptsWorkAtEitherAddress
  Test: ExtensionOriginTests.everyCheckTakesEitherAddress
- A site → frames only the resources an extension lists in web_accessible_resources for it, at either address, and can't take a tab to its pages.
  Test: ExtensionOriginTests.aSiteFramesOnlyWebAccessibleResourcesAtEitherAddress
- A Chrome extension at webkit-extension://<id>/ fetching an https site it has no access to → the request says Origin chrome-extension://<id>, as in Chrome, so a server that allows only Chrome's copy (Raindrop.io's API) answers it and its popup isn't left blank; Firefox add-ons and Safari extensions keep WebKit's own fetch.
  Test: ExtensionCORSTests.onlyAChromeExtensionAtWebKitsAddressIsSentFromChromes
  Test: ExtensionCORSTests.aSiteAllowingOnlyChromesAddressAnswersTheExtension
- That request → held to the site's CORS answer as in Chrome: a preflight first where the Fetch standard asks for one, and nothing sent if it's refused; cookies only with credentials: 'include', only secure ones not kept to their site by SameSite, and only if the answer allows that exact origin with credentials; the page reads only safelisted and exposed headers; anything else is a failed fetch.
  Test: ExtensionCORSTests.onlyAnAnswerAllowingTheOriginIsRead
  Test: ExtensionCORSTests.aPreflightGoesFirstOnlyWhereTheStandardAsks
  Test: ExtensionCORSTests.aPageReadsOnlySafelistedAndExposedHeaders
  Test: ExtensionCORSTests.onlyCrossSiteCookiesGoWithIt

## Settings › Extensions
- Each extension → a box headed by its name, version and switch, with Apps on This Mac, Site access and Allow in private windows inside; folded when more than three are installed.
  Test: SettingsFoldingTests.eachExtensionIsABoxWithItsSettingsInside
- From Apps on This Mac → an app's Safari web extensions (.appex, Safari's web-extension point only) are offered beside its Chrome ones, each row saying which browser and which app, and the Safari one's sheet says Safari-only parts may not work.
  Test: AppBundledExtensionsTests.oneAppOffersItsSafariAndChromeExtensionsSeparately
  Test: AppBundledExtensionsTests.everyOfferNamesItsBrowserAndItsApp
- A Safari web extension from an app → read inside its .appex where it is, never copied, so the app's signature and updates stay its own; a bundle declaring Safari's older native point isn't offered.
  Test: AppBundledExtensionsTests.anAppexIsRecordedWhereItIs
  Test: AppBundledExtensionsTests.refusesANativeSafariExtensionEvenWithAManifest

## Updates
- Extensions from the Chrome Web Store → checked once a day, however long Zigzag stays open; with no connection, or with an extension's popup or side panel open, again an hour later; ones from a .xpi, a .crx or a folder aren't, and a .crx one says From a file in Settings › Extensions.
  Test: FirefoxInstallTests.onlyTheStoresOwnPackagesAreAskedForUpdates
  Test: CRXFileInstallTests.aCRXFileInstallsUnderItsKeysIDAndIsntUpdatedFromTheStore
  Test: CRXPackageTests.aCheckThatReachedNothingIsTriedAgainInAnHour
- Check for Updates in Settings › Extensions → checks now and says what happened.
  Test: CRXPackageTests.checkForUpdatesSaysWhatHappened
- An update that asks for nothing new → replaces the running version; one that asks for more, or changes the search engine, Zigzag's pages or outside messaging → waits for your approval. Sites count when none it had covers them, its content scripts' pages among them.
  Test: ExtensionSecurityTests.updatesThatTakeOverMoreWait
  Test: ExtensionSecurityTests.anUpdateWaitsForSitesItDidntHave
- The sheet for an update that waits → names what's new: its new sites, not all of them. If the new version won't start, the one you had runs on and a toast says so.
  Test: ExtensionSecurityTests.anUpdatesSheetSaysWhatIsNew
- An update or a reinstall over an install → keeps what you allowed it later, like native messaging or an optional site, while the new version still asks for it, through a relaunch too; what the new version no longer asks for is dropped, and removing the extension forgets it all.
  Test: ExtensionUpdateGrantsTests.aHeldBackUpdateKeepsGrantedOptionalPermissions
- A folder extension whose manifest now asks for more → gets only what you allowed before.
  Test: ExtensionSecurityTests.aFolderThatNowAsksForMoreWaitsForThePerson
- A folder extension or a rebuilt .crx or .xpi that asks for something else under the version it had → no relaunch needed: Reload from Its Folder drops what it no longer asks for and asks about what's new, and a file gets what its sheet showed. Until it starts again, the copy running keeps what it has.
  Test: ExtensionFolderTests.whatItAsksForStandsUntilItStartsAgain
  Test: ExtensionUpdateGrantsTests.aRebuiltFileOfTheSameVersionIsAllowedWhatItAsksForNow
- Reload from Its Folder → runs the folder as it is now, under the same version too: its manifest, and files edited, replaced, added or removed. What Git and Finder write there (.git, .DS_Store) is no change. A rebuilt .crx or .xpi of the version installed → runs its own files once added.
  Test: ExtensionFolderTests.reloadRunsTheFolderAsItIsNow
  Test: ExtensionOverlayTests.anyFileThatChangedMakesANewCopy
  Test: ExtensionUpdateGrantsTests.aRebuiltFileOfTheSameVersionRunsItsNewFiles
- Install from File… on a folder already added → keeps its site choices and what you allowed it later, allows what the folder asks for as it's added, turns it on, and runs the folder as it is now in every profile running it; a folder Zigzag can't read changes nothing, and a notice says so.
  Test: ExtensionFolderTests.addingTheFolderAgainKeepsItsChoicesAndRunsItsFiles
  Test: ExtensionFolderTests.addingTheFolderAgainReachesEveryProfileRunningIt
- The same once the folder holds another extension (one of another name) → only its site access choice, listed sites and excluded sites stay: Allow in private windows and Apps on This Mac are off for it, what the last one was allowed later and its proxy are gone, in every profile that had it.
  Test: ExtensionFolderTests.anotherExtensionInTheFolderIsNotTrustedAsTheLast

## Site Access
- Site access in Settings › Extensions → On All Sites, On Click or On Specific Sites.
  Test: SettingsSiteAccessTests.theMenuSetsSiteAccess
- On Specific Sites → a list you add sites to and remove them from; choosing it again later starts an empty list.
  Test: SettingsSiteAccessTests.specificSitesAreAddedAndRemoved
- On Specific Sites → the sites the extension declared and can't reach are listed under Wanted by this extension, each with Allow, below the sites it runs on; with none of either, the row says it runs on no site until you allow or add one. On All Sites and On Click list none.
  Test: DeclaredSiteAccessTests.settingsShowWantedSitesWithAllow
  Test: DeclaredSiteAccessTests.onlySpecificSitesWantsSites
- Allow on a wanted site → grants exactly the patterns it declared for that site, never the whole site, and the site moves up among the ones it runs on, with its × to take it back; nothing is granted without that click.
  Test: DeclaredSiteAccessTests.allowGrantsExactlyTheDeclaredPattern
  Test: DeclaredSiteAccessTests.removingAnAllowedSiteMakesItWantedAgain
- What a listed site or an allowed pattern covers isn't wanted; a pattern another wanted one covers is listed once, under the wider one; `<all_urls>` and sites where it's off name nothing.
  Test: DeclaredSiteAccessTests.wantedSitesLeaveOutWhatItHolds
- Its menu, by the address and in Site Controls → under On Specific Sites, "Wants Access to" the one site or the number of sites it wants, which opens its box in Settings › Extensions; nothing when it wants none.
  Test: DeclaredSiteAccessTests.theMenuSaysItWantsAccess
- Its background asking for a declared site it can't reach → the request fails as in Chrome, no sheet appears and nothing is granted; the extension log says so once a site a session.
  Test: DeclaredSiteAccessTests.aRefusedRequestIsLoggedAndAsksNothing
- An extension that can reach fewer sites than it declared (not under On Click) → one line in the extension log names the patterns no grant covers, once a session.
  Test: DeclaredSiteAccessTests.theShortfallNamesTheMissingPatterns
- On All Sites or On Click → an Excluded sites list under it: the extension is off on those sites and their subdomains, and works everywhere else; an empty list changes nothing, and a record from before has none.
  Test: ExtensionSiteExclusionTests.anExclusionAppliesUnderAll
  Test: ExtensionSiteExclusionTests.anEmptyExclusionListRestrictsNothing
- A click on an excluded site (the extension's button, shortcut or menu item) → gives it nothing there, under On All Sites as under On Click.
  Test: ExtensionSiteExclusionTests.anExclusionRefusesClickAccessOnThatSite
- On Specific Sites → no exclusion list: its Sites list already says where it runs, and exclusions kept from another choice don't apply there, so a site in both still works.
  Test: ExtensionSiteExclusionTests.specificSitesIgnoreExclusions
- Switching site access → keeps the Excluded sites list, so choosing another and coming back applies it again.
  Test: ExtensionSiteExclusionTests.switchingModesKeepsTheExclusionList
- An excluded site → covers its subdomains too (`youtube.com` covers `music.youtube.com`).
  Test: ExtensionSiteExclusionTests.anExclusionCoversItsSubdomains
- An extension excluded from the site → its tile in Site Controls says it's turned off on this site.
  Test: SiteExtensionsTests.accessFromWhatTheExtensionWants
- Turn Off on a site from the high energy notice → adds the site to the extension's Excluded sites, where Settings lists it and its × turns it back on; under On Specific Sites it's off there as before.
  Test: ExtensionSiteExclusionTests.theEnergyNoticesSitesAreTheExcludedSites
- On Click → a click gives that tab the site until it leaves the site or closes; other tabs on the site don't get it.
  Test: SiteAccessContentScriptTests.contentScriptsFollowSiteAccess
- Extensions off for a site in Site Controls → their scripts stay out there at once, no restart, and the extension keeps running elsewhere.
  Test: SiteAccessContentScriptTests.anOffSiteNeedsNoRestart
- An ad blocker extension that may run on YouTube → does the site filters' work (YouTube's ads) in place of Zigzag's; on a site it's kept from, by extensions being off there, its Excluded sites or On Specific Sites, Zigzag's run.
  Test: AdFiltersTests.anAdBlockerStepsInOnlyWhereItRunsOnYouTube
  Test: AdFiltersTests.zigzagsFiltersRunWhereTheAdBlockerCant
- A web page, with or without extensions → no `browser` and no `chrome.runtime`, as in Chrome; content scripts and extension pages keep theirs.
  Test: PageBrowserGlobalTests.anOrdinaryPageHasNoBrowserWithNoExtensions
- `'browser' in window` on a web page → false, as in Chrome and Safari, for its first script and after, in its frames too; a `browser` the page sets itself stays.
  Test: PageBrowserGlobalTests.anOrdinaryPageHasNoBrowserWithNoExtensions
  Test: PageBrowserGlobalTests.aTabsPageHasNoBrowser
- A site an extension lists in `externally_connectable` → `chrome.runtime` with only `sendMessage`, `connect` and `lastError`, and WebKit's own `browser.runtime`; other sites get neither.
  Test: PageBrowserGlobalTests.onlyAListedSiteGetsChromesMessagingAndContentScriptsKeepTheirs
- A site framed directly by a Chrome extension’s side panel → Chrome’s messaging names only on URLs the extension lists in `externally_connectable`. The panel keeps its full extension API (#668).
  Test: ExtensionOriginTests.onlyListedSidePanelFramesGetChromeMessaging
- A listed frame uses `sendMessage` or opens a port with `connect` as soon as the panel opens → its extension can reply to that first message. Only the owner sees the panel as a sender, until the panel closes. Private windows skip registration because WebKit would label the sender as nonprivate.
  Test: ExtensionOriginTests.firstSidePanelFrameReceivesAnExternalReply
  Test: ExtensionOriginTests.panelSenderIsOnlyVisibleToItsOwnerAndLeavesWithThePanel
  Test: ExtensionOriginTests.privatePanelDoesNotRegisterANonprivateSender
- An extension asking for a site its site access doesn't cover (`permissions.request`) right after you used it → the more-access sheet asks; Allow grants it, Don't Allow or no recent use answers false.
  Test: ExtensionPermissionRequestTests.sitesOutsideAccessAreAskedAbout
- That sheet still up as its window closes → the extension is told no, and never left waiting.
  Test: ExtensionShortcutsTests.aQuestionInAWindowThatClosesIsANo
- That question → comes up in the window you're in, a private one where the extension is allowed there; Allow and Return do nothing for its first half second, so a double-click on the extension's page can't answer it.
  Test: ExtensionPermissionRequestTests.itAsksInTheWindowYoureIn
  Test: ExtensionPermissionRequestTests.aClickMeantForThePageDoesntAllow
- A site you allowed it → kept under any site access, until the extension removes it or you choose another site access; a site where extensions are off stays off.
  Test: ExtensionPermissionRequestTests.allowedSitesAreGrantedUnderAnySiteAccess
- An extension that lists native messaging as optional, as Bitwarden does → it doesn't hold it until it asks (`permissions.request`) right after you used it and you Allow it in the more-access sheet; then it can reach its app on your Mac.
  Test: ExtensionScriptTests.optionalNativeMessagingIsHeldOnlyAsThePersonAllowedIt
- An extension that lists another permission Zigzag answers for as optional, like downloads, bookmarks, history or notifications → it's asked for the same way, with everything else of the same request in one sheet, kept over relaunches, and events it listened to before you allowed it start coming at once.
  Test: ExtensionScriptTests.permissionsZigzagAnswersForAreAskedInOneQuestion
  Test: SecurityFixesTests.optionalPermissionsAreAskedForOnlyAfterAUse
  Test: ExtensionUpdateGrantsTests.anOptionalPermissionZigzagAnswersForIsKeptOnceAllowed
- An extension's app on your Mac → found from its setup file in Chrome's, Edge's, Brave's, Vivaldi's or Arc's folder, the first one that names the extension and a program that's there.
  Test: SecurityFixesTests.aStaleManifestInOneFolderGivesWayToAWorkingOne
- That app's helper → started as Chrome starts one: in its own folder, with the extension's origin as its one argument, speaking Chrome's length-prefixed messages.
  Test: SecurityFixesTests.aHostIsStartedAsChromeStartsOne

## Private windows
- A new extension → off in private windows until Allow in private windows is on for it in Settings › Extensions.
  Test: PrivateWindowAccessTests.theSwitchIsOffAtFirstAndKeepsItsChoice
- An extension not allowed there → a private tab tells it nothing: no address, no title, no buttons or menu items.
  Test: ExtensionSecurityTests.privateTabsTellExtensionsNothing
- The same extension in another profile → off there until allowed again.
  Test: PrivateWindowAccessTests.anotherProfileAsksAgain

## In the address
- Pin to Address Bar in an extension's menu → its button joins the address bar, on every site; Unpin from Address Bar takes it out.
  Test: SiteExtensionsTests.theMenuPinsAndUnpinsToTheAddress
- A pinned extension's tile in Site Controls → wears a pin mark.
  Test: SiteExtensionsTests.thePinMarkFollowsThePins
- The pin mark on a tile → a small badge on the icon's bottom-right corner (bottom-left beside a count), covering the corner only.
  Test: ExtensionActionIconTests.thePinMarkIsClearOfTheIcon
- An icon an extension sets with setIcon, as 1Password does → its pinned button draws it whole and centered.
  Test: ExtensionActionIconTests.setIconImageDataDrawsWholeAndCentered
- 1Password on a dark space while the Mac is light (or a light space while it's dark) → its button shows the icon it ships for that bar, and switches when the front window's bar changes.
  Test: ExtensionActionIconTests.onePasswordsIconFollowsTheBarInWebKit
- An extension's popup → its page is light or dark with the Mac, as its pages in a tab are, whatever the window's space.
  Test: DarkPagesTests.anExtensionsPopupFollowsTheMacNotItsWindow
- An extension's popup open, then another tab comes forward, by a key, a click or the extension itself → the popup closes, as in Chrome.
  Test: ExtensionTabStateTests.anExtensionsPopupClosesAsAnotherTabComesForward
- An extension's popup whose page takes a while to load → comes up once it has, loaded only once; one closed by another extension's popup stays closed.
  Test: ExtensionTabStateTests.aSlowPopupLoadsOnce
  Test: ExtensionTabStateTests.anotherExtensionsSlowPopupDoesntReopenTheFirst
- Pinning → any number; a new pin goes to the left of the others.
  Test: AddressTests.anyNumberArePinnedAndThreeShow
- More than three pinned → the address bar shows three; the three already there stay until you pin another.
  Test: AddressTests.anyNumberArePinnedAndThreeShow
- Pinning with three already in the bar → the new pin shows at once, in the bar's leftmost spot; the pin that was there falls out, still pinned, and is first in Site Controls' extensions with the pin mark.
  Test: AddressTests.anyNumberArePinnedAndThreeShow
  Test: SiteExtensionsTests.pinsOutOfTheBarComeFirst
- More than three pinned → a » button after the address bar's pins, the same square as the field's other buttons and the same small gap apart. It opens a menu of the pins not in the bar, left to right, with their icons and badges, then Manage Extensions… after a line. Choosing one opens its popup (under the » button) or does its action, as clicking its pinned button does. Unpinned extensions stay in Site Controls only. The same in the sidebar, the floating sidebar and the bar above the page. With the address above the page, that's so with the sidebar folded or hidden too.
  Test: AddressTests.theOverflowButtonShowsOnlyWithPinsPastTheThree
  Test: AddressTests.theOverflowMenuListsExactlyTheHiddenPinsInOrder
  Test: AddressTests.choosingAHiddenPinDoesWhatItsButtonDoes
  Test: SidebarPolishShots.theOverflowButtonInTheAddress
  Test: AddressTests.popupsOpenWhereTheAddressIs
- With » showing, a field too narrow for the pins left → the pin furthest from Site Controls joins the menu, after the others. Three or fewer pinned give way in a narrow field as before, with no ». With the address above the page, the same: the site always keeps room to be read and clicked.
  Test: AddressTests.theOverflowMenuListsExactlyTheHiddenPinsInOrder
  Test: TopBarTests.extensionButtonsLeaveTheSiteItsRoom
- A pin behind » that needs attention → » wears the attention dot, as a pin's button does, and its row in the menu has it too.
  Test: AddressTests.aHiddenPinNeedingAttentionDotsTheOverflowButton
- A chrome-extension://<id>/… address, typed or given by an extension → opens that extension's page; an extension that isn't installed → "This extension isn't here".
  Test: ChromeExtensionAddressTests.chromesAddressBecomesZigzagsOwn
- A tab on the page of an extension that's still loading, as just after launch → the page opens once the extension has loaded; go somewhere else in the tab meanwhile and it stays there.
  Test: ExtensionTabStateTests.aTabWaitingForAnExtensionStaysWhereYouSendIt
- That extension still not loaded after 6 seconds → "This extension isn't here".
  No test yet.
- The page of an extension that's turned off → "This extension isn't here", at once.
  Test: ExtensionTabStateTests.thePageOfAnExtensionTurnedOffSaysSoAtOnce
- A website's link to a chrome-extension:// address → goes nowhere; only Zigzag and the extension's own pages open them.
  Test: ChromeExtensionAddressTests.aWebsiteCantSendATabThere

## Keywords
- Type an extension's keyword and a space → the address bar hands what follows to that extension.
  Test: ExtensionOmniboxTests.onlyTheKeywordAndASpaceEnterIt
- A keyword one of Zigzag's site searches already uses ("yt") → stays the site search's.
  Test: ExtensionOmniboxTests.aSiteSearchKeepsItsKeyword
- An extension whose background is asleep → it's started and hears what was typed meanwhile.
  Test: ExtensionOmniboxTests.anAsleepBackgroundIsWokenAndHearsWhatItMissed

## Saving pages
- An extension with pageCapture saves a tab (`chrome.pageCapture.saveAsMHTML`) → it gets a Blob of MHTML, as in Chrome: the page first, then its stylesheets, pictures and frames, each with the address it came from.
  Test: PageCaptureTests.aRealPageComesOutWithItsStylesheetImageAndFrame
- Scripts, and frames with no address of their own (about:blank, srcdoc) → left out of the file; Chrome's MHTML has no scripts either.
  Test: PageCaptureTests.scriptsAndFramesWithNoAddressStayOut
- The tab → found by what the extension's `tabs.get` and `windows.get` say of it, matched only by the addresses of tabs it may save, so it can't test a guess at another tab's; none, or two windows that read the same → not found.
  Test: PageCaptureTests.theTabIsFoundByWhatTheExtensionWasToldOfIt
- A page on a site the extension can't access or where extensions are off, a file, or one of Zigzag's own pages → refused.
  Test: PageCaptureTests.onlyWebPagesOnSitesItHasAreSaved
- A frame from a site the extension can't access → left out, with everything in it.
  Test: PageCaptureTests.aFrameLeftOutTakesItsPartsWithIt
- Something the page loaded → in the file only if it's a picture, a stylesheet or a font, from whichever site; so a tag or a redirect pointing at a private address brings nothing back.
  Test: PageCaptureTests.onlyPicturesStylesAndFontsGoIn
- A page's title or a part's address or type → can't add a header of its own to the file.
  Test: PageCaptureTests.thePageCannotWriteHeadersOfItsOwn
- A failure with a callback → the callback gets undefined and reads it in runtime.lastError, as in Chrome.
  Test: PageCaptureTests.aFailureIsLastErrorForACallback

## Hearing a tab
- A streamed video (YouTube) paused while an extension starts hearing its tab → has its sound when you play it, during the capture and after.
  Test: ExtensionScriptTests.aPausedStreamedVideoIsNeverRouted
- A sound file the page has at a blob: address (a voice message in a web chat), played after an extension starts hearing its tab → the extension hears it, like the tab's other sound.
  Test: ExtensionScriptTests.aSoundFileAtABlobAddressIsRouted
- An extension hearing a streamed tab while macOS's audio service doesn't answer (crashed or stuck) → Zigzag never waits on it and stays responsive; after 3 seconds the capture ends, the extension's stream ends with `tabCapture.onStatusChanged` saying error, a note says it can't hear the tab, and the tab plays as usual.
  Test: SharedSoundGateTests.aTapThatNeverStartsNeverHoldsTheMainThreadAndIsGivenUp
  Test: SharedSoundGateTests.twoCapturesBehindAStuckDaemonBothGiveUp
  Test: SharedSoundGateTests.theFirstTapWaitsForMacOSsQuestionThenThreeSeconds
- The first capture of a streamed tab on a Mac, while macOS asks whether Zigzag may record sound → waits up to a minute for the answer instead, and starts once it's given.
  Test: SharedSoundGateTests.aFirstTapThatWaitsOnTheQuestionStillStarts
- macOS not letting Zigzag record sound → the capture ends the same way, and the note says to turn on Zigzag in System Settings › Privacy & Security › Screen & System Audio Recording.
  Test: SharedSoundGateTests.aDeniedPermissionFailsAndSaysWhereToChangeIt
- The audio service answering after the capture was given up on, or after the capture ended → what it started is taken down at once and never heard.
  Test: SharedSoundGateTests.aTapThatStartsAfterTheDeadlineIsTakenDown
  Test: SharedSoundGateTests.endingWhileTheTapStartsTakesItDownWhenItLands
- What the extension plays back while the audio service doesn't answer → dropped after 3 seconds, until the capture ends; Zigzag stays responsive.
  Test: NativeAudioOutTests.aPlayerThatNeverStartsDropsThePlaybackNotTheApp
  Test: NativeAudioOutTests.aPlayerThatStartsAfterTheDeadlineIsStopped
- macOS's audio service going quiet once a streamed tab is being heard, while the tab plays → after 3 seconds with no sound from it, the tap on WebKit's sound is taken down off the main thread and the capture ends the same way; a paused tab is never counted.
  Test: SharedSoundGateTests.aTapThatGoesQuietWhileTheTabPlaysIsTakenDown
  Test: SharedSoundGateTests.aQuietTapIsNoStallWhileTheTabIsSilent
- An extension reading aloud (`chrome.tts`) while macOS's speech service doesn't answer → Zigzag never waits on it and stays responsive; after 3 seconds the utterance ends with an `onEvent` of type error saying the speech service didn't answer, and the next one speaks on a fresh voice.
  Test: ExtensionSpeechTests.aVoiceThatNeverAnswersNeverHoldsTheMainThreadAndIsReplaced

## The tab you're on
- You go to another space, or to a tab in one → an extension that follows the tab you're on (`tabs.onActivated`) hears which tab is in front now, as when you pick a tab in the space you're in.
  Test: ExtensionTabStateTests.anExtensionHearsTheTabYoureOnChangeWithTheSpace

## Tabs asleep
- An extension that puts tabs to sleep (`tabs.discard`) → the tab sleeps as one Zigzag puts to sleep does, looks like any other tab, and loads again when you go to it. One on screen, playing sound, in a call, holding text you typed or a file you picked, on a site kept awake or one that sends you notifications stays awake, and the extension is told it couldn't.
  Test: ExtensionTabStateTests.aDiscardedTabSleepsAndSaysSo
- While an extension waits for a tab to sleep, you revisit the tab, it changes pages or you keep the site awake → the tab stays open.
  Test: ExtensionTabStateTests.aPendingDiscardRespectsChangesToThePage
- An extension sets `autoDiscardable` to false with `tabs.update` → the tab stays out of idle and low-memory sleep, and `tabs.discard()` picks another tab. An explicit discard by ID still works. Extension pages see the same choice in `tabs.get` and `tabs.query` until the tab closes or changes profile.
  Test: ExtensionTabStateTests.anExtensionCanKeepOneTabOutOfAutomaticSleep
  Test: ExtensionTabStateTests.aWorkerCanUpdateOnlyAutoDiscardable
  Test: ExtensionTabStateTests.aProtectedTabCanStillBeDiscardedByName
  Test: ExtensionTabStateTests.automaticSleepProtectionStaysInTheSameProfileAndPrivateStore
  Test: TabSleepTests.automaticSleepSkipsAnExtensionProtectedTab
- An extension asks for tabs → each says whether it's asleep (`discarded`) and when you were last on it (`lastAccessed`), and a query for tabs asleep, or awake, gives only those. Pinned tabs and favorites count as pinned, and a tab playing sound as audible.
  Test: ExtensionTabStateTests.aDiscardedTabSleepsAndSaysSo
- An extension with the tabs permission ("See the sites you visit") asks for tabs, or for windows with their tabs → each web page's address and title come with it on every site, as in Chrome, whatever sites it can reach; not on a site where extensions are off. Without that permission, only on sites it can reach.
  Test: ExtensionTabStateTests.theTabsPermissionTellsAddressesAndNothingElseDoes
- An installed app's window, or a Zigzag Mini → to its profile's extensions a small window with one tab, the tab in front while you're in it, so an extension at work in the page finds its tab.
  Test: WebAppWindowTests.extensionsSeeAnAppAsAWindowWithOneActiveTab
  Test: MiniFromPageTests.extensionsSeeTheMiniAsAWindowWithOneActiveTab
- Drag a tab to another place in its space, or pin or unpin it → extensions hear that it moved, with the tabs under it, or that it's pinned or not.
  Test: ExtensionTabStateTests.anExtensionHearsTabsMoveAndArePinned
- An extension puts a tab to sleep → its own listeners for tab changes hear so, and hear when the tab loads again. Tabs Zigzag puts to sleep itself aren't announced.
  Test: ExtensionTabStateTests.anExtensionHearsATabItPutToSleepWake
- A Firefox extension keeps a value with a tab (`sessions.setTabValue`) → it's there while the tab is, through sleep and a relaunch; a private window's stays in memory only. Chrome extensions have no such calls, as in Chrome.
  Test: ExtensionTabStateTests.aFirefoxPackageKeepsValuesWithATab
  Test: ExtensionTabStateTests.aChromePackageHasNoTabValues

## Background
- A page's message to an extension unanswered after 3 seconds → Zigzag starts that extension's background, at most once every 10 seconds.
  Test: ExtensionStormTests.anUnansweredMessageAsksForTheBackgroundOnce
- An extension's background asleep when its notification is clicked or dismissed, or a download changes → it starts and hears it, as in Chrome, if it listens for that.
  Test: ExtensionTabStateTests.aBackgroundAsleepHearsItsNotificationsAndDownloads
- A message to a tab or frame where no content script listens → fails with "Could not establish connection. Receiving end does not exist.", as in Chrome; one a listener heard and didn't answer → undefined, no error.
  Test: ExtensionScriptTests.aTabMessageNothingHearsFails
- A content script's or page's message that none of the extension's pages listens for → fails the same way.
  Test: ExtensionScriptTests.aRuntimeMessageNothingHearsFails
- A message to a tab with both a frameId and a documentId → reaches that document, as in Chrome.
  Test: ExtensionScriptTests.aTabMessageForAFrameAndItsDocumentReachesThePage
- A cookie changes while an extension's background is asleep (you take a while to sign in to a site it's waiting for) → it wakes and hears which cookie, as in Chrome.
  Test: ExtensionScriptTests.aBackgroundACookieChangeWakesHearsWhichCookie
- An extension that adds a listener for a Zigzag-answered event (`downloads.onChanged`, `bookmarks.onCreated`) and then makes a call → hears every event that call causes, as in Chrome, however late the listener reaches Zigzag.
  Test: ExtensionDownloadsTests.aDownloadWaitsForTheListenerAddedBeforeIt
- An `alarms` call, `downloads.open` or `identity.getAccounts` without a callback → returns a promise, as in Chrome MV3; with one → the callback gets the answer.
  Test: ExtensionScriptTests.alarmCallsReturnPromisesAsInChrome
  Test: ExtensionScriptTests.bridgedCallsChromeAnswersWithAPromiseReturnOne
- With no managed settings, `storage.managed.get` returns a copy of any defaults the extension supplied, so Auto Tab Discard can read its timer settings.
  Test: ExtensionScriptTests.managedStorageKeepsDefaultsForTheLocalSettingsRead
  Test: ExtensionScriptTests.managedStorageOnlyUsesObjectDefaults
- `webNavigation.getAllFrames` for a tab asleep → no frames; for a tab or frame that isn't there, it and `getFrame` → null, not an error, as in Chrome; frames come with Chrome's frameType, documentLifecycle and parentDocumentId.
  Test: ExtensionScriptTests.framesOfAMissingOrSleepingTabAnswerAsInChrome
- `proxy.settings.set` with proxy auto-detection (`auto_detect`) → refused and nothing changes; with a callback, it gets no answer and reads why in runtime.lastError, as Chrome gives a failed call's.
  Test: ExtensionScriptTests.aRefusedProxySettingIsLastErrorForACallback
- No extension setting a proxy → every store Zigzag makes (each profile's, a private window's, AI apps') has no proxies of its own, so the Mac's proxy settings apply.
  Test: ProfileProxyTests.withNoExtensionEveryStoreUsesTheMacsProxy
- An extension's `proxy.settings.set` with a fixed server → its profile's pages go through that server, other profiles' don't; turned off → its proxy is gone at once and isn't put back at the next launch. In private windows it applies only while the extension is allowed there and the scope is `regular`; `regular_only` stays out.
  Test: ProfileProxyTests.anExtensionsProxyCarriesPagesUntilItsTurnedOff
  Test: ProfileProxyTests.privateWindowsInheritAnExtensionsProxyWhileAllowed
  Test: ProfileProxyTests.restoredProxyRespectsItsSavedScope
  Test: ProfileProxyTests.aPrivateStoreFollowsOnlyItsCurrentProfilesProxy
  Test: ProfileProxyTests.privateProxyQueriesOnlyDescribeAnInheritedSetting
- An older proxy file without a saved scope → only regular windows use it until the extension sets the proxy again.
  Test: ProxyRulesTests.onlyAnExplicitSavedRegularScopeCanReachPrivateWindows
- An extension whose kept proxy was put back at launch but which hasn't loaded, turned off or removed → its proxy is gone at once.
  Test: ProfileProxyTests.aKeptProxyGoesWhenItsExtensionIsTurnedOffBeforeLoading
  Test: ProfileProxyTests.aKeptProxyGoesWhenItsExtensionIsRemovedBeforeLoading
- An extension that set a proxy, starting again for an update, Reload from Its Folder, a reinstall, or a change to its site access or Allow in private windows → its proxy stays on throughout, as in Chrome; it goes when the version now installed no longer asks for the proxy permission or the extension doesn't start again.
  Test: ProfileProxyTests.anExtensionsProxyStaysOnThroughItsUpdate
  Test: ProfileProxyTests.anExtensionsProxyStaysOnWhenItsAccessChanges
  Test: ExtensionFolderTests.reloadKeepsItsProxyOn
- An extension's `proxy.settings.set` with a PAC script (`pacScript.data`, or a `pacScript.url` over http, https or data) → its profile's pages go directly or through the HTTP, HTTPS, SOCKS4 or SOCKS5 proxy the script names for each host, the next entry tried when one is down; loopback (localhost and its subdomains, 127.0.0.0/8, ::1) goes directly, as in Chrome; other profiles' pages don't use it; turned off → gone at once.
  Test: ProxyTunnelTests.eachHostGoesWhereTheScriptSays
  Test: ProxyTunnelTests.aScriptFetchedFromAURLRuns
  Test: ProxyTunnelTests.aScriptAtAPlainHTTPAddressIsRead
  Test: ProxyTunnelTests.loopbackGoesDirectly
  Test: ProfileProxyTests.privateWindowsInheritAnExtensionsPACProxyWhileAllowed
- If the PAC runner cannot start when an extension sets its proxy or Zigzag restores it at launch, requests on that route fail until the runner starts or the proxy setting changes. This includes private windows using the proxy and their search suggestions.
  Test: ProfileProxyTests.aMissingPACRunnerBlocksNormalAndPrivateTraffic
- A proxy a PAC script names that can't be reached → tried last for 5 minutes, or until the network changes; one that answers but won't reach the site, or breaks off after the tunnel opened → that page fails, nothing else is tried and the proxy isn't marked down; an HTTP or HTTPS one that wants a sign-in → the extension's `onAuthRequired` listeners are asked as for a fixed proxy, and the answer is sent.
  Test: ProxyTunnelTests.aProxyThatRefusesTheSiteIsNotMarkedDown
  Test: ProxyTunnelTests.aNetworkChangeGivesAProxyAnotherChance
  Test: ProxyTunnelTests.aTunnelThatDropsAfterOpeningIsNotRetried
  Test: ProxyTunnelTests.aProxyThatWantsASignInIsAskedAbout
- A `pacScript.url` that fails to load → fetched again on a later connection after 5 seconds, twice as long each time up to 5 minutes, and at once when the network changes.
  Test: ProxyTunnelTests.aScriptThatFailedToFetchIsFetchedAgain
  Test: ProxyTunnelTests.anExtensionsScriptRoutesItsProfilesPages
- A PAC script runs off the main thread with Chrome's helper functions; one that throws, returns no string or runs over 2 seconds → reported to the extension as `proxy.onProxyError` (`net::ERR_PAC_SCRIPT_FAILED`, fatal false, with the line) and pages go directly, or fail when the setting is `mandatory`; every proxy it names down → `net::ERR_PROXY_CONNECTION_FAILED`, fatal true.
  Test: ProxyScriptTests.theStandardHelpersAnswer
  Test: ProxyScriptTests.aGuardedChromeOnlyHelperStillRoutesBrowsecLikeScripts
  Test: ProxyScriptTests.aScriptErrorIsReportedWithItsLine
  Test: ProxyScriptTests.aScriptThatNeverReturnsIsStoppedOffTheMainThread
- A name lookup in a PAC script (`dnsResolve`, `isInNet`) that takes over a second → null, and the connections waiting behind it still get the script's answer.
  Test: ProxyScriptTests.aSlowLookupIsNullAndDoesntFailTheCallsBehindIt
  Test: ProxyTunnelTests.aFailingScriptGoesDirectUnlessMandatoryAndIsReported
- An extension's `proxy.settings.set` with a `pacScript.data` that doesn't compile or has no `FindProxyForURL` → the set fails with the script's error, and the proxy before it stays.
  Test: ProxyTunnelTests.aScriptThatDoesntLoadKeepsTheProxyBefore
- An extension's `proxy.settings.set` still checking its PAC script when the extension sets again, clears, or is turned off → the later change stands.
  Test: ProxyTunnelTests.aSetOvertakenWhileCheckingChangesNothing
- A constant Zigzag adds to an extension's API, like `scripting.ExecutionWorld` → still there after WebKit has remade the namespace, so a background reading it later doesn't stop.
  Test: ExtensionScriptTests.theSurfacesEnumSurvivesWebKitRemakingTheNamespace
- A profile removed → its extensions stop, everything they watched or put in pages (downloads, history, timers, message handlers) goes, and nothing of them stays in memory; a download, visit or click that arrives after does nothing.
  Test: ExtensionHostLifetimeTests.aRemovedProfilesExtensionsAreFreed
  Test: ExtensionHostLifetimeTests.aShutDownBridgeAnswersNothing
- A Firefox add-on's page that keeps a copy of `browser.runtime.getURL` and calls it on another object → gets the extension's root, as in Firefox.
  Test: FirefoxBuildPageTests.aCopyTakenAsThePageLoadsAnswersTheRoot
- An extension page that asks `i18n.getMessage('')`, as uBlock Origin's popup does for an empty label → gets an empty string, as in Chrome and Firefox, and the page goes on loading.
  Test: FirefoxBuildPageTests.anEmptyMessageNameAnswersEmpty
- A Firefox add-on's `menus.create` or `menus.update` with a URL pattern WebKit can't read, like `abp:*` → the item is still made with the patterns it can; one left with none matches no link. The same holds for every extension's `menus` and `contextMenus`, like ZeroOmega's `ftp://*/*`.
  Test: FirefoxBuildPageTests.aMenuItemWithAnAbpPatternIsCreated
  Test: FirefoxBuildPageTests.aChromeMenuItemWithAnFtpPatternIsCreated
- A Firefox add-on → has `browser.contentScripts.register`; a Chrome extension doesn't.
  Test: FirefoxBuildPageTests.browserHasContentScriptsRegister
  Test: FirefoxSurfaceTests.aBackgroundsRegistrationsAreItsOwn
- `contentScripts.register` → its scripts run from the next page load on the sites they name and the extension may run on, in the extension's own content-script world, or the page's for `world: 'MAIN'`; CSS too; its handle's `unregister()` removes them.
  Test: UserScriptsTests.registeredScriptsRunInTheExtensionsWorldAndThePagesForMain
  Test: UserScriptsTests.registeredScriptsRunOnlyWhereTheExtensionMay
  Test: FirefoxSurfaceTests.contentScriptsRegisterReachesZigzagAndItsHandleUnregisters
- What it registered → lasts while the page that registered it does; the background starting again or the extension turned off removes it; options Firefox refuses are refused.
  Test: FirefoxSurfaceTests.aBackgroundsRegistrationsAreItsOwn
  Test: UserScriptsTests.registeringChecksAsFirefoxDoes
- Keep one tab open all day with Tampermonkey or another script manager on → what the manager sends the tab reaches its scripts on every page there, one you went Back to too; pages the tab has left take no room.
  Test: UserScriptsTests.pagesATabHasLeftMakeRoom
  Test: UserScriptsTests.aPageComeBackToSaysAgainThatItListens
- `userScripts.execute` with several scripts, one ending in a promise → all of them run, in order; only the last one's value is the answer.

## Notifications
- An extension updates its notification (`chrome.notifications.update`) → only what it gives changes and the rest of its text stays, as in Chrome; one that changes no text (its progress, its icon) brings up no banner or sound, and one for a notification that isn't there answers false.
  Test: ExtensionNotificationTests.anUpdateChangesOnlyWhatItNames
  Test: ExtensionNotificationTests.anUpdateToOneThatIsntThereSaysSo
- A notification made with no ID, or an empty one → gets its own, so the next one doesn't take its place, as in Chrome.
  Test: ExtensionNotificationTests.aNotificationWithNoIDGetsItsOwn

## Windows
- An extension's `windows.create` with `state: 'minimized'` → the window goes straight to the Dock, never shown in front or focused, as in Chrome.
  Test: ExtensionWindowTests.aMinimizedWindowGoesToTheDockWithoutFocus
- One with `focused: false` → opens behind the window in front, which keeps focus.
  Test: ExtensionWindowTests.aWindowOpenedBehindNeverTakesFocusOrTheFront
- A small window (`type: 'popup'`) asked for minimized or with `focused: false` → the same: never in front first, and a Zigzag Mini or another small window you type in keeps the keyboard.
  Test: ExtensionWindowTests.aSmallWindowOpensWhereItWasAskedFor
- `windows.create` with a `tabId` → that tab leaves its window for the new one, as in Chrome, and ⌘Z there sends it back; a pinned page, a favorite or a private tab stays, no window opens and the extension gets an error.
  Test: ExtensionWindowTests.anOpenTabMovesToTheWindowMadeForIt
- `windows.create` with a size or a place, small window or not → the window has them, no smaller than a window can be and all on a screen; what isn't said is as in any new window, and a `top` counts only with a height.
  Test: ExtensionWindowTests.aWindowHasTheSizeAndPlaceAskedFor
- The window state and focus asked for → placed as Chrome places them; a minimized window stays minimized whatever `focused` says.
  Test: ExtensionWindowTests.aMinimizedOrUnfocusedWindowIsPlacedAsInChrome

## Side panels
- An extension with external messaging fails to start its background while panels are waiting → the panels share one retry before loading. If no panel is waiting, the next one to open triggers the retry.
  Test: ExtensionSidePanelTests.waitingPanelsShareOneBackgroundRetry
  Test: ExtensionSidePanelTests.aBackgroundFailureWaitsForAPanelBeforeRetrying
- That retry fails too → the panel offers Try Again and keeps its first request until the background starts. Replacing the panel cancels its retry.
  Test: ExtensionSidePanelTests.aFailedPanelWaitsForRetryUnlessReplaced
- Open while the background is still starting → the panel opens at once and stays as it is on success. If startup and its retry both fail, Try Again opens the page afresh once the background starts.
  Test: ExtensionSidePanelTests.openingAPanelEarlyKeepsTheBackgroundRetry
- A panel waiting for startup or showing Try Again → `runtime.getContexts` omits it until the extension page opens and drops it again on close.
  Test: ExtensionSidePanelTests.onlyTheLoadedPanelAppearsInContexts
- An extension's side panel opens, or closes → the panel is there, or gone, at once and the page glides narrower or wider beside it, from the keyboard too; with Reduce Motion the page takes its new width at once.
  Test: ExtensionSidePanelTests.thePageGlidesAsThePanelOpensAndCloses
- A side panel open in a space on frosted glass → the seam beside the page is frosted as the sidebar is, until the page has closed over it.
  Test: ExtensionSidePanelTests.theGlassReachesTheSeamBesideThePanel
- An extension's page in the side panel asks something (alert, confirm, prompt) → Zigzag's own sheet over the panel, in the extension's name; a site's frame in it asks in the site's.
  Test: ExtensionSidePanelTests.aQuestionComesUpInTheExtensionsNameAndIsAnswered
- Its page asks for files → the file picker opens over the window, and the page gets what you choose.
  Test: ExtensionSidePanelTests.aFileChosenReachesThePage
- A site its page opens in a new window at your click → opens in a tab, as a link there does.
  Test: ExtensionSidePanelTests.aSiteOpenedInANewWindowOpensInATab
- Close the panel, or its window, while its page asks → the page hears Cancel, and again for whatever it asks after that.
  Test: ExtensionSidePanelTests.outOfItsWindowThePageHearsCancel
  Test: ExtensionSidePanelTests.afterItsWindowClosesThePageHearsCancelEachTime

## Sign-in windows
- An extension's sign-in window (`identity.launchWebAuthFlow`) from a window in full screen → opens over it in the same Space, as a site's own sign-in pop-up does.
  Test: ExtensionSignInTests.itOpensOverAFullScreenWindowInItsSpace
- The page in it asks something, or for files → as in a tab, in the site's name.
  Test: ExtensionSignInTests.aQuestionComesUpInTheSitesNameAndIsAnswered
- A window that page opens at your click, as “Continue with Google” does → a pop-up window that can answer the page; without a click, nothing opens.
  Test: ExtensionSignInTests.aClickedPopUpOpensWithThePageAsItsOpener
  Test: ExtensionSignInTests.aPopUpWithoutAClickOpensNothing
- The sign-in finishes, or its window closes → its page goes whole, its scripts with it; a pop-up it opened keeps them until it closes too.
  Test: ExtensionSignInTests.aFinishedSignInLetsGoOfItsScripts
  Test: ExtensionSignInTests.itsPopUpKeepsTheScriptsUntilItCloses
- The same while the page asks something → it hears Cancel, and nothing it asks or opens after that comes up.
  Test: ExtensionSignInTests.closedWhileItAsksThePageAsksNothingMore

## What an extension reads
- Recently closed windows (`sessions`) → only the tabs, pinned pages and favorites of the extension's own profile, though the window had other profiles' spaces too; restoring it brings all of it back.
  Test: ExtensionSessionsTests.aWindowOfTwoProfilesListsOnlyThisOnes
- Bookmarks in a folder of thousands → read without holding up the window.
  Test: BookmarksAPITests.aBigFolderIsNumberedInOneGo
- History and most visited sites → read off the main thread; `maxResults: 0` gives every page, as in Chrome, up to 10,000.
  Test: ExtensionBridgeTests.searchesByTextAndTimeNewestFirst
- The Mac going idle (`idle`) → each extension hears it after the time it asked for itself, a minute unless it asks.
  Test: ExtensionBridgeTests.eachExtensionHasItsOwnIdleTime

## Keyboard shortcuts
- An extension with commands → its own box under Extensions in Settings › Shortcuts, each command with its keys; the one that opens its button is called Open the extension. Its box in Settings › Extensions has Keyboard Shortcuts, whose Change… opens that box.
  Test: ExtensionShortcutsTests.settingsListsAnExtensionsCommandsUnderShortcuts
- Click a command's keys and type new ones, or × to leave it none, ↩ back to the extension's own → kept, and put back each time the extension loads.
  Test: ExtensionShortcutsTests.keysGivenAreKeptAndPutBackWhenItLoadsAgain
- Those keys are the same in every profile: removing the extension from one profile leaves them in the others; removing it from the last, or deleting the last profile that has it, forgets them.
  Test: ExtensionShortcutsTests.removedFromOneProfileItsKeysStayInTheOther
  Test: ExtensionShortcutsTests.deletingTheLastProfileThatHasItForgetsItsKeys
- Keys a Zigzag command or another extension's command answers to → refused, saying which; nothing changes. A Zigzag command can't take keys an extension uses either.
  Test: ExtensionShortcutsTests.keysAnotherCommandAnswersToAreRefused
- A Firefox add-on's `commands.update` and `commands.reset` → change or put back its own command's keys as Settings does, Firefox's shortcut strings read the Mac way (Ctrl and Command are ⌘, MacCtrl is ⌃); keys it can't have are refused with the reason.
  Test: ExtensionShortcutsTests.firefoxShortcutStringsAreRead
- A command's keys in Zigzag Mini → it runs there, on the Mini's page and in its profile; one that opens the extension's popup leaves the keys to the page.
  Test: ExtensionShortcutsTests.aCommandAnswersInZigzagMini
- F1 to F12 alone, or with ⇧, given to an extension's command in Settings › Shortcuts → pressing it runs the command; an F key no extension has goes to the page.
  Test: ExtensionShortcutsTests.aCommandAnswersInZigzagMini
- An arrow, Home or another such key without ⌘, ⌥ or ⌃, given to an extension's command → refused with “Add ⌘, ⌥ or ⌃”, and the command keeps the keys it had.
  Test: ExtensionShortcutsTests.aCommandAnswersInZigzagMini
- Shortcuts work in Zigzag's windows only, as before; Reset All in Settings › Shortcuts puts extensions' keys back too.
  Test: ExtensionShortcutsTests.keysGivenAreKeptAndPutBackWhenItLoadsAgain
