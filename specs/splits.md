# Splits

## Creating
- Drag a tab or pinned row onto a page → a split; a top or bottom edge stacks them, anywhere else takes the left or right half, at even halves.
  Test: TileLayoutTests.besideOnePageItIsHalvesAsBefore
- Drop a row onto a split → corners give quarters, an edge gives a half, up to four pages.
  Test: TileLayoutTests.besideTwoCornersAreQuartersAndEdgesHalves
- Drop onto a quarter, or onto a group of four → the new page takes that page's place, and the old one becomes a plain tab.
  Test: TileLayoutTests.aQuarterThatCannotSplitTakesTheNewPage
- Drop a row in the middle of any page of a split → it takes that page's place, which becomes a plain tab, and the split keeps as many pages; the whole page is shaded. Nearer the page's edges it still splits that page.
  Test: TileLayoutTests.aPagesMiddleTakesItsPlace
  Test: TileLayoutTests.theBandRoundAPagesMiddleStillSplitsIt
  Test: SplitDragTests.aTabInAPagesMiddleTakesItsPlace
  Test: SplitDragTests.aFingerInAPagesMiddleTakesItsPlace
- Drop a row onto the middle of another sidebar row → the two open side by side.
  Test: SplitCloseTests.aRowDroppedOnAnotherRowsMiddleOpensBesideIt
- Drop a page of another split → no split; that split stays as it is.
  Test: SplitDropTests.aSplitIsNeverBrokenByADrop
- Drop a link or file on the page → it opens as a tab, not a split.
  Test: SplitCloseTests.aLinkDroppedOnThePageOpensATabNotASplit
- Drag a link out of a page onto the sidebar, its own window's or another's → it opens as a tab there; let go beside the page it came from, it does nothing.
  Test: DroppedLinksTests.aLinkOutOfAPageOpensOnTheSidebar
- Drop text on the sidebar → a list of links, one a line, opens them all, up to 20; a link with words after it opens the link.
  Test: DroppedLinksTests.textGivesTheLinksInIt
- Open in Split View in a tab's sidebar menu or the command bar → it opens on the right of the current page.
  Test: SplitCloseTests.openInSplitViewFromTheMenuOpensOnTheRight
  Test: EverydayFlowsTests.splitViewOpensClosesOnePageAndSeparates
- Open in Split View in the menu of a pinned page, one in a folder or a favorite that's in no split → there as in a tab's, and it opens on the right of the current page; on the page of a pinned or favorite split, a tab's Open in Split View brings the tab into that split as a drop on its row does, up to four.
  Test: ItemConsistencyTests.everyActionComesOutTheSame
- View › Split View › New Split View (⌃⇧=) → the page moves aside at once and an empty pane opens on its right, with the command bar centered in it; what you pick or type opens in that pane, and nothing else moves. An open tab comes over as Open in Split View brings it; a tab in another split stays there and its page opens instead.
  Test: SplitCloseTests.newSplitViewOpensAnEmptyPaneAtOnce
  Test: SplitCloseTests.newSplitViewOpensWhatYouPickOnTheRight
  Test: SplitCloseTests.newSplitViewTakesAnOpenTabOrAPinnedPageIntoItsPane
- With a split there already → the empty pane opens where the new page will be, as the lines below have it; pages that aren't part of the new split are off the screen while it's there.
  Test: SplitCloseTests.newSplitViewOpensAnEmptyPaneAtOnce
  Test: ItemConsistencyTests.everyActionComesOutTheSame
- The empty pane → only on screen: the card of a page that hasn't loaded, with no strip until its page is there; no tab, and nothing in the sidebar, undo or the saved session.
  Test: SplitCloseTests.newSplitViewOpensAnEmptyPaneAtOnce
  Test: SplitCloseTests.newSplitViewUnderTheAddressBar
- Esc when it dismisses the command bar, ⌃⇧= again, ⌘W, or a click on a page or its strip → the bar and the empty pane go, and everything is as it was, a zoomed pane zoomed and an Autohide bar away as before.
  Test: SplitCloseTests.closingNewSplitViewPutsEverythingBack
  Test: SplitCloseTests.newSplitViewEscChangesNothing
  Test: SplitCloseTests.aZoomedPaneIsBackAfterNewSplitView
  Test: TopBarTests.newSplitViewLeavesAnAutohideBarAsItWas
