# Settings

## Panes
- Settings opened on one pane → only that pane's rows are made; another pane's are made the first time it's shown or searched.
  Test: SettingsLazyBuildTests.openingOnGeneralMakesNoRowsForTheOtherPanes
  Test: EverydayFlowsTests.settingsOpensOnEachPane
- ⌘F on Settings → its Find a setting field, wherever the keyboard was, not the find bar.
  Test: MenuShortcutsTests.commandFOnSettingsFindsASetting
- Settings in front → Print…, Export as PDF… and the zoom items are gray: there's no page to take them.
  Test: MenuShortcutsTests.itemsWithNothingToTakeAreGray
- Settings… in the command bar found by a pane's name (privacy, shortcuts, extensions; engine for Search) → Settings opens on that pane; by any other word, on General.
  Test: CommandBarSettingsPaneTests.aWordForAPaneOpensThatPane
- On launch, Install updates automatically, Beta updates, Show Favorites and pinned tabs in private windows, Ask before a site downloads files, Fill forms from My Card, Translate pages into or the custom search address changed in another window's Settings, or by iCloud where it's synced → an open Settings shows it once its window is in front again.
  Test: SettingsPageTests.choicesMadeElsewhereShowOnceTheWindowIsBack
  Test: SettingsPageTests.aCustomSearchAddressIsKeptWhenItsFieldIsLeft
- The menus in a pane's rows → one width across all its groups, the widest choice's, so their left edges line up.
  Test: SettingsLayoutTests.menusInAPaneShareAWidth
- A button that says what it did for a moment (Clear Cookies: Cleared), and does it again before it goes back → it says so a moment longer, then has its own words and works.
  Test: PillButtonTests.aWordSaidTwiceStillGoesBack

## Boxes that fold
- A folded box → its rows are made the first time it opens, or when a search has words they could match; a box with nothing inside has no chevron.
  Test: FoldBoxTests.aFoldedBoxMakesNothingUntilOpenedOrSearched
- Sites in Developer Mode, Trusted Certificates or Page Sizes with more than three → one box headed by how many, folded; Find a setting opens it to the rows that match.
  Test: SettingsFoldingTests.findASettingReachesAFoldedRowAndOpensItsBox
- A box a search opened → its chevron and VoiceOver say it's open; a click on its header folds it, or opens it again, for that search alone. The search cleared → it's folded or open as you left it.
  Test: SettingsFoldingTests.aClickDuringASearchLeavesTheFoldAsItWas
  Test: FoldBoxTests.aBoxASearchOpensReadsAsOpenAndFolds
- Data from more than three profiles that are no longer listed, in Settings › Profiles → one box headed by how many, folded; Settings opens on Profiles at once however many there are.
  Test: SettingsUnlistedTests.manyUnlistedProfilesFoldIntoOneBoxAndShowAtOnce
- Feature Flags in Settings › Developer → a box for each kind (Stable, Preview and the rest), headed by how many flags it has, folded when it has more than three; its own search opens the boxes to the flags that match.
  No test yet.

## Lists in your order
- Drag a space, a profile, a space rule or a download rule while Find a setting shows only some of its list → it lands where the line shows among the rows found, and the ones the search hides keep their places. With only one row found, nothing is picked up.
  Test: SettingsListDragTests.aSpaceFoundByASearchLandsAmongTheRowsShown
  Test: SettingsListDragTests.aProfileFoundByASearchLandsAmongTheRowsShown
  Test: SettingsListDragTests.aSpaceRuleFoundByASearchLandsAmongTheRowsShown
  Test: SettingsListDragTests.aDownloadRuleFoundByASearchLandsAmongTheRowsShown
- Hold a carried row at the page's top or bottom edge, or past it → the page keeps scrolling that way, faster nearer the edge, with the pointer still, and the line stays by the pointer.
  Test: SettingsListDragTests.aRowHeldAtTheEdgeKeepsThePageScrolling
- A download rule deleted elsewhere while it's carried → let go, it changes nothing.
  Test: SettingsListDragTests.rulesGoneWhileOneIsCarriedStayGone

## Search
- Search engine set to Custom → the address typed is kept on Return or as soon as its field is left; one Zigzag can't use is marked and not kept, and the last good one stays in use. The field emptied → cleared with Return; left without it, the address kept shows again.
  Test: SettingsPageTests.aCustomSearchAddressIsKeptWhenItsFieldIsLeft
