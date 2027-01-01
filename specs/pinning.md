# Pinning

## One item, different places
- Tabs, pinned pages, pins in folders, favorites, pinned tiles and folded tiles are one item in different places: every action, menu, drag and split works the same in each; only how they're drawn differs. Its menu is built once, from what the item can do.
  Test: ItemConsistencyTests.everyActionComesOutTheSame
- A new place an item can be kept → it's in that contract before it builds.
  Test: ItemConsistencyTests.everyPlaceHasASitting
- An item's menu, wherever it's kept → lists exactly what the item can do there and nothing else, each named for the place, in one order: its split and its sound, the page, where it's kept, where it's shown, its name and icon, closing.
  Test: ItemConsistencyTests.everyActionComesOutTheSame
- Move to Space in a tab's menu and a pinned page's → the same item at the end of where it's kept. A favorite has none: it belongs to every space of its profile, the one difference between places.
  Test: ItemConsistencyTests.everyActionComesOutTheSame
- Move to Space in a group of tabs' menu, and in a folder's when it's picked with other rows → that same item: one name, one symbol, the spaces but the one it's in.
  Test: ItemConsistencyTests.moveToSpaceIsOneItemInEveryMenu
- Move to Space from any of those menus → a toast says where it went, with Undo; dropped on a space's dot, it says nothing.
  Test: TabCloseSelectionTests.movingAPinnedPageOrAGroupFromItsMenuSaysWhere
- Move to Space on the pinned page you're on → you stay in this space, on the tab that was beside it, else the page you were on before, as when it closes; ⌘Z brings it back in front.
  Test: TabCloseSelectionTests.movingThePinnedPageYouAreOnToAnotherSpaceGoesOnAsClosingItDoes
  Test: SharedTabsTests.aPinnedPageMovedToAnotherSpaceLeavesTheTabBesideIt
- Touch and hold an item, a row or a tile, folded or not → the menu beside the finger is the menu of the page held; moving away puts it away and picks the item up, as a row's does.
  Test: ItemConsistencyTests.everyActionComesOutTheSame
- Remove from Favorites, or a pinned page removed, with its pages open → ⌘Z puts it back with those pages open again, at the page each was on; ⇧⌘Z takes it out again.
  Test: ItemConsistencyTests.everyActionComesOutTheSame
- Dragging an item to a place and its menu's item for that place → one move: a row let go among the tabs, the pinned pages, in a folder, on a space, on the favorites or the pinned tiles, and a tile let go in either grid or over the list, land with every page, in order, where they're let go, in one ⌘Z. Several rows let go on a grid are one ⌘Z too.
  Test: ItemConsistencyTests.everyActionComesOutTheSame
- A loaded page moved, dropped on a middle or pulled out of its split into a space on another profile, by a menu, a drag or a key → a sheet asks first, as Move to Space does, since the page reloads there; Cancel leaves everything as it was, and one answer covers the whole change. A page kept there goes there in every window, so one loaded only in another window asks too. A favorite made a tab leaves other windows' pages where they are, so those don't count.
  Test: ItemConsistencyTests.aPageFromAnotherProfileAsksBeforeItComesOver
  Test: ItemConsistencyTests.aPinnedPageLoadedOnlyInAnotherWindowAsksFirst
  Test: ItemConsistencyTests.aFavoriteLoadedOnlyInAnotherWindowAsksWhereItStaysKept
- While that sheet is up the page closes, goes to another window, or the space is deleted → Move and Reload moves only what's still there; a closed tab never comes back as a row. The toast counts what went, and none comes up when nothing did.
  Test: ItemConsistencyTests.nothingGoneWhileTheSheetAskedIsMoved
- A pinned page or favorite dragged to another window's list, by its row or its tile → it lands where it's let go and its open page goes along, still loaded. With that window on another profile, the sheet comes up there first, and Cancel leaves the page open in the window it came from.
  Test: FolderRowClickTests.aPinnedPageDraggedDownFromElsewhereLandsOnTheLine
  Test: ItemConsistencyTests.aKeptPageCarriedToAnotherWindowAsksFirstOnAnotherProfile
- The same with the page open in both windows → the one you dragged closes and the one there stays. With changes it may lose it asks “Leave this page?” first, and Stay leaves everything where it was.
  Test: LeavePageTests.aPinDraggedToAWindowThatHasItOpenAsks
- A pinned row let go on another window's favorites or pinned tiles → it becomes a tile there, or joins the tile whose middle it's on. With that window on another profile and its page loaded, the sheet comes up there first, and Cancel leaves the page as it was.
  Test: ItemConsistencyTests.aKeptPageCarriedToAnotherWindowAsksFirstOnAnotherProfile
- Duplicate Tab on a pinned page → the copy is a tab where a new tab opens.
  Test: TabNavigationTests.aDuplicateOfAPinnedPageOpensWhereANewTabDoes
- A pinned page's or favorite's menu while its page is loaded → Reload Page and Duplicate Tab lead the page's items, as in a tab's.
  Test: SidebarRowMenuTests.aPinnedPageOnItsAddressOffersNoWayBack
- A tab's menu → Move Tab to New Window and Open in Zigzag Mini under Open in Split View; a private window's has neither.
  Test: SidebarRowMenuTests.aTabsMenuIsGroupedWithCloseLast
  Test: SidebarRowMenuTests.aPrivateWindowsTabKeepsOutOfSavesAndWindows
- The command bar on a split → Pin Split View, or Unpin Split View once it's pinned, as the menu bar and the menu say.
  Test: CommandActionTests.savingFollowsWhatThePageIs
  Test: ItemConsistencyTests.everyActionComesOutTheSame

## Pinning a page
- ⌘D, the star at the end of the address, or Pin Tab in a tab's menu → the page goes to the end of the space's Pinned pages, in no folder, with no question.
  Test: SavePathTests.aQuickSaveFromEachPathLandsAtTheEndOfPinned
- Star in the address on On hover → the star waits for the pointer (specs/address-bar.md); on a pinned page it always shows.
  Test: AddressOptionsTests.theStarComesWithThePointerAndStaysForAPinnedPage
- ⌘D or the star on a page that's pinned → it's unpinned; the star shows which at once.
  Test: SavePathTests.theQuickSaveTogglesAndTheStarFollows
- Pin or unpin from a tab's menu, by a drag or with ⌘Z → the star shows it at once too.
  Test: SavePathTests.theStarFollowsAPinMadeFromTheRow
- Pin a page that's already pinned → it's filed where asked, never a second copy.
  Test: SavePathTests.savingAgainNeverMakesASecondCopy
- Pin Link in a link's right-click menu → the link is pinned at the end of Pinned without being opened, named after its text.
  Test: SavePathTests.aQuickSaveFromEachPathLandsAtTheEndOfPinned
  Test: PinLinkTests.pinLinkIsNeverStoppedAsAPopUp
  Test: PinLinkTests.aLinkIsNamedAfterItsText
  Test: PinLinkTests.aLinkOfBlocksIsNamedAsItReads
  Test: PinLinkTests.aTitleBesideItsPictureNamesTheLink
- Pin Link on a link that's already pinned → its pin keeps its name; with ⇧, it takes the one in the sheet.
  Test: SavePathTests.aLinkPinnedAgainKeepsItsPinsName
- Pin Link on a link that differs from a pin only after the # (another view of a web app) → a pin of its own.
  Test: SavePathTests.aLinkToAnotherViewMakesItsOwnPin
- ⌘D or Pin Group on a tab in a group → the whole group is pinned as one folder named after it; one ⌘Z brings the group back.
  Test: PinnedGroupTests.commandDSavesTheWholeGroupAndUndoes