- Go to another tab or space, or close the window, with the empty pane there → the bar and the pane go, and no tab is left of them.
  Test: SplitCloseTests.newSplitViewGoesWithItsPage
- New Split View with a Mini docked over the page → the Mini steps aside while the empty pane is there, and comes back with Esc.
  Test: InPageMiniHostTests.aDockedMiniStepsAsideForNewSplitView
- New Split View on a page of a split of tabs → the new page joins it as a tab dropped on the right half of the split's row does, up to four; at four, it opens beside the current page as Open in Split View puts it.
  Test: SplitCloseTests.newSplitViewGrowsASplitOfTabs
- New Split View on a page of a pinned or favorite split → the new page joins it as a tab dropped on the right half of its row or tile does, kept there, up to four; at four the item is off, and the split stays as it is.
  Test: ItemConsistencyTests.everyActionComesOutTheSame
- New Split View → offered on any page another can come beside, a pinned page and a favorite too: not on a new tab's empty page, nor in Zigzag Mini or an installed app's window.
  Test: SplitCloseTests.newSplitViewIsOfferedWhereOpenInSplitViewIs
  Test: ItemConsistencyTests.everyActionComesOutTheSame
- Drag a tab or pinned row over the page → the half or quarter it would take is shaded, with a card naming the page and where it opens, kept clear of the pointer; it fades away off the page.
  Test: SplitDragTests.theHintFadesAndNamesThePageComingIn
- Touch and hold a tab, then drag it onto the page, across its menu or not → it opens there as with the mouse.
  Test: SplitDragTests.aFingerPastTheMenuStillReachesThePage

## The split row
- A split shows as one sidebar row with a part per page; clicking a part selects that page.
  Test: SplitDropTests.aSplitShowsInOneRow
- In a split row with titles, hovering over a page or zooming it leaves four points between the highlight's leading edge and the favicon. The icons stay in place.
  Test: SplitRowAlignmentTests.hoverAndZoomLeaveRoomAroundEachPagesIcon
- VoiceOver on the row → an action that goes to each of its pages, before those that close them. A press on it, from VoiceOver or the keyboard, goes to the page you're in, or to its first page from another tab.
  Test: PinnedGroupTests.voiceOverGoesToEachPageOfASplitsRow
  Test: SplitCloseTests.aPressFromTheKeyboardIsOnThePageYoureIn
- Click × on the row → closes only the page of the part it sits in.
  Test: SplitCloseTests.theRowsCloseButtonClosesOnePart
  Test: EverydayFlowsTests.splitViewOpensClosesOnePageAndSeparates
- A split of two, three or four pages draws the same row in the tab list and among the pinned pages.
  Test: PinnedGroupTests.bothSectionsDrawTheSameRow
- Middle-click the row → closes the page of the part under the pointer.
  Test: SplitCloseTests.aMiddleClickClosesThePartUnderThePointer
- Close Split View in the row's menu → closes every page; one ⌘Z brings them all back.
  Test: SplitCloseTests.theMenuOffersBoth
- Unload Pages in a pinned or favorite split's menu, then ⌘Z → every page is open again, side by side as it was laid out, on the page you were on. A split you aren't on loads when you go to it.
  Test: SplitCloseTests.unloadPagesOnAKeptSplitUndoesWhole
- Separate Tabs (⌃⌘\), in the row's menu or the View menu → every page becomes its own tab and the selection stays.
  Test: SidebarRowMenuTests.aSplitLeadsWithSeparatingItAndEachPageGetsItsOwnMenu
  Test: EverydayFlowsTests.splitViewOpensClosesOnePageAndSeparates
- Remove from Split View on one page of three or four → only that page leaves; the rest close up.
  Test: SidebarRowMenuTests.onePageOfThreeCanLeaveTheRestSideBySide
- Remove from Split View on a split you aren't on → you stay on the page you're on.
  Test: TabCloseSelectionTests.removingFromASplitBehindKeepsThePageYouAreOn
- ⌘Z after closing one page of a split → the split comes back on the same side at the same size.
  Test: SplitCloseTests.closingTheLeftPageLeavesTheOtherInItsPlace
  Test: EverydayFlowsTests.aReopenedPageOfASplitClosesBackToTheSplit
- Stack Vertically on a split of two → one above the other; the item then reads Side by Side.
  Test: SplitCloseTests.stackVerticallyThenReadsSideBySide
