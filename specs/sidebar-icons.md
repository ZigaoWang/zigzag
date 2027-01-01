# Sidebar folded to icons

The sidebar is in one of three forms, each window its own, and the window always shows which:
- **Open:** the whole sidebar, docked along the window's edge.
- **Folded:** a docked column with the traffic lights stacked above the tabs and the current space and Downloads
  at the foot. When titles are visible, the column stays at the chosen width. When only icons are visible, hovering
  widens the column over the page. Each item stays in place with its name beside it. The toggle, Back, Forward,
  Reload and address appear beside the lights.
- **Hidden:** nothing docked. The window's edge brings the same floating sidebar out over the page.
Folded and Hidden are the two ways the sidebar is closed. Settings › Sidebar › When the sidebar is closed picks
which one closing it gives: Hide it or Fold it to icons (owner decision, #1028).
From the hidden sidebar's edge the floating sidebar is the open sidebar's own view on its floating card: a frame's
inset in from the window's edges, rounded, on glass, with its shadow. The folded column widened stands on the
window's own ground, as the column does, from the window's edge and its whole height (owner decision, #1010).

The sidebar's narrowest width (#737): dragged narrower than its narrowest, the sidebar folds to a column of icons; further
in, it hides. Folded, the sidebar is shown, docked, only narrow: whatever asks
whether the sidebar is there gets yes; what needs the whole sidebar (its address, the space's name, the video's dock,
the update card, the tab numbers) treats the column as without it.
  Test: SidebarIconsTests.foldedIsTheSidebarShownNarrow

## Width
- Drag inward below the full toolbar's minimum width → keep the start of each title beside its icon down to 80 pt.
  Halfway from 80 pt to the icon column the titles disappear. Past half the icon column the sidebar hides.
  The narrow width and full width are remembered separately. Double-clicking the edge resets both.
  Test: SidebarIconsTests.narrowTitlesKeepTheirOwnWidth
  Test: SidebarIconsTests.aDragNarrowerFoldsThenHidesAndBackOutComesBack
  Test: SidebarIconsTests.theThresholdsAreHalfwayBetweenTheWidths
- Drag the column's edge out → titles reappear, then the full toolbar when it fits; in past half the
  column → hidden. Every step of a drag follows the pointer: the width it points at, or the snap it's past, never a
  step it skips or a stretch where nothing answers; a drag started while the sidebar still slides works the same.
  Test: SidebarIconsTests.aDragNarrowerFoldsThenHidesAndBackOutComesBack
  Test: SidebarIconsTests.aDragFollowsThePointerThroughEveryWidth
  Test: SidebarIconsTests.aDragStartedWhileTheColumnStillSlidesWorks
- The edge is one strip the window's height, folded the column's under the bar, the same width and cursor whole or
  folded, left or right, with the bar above the page or without: a press anywhere on it drags the edge, under the
  title bar too, and never moves the window; no tile, card or name takes it there. The rest of the title bar still
  moves and zooms the window.
  Test: SidebarIconsTests.theEdgeIsOneFullHeightStripWholeOrFolded
  Test: SidebarIconsTests.theEdgeUnderTheTitleBarDragsTheEdgeNotTheWindow
- Double-click the column's edge → the whole sidebar again at its usual width, as a double-click on the whole sidebar's
  edge puts it back to that width. Under the title bar, a double-click zooms the window as there.
  Test: SidebarIconsTests.doubleClickingTheColumnsEdgeShowsTheWholeSidebar
- View › Sidebar › Open, Folded and Hidden → that form, as the drag gives it, the one the window is in checked (#1010).
  The toggle's right-click or hold, in the sidebar, the bar above the page or a split pane's strip, lists the same three
  under the same names, checked the same. No key of their own.
  Test: SidebarIconsTests.theViewMenuAndTheTogglesMenuListTheThreeForms
- ⌃S, View › Hide Sidebar and the docked toggle → open, the sidebar closes to the form When the sidebar is closed
  picks, folded or hidden; closed, folded or hidden, they open the whole sidebar at its width (owner decision, #1028).
  The menu item and the toggle's tip read Hide Sidebar only while it's open; folded or hidden, Show Sidebar.
  Test: SidebarIconsTests.controlSOpensAndClosesToTheChosenForm
  Test: SidebarIconsTests.foldedTheToggleAndTheMenuSayShowSidebar
- View › Sidebar's or the toggle's menu's Folded or Hidden, or a drag that folds or hides it → that form now, and When
  the sidebar is closed becomes that form, so the toggle and ⌃S close to what was picked last. Open leaves it as it is,
  and so does a form a drag only passes on its way.
  Test: SidebarIconsTests.pickingOrDraggingToAFormSetsTheClosedOne
  Test: SidebarIconsTests.aDragThatOnlyPassesAFormChangesNothing
- The sidebar folds, hides or opens whole with Downloads, the Minis, Site Controls, the space editor or the icons open
  from it → they go first, as when it changes sides, the space editor keeping what you did. Downloads opened from its
  button with the sidebar hidden stays.
  Test: SidebarSlideTests.whatHangsFromTheSidebarGoesWithIt
- The icons open beside a tab, page or folder, and you go to another space, or it's closed or removed → they go; the
  icons you picked stay.
  Test: SidebarSlideTests.theIconPanelGoesWithItsRow
- Sidebar size changed in Settings › Sidebar with the sidebar folded → the column and the page beside it take the new
  width at once.
  Test: SidebarIconsTests.theColumnTakesTheSizeChosenInSettings
- When the sidebar is closed in Settings › Sidebar → Hide it or Fold it to icons, in Zigzag's own menu; Hide it until
  changed, so a sidebar that was never folded acts as before. A Mac with a folded window, or whose last drag folded the
  sidebar, when this comes starts at Fold it to icons, so nothing changes there. Changed → every closed window takes
  the new form, a folded one hiding or a hidden one folding; open ones stay open. The choice is kept.
  Test: SidebarIconsTests.theClosedFormIsHideUntilChangedAndKept
  Test: SidebarIconsTests.aFoldedWindowStartsTheClosedFormAtFold
  Test: SidebarIconsTests.changingTheClosedFormTurnsClosedWindows
- Folded or not is each window's own, kept with it as its width and hidden are, and comes back with the window. A new
  window folds as the window it opens from; with none, as the last drag left a sidebar.
  Test: SidebarIconsTests.eachWindowKeepsItsOwnAndANewOneTakesTheLastDrag
- Hidden, by a drag, ⌃S, the menu or the toggle → the window's edge brings the floating sidebar out only once the
  pointer has left the edge and come back, so the pointer that hid it doesn't bring it straight out. Folded, the edge
  brings nothing out. Hidden from the column, the edge brings out the whole floating sidebar, as hidden from the
  whole sidebar; ⌃S from there opens the whole sidebar. Never the column and the floating sidebar at once.
  Test: SidebarIconsTests.hiddenTheEdgeWaitsForThePointerToLeaveAndComeBack

## Size
- The column is `Sidebar.iconColumn` on both sides of a favicon: 40 points at Medium, following Sidebar size. Every
  icon in it sits on the docked sidebar's icon column, so folding moves nothing sideways.
  Test: SidebarIconsTests.theColumnSitsOnTheIconColumn
- A tile is the column less `Sidebar.edge` each side (28 points at Medium), square, `Sidebar.rowRadius` corners, the
  favicon in its middle, `Sidebar.foldedGap` (4 points) between tiles, so every icon is the open sidebar's row pitch
  from the next, at rest and widened alike (owner decision, #1028).
  Test: SidebarIconsTests.tilesAreSquareInOneColumnAndASplitStacksItsPages
  Test: SidebarIconsShots.shotsAndTileGeometry
  Test: SidebarIconsShots.spacingShots
- Folding → the column is in place at once and the page's card glides to its edge on the hide slide's duration and
  curve; unfolding, the whole sidebar is in place at once and the card glides back. Hiding the column or showing it
  again → it slides out past the window's edge or in, as the whole sidebar does, the card gliding with it.
  No test yet.
- The favorites take at most half the column and scroll past that; the tiles below scroll between the lights and
  the foot, which stay put, clipped there, never under them. Tiles that fit don't move at all, with no give at the
  ends; more than fit scroll as the sidebar's list does. Folded from a scrolled list, the tiles start in reach.
  Test: SidebarIconsTests.tilesThatFitDoNotScrollAndMoreScrollUnderTheButtons
  Test: SidebarIconsShots.overflowShot

## Top of the column
- Docked left or right, no bar above the page → the traffic lights stand one above the other at the column's top,
  close first, down its middle, the first on the line they have in the docked sidebar, the same step apart as side
  by side. The title bar's band is only as wide as the column, so the page beside it takes its clicks. The first tile is
  `Sidebar.foldedHeadGap` under the last light. The toggle, Back, Forward and Reload aren't in the column: they come
  beside the lights as it widens (Widened).
  Test: SidebarIconsTests.theLightsStandOneAboveTheOtherInTheColumn
  Test: SidebarIconsTests.theTilesStartRightUnderTheLights
- With the address bar above the page (Always or Autohide) → the lights, the toggle, Back, Forward and Reload are in
  the bar, as with the sidebar hidden, and the bar starts at the column's edge; the column starts with its tiles where
  the page starts, and widened it has names and nothing more at its top. Nothing of the bar shows through it. An
  Autohide bar that goes takes the lights with it, never onto the tiles; the widened column has them in its top row.
  The lights start inside the bar, never across the column's edge and the page's corner, the toggle right after them.
  Test: SidebarIconsTests.withTheBarAboveThePageTheBarKeepsTheLightsAndButtons
  Test: TopBarTests.theLightsGoWithAnAutohideBar
  Test: SidebarIconsTests.widenedWithAnAutohideBarAwayTheColumnHasTheLights
  Test: SidebarIconsTests.widenedUnderTheBarNothingOfItShowsThrough
- With a bar above the page for a page's tools alone (Developer Mode's) → the column keeps its lights, and widened its
  buttons and address, as the whole sidebar does; the bar has the tools and no toggle or lights.
  Test: SidebarIconsTests.underABarOfToolsTheColumnKeepsItsOwn
- Full screen → the lights come down with the menu bar, and the toggle stands in the column in their place, on
  the line the open sidebar has it. The tiles start where they do under the lights.
  Test: SidebarIconsTests.withoutTheLightsTheToggleStandsInTheColumn
- No address shows in the column at rest. ⌘L there → the address opens in the command bar on the window, as with
  the sidebar hidden. Widened, the column has the address: a click on it or ⌘L edits it where it is, the command
  bar opening over that address as it does over a split's, and the column stays widened while that bar is up
  (owner decision, #1010).
  Test: SidebarIconsTests.widenedTheAddressIsEditedInPlace

## Tiles
- In the docked sidebar's order: the favorites (and Pinned tabs as tiles, under their line), a hairline, the pinned
  pages, a hairline where the Tabs label is, the + (New Tab) where New Tab sits (none with New Tab row off,
  specs/tabs.md), then the tabs. A section with nothing in it has no tile and no hairline. Nor is there one right under the lights, with only tabs to show, scrolled or not.
  Test: SidebarIconsShots.shotsAndTileGeometry
  Test: SidebarIconsTests.theTilesStartRightUnderTheLights
  Test: SidebarIconsTests.aScrolledColumnHasNoLineAtItsTop
- Every row the docked sidebar shows has a tile, and nothing else does: a folded pinned section, a folded tab's tabs
  and a shut folder's pages stay out as there. Nesting isn't drawn; nested tabs follow their tab in order. The space's
  name, Clear and what's playing aren't in the column.
  No test yet.
- The tab you're on → its tile has the selected row's card, the same fill and ink. Under the pointer → the hover wash;
  pressed → the press. A loaded pinned page or favorite → the open wash its row or tile has. Nothing is faded, ringed
  or marked for being loaded, asleep or not loaded.
  Test: SidebarIconsTests.tilesAreSquareInOneColumnAndASplitStacksItsPages
- A page playing sound → the speaker badge on its icon; Developer Mode → its chip, as on a row.
  No test yet.
- A page using the camera or microphone → that device's chip on its icon, in the orange of a row's dot, while no
  speaker has the place.
  Test: RowCaptureDotTests.anIconWithoutATitleHasTheDevicesChip
- A folder or a group of tabs → one tile with its icon. A click opens or shuts it, as its row; open, its pages follow
  as tiles. Resting on a shut folder brings the whole sidebar out over the column, then its row's rest its panel (#671).
  No test yet.
- A split or tile group → one tall tile, a square per page stacked in the group's order, `Sidebar.foldedGap` apart
  as tiles are with a hairline in the middle of the gap, on one fill (#1028): a closed split favorite's while you're
  on another tab, the hover wash over all of it under the pointer. Click a part → that page. The part you're on has the hover wash under it inside the selected card.
  Test: SidebarIconsTests.tilesAreSquareInOneColumnAndASplitStacksItsPages
  Test: SidebarIconsTests.aSplitRestsOnOneFill
- A split favorite or a pinned tile's split → stacked the same way in the column: a square per page in the group's
  order, each icon at a tab's size, a hairline between, and each page's × on its own square.
  Test: FavoriteGroupTileTests.foldedASplitsTileStacksASquarePerPage
- Click a tile → that page, as its row; middle-click → closes or unloads it, as its row.
  Test: SidebarIconsTests.aMiddleClickOnATabsTileClosesIt
- No ×, ⌘ number or chevron shows on a tile: its row in the whole sidebar out over the column has them.
  Test: SidebarIconsTests.tilesAreSquareInOneColumnAndASplitStacksItsPages

## Widened (#1010)
- With titles visible, moving the pointer over a row keeps the chosen width on either side.
  Test: SidebarIconsTests.hoveringKeepsTheChosenTitleWidth
- The pointer on the icon-only column, anywhere but its edge → the column widens over the page to the sidebar's width at
  once, with no wait and whatever the pointer's speed (owner decision, #1010). One step: no card or row comes
  first. It takes 0.18 s out and 0.16 s back, on the drawer's curve (`Tokens.Motion.columnWiden`, `columnTuck`).
  Test: SidebarIconsTests.thePointerOnTheColumnWidensItAtOnce
  Test: SidebarIconsTests.theEdgeTakesThePointerAndBringsNothingOut
- Nothing moves (owner decision, #1010). Widened, it is the column with names: the same items in the same order,
  each icon exactly where its tile had it, its title beside it where a row's title starts. A row is as tall as a
  tile and the hairlines stay where they are. A favorite is a row in the column's order, not the grid. No space
  name or other row comes in among them. The lights (in full screen, the toggle), the space key
  and Downloads stay where the column has them. The pointer is on the same item as before, now with its name. The list is scrolled where it was.
  Test: SidebarIconsTests.wideningMovesNothing
  Test: SidebarIconsTests.theColumnComesBackScrolledWhereItWas
  Test: SidebarIconsShots.stateShots
  Test: SidebarIconsShots.settingShots
- A split or tile group widened → one row on one fill with a line a page, in the group's order, a hairline between
  from the row's inset to its end, growing and shrinking with the edge as the fills do: each page's icon where the column has it and its own title beside it, in the row's font and ink,
  never one name for the lot. The pointer on a page's line → that page's own × at the row's end, where a row has
  its ×; a click on a line goes to that page (owner decision, #1010).
  Test: SidebarIconsTests.aWidenedSplitHasALineAPage
  Test: SidebarIconsTests.aSplitMadeWhileWidenedHasALineAPage
  Test: SidebarIconsTests.aGroupFoldedFromTheOpenSidebarHasARowsClose
- ⌘ held while widened → each row's number at its end, a split's on the line of the page it opens; back to the column,
  they're gone.
  Test: SidebarIconsTests.widenedASplitHasItsNumber
  Test: SidebarIconsTests.tuckedTheTilesKeepNoNumbers
- The pointer on the widened list, with tabs to clear → Clear at the end of the hairline above the tabs, working as in
  the open sidebar; the hairline stops short of it and no row moves. On the right the rows are mirrored, so it's at
  their left end (owner decision, #1010). It is as high as the gap it's in and all of it shows, under pinned pages,
  right under the favorites, and with neither.
  Test: SidebarIconsTests.widenedClearStandsAtTheHairlinesEnd
- Beside the lights, the open sidebar's top row and address, where the open sidebar has them (owner decision): the
  toggle right after the lights, Back, Forward and Reload at the far end, all on the first light's line, then the
  address, from the column's edge to the sidebar's inset. Back, Forward, Reload, the address's height and the first
  light's line are the same open and widened, and the tiles below keep their places. The address is the open sidebar's own, working as there (a click
  edits it, Site Controls and the rest).
  Test: SidebarIconsTests.wideningMovesNothing
  Test: SidebarIconsTests.besideTheLightsTheRowsAreWhereTheOpenSidebarHasThem
- Back, Forward, Reload and the toggle are the open sidebar's own buttons, each only its own size to point at and
  press: their tips, Back's and Forward's pages on a right-click or hold, the toggle's Open, Folded and Hidden, dimmed
  when they can't be pressed, Reload a Stop while the page loads. A press between them moves the window. Tab goes
  through them in reading order, then the address, then the tiles.
  Test: SidebarIconsTests.besideTheLightsTheButtonsAreTheOpenSidebars
- The pointer resting on the address's buttons or a row's × in the widened column → their tips, as in the open sidebar.
  What has its name beside it doesn't say it again: a favorite's tip is only why its page isn't loaded, or that it's in
  Developer Mode, and the foot's buttons have none.
  Test: SidebarIconsTests.widenedTheButtonsHaveTheirTips
- In full screen, with no lights, the toggle stays where the column has it; Back, Forward and Reload come at the far
  end of its row, and the address under them across the sidebar, as in the open one.
  Test: SidebarIconsTests.withoutTheLightsTheToggleStandsInTheColumn
- At the foot the space you're in, Zigzag Mini while Minis are open, and Downloads are rows, as every item is: the
  button where the column has it, as far from the next as the tabs are, the whole row pressing it, with a row's hover fill, height and shape, and its button's own
  menu on a right-click. The space is named in a row's ink, Zigzag Mini and Downloads in the quiet ink.
- Every name's caps are centered on its icon (`Label.centeredY`), and every name starts at one line: tabs, a split's
  pages, favorites and the foot's rows alike, mirrored on the right (#1028).
  Test: SidebarIconsTests.widenedNamesSitOnTheirIconsAndStartAtOneLine
  Test: SidebarIconsTests.widenedTheFootsButtonsAreNamedRows
- On either side, a split page's speaker and a live folder's chip stay on their icon's corner, a shut live folder with
  new pages has its dot beside the chevron, and a pinned tab that wandered off has its slash between its two names,
  gone with them on the way back.
  Test: SidebarIconsTests.widenedTheMarksStayOnTheirIcons
  Test: SidebarIconsTests.aLiveFoldersDotIsBackAsTheColumnWidens
  Test: SidebarIconsTests.widenedAMovedOnRowsSlashGoesWithItsNames
  Test: RowHoverTests.aMovedOnPinnedRowsSlashStandsBetweenItsNames
  Test: RowHoverTests.aMovedOnPinnedRowHasItsSlashAgainAfterFolding
- It stands on the window's own ground, the very surface the column stands on at rest (owner decision, #1010): no
  glass, tint or other layer is made, shown, faded or swapped under it, so its ground is the same on the
  first frame as on the last. The page's cards and the bars over them are cut back to its edge instead, rounded
  there as beside the open sidebar, and only that edge travels, out and home, from where it is if turned round mid-way, with
  no restart or jump; the pointer back on the column turns it round. The sidebar is laid out wide before the edge moves and until it's
  home. With Reduce Motion it fades. The page doesn't move, reflow or dim. The window's glass is under all of it,
  as under the open sidebar, from before the edge sets off until it's home again, whatever the page's edges or the
  bar, so what's behind the window reads through it no more than through the open sidebar (#1028).
  Test: SidebarIconsTests.theWidenedColumnHasTheGlassUnderAllOfIt
  Test: SidebarIconsShots.glassShots
  Test: SidebarIconsShots.widenStrips
  Test: SidebarIconsTests.itSlidesOutAndBackSmoothly
  Test: SidebarIconsTests.outAndBackInMidWayItTurnsRoundFromWhereItIs
  Test: SidebarIconsTests.withReduceMotionItOnlyFades
- As the column widens and tucks back, the selected row's shadow stays at its edge. Its fill never flashes darker.
  Test: SidebarIconsTests.theSelectedRowsShadowStaysAtItsEdge
- Over the empty card of a space with no page open, the sidebar and the card are the same ground, so the widened
  sidebar's edge is drawn: a hairline and a soft shadow on the card's side, the ones the hidden sidebar's card has over
  the page. Both follow the same rounded corners as a loaded page. They travel with the edge, coming as it sets off and gone as it's home, light or dark as the window is,
  stronger with Increase Contrast, mirrored on the right. Beside a page there is nothing, one still loading and an error
  page too: its card's own rounded edge is there. A page opened while the sidebar is out → they fade.
  Test: SidebarIconsTests.overTheSpacesSurfaceTheWidenedEdgeIsDrawn
  Test: SidebarIconsShots.edgeShots
- Going back, the edge sets off at once, and each name, the address and the buttons beside the lights fade as it does: each gone
  before the edge reaches it, in two fifths of the edge's time at most. No name is ever cut by the edge. Row and
  tile fills wider than the column, and the address's field, end round, the rows' inset short of the edge, all the way out and back, so they
  are the tiles when the column is laid out and nothing vanishes on the last frame (owner decision, #1010). The lines
  between them land at the column's length too.
  Test: SidebarIconsTests.goingBackTheNamesAreGoneBeforeTheEdgeReachesThem
  Test: SidebarIconsTests.theWayBackEndsWhereTheColumnHasThings
  Test: SidebarIconsShots.tuckStrips
- Off it, over the page → back to the column at once, with no wait (owner decision, #1010), whichever window has the
  keys; a press on the page that comes first doesn't keep it out.
  Test: SidebarIconsTests.leavingFoldsItBackAtOnceAndTheColumnIsThere
  Test: SidebarIconsTests.thePointerLeavingSendsItBackWithNoWait
- Out with nothing holding it and the pointer away → back by its own look at the pointer, with no event to prompt
  it, the window in front, behind or out of sight: a menu, drag, panel or edit that ends with the pointer away lets
  it go (#1028). What holds it is written to the Mac's log while it does.
  Test: SidebarIconsTests.theWatchSendsItBackOnItsOwn
- What holds it is asked of what is there at each look, never remembered: a drag of its edge or a row carried holds it
  only while a button or a finger is down, whatever became of the release, and fingers set down on it keep it from
  widening only for half a second after they were last heard of (#1028).
  Test: SidebarIconsTests.anEdgeDragNeverWedgesTheColumn
  Test: SidebarIconsTests.aReleaseLostUnderTheTitleBarLeavesTheNextPressWhole
  Test: SidebarIconsTests.aScrollWhoseEndIsLostLeavesTheColumnWidening
  Test: SidebarIconsTests.aDropThatMakesASplitHoldsNothing
- Any use at all, in any order (pointer moves, clicks, middle-clicks, ×s, tab switches, splits, menus, carries, the
  address edited in place, the window's key, space switches, forms, ⌃S, the closed form, edge drags and menus whose
  release is lost, drops that make a split, the window out of sight), left and right, light and
  dark → once it settles: widened exactly while the pointer is on it or something holds it; at rest no name, cut or
  mask left and the column's own frame; exactly the page you're on drawn selected; at most one thing hovered, and
  only under the pointer, which the column reads as it widens, tucks and settles, not from a missed tracking event;
  no hover card without its row hovered (#1028).
  Test: SidebarIconsFuzzTests.randomUseLeavesTheColumnAsItsInputsSay
- On its way back the sidebar takes a press only where its edge still shows it. A press past the edge is the
  page's, and the column is there at once.
  Test: SidebarIconsTests.aPressPastTheEdgeOnItsWayBackIsThePages
- A row or a favorite carried from it holds it out, by the mouse or a finger.
  Test: SidebarIconsTests.aCarriedFavoriteHoldsItOut
- The Whole Screen while it's widened → the column tucked and the page whole, there and after.
  Test: SidebarIconsTests.theWholeScreenLeavesThePageWhole
- A page sliding between spaces keeps its own rounded clip (#649); the cut comes once the slide is over.
  Test: SidebarIconsTests.thePagesOwnMaskStays
- A docked Mini the widened column stays clear of is left showing; one it would lie over steps aside as for the
  hidden sidebar.
  Test: SidebarIconsTests.aDockedMiniClearOfTheColumnIsLeftAlone
- Only rows in sight, whole or in part, travel with the edge.
  Test: SidebarIconsTests.onlyRowsInSightTravel
- A click on a tile → its page at once, as always, the column widening under the pointer as it does; clicks, the
  keyboard, drags and menus work while the edge travels.
  Test: SidebarIconsTests.aClickOnATileActsAtOnce
- After any click in it (a tab, a split's page, a favorite, a pinned tab, a ×, a middle-click, one while it still
  widens, one with a row's hover card out), on either side, it is as before: off it, the column rests exactly, with no
  name, ×, cut or card left over the page; back on it, it widens again and the page is cut back to its edge (#1028).
  Test: SidebarIconsTests.aClickInTheWidenedColumnLetsItWidenAgain
  Test: SidebarIconsTests.aClickWithTheCardOutLetsItWidenAgain
- Press a row's × and hold as long as you like → the × stays under the pointer, and letting go on it closes the tab: the
  one you're in, one behind it, one playing sound, with its hover card out or not, and however late a busy Mac brings
  the press.
  Test: SidebarIconsTests.theCloseButtonClosesAWidenedRow
- A row that slides under a pointer that keeps still is the row pointed at, a split's × on the page there; one scrolled
  out of sight never is.
  Test: SidebarIconsTests.aSplitThatSlidUnderThePointerHasItsClose
  Test: SidebarIconsTests.whatIsOutOfSightOrCarriedIsNotHovered
- Middle-click a row on its × or its speaker → as anywhere else on the row.
  Test: SidebarIconsTests.aMiddleClickOnARowsButtonClosesTheTab
- Click the name of Downloads or Zigzag Mini at the foot while its panel is out → the panel closes, as from its button.
  Test: SidebarIconsTests.aPressOnAFootRowsNameIsOnItsButton
- Widened, a row is the open sidebar's row: rest on it as long as there (`Motion.previewDelay`) → its page's hover
  card beside the sidebar; click, ×, middle-click, menu, drag and drop as there. A menu from it, a drag from it, a
  name typed in it and a panel from it (a folder's, Downloads, Site Controls) keep it widened until they're done, as
  they keep the hidden sidebar out. Its edge is the edge: a drag there sets the sidebar's width.
  The first row the pointer comes to, a tile until then, as any other.
  Test: SidebarIconsTests.theCardComesBesideTheSlideOut
  Test: SidebarIconsTests.theFirstRowPointedAtShowsWhatItHas
  Test: SidebarIconsTests.aMenuOrADragFromTheSidebarKeepsItOut
  Test: SidebarIconsTests.theSlideOutsRowIsTheRowCloseMiddleClickAndClick
  Test: SidebarIconsTests.aPressOnTheSlideOutLandsThroughTheWindow
  Test: SidebarIconsTests.aFoldersPanelOpensBesideTheSlideOutAndKeepsItOut
- Its toggle → as ⌃S: the whole sidebar opens, docked (owner decision, #1028).
  Test: SidebarIconsTests.theToggleOutOverTheColumnIsControlS
- The command bar opening → it goes back to the column: the bar is on the window.
  Test: SidebarIconsTests.theCommandBarSendsItBack
- Keyboard focus onto a tile → it widens at once, the focus on the same item; the focus leaving the sidebar lets it
  go back.
  Test: SidebarIconsTests.keyboardFocusOnATileBringsItOut
  Test: SidebarIconsTests.keyboardFocusOnAFavoriteOrPinnedTileBringsItOut
- Folding, unfolding or hiding while it's widened → it goes with nothing left over the page, and the new form shows.
  Test: SidebarIconsTests.theSlideOutGoesAsTheFormChangesAndVoiceOverReadsTheTile
- Rename (in a menu, or a new folder from the space key's menu) → it widens and the name is typed in the item's row,
  which stays while you type; a split's page on its own line.
  Test: SidebarIconsTests.renamingFoldedTypesInTheWholeSidebarsRow
  Test: SidebarIconsTests.renamingASplitsPageFoldedTypesOnItsLine
- A finger → a tap on a tile acts on it and widens nothing; a hold opens its menu and moves it as on a row (#1004).
  Test: SidebarIconsTests.aFingerNeverBringsItOut
- Not while a panel is out over the page (Downloads, Site Controls, the command bar and the like), a menu is open, a
  mouse button is down or the lists slide between spaces.
  Test: SidebarIconsTests.downloadsGoToTheColumnsButtonAndOpenBesideIt
- Sidebar on the right → it widens leftward over the page as the left one's mirror image: each row with its icon
  at its trailing end, exactly where the column has it, and its title before it; the lights, the space key and
  Downloads where the column has them; the address from the card's inset to the column's edge, and over it the toggle
  next to the column and Back, Forward and Reload at the far end, in that order from the left as everywhere.
  Test: SidebarIconsTests.wideningMovesNothing

## Names
- The pointer onto the foot (the space key, Downloads, Zigzag Mini) or, in full screen, the toggle, until the column widens → a label beside the column with its name alone,
  Zigzag's own drawn capsule on the panel material, centered on it, `Space.x2` from the column's edge on the page's
  side. It shows at once and moves at once; it goes when the pointer leaves the column. Never the system's tooltip.
  Test: SidebarIconsTests.theFootIsNamedByItsNameAlone
- No label while a hover card, the folder panel, a menu or a panel is up, while a mouse button is down or while the
  lists slide between spaces.
  No test yet.

## Spaces
- The column's ground is the space's color, glass or picture, as the window's.
  Test: SidebarIconsShots.shotsAndTileGeometry
- At the column's foot: the space you're in on a tile like the others, its icon as in the bottom bar, or for a space
  without one its name's first letter, capitalized, at the icon's size in the label color; then Downloads in the corner, where its stand-in sits with the sidebar hidden. Click it → a menu of your spaces, each with its icon, name and ⌃ key, the one you're in
  with its icon and name in the accent and no check (owner decision, #1028), then what the + adds (New Tab, New Folder,
  New Space); right-click → that space's own menu. Not in a private window. Every item's icon and name start at the
  menu's usual inset, with no check column, and its ⌃ key is at the end, which nothing covers.
  Test: SidebarIconsTests.theSpaceKeyListsTheSpacesWithTheOneYoureInChecked
  Test: SidebarIconsTests.aSpaceWithoutAnIconShowsItsFirstLetter
  Test: SidebarIconsTests.theSpaceMenuMarksTheOneYoureInInTheAccent
  Test: SidebarIconsShots.spaceMenuShots
- A private window's sidebar folded and opened again → still no + at its foot.
  Test: SidebarIconsTests.aPrivateWindowsSidebarOpensAgainWithoutThePlus
- ⌃1–⌃9 and ⌥⌘← / ⌥⌘→ → as always; the column shows the new space's tiles.
  No test yet.
- ⌃ held, widened too → no space numbers: the column has only the key of the space you're in.
  Test: SidebarIconsTests.widenedNoSpaceNumbersShow
- Swipe sideways on the column, two fingers on the trackpad or one on a touch screen → the space swipe as on the
  sidebar, with the column as the sidebar: each space's tiles slide inside the column, clipped to it; the lights
  stay put; the page card slides as it does today; the space key gives way to the next space's as far as the
  fingers have brought it, and on landing fades the rest of the way with the tiles. The landing hands over as the
  sidebar's does (#736): the column and its glass keep their frame and no shadow jumps.
  Test: SidebarIconsTests.aSwipeOnTheColumnSlidesItsTilesAndLandsWithNoStep
  Test: SidebarIconsTests.aSwipeLandsTheColumnsGapsAsTheyWere
- Swipe with the column widened → the page and its picture stay behind the rounded edge as the swipe lands,
  including while a sleeping tab wakes. The picture follows the edge back when the pointer leaves.
  Test: SpaceSwitchLookTests.aLandingKeepsTheWidenedSidebarClearWhileThePageLoads
- A sideways scroll anywhere on the column (a tile, a gap, the space key, its edge) → the space
  swipe; over the page, not.
  Test: SidebarIconsTests.scrollsInTheColumnReachTheSpaceSwipe

## Dragging
- Drag a tile, from the column at rest or from its row in the sidebar out over it → it moves as its row would: among
  its section, across a hairline into another, onto the favorites, onto a folder tile's middle into that folder and
  out of it again, onto another tile's middle into a split, out over the page, onto another window, or off every
  window for a new one; a favorite carried among the tabs becomes a tab. The tile stays faint in its place and a line
  across the column marks the drop. No nesting from the column.
  Test: SidebarIconsTests.aTileDragsAsItsRow
  Test: SidebarIconsTests.aTileCarriedOntoTheFavoritesBecomesOne
  Test: SidebarIconsTests.aTileCarriedAmongThePinnedIsPinned
  Test: SidebarIconsTests.aTileGoesIntoAFolderAndOutOfIt
  Test: SidebarIconsTests.aTileGoesToAnotherWindow
  Test: SidebarIconsTests.aTileLetGoOffTheWindowMakesANewOne
  Test: SidebarIconsTests.aFavoriteCarriedIntoTheTabs
- A tab held or let go over the foot → it stays in its space; a favorite goes back to its place. The column stays in its
  own space: the open sidebar's space keys aren't there to take anything.
  Test: SidebarIconsTests.aTabLetGoOverTheFootStaysInItsSpace
  Test: SidebarIconsTests.aFavoriteLetGoOverTheFootGoesBackToItsPlace
- Moving the pointer across while carrying a tile, at rest or widened → it goes where the rows either side of the line
  put it, never under a tab, or into a group or folder, that ends above the line and that it wasn't in. At the end of
  its own tab's run, group or folder it stays there, until a step left takes it out as in the open sidebar.
  Test: SidebarIconsTests.aDriftInTheColumnNestsNothing
  Test: SidebarIconsTests.aDriftBelowAFolderInTheColumnStaysOutOfIt
  Test: SidebarIconsTests.aStepLeftInTheColumnTakesAPageOutOfItsFolder
  Test: TabDropTests.inTheFoldedColumnMovingAcrossNestsNothing
  Test: PinnedDropTests.inTheFoldedColumnAFoldersEndKeepsOnlyItsOwn
- A page carried onto a tile's middle → the tile lights its upper or lower part, where the page would stack, not a
  side of it; above the tile's middle it comes first, below it last.
  Test: SidebarIconsTests.theDropPartFollowsTheStack
  Test: SidebarIconsTests.widenedTheDropPartIsStillTheUpperOrLowerOne
  Test: FavoriteGroupTileTests.foldedASplitsTileStacksASquarePerPage
- A link, a tab from another window or a page from the bar dropped on the column → as on the sidebar's list.
  No test yet.

## Menus
- Right-click a tile → its row's menu, whole; a folder tile → the folder's menu; a split part → that part's menu; the
  column's empty space → the sidebar's empty-space menu. Right-press slides through them as on the sidebar.
  No test yet.

## Layouts
- Sidebar on the right → the column is the left layout's mirror image, as the docked sidebar is: on the window's right,
  labels, hover cards and the folder panel opening left of it.
  Test: SidebarIconsTests.onTheRightTheColumnIsTheMirrorImage
- The bar above the page → it starts at the column's edge, as at the docked sidebar's.
  Test: SidebarIconsTests.withTheBarAboveThePageTheBarKeepsTheLightsAndButtons
- A page with The Whole Screen → the column goes out of the way as the sidebar does, and comes back as it was.
  Test: SidebarIconsTests.theWholeScreenPutsTheColumnAway
- Pointer at the window's edge, or a finger in from it → the full sidebar doesn't slide out over the page; the column
  is already there.
  Test: SidebarIconsTests.thePointerAtTheEdgeBringsNothingOut
- The sidebar from the screen edge → unchanged: the full list in its panel, whatever the window shows.
  No test yet.
- What's playing → the mini player floats, as with the sidebar hidden. An update card floats beside the column.
  No test yet.
- Downloads → a download flies to the column's own Downloads button, and the panel opens beside the column, its foot
  on the button's, never over the column.
  Test: SidebarIconsTests.downloadsGoToTheColumnsButtonAndOpenBesideIt
  Test: SidebarIconsShots.panelShots
- Zigzag Mini open → its button (#304) right above Downloads in the column, the space key above it; its list opens beside the column as Downloads' does. None open → the foot as without it.
  Test: SidebarIconsTests.theMiniButtonStacksOnDownloadsInTheColumn
- An AI app starting or stopping in the background → nothing at the foot moves.
  Test: SidebarIconsTests.theFootStaysAsTheSpacesReload
- The bookmarks bar with no bar above the page → it starts past the column, its first chip in it.
  Test: SidebarIconsTests.theBookmarksBarStartsPastTheColumn
- The column's empty space below its tiles → as the sidebar's: drag it to move the window, double-click it as there.
  Test: SidebarIconsTests.theColumnsEmptyFootIsTheSidebarsToo
- The Getting started tour → the whole sidebar first, which its steps point at.
  No test yet.

## Accessibility
- The column is the sidebar. Each tile says what its row says (name, selected, pinned, playing, Developer Mode,
  asleep); a folder tile says its name and that it's a folder; a split says its pages; the space key says the
  space's name and that it shows your spaces.
  Test: SidebarIconsTests.theSlideOutGoesAsTheFormChangesAndVoiceOverReadsTheTile
- The sidebar's keys (⌥⌘↓ / ⌥⌘↑, ⇧⌘] / ⇧⌘[) → the same rows in the same order, folded or not. ⌘ held shows no numbers
  on the tiles.
  No test yet.
