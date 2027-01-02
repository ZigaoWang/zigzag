# Shortcuts

## Tabs and windows
- ⌘T → the command bar opens for a new tab; ⌘T again closes it.
  Test: MenuShortcutsTests.commandTOpensTheNewTabBarAndAgainClosesIt
  Test: EverydayFlowsTests.commandTThenCommandWGoesBackToTheTabYouWereOn
- ⌃⇧= → New Split View: an empty pane opens on the right of the current page, the command bar in it; ⌃⇧= again closes both. Where New Split View isn't offered, the item is off and ⌃⇧= does nothing, as with the other items.
  Test: MenuShortcutsTests.controlShiftEqualsOpensNewSplitView
- ⌘N → a new window; with no window open, the last closed one comes back instead.
  No test yet.
- A new window, or one a tab is moved to from its menu, opens a step down and to the right of the one it came from, always whole on a display: with no room to the right it starts again at the left edge, with none below at the top.
  Test: WindowPlaceTests.aNewWindowIsAStepOnAndStartsAgainWhereThereIsNoRoom
  Test: WindowPlaceTests.newWindowsOpenWhole
- ⇧⌘N → a new private window.
  No test yet.
- ⌘W → closes the command bar, the overview card, floating content or the picked rows and cards while the sidebar has keyboard focus, else the tab (undoable); picked cards unload and stay, picked tabs close, and a pinned split or group unloads every page. ⇧⌘W closes the window, ⌥⌘W the other tabs.
  Test: MenuShortcutsTests.commandWClosesWhatIsUpFirstThenTheTab
  Test: MenuShortcutsTests.commandWOnPickedCardsUnloadsThemAndLeavesTheSelectedTab
  Test: MenuShortcutsTests.commandWOnAMixedPickUnloadsCardsAndClosesTabs
  Test: MenuShortcutsTests.commandWOnPickedTabsStillClosesThem
  Test: MenuShortcutsTests.commandWAfterFocusLeavesTheSidebarClosesOnlyTheCurrentTab
  Test: MenuShortcutsTests.commandWWithNoPickStillClosesTheSelectedTab
- With cards or rows picked and the sidebar focused, File › Close Tab says Close n Tabs, counting the picked tab rows and every open page behind the picked cards. The picked count follows the same pick ⌘W acts on.
  Test: MenuShortcutsTests.theFileMenuTitleCountsPickedCards
- ⌘W in an empty window beside another that shows the shared tabs → the window closes; the tabs stay with the other.
  Test: SharedTabsTests.commandWClosesAnEmptyWindowBesideOneWithTheTabs
- ⌘W with the command bar open in Zigzag Mini, or in a window with a Mini over its page → the bar goes; ⌘W again closes the Mini.
  Test: InPageMiniHostTests.commandWPutsTheCommandBarAwayBeforeTheMini
- ⇧⌘T → the most recently closed tab or window comes back, across all windows.
  Test: ReopenLastClosedTests.theLatestClosedComesBackFirst
  Test: EverydayFlowsTests.shiftCommandTBringsBackAClosedWindow
- ⌥⌘↓ / ⌥⌘↑ (or ⇧⌘] / ⇧⌘[) → next or previous row as the sidebar shows it, wrapping, staying in the space.
  Test: TabNavigationTests.goesDownTheSidebarAndWraps
- ⌥⌘→ / ⌥⌘← → next or previous space, stopping at the ends.
  Test: MenuShortcutsTests.optionCommandArrowsGoThroughTheSpacesAndStopAtTheEnds