- Stack Vertically or Side by Side, from the menu bar or a pane's strip → one ⌘Z turns the split back, with the layout a pinned split or a split favorite keeps; ⇧⌘Z turns it again.
  Test: ItemConsistencyTests.everyActionComesOutTheSame

## Stepping one pane through the tabs
- Next Tab in Pane or Previous Tab in Pane (⌃⌘] / ⌃⌘[) in View › Split View, in a pane of a split → the next or previous tab in the sidebar takes that pane's place at the same size; the page that was there is a plain tab again in its own row; the other pages stay; it wraps around.
  Test: SplitCloseTests.aPaneStepsThroughTheTabsAndWraps
  Test: SplitCloseTests.theOtherPanesStayAsTheyAre
- A pane steps through the pages kept where its own is → a tab's through the tabs, a pinned page's through the pinned pages of its space and folder, a favorite's through the favorites; pages in a split are passed over, and a pinned page shown beside a tab's pane stays.
  Test: SplitCloseTests.onlyPlainTabsComeIn
  Test: ItemConsistencyTests.everyActionComesOutTheSame
- Next or Previous Tab in Pane in a pinned or favorite split → the page that comes in is part of the split, and the one that leaves stays kept on its own, behind the split in the list, so the next step goes on.
  Test: ItemConsistencyTests.everyActionComesOutTheSame
- No split in front, or no other tab to show → both items are off; ⌘Z puts the previous page back in the pane.
  Test: SplitCloseTests.offWithoutASplitAndUndoable

## Pinned splits
- Pin a split of two, three or four pages → one pinned split with every page in its place; opened or unpinned, it comes back in that shape.
  Test: PinnedGroupTests.aSplitPinsReopensAndUnpinsWhole
- Drag a split of four into Pinned and back → the same four pages side by side, each step undoable.
  Test: PinnedGroupTests.aFourPageSplitDraggedToPinnedAndBack
- Remove from Split View on one page of a pinned split of three → that page stays pinned on its own; the other two stay a pinned split.
  Test: PinnedGroupTests.onePageLeavesAPinnedSplitOfThree
- Close one page of a pinned split → that page unloads; the pin keeps every page.
  Test: PinnedGroupTests.closingOnePinnedPageKeepsThePin
- A pinned split's row has the same × in each part as a split of tabs; click it → only that page unloads.
  Test: PinnedGroupTests.aPinnedPartsCloseButtonUnloadsOnlyIt
- A page of a pinned split wandered off its address → the button in its own part is Back to Pinned Page and takes that page back; every other part keeps its ×. VoiceOver's actions on the row say the same of each page.
  Test: PinnedGroupTests.onlyAWanderedPagesPartGoesBack
- Drop a tab or a pinned page on either half of a pinned split's row → it joins as a third or fourth page, as on a split of tabs; at four, the row only moves.
  Test: PinnedGroupTests.aDropGrowsAPinnedSplitAsATabSplit
- Drag one page of a pinned split out by its strip → into Pinned it stays pinned on its own there, into the tabs it's a tab; the rest stay a pinned split, or one pinned page.
  Test: PinnedGroupTests.aPagePulledOutOfAPinnedSplitOfThree
- A pinned split saved by an older Zigzag → reads and is written back as before.
  Test: PinnedGroupTests.olderPinnedSplitsReadAndWriteAsBefore

## Wherever a page sits
- A page alone (a tab, a pinned page, one in a folder, a favorite) dropped on the middle of a page anywhere in the sidebar, a row or a tile → the two are a split kept where the page dropped on is: among the tabs, pinned in its space and folder, or in Favorites; one ⌘Z puts both back.
  Test: PageItemTests.aPageDroppedOnAMiddleJoinsWhateverIsThere
- The same drop on a split or tile group anywhere, a favorite's or a pinned tile's too → it joins as the third or fourth page; four take no more.
  Test: PageItemTests.aRowDraggedOntoASplitFavoritesTileGrowsItToFour
- A pinned page of another space dropped on a pinned page's middle → it joins, pinned in the space of the page dropped on.
  Test: PageItemTests.aPinnedPageOfAnotherSpaceJoinsAPinnedPage
- A split or tile group dropped on another page's middle → no split; it only moves.
  Test: PageItemTests.aSplitIsNeverCarriedIntoAnother
