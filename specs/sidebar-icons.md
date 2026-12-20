# Sidebar folded to icons

The sidebar's narrowest width (#737): dragged narrower than its narrowest, the sidebar folds to a column of icons; further
in, it hides. No setting: it's the sidebar's width. Folded, the sidebar is shown, docked, only narrow: whatever asks
whether the sidebar is there gets yes; what needs the whole sidebar (its address, the space's name, the video's dock,
the update card, the tab numbers) treats the column as without it.
  Test: SidebarIconsTests.foldedIsTheSidebarShownNarrow

## Width
- Drag the sidebar's edge in → down to its narrowest (`Metric.sidebarMinWidth`) it narrows as before; past halfway from
  there to the column, it snaps to the column; past half the column, it hides, as dragging it closed does today. Back
  out in the same drag → the column again, then past halfway to the narrowest the whole sidebar at its narrowest, which
  keeps growing with the pointer. Folded or hidden by a drag, the sidebar keeps the width it had. No haptic, as today.
  Test: SidebarIconsTests.aDragNarrowerFoldsThenHidesAndBackOutComesBack
  Test: SidebarIconsTests.theThresholdsAreHalfwayBetweenTheWidths
- Drag the column's edge out → past halfway to the narrowest, the whole sidebar at its narrowest; in past half the
  column → hidden. Every step of a drag follows the pointer: the width it points at, or the snap it's past, never a
  step it skips or a stretch where nothing answers; a drag started while the sidebar still slides works the same.
  Test: SidebarIconsTests.aDragNarrowerFoldsThenHidesAndBackOutComesBack
  Test: SidebarIconsTests.aDragFollowsThePointerThroughEveryWidth
  Test: SidebarIconsTests.aDragStartedWhileTheColumnStillSlidesWorks
- The edge is one strip the window's height, the same width and cursor whole or folded, left or right, with the bar
  above the page or without: a press anywhere on it drags the edge, under the title bar too, beside the folded
  column's stacked lights included, and never moves the window; no tile, card or name takes it there (a peeking row
  out over it is the row's). The rest of the title bar still moves and zooms the window.
  Test: SidebarIconsTests.theEdgeIsOneFullHeightStripWholeOrFolded
  Test: SidebarIconsTests.theEdgeUnderTheTitleBarDragsTheEdgeNotTheWindow
- Double-click the column's edge → the whole sidebar again at its usual width, as a double-click on the whole sidebar's
  edge puts it back to that width. Under the title bar, a double-click zooms the window as there.
  Test: SidebarIconsTests.doubleClickingTheColumnsEdgeShowsTheWholeSidebar
- View › Fold Sidebar to Icons → folds it, as the drag does; while folded it reads Show Full Sidebar and brings back
  the whole sidebar at its width. Only while the sidebar shows; no key of its own.
  Test: SidebarIconsTests.theViewMenuFoldsAndShowsTheWholeSidebar
- ⌃S, View › Hide Sidebar and the toggle → hide the sidebar, whole or folded; again → it comes back as it was left: the
  column if it was folded, the whole sidebar at its width if not. The menu item reads Hide Sidebar while either shows.
  Test: SidebarIconsTests.controlSHidesAndBringsItBackAsItWas
- Folded or not is each window's own, kept with it as its width and hidden are, and comes back with the window. A new
  window folds as the window it opens from; with none, as the last drag left a sidebar.
  Test: SidebarIconsTests.eachWindowKeepsItsOwnAndANewOneTakesTheLastDrag
- Hidden, by a drag, ⌃S, the menu or the toggle → the window's edge brings the floating sidebar out only once the
  pointer has left the edge and come back, so the pointer that hid it doesn't bring it straight out. Folded, the edge
  brings nothing out. Hidden from the column, the edge brings out the whole floating sidebar, as hidden from the
  whole sidebar; ⌃S from there brings back the column, docked. Never the column and the floating sidebar at once.
  Test: SidebarIconsTests.hiddenTheEdgeWaitsForThePointerToLeaveAndComeBack