- Settings › Search → under Your Sites the sites you added, under Learned from Your Searches the sites you searched on, under Built In Zigzag's own in one box headed by how many, folded, and a Restore Zigzag’s sites row once any is deleted or changed, saying how many of each. An empty list says in a line how it fills.
  Test: SiteSearchTests.settingsListsYourSitesThenZigzagsOwn
  Test: SiteSearchLearningTests.settingsListsLearnedSitesBetweenYoursAndZigzags
- Each site's row → its icon, its name over its domain, and at the end its keyword then Tab, or Off when it's off; no switches or buttons in the row. A click on the row opens its Edit sheet; its right-click menu has Edit… and Delete (Delete… for a site you added, which asks first).
  Test: SiteSearchLearningTests.rowsShowTheShortcutThenTabOrOff
  Test: SiteSearchLearningTests.eachRowsMenuEditsAndDeletes
- The Edit sheet, the same for every list → name, shortcut, search address and a Search with Tab switch; under them the address bar as it will look (the shortcut and Tab as keys, an example search, an arrow, the site's icon and domain), or what's wrong. Delete in the same place for every site: a site you added after asking, one you searched on or one of Zigzag's own at once. Reset to Default once one of Zigzag's own is changed. Only the switch changed → the site is turned on or off where it is.
  Test: SiteSearchLearningTests.deleteIsInEveryEditSheet
  Test: SiteSearchLearningTests.theSheetSwitchOnlyTurnsASiteOnOrOff
  Test: SiteSearchLearningTests.theSheetSwitchWorksWhileTwoSitesShareAShortcut
- The search address → any page of the site's results, pasted: where the words go is found as the example's words, zigzag, the part of the address sites use for search (q, query, search_query, k, keyword and the like) or the step after /search/, and shown as a "search term" pill in the address under the field; empty, the field says in two steps how to fill it. One with %s or {query} as before. A site's address shows with the example's words in place of %s.
  Test: SiteSearchLearningTests.aPastedResultsAddressBecomesTheSearchAddress
- A pasted address with its search words deleted → a usual name with words in it still wins, as above; else the one emptied part (`?s=`, a bare `?s`) is where they go; with more than one emptied, the one with a usual name, else none.
  Test: SiteSearchTests.anEmptiedQueryIsTheSearchTerm
- The example under the fields → the shortcut and Tab, then the "search term" pill, then the site, not a made-up search.
  Test: SiteSearchTests.theExampleRowShowsTheSearchTermPill
- Zigzag's own sites include Google Drive ("drive") and Gmail ("gmail") → Tab searches your Drive files or your mail.
  Test: SiteSearchTests.googleDriveAndGmailAreSearchedFromTheBar
- Words with a slash (AC/DC, 24/7) on Spotify, Google Maps or Gmail → one search for all of it. An address of yours with %s in its path keeps the slash: https://github.com/%s with apple/swift opens that repository.
  Test: SiteSearchTests.aSlashInTheWordsIsPartOfTheSearch
- Add Site… with a name, a keyword and an address with %s or {query} → typing the keyword, or the start of the name, in the command bar offers Search and the name; Tab searches that site, as with Zigzag's own.
  Test: SiteSearchTests.aSiteYouAddIsSearchedWithItsKeyword
  Test: SiteSearchTests.tabSearchesASiteYouAddedAndBackspaceLeavesIt
- Searching a site you added → its name sits in front of the field, each result says Search and the name, and Backspace in the empty field leaves it with what you'd typed back.
  Test: SiteSearchTests.tabSearchesASiteYouAddedAndBackspaceLeavesIt
- Esc or Backspace out of a site's search → the list is for what you'd typed before, with its own suggestions, none of that search's.
  Test: SiteSearchTests.leavingASiteBringsBackSuggestionsForWhatWasTyped
- ⌘T after a search on a site → the bar is there at once, the site's name already gone.
  Test: SiteSearchTests.theNextBarOpensWithoutTheLastSiteLeavingIt
- Searching any site with nothing typed yet → its front page, then pages from your history on that site alone: under X none from netflix.com, under a .co.uk site none from another.
  Test: SiteSearchTests.aSitesSearchListsOnlyItsOwnPages
- Right-click in the field while searching a site, with words copied → Paste and Search searches that site, as Return does. With an address copied, Paste and Go opens it.
  Test: SiteSearchTests.pasteAndSearchSearchesTheSiteInFront
- Edit a site you added → its new keyword and address are used at once; switched off, Tab no longer offers it.
  Test: SiteSearchTests.editingASiteChangesItsKeywordAndAddress
- Delete in the Edit sheet of a site you added → after asking, its keyword no longer searches it.
  Test: SiteSearchTests.removingASiteTakesItsKeywordAway
- A keyword another site you added or a Zigzag site that's on already uses, in any case, one with a space, or one letter → Add stays off and the sheet says why.
  Test: SiteSearchTests.aKeywordAlreadyUsedIsRefused
- A site edited with its shortcut left as it is, one letter or two words too ("apple developer") → Save works.
  Test: SiteSearchLearningTests.aKeywordLeftAsItWasIsNeverTooShort
  Test: SiteSearchLearningTests.aBuiltInWithATwoWordNameCanBeEdited
- An address without exactly one %s or {query}, or not http or https with a host → Add stays off and the sheet says the address needs one %s.
  Test: SiteSearchTests.anAddressThatCantSearchIsRefused
- One of Zigzag's own sites switched off → its keyword and name are no longer offered for Tab; switched on again, they are.
  Test: SiteSearchTests.aBuiltInTurnedOffIsNotOffered
- Edit on one of Zigzag's own sites or a site you searched on → the sheet opens with its name, keyword and address; Save changes it where it is, in its own list. One of Zigzag's own with a new keyword is known by that keyword in place of its own short forms; Reset to Default puts it back as it came.
  Test: SiteSearchLearningTests.editingABuiltInChangesItInPlace
  Test: SiteSearchLearningTests.editingALearnedSiteChangesItInPlace
- A shortcut with capitals, on a site in any list → shown as typed, and typing it in any case finds the site.
  Test: SiteSearchTests.aSiteYouAddIsSearchedWithItsKeyword
  Test: SiteSearchLearningTests.editingALearnedSiteChangesItInPlace
- Delete on one of Zigzag's own → it's no longer listed or offered for Tab; Restore under Built In brings back every deleted one and undoes every change. Nothing about Zigzag's own changes until you edit or delete one. Ones hidden in 1.0 beta 9 count as deleted.
  Test: SiteSearchLearningTests.deletingABuiltInAndRestoringThem
  Test: SiteSearchLearningTests.deletedBuiltInsSavedByBeta9StayDeleted

## Sites you search on
- A search sent from a site's own search box, or Enter in one of its text fields → Zigzag remembers how that site searches; from then on typing its name or address in the command bar offers Search and the name, and Tab searches it, as with Zigzag's own.
  Test: SiteSearchLearningTests.aSiteSearchedOnIsLearned
  Test: SiteSearchLearningTests.enterLearnsOnlyAfterTheNavigationItStarted
- How it searches → the address its OpenSearch description gives, when the page you searched on names one; otherwise the address its search form sends to, or the address Enter leads to. The description is fetched once, after you searched there, without cookies; visiting a page never fetches it, and nothing else is fetched.
  Test: SiteSearchLearningTests.openSearchIsPreferredAndReadSafely
  Test: SiteSearchLearningTests.openSearchWaitsForEnterToLandAndIsThenPreferred
  Test: SiteSearchLearningTests.enterLandingBeforeTheDescriptionWaitsForIt
  Test: SiteSearchLearningTests.aVisitedPageWithOpenSearchSaysNothing
- A description whose address isn't https on that site → the form's, or the one Enter leads to, is used instead.
  Test: SiteSearchLearningTests.openSearchIsPreferredAndReadSafely
- Enter in a text field → Zigzag waits for the navigation Enter starts and keeps only the one query parameter that is new or changed in the address you land on and whose value equals what you typed exactly. Same registrable domain, https only, without credentials; nothing when another parameter also carries the text, when the words were already in the previous address, or in any field but text or search (never password, email, username or current-password fields or autocomplete).
  Test: SiteSearchLearningTests.enterInATextFieldIsCapturedOnlyWhenSearchable
  Test: SiteSearchLearningTests.enterLearnsOnlyAfterTheNavigationItStarted
  Test: SiteSearchLearningTests.enterRefusesAStaleTabAndAnAddressWithoutTheExactQuery
  Test: SiteSearchLearningTests.urlTemplateLearnsTheChangedSearchParameter
  Test: SiteSearchLearningTests.urlTemplateRefusesUnsafeOrAmbiguousMatches
- An address you land on with a parameter that looks like a key or token (sid, a CSRF token, a very long value) → learned without it.
  Test: SiteSearchLearningTests.urlTemplateLearnsTheChangedSearchParameter
- A session ID in the path of that address, or of the one a form sends to (;jsessionid=) → left out too.
  Test: SiteSearchLearningTests.urlTemplateLearnsTheChangedSearchParameter
  Test: SiteSearchLearningTests.formsThatAreNotASearchAreNotLearned
- A form → only one sent by GET with one text field, that you typed in, and nothing else changed by you; never one with a password, file, text area or other kind of field, a field or form marked username or current-password, a hidden field that looks like a key or token, or one the page sends itself.
  Test: SiteSearchLearningTests.formsThatAreNotASearchAreNotLearned
- An address learned → https only, on the same site as the page you searched on, with one place for the words; anything else is dropped.
  Test: SiteSearchLearningTests.onlySameSiteHttpsAddressesAreKept
- A page only visited (even one that publishes an OpenSearch description), a search in a private window, or a site that's one of Zigzag's own or yours → nothing is learned.
  Test: SiteSearchLearningTests.visitsPrivateWindowsAndKnownSitesTeachNothing
  Test: SiteSearchLearningTests.aVisitedPageWithOpenSearchSaysNothing
- A learned site and one of Zigzag's own or yours both matching what you typed → Zigzag's own or yours comes first, as before.
  Test: SiteSearchLearningTests.learnedSitesComeAfterBuiltInsAndYours
- At most 50 sites are kept; a new one beyond that replaces the one searched least recently. Searching a learned site on the site or with Tab counts.
  Test: SiteSearchLearningTests.theLearnedListIsBounded
- A learned site switched off → no longer offered for Tab, and searching there again doesn't switch it back on. Delete in its Edit sheet or its row's menu → forgotten, until you search there again.
  Test: SiteSearchLearningTests.offStaysOffAndRemoveForgets
- Learned sites and your changes to Zigzag's own travel with Settings in iCloud sync and Zigzag backups, as the sites you added do.
  Test: SiteSearchLearningTests.learnedSitesSyncAndAreBackedUp

## Language
- A language picked in Settings › General → a sheet asks to restart in it: Restart Now (Return) switches at once, Later switches the next time Zigzag opens, Cancel keeps the language Zigzag is in and the menu shows it again.
  Test: LanguageChoiceTests.cancelKeepsTheLanguageAndLaterSavesItForNextTime

## Appearance
- Sidebar appearance defaults to Per Space. System follows the Mac and Light or Dark applies to all spaces. The saved colors and shades return when you switch back to Per Space. Private windows stay dark.
  Test: SpacePaletteTests.sidebarAppearanceCanFollowTheMacWithoutChangingSavedShades
  Test: SettingsPageTests.sidebarAppearanceUpdatesAnOpenWindow
- Show link address on hover, on by default → pointing at a link shows where it goes in the page's bottom-left corner: in browser windows, Zigzag Mini, web apps and the tab overview.
  Test: AppearanceSwitchesTests.theLinkAddressShowsUntilTurnedOff
- The link address never takes a click meant for the link under it → the pill is not part of hit testing, so the press reaches the page and the link opens, and hovering that link still reports it, in every window that shows the pill.
  Test: LinkStatusHitTests.aPressOnThePillReachesThePageUnderIt
  Test: LinkStatusHitTests.whereThePillStepsAsideThePressStillReachesThePage
  Test: LinkStatusHitTests.thePillHearsThePointerInAWindowThatIsNotKey
- The pointer over the link address → the pill fades to a quarter so the page under it shows through, and stays faded while the pointer stays on it, even as the link under it changes; off it, it comes back whole. It never fades while still taking the click.
  Test: LinkStatusHitTests.thePillStepsAsideWhileThePointerIsOverIt
  Test: LinkStatusHitTests.aStepAsideHoldsWhileThePointerStaysOnIt
  Test: LinkStatusHitTests.aPillPutAwayComesBackWhole
- Pointing at a link on either page of a split → its address is in that page's own corner, whichever page you're in.
  Test: SplitCloseTests.aLinksAddressIsOnItsOwnPage
- Show link address on hover off → nothing shows in that corner while pointing at a link; the choice is kept.
  Test: AppearanceSwitchesTests.offNoLinkAddressShowsAndTheChoiceIsKept
- Shorter floating sidebar, off by default → the sidebar that comes out over the page while hidden runs the window's height, a frame's inset from its edges.
  Test: AppearanceSwitchesTests.theFloatingSidebarIsFullHeightUntilTurnedOn
- Shorter floating sidebar on → it's two thirds of the window's height with a sixth free above and below, the same card; docked, it runs the window's height. It comes and goes as before. With the address bar above the page the traffic lights stay in the bar; without it they come out in its top row, as in the full-height one, and go with it.
  Test: AppearanceSwitchesTests.onTheFloatingSidebarIsTwoThirdsHighInTheMiddle
  Test: TrafficLightTests.theShorterCardBringsTheLightsOutWithIt
- Shorter floating sidebar → the choice is kept.
  Test: AppearanceSwitchesTests.theShorterFloatingSidebarIsKept
- Tabs label, New Tab row (specs/tabs.md), Address shows, Address bar width and Star in the address (specs/address-bar.md) → each starts as Zigzag has always been, changes every window at once, turns up in Find a setting, and travels with Settings in iCloud sync and backups.
  Test: AddressOptionsTests.theChoicesTravelAndStartAsTheyWere
  Test: TabListOptionsTests.theChoicesTravelAndStartOn
- Address bar above the page Off, Autohide or Always (specs/address-bar.md) → Off keeps the address in the sidebar
  with no bar to collapse or pull out; Autohide and Always put it above the page. Dragging the bar's grip can
  collapse it in either placement, and pulling it back returns to the same choice; choosing a placement here
  clears the collapsed bar.
  Test: TopBarTests.settingsAddressPlaceRestoresAndClearsTheCollapsedBar
- While the Address bar above the page is collapsed, its windowed top-edge peek follows the same placement choice:
  Always and Hide automatically offer it; Off does not. In full screen and The Whole Screen the native title bar or
  menu bar is used instead.
  Test: TopBarTests.topBarPeekIsOfferedOnlyForCollapsedInUseWindows
  Test: TopBarTests.topBarPeekPullsTheCollapsedBarBackOut
- Keeping the top bar hidden after a collapse (specs/address-bar.md) → Settings › Appearance › Address bar above
  the page shows Off and the address stays in the sidebar; it stays Off until Always or Hide automatically is
  chosen, and changing Top bar size does not bring the bar back.
  Test: TopBarTests.settingsAlwaysAndHideAutomaticallyClearKeepHiddenButSizeDoesNot
- Top bar size Full or Compact (specs/address-bar.md) → changes every window at once, the Settings control follows changes from elsewhere, the grip at the bar's bottom edge names the current size, and the choice travels with Settings in iCloud sync and backups.
  Test: SettingsPageTests.topBarSizeSettingFollowsAndTravels
  Test: TopBarTests.theGripIsASliderBetweenTwoSizes
- Search on the empty page (specs/tabs.md) → off until turned on, turns up in Find a setting, and travels with Settings in iCloud sync and backups.
  Test: EmptyPageSearchTests.theChoiceTravelsAndStartsOff
- When the sidebar is closed → Hide it or Fold it to icons: what ⌃S, View › Hide Sidebar and the sidebar's toggle close
  it to (specs/sidebar-icons.md). Hide it until changed; the choice is kept.
  Test: SidebarIconsTests.theClosedFormIsHideUntilChangedAndKept
- Dark pages Off or When the Mac Is Dark → a page's light or dark (`prefers-color-scheme`) follows the Mac as it changes, in every tab, whatever the window's space.
  Test: DarkPagesTests.aPagesLightOrDarkFollowsTheMacLive
- Dark pages at work on a light page whose background fades when it changes → the page is dark from its first frame and stays dark, never flashing light; when a site fades from its dark theme to its light one, no white shows first. A slide or an opacity fade under way goes on while Zigzag looks at the page again, unless the site has just switched its theme.
  Test: DarkReaderTests.aLightPageThatFadesItsBackgroundStaysDark
  Test: DarkReaderTests.aSiteFadingToItsLightThemeIsNeverDrawnWhite
  Test: DarkReaderTests.aSlideGoesOnAsADarkenedPageIsLookedAt
- Dark pages at work on a dark page that animates its background to a light color → it's darkened as it turns light, before it's drawn white.
  Test: DarkReaderTests.aDarkPageAnimatedToLightIsNeverDrawnWhite
- A site switches its own theme with dark pages off → its fades run as it made them. The bar above the page turns at once to the color a background is fading to; where the site fades a custom property instead, the bar ends on the color the page ends on.
  Test: DarkReaderTests.aSitesOwnFadesRunWithDarkPagesOff
  Test: DarkReaderTests.theBarEndsOnTheColorAFadedPropertyEndsOn
- Back or Forward to a page whose light or dark differs from the page you were on → the bar above the page takes the color of the page you're back on, a picture opened on its own too.
  Test: DarkPagesTests.aPageYouGoBackToSaysItsLookAgain
- Dark pages at work on a site seen dark on its own before → the bar above the page has the site's own dark from the moment its page starts, never Zigzag's gray first.
  Test: DarkPagesSeenTests.aSiteSeenDarkSaysItsOwnDarkFromTheStart
- A page shorter than the window whose body is dark → counts as dark on its own: its background is drawn over the whole window.
  Test: DarkPagesTests.aShortPagesBackgroundCountsForTheWholeWindow
- Reduce motion while the Mac's own Reduce motion is on → shown on, can't be turned off, with a line saying the Mac's setting is on; Zigzag's own choice is kept for when the Mac's is off.
  Test: SettingsLayoutTests.reduceMotionShowsTheMacsSettingOn
- Dock icon follows the space, off by default → Zigzag's icon in the Dock and ⌘Tab stays as it is. The choice is kept, and travels with Settings in iCloud sync and backups.
  Test: AppIconTintTests.offByDefault
  Test: AppIconTintTests.theChoiceIsKeptAndTravels
- Dock icon follows the space on → the icon takes the hue of the space in front: the key window's, a Mini's or an installed app's included; with none of them key (Zigzag behind another app, or a private window in front), the window focused last; once that one closes, the first window. The icon's navy becomes the space's accent color, lifted for golds and oranges so they never read as olive or brown; its pale ribbon stays pale. A space without a hue (Sky, Graphite, the neutrals) keeps the normal navy icon. Private windows never change it.
  Test: AppIconTintTests.theKeyWindowThenTheLastFocusedThenTheFirst
  Test: AppIconTintTests.aPrivateWindowHasNoSayInTheIcon
  Test: AppIconTintTests.aSpaceWithNoHueKeepsTheNormalIcon
  Test: AppIconTintTests.goldsAndOrangesAreLiftedOutOfOliveAndBrown
  Test: AppIconTintTests.theIconsNavyBecomesTheSpacesAccent
- The icon changes only when the hue in front does: switching tabs in a space sets nothing, and an icon made for a hue is kept and reused.
  Test: AppIconTintTests.aChangeOfSpaceSetsTheIconOnce
- At launch, before any window has the keyboard → the icon is the space's of the window in front.
  Test: AppIconTintTests.atLaunchTheIconIsTheFrontWindows
- A download's progress bar on the Dock icon, then done → the bar is drawn over the space's icon, and that icon stays once the bar goes, whatever the space changed to meanwhile.
  Test: AppIconTintTests.theIconComesBackAfterADownload
- The Dock loses the icon some other way → it's set again the next time a window comes to the front or the space changes.
  Test: AppIconTintTests.anIconTheDockLostIsSetAgain
- Dock icon follows the space turned off, or Zigzag quitting → the normal icon comes back. Only the running app's icon changes; the icon of Zigzag on disk is never written.
  Test: AppIconTintTests.turningItOffPutsTheNormalIconBack
  Test: AppIconTintTests.quittingPutsTheNormalIconBack

## Number shortcuts
- Settings › Tabs › Moving Around › ⌘1–⌘9 count only open tabs → off by default. Find a setting finds it by “cmd+1” or “number shortcuts”. The choice travels with Settings in iCloud sync and backups.
  Test: SettingsSearchTests.numberShortcutsCanSkipUnopenedPages

## Mouse wheel
- Smooth scrolling with a mouse wheel in Settings › Tabs, off by default → a wheel that clicks scrolls as in Safari: 40 points a click, at once, one wheel event for the page.
  Test: WheelGlideTests.offAWheelScrollsAsItAlwaysHas
- Smooth scrolling with a mouse wheel on → each click scrolls 20 points, half as far, gliding there over about 140 ms, slowing as it arrives; the page hears it as a few pixel wheel events that add up to the same.
  Test: WheelGlideTests.onANotchGlidesHalfAsFarOverFrames
  Test: WheelGlideTests.aNotchEasesOutAndArrivesExactly
- Clicks in a row → one glide that carries on from where the last one was going, never back; a click the other way drops what was left. Spinning faster still goes further, by as much as the wheel says.
  Test: WheelGlideTests.notchesInARowMakeOneLongerGlide
  Test: WheelGlideTests.notchesInARowAddUpAndTurningBackDropsTheRest
  Test: WheelGlideTests.aFastSpinStillGoesFurther
- The glide scrolls what's under the pointer, as a click does: a scrolling box or a frame, else the page; sideways and Shift with the wheel the same.
  Test: WheelGlideTests.theScrollerUnderThePointerScrolls
  Test: WheelGlideTests.sidewaysToo
- A page that keeps the wheel for itself (a map, an editor, `preventDefault`) → it gets every step and nothing scrolls.
  Test: WheelGlideTests.aPageThatKeepsTheWheelGetsItAndNothingScrolls
- Reduce Motion on, the Mac's or Zigzag's own → each click takes the shorter step at once, no glide.
  Test: WheelGlideTests.reduceMotionTakesTheShorterStepAtOnce
  Test: WheelGlideTests.zigzagsOwnReduceMotionStopsTheGlideToo
- A trackpad or Magic Mouse → scrolls, swipes and pinches as before, on or off; the sidebar's own scrolling and its sideways switch between spaces are left alone.
  Test: WheelGlideTests.aTrackpadIsLeftAlone

## Tab sleep
- Settings › Tabs › Background Tabs → Put tabs to sleep after, a menu of 15 Minutes, 30 Minutes, 1 Hour, 2 Hours, 4 Hours and Never, 1 Hour until you choose (specs/tabs.md, Sleeping). The choice is kept, and Find a setting finds the row by sleep, suspend, memory, unload and discard.
  Test: TabSleepSettingTests.anHourUntilChosen
  Test: TabSleepSettingTests.theChoiceIsKeptAndReadBack
  Test: TabSleepSettingTests.theRowIsInTabsAndFoundByItsWords

## Mini player
- Settings › Tabs › Mini player → Floating or In the Sidebar, the same choice as the mini player's dock button and its now-playing row's, in every window; Floating until you choose. Nothing else changes it: not dragging the mini player, not a hidden or short sidebar, where the video floats for the time. Chosen here with a video in the mini player → it moves there at once; chosen on the player or its row → Settings shows it.
  Test: MiniPlayerDockTests.theSettingIsTheSameChoiceAsTheDockButton

## Installed Apps
- Open an installed app whose bundle was moved or deleted, or which won't start → a sheet says it couldn't open, naming the app, with Reinstall and Show in Finder instead of nothing; Reinstall makes the app again in its folder and opens it, Show in Finder shows the app or its folder.
  Test: WebAppTests.openingAnAppThatCantBeOpenedSaysWhy
- Reinstall an app → keep its icon if intact. If the app is gone or the icon is damaged, look up the site's icon again and use the app's initial only if none is found.
  Test: WebAppTests.reinstallKeepsTheAppsIcon
  Test: WebAppTests.reinstallReplacesMissingOrDamagedIcon
  Test: WebAppTests.incompleteIconIsNotReused
- Open on an app whose window is already open → the window comes forward at once.
  Test: WebAppTests.openBringsAnOpenAppForwardAtOnce
- An installed app's small app asks Zigzag for its window with a `zigzag-webapp:` link whose id is percent-encoded as one path part, and only opens it with a Zigzag whose bundle id, code signature and recorded signing team check out.
  Test: WebAppTests.launcherLinksEscapeTheIDAsOnePathPart
  Test: WebAppTests.hostMustBeValidlySignedWithTheRecordedBundleID
- An installed app on a disk that isn't connected → it stays in Settings › General › Installed Apps and in what's saved, marked On a disk that isn't connected, with Open and Show in Finder off until the disk is back.
  Test: WebAppTests.anAppOnADiskThatIsntConnectedStaysListed
- A folder of apps linked to a disk that isn't connected, like ~/Applications on an external disk → its apps count as on that disk and stay listed.
  Test: WebAppTests.aFolderLinkedToADiskThatIsntThereCounts
- A disk connected or ejected → the list updates at once; an app back on its disk works again.
  Test: WebAppTests.connectingOrEjectingADiskUpdatesTheList
- An installed app deleted from a disk that is connected, or from the startup disk → it leaves the list the next time Settings shows it.
  Test: WebAppTests.anAppGoneFromAConnectedDiskLeaves
- Delete the profile an app was installed from → its window, if it's open, loads its page again on the first profile at once, as tabs do, and the app opens there from then on, in the space it was installed from while that's there. Its window keeps the keyboard in the page. Apps from other profiles stay as they are.
  Test: WebAppWindowTests.anAppOpenFromADeletedProfileMovesToTheFirst
- That app's page has changes it may lose → once Delete Profile is confirmed, it asks “Leave this page?”; Stay keeps the profile and the page, Leave goes on.
  Test: LeavePageTests.deletingAnInstalledAppsProfileAsksAndStayKeepsIt

## Updates
- An update downloaded on its own that macOS won't install without an administrator's password (a standard account, or a Zigzag.app that isn't yours to change) → the update card offers it with Update and Skip, and the password is asked for only after Update or Check for Updates….
  Test: UpdateReadyTests.anUpdateThatNeedsAPasswordWaitsForAClick
- Beta updates turned off with a beta downloaded or waiting to install → the beta and its card go, and quitting doesn't install it; a stable version that's waiting stays, and one that gave way to a beta is offered again. A version skipped before stays skipped, and the beta comes back if betas are turned on again.
  Test: UpdateReadyTests.aBetaIsDroppedOnlyWhileBetasAreOff
  Test: PreviousAppTests.aDroppedBetaIsntLeftSkipped
  Test: PreviousAppTests.aStableVersionDroppedForABetaIsOfferedAgain
  Test: PreviousAppTests.whatYouSkippedSinceTheDropStays
- Check for Updates… with no window open → a window opens with your tabs, and the answer shows in it.
  Test: SessionSafetyTests.checkForUpdatesWithNoWindowOpenAnswersInOne
- Check for Updates… while Zigzag is already checking on its own → your check runs once that one ends, and "Checking for updates…" stays until it answers.
  Test: UpdateReadyTests.aBackgroundCheckEndingLeavesYoursWaiting
- An update you asked for is found, but its download or install fails → "Couldn’t update Zigzag. Try again later."; "Couldn’t check for updates" is only for a check that fails.
  Test: UpdateReadyTests.aFailedDownloadIsntCalledAFailedCheck
- Opened from the disk image or a download, then Move to Applications → the new copy is made and its signature checked, it takes the place of the Zigzag already in Applications, and that one goes to the Trash last. If any of it fails (a full disk, the disk image ejected), that Zigzag stays as it was and a toast says the move didn't happen.
  Test: MoveToApplicationsTests.aMoveReplacesTheZigzagInApplicationsOnceItsCopyIsVerified
  Test: MoveToApplicationsTests.aMoveWhoseCopyOrCheckFailsLeavesTheInstalledZigzag
  Test: MoveToApplicationsTests.aMoveThatCantFinishPutsTheInstalledZigzagBack

## Going back after an update
- An update about to install → the app it replaces is copied once to Previous in Zigzag's data folder, signature and all, replacing the copy from the update before: one copy (about 65 MB), left out of Time Machine, named without .app so macOS never opens it as a second Zigzag.
  Test: PreviousAppTests.keepsOneCopyPerBuildAndReplacesTheOlderOne
  Test: PreviousAppTests.anAppThatCantBeReadLeavesTheKeptOne
- Restore… in Settings › General, with the app this version was updated from kept, and the newest backup the one made as Zigzag updated from it → the sheet asks Go back to <version>?, with Go Back and Restart and Restore Data Only; Restore Data Only does what Restore… always did. An app kept from further back, or a newer backup from another version, isn't offered; Restore… is then as before.
  Test: PreviousAppTests.goingBackNeedsAnOlderAppAndItsBackup
  Test: PreviousAppTests.goingBackIsOnlyToTheVersionJustLeft
  Test: PreviousAppTests.aNewBuildNotesTheBuildItReplaced
- Go Back and Restart → no update check starts meanwhile; the kept app replaces this one in one step and Zigzag restarts in it, with the data it had when Zigzag last updated from it put back and the data from now kept in a backup. The app it replaced becomes the kept copy until the next update.
  Test: PreviousAppTests.swapPutsTheKeptAppInPlaceInOneStep
  Test: PreviousAppTests.goingBackPutsBackTheDataFromBeforeTheUpdate
  Test: PreviousAppTests.theBackupAskedForIsNeverPruned
- Going back that can't finish (not enough free space for the data's backups and the app's copy, the copy isn't signed as this Zigzag, the app's folder can't be written, an update is coming in, before or during the copy) → the app is put back as it was, nothing is restored, and a sheet says why.
  Test: PreviousAppTests.goingBackNeedsRoomForTheDataAndTheCopy
  Test: PreviousAppTests.aCopyThatFailsTheCheckLeavesTheAppAsItWas
  Test: PreviousAppTests.aFolderThatCantBeWrittenLeavesTheAppAsItWas
  Test: PreviousAppTests.unswapPutsTheAppBackAsItWas
- A restore asked for before restarting that can't run (no backup of the data now could be made) → the data stays as it was, and a toast says so once a window is up.
  Test: PreviousAppTests.aRestoreWithoutABackupOfNowLeavesTheData
- Launch after a going back was cut short → its copies beside the app, by their own names and only Zigzag's, are removed.
  Test: PreviousAppTests.leftoversBesideTheAppAreClearedOnlyIfTheyreZigzags
- After going back → background checks skip the version left, as Skip This Version does; a newer version still installs, and Check for Updates… still finds the one left.
  Test: PreviousAppTests.goingBackSkipsTheVersionLeft