- Pin and Close Group on a tab group → keep the pages in a pinned folder, including their order and splits, and close them. Stay on any page leaves the whole group untouched. Undo brings it back with the same selection.
  Test: SidebarRowMenuTests.groupsAreOneItemOrOneSubmenu
  Test: SidebarRowMenuTests.pinAndCloseGroupAndUnpinGroupEachUndoInOneStep
  Test: LeavePageTests.everyWayToCloseSeveralAsksAndStayKeepsThemAll
- Undo after choosing Leave on a group member → reopen the page without a second Leave prompt. Reloading it by hand still asks.
  Test: LeavePageTests.undoingPinAndCloseGroupAfterLeaveRestoresTheDraftPage
- Unpin Group on a single pinned group folder → bring the group back into Tabs. Keep its current page selected or show its first page. Neither command appears in private windows.
  Test: SidebarRowMenuTests.aSavedGroupReopensFromTheLibraryAlone
  Test: SidebarRowMenuTests.unpinGroupKeepsTheSelectedPage
  Test: SidebarRowMenuTests.onlyASinglePinnedGroupOffersUnpinGroup
  Test: SidebarRowMenuTests.privateWindowsLeavePinnedGroupsAlone
- Undo Unpin Group or redo Pin and Close Group → ask before closing pages with unsaved changes. Stay keeps the group and the same Undo or Redo available. A delayed answer never undoes another change.
  Test: LeavePageTests.undoingUnpinGroupAsksBeforeClosingAPageItOpened
  Test: LeavePageTests.redoingPinAndCloseGroupKeepsRedoWhenAPageStays
  Test: FolderBulkTests.anAnswerToAnEarlierUndoNeverUndoesANewerStep
- Pin Split View on a page of a split → both pages are pinned and stay a split.
  Test: SavePathTests.aSplitViewMovesAsOne
- Pin Tab or Pin Split View from a tab's menu, or ⌘D → the Edit menu says Undo Pin Tab; after Unpin Tab, Undo Unpin Tab.
  Test: SavePathTests.pinningFromTheMenuIsNamedPinTabInTheEditMenu
- Pin Tab or Pin Tab to Folder… in the menu bar on Settings or History → on, as on any page, and the star is there.
  Test: SavePathTests.theMenuBarsPinFollowsTheStarsRule
- Settings, History, a blank page or any other tab → pins and adds to Favorites like every tab: by the star, a menu, a drag, onto a pinned page's middle, into a folder or from the command bar.
  Test: SavePathTests.zigzagsOwnViewsPinByEveryRoute
- A pinned or favorite Settings, History or blank page → opens as itself after Zigzag reopens.
  Test: SavePathTests.pinnedZigzagPagesComeBackAfterARelaunch
- A pinned page or favorite moved to the tabs → pins or adds to Favorites again, whatever it shows.
  Test: SavePathTests.aPinnedOrFavoritePageGoesOutToTheTabsAndBackIn
- A new tab's empty page pinned or added to Favorites → kept as New Tab; opening it, by its row or tile, ⌘1–⌘9 or the command bar, is New Tab exactly as ⌘T: the new tab bar opens over the page you're on, which stays in front, and nothing loads. Unpinned, it's an empty tab again.
  Test: SavePathTests.anEmptyTabPinsAndOpensAsAnEmptyTab
  Test: ItemConsistencyTests.everyActionComesOutTheSame
- A pinned new tab that went to a page, on Back to Pinned Page → that page closes and it's an empty tab again, in its split too. Open All in Tabs on its folder, and New Split View on it, open an empty tab for it, never a blank page.
  Test: SavePathTests.aPinnedNewTabNeverLoadsABlankPage

## Asking where
- ⇧ on the star, on a menu's Pin, on Pin Link, or ⇧⌘D → a sheet asks for the folder and the name.
  Test: SavePathTests.shiftOnEveryPathAsksWhere
- A key you gave Pin Tab in Settings that holds ⇧ → pins and unpins like ⌘D, never asks.
  Test: SavePathTests.pinTabsOwnKeysNeverAsk
- The sheet → offers Top of Pinned, the folders of the space you're in (never another space's) and New Folder…, opening on the last folder you used there.
  Test: SavePathTests.thePickerOffersOnlyThisSpacesFolders
- A plain ⌘D or the star after the sheet → the sheet still opens on the folder you last chose in it, each space on its own.
  Test: SavePathTests.aQuickPinLeavesThePickersFolderAlone
- The sheet's title → Pin Page, Pin Split View or Pin Group; a page or split also gets an Add to Favorites switch, a group doesn't.
  Test: SavePathTests.thePickerNamesWhatItPins
- Add to Favorites on, then off again → the folder menu is back as it was; the new folder's field shows only if you had chosen New Folder….
  Test: SavePathTests.favoritesOnAndOffPutsTheFoldersBack

## The Pinned toast
- After a pin → a Pinned toast whose menu lists Add to Favorites, Top of Pinned and the space's folders, ticked where the pin is, then New Folder… and Unpin Tab.
  Test: SavePathTests.thePlaceMenuTicksWhereThePageIs
- A move from that menu → it moves that pin in the space it was made in, even after you switch spaces; each move is one ⌘Z.
  Test: SavePathTests.theToastMovesItsOwnPinInItsOwnSpaceUndoably
- A pinned group moved from the toast or the sheet → its whole folder moves; it's never offered its own folder or Favorites.
  Test: SavePathTests.aPinnedGroupMovesAsItsFolder

## Folders
- New Folder in a space's menu, Add to New Folder on a pinned page, or New Folder Inside on a folder → a folder named New Folder, ready to rename.
  Test: EverydayFlowsTests.aFolderIsMadeOpenedShutAndTakesADraggedTab
- Open All in Tabs on a folder → every page in it and its subfolders opens as new tabs in list order, the first shown; past 10 it asks first; ⌘Z closes them.
  Test: FolderBulkTests.openAllOpensThePagesAsNewTabsInOrderAndUndoes
- Expand All / Collapse All on a folder → it and every folder inside it; each is offered only when it would change something.
  Test: ArcFolderTests.expandAndCollapseAllReachEveryLevel
- Collapse All Folders / Expand All Folders in a space's menu → all of that space's folders at once.
  Test: FolderBulkTests.aSpacesFoldersFoldAtOnceWithTheMenuOfferingOnlyWhatChanges
- Delete Folder on a pinned folder → the folder, its pages and every folder inside it go at any depth, in one ⌘Z. Undo puts the folder back in its place, open or shut as it was, with its contents. A live folder's page stays in its feed.
  Test: SidebarDeleteKeyTests.commandDeleteDeletesAPickedFolder
- Unload on a picked tile, row, favorite or live folder page → every open page unloads and every card stays; a live folder's page stays in its feed. A pinned split or group unloads every page, from its menu and a tile's ×. The menu says Unload Page or Unload n Pages.
  Test: SidebarDeleteKeyTests.aPinnedSplitTilesXUnloadsBothPagesAndKeepsThePin
  Test: SidebarRowMenuTests.commandWOnAPickedFolderUnloadsItsOpenPages
- Sort Alphabetically in a space's menu → at every level its folders by name, then its pages by title (one with no title by its site), as Finder orders names (2 before 10); a pinned split or group stays whole and sorts by its first page, and a live folder's pages keep the feed's order. One ⌘Z puts the space back; a space already in order adds no step.
  Test: PinnedSortTests.topLevelFoldersSortByName
  Test: PinnedSortTests.pagesInsideAFolderSortAfterItsChildFolders
  Test: PinnedSortTests.r2ComesBeforeR10
  Test: PinnedSortTests.aPageWithNoTitleSortsByItsSite
  Test: PinnedSortTests.aPinnedSplitStaysOneUnitAndSortsByItsFirstPage
  Test: PinnedSortTests.aPinnedGroupOfFourStaysWholeInItsFolder
  Test: PinnedSortTests.aLiveFoldersPagesKeepTheFeedsOrder
  Test: PinnedSortUndoTests.oneUndoPutsTheWholeSpaceBack
  Test: PinnedSortUndoTests.aSpaceAlreadyInOrderAddsNoUndoStep