## Size
- The column is `Sidebar.iconColumn` on both sides of a favicon: 40 points at Medium, following Sidebar size. Every
  icon in it sits on the docked sidebar's icon column, so folding moves nothing sideways.
  Test: SidebarIconsTests.theColumnSitsOnTheIconColumn
- A tile is the column less `Sidebar.edge` each side (28 points at Medium), square, `Sidebar.rowRadius` corners, the
  favicon in its middle, `Sidebar.rowGap` between tiles.
  Test: SidebarIconsTests.tilesAreSquareInOneColumnAndASplitStacksItsPages
  Test: SidebarIconsShots.shotsAndTileGeometry
- Folding → the column is in place at once and the page's card glides to its edge on the hide slide's duration and
  curve; unfolding, the whole sidebar is in place at once and the card glides back. Hiding the column or showing it
  again → it slides out past the window's edge or in, as the whole sidebar does, the card gliding with it.
  No test yet.
- The favorites take at most half the column and scroll past that; the tiles below scroll between the top controls and
  the foot, which stay put, clipped there, never under them. Tiles that fit don't move at all, with no give at the
  ends; more than fit scroll as the sidebar's list does. Folded from a scrolled list, the tiles start in reach.
  Test: SidebarIconsTests.tilesThatFitDoNotScrollAndMoreScrollUnderTheButtons
  Test: SidebarIconsShots.overflowShot

## Top of the column
- Docked left or right, no bar above the page → the traffic lights stand one above the other at the column's top,
  close first, down its middle, the first on the line they have in the docked sidebar, the same step apart as side
  by side. The title bar's band is only as wide as the column, so the page beside it takes its clicks. Under them, a
  lights' gap down, the sidebar's toggle, then Back, Forward and Reload, each a toolbar button (`Sidebar.button`)
  right under the last.
  Test: SidebarIconsTests.theLightsStandOneAboveTheOtherInTheColumn
  Test: SidebarIconsTests.theTopHoldsTheLightsToggleAndThePagesButtons
- With the address bar above the page (Always or Autohide) → the lights, the toggle, Back, Forward and Reload are in
  the bar, as with the sidebar hidden, and the bar starts at the column's edge; the column starts with its tiles where
  the page starts.
  Test: SidebarIconsTests.withTheBarAboveThePageTheBarKeepsTheLightsAndButtons
- Full screen → nothing keeps room for the lights, which come down with the menu bar; the column starts with the
  toggle.
  No test yet.
- No address shows in the column. ⌘L → the address opens in the command bar on the window, as with the sidebar hidden.
  No test yet.

