# Sidebar from the screen edge

Settings › Sidebar › Sidebar from the screen edge (#363).

## The switch
- A new install → the switch is off, and nothing watches the pointer.
  Test: EdgeSidebarTests.theSwitchIsOffUntilTurnedOn

## Limiting it to its window's Space
- Settings › Sidebar › Show the screen-edge sidebar only on its window’s Space is off at first → the screen-edge sidebar comes out over another app on every Space, including when its browser window is hidden, minimized, on another Space or on another display.
  Test: EdgeSidebarTests.theSpaceOnlySettingIsOffUntilTurnedOn
  Test: EdgeSidebarTests.withNoBrowserWindowHereTheDefaultFallsBackAndScopeShowsNothing
- That setting is on → it comes out only on the Space and display its browser window is on: the window is visible, on the active macOS Space, and has at least 44 points of both its width and height on the display whose edge is used. A window spanning displays counts on both; a one-point overlap does not.
  Test: EdgeSidebarTests.onlyAWindowVisiblyHereCountsAsOnTheActiveScreen
  Test: EdgeSidebarTests.aBrowserParkedOnAnOffscreenDisplayDoesNotCountAsHere
  Test: EdgeSidebarTests.aWindowCountsOnEachDisplayItHasEnoughVisibleAreaOn
- Either way, with more than one browser window → the sidebar is the most recently focused window visibly on the Space and display at the pointer. If there is no browser window there, the default uses the last focused one; the setting on brings out nothing.
  Test: EdgeSidebarTests.theMostRecentWindowHereComesBeforeTheLastFocusedWindowElsewhere
  Test: EdgeSidebarTests.withNoBrowserWindowHereTheDefaultFallsBackAndScopeShowsNothing
- With the setting on, the browser window leaves the display while the panel is out → the panel goes. With it off, the panel stays.
  Test: EdgeSidebarTests.theScopedPanelClosesWhenItsBrowserLeavesTheDisplay
  Test: EdgeSidebarTests.theAllSpacesPanelStaysWhenItsBrowserLeavesTheDisplay

## Bringing it out
- With another app in front, push the pointer against the screen's edge on the sidebar's side and rest a moment → the sidebar of the most recent browser window on that Space and display comes out over that app.
  Test: EdgeSidebarTests.onlyThePointerPushedAgainstTheSidebarsEdgeOpensIt
- The last window in front is a private window or the AI Apps window, shown or hidden → the sidebar that comes out is your last other window's.
  Test: EdgeSidebarTests.theAIAppsWindowNeverHasTheEdgesSidebar
- A Zigzag Mini or an installed app in front → it comes out over it as over another app, with the last browser window's sidebar, and the Mini or app keeps the keyboard until the panel is clicked.
  Test: EdgeSidebarTests.itComesOutOverAMiniOrAnInstalledApp
- Any other Zigzag window in front, like a browser window, or a mouse button held down → it doesn't come out.
  Test: EdgeSidebarTests.itComesOutOnlyOverAnotherAppWithNoButtonDown
- The pointer in a screen corner, over the menu bar or over a Dock at the bottom → it doesn't come out.
  Test: EdgeSidebarTests.theCornersMenuBarAndBottomDockAreLeftToMacOS
- The edge leads onto another display → it doesn't come out there.
  Test: EdgeSidebarTests.anEdgeSharedWithAnotherDisplayIsAWayAcross
- The Dock, or Stage Manager's strip, is on the sidebar's side → that edge never brings it out.
  Test: EdgeSidebarTests.theDockAndStageManagerKeepTheirSide
- Settings › Sidebar › Shorter floating sidebar on → the card is two thirds of the screen's visible height with a sixth free above and below, as the floating sidebar in a window; off, it runs the visible height, a frame's inset from its edges. A page out beside it is as tall as the card.
  Test: EdgeSidebarTests.theCardFollowsShorterFloatingSidebar

## Using it
- It shows the spaces, favorites, tabs and what's playing, without the address row; rows and tiles don't drag out of it.
  Test: EdgeSidebarTests.theEdgesSidebarIsAListWithoutTheAddressRow
  Test: EdgeSidebarTests.aTileInThePanelIsNotPickedUp
- Its rows and buttons light up under the pointer with the other app still in front.
  Test: EdgeSidebarTests.itsControlsAnswerHoverWithAnotherAppInFront
  Test: EdgeSidebarTests.aTilesCloseButtonAnswersHoverWithAnotherAppInFront
- Click a tab, a favorite or a menu item other than the +'s below → the panel goes and the browser window comes forward and does it there.
  No test yet.
- New Tab, or its shortcut (⌘T, or the keys Settings › Shortcuts gives it) with the panel clicked into → the command bar opens over the screen the panel is on, and the browser window stays where it was. A result chosen in it opens in the browser window as usual.
  Test: EdgeNewTabTests.thePlusMenusNewTabOpensTheSameBarInThePanel
  Test: EdgeNewTabTests.theBarMakesThePageInTheSpaceThePanelShows
  Test: EdgeSidebarTests.newTabInThePanelFollowsItsShortcut
- Double-click empty space below the tabs → New Tab there, as above. Click the profile's name beside the space's → the panel goes and Settings › Profiles opens in the browser window.
  Test: EdgeNewTabTests.aDoubleClickInThePanelOpensItsBarAndTheProfilesNameLeavesIt
- Click the dot of the space you're in, or Edit Space in a dot's menu → the space's editor stands just above that dot, in the panel.
  Test: EdgeSidebarTests.theSpacesDotClosesItsEditorInThePanel
- ⌘Z and ⇧⌘Z with the panel clicked into → what was last done in the sidebar is undone, or done again, as in the window; the panel stays out.
  Test: EdgeSidebarTests.undoInThePanelTakesBackWhatWasDoneThere
- Drag a space's key along its bar, or VoiceOver's Move Left and Move Right on it → the space moves there, as in the window, one ⌘Z.
  Test: EdgeSidebarTests.aSpacesKeyMovesTheSpaceFromThePanel
- The +'s New Folder, New Live Folder or New Space → done in the panel: the folder's name ready to type in its list, the live folder's sheet or the space's editor over it, and the browser window stays where it was.
  Test: EdgeSidebarTests.thePlusMenuIsDoneInThePanel
  Test: EdgeSidebarTests.sheetsAndEditorsFitThePanelsCard
- Choose from a dropdown in that sheet or editor, like how many pages a live folder shows or a space's Profile → the sheet or editor stays open in the panel with what you typed, and the browser window stays where it was. A question the choice asks, like moving the space to another profile, opens over the panel.
  Test: EdgeSidebarTests.aDropdownInThePanelsSheetKeepsTheSheet
  Test: EdgeSidebarTests.theProfileMenuInThePanelAsksOverIt
- Drag the sidebar’s header or empty space → the panel stays fixed at the screen edge.
  Test: EdgeSidebarTests.draggingTheSidebarMovesOnlyABrowserWindow
- Its Downloads button → the list opens in the panel, over the sidebar's lane, and the panel stays out.
  Test: EdgeSidebarTests.downloadsOpenOverThePanel
- Clicked into, the menu bar's keys work in it: ⌘W closes the tab whose row is lit and ⌘R reloads it, with the panel still out; a key the window does, like ⌘L, brings the browser window forward to do it there.
  Test: EdgeSidebarTests.theMenuBarsKeysActOnThePanelsBrowser
- The pointer moves off it, Esc, another app or another Space → it goes back. Closing it by the pointer leaving, Esc or a click beside the card gives the keyboard back to the app that was in front when the panel came out, even after the panel or its page was clicked; another app or another Space already has it.
  Test: EdgeSidebarTests.thePanelRunsDownTheScreensEdgeAndStaysWhileThePointerIsOnIt
  Test: EdgeSidebarTests.escClosingThePanelGivesTheKeyboardBack
  Test: EdgeSidebarTests.escClosingTheFocusedPanelGivesTheKeyboardBack
  Test: EdgeSidebarTests.clickingBesideTheCardGivesTheKeyboardBack
- The same with the page clicked into → the browser window stays where it was as the page goes.
  Test: EdgeSidebarTests.thePanelHoldsThePagesKeyboardAsItGoes

## The preview
- Rest the pointer on a tab's row → its page comes out beside the sidebar, in the same Zigzag Mini that opens over a page, as tall as the sidebar and a third of the screen wide. The sidebar keeps its width and place, and the page is laid out once, at that size.
  Test: EdgeSidebarTests.aPreviewWidensThePanelBesideTheSidebar
  Test: EdgeSidebarTests.aTileGroupPreviewStartsAtThePagePillSize
- It is the row's own page, still in the browser's list: closing the preview gives the page back to its tab, and the preview has no space chip to move it with.
  Test: InPageMiniHostTests.theEdgePreviewBorrowsTheRowsLivePage
  Test: InPageMiniHostTests.aBorrowedPreviewKeepsTheSpaceChipHidden
- Move across a split's or tile group's parts → each part's page comes out as the pointer reaches it.
  Test: EdgeSidebarTests.aMultiPageRowReportsThePartUnderThePointer
- Rest on a favorite's tile or a pinned tab's tile → its page comes out just as a row's does; on a split's or tile group's tile, the part under the pointer, each part's page as the pointer reaches it.
  Test: EdgeSidebarTests.aPinnedTileBringsOutItsPage
  Test: EdgeSidebarTests.aFavoriteTileBringsOutItsPage
  Test: EdgeSidebarTests.aFavoriteTileInPictureInPictureWaitsForThePageReport
  Test: EdgeSidebarTests.aMultiPageTileReportsThePartUnderThePointer
- Cross from one row to the next, however slowly, or rest on the gap between them → the page stays out; the row the pointer rests on is the one whose page comes out.
  Test: EdgeSidebarTests.aCrossingBetweenRowsKeepsThePage
- A row whose page is asleep or not loaded yet → a card with its name and why it isn't running, in the page's place. Resting on it never wakes the page.
  Test: EdgeSidebarTests.anAsleepRowShowsItsCardAndStaysAsleep
- An open pinned tab that is asleep → its existing tab's card, never the unloaded-pin preview; the browser's list is unchanged.
  Test: EdgeSidebarTests.hoveringAnOpenSleepingPinnedPageKeepsItsTab
- A pinned tab with no live tab, as a row or tile → a not-loaded card with its saved page, in the page's place, without loading it or adding a tab to the browser. Clicking the card loads it in the panel, Open in Zigzag opens the real pinned tab in the browser, and closing the preview leaves the browser's list unchanged.
  Test: EdgeSidebarTests.hoveringAnUnloadedPinnedPageShowsItsClickableCard
  Test: EdgeSidebarTests.anUnloadedPinnedTileOffersItsNotLoadedCard
  Test: EdgeSidebarTests.openInFromAnUnloadedPinnedPreviewOpensItsRealPin
- Its toolbar → no space chip either; expanded into a Zigzag Mini of its own, it has one (#1057).
  Test: EdgeSidebarTests.anUnloadedPinPreviewHasNoSpaceMenuUntilExpanded
- A pinned split's part whose page isn't running → its saved card rather than the open half or a tab riding beside it.
  Test: EdgeSidebarTests.aPinnedSplitRowReportsThePartUnderThePointer
- Click that card → the page wakes in the card's place, in the panel, with the keyboard: the panel stays out and the browser window is left where it was. Resting on the card still never wakes it; only a click does.
  Test: EdgeSidebarTests.clickingAnAsleepCardWakesItInThePanel
- The pointer near the top of any of these cards → the page's toolbar comes down over it, as over a page. A press on the toolbar never counts as a click on the card (#1057).
  Test: EdgeSidebarTests.theToolbarComesDownOverAnAsleepCard
- Reload, Back, Forward or a new address on the toolbar over a card → the page comes out in the card's place and does it there, as a click on the card brings it out: never unseen behind the card. A choice in Site Controls that loads the page again brings it out the same way. Back is the page's own: it never closes the tab in the browser window.
  Test: EdgeSidebarTests.theToolbarOverACardBringsThePageOut
  Test: EdgeSidebarTests.backOverAnAsleepCardGoesBackThere
  Test: EdgeSidebarTests.siteControlsOverACardBringThePageOut
  Test: EdgeSidebarTests.theToolbarOverAPictureInPictureCardWaitsForItToEnd
  Test: EdgeSidebarTests.theToolbarOverAPictureInPictureCardWaitsForThePageReport
- A page out beside the sidebar, or in a Mini → it doesn't sleep, unseen for long, short of memory or busy; one that goes to sleep anyway shows that card, never an empty page.
  Test: EdgeSidebarTests.aPreviewedPageStaysAwakeAndShowsItsCardIfItSleeps
- A page out there → its tab is never archived either, and once it's put away, its time to sleep counts from then. If you clicked into it, or it was out for five seconds, it was used: the Archive, Clear and its row's fading go from then too. A card isn't its page: resting on one changes none of this.
  Test: EdgeSidebarTests.aPageOutInThePanelIsntArchivedAndCountsAsSeen
  Test: EdgeSidebarTests.aPageThePointerOnlyPassedIsntUsed
  Test: EdgeSidebarTests.aCardInThePanelIsntSeeingItsPage
- A row of Zigzag's own pages, like Settings, History or Archive → its page comes out beside the sidebar like any other, Settings with its own view; a click opens it in the browser window.
  Test: EdgeSidebarTests.zigzagsOwnPagesPreviewLikeAnyPage
- A row with no page, like a new tab's → nothing comes out beside the sidebar, and a page already out folds back.
  Test: EdgeSidebarTests.aRowWithNoPagePutsThePageAway
- Resting the pointer on a row or tile never starts or stops a page's media.
- A row whose video is in Picture in Picture → its card, as a sleeping tab's, and the floating video keeps playing. Moving off it, or putting the card away, leaves the video as it was.
  Test: EdgeSidebarTests.aPageInPictureInPictureShowsItsCardAndKeepsPlaying
- Click that card → Picture in Picture ends first, while the page is still in the browser window; WebKit's completion alone isn't enough, the page's own report that it has ended is what lets the page come out in the card's place. When it folds away the page returns to its tab, and Picture in Picture can be started again. If Picture in Picture doesn't end within two seconds, the card stays and the page isn't moved.
  Test: EdgeSidebarTests.clickingAPictureInPictureCardEndsItBeforeThePageMoves
  Test: EdgeSidebarTests.aCompletionBeforeThePageSaysItEndedDoesNotMoveThePage
  Test: EdgeSidebarTests.aPageReportBeforeWebKitsCompletionMovesThePage
  Test: EdgeSidebarTests.aCompletionAloneNeverTakesThePage
  Test: InPageMiniHostTests.aPageInPictureInPictureIsBorrowedAfterItsPictureInPictureEnds
  Test: EdgeSidebarTests.theVideoStillDrawsAfterItsPictureInPictureEnds
  Test: EdgeSidebarTests.aPictureInPictureThatNeverEndsLeavesTheCard
  Test: EdgeSidebarTests.aCardPutAwayWhilePictureInPictureEndsNeverTakesThePage
- A row whose page is loaded but has never been shown in a window, like a link opened in a new tab → its card, so the page isn't made visible and nothing in it starts playing. Clicking the card brings the page out; from then on the row previews live.
  Test: EdgeSidebarTests.aPageNeverShownStaysUnseenUntilItsCardIsClicked
  Test: EdgeSidebarTests.aPageSeenBeforePreviewsLiveAfterAReload
- A preview whose page starts Picture in Picture while it is out → closing the preview ends it before the page goes back to its tab, waiting two seconds at most.
  Test: InPageMiniHostTests.aPictureInPictureStartedInThePreviewEndsBeforeThePageGoesBack
  Test: InPageMiniHostTests.aCompletionBeforeThePageSaysItEndedKeepsTheClosingPreview
  Test: InPageMiniHostTests.aPictureInPictureThatNeverEndsStillGivesThePageBack
- A row whose video is in full screen → nothing comes out beside the sidebar, and a page already out folds back; the page stays in the browser window and its video keeps playing.
  Test: EdgeSidebarTests.aPageInFullScreenStaysWhereItIs
- Click a row while its page is out → the panel and the page go, and the browser window comes forward with that tab, its page in the window.
  Test: EdgeSidebarTests.clickingAPreviewedRowShowsItsPageInTheWindow
  Test: InPageMiniHostTests.aBorrowedPageSelectedWhileOutComesBackToTheCard
- Esc → the page folds back and the sidebar stays out. The pointer off the panel → the page folds, and the panel goes
  back with it unless a menu, a sheet, a name being typed or a held button keeps it out.
  Test: EdgeSidebarTests.escPutsThePageAwayFirst
  Test: EdgeSidebarTests.thePanelStaysWideWhileThePageFoldsBack
  Test: EdgeSidebarTests.namingAFolderKeepsThePanelOut
  Test: EdgeSidebarTests.thePageStaysWhileThePointerIsOnThePanel
- Cross the panel slowly, rest below the rows, or reach for its Downloads, its + or a space's name → the page stays out. It shares the panel's lifetime: while the pointer is anywhere on the panel, the panel is not going anywhere, so neither is the page. Only leaving the panel lets it go.
  Test: EdgeSidebarTests.thePageStaysWhileThePointerIsOnThePanel
  Test: EdgeSidebarTests.aHoverRestCheckStopsWhenThePointerLeavesThePanel
- Switch spaces in the panel while a page is out → the page goes back to its tab at once, also one still folding back, and the sidebar stays out on the new space. A row of the space left never brings its page out again; resting on a row of the new space brings that row's page out.
  Test: EdgeSidebarTests.aSpaceSwitchPutsThePageAwayAndNeverShowsTheOldSpace
  Test: EdgeSidebarTests.aSpaceSwitchDuringTheFoldGivesThePageBackAtOnce
  Test: EdgeSidebarTests.aRestBegunBeforeASpaceSwitchShowsNothing
- The page's place stays out through the switch, with or without the keyboard: the new space's empty page stands in it, its color or picture and the wordmark, and a row's page comes out over it. Esc, a row with no page or the pointer off the panel puts it away as it would a page.
  Test: EdgeSidebarTests.aSpaceSwitchKeepsThePagesPlaceOnTheNewSpace
  Test: EdgeSidebarTests.theEmptyPageGoesAsAPageDoes
- Click the empty page after switching spaces → the panel takes the keyboard and the window behind it gets no click. Clicks outside the panel still reach that window.
  Test: EdgeSidebarTests.clickingTheEmptyPageLeavesTheKeyboardWithThePanel
  Test: EdgeSidebarTests.theEmptyPageBlocksClicksOnlyInsideItsFrame
- The × or a middle-click on a pinned tab's or favorite's tile → its page closes and the pin or favorite stays, as in the window's sidebar; on a split's or tile group's tile, the part under the pointer.
  Test: EdgeSidebarTests.aTilesCloseButtonAndMiddleClickCloseItsPage
- Close the tab whose page is out, by ⌘W in the panel, its row's ×, or from the window → the page folds back and goes. A rest begun on a row whose tab then closes brings nothing out, and a closed tab's page is never shown.
  Test: EdgeSidebarTests.closingThePreviewedTabPutsThePreviewAway
  Test: EdgeSidebarTests.closingASleepingPreviewedTabPutsItsCardAway
  Test: EdgeSidebarTests.aRestBegunOnATabThatClosesShowsNothing
  Test: EdgeSidebarTests.aClosedTabIsNeverPreviewed
- Put a page away while it is still coming out → it folds back from as far out as it is, without jumping to its full width first (#1057).
  Test: InPageMiniHostTests.anEdgePreviewClosedAsItOpensFoldsFromWhereItIs
- Rest on the same row again while its page is folding away → the new preview has the page, and the tab is never left without one.
  Test: InPageMiniHostTests.reopeningDuringTheFoldOutEndsTheOldBorrowFirst
- Click into the page → Zigzag comes forward, and the sidebar and the page stay out until the pointer leaves them.
  No test yet.
- The page clicked into, then Esc → the page folds back and the panel keeps the keyboard; the browser window stays where it was. The next Esc closes the panel and gives the keyboard back to the app that was in front before the panel came out.
  Test: EdgeSidebarTests.aPageFoldingBackGivesTheKeyboardToThePanel
  Test: EdgeSidebarTests.aPreviewClosedDuringActivationGraceKeepsThePanelOut
  Test: EdgeSidebarTests.aPageFoldingBackUnclickedLeavesTheKeyboard
  Test: EdgeSidebarTests.escClosingThePanelGivesTheKeyboardBack
- Keys pressed in the page clicked into → the page's own first: ⌘W puts it away, its tab still in the list, ⌘R reloads it and ⌘L edits its address. The browser's other keys do what they do in the panel.
  Test: EdgeSidebarTests.keysInThePreviewActOnThePanel
- ⌘T in the page clicked into → the page folds back and the command bar opens over the screen the panel is on, as ⌘T in the panel does; the browser window stays where it was.
  Test: EdgeSidebarTests.commandTInThePreviewOpensThePanelsBar
- The menu bar with the page clicked into → its tab and space items, like Next Tab, act on the page's browser, as their keys do; items about a page, like Save As or Bookmark, stay off, never acting on another tab. Expanded into a Mini of its own, it hands nothing to a browser window.
  Test: EdgeSidebarTests.thePreviewHandsUnansweredCommandsToItsPagesWindow
  Test: EdgeSidebarTests.thePreviewKeepsPageCommandsFromTheBrowser
  Test: EdgeSidebarTests.anExpandedPreviewHandsNoCommandToTheBrowser
- Search with… in the right-click menu of text selected in the page → a new tab behind it in the page's browser window, its row in the sidebar; the page stays as it is.
  Test: AppAndMiniLinkTests.searchingBesideTheEdgeSidebarOpensATabBehind
- A menu from the panel while a page is out → the page steps aside until the menu closes, so no part of the menu is under it.
  Test: EdgeSidebarTests.aMenuFromThePanelIsNeverUnderThePage
- Open in Zigzag in the page's strip → the browser window comes forward on that tab. Expand → the page leaves the list for a Zigzag Mini of its own, and the panel goes.
  Test: InPageMiniHostTests.openInZigzagGivesTheBorrowedPageBackToItsTab
  Test: EdgeSidebarTests.expandingTheEdgePreviewLeavesAnIndependentMini
- The page of an open pinned tab or favorite → its strip has no Expand: the page stays with its pin or favorite.
  Test: EdgeSidebarTests.expandIsOfferedOnlyWhereThePageCanLeave
- A page out beside the sidebar, or in the browser window behind it, that asks to be shown by itself, like a video's Return, while nobody has clicked into it → nothing comes forward: the browser window and Zigzag stay as they were. Only a click or a chosen action brings the browser forward.
  Test: EdgeSidebarTests.aPreviewedPageNeverBringsTheBrowserForwardByItself
  Test: EdgeSidebarTests.aCardPreviewNeverBringsTheBrowserForwardByItself
  Test: EdgeSidebarTests.aPictureInPictureCardNeverBringsTheBrowserForwardByItself
  Test: EdgeSidebarTests.aBookmarkPreviewNeverBringsZigzagForwardByItself
  Test: EdgeSidebarTests.aPageInTheBrowserWindowNeverBringsItForwardWhileTheEdgeSidebarIsOut
- Close a tab from it, or an extension closes one while it's out, and the page has changes it may lose → the page comes forward and asks “Leave this page?”, as anywhere else.
  Test: LeavePageTests.aPageClosedFromTheEdgeSidebarAsksInSight
- Extensions hear nothing of the preview: it is a tab the browser already has.
  Test: EdgeSidebarTests.thePreviewIsNoWindowForExtensions