- A tab and a kept page (pinned, in a folder or a favorite), each in no split, brought side by side by Open in Split View, New Split View or a drop on the page → the two are shown together and nothing kept changes: the kept page stays kept as it was and the tab a tab. This is the one pair that isn't kept, the same for a pinned page and a favorite, whichever of the two you were on. It shows in the pinned page's row; beside a favorite or a pinned tile, the tab keeps its own row.
  Test: ItemConsistencyTests.everyActionComesOutTheSame
  Test: SplitDropTests.whatOpensSideBySide
- Add to Favorites on either page of that pair → that page alone goes to Favorites: the tab leaves the kept page, which stays where it's kept; the kept page stays beside the tab. One ⌘Z puts it back.
  Test: PageItemTests.addToFavoritesOnATabBesideAPinnedPageTakesThatPageAlone
- Move to Space on the tab of that pair → the tab goes alone, and the kept page stays on screen, whichever of the two you were on.
  Test: TabCloseSelectionTests.movingTheTabBesideAPinnedPageKeepsThatPageOnScreen
- A favorite beside a tab, and you open that favorite in another space, or go to one where it's the page you were on → it shows there alone and the tab stays in its own space; back in that space, the two are side by side again. Closing the favorite, or putting it beside another tab, ends the pair.
  Test: TabCloseSelectionTests.aFavoriteBesideATabComesAloneToAnotherSpace
  Test: TabCloseSelectionTests.aFavoriteIsBesideOneTabAtATime
- A favorite split open in one space, opened in another → it shows whole there, and pinning or moving something doesn't end it.
  Test: TabCloseSelectionTests.aSplitFavoriteStaysWholeInAnotherSpace
- That pair takes no third page. A tab dropped in its tab's middle on the page, or a kept page in its kept page's, takes that page's place.
  Test: SplitDropTests.thePairOnScreenOnlyTakesNoThird
- A page dropped on the page beside a pinned or favorite split → it joins as on the split's row, kept there, up to four; in a page's middle it takes that page's place, and the page that was there stays kept on its own. A kept page dropped on the page beside another kept page → the two are a split kept where the one on screen is.
  Test: ItemConsistencyTests.everyActionComesOutTheSame
  Test: SplitDropTests.whatOpensSideBySide
- Remove from Split View on a page of a pinned or favorite group of three or four → that page leaves and stays kept where it was; the rest close up; one ⌘Z.
  Test: PageItemTests.removeFromSplitViewTakesOutThePageClicked
- Right-click, or touch and hold, a part of a split's tile or row → that page's menu, open or not; a middle-click on a tile's part unloads that page.
  Test: PageItemTests.aPartsMenuIsItsOwnOnATileAndOnARow
- A split's tile, a favorite's or a pinned one → one × per page, as its row has, never one for the whole split: pointing at a page's part (or tapping it) shows that page's ×, the size of a single favorite's, on that part's own corner of the tile and clear of every icon; it unloads that page alone. VoiceOver has an Unload action for each open page, as on its row.
  Test: FavoriteGroupTileTests.aSplitsCloseButtonHangsOnTheCornerClearOfTheIcons
  Test: FavoriteTileStateTests.voiceOverUnloadsEachOpenPageOfASplitsTile
- A favorite group of three or four → comes back after Zigzag reopens, syncs and restores from a backup, as a split of two does.
  Test: PageItemTests.aFavoriteGroupGrownToFourIsKeptSyncedAndBackedUp
- A favorite's tile or a pinned tile carried over the list onto a row's middle, in its window or another → the row lights the half it would take and the line hides, as for a row carried there; let go, the two are a split kept where the row is.
  Test: PageItemTests.aTileCarriedOverTheListIsOfferedARowsMiddle
- Drag a split's or tile group's row or tile → it's carried whole. Hold ⌥ as the drag starts → the page under the pointer is carried alone, as the row it would be, its part faint in its place: the same on a row, a tile and a folded tile, in every place, by the mouse or by a finger's hold.
  Test: ItemConsistencyTests.everyActionComesOutTheSame
- That page let go in a gap of its window (among the tabs, the pinned pages, in a folder, in either grid) or on a space → it lands there on its own, and the rest close up as Remove from Split View leaves them (of two, the split ends); on another item's middle → it joins it, as any page dropped there does; one ⌘Z. Esc, or let go anywhere else in a window, changes nothing.
  Test: ItemConsistencyTests.everyActionComesOutTheSame