## Tiles
- In the docked sidebar's order: the favorites (and Pinned tabs as tiles, under their line), a hairline, the pinned
  pages, a hairline where the Tabs label is, the + (New Tab) where New Tab sits, then the tabs. A section with nothing
  in it has no tile and no hairline.
  Test: SidebarIconsShots.shotsAndTileGeometry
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
- A folder or a group of tabs → one tile with its icon. A click opens or shuts it, as its row; open, its pages follow
  as tiles. Resting on a shut folder brings out its panel (#671) beside the column, as from its row.
  No test yet.
- A split or tile group → one tall tile, a square per page stacked in the group's order with a hairline between, on
  one fill. Click a part → that page. The part you're on has the hover wash under it inside the selected card.
  Test: SidebarIconsTests.tilesAreSquareInOneColumnAndASplitStacksItsPages
- A split favorite or a pinned tile's split → stacked the same way in the column: a square per page in the group's
  order, each icon at a tab's size, a hairline between, and each page's × on its own square.
  Test: FavoriteGroupTileTests.foldedASplitsTileStacksASquarePerPage
- Click a tile → that page, as its row; middle-click → closes or unloads it, as its row.
  Test: SidebarIconsTests.aMiddleClickOnATabsTileClosesIt
- No ×, ⌘ number or chevron shows on a tile: its peeking row has them.
  Test: SidebarIconsTests.tilesAreSquareInOneColumnAndASplitStacksItsPages

## Peeking rows, labels and hover cards
- The pointer onto a tile with a row (a tab, a pinned page, a split, a folder or group) → that row peeks out over the
  page beside the column, where its labels go: the sidebar's own row as the full sidebar draws it, as wide as the
  sidebar is when shown whole, the row's height, fill, title, × and marks (a split's or group's parts, each title cut
  and faded as there, a × per page), on the panel material with its shadow, there at once with no motion; level
  with the tile's first icon (a split's or group's tile stacks its pages, and its row leads with the first). The
  column and the row are one place: on the row it stays, over the gap and the column's edge and the page too, and
  its × is in reach; only the column says which tile peeks, so going up or down along the row
  keeps it. It follows the pointer from tile to tile down the column as a menu's highlight does, and goes once the
  pointer has been off the column and the row a moment (`SidebarView.peekGrace`, 0.18 s), staying if it comes back.
  Off the row, the column's edge takes the pointer.
  Test: SidebarIconsTests.pointingAtATileBringsItsRowOutFromIt
  Test: SidebarIconsShots.peekShots
  Test: SidebarIconsTests.thePointerGoesFromTheTileAlongItsRowToItsClose
  Test: SidebarIconsTests.theEdgeTakesThePointerOffTheRow
- Not over a panel out over the page (Downloads, Site Controls, the command bar and the like): no row peeks over it,
  only what's really under the pointer, the column or the row, peeks. A tile with keyboard focus peeks its row too.
  The row out over the page is not read again by VoiceOver: the tile is.
  Test: SidebarIconsTests.downloadsGoToTheColumnsButtonAndOpenBesideIt
  Test: SidebarIconsTests.thePeekGoesAsTheFormChangesAndVoiceOverReadsTheTile
- A scroll of the column, a wheel's too → the row peeks for its tile as it moves, and goes once the tile is out of
  sight. Folding, unfolding or hiding → it goes.
  Test: SidebarIconsTests.thePeekFollowsItsTileAsTheListScrolls