- ⌃⌘] / ⌃⌘[ in a pane of a split → Next Tab in Pane or Previous Tab in Pane, listed and changeable in Settings › Shortcuts.
  Test: MenuShortcutsTests.nextTabInPaneIsControlCommandBracket
- With Settings › Tabs › Vim keys on, ⌃J / ⌃K → next or previous row, ⌃H / ⌃L → previous or next space, beside the keys above; with the command bar open, ⌃J / ⌃K step its list instead. Off by default, and then the keys are the page's.
  Test: TabNavigationTests.vimKeysGoThroughTabsAndSpacesWhenOn
- A Vim key you gave a menu item in Settings › Shortcuts stays that item's.
  Test: TabNavigationTests.vimKeysLeaveAKeyYouGaveAMenuItem
- ⌃J / ⌃K given to Next Tab / Previous Tab in Settings › Shortcuts, with Vim keys on → still step the command bar's list while it's open.
  Test: TabNavigationTests.vimKeysGivenToNextTabStillStepTheCommandBar
- With Vim keys on, ⌃J / ⌃K step the list of Zigzag Mini's command bar while it's open.
  Test: TabNavigationTests.vimKeysStepZigzagMinisCommandBar
- With Vim keys on, ⌃J / ⌃K step the list of the command bar ⌃⌘N opens on its own.
  Test: TabNavigationTests.vimKeysStepQuickOpensCommandBar
- With Vim keys on, ⌃J / ⌃K step the list of New Tab's command bar in the sidebar from the screen edge.
  Test: TabNavigationTests.vimKeysStepTheEdgePanelsCommandBar
- ⌃Tab / ⌃⇧Tab → recent-tabs switcher by default; sidebar order when Settings › Tabs says so.
  Test: TabNavigationTests.controlTabFollowsTheSetting
- In the ⌃Tab switcher, ⌃ still held → ← / → step through the cards, wrapping at the ends as Tab does, and ↑ / ↓ by rows; Return switches. macOS's own ⌃-arrow keys (Mission Control, spaces) wait until it's gone.
  Test: TabNavigationTests.controlArrowsStepTheSwitcher
- ⌃Tab / ⌃⇧Tab with Settings › Tabs › ⌃Tab switches to › Recent Tabs in This Space → the recent-tabs switcher with only the space in front's tabs.
  Test: TabNavigationTests.controlTabInThisSpaceSkipsOtherSpaces
- Quit and open again → ⌃Tab goes through the tabs in the order you used them, whatever space they're in, pinned pages and favorites included.
  Test: SessionSafetyTests.recentTabsComeBackInTheOrderTheyWereUsed
- Tabs that order leaves out (used only in another window sharing the tabs, or saved by an older version) → they follow, the last used first.
  Test: SharedTabsTests.tabsWithNoSavedOrderComeBackByWhenTheyWereLastUsed
- ⌘1–⌘8 → that place in the sidebar, counting favorites, pinned tiles and page rows in order. ⌘9 or a number past the end → the last place.
  Test: NumberHintsTests.numbersGoToTheirPlaceAndNineToTheLast
- “⌘1–⌘9 count only open tabs” is off by default. Turn it on → the keys and the numbers shown while holding ⌘ skip unopened favorites and pins. Sleeping tabs still count. A split counts once and opens no closed partner. With no open page the keys do nothing. The tab overview still counts its own cards.
  Test: NumberHintsTests.numbersOpenSavedPagesByDefaultAndCanSkipThemAll
  Test: NumberHintsTests.openNumbersMatchTheTilesAndRowsWithoutOpeningSplitPartners
  Test: NumberHintsTests.openNumbersCountATileAndTheTabBesideItOnce
- ⌃1–⌃9 → that space; ⌃9 is the ninth, and a number with no space does nothing.
  Test: NumberHintsTests.spaceNumbersGoToTheirOwnSpaceAndNinthIsTheNinth
- Hold ⌘ or ⌃ a moment → the numbers show; pressing their own number keys keeps them up while the key is held, and any other key, a click or letting go hides them.
  Test: NumberHintsTests.theNumbersOwnKeysKeepThemShown
- ⌘Y → History, and ⌘, → Settings, each opens as a tab in the front window.
  No test yet.

## Sidebar keys
- ⌘⌫ on picked cards, rows, folders, live folders, tabs and tab groups → deletes and closes them. The card and its open page go, and no tab takes their place. A folder goes with its pages and every folder inside it. A live folder goes with its feed. A picked tab closes as ⌘W or its × does, both pages of a split, and a tab group closes every tab in it, each row counting once. One ⌘Z brings them all back, and ⇧⌘Z deletes them again. Tabs and groups alone say Delete Tab or Delete n Tabs. A mixed pick says Delete n items. Plain ⌫ does nothing to a pick, rows and cards alike.
  Test: SidebarDeleteKeyTests.commandDeleteDeletesASinglePickedCard
  Test: SidebarDeleteKeyTests.commandDeleteDeletesEveryPickedCard
  Test: SidebarDeleteKeyTests.commandDeleteDeletesAPickedFolder
  Test: SidebarDeleteKeyTests.commandDeleteDeletesALiveFolderAndItsFeedPages
  Test: SidebarDeleteKeyTests.commandDeleteDeletesSeveralLiveFoldersInOneUndo
  Test: SidebarDeleteKeyTests.commandDeleteWithNoPickDoesNothing
  Test: SidebarDeleteKeyTests.commandDeleteClosesPickedRegularTabs
  Test: SidebarDeleteKeyTests.commandDeleteClosesASplitRowOnceLikeItsX
  Test: SidebarDeleteKeyTests.undoAfterDeletingRegularTabsRestoresThemInTheirPlaces
  Test: SidebarDeleteKeyTests.aMixedDeleteOfTabsAndCardsUsesOneUndo
  Test: SidebarDeleteKeyTests.undoAfterAMixedTabAndCardDeleteRestoresEveryTabAndCard
  Test: SidebarDeleteKeyTests.aPrivateWindowDeletesOnlyItsOwnTabs
  Test: SidebarDeleteKeyTests.plainDeleteChangesNothingForPickedRows
  Test: SidebarDeleteKeyTests.plainDeleteChangesNothingForPickedTiles
  Test: SidebarDeleteKeyTests.plainDeleteChangesNothingForPickedTabs
  Test: SidebarDeleteKeyTests.deleteClosesPickedRowsOnceAndOnlyWhilePicked
  Test: SidebarDeleteKeyTests.pickingACardGivesTheListTheKeysAndFocusLeavingStopsCommandDelete
  Test: SidebarDeleteKeyTests.aPinnedSplitTilesXUnloadsBothPagesAndKeepsThePin

## Page
- ⌘L → the address opens for editing where it shows, with the current URL selected: in the bar above the page, or in
  the sidebar; with neither showing it, in the strip of the split pane you're in, or else at the top of the page where
  the bar's address would be. Return on it unchanged reloads.
  Test: MenuShortcutsTests.commandLSelectsTheAddressAndReturnUnchangedReloads
  Test: TopBarTests.commandLEditsTheAddressWhereItShows
  Test: PaneStripsTests.openLocationWithNoOtherAddressEditsThePanesStrip
  Test: EverydayFlowsTests.typingAnAddressAndReturnLoadsItInTheTab
- Another tab comes forward, or a space with no page, while an address is open for editing → the command bar closes, and that tab keeps its page. The new tab bar opened over a page stays when you go to another tab, with what you typed.
  Test: CommandBarArrivalTests.anotherTabClosesTheBarEditingAnAddress
  Test: CommandBarArrivalTests.aWindowsBarEditingAnAddressGoesWithItsTab
- ↓ or ↑ onto a search suggestion in the command bar → its words in the field, caret at the end, to edit or send with Return; the top row again, or Esc once, gives back what you typed. Pages, tabs, bookmarks and commands leave the field as typed.
  Test: CommandBarFillTests.arrowingOntoASuggestionFillsTheFieldAndUpGivesBackWhatWasTyped
  Test: CommandBarFillTests.escOnceGivesBackWhatWasTypedAndTheBarStays
  Test: CommandBarFillTests.onlySearchSuggestionsFill
- Typing on a filled suggestion → goes on from it, and the suggestions follow the new words.
  Test: CommandBarFillTests.typingOnAFillGoesOnFromItAndAsksAgain
- The search engine can't be reached as you type → the list has no suggestions, rather than those for the text before.
  Test: ProfileProxyTests.suggestionsThatCantBeFetchedAreNone
- Results coming up in the command bar under a pointer that isn't moving → what you typed stays chosen for Return; moving the pointer onto a row picks it.
  Test: CommandBarFillTests.aRowUnderARestingPointerIsPickedOnlyOnceItMoves
  Test: CommandBarFillTests.thePointerWhereTheBarOpenedPicksNothing
  Test: CommandBarFillTests.aBarOpenedAgainForgetsTheRowThatCameUnderThePointer
- Return right after the last letter, before History has said which site it completes to → it waits up to 0.15 seconds for the answer and opens that site; with nothing to complete, or no answer by then, it searches. Another letter, an arrow key, Esc or a click before then takes the Return back.
  Test: CommandBarFillTests.returnBeforeHistoryAnswersOpensTheSite
  Test: CommandBarFillTests.returnBeforeHistoryAnswersSearchesWhenNothingCompletes
  Test: CommandBarFillTests.returnWaitsOnlyAMomentForHistory
  Test: CommandBarFillTests.returnNeverWaitsWithNothingToWaitFor
  Test: CommandBarFillTests.returnNeverWaitsForAnAnswerAlreadyIn
  Test: CommandBarFillTests.aWaitingReturnIsDroppedByWhatYouDoNext
- Results still arriving while a row in the command bar is pressed → they wait for your next letter, and letting go opens the row you pressed.
  Test: CommandBarFillTests.suggestionsArrivingMidPressLeaveThePressedRowInPlace
  Test: CommandBarFillTests.aCompletionArrivingMidPressLeavesThePressedRowInPlace
- ⌘R → reload. ⇧⌘R → reload ignoring the cache.
  Test: DeveloperToolTests.shiftCommandRReloadsIgnoringTheCache
- ⌥⌘R → Reader on or off; on a loading page it waits, and ⌥⌘R again on that tab cancels the wait.
  Test: ReaderWaitTests.onlyTheSameTabCallsTheWaitOff
  Test: EverydayFlowsTests.readerComesOnOverThePageAndGoesOff
- The page redirects, moves to another route or loads a new document while its article is read → that page's article is not shown under the old page's address; leaving the page, closing its tab or closing its window stops the pending read.
  Test: ReaderReadTests.anArticleReadAfterThePageMovedToAnotherRouteIsNotShown
  Test: ReaderReadTests.anArticleReadAfterANewDocumentAtTheSameAddressIsNotShown
  Test: ReaderReadTests.leavingThePageStopsItsRead
- Reader's web process ends (memory runs short, a crash) → the article comes back where you were; again within a minute, Reader closes and the page shows.
  Test: ReaderTests.theArticleComesBackWhenItsProcessEnds
- ⌘[ / ⌘] (or ⌘← / ⌘→ when nothing is being edited) → back and forward.
  Test: MenuShortcutsTests.commandBracketsGoBackAndForward
  Test: PageShortcutsTests.commandLeftGoesBackOnePage
- ⌘F → the find bar; ⌘F again with its field focused hides it.
  Test: MenuShortcutsTests.commandFShowsTheFindBarAndAgainHidesIt
- ⌘F with the find bar open and the page in front → back in its field with the search selected; the page and the match stay.
  Test: FindCountTests.commandFBackIntoTheBarStaysOnTheMatch
- Back on a tab you were finding in → the find bar is back with its search, the page where you left it and the same match current; Return goes on from there.
  Test: FindCountTests.backOnATabThePageAndTheMatchStay
  Test: FindCountTests.backOnAPDFThePagesAndTheMatchStay
- More than 1,000 matches → the count says 1,000+, in full on pointing.
  Test: FindCountTests.overAThousandMatchesTheCountIsShort
- The sidebar slides out or in with the find bar open, on the right too → the bar goes along with the page's edge.
  Test: FindCountTests.theBarRidesTheSidebarsSlide
  Test: EverydayFlowsTests.findInPageCountsWhatIsTyped
- Esc with the find bar open → it closes and the page stays, the reading view included.
  Test: ReaderToggleTests.theFindBarTakesEscBeforeReader
- Esc with the find bar open and a panel or menu over the page → that closes first; mid-word in an input method, Esc drops the word and the bar stays.
  Test: FindCountTests.anInputMethodsWordAndEscAreItsOwn
- ⌘G / ⇧⌘G → next or previous match, opening the find bar if it's closed.
  Test: FindCountTests.findNextWithTheBarClosedStepsOnce
- ⌘E with text selected on a page, in Reader or in a PDF → the find bar finds it, and the match you're on is the one you picked; ⌘J scrolls back to what's selected, in all three.
  Test: FindCountTests.useSelectionForFindStaysOnTheWordYouPicked
- ⌘G on Settings → off: Settings finds in its own field.
  No test yet.
- Finding in a PDF that's still loading → no count yet; once it's here, the bar finds in it by itself.
  Test: FindCountTests.findingInAPDFStillLoadingWaitsForIt
  Test: FindCountTests.thePageUnderAPDFIsntCounted
- ⌘D → Pin Tab: pins the page to the end of the space's pinned pages without asking.
  Test: MenuShortcutsTests.commandDPinsAtTheEndOfPinnedWithoutAsking
- ⇧⌘D → Pin Tab to Folder: always asks which folder of the space and what name.
  Test: SavePathTests.shiftOnEveryPathAsksWhere
- Bookmarks › Bookmark Page… → no keys of its own, so ⌘D is the one key that keeps a page; Settings › Shortcuts can give it some. ⇧⌘B → the bookmarks bar shown or hidden; ⌥⌘B → the Bookmarks page, as in Chrome and Safari.
  Test: MenuShortcutsTests.bookmarksKeepChromesKeysAndBookmarkPageHasNone
- ⌘+ (or ⌘=) / ⌘− → zoom in or out by steps, saved per site; ⌘0 → back to the default page zoom in Settings.
  Test: ZoomStepperTests.stepsInAndOutThroughTheLevels
- A pop-up window → each site in it shows at its saved zoom, or the default page zoom, as in a tab; in a private one, a zoom you choose lasts while the page stays on that site. An extension's own page there has its own zoom, not the one of a site shown before it.
  Test: PopupWindowTests.aPopUpShowsEachSiteAtItsZoom
  Test: PopupWindowTests.aPageWithNoSiteHasItsOwnZoomBackInAPopUp
  Test: PopupWindowTests.aPrivatePopUpKeepsYourZoomWhileOnTheSite
- ⌘0 on a page you've pinched in on → its usual size, in an installed app's window as in a tab.
  Test: WebAppWindowTests.actualSizeUndoesAPinch
- ⌘+, ⌘− or ⌘0 in Zigzag Mini → a toast says the zoom, as in a browser window.
  Test: MiniWindowTests.itsCommandsAreABrowserWindows
- Page zoom changed in Settings › Appearance → open pages at the old one take the new one at once, in tabs, installed apps' windows and Minis; a site with its own zoom, and a Mini's section, keep theirs.
  Test: ZoomStepperTests.pageZoomReachesInstalledAppsAndMinis
- ⌘P → print; a PDF prints as itself.
  No test yet.
- A page finishes printing, or saving with Export as PDF… → the window says so and Zigzag goes on, though WebKit prints on a thread of its own.
  Test: PagePrintingTests.aPageSavesAsAPDFAndSaysSo
  Test: PagePrintingTests.thePrintThreadReadsAppKitsContentViewGetter
  Test: PagePrintingTests.thePrintThreadDefersTheEmptyPageMarkToTheScreen
- ⌘P, or File › Print…, in an installed app's window → prints its page.
  Test: WebAppWindowTests.theAppsMenuBarPrintsItsPage
- An empty tab in front → Copy Link, Copy Link as Markdown, Print…, Export as PDF…, Use Selection for Find and Jump to Selection are gray.
  Test: MenuShortcutsTests.itemsWithNothingToTakeAreGray
- ⌘S → Save Page As: a web archive, or the file itself for a PDF, picture, video, sound or text, by what the page is and not by what its address ends in; a file in a viewer is saved as itself, and one on your Mac is copied.
  Test: PageSaveTests.aPageIsSavedAsAnArchiveWhateverItsAddressEndsIn
  Test: PageSaveTests.aFileIsSavedAsItselfWithItsTypesEnding
  Test: PageSaveTests.aFileInTheViewerIsSavedAsItself
- A save over an existing file that fails → the old file is left as it was.
  Test: PageSaveTests.aCopyReplacesAFileOnlyOnceItIsWhole
- ⌘O → pick a file; it opens in a new tab. Every kind of file a tab can show can be picked: JSON, CSV, code, Word, Excel and PowerPoint files too.
  Test: FileViewerTests.openFileOffersEveryKindATabShows
- ⌥⌘I (or F12) → Web Inspector opens, or closes if open, in Zigzag Mini too.
  Test: DeveloperToolsTests.developerMenuHasChromesKeys
- ⇧⌘2 → Capture dims the page; ⇧⌘2 again or Esc leaves it, and so does going to another tab.
  Test: MenuShortcutsTests.shiftCommandTwoOpensCaptureAndEscLeaves
- In Capture, the page rewriting its own address (a forum counting posts as you scroll) → Capture stays; the tab going to another page ends it.
  Test: PageCaptureOnPageTests.capturingStaysAsThePageRewritesItsAddress
- In Capture, a drag → an area kept inside the page, moved and resized by its grips, turning over past an edge.
  Test: PageCaptureGeometryTests.gripsResizeAndTurnOver
- In Capture's Element mode, a click → the element whole: as shown, scrolled into view and back, or drawn in one piece when it's taller than the window.
  Test: PageCaptureGeometryTests.anElementIsTakenWholeEvenOffScreen
- The page pinched in → Element lights what's under the pointer, and its picture is that element, whole.
  Test: PageCaptureOnPageTests.elementIsRightOnAPinchedPage
- In Capture, Full Page → the whole page, taken from its top with the page scrolled at once, also where a site scrolls smoothly; then it's back where you were.
  Test: PageCaptureOnPageTests.fullPageScrollsAtOnceOnASmoothPage
- A long page or element in Capture → the picture goes on to its end, up to 40 screenfuls, drawn smaller when it's too tall to take at full size.
  Test: PageCaptureGeometryTests.aLongPictureIsDrawnToItsEnd
  Test: PageCaptureOnPageTests.elementIsRightOnAPinchedPage
- While Full Page scrolls the page, a still of what you were looking at covers it, until the page is back there.
  Test: PageCaptureOnPageTests.fullPageUncoversThePageWhereYouWere
- Canceling the save sheet, or putting the share menu away → the capture's card stays its full time again.
  Test: PanelMotionShots.captureCardStaysAfterTheSaveSheetIsCanceled
- Capture… in the command bar → offered on a page that can be captured, found by "capture" or "screenshot".
  Test: CommandActionTests.captureIsOfferedWhereThePageCanBeTaken

## Custom shortcuts
- Give an item keys in Settings › Shortcuts that another item had → yours win, and the other item has no shortcut.
  Test: MenuShortcutsTests.keysWithShiftAndASignAreTakenFromTheItemThatHasThem
- An item's row says which one its keys were taken from → until the next change to a shortcut, on whichever row.
  Test: MenuShortcutsTests.whereKeysWereTakenFromIsSaidUntilTheNextChange
- Give an item ⇧ with a number or a sign → it has the key as the menu bar writes it (⇧⌘2, though ⇧2 types @). An item with the same keys loses them however it writes them (Show Spelling and Grammar's ⌘: is ⇧⌘; on a U.S. keyboard), and a shortcut saved as typed (⇧⌘@) keeps working. Zoom In keeps ⌘+, which a keypad types.
  Test: MenuShortcutsTests.aSignWithShiftIsGivenAsTheMenuBarWritesIt
  Test: MenuShortcutsTests.aSignTheMenuBarWritesWithoutShiftIsTakenToo
  Test: MenuShortcutsTests.aShortcutSavedAsASignStillWorks
  Test: MenuShortcutsTests.theSpaceListStepsOnItsOwnKeysWithShiftAndANumber
- Give an item keys an extension's command runs on → the command keeps them and is named. On a U.S. keyboard that's ⇧⌘, but not ⇧⌘2, which a command never gets there.
  Test: ExtensionShortcutsTests.onlyKeysAnExtensionRunsOnAreKeptFromAnItem
- Give an extension's command keys an item has → it isn't taken, however the item writes them, and the row names the item.
  Test: ExtensionShortcutsTests.keysWithShiftAndANumberAreRefusedHoweverTheyreWritten
- Give an extension's command keys extensions can't have (⌘⌫, or a sign that isn't a comma or a period, ⇧2's @ too) → the row says so, and the command keeps what it had.
  Test: ExtensionShortcutsTests.anExtensionsRowTakesOnlyKeysItsCommandCanHave
- Give an item or an extension's command ⌃Tab, with other modifiers too → it isn't taken, as the tab switcher always gets it, and the row says what ⌃Tab does now.
  Test: TabNavigationTests.controlTabCantBeGivenToACommand
- Record keys that can't be had, or with no ⌘, ⌥ or ⌃ → the row says why, and still does once you let go, until you press another modifier.
  Test: MenuShortcutsTests.theReasonKeysArentTakenStaysOnceTheyreLetGo
- Give an item ⌘⌫ → it runs, and the menu bar and Settings both show ⌘⌫.
  Test: MenuShortcutsTests.commandDeleteRunsTheItemItsGivenTo
- Update to a version that ships an item on keys you gave to something else → that item comes in without them.
  Test: DeveloperToolTests.shippedKeysYouGaveAwayStayYours
- Press a ⌘ key a page also uses (⌘S, ⌘[) → the page gets it first, and the menu only if the page doesn't take it.
  Test: PageShortcutsTests.everythingElseIsThePagesFirst
- Press a tab, window or address key on a page (⌘T, ⌘W, ⇧⌘T), on any keyboard layout → it always goes to the browser.
  Test: PageShortcutsTests.theBrowsersOwnKeysStayItsOwn
  Test: PageShortcutsTests.theBrowsersOwnKeysStayItsOwnOnAnyLayout
  Test: PageShortcutsTests.showAllTabsStaysTheBrowsers
- Press ⌥⌘← or ⌥⌘→ on a page that uses those keys → the space still switches.
  Test: PageShortcutsTests.theSpaceKeysStayTheBrowsers
- Close Tabs Below in Settings › Shortcuts → listed, though it has no menu bar line or keys, and takes keys of yours.
  Test: SettingsSearchTests.closeTabsBelowCanHaveAShortcut
- Settings › Shortcuts → a box for each menu, headed by its name and how many shortcuts it has, folded when more than three menus are listed.
  Test: SettingsLazyBuildTests.shortcutsAreABoxForEachMenu
- Find a setting with a shortcut's name → its menu's box opens to it.
  Test: SettingsLazyBuildTests.findASettingOpensTheMenuAShortcutIsIn

## Forms and questions
- ⌘C, ⌘V, ⌘X, ⌘A or ⌘Z in a form's field → they edit the text, on a keyboard without Latin letters too (Russian, Greek, Hebrew).
  Test: FormSheetTests.typingAndEditingReachTheField
  Test: FormSheetTests.editingKeysWorkOnALayoutWithoutLatinLetters
- ⌘ with an arrow, with ⇧ too, or ⌘Delete in a form's field → moves the cursor, selects or clears to the line's start, as in any field.
  Test: FormSheetTests.commandArrowsMoveTheCursorInAField
- Tab in a form's field, one that shares its row too (a page size's width and height) → the next field.
  Test: FormSheetTests.tabLeavesANestedFieldBeingTypedIn
- With Full Keyboard Access, Tab in a form → goes round its fields, its controls and all its buttons, Edit Site's Delete and Reset to Default too.
  Test: FormSheetTests.tabReachesEveryButton
- With Full Keyboard Access, Tab onto a sliding switch (Settings › Network's Proxy, Reader's typeface) → a ring round it; ← and → choose the segment beside it and stop at the ends. One that's off or hidden is passed by.
  Test: FormSheetTests.tabReachesASlidingSwitch
  Test: FormSheetTests.aFormScrollsToASwitchsWholeRing
  Test: SlidingSwitchTests.theArrowsChooseTheSegmentBesideIt
- With Full Keyboard Access, Return on a button Tab reached in a form → presses it, but never one that deletes: that takes Space or a click. In a field or on a switch, Return confirms the form.
  Test: FormSheetTests.returnPressesTheFocusedButton
  Test: FormSheetTests.returnNeverPressesAFocusedDelete
  Test: FormSheetTests.returnOnASwitchConfirms
- With Full Keyboard Access, Return on an answer Tab reached in a site's question, Save password? or a page's own dialog → gives that one, so Return on Don't Allow, Never or Cancel says no. With no answer reached, Return gives the main one.
  Test: PermissionPromptTests.returnPressesTheFocusedAnswer
  Test: DialogPasswordFixesTests.returnPressesTheSavePromptsFocusedButton
  Test: DialogPasswordFixesTests.returnPressesThePageDialogsFocusedButton
- Typing (with Option too), the arrows or Delete with a page's own dialog up (an alert, a sign-in, Leave this page?) and the keyboard on the page or on one of the dialog's buttons → nothing reaches the page underneath. Space presses the button the keyboard is on, and does nothing on the page. Shortcuts and F12 work as ever.
  Test: DialogPasswordFixesTests.typingStaysOutOfThePageUnderADialog
- Tab with a page's own dialog up → goes round the dialog's fields and, with Full Keyboard Access, its checkbox and buttons, never out to the page.
  Test: DialogPasswordFixesTests.tabGoesRoundAPageDialog
- A page's own message of more than 12 lines (an alert, a confirm), or too tall for its pane → it scrolls to its end, and the buttons stay in view. A shorter one shows whole.
  Test: DialogPasswordFixesTests.aLongPageMessageScrolls
  Test: DialogFitTests.aPageDialogInAShortPane
- A menu open with a site's question, Save password? or a page's own dialog up, the question's own dropdown too → Return, Esc and the arrows are the menu's.
  Test: PermissionPromptTests.anOpenMenuKeepsItsKeys
- VoiceOver on a field, a menu or a switch in a form → its label, or for a field with none its placeholder; a menu's choice is its value.
  Test: AccessibilityTests.aFormsControlsTakeTheirLabels
  Test: AccessibilityTests.theSheetsFieldsAreNamed
- A form or a question over Settings, and the keyboard in the new tab bar, the sidebar or the page beside it → keys go there; back in Settings, or after a click on the sheet or around it, they're the sheet's.
  Test: MenuShortcutsTests.sheetsOverSettingsLeaveTheNewTabBarItsKeys
  Test: MenuShortcutsTests.aClickOnASheetOverSettingsBringsTheKeyboardBack
- A form or a question over Settings, and the keyboard nowhere (after a rename in the sidebar) → the keys are the sheet's.
  Test: MenuShortcutsTests.sheetsOverSettingsHaveTheKeysAfterARename
  Test: MenuShortcutsTests.aFormOverSettingsHasTheKeysOnceANameIsTyped
- Zigzag asking before it quits, over a form, the sheet that adds an extension, Capture, Downloads, Site Controls, the Zigzag Minis list, Reader, an enlarged pane or a page that fills the window → Return and Esc answer the question; what's under it stays as it was.
  Test: QuitDownloadsTests.theQuitSheetTakesEscBeforeAPageThatFillsTheWindow
  Test: QuitDownloadsTests.theQuitSheetHasTheKeysOverOtherSheets
  Test: QuitDownloadsTests.theQuitSheetTakesEscBeforeThePanelUnderIt
  Test: MenuShortcutsTests.aQuestionOverCaptureHasTheKeys
- The command bar open over a capture's card or the sheet that adds an extension → Esc closes the bar and they stay.
  Test: QuitDownloadsTests.theCommandBarTakesEscBeforeACapturesCard
- Quit's shortcut with a form or a question up, whichever keys it has and on a keyboard without Latin letters too → quits as anywhere else; again while Zigzag asks before quitting → yes.
  Test: MenuShortcutsTests.theQuitKeyOnALayoutWithoutLatinLetters
  Test: DialogPasswordFixesTests.theQuitKeyGetsPastTheSheetOnALayoutWithoutLatinLetters
  Test: QuitDownloadsTests.theQuitKeyAgainQuits
  Test: QuitDownloadsTests.aChangedQuitKeyAgainQuits
- With VoiceOver on, a site's question, Save password?, a page's own dialog, a confirmation or a form comes up → its words are read once, the lines under a question (the files an AI app would upload) too, and not again when its tab comes back. A download rule's script is read as it starts and as it ends.
  Test: DialogPasswordFixesTests.voiceOverReadsASheetOnce
  Test: DialogPasswordFixesTests.voiceOverReadsAQuestionOverThePageOnce

## Menus
- Settings or the getting-started guide naming a shortcut (New Tab, Next Tab and Previous Tab, Zigzag Mini's Open in) → the keys it has now; changed in Settings › Shortcuts, the words follow; without keys, the words leave them out.
  Test: SettingsLayoutTests.shortcutsInCopyFollowTheirKeys
- File and View → their everyday items at the top; going through and arranging tabs, spaces, split view and the developer tools each in a submenu of View: Tabs, Spaces, Split View and Developer.
  Test: MenuShortcutsTests.fileAndViewKeepTheirCoreAndGroupTheRest
- An item's keys, in a submenu or not → do what the item does, as from the top of a menu.
  Test: MenuShortcutsTests.everyShortcutIsReachableFromTheMenuBar
- A shortcut in a submenu → listed in Settings › Shortcuts under its menu, named with its submenu, like Tabs › Nest Tab.
  Test: SettingsLazyBuildTests.aShortcutInASubmenuIsListedWithItsPath
- An item in a sidebar menu, the + or the sidebar's empty space that the menu bar also has → it shows the menu bar's keys, as Settings › Shortcuts has them now.
  Test: SidebarRowMenuTests.everySidebarMenuShowsTheMenuBarsKeysForTheSameAction
- The menu bar as Zigzag ships it, the developer tools' items included → no two items share keys.
  Test: MenuShortcutsTests.noTwoMenuBarItemsShareKeys
- A command in the command bar that the menu bar also has → it has the menu bar item's name.
  Test: MenuShortcutsTests.theCommandBarsCommandsAreNamedAsInTheMenuBar
