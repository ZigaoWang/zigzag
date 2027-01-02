# Tabs

## Closing
- ⌘W on a tab opened from another tab, before you switched tabs yourself → the next tab that opener opened, else the opener.
  Test: TabCloseSelectionTests.aLinkOpenedInFrontClosesBackToItsPage
  Test: EverydayFlowsTests.aLinkOpenedInFrontClosesBackToItsPage
- ⌘W on a tab you opened yourself (⌘T, New Tab), before you switched tabs → the tab you were on.
  Test: TabCloseSelectionTests.aNewTabClosesBackToTheTabYouWereOn
  Test: EverydayFlowsTests.commandTThenCommandWGoesBackToTheTabYouWereOn
- The same when the tab you were on is a pinned page, a favorite, a pin in a folder or a page of a split.
  Test: TabCloseSelectionTests.aNewTabClosesBackToThePinOrFavoriteYouWereOn
  Test: EverydayFlowsTests.commandTThenCommandWGoesBackToThePinOrFavoriteYouWereOn
- A tab back with ⌘Z or ⇧⌘T → as one you just opened: ⌘W before you switch goes back to the tab you were on.
  Test: EverydayFlowsTests.aReopenedTabClosesBackToTheTabYouWereOn
  Test: EverydayFlowsTests.aReopenedPinnedPageClosesBackToTheTabYouWereOn
  Test: TabCloseSelectionTests.reopenedTabsKeepWhereTheNewTabBeforeThemCameFrom
  Test: EverydayFlowsTests.commandTThenCommandWGoesBackToThePinOrFavoriteYouWereOn
- ⌘W on any other tab you switched to → the tab below, else the one above.
  Test: TabCloseSelectionTests.closingGoesToTheTabBelowNotTheOneYouWereOnBefore
  Test: EverydayFlowsTests.aLinkOpenedBehindThenClosedGoesToTheNext