- Rename (in a menu, or a new folder from the space key's menu) → the name is typed in the tile's peeking row, which
  stays while you type.
  Test: SidebarIconsTests.renamingFoldedTypesInThePeekingRow
- A folder's panel comes out beside its peeking row; the row stays while the pointer goes over to the panel.
  Test: SidebarIconsTests.aFoldersPanelKeepsItsPeekingRowAndOpensBesideIt
- The peeking row is the row: a click goes to its page (a part of a split, its part's), its × closes or unloads as the
  row's does with the row's undo, a middle-click closes, a right-click opens the row's menu, a drag carries the tile.
  A folder's opens and shuts it, and rest brings its panel out beside the row.
  Test: SidebarIconsTests.thePeekingRowIsTheRowClickCloseAndMiddleClick
- A press on the peeking row → nothing about it moves until it's let go, so a click on its × or body and a choice
  from its menu land there.
  Test: SidebarIconsTests.aPressOnThePeekingRowLandsThroughTheWindow
- A drag from the peeking row → its tile is carried as its row would be, up or down the column, onto the page for a
  split, onto the favorites, among the pinned, into a folder (its tile lights; no panel opens while carrying, as with
  a row) and out of one, into another window's column, or off every window for a new one; the row steps out of sight
  while it's carried. A favorite's tile carried down among the tabs becomes a tab, as in the full sidebar.
  Test: SidebarIconsTests.aTileDragsFromItsPeekingRow
  Test: SidebarIconsTests.aTileCarriedOntoTheFavoritesBecomesOne
  Test: SidebarIconsTests.aTileCarriedAmongThePinnedIsPinned
  Test: SidebarIconsTests.aTileGoesIntoAFolderAndOutOfIt
  Test: SidebarIconsTests.aTileGoesToAnotherWindow
  Test: SidebarIconsTests.aTileLetGoOffTheWindowMakesANewOne
  Test: SidebarIconsTests.aFavoriteCarriedIntoTheTabs
- Rest on the peeking row as long as on a row → the hover card comes out beside it, never over it or the column.
  Test: SidebarIconsTests.theCardComesBesideThePeekingRowAfterTheSidebarsRest
- The pointer onto something with no row (a favorite, New Tab, the space key, Downloads, a top button) → a label beside the column with its name alone, Zigzag's own drawn capsule on the panel material, centered
  on it, `Space.x2` from the column's edge on the page's side. It shows at once and moves at once; it goes when the
  pointer leaves the column. Never the system's tooltip.
  Test: SidebarIconsTests.thingsWithNoCardAreNamedByTheirNameAlone
- No label while a hover card, the folder panel, a menu or a panel is up, while a mouse button is down or while the
  lists slide between spaces.
  No test yet.

## Spaces
- The column's ground is the space's color, glass or picture, as the window's.
  Test: SidebarIconsShots.shotsAndTileGeometry
- At the column's foot: the space you're in on a tile like the others, its icon as in the bottom bar, or for a space
  without one its name's first letter, capitalized, at the icon's size in the label color; then Downloads in the corner, where its stand-in sits with the sidebar hidden. Click it → a menu of your spaces, each with its icon, name and ⌃ key, the one you're in checked,
  then what the + adds (New Tab, New Folder, New Space); right-click → that space's own menu. Not in a private window.
  The check goes first, in a column of its own, then the space's icon or first letter, its name, and its ⌃ key at
  the end, which nothing covers.
  Test: SidebarIconsTests.theSpaceKeyListsTheSpacesWithTheOneYoureInChecked
  Test: SidebarIconsTests.aSpaceWithoutAnIconShowsItsFirstLetter
  Test: SidebarIconsTests.theSpaceMenuChecksInFrontAndKeepsTheShortcutClear
  Test: SidebarIconsShots.spaceMenuShots
- ⌃1–⌃9 and ⌥⌘← / ⌥⌘→ → as always; the column shows the new space's tiles.
  No test yet.
- Swipe sideways on the column, two fingers on the trackpad or one on a touch screen → the space swipe as on the
  sidebar, with the column as the sidebar: each space's tiles slide inside the column, clipped to it; the top
  controls stay put; the page card slides as it does today; the space key gives way to the next space's as far as the
  fingers have brought it, and on landing fades the rest of the way with the tiles. The landing hands over as the
  sidebar's does (#736): the column and its glass keep their frame and no shadow jumps.
  Test: SidebarIconsTests.aSwipeOnTheColumnSlidesItsTilesAndLandsWithNoStep
  Test: SidebarIconsTests.aSwipeLandsTheColumnsGapsAsTheyWere
- A sideways scroll anywhere on the column (a tile, a gap, the space key, the top buttons, its edge) or on its peeking
  row → the space swipe; over the page, not.
  Test: SidebarIconsTests.scrollsInTheColumnReachTheSpaceSwipe

## Dragging
- Drag a tile → it moves as its row would: among its section, across a hairline into another, onto a folder tile's
  middle into that folder, onto another tile's middle into a split, out over the page, onto another window. The tile
  stays faint in its place and a line across the column marks the drop. No nesting from the column.
  No test yet.
- A page carried onto a tile's middle → the tile lights its upper or lower part, where the page would stack, not a
  side of it; above the tile's middle it comes first, below it last.
  Test: SidebarIconsTests.theDropPartFollowsTheStack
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
  No test yet.
- The sidebar's keys (⌥⌘↓ / ⌥⌘↑, ⇧⌘] / ⇧⌘[) → the same rows in the same order, folded or not. ⌘ held shows no numbers
  on the tiles.
  No test yet.