- A shut folder → it still shows the page you're on and its pages opened since it was shut that are still open, never the ones open when you shut it.
  Test: ShutFolderRowsTests.thePageYouAreOnStillShows
  Test: ShutFolderRowsTests.aPageOpenedSinceItWasShutShows
  Test: ShutFolderRowsTests.shuttingHidesThePagesOpenThen
- ⌘Z after a folder was opened or shut → it takes back the step before that, and the folder stays open or shut as it is now; opening and shutting are no steps of their own. A folder the step itself opened shuts again.
  Test: SidebarRowMenuTests.aStepStillUndoesAfterAFolderOpensOrShuts
  Test: SidebarRowMenuTests.aStepStillUndoesAfterAPageInAShutFolderOpens
  Test: SidebarRowMenuTests.aFolderAMoveOpenedShutsAgainWithUndo
- ⌘W or the × on a page shown under a shut folder, the pointer on the sidebar → its row stays there, unloaded, until the pointer leaves the sidebar; it goes sooner if you switch to another space or open or shut that folder again (Expand All and Collapse All too). With the pointer away, it goes at once.
  Test: ShutFolderClosedPinTests.aClosedPageStaysUnderItsShutFolderUntilYouLeaveTheSpace
  Test: ShutFolderClosedPinTests.aClosedPageGoesOnceThePointerLeaves
  Test: ShutFolderClosedPinTests.aClosedPageGoesWhenItsFolderIsOpenedAndShutAgain
  Test: ShutFolderClosedPinTests.anotherFolderOpenedOrShutKeepsTheClosedPage
  Test: EverydayFlowsTests.aClosedPinnedTabStaysWhereItShows