- If that neighbor would wake a sleeping page, including a split partner, prefer a recent tab in the same space whose panes are already loaded and available here. Otherwise keep the neighbor (#1076).
  Test: TabCloseSelectionTests.closingAfterSwitchingBackSkipsASleepingNeighbor
  Test: TabCloseSelectionTests.closingDoesNotWakeASleepingSplitPartner
  Test: TabCloseSelectionTests.closingStillUsesTheNeighborWhenNoOtherPageIsAwake
  Test: SharedTabsTests.skippingASleepingNeighborDoesNotTakeAnotherWindowsPage
- ⌘W on a pinned tab or favorite → it unloads and stays; next time it opens fresh at its saved address.
  Test: TabCloseSelectionTests.closingAPinnedPageOrFavoriteUnloadsItAndKeepsIt
  Test: TabCloseSelectionTests.aClosedPinnedPageOrFavoriteStaysInTheSidebar
  Test: TabCloseSelectionTests.aClosedPinnedPageInAFolderOrSplitStaysInTheSidebar
  Test: PinnedGroupTests.aClosedPinStaysInAFoldedSectionUntilYouLeaveTheSpace
  Test: ShutFolderClosedPinTests.aClosedPageStaysUnderItsShutFolderUntilYouLeaveTheSpace
  Test: EverydayFlowsTests.aClosedPinnedTabStaysWhereItShows
  Test: EverydayFlowsTests.aClosedFavoriteStaysInFavorites
- ⌘W on a favorite that's open in another space too → you stay in the space you're in.
  Test: TabCloseSelectionTests.aFavoriteUsedInTwoSpacesClosesInTheSpaceYouAreIn
  Test: TabCloseSelectionTests.undoLeavesTheFavoriteYouAreOnInTheSpace
- Click × several times without moving the pointer → each click closes the tab now in that spot, even while the rows are sliding up.
  Test: EverydayFlowsTests.successiveCloseClicksReachTheNextRowWithoutMovingThePointer
- Double-click the × of the last tab in the list → only that tab closes: no new tab opens and the window isn't zoomed.
  Test: EverydayFlowsTests.aDoubleClickOnTheLastTabsCloseButtonOnlyClosesIt
- ⌘W on the last tab of a space → the space's most recent page, else the space shows empty.
  Test: TabCloseSelectionTests.closingTheLastTabGoesToTheSpacesRecentPageElseEmpty
  Test: EverydayFlowsTests.closingTheLastTabOfASpace
- The tab a space was on closes or leaves for another space while you're elsewhere → going back shows the space's most recent tab, and the empty page only when it has none left.
  Test: TabCloseSelectionTests.aSpaceWhoseTabLeftWhileYouWereElsewhereShowsItsMostRecent
- A space showing empty → its card has the space's color or picture with the ZIGZAG wordmark from the first frame, served as Zigzag's own page; a private window's card is the plain private one, never the space's picture.
  Test: ViewportPageTests.aPrivateWindowIgnoresTheSpace
  Test: ViewportPageTests.theMarkIsTheNativeMarksSize
- A space showing empty with no picture → its card has no ground of its own: the sidebar's surface shows through it, the same glass, blur and wash on clear glass and the same color frosted or solid, with no edge or shadow, so the two read as one surface; on see-through glass the wordmark takes the sidebar's plain ink.
  Test: PanelPolishShots.emptyWindowShowsTheSidebarsSurface
  Test: EmptyPageTests.aSpacesEmptyPageIsTheSidebarsOwnSurface
  Test: ViewportPageTests.onASeeThroughFrameThePageIsClearAndTheMarkTakesThePlainInk
- A space showing empty whose page macOS ends (low memory, a crash) → the native wordmark shows at once, and the page is served again.
  Test: ViewportPageTests.aBlankPageWhosePageStoppedShowsTheMarkAndIsServedAgain
- Close a tab → its page is let go at once, so WebKit can end its process; ⇧⌘T loads it again with its history.
  Test: PageReleaseTests.aClosedTabLetsGoOfItsPageAndItself
- Tabs opened and closed all day → each closed page goes whole, its scripts with it, so Zigzag's own memory stays flat; a pop-up keeps the scripts it shares with its opener until it closes too.
  Test: PageReleaseTests.closedTabsLetGoOfTheirPagesAndScripts
  Test: PageReleaseTests.aPopUpKeepsItsOpenersScriptsUntilItCloses
  Test: PerformanceBudgetTests.openingAndClosingFiftyTabsKeepsMemoryFlat
- A page with changes it may lose (a beforeunload handler, after you've clicked or typed in it) → a link, a reload or ⌘W asks “Leave this page?”; Stay keeps the page and its tab as they were, Leave goes on.
  Test: LeavePageTests.aLinkAsksAndStayKeepsThePageLeaveFollowsIt
  Test: LeavePageTests.commandWAsksAndStayKeepsTheTab
- A link, an address you type or Back from such a page to another site or an extension's page, in a pop-up too → it asks the same, once, also where the link opens a document or is sent on from there; Stay puts the page's own address back.
  Test: LeavePageTests.goingToAnotherSiteAsksAndStayKeepsThePage
  Test: LeavePageTests.goingToAnExtensionsPageAsksAndStayKeepsThePage
  Test: LeavePageTests.aDocumentOnAnotherSiteAsksOnce
  Test: LeavePageTests.goingToAnotherSiteAsksOnlyForAUsedPageWithChanges
  Test: LeavePageTests.loadsWaitForTheQuestionAlreadyUp
  Test: LeavePageTests.aPopUpGoingToAnotherSiteAsksAndStayKeepsItsPage
- An extension or an AppleScript closes a tab whose page has changes it may lose → the page comes to the front and asks “Leave this page?”; Stay keeps it. Any other page closes at once.
  Test: LeavePageTests.anExtensionOrScriptClosingAPageAsksFirst
- A page that takes a while to say whether it may close (busy, or paused in the background) → it still gets to ask, up to two seconds; after Stay it never closes, however busy the Mac.
  Test: LeavePageTests.aPageThatTakesLongerStillAsks
  Test: LeavePageTests.aSlowPageWithNothingToLoseCloses
  Test: LeavePageTests.aCloseAsWebKitsWaitRunsOutIsntTheAnswer
  Test: LeavePageTests.aCloseWhileAskingWaitsForTheAnswer
  Test: LeavePageTests.aCloseRightAfterStayIsWebKitsOwn
- Back in a tab a link opened, with nothing earlier in it (the button, its shortcut or a swipe), closes that tab → its page asks the same first; Stay keeps the tab where it was, in its split too.
  Test: LeavePageTests.backToTheOpenerAsksAndStayKeepsTheTab
  Test: LeavePageTests.backToTheOpenerFromAPageThatNeverAsksClosesAtOnce
- Close a window whose tabs close with it → each such page asks the same, one at a time, its tab brought to the front; Stay keeps the window open.
  Test: LeavePageTests.closingTheWindowAsksAndStayKeepsItOpen
- Quit an installed app from its Dock icon, or with Q in ⌘Tab, while its page would ask → its window comes forward and asks the same; Stay keeps it open and puts its Dock icon back. A page that doesn't ask closes at once.
  Test: LeavePageTests.quittingAnInstalledAppFromItsDockIconAsksAndStayKeepsItOpen
  Test: LeavePageTests.quittingAnInstalledAppWhosePageDoesntAskClosesIt
- Close a window with a Mini over its page, or a private window with Zigzag Minis or pop-ups of its own → they close with it, so their pages ask the same, the Mini over the page first; Stay on any page keeps the window open. With nothing to lose, all close at once.
  Test: LeavePageTests.closingTheWindowAsksTheMiniOverItsPageFirst
  Test: LeavePageTests.closingAPrivateWindowAsksItsMinisAndPopUps
  Test: LeavePageTests.aWindowWithNothingToLoseClosesAtOnceWithItsMini
- Open in New Tab in a pop-up window (its button, ⌘O or its address's menu), where the address loads again → a page with changes it may lose asks the same first; Stay keeps the pop-up and opens no tab.
  Test: LeavePageTests.openInNewTabFromAPopUpAsksAndStayKeepsIt
  Test: LeavePageTests.openInNewTabFromAPopUpWithNothingToLoseDoesntAsk
- Close several tabs at once (picked rows, Clear, Close Split View, Close Other Tabs, Close Tabs Below, Close Group, cards in the tab overview, a tab with tabs folded under it) → each such page asks the same, one at a time, its tab brought to the front; Stay keeps them all. After the last Leave they close as one ⌘Z, and the tab you were on is in front again if it stays, in the window you closed them from.
  Test: LeavePageTests.everyWayToCloseSeveralAsksAndStayKeepsThemAll
  Test: LeavePageTests.afterTheLastLeaveTheyCloseAsOneUndo
  Test: LeavePageTests.aTabMovedAwayWhileAPageAsksIsntGoneBackTo
  Test: LeavePageTests.aPageAskingInAnotherWindowGivesYoursBack
- Close a tab, several or their window again while a page among them still asks, on a tab you've left → that tab comes back to the front with its question; nothing closes until you answer.
  Test: LeavePageTests.closingAgainShowsTheQuestionStillWaiting
- Close a tab, its window or a pop-up, or quit, while its page already asks “Leave this page?” for a link or a reload, behind another tab too → that question comes to the front, and nothing closes.
  Test: LeavePageTests.aQuestionAlreadyUpShowsWhenItsTabCloses
  Test: LeavePageTests.aQuestionAlreadyUpKeepsItsPopUpOpen
- Close a tab, its window, a Mini or an installed app again another way, or quit, while the page is still deciding whether to ask → it asks once at most, and both go by the one answer.
  Test: LeavePageTests.aSecondCloseWhileAPageDecidesGetsTheSameAnswer
  Test: LeavePageTests.closingTheWindowWhileATabDecidesClosesBoth
  Test: LeavePageTests.removingTwiceWhileAPageDecidesIsOneUndo
  Test: LeavePageTests.leavingTheTabOfAMiniThatIsDecidingClosesIt
  Test: LeavePageTests.commandTTwiceWhileAMiniDecidesOpensTheBar
  Test: LeavePageTests.quittingAnInstalledAppThatIsClosingClosesIt
- Go to another tab or space while a page you closed, or went Back from, is still deciding, and it closes without asking → you stay where you went.
  Test: LeavePageTests.closingASlowPageLeavesYouWhereYouWent
  Test: LeavePageTests.backFromASlowPageLeavesYouWhereYouWent
- A page stops (a crash, low memory) while “Leave this page?” is up as it closes → the question goes, and its tab, window or pop-up stays, the page loading again.
  Test: LeavePageTests.aPageThatStopsWhileItAsksStaysOpen
  Test: LeavePageTests.aPageThatStopsWhileAMiniAsksFirstStaysOpen
  Test: LeavePageTests.aCloseAfterAQuestionIsCalledOffIsWebKitsOwn
- Close a page with its own alert, confirm or prompt up → the dialog goes unanswered, as with Cancel, and the page closes, or asks “Leave this page?” if it has changes it may lose.
  Test: LeavePageTests.aPagesOwnDialogsGoAsItCloses
  Test: LeavePageTests.aPopUpsOwnDialogsGoAsItCloses
- Remove an open pinned page or favorite, from its menu or with ⌘⌫ on picked rows and cards → its page asks the same first; Stay keeps it where it was, open.
  Test: LeavePageTests.removingAnOpenPinnedPageOrFavoriteAsksAndStayKeepsIt
- Undo the removal of a favorite, then edit its page, even if you first opened it after Undo → Redo asks before closing it. Stay keeps the page and leaves Redo available.
  Test: LeavePageTests.redoingRemovalAsksTheRestoredPage
- Undo deleting a selection of pins and tabs, then edit a restored tab → Redo asks before removing anything. Stay keeps the whole selection and leaves Redo available.
  Test: LeavePageTests.redoingMixedRemovalKeepsBothPagesAndRedoOnStay
- Open a selected pin while another selected page is asking to leave → Delete stops without closing the newly opened page or the rest of the selection.
  Test: LeavePageTests.deletingPickedRowsDoesNotCloseAPinOpenedDuringTheQuestion
- ⌘⌫ on a pinned page whose form is filled but not sent and another picked tab → it asks before either closes, and Stay keeps both. Redo asks again after editing the restored form since Undo, and Stay keeps the restored page and card.
  Test: LeavePageTests.commandDeleteWithAFilledPinnedFormAndTabAsksAndRedoAsksAgain
- A page that asks as it closes with the tab overview up → the overview goes and the page shows, with its question.
  Test: LeavePageTests.aPageThatAsksUnderTheOverviewShows
- ⌫ or ⌘W on a card in the tab overview → its tab closes and the arrow keys go on to the next card, or the one before at the end. Pressed again before its page has asked → no other tab closes.
  Test: TabSwitcherGridTests.closingACardMovesTheArrowKeysOn
  Test: LeavePageTests.closingACardAgainBeforeItsPageAsksClosesNothingElse
- Close Duplicates in the tab overview closes several tabs → “Closed *N* tabs” with Undo, as closing picked cards says; a single one goes quietly.
  Test: TabSwitcherGridTests.closingDuplicatesSaysHowManyWithUndo
- Close a card in the tab overview (⌫, ⌘W or its ×), the tab you're on or another → the overview keeps the keyboard: the arrows, ⌫, Esc and typing go on there, never to the page under it.
  Test: TabSwitcherGridTests.theOverviewKeepsTheKeyboardAsCardsClose
- Quit → each such page in any window asks the same; Stay calls the quit off, and after Leave the Quit key's own “Quit Zigzag?” isn't asked too, unless files are downloading. Never when the Mac logs out, restarts or shuts down, nor for an update's restart.
  Test: LeavePageTests.leavingAPageToQuitIsTheAnswerToQuitting
  Test: LeavePageTests.quittingAsksTheMiniOverAPageOnceBeforeTheTabs
  Test: LeavePageTests.aMiniThatAgreedToQuitAsksAgainWhenItCloses
- Press the Quit key with Ask before quitting on and pages open that go without asking (a beforeunload handler on a page you haven't used) → “Quit Zigzag?” is asked.
  Test: LeavePageTests.quittingPastAPageThatDoesntAskLeavesTheQuitKeyToAsk
- Press the Quit key with the window in the Dock and Ask before quitting on → the window comes back out to ask.
  Test: QuitDownloadsTests.theWindowThatAsksComesOutOfTheDock
- Press the Quit key with Ask before quitting on and no browser window in sight → a Zigzag Mini, an installed app's window or a pop-up in sight asks, if it has room, before a window comes out of the Dock. With no window at all, Zigzag quits. In an installed app's own window the Quit key still quits only that app.
  Test: QuitDownloadsTests.theQuitSheetFindsAWindowYouCanSee
  Test: WebAppWindowTests.appMenuBarQuitsAndHidesTheAppAlone
- A pop-up over an installed app's window in front, like a sign-in → the menu bar stays the app's, with the pop-up's own Find, Open in New Tab and Web Inspector, and the Close Tab and Close Window keys both close it.
  Test: WebAppWindowTests.aPopUpOverAnAppsWindowKeepsTheAppsMenus
  Test: WebAppWindowTests.aPopUpKeepsItsOwnCommandsInTheAppsMenus
  Test: WebAppWindowTests.aPopUpClosesWithTheKeysYouGaveCloseTabAndCloseWindow
- The Quit key there → only that app quits, and its pop-ups close with it; a page with changes it may lose asks first, and Stay keeps them all.
  Test: WebAppWindowTests.quittingFromAPopUpQuitsTheAppAlone
  Test: LeavePageTests.quittingAnInstalledAppFromItsPopUpAsksAndStayKeepsBoth
- Hide the app there → its window and its pop-ups go, and choosing the app again with its Dock icon or ⌘Tab brings them all back over the app you're in, in the same order, the pop-up you hid from in front.
  Test: WebAppWindowTests.hidingFromAPopUpHidesTheAppAndChoosingItBringsBothBack
  Test: WebAppWindowTests.hiddenPopUpsComeBackInTheirOrder
  Test: WebAppWindowTests.aHiddenAppComesBackOverTheAppInFrontWithItsPopUp
- Quit the app from its Dock icon, or with Q in ⌘Tab, while it's hidden that way → its hidden pop-ups close with it; a page with changes it may lose asks first, and Stay brings them all back.
  Test: WebAppWindowTests.quittingAHiddenAppFromTheDockClosesThePopUpsHiddenWithIt
  Test: LeavePageTests.quittingAHiddenAppFromItsDockIconAsksItsPopUpAndStayBringsBothBack
- Press the Quit key with another of Zigzag's questions up (Clear history, Restore…) → that one closes unanswered, as with Esc, and “Quit Zigzag?” is asked.
  Test: QuitDownloadsTests.quittingOverAnotherQuestionCancelsItAndAsks
- Press the Quit key again while “Quit Zigzag?” is up → Zigzag quits.
  Test: QuitDownloadsTests.theQuitKeyAgainQuits
- Close a tab whose page doesn't ask, or one you haven't used → it closes at once.
  Test: LeavePageTests.aPageThatNeverAsksClosesAtOnce
  Test: LeavePageTests.aPageNotUsedYetClosesWithoutAsking
- A reload, Back or Zigzag loading a page again (its tab woken or restored, or its process ended) that would send a form again → asks “Send the form again?” first, in tabs and pop-ups. Send Again goes on. Cancel, or Stop, sends nothing and leaves the page as it was; with no page there to leave, the error page is in its place, saying the form wasn’t sent again; its Try Again opens the address without the form. Going elsewhere takes the question away.
  Test: LeavePageTests.reloadingWhatAFormLedToAsksFirst
  Test: LeavePageTests.goingBackToWhatAFormLedToAsksFirst
  Test: LeavePageTests.stopOrGoingElsewhereTakesTheQuestionAway
  Test: LeavePageTests.aPageThatStoppedAsksBeforeItSendsItsForm
  Test: LeavePageTests.aSleepingTabAsksBeforeItSendsItsForm
  Test: LeavePageTests.aPopUpAsksBeforeItSendsItsFormAgain
- It asks while a PDF's viewer or Reader covers the page → the question is over that, Return and Esc answer it, and Cancel leaves the PDF or the article there. Close Reader meanwhile → the question is on the page.
  Test: LeavePageTests.callingOffBackLeavesAPDFInItsViewer
  Test: LeavePageTests.theQuestionShowsOverReader
- Another page arrives while the one before still asks something (a message, a sign-in, which certificate to use) → its question goes with it, and one waiting behind that is never shown, in tabs and pop-ups. A proxy's sign-in stays, as other pages wait on it.
  Test: DialogPasswordFixesTests.anotherPageTakesThePagesQuestionsAway
  Test: SiteSignInTests.aProxysSignInStaysForEveryPageWaiting
- Reload a page no form led to → it reloads, never asking.
  Test: LeavePageTests.aPageNoFormLedToReloadsWithoutAsking
- Tab pictures (for previews, the switcher and tabs asleep) kept in memory past each tab's own → under a budget of about twelve screenfuls, 48 to 192 MB, the latest kept; memory short, or Zigzag in the background for 10 minutes, lets them go, and each is read back from disk.
  Test: BookmarkFolderTests.tabPicturesInMemoryStayWithinTheirBudget
- The tab overview's own copies of the tabs' pictures → kept for its next open; memory short, or Zigzag in the background for 10 minutes, lets them go while it's closed, and the next open makes them again. A picture kept compressed keeps the card's copy it had.
  Test: TabSwitcherGridTests.theOverviewsPicturesGoWhenMemoryIsShortWhileItsClosed
  Test: BookmarkFolderTests.aPackedPictureKeepsItsCardsCopy
- Tabs' own pictures drawn ready (to stand in on a switch, a swipe or a preview) → under the same budget, the tabs pictured last kept; past it, the oldest out of sight keep theirs compressed, drawn again ahead of a swipe that shows it, and a switch to one shows the page's color first, as with no picture. The tab in sight, each space's chosen tab with the pages beside it, and the page that opened the tab in sight always keep theirs.
  Test: BookmarkFolderTests.tabsPicturedLastKeepTheirPictureDrawnWithinTheBudget
  Test: BookmarkFolderTests.picturePackingOnlyChecksWindowsWhileOverBudget
  Test: BookmarkFolderTests.eachSpacesChosenTabKeepsItsPictureDrawn
  Test: BookmarkFolderTests.theOpenerOfTheTabInSightKeepsItsPictureDrawn

## Reopening
- ⇧⌘T → whatever closed last comes back, app-wide: a tab, a tab of a closed window, or a whole window.
  Test: ReopenLastClosedTests.theLatestClosedComesBackFirst
  Test: EverydayFlowsTests.shiftCommandTBringsBackAClosedWindow
- ⇧⌘T for a tab → back in its own window, at its old place, split and group.
  Test: ReopenLastClosedTests.aClosedTabComesBackIntoItsWindow
  Test: EverydayFlowsTests.shiftCommandTBringsBackAClosedTabInItsPlace
  Test: EverydayFlowsTests.aReopenedTabClosesBackToTheTabYouWereOn
- ⇧⌘T for a tab of a closed window → it opens in the front window on its own.
  Test: ReopenLastClosedTests.aTabOfAClosedWindowComesBackOnItsOwn
- The last window closed and brought back by a click on the Dock icon → it's no longer among the closed windows, so ⇧⌘T and Recently Closed never open a second copy of it.
  Test: SessionSafetyTests.aWindowTheDockBroughtBackIsntReopenedAgain
- The same for one History › Reopen Last Session brings back; one that had more tabs when it closed stays among them, so none is lost.
  Test: SessionSafetyTests.aWindowReopenLastSessionBroughtBackIsntReopenedAgain
- Another window closed before that one → its tabs keep their pictures, for when it's reopened.
  Test: SessionSafetyTests.aWindowStillClosedKeepsItsTabsPictures
- With On launch set to Start Fresh, so do the tabs of the session History › Reopen Last Session brings back.
  Test: SessionSafetyTests.theSessionAFreshStartPassedOverKeepsItsTabsPictures
- ⇧⌘T after ⌘W on a pinned page or favorite → it loads again in its own row, at the page and history it had; opened from its row in between, it's back already and ⇧⌘T passes it over.
  Test: ReopenLastClosedTests.aClosedPinnedPageComesBackInItsPlace
  Test: EverydayFlowsTests.shiftCommandTBringsBackAClosedPinnedTabInItsRow
- Duplicate Tab in a tab's menu or the menu bar → the copy opens right under that tab, in its group if it's in one; with new tabs at the top or the bottom, it goes there. An extension's own page comes back at its address, without its history.
  Test: TabNavigationTests.aCopyGoesBesideItsOwnRow
  Test: TabNavigationTests.aCopyOfAnExtensionsPageHasItsAddress
- ⇧⌘T for a pinned page or favorite removed since it closed → back as a tab where a new tab opens, as Settings › Tabs says.
  Test: TabCloseSelectionTests.aClosedPinUnpinnedSinceReopensWhereANewTabWould
- Closed tabs kept for ⇧⌘T → the last 50, however each was closed, a split's half you were in included.
  Test: TabCloseSelectionTests.closingASplitsHalfKeepsToTheClosedTabLimit
- Tabs ⌘Z closes (after Open All in Tabs, Open in Split View) → closed tabs like any other: ⇧⌘T brings each back in its place, at the page it was on.
  Test: LinkListTests.theTabsUndoClosesReopen
- ⌘Z again once it has brought a closed tab back → the step before that is taken back too, as if the tab had never closed: a move, a pin, a favorite added or removed, a group, a split and its layout, an icon. ⇧⌘Z does each again.
  Test: SidebarRowMenuTests.theStepBeforeAClosedTabStillUndoes
  Test: SidebarRowMenuTests.aStepBeforeASplitCameBackStillUndoes
  Test: SidebarRowMenuTests.aSplitsLayoutAndATabsIconUndoAfterThePageCameBack
  Test: LinkListTests.redoAfterOneCameBackPutsThemAllBack
- Reopen a tab and open another page before undoing a pin → Redo pins the original tab and keeps both other pages open.
  Test: FieldUndoTests.redoingAPinAfterReopeningATabKeepsLaterPages
- ⌘Z in a page, or Edit › Undo → takes back what you typed there or the sidebar's last step, whichever came last; Edit names it. Never typing in a page you can't see. ⇧⌘Z does each again.
  Test: FieldUndoTests.undoNeverReachesTypingInAnotherTab
  Test: FieldUndoTests.undoAndRedoInAPageGoThroughItsTypingAndTheSidebarInTurn
  Test: FieldUndoTests.typingLeavesNothingOfTheSidebarsToRedo
  Test: FieldUndoTests.anotherPageInTheTabHasNoTypingToUndo
- Type in a page, go to another tab and come back → ⌘Z still takes back what you typed.
  Test: FieldUndoTests.undoNeverReachesTypingInAnotherTab
- A page's own script undoes → only typing in that page, never a step of yours in the sidebar.
  Test: FieldUndoTests.aPagesScriptNeverUndoesTheSidebar
- Undo in a toast (“Closed 12 tabs”) → takes back the change it tells of, alone. Something changed since → it says it can't; taken back already with ⌘Z → it does nothing.
  Test: FieldUndoTests.aToastsUndoTakesBackItsOwnChangeAlone
- A tab moved to another window, closed there and brought back with ⌘Z → ⌘Z again sends it back to the window and place it came from, in its split; ⌘Z in that window then takes back what you did there before.
  Test: SidebarRowMenuTests.aTabMovedToAWindowGoesBackAfterItClosedAndCameBack
- ⇧⌘T in an everyday window → never a private tab; private windows reopen only their own.
  Test: ReopenLastClosedTests.aPrivateTabNeverComesBackInAnEverydayWindow
- A space removed by sync, by restoring a backup or by ⌘Z → its open tabs close as closed tabs, so ⇧⌘T brings them back, as it does after deleting the space here.
  Test: SessionSafetyTests.aSpaceRemovedBySyncLeavesItsTabsToReopen
- The same → those closes stay on this Mac: sync never sends them, so a tab moved out of the space on another Mac before it was deleted stays open there.
  Test: SyncTabsHostTests.aSpaceRemovedElsewhereClosesItsTabsHereWithoutSendingCloses
- A View Source tab reloaded, slept and woken, duplicated, or closed and brought back → still the source it was opened with. A page of a local HTML file has a source too; where there is none, View Source is gray.
  Test: InternalPageTests.aSourceTabKeepsItsText

## Relaunching
- Quit and open again with On launch set to Continue Where You Left Off → sites' session cookies come back with the tabs, before any page asks for anything (YouTube's theater mode, sign-ins that use them).
  Test: SessionCookiesTests.onlySessionCookiesComeBackAsTheyWere
  Test: SessionCookiesTests.microsoftSignInCookiesComeBackFromWebKitAsTheyWere
  Test: SessionCookiesTests.theyreBackBeforeThePageAsksForAnything
- The same again and again, or when WebKit doesn't say which network process holds the cookies → they come back each time: the kept ones stay until a newer save writes over them.
  Test: SessionCookiesTests.theFileStaysUntilASaveReplacesIt
- A page sets a cookie after a quiet spell → it's kept within about 5 seconds, even if Zigzag then crashes; while pages keep setting them (a video), they're read every 20 seconds.
  Test: SessionCookiesTests.savesAreFurtherApartWhileCookiesKeepChanging
  Test: SessionCookiesTests.aReadWithNoKnownNetworkProcessIsSaved
- Session cookies pile up past what's kept for the next launch (2,000 a profile, 1 MB) → the ones sites set or changed most recently stay, so a sign-in outlasts cookies left from sites visited long ago, whatever their names; a file from an earlier version still comes back.
  Test: SessionCookiesTests.pastTheLimitARecentSignInStaysOverOldCookies
  Test: SessionCookiesTests.pastTheLimitASignInStaysThroughLaterSaves
  Test: SessionCookiesTests.anUndatedFileStillComesBack
- The files that keep them are sealed with a key from the Keychain, one for each profile, so a copy of a profile's folder doesn't bring its sign-ins with it; a file from before this is read as it is and sealed at the next launch, and when the key can't be read the file is kept, never replaced with a readable copy.
  Test: SessionCookiesTests.theFilesAreSealedWithAKeyThatIsNotInThem
  Test: SessionCookiesTests.aSealedFileIsNeverMadeReadableWithoutItsKey
  Test: SessionCookiesTests.anEmptySaveKeepsASealedFileWithoutItsKey
  Test: SessionCookiesTests.aPlaintextFileStillWorksWithoutAKey
  Test: SessionCookiesTests.theKeychainIsAskedOnceForEachProfile
- The same with Open a new window → they're gone, as before.
  Test: SessionCookiesTests.openANewWindowDropsThemUnread
- A private window → none are kept.
  Test: SessionCookiesTests.privateWindowsKeepNone
- Clear a site's cookies or website data, or every site's → its kept session cookies go too.
  Test: SessionCookiesTests.clearingASiteTakesItsSavedCookies
- Quit and open again with Continue Where You Left Off, or restart for an update → each tab's page gets back the sessionStorage it had (asleep, or open as Zigzag quit) before its own scripts first run, so a site that keeps your sign-in there (Microsoft 365) still has you signed in; no other page gets it.
  Test: UnloadedTabTests.aRestoredTabGetsItsSessionStorageBackBeforeItsFirstLoad
  Test: SessionCookiesTests.sessionStorageWaitsForItsTabAndTheFileStays
- Zigzag restarts itself, for an update, a new language, Restore…, going back to the version before or a move to Applications → the windows, tabs, sign-ins and Zigzag Minis open then come back, whatever On launch is set to; a new window it opened with no page loaded yet comes back as a new window. After Restore… or going back, the windows and tabs are the backup's, and they always show.
  Test: RelaunchIgnoresLaunchChoiceTests.anUpdateRelaunchResumesEvenWithStartFresh
  Test: RelaunchIgnoresLaunchChoiceTests.aRestartForANewLanguageKeepsWhatWasOpenEvenWithStartFresh
  Test: RelaunchIgnoresLaunchChoiceTests.aRelaunchFromAnUnusedFreshStartStartsFreshAgain
  Test: RelaunchIgnoresLaunchChoiceTests.aRestoresWindowsAlwaysShow
- The same with installed apps open → each comes back on the page it had, behind the browser windows, with its Dock icon. With only Zigzag Minis or installed apps open, the browser windows wait until you ask for them. A plain quit still lets both go.
  Test: UpdateRelaunchTests.installedAppsComeBackWithTheWindows
  Test: UpdateRelaunchTests.onlyAnInstalledAppOpenBringsBackOnlyThatApp
  Test: UpdateRelaunchTests.onlyZigzagMiniOpenBringsBackOnlyZigzagMini
  Test: WebAppTests.anOpenAppComesBackOnItsPageAfterARestart
- Zigzag opened for Zigzag Mini, an installed site or AI apps alone, then a browser window → the session comes back with its session cookies and sessionStorage, as it would at launch.
  Test: RelaunchIgnoresLaunchChoiceTests.aSessionLeftWaitingKeepsItsSignIns
- The same with Open a new window → it's gone unread. A private tab's is never kept.
  Test: SessionCookiesTests.openANewWindowDropsSessionStorageUnread
  Test: SessionCookiesTests.aPrivateTabsSessionStorageIsNeverKept
- Clear a site's cookies or website data, or close the tab → what it kept for the next launch goes too, also while the last session still waits for a browser window.
  Test: UnloadedTabTests.clearingASitesDataDropsWhatTheNextLaunchWouldGetBack
  Test: SessionCookiesTests.clearingASiteTakesTheSessionStorageThatWaits
- Clear History → it stays, as in Chrome and Safari: clearing history doesn't sign you out.
  Test: UnloadedTabTests.clearingHistoryKeepsWhatASleepingTabKept
- It's kept in an owner-only file in the profile's folder, up to 250,000 characters a tab and 4,000,000 in all; a tab past that is skipped, not the rest.
  Test: SessionCookiesTests.theSessionStorageFileIsOwnerOnly
  Test: SessionCookiesTests.savedSessionStorageIsCappedATabAtATime

## Keeping the session
- Every browser window closed while Zigzag runs, then a link opened in a new window from an installed site or Zigzag Mini, a window or tab made by AppleScript, a tab an AI app opens, or an extension's options page from a private window → the saved windows come back first, as ⌘N brings them back, and the link opens as a tab in front there; a new window never saves over them.
  Test: SessionSafetyTests.everyWayToOpenAWindowBringsBackTheSessionFirst
- The same for AppleScript's `make new window` with no address → the window it gets is the one that came back, on a new tab of its own, so a script's next step never changes one of your tabs.
  Test: SessionSafetyTests.aScriptedWindowGetsATabOfItsOwn
- Quit and open again, or restart for an update, with several windows open → the one you used last is in front, and a link opened at launch goes there. The same whenever the saved windows come back.
  Test: SessionSafetyTests.theWindowUsedLastComesBackInFront
- A link opened in a new window from an installed site or Zigzag Mini → on the page's profile, in the window that came back or in a new one.
  Test: SessionSafetyTests.aLinkThatBringsBackTheSessionOpensOnItsPagesProfile
  Test: AppAndMiniLinkTests.aLinkInANewWindowOpensOnTheProfileOfItsPage
- A window or a Zigzag Mini that comes back with the display it was on gone or at another size → whole on the display showing most of it, made smaller only if it's bigger than that; with none showing any of it, in a new window's usual place, one after another in steps. With its displays as they were, it's exactly where you left it, hanging off an edge or not.
  Test: WindowPlaceTests.aWindowSavedOnABiggerDisplayIsWholeOnThisOne
  Test: WindowPlaceTests.aWindowOnTheSameDisplaysStaysWhereYouLeftIt
  Test: WindowPlaceTests.aSessionFromABiggerDisplayComesBackWhole
  Test: WindowPlaceTests.aMiniFromABiggerDisplayComesBackWhole
- The first save of each launch keeps the session that launch found beside it as an earlier copy, with its tabs' back and forward lists and the time it was saved.
  Test: SessionSafetyTests.theFirstSaveOfALaunchKeepsAnEarlierCopy
- A saved session that can't be read (cut short when the Mac lost power) → the earlier copy comes back instead, with its back and forward lists, and a toast says the last session couldn't be read and an earlier one was opened; the unreadable file is set aside, not deleted.
  Test: SessionSafetyTests.aCutShortSessionOpensTheEarlierCopyWithItsHistory
- No saved session at all (the file deleted, or left out of a backup an update restored) → no earlier copy and no toast; Zigzag starts as it would with nothing saved.
  Test: SessionSafetyTests.aMissingSessionDoesntOpenTheEarlierCopy
- A tab's back and forward list that couldn't be written (the disk full) → written again at the next save.
  Test: SessionSafetyTests.aBackAndForwardWriteThatFailedIsWrittenAgain
- The same at quit, with no next save to come → written again at once, up to twice, 50 ms apart; a quit where nothing fails waits for nothing.
  Test: SessionSafetyTests.aBackAndForwardWriteThatFailsAtQuitIsWrittenAgainAtOnce
- One of Zigzag's files that can't be opened for a moment (too many files open) → read again a few times, a moment apart; still unreadable, it's set aside like any file that can't be read, never saved over.
  Test: SessionSafetyTests.aFileThatCantBeOpenedForAMomentIsReadAgain
- One of Zigzag's files written by a newer Zigzag → left where it is, never read empty and saved over, and a toast says so; a session cookies or sessionStorage file is kept the same way.
  Test: SessionSafetyTests.aNewerLibraryIsLeftAsItIs
  Test: SessionCookiesTests.aNewerCookiesFileIsLeftAsItIs
  Test: SessionCookiesTests.aNewerSessionStorageFileIsLeftAsItIs

## New tabs
- ⌘T → the command bar opens centered on the window, near the top of the page.
  Test: CommandBarPlacementTests.defaultIsCenteredOnTheWindowAndHighOnThePage
- The command bar opens with an icon grid or a favorite's name field open → they go, the name as it was, so Return and Esc are the bar's.
  Test: PageItemTests.theCommandBarPutsTheIconGridAndRenameAway
- New Tab in the sidebar with the new tab bar already open → what you typed stays, and so does the site you're searching; the keyboard is in the bar.
  Test: SiteSearchTests.newTabInTheSidebarKeepsWhatIsInTheBar
- ⌘T with the tab overview up → the overview makes way and typing goes to the command bar.
  Test: TabSwitcherGridTests.theCommandBarOpenedOverTheOverviewHasTheKeyboard
- A tab brought forward with the tab overview up, by ⌃Tab or a link from another app → the overview makes way and the page shows. A link opened behind leaves the overview up.
  Test: TabSwitcherGridTests.aPageComingForwardClosesTheOverview
- Words typed in the command bar → every open tab among the results says Switch to Tab, and every open Zigzag Mini Switch to Mini; the other results say what Return does once they're chosen. With nothing typed, the list is open tabs alone and only the chosen one says it; so too in New Split View, where an open tab comes beside the page.
  Test: CommandBarArrivalTests.anOpenTabSaysSoAmongOtherResults
- The first tab after Zigzag opens → it opens and loads without holding the window up for more than a tenth of a second; the site fixes dark pages use were read in the background as Zigzag started.
  Test: FirstPageTests.theFirstTabAfterLaunchDoesNotStall
- Settings › Sidebar › New Tab row off (on as it starts) → the New Tab row above the tabs goes, and the + in the folded sidebar, in every window. ⌘T, File › New Tab, the sidebar's menus and a double-click below the tabs still open one.
  Test: TabListOptionsTests.theNewTabRowGoesAndComesBackAtOnce
- New Tab row off, in a space with no tabs → the row shows until there's one.
  Test: TabListOptionsTests.aSpaceWithNoTabsKeepsItsNewTabRow
- New Tab row off, a tab dragged in from above or from another window → it lands where the line shows, as with the row.
  Test: TabListOptionsTests.aTabDropsUnderTheLineWithoutTheRow
- Settings › Sidebar › Tabs label off (on as it starts) → a hairline in the place of the word Tabs over the open tabs; Clear shows at its end as you point at the list, and nothing below moves. The folded sidebar has its hairline either way.
  Test: TabListOptionsTests.aHairlineTakesTheLabelsPlace
  Test: TabListOptionsTests.clearShowsAtTheHairlinesEnd
- Open a link from another app to a page that's already open → goes to its tab. A link to one part of the page (#section, or a message in a web app) goes to a tab at that part, or opens one there; the tab you had stays where it was.
  Test: ExistingTabTests.aLinkGoesToThePartOfThePageItNames
  Test: SiteRoutesTests.aRoutedLinkGoesToThePartOfThePageItNames
- Open links from a tab → by default each lands below it, after the ones it already opened, in reading order.
  Test: TabCloseSelectionTests.linksOpenedBehindKeepTheirOrderAndCloseToTheNextOne
- Open links from a pinned page or a favorite → by default they land at the top of the tabs, in reading order.
  Test: TabCloseSelectionTests.linksOpenedBehindFromAPinnedPageOrFavoriteKeepTheirOrder
- ⌘-click or middle-click a link → a background tab; ⇧⌘-click → in front; ⇧-click → Zigzag Mini; in a frame only ⌘ and middle-click.
  Test: PageLinkTests.aClicksModifierDecidesWhereALinkOpens
- The same clicks on a web link in a PDF → the same places; a plain click opens it in the tab.
  Test: MiniPDFTests.aPDFsLinksOpenWhereAPagesDo
- ⌘-click or middle-click a link a page took off on purpose, its address kept in `data-zigzag-href` → opens that address as the link would; a plain, ⇧ or ⌥ click stays the page's, and only web addresses are put back.
  Test: CommandClickedLinksTests.aCommandClickOnADelinkedAnchorOpensItsAddress
  Test: CommandClickedLinksTests.aMiddleClickOnADelinkedAnchorOpensItsAddress
  Test: CommandClickedLinksTests.otherClicksOnADelinkedAnchorAreThePages
  Test: CommandClickedLinksTests.aDelinkedAnchorWithAScriptAddressStaysOff
- Click a link to a tab the page already opened by name (`target="docs"`) → it loads in that tab, which comes forward. A site's own pop-up window behind the others comes back the same way when you click its page's button again. Only right after your plain click, Return, or Space outside a text field, and once for each: a page asking on its own while you type stays where it is.
  Test: PageComesForwardTests.aClickBringsTheTabOpenByNameForward
  Test: PageComesForwardTests.aClickBringsThePopUpBack
  Test: PageComesForwardTests.onlyAPlainClickInItsOwnSiteCounts
- ⇧-click or Open Link in Zigzag Mini → a Zigzag Mini centered over the window's page, in the page's space and profile.
  Test: MiniFromPageTests.itOpensOverTheWindowsPage
  Test: EverydayFlowsTests.aLinkInMiniComesBackToTheWindowAsATab
- The same from a private window → the Mini is private: its own store, never saved to History or brought back after an update.
  Test: MiniFromPageTests.aPrivateWindowsMiniIsPrivate
- The same from an installed app's window → the Mini opens over that window, and the app's page stays; a link to another app asks there.
  Test: AppAndMiniLinkTests.aShiftClickInAnAppOpensAMiniAndLeavesTheAppsPage
  Test: AppAndMiniLinkTests.openLinkInZigzagMiniFromAnAppOpensOne
- ⌘O in a Mini opened from a page → the same live page becomes a tab right after the one it came from.
  Test: MiniFromPageTests.openInZigzagPutsItRightAfterTheTabItCameFrom
  Test: EverydayFlowsTests.aLinkInMiniComesBackToTheWindowAsATab
- A link in an installed app or Zigzag Mini that opens in a tab, and an app's File › Open in Zigzag → the space on screen when it's on the page's profile, else a space that is.
  Test: AppAndMiniLinkTests.aLinkOpensOnTheProfileOfItsPage
  Test: AppAndMiniLinkTests.openInZigzagKeepsTheAppsProfile
  Test: AppAndMiniLinkTests.aLinkStaysInTheSpaceOnScreenWhenItsOnThePagesProfile
- A click in an installed app that opens a blank window, for the page to write in or send to an address later → a tab in the browser window, as from a tab, and the page can reach it.
  Test: AppAndMiniLinkTests.aBlankWindowFromAnAppIsATabItCanWriteIn
- Search with… in the right-click menu of text selected in Zigzag Mini or an installed app → the search opens where that page's links in front do: a new tab in the browser window, or the Mini itself while it's over the page.
  Test: AppAndMiniLinkTests.searchingForSelectedTextOpensATabInTheBrowserWindow
  Test: AppAndMiniLinkTests.searchingInAMiniOverThePageStaysInTheMini
- Search with… on text selected in a frame of a page → searches for that text, whatever is still selected elsewhere in the page.
  Test: AppAndMiniLinkTests.searchingTakesTheTextTheMenuIsFor
- Settings › Zigzag Mini › Open ⇧-clicked links in the page off, as it starts → ⇧-click opens the standalone Zigzag Mini as above.
  Test: InPageMiniPolicyTests.theSettingIsOffUntilTurnedOn
  Test: InPageMiniHostTests.withTheSettingOffAShiftClickIsTheStandaloneMini
- The same setting on → ⇧-click opens the Mini over the page you clicked from, the page dimmed behind it, following the page as the window moves or resizes.
  Test: InPageMiniHostTests.aDockedMiniIsABorderlessChildOfTheBrowserWindow
  Test: InPageMiniHostTests.theDockedMiniFollowsThePageCard
- Settings › Zigzag Mini › Hide the Mini’s toolbar when not in use off, as it starts → a standalone Zigzag Mini shows its toolbar above the page, as before; an in-page Mini keeps its toolbar over the page.
  Test: InPageMiniPolicyTests.theToolbarHidingSettingIsOffUntilTurnedOn
  Test: InPageMiniPolicyTests.thePreferenceChoosesStandaloneChromeAndInPageStaysOverlay
  Test: InPageMiniHostTests.theSharedPreferenceChoosesStandaloneChromeWhileDockedStaysOverlay
- Hide the Mini’s toolbar when not in use on → every standalone Zigzag Mini (links from Zigzag or another app, moved tabs, relaunch restores and Minis expanded from a page) fills its window with the page; the toolbar comes down when the pointer rests at the top edge for 0.2 seconds, goes back up after the shared delay, and stays down while editing or searching; the edge preview keeps its toolbar over the page.
  Test: MiniWindowTests.theToolbarHidingPreferenceAppliesToEveryStandaloneOpener
  Test: InPageMiniHostTests.aPromotedMiniFollowsTheStandaloneChromePreference
  Test: InPageMiniHostTests.overlayChromeStaysForSearchingAndEditingThenHidesAwayFromTheTop
  Test: InPageMiniHostTests.theEdgePreviewKeepsOverlayChromeWhateverThePreference
- Move across the top edge of a standalone Mini to click the page, or press before the toolbar opens → the toolbar stays hidden and the page gets the click (#1115).
  Test: InPageMiniHostTests.aHiddenToolbarLeavesPageClicksAloneUntilThePointerRestsAtTheEdge
- Window › Keep on Top with the keyboard in a Mini docked over the page → it's the browser window's, and the Mini stays over it.
  Test: KeepOnTopTests.aMiniOverThePageIsPartOfItsWindow
- Two links clicked in another app, each in its own Mini, then both Minis closed → you're back in that app, as with one.
  No test yet.
- Hide the Mini’s toolbar when not in use turned on or off → open standalone Zigzag Minis change at once; a hidden toolbar follows the same edge gesture even while the Mini isn't the front window, and the window's traffic lights hide and show with it. ⌘W and the Window menu still close, minimize and zoom it.
  Test: InPageMiniHostTests.openMinisFollowTheToolbarSettingAtOnce
  Test: InPageMiniHostTests.aHiddenToolbarFollowsThePointerWhenTheMiniIsNotKey
  Test: InPageMiniHostTests.theTrafficLightsHideAndShowWithTheToolbar
- Drag a standalone Zigzag Mini by the empty part of a toolbar that hides → the window moves, from the moment the toolbar shows and whether or not the Mini is in front; a double-click there does what the Mac's title bar does. Over the page a Mini is docked in, a press there does nothing. The page under the toolbar never gets the press (#1058).
  Test: InPageMiniHostTests.theEmptyPartOfAHidingToolbarMovesTheMini
  Test: InPageMiniHostTests.theEmptyPartOfADockedToolbarMovesNothing
- Drag it by the site, Reload, Site Controls, the pin, Copy Link or Open in → the window moves and nothing is clicked, as with the toolbar above the page. Back and Forward stay put, held for the pages that way.
  Test: InPageMiniHostTests.theSiteAndButtonsOfAHidingToolbarMoveTheMini
- Press on a toolbar that hides and hold, dragging the window or not → the toolbar stays while the button is down, wherever the pointer goes. Let go with the pointer on it and it stays; elsewhere, it goes back up a moment later as usual.
  Test: InPageMiniHostTests.aHidingToolbarStaysWhileItIsHeld
- Open the space menu, ⋯, Back's pages or Site Controls from a toolbar that hides, in a window or over a page → the toolbar stays while it's open, the pointer on it or not, and goes back up once it's closed. A menu on the page never brings the toolbar down (#1057).
  Test: InPageMiniHostTests.aHidingToolbarStaysForWhatOpensFromIt
- Esc, a click on the dimmed page, ⌘W, the page's `window.close()` or switching tabs → the Mini over the page closes.
  Test: InPageMiniHostTests.escClosesTheDockedMini
  Test: InPageMiniHostTests.aClickOnTheDimClosesTheDockedMini
  Test: InPageMiniHostTests.commandWClosesTheDockedMini
  Test: InPageMiniHostTests.closeWindowStaysOnForADockedMini
  Test: InPageMiniHostTests.aPagesWindowCloseClosesTheDockedMini
  Test: InPageMiniHostTests.aTabSwitchClosesTheDockedMini
- Go to another tab or space while the Mini over a page has changes it may lose → it asks “Leave this page?” over where you went; Leave closes it there, Stay goes back to the tab it's over, the Mini as it was. One already asking, after Esc or a click on the dimmed page, brings you back to its question.
  Test: LeavePageTests.leavingTheTabAMiniIsOverAsksAndStayGoesBackToIt
- Close another tab whose page would ask while a Mini with changes it may lose is over the page you're on → the Mini asks first, then the tab, one question at a time; Stay on the Mini's keeps both.
  Test: LeavePageTests.closingAnotherTabThatAsksAsksTheMiniFirst
  Test: LeavePageTests.leavingTheTabOfAMiniThatIsAskingComesBackToTheQuestion
- Go to another tab or space while the Mini asks because another tab is closing → Stay goes back to the tab the Mini is over.
  Test: LeavePageTests.leavingWhileAMiniAsksForAnotherTabGoesBackOnStay
- A page asks “Leave this page?” as it closes, with a Mini over it → the Mini closes, asking first if its own page has changes it may lose, and the question shows.
  Test: LeavePageTests.aPageThatAsksUnderAMiniShowsItsQuestion
- Esc in a standalone Zigzag Mini whose page is using the camera or microphone → the page's own, never ending the call; ⌘W and the close button close it. Esc with ⇧, ⌥ or ⌃ is the page's in every Mini.
  Test: InPageMiniHostTests.escDoesNotEndACallInItsOwnWindow
  Test: InPageMiniHostTests.escWithAModifierIsThePages
- Esc closes the Mini only while the page has the keys: rows picked in the sidebar, its fields and the command bar keep Esc for themselves.
  Test: InPageMiniHostTests.theDockedMiniTakesEscFromThePageButNotFromPickedRows
- ⌘T from the Mini over a page → the browser's new tab bar opens, with the Mini out of its way.
  Test: InPageMiniHostTests.commandTOpensTheBrowsersNewTabBarAndDropsTheDockedMini
- ⌘T from the Mini over a page with changes it may lose → “Leave this page?” first; Stay keeps the Mini, and no new tab bar opens.
  Test: LeavePageTests.commandTInAMiniOverThePageAsksAndStayKeepsIt
- New Tab in the sidebar, or the address, with a Mini over the page → the command bar opens in view, the Mini out of its way until the bar goes.
  Test: InPageMiniHostTests.theMiniMakesWayForTheCommandBar
- A scroll over the dimmed page around the Mini stays out of the page behind it.
  Test: InPageMiniHostTests.aScrollOverTheDimLeavesThePageBehindStill
- Expand on the Mini over the page → the same live page goes into a Mini window of its own, without reloading.
  Test: InPageMiniHostTests.promotingTakesTheMiniOutIntoAWindowOfItsOwn
  Test: InPageMiniHostTests.expandKeepsTheSameLivePage
- Words typed in the command bar that match an open standalone Zigzag Mini's title or address → a row for it after the open tabs, in what's left of their three; it says Switch to Mini, and Return brings that window forward, out of the Dock if minimized. Minis over a page and the edge preview aren't listed. A private window's Minis show only in that window's bar, and a normal one's never in a private window's.
  Test: MiniSwitchTests.aStandaloneMiniIsFoundByTitleAndAddressAndComesForward
  Test: MiniSwitchTests.dockedAndPreviewMinisAreLeftOut
  Test: MiniSwitchTests.privateAndNormalMinisStayApart
- Standalone Zigzag Minis open → a Zigzag Mini button in the sidebar's bottom bar, right after Downloads and the same size, with how many in an extension's count; the space keys start after it. None open → no button, and the bar as without it. It counts the Minis the command bar lists for that window: not the ones over a page or the edge preview, a private window's only its own. It follows at once as Minis open, close, go into a page or come out of one, with no timer.
  Test: MiniListTests.theButtonShowsBesideDownloadsWithHowManyAreOpen
  Test: MiniListTests.onlyThisWindowsStandaloneMinisAreCounted
- Click it → a panel above it, placed as the downloads panel is, listing the open Minis by their pages' icons and titles. A row, or ↓ or ↑ then Return → that Mini comes forward and the panel goes; Esc closes it. A row's × → that Mini closes as its window's close button would, asking first if its page asks; the panel stays for the rest, and with the last one closed the panel and the button go.
  Test: MiniListTests.aRowBringsItsMiniForwardAndClosesThePanel
  Test: MiniListTests.theCrossClosesItsMiniAndTheLastTakesThePanelAndButtonAway
- A standalone Zigzag Mini, however narrow → its strip always has a free place to drag the window by, and Open in is never cut to a blank pill. Buttons that don't fit go into ⋯ on the strip: Copy Link and Keep on Top first; in a Mini of part of a page, Open in before Show the Whole Page. Too narrow for the three window buttons beside ⋯ → only the close button stays, with Minimize in ⋯. A Mini docked in a page keeps no such place, as it moves with its page.
  Test: MiniWindowTests.aNarrowStripKeepsRoomToDragAndWholeButtons
  Test: MiniWindowTests.aWindowThatOpensNarrowShowsOnlyItsCloseButton
  Test: MiniWindowTests.ordinaryAndDockedStripsKeepTheirButtons
- A Zigzag Mini whose site doesn't fit whole in the middle of its strip → Open in's shortcut goes first, then a long space name shortens and the site moves off the middle. Without room for the site even then, the shortcut stays away and the space's name has its room back; the space's menu never goes to make room for it. A very long site may be cut while the shortcut still shows.
  Test: MiniWindowTests.theSiteOutlastsTheShortcutAndALongSpaceName

## Search on the empty page
- Settings › Appearance › Search on the empty page off, as it starts → a space showing empty has its wordmark alone, as before.
  Test: EmptyPageSearchTests.itStartsOffWithTheWordmarkAlone
- The setting on → the page a space shows with no tab open keeps its wordmark and has a search field, with the profile's favorites under it. Turned on or off, by you, sync or a backup → every window changes at once.
  Test: EmptyPageSearchTests.itShowsAndGoesInEveryWindowAtOnce
- The wordmark, the field and the favorites → one group, centered on the page beside the sidebar, whatever the sidebar's form or side: the wordmark on top, the field under it, the favorites under that. The field's middle is three eighths down the page, higher where the command bar's whole list wouldn't fit under it. The setting off → the wordmark in the page's middle, as before.
  Test: EmptyPageSearchTests.theGroupSharesThePagesCenter
  Test: EmptyPageSearchTests.itStartsOffWithTheWordmarkAlone
- ⌘T, New Tab, a press on the field or typing, from this page → the command bar opens exactly on the field, in its size, corners, colors and icon. Dragged from there it's moved for that once: the next one opens on the field again, and where the bar was dragged to over a page is kept. With a page open, or the setting off → the bar opens where it always has.
  Test: EmptyPageSearchTests.theBarOpensOnTheField
  Test: EmptyPageSearchTests.theFieldIsTheBarsOwnPanel
  Test: EmptyPageSearchTests.draggingFromTheFieldKeepsNoPlace
  Test: EmptyPageSearchTests.withAPageOpenOrTheSettingOffTheBarsPlaceIsAsBefore
- Press the field, or type with no page open → ⌘T's bar opens in the field's place with nothing moving, the first character typed included, through an input method too. Shortcuts, Return, Tab, Space and the arrows open nothing.
  Test: EmptyPageSearchTests.aPressOpensTheBarInPlace
  Test: EmptyPageSearchTests.typingOpensTheBarWithItsFirstCharacter
  Test: EmptyPageSearchTests.anInputMethodComposesInTheBarAKeyOpened
  Test: EmptyPageSearchTests.shortcutsAndArrowsOpenNothing
- The command bar open → the field and the favorites are gone and the wordmark stays where it is; closed with nothing opened, by Esc or a click outside → back at once.
  Test: EmptyPageSearchTests.theBarStandsInForTheField
- The favorites → the sidebar's own, in its order, each its icon and name, in one or two centered rows no wider than the field; those past the second row are in the sidebar only. No favorites → the field alone.
  Test: EmptyPageSearchTests.theFavoritesAreTheSidebarsInTwoRowsAtMost
- Click a favorite there, ⌘-click too → opens as its tile in the sidebar does. Right-click → the tile's own menu.
  Test: EmptyPageSearchTests.aFavoriteOpensAndHasItsTilesMenu
- A private window → the field alone, never favorites.
  Test: EmptyPageSearchTests.aPrivateWindowHasTheFieldAlone
- The field, the favorites and the wordmark never overlap: on a page too short for all three the favorites go first, then the wordmark. The bar above the page and the Bookmarks Bar are never covered.
  Test: EmptyPageSearchTests.nothingOverlapsAtAnySize
- Words there → at least 4.5:1 on every space color, on clear glass and on a space's picture.
  Test: EmptyPageSearchTests.theWordsReadOnEverySpace
- Full Keyboard Access or VoiceOver → the field, then each favorite in order; Space or Return presses it.
  Test: EmptyPageSearchTests.theKeyboardReachesTheFieldThenEachFavorite
- Swipe to or from a space showing empty → its picture has the same wordmark, field and favorites in the same places, so landing changes nothing. A page opening or closing → the wordmark never moves, drawn by the window or by the page Zigzag serves.
  Test: EmptyPageSearchTests.theSwipesPictureIsTheLivePage
  Test: EmptyPageSearchTests.theServedPagesWordmarkIsWhereTheWindowsIs

## Link previews
- Use Look Up on an HTTP or HTTPS link → a preview opens beside the link by default. Text lookups still use the system dictionary. If WebKit cannot provide the preview hooks, its usual behavior remains available.
  Test: WebKitPrivateAPITests.onlyWebLinkLookupsArePreviewed
  Test: WebKitPrivateAPITests.previewRequiresIndicatorCleanup
- Force click a link to preview it → releasing the trackpad leaves the original page in place, even on a site that follows links with its own script (#1086). The next click works as usual.
  Test: InPageMiniHostTests.lookingUpALinkDoesNotAlsoFollowIt
- Settings › Zigzag Mini → choose a popover, an in-page Mini or a separate window. Each remembers whether a click opens a tab or interacts with the page. Shift-click keeps its own setting.
  Test: InPageMiniPolicyTests.lookUpRemembersClicksSeparatelyFromShiftClick
  Test: InPageMiniHostTests.onlyClickToOpenMovesTheLivePage
- Link preview set to Off → Look Up on a link does what WebKit and the Mac do on their own, everywhere, and Clicking a preview leaves the Settings page. Beside the Link is the default.
  Test: InPageMiniHostTests.offLeavesLinksToWebKit
  Test: InPageMiniHostTests.offHidesClickingAPreview
- The popover follows the source pane. Its web content takes two thirds of the source width and height, scaled down together when space is tight.
  Test: InPageMiniHostTests.popupWebViewMatchesTwoThirdsOfTheSource
  Test: InPageMiniHostTests.popupFollowsSplitResizeWithoutWindowResize
- Look Up inside a preview → navigate in the same page. Back at the start of history closes a popover or in-page Mini. Pull back before lifting to cancel. Reduce Motion keeps the fade without shrinking.
  Test: InPageMiniHostTests.nestedLookUpUsesTheSameWebHistory
  Test: InPageMiniHostTests.backSwipeAtRoot
  Test: InPageMiniHostTests.backDismissalRespectsReduceMotion
- Look Up on a link that turns out to be a file to save → nothing is saved: the preview goes, and the page the link is on says so, with a Download button that saves it.
  Test: InPageMiniHostTests.lookingUpAFileSavesNothingUntilAsked
- The command bar opens → the popover goes. The sidebar or the bar comes out over the page → the popover steps aside, and comes back after.
  Test: InPageMiniHostTests.theCommandBarPutsTheLinkPreviewAway
  Test: InPageMiniHostTests.theLinkPreviewStepsAsideForTheSidebar
- The popover's strip holds Close, In-Page Mini, Expand, the address and Open in. Site Controls and Copy Link never cover the address. A hairline edge, light or dark with its page, sets it off from the page behind.
  Test: InPageMiniHostTests.theLinkPreviewsStripKeepsTheAddressClear
  Test: InPageMiniHostTests.theLinkPreviewHasAnEdge
- The source page leaves its window → its popover closes without asking. A link preview never counts as the getting-started guide's ⇧-click step.
  Test: InPageMiniHostTests.aPreviewWhosePageLeftClosesWithoutAsking
  Test: InPageMiniHostTests.aLinkPreviewIsNotTheGuidesMini
- A private page's preview is private too, with the same store.
  Test: InPageMiniHostTests.aPrivatePagesPreviewIsPrivate
- Back at the start of a ⇧-clicked in-page Mini's history closes it as well, by button, shortcut or swipe.
  Test: InPageMiniHostTests.backSwipeAtRoot
- Esc dismisses a popover. ⌘W closes the source tab or Mini along with its popover, even when the popover has focus.
  Test: InPageMiniHostTests.closeTabWithPopupClosesItsSourcePane
  Test: InPageMiniHostTests.closeTabWithPopupOverMiniClosesOnlyThatMini

## A part of a page in Zigzag Mini
- Open Section in Zigzag Mini in a page's right-click menu → the page shows the picker with the right-clicked block already outlined with its tag and size; moving the pointer outlines the block under it instead, inline text counts as the block around it, and a click or Return confirms the outlined block for Zigzag Mini while Esc cancels; a toast gives the hint, the page sees none of the picker's clicks, and a click, Return or Esc the page makes up itself does nothing. Clicks on app UI floating over the page, like a revealed sidebar or the find bar, stay with that UI and cancel picking. Entries nested deep inside a sidebar's generated wrappers still get a selector that finds them. A block whose parents have the same box, like a click overlay or a video's wrapper, picks the outermost of them, up to six levels out.
  Test: MiniSectionTests.thePickerNamesItsHandlerAndWalksToTheBlock
  Test: MiniSectionTests.thePickerGrowsToTheOutermostBlockWithTheSameBox
  Test: MiniSectionTests.thePickerStartsOnTheRightClickedBlock
  Test: MiniSectionTests.thePickerOutlinesConfirmsAndCancelsOnThePage
  Test: MiniSectionTests.thePickerOutlinesTheBoxAndItFollowsWithoutLayingThePageOutAgain
  Test: MiniSectionTests.thePickerOutlinesAFrameThePointerComesOnto
  Test: MiniSectionTests.thePickerFindsAnEntryDeepInsideASidebar
  Test: MiniWindowTests.pickerIgnoresAppUIOverThePage
- While picking, for Zigzag Mini or with Zap Element, the page rewrites its address after the # as it scrolls → picking goes on; another page, or Esc → it ends, and its hint goes with it.
  Test: MiniSectionTests.pickingEndsWithItsPageAndItsHintWithIt
- The picked section opens in a Zigzag Mini window on top, in a window of its own rather than docked in the page, locked to its element's aspect ratio: an element that fits opens at natural 1:1 scale (grown only to the minimum readable width when that still fits), while an element larger than the screen's usable room scales down uniformly to fit, even far below the zoom-button range, rather than distorting or becoming a scroller. Its toolbar follows Settings › Zigzag Mini › Hide the Mini’s toolbar when not in use, and Show the Whole Page returns to the whole page.
  Test: MiniFromPageTests.aPickedSectionOpensAMiniWindowOnTop
  Test: MiniFromPageTests.aStandaloneSectionOpensOnTopAndFollowsTheToolbarSetting
  Test: MiniFromPageTests.aSectionMiniOpensAtItsElementsSizeAndKeepsItInView
  Test: MiniFromPageTests.aTallSectionOpensAspectFittedWithASmallFrameAndLinearZoom
  Test: MiniSectionTests.theWindowOpensAtNaturalSizeAndCapsToTheRoom
  Test: MiniSectionTests.theMinimumWindowNeverExceedsTheOpening
- The Mini lays its own copy of the page out at the source page's captured viewport, expanded only in width when the picked element is wider than that viewport and never in height, and freezes that fixed CSS layout box when the section opens, so responsive content keeps the shape it had where it was picked and a page that resizes its element (even a `100vh` or taller-than-viewport one) never reflows the layout or feeds its own height back into another growth. The web view is drawn at a capped render scale so its frame and the card's holder only cover the picked element's rendered box rather than the whole layout times the presentation scale: `pageZoom` is that render scale and magnification compensates so `pageZoom × magnification` equals the uniform presentation scale while the CSS layout stays fixed. The picker reports that viewport and its scrollbar gutters with the element, and isolation reserves the same gutter without showing the bar so hiding it doesn't widen the layout and reflow the page; gutters are captured once in layout CSS pixels so magnifying the Mini never changes them.
  Test: MiniFromPageTests.aSectionMiniOpensAtItsElementsSizeAndKeepsItInView
  Test: MiniFromPageTests.aSectionOnAResponsivePageKeepsTheSourceLayout
  Test: MiniFromPageTests.aSectionReframesWhenThePageResizesTheTarget
  Test: MiniFromPageTests.aTallSectionOpensAspectFittedWithASmallFrameAndLinearZoom
  Test: MiniFromPageTests.aWideSectionIsAspectFittedWithoutACropScroller
  Test: MiniSectionTests.thePickerReportsTheSourceViewport
  Test: MiniSectionTests.aSectionWithoutACapturedViewportHasAFixedLayoutBox
  Test: MiniSectionTests.theOpeningIsNotLimitedToTheCapturedLayoutViewport
  Test: MiniSectionTests.aTallElementScalesDownWithACappedHolder
  Test: MiniSectionTests.theElementBoxFillsTheClipAndTheHolderKeepsTheSourceLayout
  Test: MiniSectionTests.theHolderUsesTheCappedRenderScaleBeforeTheFirstCrop
  Test: MiniSectionTests.theIsolationKeepsThePageWidthWithAlwaysVisibleScrollbars
- The Mini isolates the picked element in its own copy of the page: everything outside its box, including headers, fixed overlays and page backgrounds, is hidden and can't take input, while the element and its descendants stay live: media inside keeps its controls and can play, media outside is silenced and paused (including media added later or unmuted by the page), and every media element's own mute state is restored when isolation ends. The source tab keeps its page, zoom and place in the tab list; the page's own background is never painted around the crop, and the clip fills the room with no bars or cut-offs. Unrelated page mutations, including attribute changes outside the picked part and nodes added alongside it, don't re-query the whole document or discard the found inner scroller, and replacing the target still isolates the replacement.
  Test: MiniFromPageTests.aSectionMiniLeavesTheSourceTabAndItsPageUntouched
  Test: MiniFromPageTests.aSectionMiniOpensAtItsElementsSizeAndKeepsItInView
  Test: MiniFromPageTests.aSectionNearThePageBottomFillsTheRoomWhenScrollClamps
  Test: MiniSectionTests.thePickedElementIsIsolatedInPlaceAndRestored
  Test: MiniSectionTests.theIsolationSilencesMediaOutsideAndKeepsSelectedMediaLive
  Test: MiniSectionTests.theIsolationKeepsThePageWidthWithAlwaysVisibleScrollbars
  Test: MiniSectionTests.theIsolationDoesNotQueryTheWholePageForUnrelatedChanges
  Test: MiniSectionTests.theElementBoxFillsTheClipAndTheHolderKeepsTheSourceLayout
  Test: MiniSectionTests.anElementNearThePageEdgeFillsTheClipFromItsMeasuredBox
  Test: MiniSectionTests.theFitIsNotClampedToTheZoomButtons
  Test: MiniSectionTests.theAspectLockedScaleBoundsAreCoherent
- ⌘+ and ⌘−, left/right and top/bottom edge drags, corner drags and any external frame change are all a uniform linear zoom of the fixed layout box relative to the room actually shown, keeping the element's aspect ratio and locking the window to it; the scale is bounded by the minimum readable width and the screen's usable room. The page underneath is never laid out again (its frozen CSS layout box stays fixed even when the page resizes the picked element, while the capped render scale and magnification follow the zoom), and a tall or wide element opens aspect-fitted and always fills the room instead of becoming a crop scroller. Actual Size returns to the opening fit and window size; when the page resizes the picked element, the current zoom is kept (clamped to the new bounds), the render frame is recomputed for the new element box, and the window and Actual Size fit reframe to the new aspect ratio; resizing a section doesn't replace the remembered size for ordinary Minis; Show the Whole Page removes the isolation and returns the page to its own size and scroll.
  Test: MiniFromPageTests.aSectionMiniOpensAtItsElementsSizeAndKeepsItInView
  Test: MiniFromPageTests.aTallSectionOpensAspectFittedWithASmallFrameAndLinearZoom
  Test: MiniFromPageTests.aWideSectionIsAspectFittedWithoutACropScroller
  Test: MiniFromPageTests.aSectionReframesWhenThePageResizesTheTarget
  Test: MiniFromPageTests.aSectionNearThePageBottomFillsTheRoomWhenScrollClamps
  Test: MiniFromPageTests.resizingASectionMiniDoesNotRememberItsShapeForTheNextMini
  Test: MiniFromPageTests.aSectionMiniRestoresTheWholePagesZoomWhenItEnds
  Test: MiniSectionTests.theWindowOpensAtNaturalSizeAndCapsToTheRoom
  Test: MiniSectionTests.theMinimumWindowNeverExceedsTheOpening
  Test: MiniSectionTests.theAspectLockedScaleBoundsAreCoherent
- A section opens unseen until it's in place, and shows there from its first frame. Resizing the window by its edge enlarges the section as it's drawn, and the page is drawn again once, as the drag ends; text that wraps differently at the new size gives the window one new height, never one after another.
  Test: MiniSectionPlacementTests.theFirstFrameShownIsInPlace
  Test: MiniSectionPlacementTests.aResizeSettlesOnce
  Test: MiniSectionPlacementTests.draggingTheEdgeDrawsThePageOnce
- The page behind a see-through section changes color, by the Mac's light and dark or its own theme → the section's ground changes with it, and the rest of the page stays hidden.
  Test: MiniSectionTests.theGroundFollowsThePagesColors
- A picked element with no solid background of its own → inside its box it stands on what its page has behind it, a color or a picture.
  Test: MiniSectionPlacementTests.aSeeThroughSectionKeepsItsPagesBackground
- Scrolling is owned by the section: wheel, touch and scroll keys scroll a scrollable element or descendant inside the picked box, stop at its edges instead of chaining to the page, and leave the document and its ancestors in place; the document scrollbar is hidden and stays in reserve, and programmatic page scrolls are re-pinned. With no inner scroller, wheel, touch and scroll keys are prevented and neither move the page nor scroll any crop: the aspect-fitted element always fills the room. A focused video, button or editable field keeps its own keys, including media playback controls. Repeated keys reuse the found inner scroller instead of restyling every descendant, and newly added scrollable descendants are still found. Resizing after an inner scroll still reframes without turning following off.
  Test: MiniFromPageTests.aSectionLocksTheDocumentWhileAnInnerScrollerStillScrolls
  Test: MiniFromPageTests.aTallSectionIsAspectFittedWithoutACropScroller
  Test: MiniFromPageTests.aWideSectionIsAspectFittedWithoutACropScroller
  Test: MiniFromPageTests.theDocumentScrollbarIsHiddenAndProgrammaticScrollIsRepinned
  Test: MiniFromPageTests.aSectionFollowsThePageWhenItMovesOrScrollsItself
  Test: MiniSectionTests.theIsolationKeepsKeyboardControlsAndScopesScrolling
  Test: MiniSectionTests.touchMovesRouteBetweenTheSectionAndItsOwnScrollers
- A field or a list inside a web component in the section → the field keeps its space and arrow keys, and the list scrolls.
  Test: MiniSectionTests.webComponentsInASectionKeepTheirKeysAndScrolling
- Placement scrolls all scrollable ancestors instantly (a page's smooth-scroll CSS never animates it), puts a scrollable target's own scroll at its top-left initially, and measures its viewport box in one step; a section near the page's bottom or at the viewport's side fills the room from its measured box even when placement clamps, since the capped holder covers the whole clip.
  Test: MiniSectionTests.placementScrollsInstantlyAndMeasuresInOneStep
  Test: MiniFromPageTests.aSectionNearThePageBottomFillsTheRoomWhenScrollClamps
- A reload or an anchor on the same page keeps the section, its isolation and its fixed layout; another page ends it, removes the isolation and leaves the whole page at its own size, keeping the destination's own anchor scroll. A section the loaded page doesn't have shows the whole page, with a toast in the Mini saying so. When the page moves its element or scrolls itself, the Mini follows and re-pins it, keeping any ⌘+ scale.
  Test: MiniFromPageTests.aSectionSurvivesAReloadAndEndsOnAnotherPage
  Test: MiniFromPageTests.navigatingToAnAnchorDoesNotScrollTheRestoredPageToTheTop
  Test: MiniFromPageTests.aSectionThatIsntFoundShowsTheWholePageWithAToast
  Test: MiniFromPageTests.aSectionFollowsThePageWhenItMovesOrScrollsItself
  Test: MiniSectionTests.anAnchorKeepsTheSection
  Test: MiniSectionTests.theMeasuredViewportBoxIsReadBack
- The section's page can't be loaded (offline, the site is down) → what went wrong shows whole, at Zigzag Mini's ordinary size, and the section comes back at its own once the page loads.
  Test: MiniSectionPlacementTests.aSectionWaitsOutAPageThatCantBeLoaded
- Restart for an update with a section open → it comes back on the same part of the page, in the same frame and still on top.
  Test: MiniSectionPlacementTests.aSectionComesBackAfterAnUpdate
  Test: UpdateRelaunchTests.aMinisSectionIsSavedWithIt

## Order and sidebar keys
- ⌥⌘↓ / ⌥⌘↑ or ⇧⌘] / ⇧⌘[ → next or previous row as the sidebar shows it, wrapping, never another space.
  Test: TabNavigationTests.goesDownTheSidebarAndWraps
- The same keys on a split → it's one stop; folded groups are skipped.
  Test: TabNavigationTests.aSplitIsOneStop
- ⌃Tab → recent tabs by default; sidebar order when Settings › Tabs › ⌃Tab switches to says so.
  Test: TabNavigationTests.controlTabFollowsTheSetting
- ⌃Tab in a space showing empty → the tab you were on last, not the one before it.
  Test: TabNavigationTests.controlTabFromAnEmptySpaceGoesToTheLastTab
- ⌃Tab with the space list or the command bar open → it goes first; Esc then leaves the page with the keyboard. A link's preview goes as the cards, the tab overview or Find come up.
  Test: TabNavigationTests.controlTabFromAnEmptySpaceGoesToTheLastTab
- ⌃Tab's cards, and the arrow keys in the tab overview, with VoiceOver on → the card chosen is said each time.
  Test: TabNavigationTests.controlTabFromAnEmptySpaceGoesToTheLastTab
- ⌃Tab in a space where you're using a favorite that's beside a tab in another → the favorite has its own card, and the tab's card goes back to the two side by side.
  Test: TabNavigationTests.controlTabGoesBackToTheTabBesideAFavorite
- ⌃Tab with Recent Tabs in This Space → the switcher lists only the space in front's favorites, pinned tabs and tabs, most recent first; with one there, ⌃Tab does nothing, as with Recent Tabs.
  Test: TabNavigationTests.controlTabInThisSpaceSkipsOtherSpaces
  Test: TabNavigationTests.controlTabInThisSpaceWithOneTabDoesNothing
  Test: TabNavigationTests.theSettingOffersRecentTabsInThisSpace
- ⌘1–⌘8 → that place in the sidebar, counting favorites, pinned tiles and page rows in order. ⌘9 or a number past the end → the last place.
  Test: NumberHintsTests.numbersGoToTheirPlaceAndNineToTheLast
- “⌘1–⌘9 count only open tabs” is off by default. Turn it on → the keys and the numbers shown while holding ⌘ skip unopened favorites and pins. Sleeping tabs still count. A split counts once and opens no closed partner. With no open page the keys do nothing. The tab overview still counts its own cards.
  Test: NumberHintsTests.numbersOpenSavedPagesByDefaultAndCanSkipThemAll
  Test: NumberHintsTests.openNumbersMatchTheTilesAndRowsWithoutOpeningSplitPartners
  Test: NumberHintsTests.openNumbersCountATileAndTheTabBesideItOnce

## Nesting
- Drag a tab and move the pointer a full step right → the line sets in a level and the drop puts it under the row above, as that tab's last, even one with nothing under it yet; never deeper than two levels, and never under or as a split.
  Test: NestedTabsTests.setInPastTheRowAboveADropGoesUnderIt
- While dragging, how far the pointer moved across since the row was picked up sets the level, a level per full step, the same by finger; less than a step either way is a slip and keeps the level it was picked up at, and back left of that step takes it back out.
  Test: NestedTabsTests.movingAcrossSetsTheCarriedRowInAndOut
- Drag a tab out of the sidebar, up over the bookmarks bar or the top of the window, and back → the move across counts again from where the pointer came back in; let go in its own place it changes nothing, and in another place it goes there at that place's own level, with no other row moving.
  Test: NestedTabRowsTests.outOfTheSidebarAndBackADriftDoesNotNest
  Test: BookmarksBarTests.aRowCarriedOverTheBarAndBackChangesNothing
- Drag a tab right in its own place → the line shows set in, right under the row above.
  Test: NestedTabRowsTests.draggedRightTheLineSetsInRightUnderTheRowAbove
- Carry a row or a picked set → its see-through copy hangs with its top at the pointer and a fixed step right of where it was held, as far as the screen has room, so the line's start and its indent show; a favorite's copy does the same over the list's line, while it's a row there. The step is set as it's picked up and doesn't change, so the copy moves at the pointer's step. The line's place, level and target don't change.
  Test: CarriedCardLeadTests.theCardHangsBelowAndRightOfThePointerForTheWholeDrag
  Test: CarriedCardLeadTests.nearTheScreensRightEdgeTheCardLeadsOnlyAsFarAsThereIsRoom
- While a row, a card, one page of a split or a picked set is carried → a mouse wheel or trackpad scroll moves the list under the pointer, in the window that started the drag and in a window the drag is over. The pointer stays, and the insertion line and drop follow the rows now under it. Over a card grid the scroll moves the grid, not the list. A sideways scroll does nothing. Held still or moving near the list's top or bottom edge, over rows too, by the mouse or a finger, the list keeps scrolling that way, faster nearer the edge, until the pointer leaves the edge, the list reaches its end, or the drag ends or is called off; while wheel or trackpad scrolls come, and for 0.3 seconds after, the edge waits.
  Test: DragScrollTests.theHelperFollowsTheWheelAndTheTrackpadAndClamps
  Test: DragScrollTests.aScrollMovesTheClipAndTheDropTogether
  Test: DragScrollTests.aScrollOverTheFavoritesGridMovesTheGridAndNotTheList
  Test: DragScrollTests.escAfterAScrollLeavesTheTreeAlone
  Test: DragScrollTests.aDragOverAnotherWindowScrollsThatWindow
  Test: DragScrollTests.aFavoriteCarriedOverTheListScrollsIt
  Test: DragScrollTests.theEdgeScrollWorksOverRowsAtTheTopAndBottom
  Test: DragScrollTests.aDragHeldAtTheEdgeKeepsScrollingUntilItLeaves
  Test: DragScrollTests.theEdgeScrollStopsAtTheListsEnd
  Test: DragScrollTests.theEdgeScrollEndsWithTheDrag
  Test: DragScrollTests.theWheelHasTheEdgeForAMoment
- The last tab under a tab leaves → that tab's chevron goes too.
  Test: NestedTabRowsTests.theChevronGoesWithTheLastTabUnderIt
- ⌃⇧→ (View › Tabs › Nest Tab) → the tab you're on goes under the tab above it at its level, with the tabs under it; ⌃⇧← (Unnest Tab) → it goes a level out, just after the tab it was under and that tab's run.
  Test: NestedTabsTests.nestTabGoesUnderTheTabAboveAtItsLevel
- ⌘Z after nesting or unnesting → the tab is back where it was; a relaunch keeps the nesting.
  Test: NestedTabsTests.nestAndUnnestTabUndoAndAreSaved
- Drag a tab with tabs nested under it into Pinned, at the root or into a folder → every tab comes down as its own pinned page, the tab first and the ones under it in order, in the same window or another; one ⌘Z puts them back with the nesting.
  Test: NestedPinTests.aNestedTabDraggedToPinnedRootTakesItsChildren
  Test: NestedPinTests.aNestedTabDraggedIntoAPinnedFolderTakesItsChildren
  Test: NestedPinTests.aNestedTabFromAnotherWindowTakesItsChildrenToPinned
  Test: NestedPinTests.undoAfterPinningANestedTabRestoresItsChildrenUnderIt
- Drag a tab with tabs nested under it to another space's dot in the same window → the tab and every tab under it, at any depth, move there in the same order and nesting, as they do into another window. A plain drag takes the dragged tab's whole run, once. A pick the user built moves only the marked tabs, plus the run a folded picked tab hides. One ⌘Z puts them back in the source space with their parents.
- Move to Space on a tab with tabs under it → it goes by the drag's own path, keeping every parent among the moved tabs. A single nested tab goes to the top, as a drag does; a picked set keeps its order at the end. One ⌘Z puts it back in the source space.
- Drag a nested run into the Tabs section after the space dot has already switched the window → the run keeps every parent and the source order, exactly as a drop into another window or onto the dot before the switch. It lands at the line's place, and one ⌘Z puts it back in the source space.
- Drag a nested run onto a tab group from another window, by another space's dot after its switch, or by a space swipe → the run joins the group as its last member and keeps every parent and its order. The group's row middle lands it last.
  Test: TabGroupCrossWindowTests.pickedNestedRunsCrossWindowsIntoAnOpenGroupStayWholeInPickOrder
- A group that takes a nested run → it stays open if it was open and closed if it was closed. One ⌘Z puts the run back and leaves the group as it was.
- Drag a plain tab to another space's dot → it lands at the top of that space's tabs, as before. The same after the dot's switch.
- ⌘-click a nested tab → the tab and every tab under it that shows are picked. ⌘-click one of them again → only that row leaves the pick, and the run above it stays picked. ⇧-click picks the range it always did and takes no tabs under it. ⇧-click the marked run again clears it from either end, the children in the range with it, and ⌘⇧-click keeps adding the range.
  Test: NestedPickingTests.commandClickingANestedParentPicksItsVisibleChildren
  Test: NestedPickingTests.commandClickingANestedParentDrawsAMarkOnEveryChild
  Test: NestedPickingTests.commandClickingAChildAgainRemovesOnlyThatChild
  Test: NestedPickingTests.commandClickingAChildAgainClearsOnlyItsMark
  Test: NestedPickingTests.commandClickingAMarkedParentAgainRemovesOnlyTheParent
  Test: NestedPickingTests.shiftClickingARangeDoesNotExpandNestedChildren
- Drag a picked tab → exactly the marked tabs move, to another window, another space's dot, a space swipe, or another place among the same window's tabs. A picked tab whose children are not marked moves alone. They stay where they were, one level up, and lose the parent that moved. A picked tab whose parent stays behind goes under the nearest tab above it that moves, at any depth. One with no moving tab above it lands where the drop puts it. A plain drag of an unmarked parent still takes its whole run. A picked parent that is folded takes its hidden run, because its children cannot be seen or unmarked. The pick keeps its order and every remaining parent link. A picked set's badge counts the same set that moves. One ⌘Z puts the whole source tree back at any depth, the tabs left behind under the parent that moved included.
  Test: SidebarCardDragTests.aFullNestedPickMovesEveryChildAsBefore
  Test: SidebarCardDragTests.aPickedParentAndLastChildMoveOnlyThePickedSubsetToAnotherWindow
  Test: SidebarCardDragTests.anUnpickedNestedChildStaysBehindAndLosesItsParent
  Test: SidebarCardDragTests.aPickedParentWithUnmarkedChildrenMovesAlone
  Test: SidebarCardDragTests.aPlainDragOfAnUnmarkedParentStillMovesItsRun
  Test: SidebarCardDragTests.aPickedParentMovesAloneToAnotherWindow
  Test: SidebarCardDragTests.aPickedParentAndLastChildMoveOnlyThePickedSubsetWithinTheWindow
  Test: SidebarCardDragTests.undoRestoresThreeLevelsAfterASubsetCrossesWindows
  Test: NestedTabsTests.aPickedChildLandsUnderItsNearestMovingParent
  Test: NestedTabsTests.aPickedGrandchildLandsUnderItsNearestMovingParent
  Test: NestedTabsTests.anUnpickedChildStaysBehindOneLevelUpWhenItsParentMoves
  Test: NestedTabsTests.aPickedChildWithUnmarkedGrandchildMovesAlone
  Test: NestedTabsTests.aFoldedPickedParentCarriesItsHiddenRun
  Test: SidebarCardDragTests.aParentPickedWithoutChildrenStillMovesItsWholeRun
  Test: NestedTabsTests.undoAfterAPickedParentMovesAloneRestoresTheSourceTree
  Test: NestedTabsTests.undoRestoresAChildLeftBehindUnderItsMovingParent
  Test: NestedTabsTests.undoRestoresTheWholeTreeAfterASubsetMove
  Test: NestedTabsTests.undoRestoresThreeLevelsAfterASubsetCrossesSpaces
  Test: NestedTabsTests.aPickedParentAndLastChildMoveOnlyThePickedSubsetToAnotherSpace
  Test: NestedTabsTests.aPickedParentAndLastChildMoveOnlyThePickedSubsetByTheDot
  Test: NestedTabsTests.aPickedParentMovesAloneByTheDot
  Test: NestedTabsTests.anUnpickedNestedChildStaysBehindOneLevelUpAcrossSpaces
  Test: NestedTabsTests.theDragBadgeAndTheMovedTabsAgreeForASubset
  Test: NestedTabsTests.undoAfterASubsetCrossesSpacesRestoresTheSourceTree

## Switching
- Go to a tab whose picture is of its page as it shows (the same size and address, the same light or dark, taken in the last day) → the picture is in the page's place at once, exactly where the page is, and the page takes over the moment it has drawn; the switch never waits on the page.
  Test: TabSwitchStallTests.heavyTabsSwitchWithoutWaitingForThePage
  Test: TabSwitchStallTests.aPictureStandsInOnlyForThePageAsItShows
- Go to a tab whose page is wider than a picture is taken (1280 points) → its picture stands in the same way, brought up to the page's size.
  Test: TabSwitchStallTests.aWidePagesPictureStandsInAtThePagesSize
- No such picture (none yet, one still being taken, an older one, one of another size, address or light or dark, or one from before the page was last shown) → the page's own color is in the page's place at once instead, and the page takes over the moment it has drawn, at most a second later; the switch never waits on the page.
  Test: TabSwitchStallTests.aPageWithNoFittingPictureComesUnderItsColorWithoutAWait
- A page that arrived, finished loading or was darkened (or no longer is) while out of sight → the picture taken as it was left never stands in for it, even at the same address; its color does.
  Test: TabSwitchStallTests.aPictureFromBeforeANavigationNeverStandsIn
- On every frame from the switch until the page has taken over → the page's place holds the chosen tab's page under its picture or under one plain color, which for a page that has loaded is exactly the color it then draws at its top left and middle; never another tab's page, and never a second color.
  Test: TabSwitchStallTests.noFrameOfASwitchShowsAnotherColor
  Test: TabSwitchStallTests.noFrameOfASwitchInAWideWindowShowsAPlainColor
- A page nothing of which has arrived yet (opened behind the others and gone to at once) → nothing covers it and its card is there without it, as below under Before a page shows, until the page has drawn; never white.
  Test: TabSwitchStallTests.noFrameOfASwitchShowsAnotherColor
  Test: TabSwitchStallTests.aPageWithNoFittingPictureComesUnderItsColorWithoutAWait
- A private window's page → its picture stands in only over that page in its own window, and is never kept on disk.
  Test: TabSwitchStallTests.aPrivatePagesPictureStandsInOnlyInItsWindow
- Memory short, or Zigzag in the background for 10 minutes → each open tab still has its own picture, which stands in as before.
  Test: TabSwitchStallTests.aTabsPictureStandsInAfterThePicturesInMemoryAreTrimmed
- A page in full screen, in the mini player, playing sound, in Reader, a PDF, Settings, or shown at a size of its own → it comes as before, once it has drawn, with nothing over it.
  Test: TabSwitchStallTests.aWaitForAPageToDrawIsNamed
  Test: TabSwitchStallTests.pagesThatComeAsBeforeGetNoCover
- No step of a switch between open pages holds the main thread half a frame, with 35 tabs in the sidebar.
  Test: TabSwitchStallTests.noStepOfASwitchAmongManyTabsIsSlow
- A click, scroll or typing while the picture shows → goes to the page under it, never the picture.
  Test: TabSwitchStallTests.heavyTabsSwitchWithoutWaitingForThePage

## Before a page shows
- A sleeping tab woken, one restored after a relaunch, or one whose page stopped and loads again, with a picture of that address in the same light or dark and at the page's size → the picture is in the page's place from the first frame, and the page takes over at once the moment it has drawn, with no fade; never WebKit's white in between.
  Test: PageSurfaceTests.aWokenTabShowsItsPictureUntilItsPageHasDrawn
- That picture on a page wider than pictures are kept in memory (1280 points) → sharp at the page's full size, from a full-size copy on disk, read as the picture goes up and let go with it. The latest 60 tabs' copies are kept.
  Test: WokenPageTests.aWidePagesPictureIsSharp
  Test: WokenPageTests.sharpCopiesArePrunedWithTheirTabs
  Test: WokenPageTests.onlyTheLatestSharpCopiesAreKept
- A page coming back that was scrolled → it takes over once it's where you were, on a page that fills in late or grows as it loads too. A page that has drawn waits for that at most 1.5 seconds under its picture, a quarter of a second with none, and is then still brought there as it grows, for ten seconds after it loads.
  Test: WokenPageTests.aWokenPageShowsWhereYouWere
- Scroll, click or type in a page coming back → it's seen at once and stays where you put it, never taken back to where you were.
  Test: WokenPageTests.yourOwnScrollWins
- A page coming back whose site is slow to answer → the page as it was kept is seen after a few seconds, and isn't moved once the site answers.
  Test: WokenPageTests.aSlowSitesKeptPageIsSeenMeanwhile
- Quit scrolled down a page → where you were is kept with the session, never for another page, and never for a private tab.
  Test: WokenPageTests.thePlaceIsKeptWithTheSessionOnlyForItsPage
- A tab's picture kept on disk → it knows the address of the page it shows, never of one still on its way, and whether the page was dark, so after a relaunch it stands in only for that page. One kept by an earlier version, which doesn't say so surely, never stands in.
  Test: PageSurfaceTests.aPictureNeverStandsInForThePageOnItsWay
  Test: PageSurfaceTests.aPictureKeptByAnEarlierBuildNeverStandsIn
  Test: PageSurfaceTests.aKeptPictureSaysWhatItIsOf
- No such picture, or a page opened in front → the page's own card is there until the page has drawn: the place, corners, edge and shadow of a page that has loaded, on a solid ground in the space's color, close to a page's in depth and light or dark as the window is. Never see-through, on clear glass too; a white, gray or black space's is neutral. Never the site's theme color, never white in a dark window. In a private window, Zigzag Mini or an installed app, their plain card.
  Test: PageSurfaceTests.aPageNotShownYetShowsTheSpacesSurface
  Test: LoadingCardTests.theCardIsSolidOnClearGlass
- Nothing drawn after 0.4 seconds → the site's icon, 32 points, fades in at the middle of the page's place with the site's name under it, as the address names it; a site with no icon yet has the globe its row has, which cross-fades to the icon if it comes. A page that draws sooner shows none of it. The progress line is the only thing that moves.
  Test: LoadingCardTests.theNameComesAfterAMoment
  Test: LoadingCardTests.whatTheCardSaysByTheWait
  Test: LoadingCardTests.theSitesIconTakesTheGlobesPlace
  Test: LoadingCardTests.aNewWaitStartsWithNothingSaid
- Nothing drawn after 8 seconds and still loading → "Taking longer than usual" under the name; nothing else moves for it. Press Stop → the words go; the icon and name stay.
  Test: LoadingCardTests.aLongWaitGetsWordsUntilStopped
- The page asks before any of it shows (a site's sign-in, a form about to be sent again) → its sheet is over its place, with no icon or name under it; they come back once it's answered and has faded out, if the page is still on its way.
  Test: LoadingCardTests.aQuestionTakesTheCardsPlace
- A tab you go to that has been loading for a while → its icon and name are there at once: the wait counts from when its load began.
  Test: LoadingCardTests.aTabGoneToLateSaysItsNameAtOnce
  Test: LoadingCardTests.goingToAnotherTabTakesTheCardAtOnce
- A page's place too small for the name (a small pane) → the icon alone, in the middle.
  Test: LoadingCardTests.aSmallPlaceHasTheIconAlone
- The page draws → it cross-fades from its card, in 0.12 seconds; with Reduce Motion, it's there at once.
  Test: LoadingCardTests.thePageCrossFadesFromItsCard
- VoiceOver on the card → one element, "Loading" and the site's name, with the words of a long wait after it.
  Test: LoadingCardTests.voiceOverHearsItOnce
- Swipe to a space whose page has nothing to show yet → its card slides in on the space's ground, with its icon and name if they show by then, and nothing changes as it lands; a page with a picture slides in as its card.
  Test: PageSurfaceTests.aSwipeDrawsAPageNotLoadedYetAsTheSurface
  Test: SpaceSwitchLookTests.aPicturedStripsColorsAreTheLiveStripsAtTheLift
- A split's sleeping pages woken together → each has its own picture, or its own icon and name, in its own card; while the cards move to their places, the cards without pictures.
  Test: PageSurfaceTests.aWokenSplitCoversEachPageInItsOwnCard
- The page never comes → its picture goes when you press Stop, the load fails, or 15 seconds pass, and the card shows without it; clicks go to the page under it all along.
  Test: PageSurfaceTests.aPictureOfAPageThatNeverComesLetsGo
- Leave a tab before its page has come → the picture it had stays; the empty page is never pictured.
  Test: PageSurfaceTests.aPageNotShownYetIsNeverPictured
- A page that has come but that WebKit doesn't say has drawn (a few words, then nothing more) → seen as it is after 3 seconds at most.
  Test: PageSurfaceTests.aPageHeldOpenIsSeenSoonAfterItComes
- The progress line → as on any load.
- A link or address in the same tab → the page before stays until the new one arrives, as ever; nothing covers it.
  Test: PageSurfaceTests.aLinkInTheSameTabKeepsThePageBefore
- A page that can't load (can't connect, timed out, a certificate warning, a proxy or Secure DNS failure, a page that stopped twice, a blocked address) → Zigzag's error page lies on the same card and ground, so only what's on the card changes, in Zigzag's type and buttons, light or dark with its window and never darkened by dark pages: the headline, the site, the message and one row of actions (the main one filled, the other and Details as plain words), with no picture and no wordmark. Only a certificate warning has a mark, a small shield beside its headline, over it in a narrow page. Go Back comes first on a blocked address, as on a certificate warning, and Return presses the first action.
  Test: PageSurfaceTests.anErrorPageLiesOnTheSpacesSurface
- The main button on Zigzag's own pages (Try Again) → a step lighter under the pointer and deeper pressed, as the app's own are.
  Test: ErrorPageTests.thePagesMainButtonLightensUnderThePointer
- A pop-up whose page can't load, gets a server error with nothing in it, or stops twice within ten seconds → the same error page in it, never a white window.
  Test: PopupFailureTests.aServerErrorWithNothingInItIsExplained
  Test: PopupFailureTests.aPageThatStopsAgainSaysSo
- A link that goes through a tracker's address, as newsletters' and emails' often do → the page it leads to opens; what pages load from that address is still blocked. An address the lists block as a page or a pop-up, like doubleclick.net, still shows the blocked page.
  Test: ContentBlockerTests.aLinkThroughAClickTrackerOpensThePage
  Test: ContentBlockerTests.onlyRulesMeantForPagesStopAPage
- A page stopped by a blocker while Zigzag's ad blocking is on for it → its error page says to turn off Ad blocking in Site Controls or allow the site in the extension; in a private window or a pop-up, which don't have that switch, it says to allow the site in the blocker.
  Test: SiteControlTests.aBlockedPageNamesAdBlockingWhereItsSwitchIs
- Details on the error page → the reason, the system's own words, Copy and, where it's offered, Visit this site anyway open under the actions; nothing above them moves or widens, and a second press closes them. From the keyboard and VoiceOver too, which says whether they're open.
  Test: PageSurfaceTests.detailsOpenWithoutMovingThePage
- Copy under Details → the system's own words are on the clipboard, and the button says Copied for a moment; nothing beside it moves.
  Test: PageSurfaceTests.copySaysCopiedForAMoment
- The error page at an address in Developer Mode, with JavaScript or styles off or every element outlined → it looks and works as anywhere else, and the choices are there again for the site's own page.
  Test: DeveloperMoreTests.theErrorPageIsLeftAsItIs
- The error page in a narrow or short page (a split, Zigzag Mini), with long words or a long host name → stays inside the page and scrolls down when it's taller; a long host name stays on one line and loses its start, never the domain it's registered under.
  Test: PageSurfaceTests.theErrorPageFitsItsPlace
  Test: PageSurfaceTests.theReasonStaysInsideANarrowPage
- The error page names a place in Settings (Settings › Network) → it isn't split at its ›, and in quotes in Chinese or Japanese it stays whole on one line.
  Test: ErrorPageTests.thePathToASettingHoldsTogether
  Test: PageSurfaceTests.thePathToASettingStaysOnOneLine
- The error page's words, and the site's name while a page loads → at least 4.5:1 on every space's card, in inks of the space's color, deeper or paler with Increase Contrast; light or dark as the card is.
  Test: ErrorPageTests.theWordsReadOnEverySpacesSurface
- The error page in a private window, Zigzag Mini or an installed app → on the plain card, its words light or dark as the card is.
  Test: PageSurfaceTests.anErrorPageOnAPlainCardFollowsTheCard
- The error page in a pop-up window → on the plain page color, light or dark with the window.
  Test: PageSurfaceTests.aPopUpsErrorPageKeepsItsGround
- The space's color changes under an error page → its words follow at once.
  Test: PageSurfaceTests.anErrorPagesWordsFollowTheSpacesColor
- Back or Forward to an error page → the error page as before, on its card, in the space's colors as they are now, and no visit in History.
  Test: PageSurfaceTests.anErrorPageComeBackToIsAnErrorPage
  Test: PageSurfaceTests.anErrorPageSwipedBackToIsAnErrorPage
- Back or Forward to an uncached page that fails again → the error takes the same place between its neighbors. Try Again still targets the failed address. If WebKit can’t identify the replacement document or scripts are blocked for the site, use the usual error load so its controls work.
  Test: PageSurfaceTests.anUncachedErrorKeepsBothHistoryNeighbors
- A site's page that comes just as an error page was on its way, or the other way round → each is what it is, whatever the timing or the address.
  Test: PageSurfaceTests.whicheverPageComesIsWhatItIs
  Test: PageSurfaceTests.aSitesPageNeverGetsAnErrorPagesScripts
- A picture of the error page → never stands in for the page at its address.
  Test: PageSurfaceTests.anErrorPagesPictureNeverStandsInForThePage
- From loading to the error page, and from the error page to the page (Try Again) → no white between: the card and its ground stay until the page has drawn.
  Test: PageSurfaceTests.anErrorPageLiesOnTheSpacesSurface

## Sleeping
- Leave a tab out of sight for an hour → it sleeps.
  Test: TabSleepTests.aTabUnseenForAnHourSleeps
- Leave a split or tile group, or take it apart → every page that was in sight counts from then, not only the one you were on.
  Test: TabSleepTests.everyPageOfASplitYouLeaveWasJustSeen
  Test: TabSleepTests.thePageYouWereOnInASplitStaysTheLastUsed
- A tab that played sound out of sight → its time counts from when the sound stopped.
  Test: TabSleepTests.aTabHeardUntilNowWasntLeftAlone
- Visit a tab or play sound in it while it waits to sleep → it stays awake even if you switch away or the sound stops before its turn.
  Test: TabSleepTests.aQueuedSleepRespectsAVisitOrPlaybackSinceTheIdleCheck
- The Mac asleep, its lid closed, with a tab out of sight → that time doesn't count, for the half hour of a file you picked either: the tab sleeps once it's been out of sight for the time chosen with the Mac awake.
  Test: TabSleepTests.theMacsOwnSleepIsntTimeAway
- Settings › Tabs › Put tabs to sleep after → 15 Minutes, 30 Minutes, 1 Hour, 2 Hours, 4 Hours or Never; 1 Hour until you choose. A tab out of sight sleeps after the time chosen, from the next look (within a minute), open tabs included.
  Test: TabSleepTests.eachChoiceSleepsATabUnseenForItsTime
  Test: TabSleepTests.anHourIsTodaysRule
- More than 20 tabs awake → one out of sight sleeps after a quarter of the time chosen, never under 15 minutes nor over the time chosen: 15 minutes for 1 Hour and less, 30 for 2 Hours, an hour for 4 Hours and Never.
  Test: TabSleepTests.manyAwakeWaitAQuarterOfTheChoiceButNeverUnderAQuarterHour
- Never → no tab sleeps for time alone; more than 20 awake, macOS saying memory is short, or memory critically short still put tabs to sleep, as with any choice.
  Test: TabSleepTests.neverSleepsNoTabForTimeButMemoryAndCrowdsStillDo
- A tab holding typed text, or one in use → it never sleeps on its own.
  Test: TabSleepTests.typedTextAndTabsInUseNeverSleep
- In use → in a call, sharing your screen, in the mini player or Picture in Picture, used by an AI app, or with a pop-up it opened still open (a sign-in window that reports back to it). Clear and the Archive leave it alone too.
  Test: UnloadedTabTests.aTabStaysAwakeWhileAPopUpItOpenedIsOpen
  Test: UnloadedTabTests.aPageSharingTheScreenIsKnown
- Text typed in an editor in a frame inside the page, or in a field in a web component → it counts too, until you send or clear it; what it says isn't kept.
  Test: WokenPageTests.textInAnEmbeddedEditorKeepsTheTabAwake
- A tab holding a file you picked, perhaps uploading → it stays awake too, so a sleep doesn't reload the page and cut the upload short, for half an hour from when the file was first seen; memory running short puts it to sleep anyway.
  Test: TabSleepTests.aChosenFileStaysAwakeToo
  Test: TabSleepTests.aChosenFileHoldsATabForHalfAnHourAtMost
- A tab whose page would ask before you leave it → sleeping never asks, and closing it asleep closes at once.
  Test: LeavePageTests.aSleepingTabNeverAsks
- Suspend Other Tabs in View › Tabs or a tab’s context menu → put other background tabs and open pins in this space to sleep in small batches. Leave the clicked split, visible pages in every window, favorites, sites kept awake and busy pages alone. Switching spaces lets the original batch finish. A page moved or visited while waiting stays awake.
  Test: MenuShortcutsTests.suspendOtherTabsKeepsVisibleAndProtectedPages
  Test: MenuShortcutsTests.anotherTabSelectedWhileWaitingStaysAwake
  Test: MenuShortcutsTests.switchingSpacesLeavesTheOriginalBatchRunning
  Test: MenuShortcutsTests.aTabVisitedAndLeftWhileWaitingStaysAwake
  Test: MenuShortcutsTests.aPageCanLeaveTheBatchWhileItsStateIsBeingRead
  Test: SharedTabsTests.aTabAnotherWindowShowsCantBeSuspendedHere
- Suspend Page on a running tab → it sleeps now, and you move to its opener or a neighbor.
  Test: SidebarRowMenuTests.theTabYoureOnGoesOutOfSightAsItSleeps
- While busy tabs wait to sleep, a visit, playback, a new favorite or a change of page or process keeps that tab awake. Show Tab points to a tab that actually slept.
  Test: TabSleepTests.busyTabsAreCheckedAgainWhenTheirTurnToSleepComes
- A busy tab holding a file you picked → only pointed out, never said to be asleep while it isn't.
  Test: TabSleepTests.aBusyTabKeptAwakeIsOnlyPointedOut
- A tab out of sight that shares its process with a page you can see in a Zigzag Mini or an installed app's window → not blamed for that page's work, nor put to sleep for it.
  Test: TabSleepTests.workYouCanSeeIsNobodysFault
- A video moves into the mini player while its tab is preparing to sleep → the same page keeps playing. Once the player closes, the tab can sleep again.
  Test: UnloadedTabTests.aVideoMovedToTheMiniPlayerAsItsTabSleepsKeepsItsPage
- Suspend Page on one that stays awake → a toast says what for: a call, your screen, Picture in Picture, the mini player when its video is there, sound, text you typed or a file you picked. One you just paused sleeps.
  Test: UnloadedTabTests.aPageInTheMiniPlayerStaysAwakeAndSaysWhy
  Test: UnloadedTabTests.aPageKeptForItsSoundIsntCalledTheMiniPlayers
- With tabs shared between windows, a tab another window shows → Suspend Page isn't offered.
  Test: SharedTabsTests.aTabAnotherWindowShowsCantBeSuspendedHere
- Suspend Page on a pinned page or favorite whose page is loaded, in its menu or the menu bar → it sleeps as a tab does and stays kept, its row or tile there; Unload Page is beside it.
  Test: SidebarRowMenuTests.aPinnedPageSleepsAndStaysPinned
  Test: ItemConsistencyTests.everyActionComesOutTheSame
- A tab goes to sleep → its page is let go, not paused, so WebKit can end its process.
  Test: PageReleaseTests.aSleepingTabLetsGoOfItsPage
- A tab closes or sleeps and macOS's Screen Time fails as its page goes → Zigzag keeps running, the pages closing after it still go, and Help › Report a Problem notes it.
  Test: PageRetirementTests.aThrowWhileStoppingScreenTimeIsCaughtAndNoted
- A sleeping tab in the tab list → it looks like any other tab, with no ring or mark on its icon.
  Test: UnloadedTabTests.inTheTabsListATabNotRunningHasNoRing
- Click a sleeping tab → it loads again where it was.
  Test: UnloadedTabTests.aSleepingTabClickedLoadsAgainWhereItWas
- Leave a tab while its page is still loading back, after a sleep or after it stopped → where you were and what you'd typed are kept, and are there once it has loaded; a page you saw and scrolled meanwhile keeps the place you left it at.
  Test: WokenPageTests.leavingBeforeThePageIsBackKeepsWhereYouWere
  Test: WokenPageTests.aPageHalfBackKeepsWhatIsntThereYet
  Test: WokenPageTests.whatYouTypeInAKeptPageGoesIntoTheOneAskedFor
- A page loading back can't load → where you were and what you'd typed are kept while Zigzag's error page shows, and are there once Try Again brings the page.
  Test: WokenPageTests.aPageThatCouldntLoadComesBackWhereYouWere
- Send or clear what you typed in a page still loading back → it stays gone: not kept as you leave the tab again, and not put back once the page has loaded.
  Test: WokenPageTests.whatYouSentWhileItLoadsStaysGone
- Send a form and leave its tab before the next page is here → once it is, what you typed and picked in the page before no longer keeps the tab awake; an error page in its place still does.
  Test: WokenPageTests.whatYouSentAsYouLeftNoLongerKeepsTheTabAwake
- A page too busy to answer as you leave it, with a page of another site here before it does → the answer isn't taken for that page's.
  Test: WokenPageTests.aLateAnswerIsntTakenForTheNextPages
- WebKit stops a page while a video you started is playing → on the automatic reload, immediately if visible or when you return to a background tab, if the same single video is ready and paused at the beginning, seek to its last known position without starting it. Leave streams, changed sources, a player already in use and ordinary reloads alone. Keep the position in memory only (#1021).
  Test: MiniPlayerPageTests.recoveryLeavesAPlayingVideoAtZeroAlone
  Test: WokenPageTests.aVisibleStoppedPageGetsItsVideoPositionBackOnlyOnce
  Test: WokenPageTests.aBackgroundVideoRecoversOnlyOnAutomaticReload
  Test: MiniPlayerPageTests.onlyASingleUserStartedVideoSavesItsPlace
- Go to a tab whose page stopped out of sight and has been loaded again since (Reload Page) → its page is there as it is, not loaded once more; one still on its way comes with that load.
  Test: WokenPageTests.aStoppedPageLoadedAgainIsntReloadedAsYouGoToIt
  Test: WokenPageTests.aStoppedPageOnItsWayAgainIsAskedForOnce
  Test: WokenPageTests.aPageStoppedAsItLoadsIsAskedForAgain
- A sleeping tab woken → its page has its sessionStorage back, and only that first page.
  Test: UnloadedTabTests.aWokenTabKeepsItsSessionStorage
- A sleeping tab's sessionStorage with an item too big to carry → the rest of it is still kept.
  Test: UnloadedTabTests.aBigItemDoesntCostTheRestOfTheSession
- On macOS 26 and later, a sleeping tab woken, or one brought back by a relaunch → it has the sessionStorage of every site and frame it held back too, not only its page's own: a sign-in page on another site it went through, a sign-in frame inside the page (Microsoft 365).
  Test: UnloadedTabTests.aWokenTabKeepsEveryOriginsSessionStorage
  Test: SessionCookiesTests.wholeTabSessionStorageIsKeptButNotPastClearing
- On macOS 26 and later, a page too busy to answer as its tab goes to sleep → its sessionStorage is still kept, read from WebKit rather than the page.
  Test: UnloadedTabTests.aPageThatNeverAnswersStillKeepsItsSessionStorage
- WebKit's network process ends while a tab sleeps (macOS ends it when memory is short) → woken, its page still has its session cookies and its sessionStorage, so it's still signed in.
  Test: UnloadedTabTests.aWokenTabStaysSignedInAfterWebKitsNetworkProcessEnds
- A page too busy to answer as its tab goes to sleep on its own → it sleeps once the page answers, with its sessionStorage, waiting up to 10 seconds when memory is short and 30 otherwise; shown again meanwhile, it stays awake.
  Test: UnloadedTabTests.aBusyPageSleepingForMemoryKeepsItsSessionStorage
  Test: UnloadedTabTests.aTabGoneBackToAsItGoesToSleepStaysAwake
- A page that never answers → it still sleeps for memory once the 10 seconds are up.
  Test: UnloadedTabTests.aPageThatNeverAnswersStillSleepsForMemory
- Zigzag starts while the Mac is locked, so the Keychain gives no key → nothing is written over the kept sign-ins, and within about 10 seconds of unlocking they come back: cookies where the site has set none since, and sessionStorage for tabs still asleep. A site cleared meanwhile stays cleared.
  Test: SessionCookiesTests.aLaunchWhileLockedPutsSignInsBackOnceUnlocked
  Test: SessionCookiesTests.theKeychainIsAskedOnceForEachProfile
- WebKit's network process has ended once → a sign-in after that is read within 30 seconds, so it comes back if the process ends again.
  Test: SessionCookiesTests.aProfileWhoseChangesMayGoUnheardIsSavedEachTime
- WebKit's network process ends while a tab is open → reloaded, its page still has its session cookies.
  Test: UnloadedTabTests.anOpenTabStaysSignedInAfterWebKitsNetworkProcessEnds
- A sleeping tab woken, or one restored after a relaunch → its page plays nothing with sound until you use it.
  Test: UnloadedTabTests.aWokenOrRestoredPageStartsNoSoundOnItsOwn
- An installed app or a Zigzag Mini back after Zigzag's own restart → the same: its page plays nothing with sound until you use it.
  Test: WebAppTests.anAppBackAfterARestartStartsNoSoundOnItsOwn
  Test: MiniWindowTests.oneBackAfterARestartStartsNoSoundOnItsOwn
- A sleeping tab woken, or one restored after a relaunch → its page is the site's page now, not a copy kept from before.
  Test: UnloadedTabTests.aRestoredPageIsTheSitesPageNowNotWebKitsOldCopy
- A sleeping tab woken, one restored after a relaunch, or a duplicated one, then Back or Forward, by button, menu or swipe, to a route of its page that WebKit no longer tells the page about (reddit) → if the page has drawn nothing for it within a second, the route is loaded from the site, with the history kept; a swipe's picture of it stays until that load has drawn. No reload is needed if the page draws the route, jumps to a heading or seeks to a chapter, including in a web component or nested frames from the same origin.
  Test: UnloadedTabTests.backInARestoredTabLoadsARouteThePageNeverDraws

## Locking the screen
- Lock the screen, then unlock it → Zigzag's windows show at once as they were, in the same order among other apps'
  windows, never held unseen as for a link's wake to Zigzag Mini.
  Test: MiniLinkWakeTests.unlockingNeverHoldsTheWindows
- After unlocking, once its wake has come to Zigzag or another app → a link from another app holds the windows
  for Zigzag Mini again.
  Test: MiniLinkWakeTests.theUnlockWakeIsTakenOnce
  Test: MiniLinkWakeTests.theLockIsHeardFromItsNotifications
- A see-through space's glass → it stays through the lock, so the window shows with it on unlocking.
  Test: MiniLinkWakeTests.theGlassStaysThroughALock
- The page in front while the screen is locked → it stays awake and isn't reloaded on unlocking.
  Test: MiniLinkWakeTests.theFrontTabStaysShownWhileLocked
- Show a mini player when you leave Zigzag on, and lock the screen with a video playing → it stays in its page.
  No test yet.

## Coming forward
- With another app in front, click a Zigzag window in Mission Control or App Exposé → it comes forward at once, never
  held unseen as for a link's wake to Zigzag Mini, so the other app's window doesn't show over it first.
  Test: MiniLinkWakeTests.eachWayZigzagComesForward
  Test: MiniLinkWakeTests.missionControlNeverWaits
  Test: MiniLinkWakeTests.theMissionControlShieldIsFound
- With a private window in front, a link from another app that opens in a tab, one in Zigzag's own windows, a page out of Zigzag Mini, open tabs from an import, a page an extension opens or a closed window's tab it reopens → the browser window you used last that isn't private; a Mini's page prefers one on this desktop.
  Test: SessionSafetyTests.withAPrivateWindowInFrontLinksGoToTheWindowUsedLast
- The browser window in front closed with a Zigzag Mini behind it → a link that opens in a tab goes to the browser window you used before that one.
  Test: SessionSafetyTests.onceTheWindowInFrontClosesLinksGoToTheOneUsedBeforeIt
- Open a link or a file with another copy of Zigzag (one on a disk image, say) while one runs → the running one opens it, and the other copy quits.
  Test: HeadlessTests.aSecondCopyHandsOverWhatItWasOpenedWith
- New Window or New Private Window in the Dock icon's menu, with another app in front or Zigzag hidden → Zigzag comes forward with the new window on top.
  Test: MiniLinkWakeTests.aWindowFromTheDocksMenuComesForward

## Handoff
- The key window's tab on an http or https page → offered to your other devices; never a private window, Zigzag's own pages, a file, an error page or this Mac's own address.
  Test: HandoffTests.onlyAWebPageAnotherDeviceCanOpenIsOffered

## Sound
- A tab playing sound or muted → a speaker one button gap before the ×'s place, drawn as the × is; clicking it mutes or unmutes that page.
  Test: RowSpeakerTests.theSpeakerMutesAndUnmutesItsPage
  Test: RowSpeakerTests.theSpeakerIsDrawnAsTheCloseIs
- At rest, under the pointer or the tab you're on → the speaker stays in that place; the × comes and goes in its own place after it, and the title fades right before the speaker in every state, as it does before the × on the tab you're on. Nothing else moves.
  Test: RowSpeakerTests.theSpeakerStaysOneSlotBeforeTheCloseInEveryState
- Same for pinned tabs, folders, every sidebar size and the sidebar on the right; a nested-tabs chevron sits before the speaker, an unread tab keeps its dot in the ×'s place.
  Test: RowSpeakerTests.aPinnedTabsSpeakerStaysPut
  Test: RowSpeakerTests.everySidebarSizeKeepsTheSpeakerOneSlotBeforeTheClose
  Test: RowSpeakerTests.folderRowsAndSidebarOnRightKeepTheSpeakerOnOneColumn
  Test: RowSpeakerTests.theNestedChevronSitsBeforeTheSpeaker
  Test: RowSpeakerTests.anUnreadPlayingTabKeepsItsDotInTheClosesPlace
- A split row → each page's speaker one gap before its own part's ×'s place, the same in every state.
  Test: RowSpeakerTests.eachPartOfASplitKeepsItsSpeakerBeforeItsClose
- A favorite's or pinned tab's tile → the speaker is a badge on the icon of the page that plays or is muted, one for each such page of a split or tile group; clicking it mutes or unmutes that page alone, and VoiceOver says which page after the name.
  Test: FavoriteTileStateTests.eachPageOfASplitTileHasItsOwnSpeaker
- A tab's menu, or an open pinned page's or favorite's → Mute Tab or Unmute Tab, even before it plays; it stays muted through a reload and sleep.
  Test: SidebarRowMenuTests.aTabCanBeMutedBeforeItPlays
- A tab, pinned page or favorite you muted, closed and brought back with ⌘Z or ⇧⌘T → still muted.
  Test: ReopenLastClosedTests.aMutedTabComesBackMuted
- Pause the video or audio a tab's sound came from → its speaker goes away after a moment, even if WebKit still says it plays.
  Test: MiniPlayerPageTests.aSoundFromAVideoEndsOnceItStops
- Sound playing in the page beside yours in a split → no Now Playing row for it, as you can see it; behind an enlarged page it has one.
  Test: SplitCloseTests.bothPagesOfASplitAreInView
- Pause a tab from its Now Playing card, then go to the tab and leave again → it stays paused, a call too, and its card is back with a Play that plays it.
  Test: NowPlayingTests.passingThroughATabPausedFromItsCardKeepsTheCard
- A tab paused from its Now Playing card falls asleep, on its own or with Suspend Page → its card goes, as there's no page left to play.
  Test: NowPlayingTests.aTabPausedFromItsCardThatFallsAsleepHasNoCard
- Click or press a key in a page paused from its card, in its tab, a split or Zigzag Mini → what was playing stays paused and the page's own Play plays it, with that same click too; from then on the card comes back only once the page plays again.
  Test: NowPlayingTests.aTabPausedFromItsCardPlaysAgainFromItsPage
  Test: NowPlayingTests.aTabPausedFromItsCardPlaysInZigzagMini
- A press before the frames have reported what was playing → the file stays paused until Play, just as after they answer.
  Test: NowPlayingTests.aPressBeforeTheFramesAnswerKeepsTheSongPaused
  Test: NowPlayingTests.aSongAlreadySuspendedByWebKitStillCountsAsAFile
  Test: NowPlayingTests.handingControlBackStopsAFileWebKitResumed
- The same in a page whose sound has no Play of its own (a call, one you only listen to too, or a game's Web Audio) → it goes on with that click or key; a song or video beside it stays paused.
  Test: NowPlayingCaptureTests.whatHasNoPlayOnItsPageGoesOnOnceYouPressInIt
- VoiceOver presses the page's own Play in a page paused from its card → it plays too.
  Test: NowPlayingTests.aPressThatIsntAClickPlaysATabPausedFromItsCard
- Reload a page paused from its card, or open another in its tab, while you're on the tab → the new page plays as any other.
  Test: NowPlayingTests.anotherPageInATabPausedFromItsCardPlays
- A page whose only sound is its own camera or microphone (recording, a level meter, playing itself back), even run through Web Audio, while it uses the device → no Now Playing card, and its video doesn't follow into the mini player; only the capture indicator shows. Mute stays in the tab menu and a muted tab keeps its unmute button. A file, a game's sound, a call's remote audio or any sound in another frame beside it keeps the card, and so does a page that only says so.
  Test: NowPlayingCaptureTests.aPagePlayingOnlyItsCaptureGetsNoCard
  Test: NowPlayingCaptureTests.aMicrophoneIsKnownAfterACollection
  Test: NowPlayingCaptureTests.realSoundAndACallsAudioKeepTheirCard
  Test: NowPlayingCaptureTests.theWordIsTakenOnlyWhileADeviceIsInUse
  Test: NowPlayingCaptureTests.aStoppedMicrophonesWordIsDropped
- A video plays on while its site goes to hundreds of videos without loading a page (YouTube) → what Zigzag runs in the page and watches it with stays the same, and its work per video doesn't grow.
  Test: LongVideoSessionTests.longSamePageSessionStaysFlatAndQuick

## Camera and microphone
- A tab whose page is using the camera or microphone → an orange dot after its title, the color the address bar's buttons are; VoiceOver says so after the name. A split row shows none for now.
  Test: RowCaptureDotTests.aTabHoldingADeviceSaysSo
- A favorite, a pinned tab's tile or a tile of the folded column, with no title for the dot to follow → a chip in the dot's orange on its icon, a camera or a microphone in it, in the speaker's place while no speaker shows there. A split's shows none, as its row.
  Test: RowCaptureDotTests.anIconWithoutATitleHasTheDevicesChip
- A device muted rather than stopped → the page still holds it, so the row's dot stays and the address bar keeps its button.
  Test: RowCaptureDotTests.aMutedDeviceStillCounts

## A page's own size
- A side typed beside Page Size, set with Return, Tab or a click away → that tab's page takes it, also when you've gone to another tab first; Esc, or something that's no number, leaves the size as it was. Return and Esc give the page the keys back.
  Test: PageSizeTests.aTypedSideIsSetWithReturnTabOrAClickAway
  Test: PageSizeTests.aSizeTypedIsItsOwnTabs
- A side only clicked, or half typed when the page is dragged, rotated or given a size from the menu → sets nothing; it says the size the page has.
  Test: PageSizeTests.aSizeFieldThatsOnlyClickedSetsNothing
- ↑ and ↓ in a side → one step each press, ten with ⇧, in a window too small for the page's size too.
  Test: PageSizeTests.theArrowKeysLoseNoStepInASmallWindow

## Frame rate
- A page on a 120 Hz display → it draws at the display's full rate, as in Chrome; Prefer Page Rendering Updates near 60fps in Settings › Developer › Feature Flags holds every page near 60 instead.
  Test: FeatureFlagsTests.pagesDrawAtTheScreensRateUnlessChanged
- A feature flag you changed → a Reset button beside its switch puts it back to its default; a flag Zigzag starts other than WebKit says so under its name.
  Test: FeatureFlagsTests.aFlagZigzagStartsOtherwiseSaysSoAndResetsToIt
- Developer Mode turned off with a feature flag changed → pages already open go back to the default, and take your change again when it's turned back on; many flags show once the page is reloaded.
  Test: FeatureFlagsTests.openPagesFollowDeveloperMode
- Every page Zigzag shows (tab, Mini, web app, pop-up, extension page, Reader) → starts at that same rate.
  Test: FramePacingTests.everyPageStartsAtTheChosenRate
- A page that misses more than a quarter of the display's frames in two of three one-second spells of scrolling → held near 60 fps, as in Safari, until its tab goes to another site; a page that keeps up stays at the full rate.
  Test: FramePacingTests.aPageThatCantKeepUpIsHeldNear60
  Test: FramePacingTests.aPageKeepingUpStaysAtTheFullRate
  Test: FramePacingTests.anotherSiteStartsOver
- Help › Report a Problem → says how many sites are held near 60 and names only those held since Zigzag opened, never the month's list.
  Test: FreezeReportTests.theReportSaysWhatChangesHowPagesScroll
- The same, for a site held since Zigzag opened → says why it was held: scrolling, or after clicks and keys.
  Test: FreezeReportTests.theReportSaysWhyEachSiteIsHeld
- Held near 60, a page that scrolls with fewer frames than it had at the full rate, and fewer than 60 → back at the full rate once scrolling stops, and its site isn't held again; one that keeps up near 60 stays held.
  Test: FramePacingTests.aHoldThatSlowsThePageIsLetGo
  Test: FramePacingTests.aHoldThatHelpsStays
  Test: FramePacingTests.aPageSlowerHeldGoesBackToTheFullRate
- A page that misses more than a quarter of the display's frames in two of three one-second spells after a click or a key press, scrolling or not (a page busy playing a video or animating on its own) → held near 60 fps the same way, once no button is held and clicks, keys and scrolling have stopped for a moment; held, the same let-go rule; a page that keeps up after clicks and keys, a playing video's too, stays at the full rate.
  Test: FramePacingTests.aPageThatCantKeepUpAfterClicksIsHeldNear60
  Test: FramePacingTests.aPageKeepingUpAfterClicksStaysAtTheFullRate
  Test: FramePacingTests.aHeavyPageIsHeldAfterClicks
- A page on a display faster than 60 Hz that answers clicks and keys late, a task queued as each comes running 100 ms or more after it in two of the last three, even while it draws on the display's beat (a YouTube video page on a 160 Hz display) → held near 60 fps the same way, at 160 Hz, 120 Hz or any rate above 60; on a 60 Hz display it isn't judged. Held, answering in time keeps it held; answering no quicker lets it go back to the full rate, judged by its frames only from then on, and its site isn't let go for good.
  Test: FramePacingTests.aPageAnsweringLateIsHeldThoughItsFramesKeepUp
  Test: FramePacingTests.clicksAnsweredInTimeHoldNothing
  Test: FramePacingTests.theRuleOnA160A120AndA60HzDisplay
  Test: FramePacingTests.aHoldForLateAnswersStaysOnlyWhenItHelps
  Test: FramePacingTests.aHoldForAnswersFromBeforeIsMeasuredAgain
  Test: FramePacingTests.aRealPageAnsweringLateIsHeldByItsAnswers
- A site let go after scrolling slower held → still held near 60 when it answers clicks and keys late, and held again at its next page; held for scrolling, it stays let go.
  Test: FramePacingTests.aSiteLetGoForScrollingIsHeldForLateAnswers
- A window moved to a display at another rate → its pages are judged at the rate of the display they're on now, never with frames from the one before; a page held there takes the setting as any held page does.
  Test: FramePacingTests.aWindowMovedToAFasterDisplayIsJudgedThere
  Test: FramePacingTests.framesFromAnotherDisplayAreNotMixedIn
- User input is never held: a page's rate never changes during a click, key or scroll, and a page in sight where a video or sound has played since it loaded, in any of its frames, is never hidden for a moment to change it, which would pause the video and drop a click. That holds wherever the page puts the video (an embed of another site, a dialog over the page, a shadow root, under a layer that takes the clicks), whatever it plays from (a file, a blob, a media source), and once the video is paused, so the click that plays it again is answered at once; it takes its new rate once its tab is out of sight, or at its next page. An address change within the page (a reel opened over a feed) isn't a next page.
  Test: FramePacingTests.aPagePlayingInSightIsNeverHiddenForItsRate
  Test: FramePacingTests.aStillPagePlayingInSightWaitsAndOneOutOfSightTakesItsRate
  Test: FramePacingTests.aPageWithAnEmbeddedVideoPlayingIsNeverHiddenForItsRate
  Test: FramePacingTests.aVideoInADialogFromAMediaSourceKeepsThePageInSight
  Test: FramePacingTests.aClickThatPausesTheVideoNeverHidesThePage
  Test: FramePacingTests.aRouteChangeKeepsThePageWaiting
- Once the main frame reports playback or Zigzag confirms it in another frame or a closed shadow root, another click and the pause after it need no further media query or page-wide search, even after a feed removes the clip (#1019).
  Test: FramePacingTests.aKnownPlayerNeedsNoFurtherSearch
  Test: FramePacingTests.hidingWhileWaitingForTheRateReply
- A page held near 60 → only that page's setting changes; other pages, new ones, and Zigzag's own sidebar, swipes and animations keep the display's full rate.
  Test: FramePacingTests.holdingAPageLeavesZigzagAtTheFullRate
- The same report, for a site held for late answers → says so: answering clicks late.
  Test: FreezeReportTests.theReportSaysASiteHeldForLateAnswers

## Mini player
- Leave a tab while a video plays with sound you can hear (it has a sound track, it isn't muted, its volume is above zero, and its tab is playing sound, as its row's speaker shows), at least 320 by 180 and half of it in view → it follows you into the mini player, every time you leave: however it started (you pressed play, it opened from a link or a thumbnail, the page played it next), however long it has played and however short it is.
  Test: MiniPlayerTests.aVideoYouStartedFollows
  Test: MiniPlayerPageTests.aVideoYouStartedFollows
  Test: MiniPlayerTests.aVideoThePageStartedFollows
  Test: MiniPlayerDockTests.aVideoThatStartedByItselfFollowsTheFirstTime
  Test: MiniPlayerDockTests.aVideoHeardAWhileFollows
  Test: MiniPlayerDockTests.aVideoOpenedFromAThumbnailFollowsTheFirstTime
  Test: MiniPlayerDockTests.aVideoYouPressedPlayOnFollowsTheFirstTime
  Test: MiniPlayerDockTests.aShortVideoFollowsTheFirstTime
- The same → the mini player is on screen within a tenth of a second of the switch being done, where Settings › Tabs › Mini player says, at the place and size it keeps, with a picture of the video in it from its first frame (the site's name on a dark card where no picture can be had); it fades in there in under a fifth of a second, never moving across the window. The page takes over under the picture with nothing moving or changing size.
  Test: MiniPlayerDockTests.theCardShowsAtOnceWithAPictureAndItsPageTakesOverInPlace
  Test: MiniPlayerDockTests.aVideoThatStartedByItselfFollowsTheFirstTime
- The same, with the video partly out of its page's view (scrolled on to the comments, half of it still showing) → the card has the video's own shape from its first frame, the part in view where it lies in it and black where the rest will be; nothing changes size as the page comes in and scrolls the video into view. A page scrolled just before you leave → the picture is of the video where it is now, never of the page around it.
  Test: MiniPlayerDockTests.aHalfScrolledVideoKeepsItsShapeThroughTheTake
  Test: MiniPlayerDockTests.aStillOfAPageScrolledSinceIsOfTheVideo
- The same, with no picture to be had in time → the site's name on the dark card, which fades from over the video when the page is in; a picture that comes after the dark card showed is left out.
  Test: MiniPlayerDockTests.theDarkCardFadesToTheVideoAndALateStillIsLeftOut
- Pause, play, a skip or the time line pressed on the card before its page is in → the page comes in at once and the card shows what the press did; close stops the video and the card goes.
  Test: MiniPlayerDockTests.aPressBeforeThePageIsInBringsItIn
- A video paused or muted a moment before you leave, or a page that goes elsewhere before the card has taken it → the card goes in its fade as soon as the page says so, never left on a still.
  Test: MiniPlayerDockTests.aVideoPausedJustBeforeTheSwitchLeavesNoCard
  Test: MiniPlayerDockTests.aPageGoneBeforeTheTakeTakesItsCardAway
- A mini player you minimized or closed earlier → it comes back the next time you leave its tab while its video plays with sound you can hear. Close stops the video, so it stays in its page until you play it again; minimize lasts until you go back to the tab.
  Test: MiniPlayerDockTests.aPlayerMinimizedOrClosedEarlierComesBack
- Leave a second tab whose video follows while the mini player shows another, and stay away three tenths of a second → the second takes the player; the first's video stops and its card goes. Back on the second tab sooner (⌘T, then ⌘W) → the first's card and video are left as they were.
  Test: MiniPlayerDockTests.aSecondTabsVideoTakesThePlayerAndTheFirstStops
- The same with the video paused, muted or its volume all the way down, in a tab you muted, or with Show a mini player when you switch tabs off → it stays in its page.
  Test: MiniPlayerTests.aVideoThePageStartedFollows
  Test: MiniPlayerDockTests.aMutedTabOrTheSettingOffKeepsItsVideo
- A video with no sound track left unmuted (a page's hero video, a clip shown as a GIF, a silent product video), however big → it never follows; one with sound you can hear does.
  Test: MiniPlayerTests.aSilentUnmutedLoopNeverFollows
  Test: MiniPlayerPageTests.aSilentUnmutedLoopNeverFollows
- Leave a tab and come straight back, within three tenths of a second (⌘T, then ⌘W) → the card that came goes in its short fade, with nothing of it left, and the video is still in its page, playing, the page never touched; with In the Sidebar chosen the sidebar makes no room and no row in it moves. Stay away and the page goes into the card three tenths of a second after you left.
  Test: MiniPlayerDockTests.aQuickOutAndBackLeavesNoCardAndAnUntouchedPage
- Come back to the tab just as its video is taken → the page is as it was, with nothing of the mini player's left running in it.
  Test: MiniPlayerDockTests.comingBackAsTheVideoIsTakenLeavesNoTimerInThePage
- The same, the first time you leave the tab, also with the player laid out again since you pressed play, right after the page moved to another address of its own, or with the mini player docked → it follows, as soon as the page says its video plays.
  Test: MiniPlayerDockTests.theFirstLeaveTakesAVideoYouStarted
  Test: MiniPlayerDockTests.leavingRightAfterPressingPlayTakesTheVideo
- Switch away just after clicking a page that hasn't reported any video → check once. If there's no video, release the page without polling. The check doesn't keep a draft out of Clear or prevent it asking before it closes.
  Test: MiniPlayerDockTests.leavingAfterClickingAnOrdinaryPageDoesNotPollIt
  Test: MiniPlayerDockTests.clearingImmediatelyAfterSwitchingStillAsksTheDraft
- The same, the page answering more than a second after you left → nothing is taken; the video never turns up later.
  Test: MiniPlayerDockTests.aPageAnsweringLateTakesNothing
- A now-playing row whose page plays a video the mini player isn't showing (one that didn't follow you, or minimized) → the row has Show Video, which puts that video in the mini player. Either the mini player shows the row's video or the row has Show Video, never neither: floating or docked, minimized, with the sidebar hidden or too short.
  Test: MiniPlayerDockTests.aRowWhoseVideoIsntShownOffersShowVideo
  Test: MiniPlayerDockTests.theRowOffersTheVideoWheneverThePlayerIsntShowingIt
  Test: MiniPlayerDockTests.aClosedTabLeavesNoShowVideoBehind
- Show Video → its glyph is the sidebar's when the video goes into the sidebar and picture in picture's when it floats; a click on it shows the video and leaves you on the tab you're on, and so does a double-click, or another click within half a second where the button was. A click elsewhere on the row goes to its tab, and a third quick click presses the button again.
  Test: MiniPlayerDockTests.aClickOnShowVideoShowsItAndStaysOnYourTab
  Test: MiniPlayerDockTests.aClickElsewhereOnTheRowStillGoesToItsTab
- The sidebar hidden or shown, moved to the other side, or Floating or In the Sidebar chosen, with no video in the mini player → Show Video's glyph follows at once.
  Test: MiniPlayerDockTests.showVideosGlyphFollowsTheSidebarAndItsSide
- The same row in the screen edge's sidebar → it has Show Video too.
  Test: MiniPlayerDockTests.theEdgeSidebarsRowShowsTheVideoToo
- Show a mini player when you switch tabs off → Show Video still puts the row's video in the mini player, and the setting stays off; the setting only decides whether videos follow you by themselves.
  Test: MiniPlayerDockTests.showVideoWorksWithTheSettingOff
- A feed's muted autoplay, even one you pressed → it never follows.
  Test: MiniPlayerTests.aMutedAutoplayFeedNeverFollows
  Test: MiniPlayerPageTests.aMutedAutoplayFeedNeverFollows
- A shop's small product video, smaller than 320 by 180, even one you pressed and can hear → it never follows.
  Test: MiniPlayerTests.aSmallProductVideoNeverFollows
  Test: MiniPlayerPageTests.aSmallProductVideoNeverFollows
- A card's preview inside a link → it never follows.
  Test: MiniPlayerTests.aHomepagesHoverPreviewNeverFollows
  Test: MiniPlayerPageTests.aVideoInAWebComponentFollows
- A video however far down a page that keeps many (a feed) → it follows, and its row has Show Video, as the page's first would.
  Test: MiniPlayerPageTests.aVideoFarDownALongFeedFollows
- When the newest player in a feed is audible, Zigzag skips reading playback state from earlier clips to detect sound. During media capture it still checks every stream (#1019).
  Test: MiniPlayerPageTests.aPlayingClipReportsSoundWithoutScanningTheFeed
  Test: NowPlayingCaptureTests.realSoundAndACallsAudioKeepTheirCard
- A video in a web component that keeps its player in an open shadow root → it follows, only it shows in the card, and its row has Show Video, as for one in the page itself, whatever soundless clips the page plays beside it.
  Test: MiniPlayerDockTests.aVideoInAWebComponentFollowsAndHasShowVideo
  Test: MiniPlayerPageTests.aVideoInAWebComponentFollows
  Test: MiniPlayerPageTests.aSilentClipDoesntKeepAWebComponentsVideoFromFollowing
  Test: MiniPlayerPageTests.aVideoInAWebComponentIsShownAloneAndGivenBack
- A page with several players of the same size from one site (a page of video solutions) → the card shows the one that's playing.
  Test: MiniPlayerTests.aFrameAmongSameSizedPlayersIsFoundByItsAddress
- A video the card can't show (protected, or in a frame it can't find on the page) → the site's name on a dark card instead of a black picture; its controls still play, pause and go back to the tab.
  Test: MiniPlayerTests.aPictureTheCardCantShowIsKnown
- A page's process ends while its video plays, and the page loads again → the old page's video is gone with it: the mini player never holds on to it, and its row has no Show Video for it. If the new page's video plays by itself within a couple of seconds, the mini player goes on with that one, its time moving; otherwise it goes.
  Test: MiniPlayerDockTests.aPageThatStoppedLeavesNoVideoBehind
  Test: MiniPlayerDockTests.aPageThatPlaysAgainAfterItStoppedNeverStandsStill
- The video in the mini player stops and one in another frame of its page plays → the mini player goes on with that one, its time moving as before.
  Test: MiniPlayerDockTests.aVideoInAnotherFrameTakesOverWithItsTimeMoving
- Going to another tab and back over and over while a video plays → the card takes it and gives it back each time, leaving nothing running or marked in the page.
  Test: LongVideoSessionTests.miniPlayerComingAndGoingLeavesNothingBehind

## Mini player when you leave
- Show a mini player when you leave Zigzag on, and switch to another app with the window covered, minimized, hidden or on a desktop no longer showing → after a moment the watched video moves into the mini player.
  Test: AutoPictureInPictureTests.movesOnlyOnceTheWindowIsOutOfSight
- The same, with the window minimized before you switch and no other Zigzag window in front → it moves into the mini player too.
  Test: AutoPictureInPictureTests.aWindowMinimizedBeforeYouLeaveIsTheOneYouLeft
- The same, with the window still partly covered, or another app's window beside it on the same display → the video stays in its page.
  Test: AutoPictureInPictureTests.aWindowStillOnScreenKeepsItsVideo
- The same, with the window still in view on another display → the video stays in its page until that window goes out of sight.
  Test: AutoPictureInPictureTests.aWindowOnAnotherDisplayKeepsItsVideo
- The same, with the window in view but the watched video scrolled entirely out of the page → after a moment it moves into the mini player; half of it still in view, or scrolled back before that moment, it stays in its page.
  Test: AutoPictureInPictureTests.aVideoScrolledOutOfThePageIsUnseen
  Test: AutoPictureInPictureTests.aVideoHalfOffThePageIsStillSeen
  Test: AutoPictureInPictureTests.aVideoScrolledBackWhileAwayIsSeenAgain
- The same, switching to the menu bar, the Dock, Spotlight, Notification Center or a system prompt → no regular app is in front, so the video stays in its page.
  Test: AutoPictureInPictureTests.onlyARealSwitchCounts
- The same, with a video you're not watching (muted, small, or one the page started that has played for under 10 seconds or is under a minute long) → it stays in its page.
  Test: AutoPictureInPictureTests.leavesVideosYoureNotWatching
  Test: MiniPlayerTests.leavingZigzagTakesOnlyAWatchedVideo
- The same, then the window is un-occluded or clicked elsewhere in Zigzag, visible on this desktop but not focused → the video, and the whole page, come back in the tab.
  Test: AutoPictureInPictureTests.aVisibleWindowGivesTheVideoBackWithoutBeingKey
- The same, with the window still on another desktop, minimized or hidden → the video stays in the mini player.
  Test: AutoPictureInPictureTests.aWindowSeenOnAnotherSpaceKeepsTheVideoInTheMiniPlayer
  Test: AutoPictureInPictureTests.aMinimizedOrHiddenWindowKeepsTheVideoInTheMiniPlayer
- The mini player clicked, then it goes by itself, minimized or closed while its window is on another desktop, minimized or hidden → that window stays there. Its return button still takes you to the window.
  Test: MiniPlayerDockTests.aCardGoingNeverBringsBackAWindowOutOfSight
- The same, but you switched to another tab in that window → the video stays in the mini player until you're on its tab again.
  Test: AutoPictureInPictureTests.anotherTabInFrontKeepsTheVideoInTheMiniPlayer

## Previous and next in the mini player
- A video in the mini player whose page set its own previous or next (the Media Session API's `previoustrack`, `nexttrack`) → Previous and Next buttons beside its 15-second skips, as in Safari's and Chrome's picture in picture; pressing one, its right-click menu's item or ⌘← / ⌘→ runs the page's own.
  Test: MiniPlayerPageTests.aPagesPreviousAndNextShowAndRunItsOwnHandlers
- A page that set neither → no Previous or Next.
  Test: MiniPlayerPageTests.aPageWithoutHandlersHasNoButtons
- The page takes one away → its button goes at once.
  Test: MiniPlayerPageTests.handlersTakenAwayTakeTheirButtons
- A card too narrow for five buttons → the 15-second skips give way to Previous and Next; play stays in the middle.
  Test: MiniPlayerTests.thePagesPreviousAndNextSitOutsideTheSkipsWhileTheyFit

## Mini player in the sidebar
- Click Dock in Sidebar on the now-playing row of the video in the mini player → the same mini player sits in the sidebar right above that row, as wide as the rows, covering none of the page; its buttons, its menu and its close do what they do floating.
  Test: MiniPlayerDockTests.dockingMovesTheSamePlayerIntoTheSidebar
- Leave a tab whose video goes straight into the sidebar → the card fades in at its place and size with a picture of the video in it, over the rows; the rows make room in one move under it when its page comes in, the card staying where it is; the floating player never shows on the way, and its row is the caption from its first frame.
  Test: MiniPlayerDockTests.dockingIsOneCleanMotion
- Undocked, the sidebar hidden, Floating chosen or closed before the docked card has shown → it fades in where it floats once it has its picture, or goes without showing; until it shows, the rows under it take the pointer.
  Test: MiniPlayerDockTests.aDockedCardNotYetShownFadesInWhereItFloatsOrGoesUnseen
  Test: MiniPlayerDockTests.aDockedCardNotYetShownTakesNoClicks
- A docked video folded into its row, and Floating chosen in another window or in Settings → it stays folded; shown again, it floats.
  Test: MiniPlayerDockTests.aFoldedVideoStaysFoldedWhenFloatingIsChosenInAnotherWindow
- Docked, click that button again (Undock from Sidebar) → it floats again, where and as big as it last floated.
  Test: MiniPlayerDockTests.undockingFloatsTheSamePlayerAgain
- Drag the floating mini player anywhere, across the sidebar too, and let go → it stays floating where it was let go, and floating stays the choice; docked, it stays in its slot. Only the dock button on the card or its row, and Settings, change the choice.
  Test: MiniPlayerDockTests.draggingOverTheSidebarNeverChangesTheChoice
- A double-click on the card's dock button → it presses it once.
  Test: MiniPlayerDockTests.aDoubleClickOnTheDockButtonPressesItOnce
- The dock button pressed by a key (Full Keyboard Access) or VoiceOver → as clicked. Right-click the docked video → the sidebar's own menu, an icon on every item, as its row's; floating, the Mac's.
  Test: MiniPlayerDockTests.theDockButtonTakesAKeyAndTheDockedMenuIsTheSidebars
- Let go of the floating mini player after dragging or resizing it, however long → its controls go a moment later, the pointer off it too.
  No test yet.
- Click Dock in Sidebar on the floating mini player itself, left of its minimize → it docks above its now-playing row, as from the row; docked, the same button (Undock from Sidebar) floats it again.
  Test: MiniPlayerDockTests.theCardsOwnButtonDocksAndFloatsIt
- The floating mini player over a window whose sidebar is hidden, or too short to show the docked video → it has no dock button.
  Test: MiniPlayerDockTests.theCardsOwnButtonDocksAndFloatsIt
- Docked or floating → the choice is kept for the next video and the next launch, the same in every window; it starts floating.
  Test: MiniPlayerDockTests.theChoiceIsKept
  Test: MiniPlayerDockTests.everyWindowFollowsTheSameChoice
- Docked, with the sidebar hidden, out over the page while hidden, too short to show the docked video, or its window out of sight → the mini player floats, from its first frame when you leave the tab that way; the sidebar shown or tall enough again, it goes back above its row. A video taken as you leave Zigzag floats, whatever the choice.
  Test: MiniPlayerDockTests.itDocksOnlyInASidebarShownInItsWindow
  Test: MiniPlayerDockTests.itFloatsWhileTheSidebarIsHiddenAndComesBack
  Test: MiniPlayerDockTests.aSidebarHiddenOrTooShortFloatsTheVideoAndDocksWhenItCan
- Floating, the sidebar hidden and brought out over the page, with the card in the way of the revealed sidebar card → the card moves clear to the sidebar's inner side, a margin away, following the drawer's curve; the sidebar tucking away pulls it back to its place. Either edge and the shorter floating sidebar do the same; a card that wouldn't cover the sidebar stays put, and a card at the screen edge moves above or below a shorter sidebar rather than off screen.
  Test: MiniPlayerTests.aCardOverTheRevealedSidebarMovesClear
  Test: MiniPlayerTests.aCardAtTheScreenEdgeMovesAboveAShorterSidebar
  Test: MiniPlayerTests.aCardThatCannotClearStaysOnScreen
  Test: MiniPlayerDockTests.itMovesAsideForTheSidebarOutOverThePage
- Dragged or resized while the sidebar is out over the page → it stays where you let it go, over the sidebar too, and stays there once the sidebar goes.
  Test: MiniPlayerDockTests.draggedOverTheSidebarOutOverThePageItStays
- Docked, its minimize button → the video folds into its now-playing row and plays on; the row's button (Show Video) brings it back.
  Test: MiniPlayerDockTests.minimizeFoldsTheDockedVideoIntoItsRow
- Folded, with the sidebar hidden or its window out of sight → it stays folded and plays on, never floating; the sidebar back, it's still folded into its row.
  Test: MiniPlayerDockTests.aFoldedVideoStaysFoldedWithoutASidebar
- Folded → the tab rows where it would be take the pointer, clicks and scrolling, and their hover previews show.
  Test: MiniPlayerDockTests.aFoldedVideoIsNotUnderThePointer
- A docked video closes as the next one docks → the next one stays docked.
  Test: MiniPlayerDockTests.aClosingCardLeavesTheNextOneDocked
- A window at the edge of having room, nudged taller and shorter, or other tabs' now-playing rows coming and going → the video keeps to one place: one that floated for lack of room docks only with 24 points to spare, one that docked stays until there is none.
  Test: MiniPlayerDockTests.aSidebarAtItsEdgeKeepsToOnePlace
- A window too short to leave the tab list six rows under the docked video → the video floats, never folded into its row with nothing showing, and docks once there's room.
  Test: MiniPlayerDockTests.aSidebarHiddenOrTooShortFloatsTheVideoAndDocksWhenItCan
  Test: MiniPlayerDockTests.aSidebarTooShortShowsNoSlot
- The sidebar on the right, or made wider or narrower → the docked video is as wide as the rows there.
  Test: MiniPlayerDockTests.theVideoFollowsTheSidebarsWidthOnEitherSide
- Docked → the card takes the video's shape at the rows' width, from 16:9 at its widest to square at its tallest; a video wider shows whole on the card's black above and below, a taller one (upright) whole in the middle of a square card, black on either side. The video's shape becoming known or changing → the card grows or shrinks upward from its row, which stays where it is.
  Test: MiniPlayerDockTests.theCardTakesThePicturesShapeFromWideToSquare
  Test: MiniPlayerDockTests.aTallerPictureResizesTheCardInPlace
  Test: MiniPlayerDockTests.aVideoOfAnotherShapeShowsWhole
- Docked in a window too short for the video's own shape, but tall enough for 16:9 → the card is as tall as leaves the tab list its six rows, never shorter than 16:9.
  Test: MiniPlayerDockTests.aShortSidebarFallsBackTowardWideBeforeFolding
- Docked, the pointer on the card → the shade and the controls cover the whole card, whatever the video's shape: play and the skips in the card's middle, the buttons in its top corner, the time line along its bottom.
  Test: MiniPlayerDockShots.dockedShapes
- Docked and showing → its now-playing row is the card's caption, right under it and as wide: the site's icon, the title, and the volume, the one control the card hasn't; a click on it goes to the tab. Play, undock and close are only on the card. Floating, folded, or once the video leaves the sidebar (undocked, closed, or its tab closed) → the row is a full row again; another tab's row is always a full row.
  Test: MiniPlayerDockTests.theDockedVideosRowIsItsCaption
  Test: MiniPlayerDockTests.theRowIsTheCaptionOnlyWhileItsVideoIsDocked
  Test: MiniPlayerDockTests.anotherTabsMediaKeepsAFullRow
- Docked → its now-playing row shows, even one hidden earlier or past the three newest; that row's Hide (its × while it's a full row) takes the video away with the row, and it plays on in its tab.
  Test: MiniPlayerDockTests.theDockedVideosRowAlwaysShows

## Renaming
- A tab's, pinned page's, folder's, group's or favorite's name left as it was, by Return or a click elsewhere → nothing is renamed and ⌘Z has nothing new to undo: a tab goes on following its page's title. A tab's name emptied → its page's title again.
  Test: PageItemTests.aNameLeftAsItWasRenamesNothing
- ⌘Z after renaming a tab → the name it had before, or its page's title, is back, also once the tab was closed and brought back; ⇧⌘Z gives it the new one again.
  Test: PageItemTests.renamingATabUndoes
- A tab closed while its name is being typed → the first ⌘Z brings the tab back.
  Test: PageItemTests.aTabClosedWhileItsNameIsTypedIsBackWithOneUndo
- Return or Esc in a name typed in the sidebar, or a click elsewhere in the window, a favorite's name saved or left, or the icon choices closed after typing in them → the page has the keyboard again, or Reader's article over it.
  Test: PageItemTests.thePageHasTheKeyboardAgainAfterARename
  Test: ReaderInSplitTests.theKeyboardComesBackToTheArticle

## Picked rows
- ⌘-click a row → it alone is picked. The row of the page you're on does not join the pick. A plain click selects and opens a row without picking it. ⌘-click toggles a picked row, and Shift-click extends from the anchor or clicked row.
  Test: FolderRowClickTests.commandClickingFolderRowsPicksThem
  Test: FolderRowClickTests.commandClickingATabRowMarksItOnTheFirstClick
  Test: FolderRowClickTests.commandClickPicksOnlyClickedRowsAndEscClearsASinglePick
- ⌘A with a pinned row picked → an open folder is picked and the pages in it aren't, as after a ⇧-click over them; filing or removing the picked rows leaves those pages in their folder.
  Test: FolderRowClickTests.selectAllPicksAnOpenFolderWithoutItsPages
  Test: SidebarRowMenuTests.afterSelectAllAFolderKeepsItsPages
- ⌫, ⌦ or ⌘⌫ with rows picked → picked tabs close and picked pinned pages are removed, once per press. Plain ⌫ and ⌦ change nothing for a pick; only ⌘⌫ acts, once per press, and only while the sidebar list still has the keys.
  Test: SidebarDeleteKeyTests.deleteClosesPickedRowsOnceAndOnlyWhilePicked
  Test: SidebarDeleteKeyTests.plainDeleteChangesNothingForPickedRows
  Test: SidebarDeleteKeyTests.plainDeleteChangesNothingForPickedTabs
  Test: SidebarDeleteKeyTests.commandDeleteClosesPickedRegularTabs
  Test: SidebarDeleteKeyTests.commandDeleteClosesASplitRowOnceLikeItsX
  Test: SidebarDeleteKeyTests.aMixedDeleteOfTabsAndCardsUsesOneUndo
  Test: SidebarDeleteKeyTests.undoAfterAMixedTabAndCardDeleteRestoresEveryTabAndCard
  Test: SidebarDeleteKeyTests.aPrivateWindowDeletesOnlyItsOwnTabs
  Test: SidebarDeleteKeyTests.pickingACardGivesTheListTheKeysAndFocusLeavingStopsCommandDelete
- One ⌘Z after that → every tab and pinned page it took comes back, and a pinned page that was open is open again.
  Test: SidebarRowMenuTests.aPickedTabAndAnOpenPinComeBackWithOneUndo
  Test: LeavePageTests.deletingAPinThatAsksWithATabIsOneUndo
- ⌘W with a folder picked, by ⌘A or by itself → its open pages with a row on show unload with the rest and stay in it; one open out of sight in a shut folder stays open. The picked rows' Unload does the same, and cards picked alone unload their open pages and stay.
  Test: SidebarRowMenuTests.commandWOnAPickedFolderUnloadsItsOpenPages
- ⌘W with only pinned pages that aren't open, or folders with no such page, picked → a beep: there's nothing to close, and they stay picked.
  Test: SidebarRowMenuTests.commandWWithNothingToCloseAmongThePickedRowsBeeps
- A press on empty sidebar space, below the rows or anywhere blank under the address, also one that goes on to drag the window → the picked rows let go; nothing opens or scrolls. ⌘- and ⇧-presses there keep them, and a double-click there still does what Settings says.
  Test: EverydayFlowsTests.aPressOnEmptySidebarSpaceLetsGoOfPickedRows
- A plain click or a right-click on a group of tabs' row with rows picked → they let go, and the group opens or shuts, or its menu opens, as ever.
  Test: FolderRowClickTests.aClickOnAGroupsRowLetsGoOfPickedRows
- Esc while the picked rows hold the keys → they let go.
  Test: SidebarDeleteKeyTests.escLetsGoOfPickedRows
- Picked tabs sent to another space with the one you're on → the window goes straight on to the next tab that stays, and none of the others opens or loads on the way. Pinned pages picked with them count as gone too, also one beside the tab you're on.
  Test: SidebarPostTestFixTests.pickedTabsGoToAnotherSpaceWithoutOpeningOnTheWay
  Test: SidebarPostTestFixTests.aTabAndThePinnedPageBesideItGoTogether
- A plain click on a row with rows picked → they let go, and that row's page is selected and shown.
  Test: EverydayFlowsTests.aPlainClickOnARowGoesToJustThatOne
- Drag picked rows onto the middle of a tab's or a pinned page's row → the line shows on that side of it, and they all land there, in order. Only one page alone is offered a split there.
  Test: SidebarPostTestFixTests.aPickedTabSetDroppedOnARowsMiddleLandsThereWhole
  Test: TabDropTests.aPickedSetOnATabsMiddleTakesTheGap
- Switching spaces → the picked rows let go.
  Test: EverydayFlowsTests.switchingSpacesLetsGoOfPickedRows

## Cards in the tab overview
- Right-click a card that isn't picked → its menu is for that card alone: picked cards let go, the arrow keys are on it, and the menu put away leaves nothing picked. On a picked card the menu is for all the picked ones.
  Test: TabSwitcherGridTests.aRightClickLeavesNoCardPicked
- Esc while a card is carried → it goes back to its place, nothing moves and the overview stays up; let go, it moves there.
  Test: TabSwitcherGridTests.escWhileCarryingACardPutsItBack

## Between windows
- Drag a tab into another window's sidebar → it moves there at the drop line and is shown; it isn't a closed tab, so ⇧⌘T has nothing to reopen.
  Test: OwnWindowTabsTests.aMovedTabLeavesOneWindowForTheOtherAsItIs
- Drag a tab from another window, a favorite, a pinned tile or a page out of a split to just under an open tab group's name → the line is set in, and it lands as the group's first tab, as a row of the same list does.
  Test: DragScrollTests.whatIsLetGoUnderAGroupsNameJoinsIt
- Drag a split to another window → it moves whole and stays a split.
  Test: OwnWindowTabsTests.aSplitMovesWholeAndStaysASplit
- Drag several picked tabs to another window, or out of every window → they move in order and the first is shown; the window they left goes straight on to the tab below them. The rest come as they were: asleep or not loaded, they stay so until you go to them, and ⌘Z brings them back the same way.
  Test: OwnWindowTabsTests.pickedTabsMoveToAWindowWithoutLoading
  Test: OwnWindowTabsTests.aSplitAmongPickedTabsStaysASplit
- Let several picked rows go among another window's tabs → they land together where its line was, in their own order, whatever mix of tabs, pinned pages and folders they are. Tabs alone go back with one ⌘Z.
  Test: SidebarPostTestFixTests.pickedTabsLandWhereTheOtherWindowsLineWas
  Test: SidebarPostTestFixTests.aPickedTabAndPinnedPageLandTogetherInTheOtherWindow
- The same with one of them in the mini player → its video plays on in the other window's mini player.
  Test: MiniPlayerDockTests.theVideoGoesAlongWhenItsTabMovesWithOthers
- Drag a tab's row out of every window → it moves into a new browser window there, a split or tile group whole; one ⌘Z in that window sends it back where it was.
  Test: ItemConsistencyTests.everyActionComesOutTheSame
- Drag a tab group by its name to another window's page, or out of every window → it's the same group there, its name, nested tabs and splits with it, and ⌘Z there brings it back as it was. A tab dragged out of a group goes alone.
  Test: OwnWindowTabsTests.aGroupMovesWholeAndComesBackAsItWas
- ⌘Z after a tab moved to another window → back in its own space, nested and grouped as it was, whatever the window it left shows by then.
  Test: OwnWindowTabsTests.aMovedTabGoesBackToItsSpaceParentAndGroup
- With windows sharing a space's tabs, a row dragged out of every window opens a window on that page; one ⌘Z there closes the window and no page, and the window it came from is on it again.
  Test: OwnWindowTabsTests.withSharedTabsUndoClosesTheWindowAndNoPage
- The new window opens around where you let go, moved in as far as it needs to be whole on that display.
  Test: WindowPlaceTests.newWindowsOpenWhole
- A window that's minimized or on another desktop isn't in the way → a drop where it would be opens a new window.
  Test: OwnWindowTabsTests.onlyAWindowInViewTakesADrop
- Drag a pinned page or a favorite, by its row or tile, out of every window → it opens in a new browser window there as a click opens it, a split or tile group side by side; its open pages go along, and it stays kept where it is. One ⌘Z in that window gives those pages back and closes what it opened.
  Test: ItemConsistencyTests.everyActionComesOutTheSame
- Drag a tab or pinned page from another window onto a group row → the row lights up and the line hides. The page joins the group at the end. At the gap above the first tab of an open group, it goes in first. Several picked pages keep their order.
  Test: CrossWindowGroupJoiningTests.aTabFromAnotherWindowLightsTheGroupRowItWillJoin
  Test: CrossWindowGroupJoiningTests.aPinnedPageFromAnotherWindowLightsTheGroupRowItWillJoin
  Test: CrossWindowGroupJoiningTests.aPinnedPageFromAnotherWindowOnTheGroupRowJoinsIt
  Test: CrossWindowGroupJoiningTests.aPickedSetOfPinnedPagesFromAnotherWindowJoinsTheGroup
  Test: CrossWindowGroupJoiningTests.aPinnedPageAboveAnOpenGroupsFirstTabLandsFirst
  Test: TabGroupDragWindowTests.aPinnedPageAboveAnOpenGroupsFirstTabInItsOwnWindowLandsFirst
  Test: CrossWindowGroupJoiningTests.aTabFromAnotherWindowBelowAnOpenGroupRowJoinsIt
- Drag a tab, nested run, or pinned page from another window to the gap below an open group's last tab → at the group's tab indent it joins the group at the end. At the top-level indent it lands after the group.
  Test: CrossWindowNestedSeamTests.aCrossWindowRowBelowAnOpenGroupsLastTabUsesThePointerIndent
  Test: CrossWindowGroupJoiningTests.aPinnedPageBelowAnOpenGroupsLastTabUsesThePointerIndent
- Drag a tab from another window just below a group's last nested tab, at that nested tab's indent → it becomes the last child of the same parent and stays in the group.
  Test: CrossWindowNestedSeamTests.anIncomingTabAtTheLastChildsIndentJoinsItsParentInsideTheGroup
- Drag a pinned page from another window one step deeper than a group member just above the gap → the page becomes a tab under that member. Undo restores the pin to its original position.
  Test: CrossWindowGroupJoiningTests.aPinnedPageFromAnotherWindowNestsUnderAGroupMemberAndUndoes

## Touch
- Touch and hold a row → its menu opens where the finger is, the same one a right-click opens.
  Test: TouchGesturesTests.aHeldFingerOpensTheMenuARightClickOpens
- Tap a row → its × and other hover-only buttons show until a finger lands outside the sidebar, another row is tapped, or the pointer moves over it.
  Test: TouchGesturesTests.aTapShowsARowsButtonsUntilThePointerOrAFingerElsewhere
- Tap just beside a row's showing × → the tab closes; a mouse click there is still the row's.
  Test: TouchGesturesTests.aFingerNearTheCloseButtonCloses
- A row's showing × takes a finger anywhere in 44 points around it, within the row.
  Test: TouchMovesTests.aRowsCloseTakesAFingerAcrossATouchTarget
- A finger's tap beside a small control (an icon button such as Back or Forward, a space's dot, a swatch), on what the control sits on → that control's, anywhere in 44 points around it; where two overlap, the nearer one's; on another control, a page or text, that one's own. The mouse clicks where it always did.
  Test: TouchMovesTests.aFingerBesideASmallControlTakesIt
  Test: TouchMovesTests.aFingersClickMovesOntoTheControlAndTheMousesDoesnt
- Tap an open favorite → its × shows, as hovering shows it, until a finger lands outside the sidebar, something else is tapped, or the pointer moves over it.
  Test: TouchGesturesTests.aTapShowsAnOpenFavoritesClose
- Tap the Tabs label above today's tabs → Clear shows, as hovering the list shows it, until a finger lands outside the sidebar or the pointer comes over the list.
  Test: TouchGesturesTests.aTapShowsClearAboveTheTabs
- Tap the mini player → its controls show, as hovering shows them; tap it again away from its buttons, land a finger elsewhere, or leave it 2.5 seconds → they go. Tap a button that shows → it does what a click does, and the controls stay.
  Test: TouchGesturesTests.aTapTogglesTheMiniPlayersControls
- Two taps on a tab, a space's dot or a resize edge → what a double-click there does (rename, edit the space, the usual width or even tiles).
  Test: TouchMovesTests.twoTapsOnAControlAreADoubleClick
- Taps on different tabs one after another → each selects its tab; two taps count as a double-click only on the same tab.
  Test: TouchMovesTests.tapsOnTabRowsSelectThem
- Two taps with a finger on the title bar strip's empty space, beside the traffic lights or the sidebar's buttons → what a double-click there does, once.
  Test: TouchMovesTests.theTitlebarHearsADoubleTapAndZooms
- Touch a page, then it opens a pop-up → the pop-up counts as clicked, as after a mouse click.
  Test: TouchGesturesTests.aFingerLandingRunsTheMouseDownHooks
- Touch and hold a row, slide onto its menu without lifting → the item under the finger lights; lift on it → it runs.
  Test: TouchMovesTests.slidingOntoTheMenuAndLiftingChooses
- A menu a finger opens, by touch and hold or by a tap on a control with a menu → rows 44 points tall, the same items, width and look, and its submenus the same; opened by the mouse or the keys, as before.
  Test: TouchMovesTests.aMenuAFingerOpensHasTouchSizedRows
  Test: TouchMovesTests.aTappedDropdownOpensItsMenuTouchSized
- Touch and hold a row, lift off its menu → the menu stays open, to be tapped.
  Test: TouchMovesTests.liftingOffTheMenuLeavesItOpen
- Touch and hold a row, then move away from its menu, or before it shows → the row is picked up and drags as with the mouse.
  Test: TouchMovesTests.movingAwayFromTheMenuPicksItUp
  Test: TouchMovesTests.aHeldRowsMenuStaysOutOfTheWayOfADrag
- Touch and hold a folder, a split, a favorite, a pinned tile, a space's dot, a tile in the folded column, an extension's button in the address or a bookmark in the bookmarks bar → it works as a held row: it lifts at the same moment, its menu opens beside the finger, moving away from the menu drags it, sliding onto the menu chooses, and no second menu opens.
  Test: TouchMovesTests.aHeldFolderRowHoldsLikeARow
  Test: TouchMovesTests.aHeldSplitRowHoldsLikeARow
  Test: TouchMovesTests.aHeldFavoriteHoldsLikeARow
  Test: TouchMovesTests.aHeldPinnedTileHoldsLikeARow
  Test: TouchMovesTests.aHeldSpaceDotHoldsLikeARow
  Test: TouchMovesTests.aHeldTileInTheFoldedColumnHoldsLikeARow
  Test: TouchMovesTests.aHeldExtensionButtonHoldsLikeARow
  Test: BookmarksBarTests.aHeldChipHoldsLikeARow
- Touch and hold a row, a favorite or a space's dot for about a third of a second → it lifts under the finger at once; move a few points → it's picked up and drags, and its menu doesn't open in the way.
  Test: TouchMovesTests.aHeldRowLiftsAndAMovingFingerKeepsTheMenuAway
- Touch and hold a row and keep still a moment after it lifts → its menu opens; let go → the row settles back.
  Test: TouchMovesTests.aStillLiftedRowOpensItsMenu
- Once a row has lifted under a finger, the list's scrolling can't take the finger; before that, moving scrolls the list at once.
  Test: TouchMovesTests.scrollingCantCancelAHoldOnceRecognized
- A row carried by a finger near the top or bottom of the list → the list scrolls that way, faster nearer the edge.
  Test: TouchMovesTests.theListScrollsNearItsEdgesFasterNearer
- A finger and the mouse drag a row the same way: reorder, into a folder, a split, another space.
  Test: TouchMovesTests.theMouseAndAFingerDriveTheSameDrag
  Test: EverydayFlowsTests.draggingARowReordersWhatTheSidebarShows
  Test: EverydayFlowsTests.aFolderIsMadeOpenedShutAndTakesADraggedTab
- Touch and hold one of several picked rows → they all lift; move, and they're carried together, as dragging them with the mouse does.
  Test: TouchMovesTests.holdingAPickedRowLiftsAndCarriesThemAll
- Drag the sidebar's edge with a finger → it resizes as with the mouse; a finger takes the edge anywhere 22 points either side of it, its full height.
  Test: TouchMovesTests.aFingerResizesTheSidebarByItsEdge
- At the sidebar's edge, first: the window's outer 12 points are macOS's, to resize the window; then a row held until it lifted drags as a row; then a finger moving sideways resizes the sidebar, not switching spaces; up and down scrolls. Further in, one finger sideways switches spaces. With the sidebar hidden there's no edge to take: a finger in from the page's edge pulls it out.
  Test: TouchMovesTests.theSidebarsEdgeTakesAFingerFirst
- A row carried by a finger out over the page → it keeps following the finger there until it lifts.
  Test: SplitDragTests.theWindowFollowsTheFingerOverThePage
- One finger sideways across the sidebar → the previous or next space, as two fingers on the trackpad; up and down scrolls.
  Test: TouchMovesTests.aFingerAcrossTheSidebarSwitchesSpaces
- Pinch in on a page at its usual size, with Pinch to show all tabs on in Settings › Tabs (off by default) → Show All Tabs, the same on the trackpad and a touch screen; off, zoomed in, pinching out, or a page that captures the pinch by cancelling Safari's gesture keeps the pinch and the page zooms. A page that only sets `touch-action` without capturing the gesture, such as a map's UI inside its canvas, opens Show All Tabs as any page does. Pinch out on a card → it opens.
  Test: TouchMovesTests.pinchingInAtTheUsualSizeOpensTheOverview
  Test: TouchMovesTests.pinchingForAllTabsIsOffUntilTurnedOn
  Test: TouchMovesTests.pinchingOutOnACardWithTheTrackpadOpensIt
  Test: TouchMovesTests.pinchingInOnAMapWithTheTrackpadIsTheMaps
  Test: TouchMovesTests.pinchingInOnAMapUIWithTheTrackpadOpensShowAllTabs
  Test: TouchMovesTests.pinchingInOnAnOrdinaryPageStillOpensShowAllTabs
  Test: TouchMovesTests.aPageCancellingTheGestureKeepsThePinch
  Test: TouchMovesTests.pinchingInOverAFrameThatLeavesPinchToTheBrowserOpensShowAllTabs
  Test: TouchMovesTests.pinchingInOverAFrameThatCapturesTheGestureKeepsThePinch
  Test: TouchMovesTests.pinchingInOnAMapWithFingersIsTheMaps
  Test: TouchMovesTests.pinchingInOnAMapThatDoesntCaptureTheGestureOpensShowAllTabs
  Test: TouchMovesTests.pinchingInOnAnOrdinaryPageWithFingersOpensShowAllTabs
- Two fingers sideways on a page → Back or Forward with the trackpad swipe's slide, when the Mac's touch setting and Zigzag's allow swiping.
  Test: TouchMovesTests.twoFingersOnAPageGoBackAndForward
- One finger on a page is the page's, two go back or forward; each decides only after the fingers have moved ten points.
  Test: TouchMovesTests.fingersOnAPageRouteByCount
- Fingers on a page keep to the axis they start on, as on an iPad: started within 50° of level, the page never scrolls up or down under them, and two of them go back or forward even when the first is already moving as the second lands; steeper than 65°, the page never scrolls sideways; in between, it scrolls as they go.
  Test: TouchMovesTests.fingersOnAPageKeepToTheAxisTheyStartOn
  Test: TouchMovesTests.aTouchScrollThatStartsSidewaysNeverScrollsThePageUpOrDown
  Test: TouchMovesTests.aSwipeWhoseFirstFingerLandsMovingGoesBackOrForward
- A hand landing two fingers on a page → the first finger may roll up to 10 points any way before the second lands, up to 120 ms later; the two then decide by their way since both were down, so a mostly sideways swipe goes back or forward and never scrolls the page up or down.
  Test: TouchMovesTests.aHandThatRollsAsItLandsStillGoesBackOrForward
  Test: TouchMovesTests.twoFingersDecideOnTheirWaySinceBothWereDown
  Test: TouchMovesTests.webKitsTouchScrollingWaitsForTheSwipe
  Test: TouchMovesTests.theOwnersSwipesGoBack
- Two fingers on a page, landing together or one a moment after the other → the swipe follows them alongside everything WebKit does with a finger on the page (its scrolling, and the mouse and pointer it makes of the first finger) and the window's own touch pan, none of which can shut it out before it decides; WebKit's scrolling still waits for it. Decided on back or forward, whatever WebKit began is called off; up and down, one finger, or a page that pans sideways itself, the page scrolls as before. Every swipe, not just the first, in a browser window, Zigzag Mini, a web app and the edge preview.
- As in Safari, two fingers sideways on a page are the page's only where it can still scroll that way under them (a carousel, a wide table), where something in it smaller than the page pans sideways under a finger itself (`touch-action`, a map), or over a frame; a page that eats wheel events or asks for no overscroll (YouTube, x.com), or sets `touch-action` on the whole page, still goes back and forward.
  Test: TouchMovesTests.twoFingersRouteBySpotAndShape
  Test: TouchMovesTests.touchActionTellsWhoPansSideways
  Test: TouchMovesTests.webKitsTouchScrollingWaitsForTheSwipe
  Test: TouchMovesTests.everyRecognizerOnThePageRunsAlongsideTheSwipe
  Test: TouchMovesTests.theRecordedSwipesAllGoOneAfterAnother
  Test: TouchMovesTests.decidingCallsOffThePagesScrolling
- Each touch gesture on a page → Help › Report a Problem notes the kinds of events it was made of, how many fingers were down when, how far they and any scrolls went, and what was decided (back, forward, scroll, pinch) and why, what the swipe itself got of the touches, and each touch recognizer's state changes in order with when they came; never an address or a spot on the screen. Only the last five gestures are kept.
  Test: TouchMovesTests.eachTouchGestureIsNotedForAProblemReport
  Test: TouchMovesTests.theReportSaysWhichRecognizerTookTheFingers
  Test: TouchMovesTests.onlyTheLastFewGesturesStay
- Three fingers on a page are left to macOS, which takes them for switching desktops.
  Test: TouchMovesTests.threeFingersRouteNowhere
- Two fingers sideways across the sidebar → the previous or next space, as one does.
  Test: TouchMovesTests.theSwipesAreTouchOnly
- Sidebar hidden, a finger in from the page's edge → the sidebar slides out under it; let go a third of the way out or with a flick and it stays, otherwise it slides back.
  Test: TouchMovesTests.aFingerFromTheEdgePullsOutTheSidebar
- A finger landing on the window's outer 12 points is left to macOS, which resizes the window there; the pull starts from 12 to 40 points in from the page's edge.
  Test: TouchMovesTests.theEdgeRules
- Sidebar hidden, no bar above the page, and a finger used in the window in the last 15 minutes → a sidebar toggle can show; the pointer moving, the sidebar shown or the bar above the page shown hides it. Over a page nothing shows by default; right after the sidebar hides with a finger in use it shows for 2 seconds, then fades.
  Test: TouchMovesTests.theGrabberShowsForARecentFinger
- Over a page, a finger's tap along the window's top from its edge on the sidebar's side to 16 points past the toggle (52 points down) shows the toggle with the traffic lights, and that tap does nothing else. Shown, it goes 3 seconds after the last finger there, at once when a finger lands elsewhere (that tap is the page's), or when the pointer moves.
  Test: TouchMovesTests.aTapWhereTheGroupSitsShowsItAWhile
  Test: TouchMovesTests.theTapThatShowsTheGroupClicksNothing
  Test: TouchMovesTests.theGroupGoesAfterItsTime
- Over a page, that toggle shows with the traffic lights as one group on the title bar's material, light or dark as the page's top, where the docked sidebar has its lights and toggle, left or right. In full screen, where the lights come down with the menu bar, the same tap shows it on its own; nothing stays over the page there, and nothing shows while a page has The Whole Screen. In a window its backing's curve runs alongside the window's corner. A finger takes it anywhere in 44 points around it, clear of the lights.
  Test: TouchMovesTests.theGrabberSitsWhereTheSidebarsToggleDoes
  Test: FullScreenBarTests.noToggleFloatsOverAFullScreenPage
  Test: FullScreenBarTests.theTouchGroupIsConcentricWithTheWindowCorner
- In split view with the panes' strips along the top of the page, it is a button in the top pane's strip on the sidebar's side instead, like the strip's own: before Back on the left, after the close button on the right.
  Test: TouchMovesTests.theGrabberJoinsTheTopPanesStrip
- Tap it → the sidebar shows in the window, as a click on the sidebar toggle does; drag from it → the sidebar follows the finger and stays or slides back as from the edge.
  Test: TouchMovesTests.aTapOnTheGrabberBringsTheSidebarOutToStay
- A finger's tap or pull that brings the sidebar out does only that: the sidebar now under the finger takes neither its click nor its tap; a mouse click there after is the sidebar's.
  Test: TouchMovesTests.aTapThatOpensTheSidebarDoesNothingElse
- Tap the sidebar toggle in the bar above the page with the sidebar hidden or out by touch → it docks, as a click does.
  Test: TouchMovesTests.aTapOnTheBarsToggleDocksTheSidebar
- Out by a finger, the sidebar stays until a tap on the page, a tab is picked, a finger on the page swipes it back, or the pointer moves.
  Test: TouchMovesTests.theEdgeRules
- Tap just beside the sidebar toggle in the bar above the page → it shows the sidebar; a mouse click there is still the bar's.
  Test: TouchMovesTests.theBarsToggleTakesAFingerBesideIt
- A finger dragging a page sideways → it scrolls, never Back or Forward.
  Test: TouchMovesTests.aFingerDraggingThePageIsNotATrackpadSwipe
- The trackpad's swipes, the pointer at the window's edge and the sidebar toggles work as before alongside all of it.
  Test: TouchMovesTests.theTrackpadsScrollsAreNotClaimed

## Menus
- Right-press a row, a favorite, a folder, a space or the sidebar's empty space (a two-finger click held on the trackpad, the right button held, or a Control-press) → its menu opens at once; slide onto an item without letting go → it lights; let go on it → it runs, and nothing under it is clicked.
  Test: MenuPressTests.aRightPressSlidOntoAnItemAndLetGoChoosesIt
  Test: MenuPressTests.aControlPressSlidOntoAnItemChoosesItWithoutAClick
  Test: MenuPressTests.aTabRowsMenuFollowsAPressThroughTheWindow
  Test: MenuPressTests.aRightPressOnTheSidebarsEmptySpaceSlidesThroughItsMenu
- Right-click an installed app's toolbar, or the top of its window with the toolbar hidden → its menu opens under the pointer.
  Test: WebAppWindowTests.theToolbarsMenuOpensUnderThePointer
  Test: MenuPressTests.aControlPressOnTheSidebarsEmptySpaceSlidesThroughItsMenu
- A row's menu open → no page preview comes beside it, and one already out goes as the menu opens.
  Test: SidebarIconsTests.noPreviewBesideARowsOpenMenu
- A right-click let go where it opened, or let go within a moment of the press → the menu stays open to click.
  Test: MenuPressTests.aRightClickInPlaceLeavesTheMenuOpenToClick
  Test: MenuPressTests.aQuickWobblyClickLeavesTheMenuOpen
- Slide onto a line, a heading or a dimmed item and let go → the menu stays open; slide off the menu and let go → it closes with nothing chosen.
  Test: MenuPressTests.lettingGoOnALineOrADimmedItemLeavesItOpenAndOutsideClosesIt
- Slide onto an item with a submenu → it opens beside it, as on hover; slide into it and let go on an item → that item runs.
  Test: MenuPressTests.slidingOntoASubmenuOpensItAndLettingGoInItChooses
- Press an item of an open menu, slide to another and let go → that one runs, once, an item in a submenu too; let go on a line, a dimmed item or off the menu → nothing runs and the menu stays open.
  Test: MenuPressTests.anItemPressedAndSlidToAnotherRunsThatOne
  Test: MenuPressTests.slidOffEveryItemNothingRunsAndTheMenuStays
  Test: MenuPressTests.slidOutOfASubmenuThatClosesStillChooses
- Press a menu button (a dropdown, the sidebar's +, a … button, the address bar's camera or translate button) → its menu opens on the press; slide onto an item and let go → it runs once.
  Test: MenuPressTests.aDropdownPressedSlidAndLetGoChoosesOnce
  Test: MenuPressTests.aMenuButtonPressedSlidAndLetGoChoosesOnce
  Test: MenuPressTests.menuButtonsOpenOnThePress
- Click a menu button with an unsteady hand, held a moment but never off the button → the menu stays open, as after a still click.
  Test: MenuPressTests.aShakyClickOnAMenuButtonLeavesItsMenuOpen
- A press whose drags and release the window never hears (the title bar's band) → the menu follows the pointer and the button itself, the same way.
  Test: MenuPressTests.aPressWhoseDragsNeverArriveStillChooses
- Right-click in a window behind another app, then click in that app → the menu closes. Its keys, Esc included, are that app's.
  Test: SidebarMenuTests.aMenuBehindAnotherAppClosesOnAClickInThatApp
- A menu or panel closes → what it covered under the pointer is hovered at once, a row with its ×; after a click, once the button is up.
  Test: SidebarMenuTests.theRowUnderAClosedMenuIsHovered
  Test: SidebarMenuTests.theRowUnderAMenuClosedByAClickIsHoveredOnceItLifts
  Test: SidebarMenuTests.theRowUnderASecondPanelWaitsForIt
- The same, the pointer still → nothing opens beside that row, also while you type a name from the menu's Rename: its hover card, a shut folder's panel, or its page at the screen edge comes once the pointer comes onto a row.
  Test: FolderPeekTests.aRowLitAsAMenuClosesOpensNothingUntilThePointerComesOntoIt
- Home or End in a menu, with an item lit or not → its first or last item that can be chosen.
  Test: SidebarMenuTests.homeAndEndGoToTheirEndsOfAMenuJustOpened
- The arrow keys, Home, End or a name typed, in a menu long enough to scroll → the item they reach stays lit, though others slide under a pointer left still; move the pointer onto another item and it lights.
  Test: SidebarMenuTests.keysGoOnPastAPointerLeftStill
- A very long title in a menu (a bookmark's, a page's) → it ends in "…" and shows whole under the pointer; the menu stays inside the window, and a submenu opens beside it where there's room.
  Test: SidebarMenuTests.aLongTitleIsCutShortAndSubmenusStayBesideIt
  Test: SidebarMenuTests.aMenuIsNeverWiderThanItsWindow
  Test: BackHoldEventTests.aPagesLongTitleInTheListShowsWholeUnderThePointer
- A menu in a window that hangs off the screen or goes behind the Dock → it slides up or sideways to stay in sight, its submenus and later items too; opened beside the Dock, it stays by the pointer or its button.
  Test: SidebarMenuTests.aMenuStaysOnTheScreenWhenItsWindowDoesnt
  Test: SidebarMenuTests.besideTheDockAMenuStaysByItsButton
- A menu a finger opens → the finger's slide and lift, as under Touch, not the mouse's.
  Test: MenuPressTests.aMenuAFingerOpensDoesntFollowAPress
- Right-click an installed app's toolbar, or the strip along the top while it's hidden → its menu opens at the pointer.
  Test: WebAppWindowTests.theToolbarsMenuOpensAtThePointer

## Back and Forward
- Press and hold Back or Forward for half a second → the pages that way, nearest first, in Zigzag's menu under the button; let go on the button and it stays open to click, Esc closes it. The sidebar's, the bar above the page's, a split pane's strip, Zigzag Mini's and a web app's.
  Test: SidebarRowMenuTests.holdingBackOpensItsListUnderItAfterTheDelay
  Test: SidebarRowMenuTests.everyBackAndForwardInAWindowListsItsPages
- A quick click on Back or Forward → one page that way, no list.
  Test: SidebarRowMenuTests.aQuickClickOnBackGoesOneStepWithNoList
- Hold, slide onto a page in the list and let go → that page.
  Test: SidebarRowMenuTests.pressDragAndReleaseOnAPageGoesThere
  Test: BackHoldEventTests.pressDragAndReleaseOnTheSidebarsBackGoesThere
  Test: BackHoldEventTests.pressDragAndReleaseGoesThereWhenTheDragNeverArrives
  Test: BackHoldEventTests.backAndForwardAreNotWindowDragArea
  Test: BackHoldEventTests.pressDragAndReleaseOnTheTopBarsBackGoesThere
- Back or Forward dimmed, with no pages that way → holding it opens nothing.
  Test: SidebarRowMenuTests.aDisabledBackOpensNothing
- A tab left with no history (an extension's page in place of a website's, or the other way round, or a sleeping tab another Mac moved) → Back and Forward are dimmed; in a tab a link opened, Back goes to the page that opened it.
  Test: UnloadedTabTests.aTabThatLostItsHistoryOffersNoBack
- A finger held on Back or Forward → the same list; slide onto a page and lift to go there.
  Test: SidebarRowMenuTests.aFingerHeldOnBackOpensTheSameList
- Right-press Back or Forward, the sidebar's in the title bar's strip too → the same list at once; slide onto a page and let go to go there.
  Test: BackHoldEventTests.aRightPressOnTheSidebarsBackSlidesToAPage
- Hold the mouse's Back or Forward button for half a second anywhere in a page window → the same list at the pointer; slide onto a page and let go to go there, let go anywhere else and it stays open to click. A quick press → one page that way, no list. The browser window, a split's pane under the pointer, Zigzag Mini and a web app.
  Test: SideButtonTests.holdingBackOpensItsListAtThePointerAfterTheDelay
  Test: SideButtonTests.aQuickSideButtonPressGoesOneStepWithNoList
  Test: SideButtonTests.holdSlideAndReleaseOnAPageGoesThere
  Test: SideButtonTests.everyPageWindowListsItsPagesForASideButton
- Two fingers sideways on the trackpad over a page with nothing that scrolls sideways under the pointer → the page starts sliding with the first steps, before the page has answered; a page that pans itself takes it back, and up and down never moves it.
  Test: BookmarkFolderTests.swipeArrowLeansInWhileThePageAnswers
  Test: SwipeGestureTests.aBackSwipeSlidesThePageOffTheOneBefore
  Test: BookmarkFolderTests.swipeArrowDoesntWaitOnABusyPage
  Test: SwipeSmoothnessTests.aBusyPageLeansWithinAFrame
- The page is asked about the spot under the pointer as two fingers touch the trackpad, before they move.
  Test: BookmarkFolderTests.aTouchDownsProbeIsForTheGestureAtItsSpot
- During a swipe back → the page slides right with the fingers off a picture of the page before, taken as it was left, which starts a quarter of the width behind, dimmed with the scrim at one level until the go-back point, and comes the rest of the way as it shows; the page's moving edge casts the soft panel shadow onto it. Forward is the mirror: the next page slides in from the right over this one, which goes a quarter back and dims. Clipped to the card, in a tab, a split pane, Zigzag Mini and the edge preview; it never takes the pointer.
  Test: BookmarkFolderTests.theSlidesLayoutBackAndForward
  Test: SwipeGestureTests.aBackSwipeSlidesThePageOffTheOneBefore
  Test: SwipeGestureTests.aForwardSwipeBringsTheNextPageOverThisOne
  Test: SwipeGestureTests.theSlideNeverTakesThePointer
- The moment the fingers cross the go-back point, the same distance letting go goes at (a third of the page, at most 180 scrolled points), back and forward, whatever the speed → going back, the page before lifts its dim and settles 12 points nearer its place with a small detent; either way the moving edge's shadow firms up, and the page gone to's icon and name show on a small panel at the edge swiped from (left going back, right going forward), in the middle of the page's height, one size the whole swipe: as wide as the part uncovered at the point allows, up to 180 points, its name cut short with “…”, the icon alone where its name won't fit. A flick that arms sooner taps and goes on letting go, but shows none of this before the point. Coming back under the line undoes it all, as it disarms. Reduce Motion: only opacity changes; the page gone to shows fully and the panel fades in.
  Test: SwipeGestureTests.crossingThePointThatGoesShowsOnThePage
  Test: SwipeGestureTests.crossingThePointUnderReduceMotionOnlyFades
  Test: SwipeGestureTests.thePanelAndTheGoBackPointAreTheSameEverySwipe
- The name on the go-back point's panel → centered on it by its caps, as every drawn label is.
  Test: SwipeGestureTests.theBadgesNameIsCenteredByItsCaps
- Once a swipe that goes has finished sliding → the page gone to covers the whole card, from its left edge to its right, and nothing of the page that left shows beside it, back or forward, with the sidebar shown, hidden or floating and in a see-through space.
  Test: SwipeExitTests.afterGoingThePageGoneToCoversTheWholeCard
- No picture of the page gone to (the first visit after a relaunch) → its own color as it was left, else the card's, with its icon and title centered; never blank.
  Test: SwipeGestureTests.aBackSwipeSlidesThePageOffTheOneBefore
- No picture of the page gone to → only its color as it slides, the panel carrying its name; its icon and title fade in in the middle of the card as it goes.
  Test: SwipeGestureTests.thePlaceholderShowsOnlyItsColorWhileThePanelHasTheName
- A one-color site icon (GitHub's) on the swipe's panel or the page gone to → drawn in that surface's own ink, as in the sidebar, so it reads in light and dark.
  Test: SwipeGestureTests.aOneColorIconTakesTheInkOfWhatItsOn
- A page that moves to its own routes (pushState, as GitHub does) → each route is pictured as it's left by a click, and once it has drawn, so a swipe back to it shows its picture on every frame.
  Test: EverydayFlowsTests.swipingBackToAPushStateRouteShowsItsPictureEveryFrame
- On a video feed, clicks, route changes and scrolling never queue a full-page swipe picture ahead of input. This includes a newly inserted video that starts before the first player report and a player paused after playback. Swiping uses an existing picture of that route or the page color. An ordinary page loaded afterwards gets its own picture.
  Test: EverydayFlowsTests.aVideoFeedDoesNotQueueSwipePicturesAheadOfClicks
- Going back to a page a form led to, which asks before it sends the form again → the page still showing isn't pictured in its place: a swipe back to it later shows its own picture.
  Test: LeavePageTests.askingOnTheWayBackLeavesTheSwipesPicture
- Back or Forward on a page that moves to its own routes (pushState or the Navigation API, as reddit does), by button or by swipe → the page draws the route gone to, at once, a moment later, at its next frame or by scrolling, and stays seen and drawing; a swipe's picture holds until the route has drawn, at most a second, never for a load that won't come, and the address and the page follow the route.
  Test: EverydayFlowsTests.backAndForwardOnAPageThatChangesItsOwnAddressShowTheRoute
- A tab keeps pictures of its last six pages, as sharp as the screen up to 3000 pixels a side, all tabs together under 96 MB, in memory only; taking one never holds up leaving the page, and they go with the tab.
  Test: BookmarkFolderTests.picturesAreAsSharpAsTheScreenWithinTheirSize
  Test: EverydayFlowsTests.swipingBackSlidesOffThePictureOfThePageBeforeAndGoesBack
- Pictures of pages more than one swipe from the one showing are kept compressed, and drawn again off the main thread once they are one swipe away, so a large display's six fit too; past the budget, other tabs give up theirs first.
  Test: BookmarkFolderTests.aTabKeepsItsSixPicturesWhileOthersTakeTheirs
- Memory short, or Zigzag in the background for 10 minutes → pages out of sight keep only their compressed pictures, drawn again as they come into view; the page in sight keeps the ones a swipe needs drawn.
  Test: BookmarkFolderTests.memoryShortLeavesPagesOutOfSightTheirCompressedPictures
- A click or a scroll's pause on a page pictured at the same address less than 3 seconds before → no new picture; where it was left is pictured once that has passed.
  Test: EverydayFlowsTests.clicksAndScrollsOnARouteJustPicturedTakeNoNewPictureEachTime
- A Quick Look document is pictured as its viewer shows it, never as the empty page under it.
  Test: EverydayFlowsTests.aQuickLookFileIsPicturedAsItsViewerShowsIt
- A file page is pictured with its bar across the top, as the card showed it, so its lines never sit where the bar was during a swipe.
  Test: EverydayFlowsTests.aFilePageIsPicturedWithItsBar
- Let go of a swipe that goes back or forward → the page slides the rest of the way off in 0.18 seconds, starting at the fingers' speed, and the page gone to fills the card, however long it takes to load: never a page left half across or a gap beside it. Its address, name and loading line show at once; its picture holds, and takes clicks and scrolls so none reaches the page that left, until the page itself commits, then fades into it. A load that fails puts the page that was there back under its own name. Trackpad or fingers on the screen, in a split pane and in Zigzag Mini.
  Test: SwipeExitTests.goingSnapsTheRestOfTheWayAndThePageTakesOver
  Test: EverydayFlowsTests.lettingGoNeverWaitsForThePageToLoad
- The page a swipe left names itself late or again while the page gone to loads → the tab keeps the name of the page gone to.
  Test: EverydayFlowsTests.aSwipedTabKeepsTheNameOfThePageItGoesTo
- A swipe to a route of the same page, on a site that keeps its name or says the one it already had → the tab ends on the name the page has.
  Test: EverydayFlowsTests.aSwipeWithinAPageEndsOnTheNameThePageHas
- A page with no title, opened after one that has one → the tab goes by its file name, else its site, never by the page before.
  Test: EverydayFlowsTests.aPageWithNoTitleDoesntKeepTheNameOfThePageBefore
  Test: SwipeExitTests.goingCarriesThePageOnUntilTheNextArrives
  Test: SwipeExitTests.aPageThatNeverArrivesStillGoesBackInPlace
  Test: SwipeExitTests.aNewSwipePutsACarriedPageBackFirst
- The page gone to still loading after 10 seconds → its picture holds on until it commits or fails; only a navigation that says neither and isn't loading puts the page back then.
  Test: EverydayFlowsTests.aSlowPageKeepsItsPicturePastTheWait
- Let go of a swipe too soon → the page springs back into place with a quick spring from the fingers' speed, and the page gone to with it.
  Test: BookmarkFolderTests.theSnapIsQuickAndStartsAtTheFingersSpeed
  Test: SwipeExitTests.callingItOffStillSpringsBack
  Test: SwipeExitTests.callingItOffInACardSpringsBackAndLeavesNothing
  Test: SwipeSmoothnessTests.lettingGoCarriesOnAtThePagesSpeed
- Reduce Motion → nothing slides: the page gone to fades in over the page with the fingers, and away again if let go too soon.
  Test: SwipeExitTests.reduceMotionLeavesThePageWhereItIs
  Test: SwipeExitTests.reduceMotionFadesThePageGoneToInstead
- Reduce Motion, let go of a swipe that goes → the picture of the page gone to takes clicks and scrolls until the page itself arrives, as it does after a slide.
  Test: SwipeExitTests.reduceMotionThePageGoneToTakesThePointerUntilItArrives
- Let go of a trackpad swipe a third of the page's width along, at most 180 scrolled points, or with a flick a third of that way → back or forward. Fingers on the screen: 100 points, or a third of a narrower pane.
  Test: SwipeGestureTests.swipeGoesAtAThirdCappedOrAFlick
  Test: SwipeGestureTests.aPlainPageGoesBackAndEndsClean
  Test: SwipeGestureTests.aFlickGoesShortOfTheDistance
  Test: SwipeGestureTests.aShortSwipeSpringsBackAndEndsClean
  Test: BookmarkFolderTests.theCommitDistanceIsUnchangedAndThePageHoldsBackPastIt
- While the fingers are down, the page moves with them point for point up to that distance, then holds back more the further they go, so a short swipe reads as complete.
  Test: BookmarkFolderTests.theCommitDistanceIsUnchangedAndThePageHoldsBackPastIt
  Test: SwipeGestureTests.thePanelAndTheGoBackPointAreTheSameEverySwipe
- While the fingers are down, the swipe arms the moment letting go would go back or forward: at the full distance, or while a flick is going fast enough a third of the way. Armed at the full distance, it stays armed while the fingers rest, and disarms only when they come back a little from the furthest they got. Armed by a flick, it stays armed while the flick keeps going and disarms as soon as the fingers slow right down or stop, so a swipe short of the distance, a pause, then letting go springs back. Letting go goes exactly when it's armed.
  Test: BookmarkFolderTests.aFlickFillsOnlyWhileTheFingersKeepGoing
  Test: BookmarkFolderTests.aFlickDisarmsOnlyPastTheMarginBack
  Test: SwipeGestureTests.aFlickArmsWithOneTapBeforeLettingGo
  Test: SwipeGestureTests.aPauseShortOfTheDistanceSpringsBack
  Test: SwipeGestureTests.movingBackPastTheMarginDisarmsWithNoTap
- The trackpad taps once as the swipe arms, by distance or by a flick, and again only if it disarms and arms again; fingers on the screen never tap. While the page may still keep the swipe for itself, it neither arms nor taps.
  Test: SwipeGestureTests.noTapWhileThePageMayStillKeepTheSwipe
  Test: BookmarkFolderTests.swipeTapsOnceAsItArms
  Test: BookmarkFolderTests.aFlickHoveringAtTheCutoffTapsOnce
  Test: SwipeGestureTests.aSlowSwipeTapsOnceAtTheFullDistance
  Test: SwipeGestureTests.touchSwipesNeverTap
  Test: EverydayFlowsTests.swipingBackSlidesOffThePictureOfThePageBeforeAndGoesBack
- A sideways gesture that starts where the page can scroll that way, or on a page that cancels its wheel events (a canvas, a map) → the page's for the whole gesture, even once it reaches its edge; only a new gesture there goes back. Mostly up and down, or turning sideways after starting up and down, is a scroll.
  Test: SwipeGestureTests.aSidewaysScrollerKeepsTheGestureUntilANewOneAtItsEdge
  Test: SwipeGestureTests.aPageThatCancelsWheelsNeverSwipes
  Test: SwipeGestureTests.upAndDownAndTurningSidewaysLaterScroll
- While the page slides before it has answered, the page gets only the sideways part of the scroll: it doesn't move up or down under the swipe.
  Test: SwipeGestureTests.whileTheArrowLeansInThePageOnlyGetsTheSidewaysPart
- A swipe whose end never arrives → it is let go as the fingers touch down again or its glide comes (armed, it goes back or forward; otherwise it springs back), and it ends when the pointer moves, a click, a key, the window or app going to the back, or after 3 seconds still; no picture, shifted page or page listener is left. The same in a tab, a split pane, Zigzag Mini and a web app.
  Test: SwipeGestureTests.aLostEndIsClearedByTheNextGesture
  Test: SwipeGestureTests.aLostEndWithTheArrowFilledGoesWhenTheFingersTouchAgain
  Test: SwipeGestureTests.aGlideWhileDecidingEndsClean
  Test: SwipeGestureTests.momentumWithNoEndIsTheRelease
  Test: SwipeGestureTests.aRestHoldsUntilTheWindowGoesOrItRunsOut
  Test: SwipeGestureTests.aRestEndsWhenThePointerMovesInAWindowThatDoesntTrackIt
  Test: SwipeGestureTests.leavingTheWindowMidSwipeEndsClean
  Test: SwipeGestureTests.aPageInACardSwipesTheSameWay
- A new swipe straight after one called off or one that went → it tracks from its first step. A scroll straight after one that went leaves the page carried on until the next one arrives.
  Test: SwipeGestureTests.aNewSwipeTracksAtOnceAfterOneCalledOff
  Test: SwipeGestureTests.scrollingAfterGoingLeavesThePageCarriedOn
- Each step of a swipe only moves layers: the page gone to and the edge's shadow are set up once as it starts.
  Test: SwipeGestureTests.eachStepOfASwipeIsCheap
  Test: SwipeSmoothnessTests.aSwipeAtTheTrackpadsRate

## Typing
- Switch a Chinese input method like Pinyin to English mid-word → the letters land without the spaces it showed between syllables ("ni hao" → "nihao"), on a page and in Zigzag's fields, as in Chrome; other input methods, Chinese characters and typing without one are left as they are.
  Test: IMECommitTests.aPageGetsTheLettersCommitted
  Test: IMECommitTests.aCancelledCompositionLeavesLaterTextAlone
  Test: IMECommitTests.aClickOrANewPageForgetsTheComposition
  Test: IMECommitTests.anAddressThePageChangesItselfKeepsTheComposition
  Test: IMECommitTests.aFieldLeavesOtherTextOverMarkedLettersAlone

## The loading line
- A page loads → the line along the card's top edge is where WebKit says the page is, and only there: it doesn't move between WebKit's steps, so a page that stops arriving holds still, and a site that never answers stays at the start, as Report a Problem says it's waiting for the server, never looking nearly done.
  Test: LoadingLineTests.theLineStaysWhereThePageStopped
  Test: LoadingLineTests.aPageThatNeverAnswersStaysAtTheStart
- The line hasn't visibly grown for a second → it breathes, fading softly in and out where it is, until the page moves it again; with Reduce Motion it dims instead. A page that keeps moving never breathes.
  Test: LoadingLineTests.aStillLineShowsItsWaitingUntilThePageMoves
  Test: LoadingLineTests.aMovingLineNeverWaits
- Its window covered, minimized or on another desktop → the breath stops, and picks up when the window can be seen again.
  Test: LoadingLineTests.anUnseenLineDoesntBreathe
- Two windows in spaces of different colors → each one's line is in its own space's color, whichever is in front.
  Test: LoadingLineTests.theLineIsInItsOwnWindowsColor
- A new page opened while the last one is still loading starts over → the line goes back with it; a lower value WebKit takes back within a tenth of a second leaves the line where it is, never dipping and bouncing back.
  Test: LoadingLineTests.aNewPageMidLoadTakesTheLineBack
  Test: LoadingLineTests.aMomentaryRestartDoesNotDipTheLine
- The load finishes → the line is whole, from wherever it was, and fades.
  Test: LoadingLineTests.theLineFinishesWhereItWas

## Slow loads in Report a Problem
- A page whose server doesn't answer for 10 seconds, or that shows nothing after 30 → Help › Report a Problem lists it with its site, the step it's stuck in ("waiting for the server", "receiving the page") and how long each step took, never the page's address.
  Test: LoadTimingsTests.aServerThatNeverAnswersIsNotedAsWaitingForIt
  Test: LoadTimingsTests.eachStepIsSaidInSeconds
- A page that loads normally → nothing is noted.
  Test: LoadTimingsTests.aNormalLoadNotesNothing
- A load is timed only while the Mac is awake; one the Mac slept through → nothing is noted.
  Test: LoadTimingsTests.aLoadTheMacSleptThroughNotesNothing
- A private window's page → never timed or noted.
  Test: LoadTimingsTests.aPrivateWindowsLoadIsNeverTimed

## Nested tabs as cards
- A tab nested at any level dragged to Favorites or the pinned tiles → its whole subtree becomes one card per tab, in list order. A tab under it that was not picked comes along as its own card, as the pinned-row landing does.
  Test: NestedCardTests.aNestedTabAtAnyLevelBecomesAFavoriteCard
  Test: NestedCardTests.aNestedTabAtAnyLevelBecomesAPinnedTile
  Test: NestedCardTests.aPickedParentsUnpickedChildComesAlongAsACard
- Several picked nested tabs, at one level or different levels, → their own cards in picking order, each subtree once. An ancestor and its descendant picked together never split.
  Test: NestedCardTests.pickedNestedTabsBecomeSeparateCardsInOrder
  Test: NestedCardTests.anAncestorAndItsDescendantAndTheSubtreeBecomeCardsInOrder
- One ⌘Z after nested tabs become cards → every one back in the Tabs section at its level, with children that were not picked under it again, in both windows for a cross-window move.
  Test: NestedCardTests.undoAfterPinningNestedTabsRestoresTheirLevels
  Test: NestedCardTests.pickedNestedTabsLandOnAnotherWindowsCardGrids