- That page let go outside every window → it opens alone in a new browser window there, and its pane dragged out by its strip does the same: a tab's page leaves the split and moves there; a pinned page's or favorite's opens there, its open page going along, and stays kept in its split where it was. One ⌘Z in the new window puts everything back, the page side by side again where it was.
  Test: ItemConsistencyTests.everyActionComesOutTheSame
- Drag one page of a favorite split out by its strip → it lands on the list as a pinned pane does: pinned there on its own, or a tab; the rest stay a favorite split, or one favorite.
  Test: ItemConsistencyTests.everyActionComesOutTheSame

## Resizing
- Plain drag on a line → the whole line moves; in a grid of four, ⇧-drag on either line moves only the segment between two pages.
  Test: DragZoneTests.aPlainDragMovesTheWholeLineAndShiftMovesOneSegment
  It goes as far as the pointer, from where it was; the press alone moves nothing and leaves you in the page you're in.
  Test: DragZoneTests.aLineGoesAsFarAsThePointer
  Test: DragZoneTests.aPressOnTheLineKeepsThePageYoureIn
- In a grid of four, one line is parted at a time → a parted line's segments drag on their own; the other line moves whole, even with ⇧.
  Test: TileLayoutTests.onlyShiftOrAPartedLineMovesASegmentAlone
- Release a segment near the middle of a parted grid → it snaps to the middle, unless ⇧ is held.
  Test: DragZoneTests.aNearEvenLineSnapsOnReleaseUnlessShiftHoldsIt
- Close enough to snap → a line shows where, in the accent of the window's space as it is now.
  Test: DragZoneTests.theSnapGuideTakesTheSpacesColor
- Release a segment near the other segment of its line → it snaps there instead, whichever is nearer.
  Test: TileLayoutTests.aSegmentSnapsToTheOtherColumnsLineAndTheMiddle
- Double-click a line → that line goes to the middle; lines the other way stay put. A slip of the pointer before the
  second release doesn't take it back.
  Test: DragZoneTests.aPlainDragOutsideAPartedGridIsTheDragItAlwaysWas
  Test: DragZoneTests.aDoubleClickOnALineOutlastsASlip
- Drag a corner where lines meet → both lines move together, keeping the grab offset.
  Test: DragZoneTests.aCornerIsEasyToCatchAndNeverJumps
- Reset Tile Layout on the pane strip (only when a line is parted) → every line back to the middle.
  Test: TileLayoutTests.evenAgainPutsEveryLineInTheMiddle
- Quit and reopen → each split comes back at the sizes it had; new splits always start even.
  Test: TileLayoutTests.aGroupsOwnLinesComeBackAsTheyWereSaved

## Pane strips
- Settings › Tabs › Show bars above split pages, on by default → each page of a split has its strip; off → the strips are away and each page runs up to its card's top.
  Test: PaneStripsTests.theBarsShowUntilTurnedOff
- Strips away, the pointer at the top of a page (or a finger tapping there) → that page's strip comes down over the page, the page staying where it is; the other pages' stay away. The pointer gone, it goes again a moment later.
  Test: PaneStripsTests.thePointerAtAPagesTopBringsItsBarOverThePage
- The same over Reader or Settings → the strip comes over them too, on its own ground.
  Test: PaneStripsTests.theBarComesOverReaderAndSettings
- Strips away, a strip in use (its address being edited, its Site Controls or a menu from it open) → it stays until that's done.
  Test: PaneStripsTests.aBarInUseStays
- Strips away, ⌘L → the address is edited in the command bar as before.
  Test: PaneStripsTests.openLocationStillEditsTheAddress
- Click a pane's address → that pane gets focus and the command bar opens over the address to edit it.
  Test: SplitCloseTests.aPanesAddressEditsThatPane
- A site's question, a notice, the find bar or a message in a split → under its page's strip, never over it; the find bar is never wider than its page.
  Test: PaneStripsTests.whatFloatsOverAPageStartsUnderItsStrip
  Test: FindCountTests.theBarFitsANarrowPage
- Back, Forward and Reload on a strip → act on that pane's page only.
  Test: SplitCloseTests.aStripsButtonsActOnItsOwnPane