- Rest the pointer on a shut folder for a moment → a panel beside it lists the folder's pages in its order, each with its icon and name, each page of a pinned split on a line of its own, the pages of a folder inside it set in under that folder's name; a folder with nothing in it shows none. Never while something is dragged, a menu is open, a mouse button is down, or after the click that shut it until the pointer leaves the row (#671). With a panel open, the pointer onto another shut folder → that folder's panel at once; crossing it on the way to the open panel, as a menu's item on the way to its submenu, only once it rests there. Never while the lists slide between spaces; an open one goes when its row moves (scrolled, slid, resized). In a window too narrow for it beside the sidebar it stays inside the window.
  Test: FolderPeekTests.restingOnAShutFolderListsItsPages
  Test: FolderPeekTests.aPinnedSplitListsEveryPage
  Test: FolderPeekTests.aFolderInsideKeepsItsPlaceBelowPinnedSplits
  Test: FolderPeekTests.anOpenOrEmptyFolderShowsNoPanel
  Test: FolderPeekTests.neverDuringADragAMenuOrAfterTheClickThatShutIt
  Test: FolderPeekTests.movingToAnotherShutFolderShowsItsPanel
  Test: FolderPeekTests.crossingAnotherFolderOnTheWayToThePanelKeepsThePanel
  Test: FolderPeekTests.neverWhileTheListsSlideAndItGoesWhenItsRowMoves
  Test: FolderPeekTests.aNarrowWindowKeepsThePanelInside
- Click a page in that panel → it opens as its row would, the panel goes and the folder stays shut. The pointer off both the folder and the panel → the panel goes.
  Test: FolderPeekTests.pickingAPageOpensItAndLeavesTheFolderShut
  Test: FolderPeekTests.thePanelGoesOnceThePointerLeaves
- A folder with more than 8 pages → the panel has a filter at the top, which takes the keyboard once the pointer is on the panel, unless a page or text being typed has it (then a click on the filter takes it): typing leaves the pages with every word in their name or address, ↑ and ↓ move, Return opens the lit page, Esc closes the panel. As you type or move by key, a row that comes under a pointer at rest isn't lit until the pointer moves, and the lit one stays lit as it scrolls out from under it.
  Test: FolderPeekTests.aBigFolderHasAFilterThatNarrowsByNameAndAddress
  Test: FolderPeekTests.arrowsAndReturnPickAndEscCloses
  Test: FolderPeekTests.aRestingPointerLeavesTheLitPageToTheKeys
  Test: FolderPeekTests.aLargeFolderLeavesTheLitPageToTheKeysUnderARestingPointer
  Test: FolderPeekTests.textBeingTypedKeepsTheKeyboard
  Test: FolderPeekTests.aPageWithTheKeyboardKeepsItUntilTheFilterIsClicked
- A shut folder with more pages than fit in its panel → only the lines in view have views and ask for missing icons; scrolling or filtering brings in the lines and icons it shows, an icon that arrives fills its row at once, and a folder with hundreds of pages opens promptly. VoiceOver still reads every page. Closing the panel or changing the filter drops icon requests still waiting.
  Test: FolderPeekTests.folderPreviewLoadsOnlyVisibleRows
  Test: FolderPeekTests.changingFilterBeforeDelayCancelsPreviousPrefetch
  Test: FolderPeekTests.stoppingPrefetchCancelsPendingAndLaterLayouts
  Test: FolderPeekTests.aHugeFolderBuildsOnlyVisibleLines
  Test: FolderPeekTests.aLargeFolderKeepsHighlightAndFilterInStep
  Test: FolderPeekTests.voiceOverKeepsEveryLargeFolderLine
  Test: FolderPeekTests.previewRowShowsItsIconWhenFetchArrives
  Test: FolderPeekTests.previewRowsReleaseFaviconObserversWhenFilteredOut
- Rest the pointer across several shut folders in a library with thousands of pinned pages → each folder's panel lists its pages in the sidebar's order, nested folders and splits whole, and the space's rows are prepared once per change to the library rather than once per hover, so crossing folders stays responsive.
  Test: FolderPeekTests.preparedEntriesKeepNestedFoldersAndSplitsInOrder
  Test: FolderPeekTests.aBigFolderPreviewKeepsSidebarOrderAcrossNestedRowsAndSplits

## Nesting
- Nothing pinned yet, or only as tiles, and a tab or a tile carried above New Tab → the line shows under the space's name, where the first row would be, and it's pinned there.
  Test: DragTargetTests.theLineShowsWhereTheFirstPinnedRowWouldBe
- Drag a pinned page or folder below a row → the line and the drop take the row's level. Moving the pointer right does not change the level, except at the boundary gap below.
- A folder row's top strip is the gap above the folder. Its bottom strip is the top inside it, above its first child, at any sideways position. The gap after the folder's whole block is aimed at below its last row.
  Test: PinnedDropTests.aFolderRowsBottomStripIsTheTopInsideIt
- Just under an open folder's row, over its first child → the row's level, inside the folder as its first child, at any sideways position. Dropping a row at the top inside a folder is an ordinary move.
  Test: PinnedDropTests.overAnOpenFoldersFirstChildIsInsideAtTheRowsLevelWithAPickUpPoint
  Test: PinnedDropTests.overAnOpenFoldersChildrenTakesTheRowsLevelWithoutAPickUpPoint
- Just below the last row inside an open folder → moving the pointer a full step right from where the row was picked up sets the line one level in, so the row becomes that folder's last child. Short of that step it lands after the folder at the level of the row below.
  Test: PinnedDropTests.aPinnedRowBelowAFoldersLastChildPicksAfterTheBlockOrInside
  Test: PinnedDropTests.aPinnedRowBelowAnOpenFolderAtTheEndOfTheListPicksAfterItOrInside
- Drag a pinned page from another window just below an open folder's last page → at the child indent in the destination window it goes in last. At the folder's own indent it lands after the folder.
  Test: CrossWindowNestedSeamTests.anIncomingPinBelowTheLastPageOfAFolderUsesTheTargetIndent
- Every other gap, with or without a pick-up point → the row's level, whatever the pointer's sideways position.
  Test: PinnedDropTests.anOrdinaryGapKeepsTheRowsLevelWhateverThePointerX
  Test: PinnedDropTests.overAnOpenFoldersChildrenTakesTheRowsLevelWithoutAPickUpPoint

## Importing from Arc
- Arc's folders inside folders → the same tree in Pinned, in Arc's order with their names, shut; empty ones stay behind.
  Test: ArcFolderTests.nestedFoldersKeepTheirTreeAndOrder
- A split view pinned in Arc, at the top or in a folder → a pinned split view of the same pages, up to four.
  Test: ArcFolderTests.pinnedSplitViewsStaySplit
- Folders nested deeper than eight levels → their pages go in the eighth folder; none is left out.
  Test: ArcFolderTests.foldersDeeperThanTheLimitKeepTheirPages
- Importing again into a space from an earlier import → its pages still side by side in one folder become Arc's split views again; nothing is added twice.
  Test: ArcFolderTests.importingAgainGainsSplitViews
- Importing again where those pages were moved apart or into another folder → they stay where they are, not split.
  Test: ArcFolderTests.importingAgainLeavesMovedPagesApart
- Importing into a space already here → pinned pages whose addresses differ only after the # (a web app's views) each come in, once.
  Test: DiaImportTests.pinsThatDifferOnlyAfterTheHashAllComeOver

## Importing from Dia
- Spaces and Pinned Tabs and Bookmarks from Dia → each Dia profile's pinned tabs are pinned in the space its bookmarks go in, in Dia's order; its favorites become favorites.
  Test: DiaImportTests.pinnedTabsAndFavoritesComeOver
- A split view pinned in Dia → a pinned split view of the same pages, up to four.
  Test: DiaImportTests.splitTabsStaySplit
- Pinned tabs whose addresses differ only after the # (a web app's views), or a split view of two → each is pinned, the split view too.
  Test: DiaImportTests.pinsThatDifferOnlyAfterTheHashAllComeOver
- Tabs that aren't web pages and parts of Dia's sidebar Zigzag doesn't know → stay behind; the rest still comes over.
  Test: DiaImportTests.unknownPartsStayBehind
- Importing from Dia again → nothing is added twice.
  Test: DiaImportTests.importingAgainAddsNothingTwice

## Favorites
- Add to Favorites on a pinned page → it shows in Favorites in every space of its profile, as the same page, not a copy.
  Test: SavePathTests.inEverySpaceIsATickOnASavedPage
- A favorite moved into a space's Pinned or a folder → it leaves Favorites; a page is never both.
  Test: SavePathTests.aFavoriteFiledInASpaceLeavesFavorites
- A tab's menu in a group with Settings in it → offers Pin Group and Add to Favorites, as the menu bar and the command bar do.
  Test: SidebarRowMenuTests.aTabInAGroupWithSettingsPinsAndAddsToFavorites
- A pinned page's menu and a favorite's → the same items in the same order, for a page alone and for a page of a split or group, each acting on that page; only what names the place differs (Unpin Tab or Move to Tabs, Add to Favorites or Move to Pinned); folders and tiles are Pinned's, and a favorite has no space to move to.
  Test: PageItemTests.aKeptPagesMenuIsTheSameInPinnedAndFavorites
- Rename on any page of a pinned split's or group's row, the first or a later one → the name is typed in that page's own part of the row and goes to that page alone.
  Test: PageItemTests.renameIsTypedInThePagesOwnPartOfTheRow
- Change Icon… on any page of a pinned split's or group's row → the icon grid opens for that page.
  Test: PageItemTests.theCommandBarPutsTheIconGridAndRenameAway
- A pinned split ended, or a page taken out of it, elsewhere while you type a name in its row → the name still goes to the page it was begun on.
  Test: PageItemTests.aNameGoesToThePageItWasBegunOnWhateverBecomesOfTheSplit
- Rename on a pinned page that went to another page → the pin's own name is the one typed over, not the title of the page it's on.
  Test: PageItemTests.renameOnAPinThatWentElsewhereEditsThePinsName
- Move to Pinned on a favorite → it goes to the end of this space's Pinned, a split whole; Add to Favorites takes it back; each one ⌘Z.
  Test: PageItemTests.aKeptPageGoesBetweenPinnedAndFavoritesAndBackFromItsMenu
- Move to Tabs on a favorite → it becomes a tab of the space you're in; Remove from Favorites → it's gone and its page closes.
  No test yet.
- A favorite open here and removed in another window or on another Mac → its page stays, a tab of its space like any other; ⌘W closes it.
  Test: TabCloseSelectionTests.aFavoriteRemovedElsewhereIsATabLikeAnyOther
- A favorite or pinned page removed in another window and put back there with ⌘Z → the page it left here goes back in it, a pinned split whole; one you've moved, nested, grouped or put in a split since stays a tab, also once you take it out again.
  Test: TabCloseSelectionTests.aPinPutBackTakesItsPageBackInTheOtherWindow
  Test: TabCloseSelectionTests.aPinnedSplitPutBackIsWholeInTheOtherWindow
- Hover over a pinned tile in the window sidebar → the same preview as a pinned row. A saved page stays unloaded and the preview goes away when the pointer leaves. (#1112)
  Test: FolderPeekTests.hoveringAPinnedTilePreviewsItsPageWithoutOpeningIt
- A favorite or pinned tile whose icon isn't saved yet → asks for it only while its tile is in view; icons that arrive fill the tile in place, and scrolling to tiles asks for their icons then.
  Test: FolderPeekTests.onlyVisibleFavoriteTilesAskForIcons
  Test: FolderPeekTests.onlyVisiblePinnedTilesAskForIcons
  Test: FolderPeekTests.favoriteGridLoadsIconsOnFirstWindowLayout

## Pinned tabs
- ⌘W on a pinned tab → it unloads and stays pinned.
  Test: EverydayFlowsTests.aClosedPinnedTabStaysWhereItShows
- Double-click the × of a pinned tab or favorite → its page unloads, once: the pinned tab's name isn't opened for typing and the favorite's page doesn't open again.
  Test: EverydayFlowsTests.aDoubleClickOnAPinsCloseButtonOnlyUnloadsIt
  Test: FavoriteGroupTileTests.aDoubleClickOnTheCloseButtonDoesntOpenItAgain
- A link on a pinned page or a favorite, or in an installed app, that redirects to a sign-in on another site → signs in right there; one that redirects anywhere else on another site opens beside it, or in the browser from an app.
  Test: ClickedLinkTests.aRedirectToASignInStaysInAPageThatKeepsItsSite
- That sign-in goes on through other pages of its own site, on any host, or through another sign-in service → still in that tab, until it sends you back.
  Test: NavigationKindTests.aSignInsRedirectsAreItsOwnUntilItSendsYouBack
- A pinned tab, pinned tile or favorite whose page is loaded → its row or tile has the same soft wash, with no edge, wherever the sidebar draws it: plain to see beside a closed one on any space's color or glass, by day and at night, a step stronger under the pointer, and always nearer to a closed one than to the page you're on. Only the page you're on has the selected card. Not loaded, it sits flat with no mark on its icon, in the sidebar, the floating sidebar and the sidebar from the screen edge. Icons and names are at full strength either way.
  Test: PinnedGroupTests.onlyALoadedPinsRowHasTheOpenCard
  Test: FavoriteTileStateTests.aTileHasTheOpenCardOnlyWhileItsPageIsLoaded
  Test: ContrastTokensTests.loadedNeverLooksSelected
  Test: SidebarIconsTests.onlyTheFavoriteYoureOnHasTheCard
- A pinned page's row whose icon isn't saved yet → asks for it only while the row is in view, and scrolling or opening a folder's pages into view asks then; an icon that arrives fills the row at once. A sidebar hidden from view asks for nothing until shown again, including a window opened hidden or Whole Screen.
  Test: FolderPeekTests.openedFolderLoadsOnlyVisibleRows
  Test: FolderPeekTests.showingHiddenSidebarLoadsVisibleFavoritesAndRows
  Test: FolderPeekTests.windowOpenedWithHiddenSidebarLoadsIconsOnlyWhenShown
  Test: FolderPeekTests.wholeScreenHidesSidebarIconPrefetchUntilItLeaves
- A pinned tab that wandered off its address → its menu leads with Back to Pinned Page, Set Current Page as Pinned and Separate from Pinned Tab.
  Test: SidebarRowMenuTests.aPinnedPageThatWanderedOffLeadsWithGoingBackOrKeepingIt
- Rest on it, or on a pinned tab split with a tab that leads → the page preview names each page it shows: the pinned name is only for the pinned page.
  Test: SidebarIconsTests.thePreviewIsNamedForThePageItShows
- Rest on a running tab → its preview shows about how much memory its page uses, also in VoiceOver help. Pages sharing a process split its footprint evenly. A split shows each page’s estimate under its address. No figure when unavailable. Sleeping and restored tabs keep their own notes without waking.
  Test: AsleepMarkTests.aPreviewCountsEachPageOnceAndSamplesOnlyItsOwnProcesses
  Test: SidebarIconsTests.aPreviewOnlyShowsMemoryForTheCurrentPageProcess
- Separate from Pinned Tab, or Separate from Favorite → the page it wandered to becomes a tab of its own and the pinned page or favorite stays, unloaded; one ⌘Z puts the page back in it, and in its split.
  Test: ItemConsistencyTests.everyActionComesOutTheSame
- The × on a pinned tab that wandered off → it says Back to Pinned Page and goes back; a middle-click still unloads.
  Test: EverydayFlowsTests.aPinsRowFollowsItsPageInTheBackground
- A site that sends a pinned page on as it loads (calendar.google.com) → that's its page too: its row never says it wandered.
  Test: EverydayFlowsTests.aPinSentOnAsItLoadsHasntWandered
- Double-click Back to Pinned Page → the page goes back and stays loaded; a click on the × after that unloads it.
  Test: EverydayFlowsTests.aDoubleClickOnBackToPinnedPageOnlyGoesBack
- A pinned tab wanders off its address, or gets back to it, while you're on another tab → its row and its × say so at once.
  Test: EverydayFlowsTests.aPinsRowFollowsItsPageInTheBackground
  Test: EverydayFlowsTests.aPinnedSplitsRowFollowsItsPagesInTheBackground
- Unpin Tab → it goes back among the tabs, at the top; Remove Pinned Page → it goes back among the tabs at the first regular tab's place, with Undo on the toast.
  No test yet.
- Remove Pinned Page on a picked tile or row → every picked pinned page goes back among the tabs in picked order, in one ⌘Z. One keeps Remove Pinned Page. Several say Remove N Pinned Pages. A pinned split counts once and comes back as the same split. A live folder's page stays in its feed.
  Test: SidebarRowMenuTests.removingHalfAPinnedSplitCountsBothPages
- Delete Pinned Page on a pinned tile or row → the card and its open page go, and no tab takes their place. One ⌘Z brings the card and the page back, and ⇧⌘Z deletes them again. Several say Delete N Pinned Pages. A page inside a pinned group folder goes on its own and the folder stays. A live folder's page stays in its feed.
  Test: SidebarDeleteKeyTests.commandDeleteDeletesASinglePickedCard
  Test: SidebarDeleteKeyTests.commandDeleteDeletesEveryPickedCard
  Test: SidebarDeleteKeyTests.plainDeleteChangesNothingForPickedTiles
  Test: SidebarDeleteKeyTests.undoAfterDeletingEveryPinnedTileRestoresEveryCard
- ⌘Z after pinned pages leave (Unpin Tab, Remove Pinned Page, Delete Live Folder) → they come back where they were, every folder and pinned split in the place it had, and ⌘Z again takes back the step before.
  Test: FolderRankTests.pagesPutBackLeaveEveryFolderOnItsRow
  Test: FolderRankTests.aPagePutBackAfterAnotherWasPinnedKeepsItsSideOfAFolder
  Test: FolderRankTests.aLiveFolderPutBackKeepsOtherFoldersOnTheirRow
  Test: SidebarRowMenuTests.theStepBeforeARemovedSplitStillUndoes
- Unpin Group → only the group's own pages become tabs. Subfolders move up one level with their pages and splits still pinned. Moving the whole folder to Tabs brings its subfolders’ pages too, keeping nested groups together.
  Test: SidebarRowMenuTests.unpinningAGroupKeepsItsSubfoldersIntact
- Unpin a page of a pinned group → the whole group comes back as a group of tabs.
  Test: PinnedGroupTests.pinningAGroupOfTabsKeepsItWholeAsOneFolder
- Unpin a pinned page, a pinned folder or a pinned split → each tab that comes back keeps its pin's name through the page load, capitalisation and wording and all; a tab already open keeps its own name.
  Test: PinTitleTests.aPinTurnedIntoATabKeepsItsNameAfterThePageLoads
  Test: PinTitleTests.aPinnedFolderMovedToTabsKeepsEveryPageName
  Test: PinTitleTests.aPinnedSplitKeepsBothPageNames
  Test: PinTitleTests.aPinNameIsNotPutOnATabThatIsAlreadyOpen
  Test: PinTitleTests.anOpenPinKeepsItsNameWhenItBecomesATab
- Use Page Title in a tab carrying a pin's name → the page's own title, and the item goes once the name is gone; renaming the tab to nothing does the same. Undo and redo restore the old and new names on every kind of tab, including an open pin.
  Test: PinTitleTests.usePageTitleClearsTheCarriedPinName
  Test: PinTitleTests.renamingTheTabToNothingBringsThePageTitleBack
  Test: PinTitleTests.undoAndRedoRestoreAnOpenPinsCarriedName
- A pinned group unpinned keeps the names its pages were renamed to, whether its tabs are open or were closed while pinned, and renaming a page inside the group updates the name it takes out.
  Test: PinTitleTests.aPinnedGroupKeepsRenamedTabNamesWhenUnpinned
  Test: PinTitleTests.aPinnedAndClosedGroupKeepsRenamedTabNamesWhenUnpinned
  Test: PinTitleTests.aPinnedGroupUsesItsPagesPinNamesWhenUnpinned
- Undo after an unpin → the pin back with its name; a relaunch and ⇧⌘T keep the carried name.
  Test: PinTitleTests.undoRestoresThePinAndItsName
  Test: PinTitleTests.aRelaunchKeepsTheCarriedPinName
  Test: PinTitleTests.aReopenedTabKeepsTheCarriedPinName
- The pinned section folded with the chevron by the space's name → only the pinned pages that are open and the page you're on show, each under the folders on its way; one asleep or not loaded since Zigzag reopened doesn't.
  Test: PinnedGroupTests.foldedPinsShowOpenPagesUnderTheirFolders
  Test: PinnedGroupTests.aFoldedSectionShowsNoPinThatIsntLoaded
- ⌘W or the × on a pinned page in a folded section, the pointer on the sidebar → its row stays, unloaded, under its folders, until the pointer leaves the sidebar, so nothing moves under it; a click opens it in place. It goes sooner if you switch to another space or fold the section again. With the pointer away, it goes at once.
  Test: PinnedGroupTests.aClosedPinGoesFromAFoldedSectionOnceThePointerLeaves
  Test: PinnedGroupTests.aPinClosedWithThePointerAwayGoesAtOnce
  Test: PinnedGroupTests.aClosedPinStaysInAFoldedSectionUntilYouLeaveTheSpace
  Test: PinnedGroupTests.aClosedPinInAFoldedSectionGoesWhenItsFoldedAgain
  Test: PinnedGroupTests.aClosedPinInAFolderStaysUnderItInAFoldedSection
  Test: EverydayFlowsTests.aClosedPinnedTabStaysWhereItShows

## Private windows
- Pin from a private window, any way in → nothing is pinned; Pin Link isn't in a link's menu there.
  Test: SavePathTests.aPrivateWindowWritesNothing
- A private window's tab menu → no Pin Tab or Add to Favorites.
  Test: SidebarRowMenuTests.aPrivateWindowsTabKeepsOutOfSavesAndWindows
- A pinned page or favorite in a private window → no Add to Favorites, Rename or Change Icon, and File › Add to Favorites is off.
  Test: SidebarRowMenuTests.aPrivateWindowNeitherFavoritesNorRenamesYourPins
- Pinned pages and folders in a private window → no filing, moving or folder edits in their menus, and dragging them changes nothing.
  Test: SidebarRowMenuTests.aPrivateWindowLeavesYourPinsWhereTheyAre
- Settings › Privacy › Show Favorites and pinned tabs in private windows, on at first. Turned off → a private window's sidebar shows no favorites, pinned tabs or folders, its tabs where they'd be in a space with none, and ⌘1–⌘9 count only its own tabs; turned on → they're back in the same window. Normal windows always show them.
  Test: AppearanceSwitchesTests.aPrivateWindowLeavesOutYourPinsAndFavoritesWhenTurnedOff
  Test: SidebarPolishShots.aPrivateWindowWithoutYourPins

## Live folders
- New Live Folder… in the sidebar's +, its empty space, a space's menu or a folder's menu → a sheet for a feed or site address, or a GitHub list and username; the folder is named after the feed unless you name it.
  Test: SidebarMenuTests.plusOffersTabFolderThenSpace
- A site's address instead of its feed's → the feed its page links to is found, used and kept.
  Test: LiveFoldersTests.aSitesAddressFindsItsFeed
- A feed given or linked as http, on a site out on the web → read over https; the address stays as typed. One on this Mac or its network → read over http.
  Test: LiveFoldersTests.aFeedGivenAsHTTPIsReadOverHTTPS
- A live folder → its feed's pages, newest first, at most its count (10, 25 or 50), each new one with a dot.
  Test: LiveFoldersTests.aFetchFillsTheFolderNewestFirstWithDots
- A GitHub live folder → one of five lists for a username: pull requests opened, issues assigned, review requests, or the open issues or pull requests in repositories they own, whoever opened them.
  Test: LiveFeedTests.asksGitHubForTheListsOfAUser
- A live folder in the sidebar → its site's icon (GitHub's for a GitHub list) with a small live chip; the plain folder with the chip until an icon is there.
  Test: LiveFoldersTests.itWearsItsSitesIcon
- Opening one of its pages → it opens in place as a pinned page does, and its dot goes; Mark All as Read takes every dot off. A private window shows no live folders and reads nothing: a folder with one inside lists only its own pages there, and Open All in Tabs opens only those.
  Test: LiveFoldersTests.openingAPageReadsIt
  Test: FolderPeekTests.aPrivateWindowsPanelHasNoLiveFolder
- A feed entry whose only link is a magnet link → it is in the folder, titled by the link's name; opening it goes to a matching link rule or the app for magnet links, with no tab opened.
  Test: LiveFoldersTests.openingAMagnetEntryHandsItOffWithNoTab
- A feed entry with a second title beside its own, as podcasts (itunes:title) and galleries (media:title) have → its own is the one shown.
  Test: LiveFeedTests.anEntrysOwnTitleWinsOverAPrefixedOne
- A live folder's count raised, in its sheet or on another Mac → it fills up to the new count at its next fetch, even when the feed hasn't changed.
  Test: LiveFoldersTests.aRaisedCountFillsTheFolderAtOnce
- A live folder's source changed on another Mac → it's fetched within a minute or so, whatever the old one's schedule was, also when it was changed back meanwhile; changed in its sheet, even during a fetch, at once.
  Test: LiveFoldersTests.aSourceChangedElsewhereStartsOver
  Test: LiveFoldersTests.aSourceChangedAndBackIsFetchedInFull
  Test: LiveFoldersTests.anEditDuringAFetchIsFetchedRightAfter
- A page that leaves the feed and comes back → it isn't new again.
  Test: LiveFoldersTests.newPagesAreUnreadOnceAndStayReadWhenTheyComeBack
- Feeds are fetched every half hour in the background, at most hourly in Low Power Mode, and later and later after failures; each fetch asks only for what changed, or for everything while the folder has no pages.
  Test: LiveFoldersTests.aFolderBackWithoutItsPagesIsFetchedInFull
  Test: LiveFoldersTests.fetchesEveryHalfHourAndBacksOffAfterFailures
- A feed that hasn't changed → nothing in the pins changes, so ⌘Z still undoes what you did last.
  Test: LiveFoldersTests.fetchesAgainOnlyForWhatChanged
- A fetch that fails → no alert; the folder's menu says Couldn’t Refresh with the reason and Try Again.
  Test: SidebarRowMenuTests.aLiveFoldersMenuReadsRefreshesEditsAndDeletes
- A fetch while the Mac is offline, or one that's due then → its menu says so the same way, no failure counts against the feed, and it's fetched as soon as the network is back.
  Test: LiveFoldersTests.whatOfflineHeldUpIsFetchedOnceBackOnline
  Test: LiveFoldersTests.aFolderDueWhileOfflineSaysSo
  Test: LiveFoldersTests.aConnectionLostWithTheMacsOwnIsOffline
- Dragging a page out of a live folder → it's pinned where it's dropped, and the folder keeps its own; nothing can be dropped into one. A tab, or a folder, let go on one in another window goes back to its row.
  Test: LiveFoldersTests.itsPagesAreItsFeedsAlone
- New Live Folder or an edit in its sheet, then ⌘Z → the new folder goes, or what the edit changed of its name, icon, source and count is back, also once its feed has been fetched; whatever else changed since stays. A source put back has its pages fetched again, the ones read still read; ⇧⌘Z does it again.
  Test: SidebarRowMenuTests.aNewLiveFolderIsUndoneOnceItsFeedCame
  Test: SidebarRowMenuTests.anEditedLiveFolderIsUndoneOnceItsFeedCame
  Test: SidebarRowMenuTests.undoingALiveFolderEditKeepsWhatChangedSince
  Test: SidebarRowMenuTests.aLiveFolderChangeIsUndoneExactlyBeforeItsFetch
- Delete Live Folder, or ⌘⌫ on a picked live folder → the folder and its feed pages go; ⌘Z brings them back. Several picked live folders say Delete n Live Folders and go in one ⌘Z. A live folder in a mixed pick says Delete n items and counts once. A live folder's page picked alone is never deleted: it stays in its feed. A private window offers no live folder delete.
  Test: SidebarRowMenuTests.aLiveFoldersMenuReadsRefreshesEditsAndDeletes
  Test: SidebarDeleteKeyTests.commandDeleteDeletesALiveFolderAndItsFeedPages
  Test: SidebarDeleteKeyTests.commandDeleteDeletesSeveralLiveFoldersInOneUndo
- A GitHub list → open pull requests, issues or review requests in public repositories for that username; when GitHub asks to wait, it waits.
  Test: LiveFoldersTests.gitHubListsComeFromItsSearchAndWaitWhenAsked
- A live folder's page's menu → the one any pinned page in a folder has, made from what the page can do: Mark as Read or Mark as Unread, Copy Link, Bookmark Page…, Add to Favorites and Open in Split View, and once its page is loaded Reload Page, Suspend Page, Duplicate Tab, Mute Tab and Unload Page. Nothing renames, files, moves or removes it: its feed does.
  Test: ItemConsistencyTests.aFeedsPageHasTheItemsMenu
  Test: PageItemTests.aDoubleClickNeverRenamesALiveFoldersPage
  Test: SidebarRowMenuTests.aLiveFoldersMenuReadsRefreshesEditsAndDeletes
- Pages of a live folder among the picked rows → Remove and ⌘⌫ leave them, and count only the others; ⌘Z after unpinning some puts them back in the folder, with no copies beside it.
  Test: SidebarRowMenuTests.pickedPagesOfALiveFolderArentRemoved
  Test: SidebarRowMenuTests.unpinnedPagesOfALiveFolderGoBackWithNoCopies
- A live folder's menu → first a line that can't be clicked saying when it last fetched, like Updated 5 Minutes Ago, or Updating… while it fetches; the last good time stays after a failure and is kept on disk.
  Test: LiveFoldersTests.itSaysWhenItWasLastUpdated
- Refresh Now in a live folder's menu → it fetches at once, and its menu says Updating… until it's done.
  Test: SidebarRowMenuTests.aLiveFoldersMenuSaysWhenItWasUpdated
- A live folder's menu open while it fetches → its first line follows the fetch without the menu closing, Updating… then Updated Just Now, or Couldn’t Refresh with Try Again; Mark All as Read turns on when new pages come; the item under the keys stays lit.
  Test: SidebarRowMenuTests.anOpenLiveFoldersMenuFollowsItsFetch
- While a live folder fetches → the chip on its icon's corner shows a turning ring in place of the feed mark, standing still with Reduce Motion, and the feed mark again the moment the fetch ends, done or failed; nothing turns while it's idle.
  Test: SidebarRowMenuTests.aLiveFoldersRowSpinsOnlyWhileItFetches
- The New and Edit Live Folder sheet → the source first (address, or username then list), then name and count, each control as wide as the fields; a note under them says what the folder shows and that it checks every 30 minutes, hourly in Low Power Mode; an empty name shows the name it will get; a username GitHub can't have is marked and keeps the button off.
  Test: SidebarRowMenuTests.theLiveFolderSheetSaysWhatItShowsAndHowOften
- The New and Edit Live Folder sheet's icon → the folder's own, as its sidebar row shows it (a chosen icon, else its site's), the feed mark while a new one has no source yet; clicking it opens the grid Change Icon… opens, and the icon picked there is kept on Save or Add.
  Test: SidebarRowMenuTests.theLiveFolderSheetsIconIsTheFoldersAndChangesIt

## Pinned tabs as tiles
- Settings › Sidebar › Pinned tabs as tiles, off by default → pinned pages are rows under the space's name.
  Test: AppearanceSwitchesTests.pinnedTabsAreRowsUntilTurnedOn
- On → the pinned pages in no folder are tiles under the favorites, in the same grid, a fine line between the two; folders and their pages stay rows; ⌘1–⌘9 and ⌥⌘↓ count the tiles after the favorites. The choice is kept.
  Test: AppearanceSwitchesTests.onPagesOutsideFoldersAreTilesUnderTheFavorites
- The favorites look the same in every space, however many tiles the space has: each group fills the row by its own count, Favorites per row the most in a row.
  Test: AppearanceSwitchesTests.theFavoritesKeepTheirLookWhateverTheSpacesTiles
- A row of favorites or pinned tiles added or gone → the list below glides to its new place, as it does when a playing row, the docked video or the update card comes or goes under it.
  Test: SidebarSlideTests.theListGlidesAsRowsAroundItComeAndGo
- A tile → a click opens it, × or a middle-click unloads the page it's on, and right-click has the pinned tab's menu.
  Test: AppearanceSwitchesTests.aTileOpensUnloadsAndHasThePinnedTabsMenu
- Drag a tile among the tiles → it moves among the pinned pages, in one ⌘Z; out of the grid it goes into a folder, among the tabs, into Favorites, onto a space or another window, as its row would.
  Test: AppearanceSwitchesTests.draggingATileReordersThePinnedPages
- A tile let go on a closed folder's row, in this window or another → it goes into the folder; on a live folder, which fills itself, it goes back to its place.
  Test: PageItemTests.aTileLetGoOnAShutFolderGoesIn
- A pinned tile let go on the page, or on the bookmarks bar → it opens beside the page, or is bookmarked there, as its row would.
  Test: PageItemTests.aPinnedTileLetGoOnThePageOpensBesideIt
- Hold a carried row over the dot of a space on another profile until it opens → the favorites above it are that profile's too, so it's dropped among the ones you see.
  Test: DragScrollTests.aSpaceOpenedWhileCarryingShowsItsOwnFavorites
- Carry a tile to another space (hold it on the space's dot until it opens) and drop it between that space's tiles → it's a tile there, where the bar shows, in one ⌘Z.
  Test: PageItemTests.aPinnedTileCarriedIntoAnotherSpacesTilesLandsThere
- A row dropped between tiles → pinned there, out of any folder; on a tile's middle, the two open side by side.
  Test: AppearanceSwitchesTests.aFoldersPageDroppedOnTheTilesIsPinnedThereOutOfItsFolder
- A favorite dropped between tiles → pinned there; it leaves Favorites.
  Test: AppearanceSwitchesTests.aFavoriteDroppedOnTheTilesIsPinnedThereAndLeavesFavorites
- A pinned split → one tile with its pages; with the pinned section folded, only the open tiles and the page you're on show.
  Test: AppearanceSwitchesTests.aPinnedSplitIsOneTileAndAFoldedSectionKeepsOnlyOpenOnes
- A slot between tiles → the place before that tile's first page among the pinned pages, or after the last tile.
  Test: AppearanceSwitchesTests.aTilesSlotIsAPlaceAmongThePinnedPages
- Show as Tile in a pinned page's menu → that page is a tile under the favorites, the setting on or off; Show as Row in a tile's menu → a row with its name again; one ⌘Z each. Pages never set follow the setting, and one you set keeps its choice when the setting is turned (#670).
  Test: AppearanceSwitchesTests.showAsTileMakesOnePinATileAndUndoes
  Test: AppearanceSwitchesTests.withTheSettingOnAPinSetAsARowStaysARow
- A page in a folder → always a row; its menu has neither Show as Tile nor Show as Row.
  Test: AppearanceSwitchesTests.aPageInAFolderIsNeverOfferedAsATile
- Some pinned pages tiles and the rest rows → ⌘1–⌘9 and ⌥⌘↓ count the favorites, then the tiles, then the rows.
  Test: AppearanceSwitchesTests.oneTileCountsAfterTheFavoritesBeforeTheRows
- A row dropped between tiles → it's a tile there; a tile dropped among the rows, in no folder → it's a row there; each one ⌘Z.
  Test: AppearanceSwitchesTests.aRowDroppedBetweenTilesBecomesATileInOneUndo
  Test: AppearanceSwitchesTests.aTileDroppedAmongTheRowsBecomesARowInOneUndo
- A tile let go at a top-level gap, under the space's name or above a root folder or after an open folder's last page → it lands at the root as a row. At a folder seam, a sideways move of one indent from where the card was picked up sets it in under that folder, as a row drag does; a card from another window follows the target list's indent.
  Test: SidebarCardDragTests.aPinnedTileCarriedToTheTopLevelGapLandsAsARootRow
  Test: SidebarCardDragTests.aPinnedTileCarriedToTheRootGapAboveWorkStaysAtRoot
- A tab, a favorite or a page taken out of a folder dropped among the rows, in no folder → a row there, the setting on or off; pinned from a menu, by the star or with ⌘D it's as the setting says.
  Test: AppearanceSwitchesTests.whatIsDroppedAmongTheRowsIsARowWhateverTheSetting
- A page dropped on a tile's or a row's middle, either side of it → the two are a tile or a row as that one was.
  Test: AppearanceSwitchesTests.aPageDroppedOnAMiddleKeepsTheTileOrRow
- While dragging, the pointer held still → its mark and everything under it stay as they are. Moved steadily down or up the sidebar, it meets the favorites, the tiles, the pinned rows and the tabs in that order, none of them twice, with one mark at a time; open, folded, widened or out from the edge, on either side, the address in it or above the page.
  Test: DragTargetTests.theTargetNeverGoesBackAndForth
- With no favorite yet, carry a page just above the top tile, or under the address with no tiles → the first favorite's place opens there and what's below moves down; it goes once the pointer leaves it.
  Test: DragTargetTests.theFirstFavoritesPlaceOpensAboveTheTiles
- Let go anywhere in the sidebar → it's kept where the mark was: a favorite, a tile, a pinned row or a tab.
  Test: DragTargetTests.itLandsWhereTheMarkIs
- The line, bar, or lit row, tile or half that marks a drop → the accent of the window's space as it is now; in the sidebar from the screen edge, of the space it shows.
  Test: DragTargetTests.theMarksTakeTheSpacesColor
  Test: EdgeSidebarTests.aDragsBarsInThePanelTakeItsSpacesColor
- The list changing while something is carried (a live folder's new pages, another Mac, a tab that closes itself) → the rows and the line stay as they are, and what's let go lands between the rows the line showed.
  Test: DragTargetTests.itLandsWhereTheLineIsWhenTheListChangedMeanwhile
- Let go on a folder deleted meanwhile, on another Mac or in another window → what's carried stays where it was.
  Test: DragTargetTests.heldOverAFolderThatGoesItStaysWhereItWas
  Test: FolderSelectionTests.aDropIntoADeletedFolderIsRefused
- A pinned split → a tile or a row as one, whichever page's menu set it.
  Test: AppearanceSwitchesTests.aPinnedSplitIsATileOrARowAsOne

## Picking and moving cards
- ⌘-click a favorite or pinned-tile card → it marks; ⌘-click again unmarks it. ⇧-click marks every card from the anchor in grid order, a horizontal range included; ⇧-clicking a partly marked range completes it, and ⌘⇧-click adds the range. A plain click clears the marks and opens the card.
  Test: CardSelectionTests.aCommandClickPicksAFavoriteCard
  Test: CardSelectionTests.aCommandClickTogglesAFavoriteCardOff
  Test: CardSelectionTests.aShiftClickPicksAHorizontalRangeOfFavoriteCards
  Test: CardSelectionTests.aShiftClickPicksEveryCardBetweenRows
  Test: CardSelectionTests.shiftClickingAPartlyMarkedRangeCompletesIt
  Test: CardSelectionTests.commandShiftClickingAMarkedRangeStaysAdditive
  Test: CardSelectionTests.aNewShiftClickAfterClearingStartsFromTheSameAnchor
  Test: CardSelectionTests.aPlainClickClearsCardPicksAndOpens
- Favorites, pinned tiles and list rows → pick into one set. Selecting in one grid keeps the other grid's cards and the picked rows; a click on the page keeps the picks, a plain click on empty sidebar space clears them, and Esc clears both.
  Test: CardSelectionTests.favoritesAndPinnedTilesPickTogether
  Test: CardSelectionTests.aPageClickKeepsCardPicksButAnEmptySidebarClickLetsThemGo
  Test: CardSelectionTests.aSpaceSwitchKeepsCardPicksWiredToTheActiveList
  Test: PickedRowsToCardGridsTests.favoritesAndPinnedTilesAndATabLandOnTheTileRow
- ⌘-clicking a picked row again → only that row leaves the pick; other picked rows and cards stay picked.
  Test: CardSelectionTests.deselectingTheLastPickedRowKeepsThePickedCards
  Test: CardSelectionTests.unselectingALiveFolderKeepsPickedFavoriteAndTile
- A picked card set → drags as one stack, in grid order; a pinned split or tile group is one card. Reordered in its grid, it moves as one change. A tile's middle offers a split only to a single card; a set takes the near-side gap and lands as separate cards.
  Test: CardSetDragTests.aMultiFavoriteSetShowsNoSplitOnATile
  Test: CardSetDragTests.aPickedPinnedTileSetNeverOffersASplit
  Test: CardSetDragTests.aPickedFavoriteSetDragsAsOneStack
  Test: CardSetDragTests.aPickedPinnedTileSetDragsAsOneStack
  Test: CardSetDragTests.aPinnedSplitCountsAsOneCard
- A picked card set onto the pinned rows, the Tabs or another window's grids → every item lands in order, one profile question and one ⌘Z. A private window refuses the set.
  Test: CardSetDragTests.pickedCardsLandOnPinnedRowsAsOneUndo
  Test: CardSetDragTests.pickedCardsBecomeTabsInOrder
  Test: CardSetDragTests.pickedCardsMoveToAnotherWindowsFavorites
  Test: CardSetDragTests.pickedTilesMoveToAnotherWindowsPinnedTiles
  Test: CardSetDragTests.pickedCardsAcrossProfilesAskOnceAndUndoOnce
  Test: CardSetDragTests.aPrivateWindowNeitherTakesNorGivesPickedCards
- A list row and a card → pick into one set. A tab stays a tab and a card keeps its card identity; both land on the tiles in order, one profile question and one ⌘Z.
  Test: PickedRowsToCardGridsTests.aTabAndAFavoriteCardPickTogether
  Test: PickedRowsToCardGridsTests.aPickedTabAndFavoriteCardLandOnTheTileRowInOrder
  Test: PickedRowsToCardGridsTests.aPickedTabAndFavoriteAskOneProfileQuestion
  Test: PickedRowsToCardGridsTests.aPickedTabAndFavoriteTakeOneUndo
  Test: PickedRowsToCardGridsTests.aPrivateWindowRefusesTheMixedTabAndFavoriteSet
- Favorites and pinned tiles accept pages. If a pick includes a folder or tab group, neither grid takes part of the pick, even in another window. A drag from a card counts the group's tabs just as a drag from a row does.
  Test: CardSetDragTests.aFavoriteAndAGroupCountEveryTabAndStayTogetherOverTiles
  Test: CardSetDragTests.aFolderAndATabCannotPartlyLandInEitherWindowsGrids
- The drag badge counts every picked item once: a favorite card, a pinned tile, a pinned row and a tab each add one; a picked group counts its tabs.
  Test: CardSelectionTests.aMarkedRowDragBadgeCountsCardsTilesAndRows
  Test: CardSetDragTests.aPickedGroupDragBadgeCountsItsTabs
- A plain click on a card, a plain click on empty sidebar space, or Esc → the card picks go; Esc and empty sidebar space let the row picks go too, and a click on the page keeps both.
  Test: CardSelectionTests.escClearsCardPicks
  Test: CardSelectionTests.escClearsBothTheCardAndTheRowPicks
  Test: CardSelectionTests.aPlainClickOnARowLetsCardPicksGo
  Test: CardSelectionTests.aPageClickKeepsCardPicksButAnEmptySidebarClickLetsThemGo
- Picked tabs or pinned rows onto another window's Favorites or pinned tiles → every item becomes a card there, in order, one undo in both windows.
  Test: PickedRowsToCardGridsTests.pickedTabsBecomeFavoritesInAnotherWindow
  Test: PickedRowsToCardGridsTests.pickedTabsLandOnAnotherWindowsTileRow
  Test: PickedRowsToCardGridsTests.pickedPinnedRowsLandOnAnotherWindowsTileRow
  Test: PickedRowsToCardGridsTests.aPickedSetOnAnotherWindowsTileRowTakesOneUndo