- Swap on a strip → the two pages trade places on screen at once; the page you're in stays yours, and a click on a pane picks the page shown there. ⌘Z puts them back, then the turn or resize before it; ⇧⌘Z swaps them again.
  Test: SplitCloseTests.swapMovesThePagesOnScreen
  Test: SplitCloseTests.undoTakesASwapBackAndWhatCameBeforeIt
- Narrow a strip → its buttons move into ⋯ in stages; Back and × always stay.
  Test: PaneHeaderTests.fewerButtonsAsItNarrows
- Zoom on a strip (or ⇧⌘↩) → that pane fills the page; Zoom again puts it back.
  Test: PaneMoveTests.aPaneZoomsAndGoesBack
- A zoomed pane whose page fills it (a video's full screen), Esc → the page leaves full screen; Esc again puts the pane back.
  Test: SplitCloseTests.escEndsFullScreenBeforeAnEnlargedPageGoesBack
- Drag the empty part of a split strip in the top bar, including below its address → pick up that pane just as in the bottom row. The margin above the buttons still moves the window.
  Test: TopBarTests.allFourPaneStripsCanLiftTheirPage
  Test: PaneHeaderTests.draggingALiftedStripMovesItsPaneBelowTheWindowMargin
- Drag a pane's strip with a finger → it moves or leaves the split as with the mouse, with the same preview naming it.
  Test: SplitDragTests.aFingerDragsAPaneByItsStripAsTheMouseDoes
- An http page in a pane → its strip's address shows the not-secure mark, as the sidebar's does.
  Test: PaneHeaderTests.anHttpPageIsMarkedNotSecure
- A file or a Zigzag page (History, Settings) in a pane → its strip's address shows its name, never a cut "file:".
  Test: PaneHeaderTests.aFileShowsItsNameAndAWebPageItsAddress
- Reader up over one page of a split, the other page focused → the address's Reader button shows it on, as the menu bar and Site Controls do; a press closes it.
  Test: ReaderInSplitTests.everyPlaceSaysReaderIsOnInTheOtherPane
- Reader up over one page of a split, over to the other page and back → Reader stays on, and the article has the keyboard again.
  Test: ReaderInSplitTests.goingBackToItsOwnPaneKeepsReader
- Reader up over one page, Esc with the other page focused, or in a name being typed in the sidebar → that page or that name has the Esc, and Reader stays.
  Test: ReaderInSplitTests.escInTheOtherHalfOrANameLeavesReader
- Reader up over a page whose split is made, swapped, moved or parted → the article goes with its page to the pane it's in now; a page that leaves the screen takes Reader with it.
  Test: ReaderInSplitTests.readerGoesWhereItsPageGoes
  Test: ReaderInSplitTests.readerStaysOverItsPageBesideNewSplitView
  Test: ReaderInSplitTests.readerLeavesWithItsPage
- With tabs shared between windows, Reader up and its page, or the one beside it, chosen in another window → Reader closes in the window the page left, and Show Here brings back the page itself.
  Test: ReaderInSplitTests.readerClosesWhereAnotherWindowTakesItsPage
- Show All Tabs (⇧⌘\) → a split's card shows each page as it rests in the window, scaled down: its strip as its card has it (none with the bars off), the page under it, and the gap and corners between them; the strips there are only pictures.
  Test: SpaceSwitchLookTests.theOverviewDrawsASplitsStripsAsTheyRest
- ⌘-click or ⇧-click either page of a split's card there → the whole card is picked; a plain click with nothing picked opens the page clicked.
  Test: TabSwitcherGridTests.eitherHalfOfASplitsCardPicksTheCard
  Test: TabSwitcherGridTests.aPlainClickOnASplitsCardOpensTheHalfClicked

## Closing and suspending one page
- Close one page of a split of two (⌘W, or × on its strip or row part) → the one left takes the split row's place as a plain tab.
  Test: SplitCloseTests.closingTheLeftPageLeavesTheOtherInItsPlace
  Test: EverydayFlowsTests.splitViewOpensClosesOnePageAndSeparates
- ⌘W on a page a link opened in front from a page of a split, after going to the split's other page and back → the page the link came from is in its place again and you're on it, the split still on screen.
  Test: TabCloseSelectionTests.aLinksPageInASplitClosesBackToTheSplit
- Suspend Page on one page of a split → that page leaves the split and sleeps; the other stays shown.
  Test: SidebarRowMenuTests.onePageOfASplitSleepsAndTheOtherStaysShown
