# Bookmarks

The library of pages you keep for later, apart from pinned tabs and favorites, which stay as they are. Each profile
has its own, in two places as Chrome and Safari keep them: the Bookmarks Bar and Other Bookmarks, each holding
bookmarks and folders in your order.

## Bookmarking a page
- ⌘B, or Bookmarks › Bookmark This Page… → the page is bookmarked at once, and a panel at the top of the page shows its name and folder to change; Done, Return or Esc closes it, Remove takes the bookmark out again.
  Test: BookmarkEditorTests.commandBBookmarksAtOnceAndThePanelEditsIt
- ⌘B on a page that's already bookmarked → the same panel for that bookmark, never a second copy.
  Test: BookmarkEditorTests.aSecondCommandBEditsTheSameBookmark
- A new bookmark → goes in the folder you last put one in; at first in the Bookmarks Bar while the bar is shown, else in Other Bookmarks.
  Test: BookmarkStoreTests.aNewBookmarkGoesWhereTheLastOneWent
- The panel's folder menu → Bookmarks Bar, Other Bookmarks and every folder in them, inside ones indented under their folder, then New Folder… to name one in the folder chosen.
  Test: BookmarkEditorTests.theFolderMenuListsEveryFolder
- ⌘D and the star → still Pin Tab, as in pinning.md; pinning a page never bookmarks it, and bookmarking never pins it.
  Test: BookmarkEditorTests.pinningAndBookmarkingStayApart
- Bookmark This Page… on Zigzag's own pages (Settings, History, Bookmarks) or a new tab with no page → off.
  Test: BookmarkEditorTests.zigzagsOwnPagesAreNeverBookmarked

## The Bookmarks page
- ⌥⌘B, Bookmarks › Show Bookmarks or Show Bookmarks in the command bar → the Bookmarks page as a tab: the one this space has, or a new one.
  Test: BookmarksPageTests.showBookmarksReusesTheSpacesTab
- The page → the folders in a column on the left (Bookmarks Bar, Other Bookmarks, the folders in them, inside ones indented), and the chosen folder's folders and bookmarks on the right, in their order, each with its icon, name and address.
  Test: BookmarksPageTests.theListIsTheChosenFolderInItsOrder
- Words typed in its search → bookmarks from every folder with every word in the name or address, in any order, ignoring case, accents and full-width letters, each saying the folder it's in.
  Test: BookmarksPageTests.searchFindsEveryWordInEveryFolder
- A click on a bookmark → it opens in this tab; ⌘-click or ⌘Return → in tabs behind; a folder opens in the list, and Back to its folder is the folder above it in the column.
  Test: BookmarksPageTests.openingFollowsTheModifier
- ↑ and ↓ → choose the next or previous row, ⇧ adds the rows between, ⌘-click adds or takes one, ⌘A chooses every row shown.
  Test: BookmarksPageTests.theKeyboardChoosesRows
- Delete, or Delete in a row's menu → the chosen bookmarks and folders go, with what's in them, and a toast says how many with Undo; ⌘Z brings them back where they were.
  Test: BookmarksPageTests.deletingTakesTheChosenAndUndoPutsThemBack
- A row's right-click → Open in New Tab, Open in New Window, Open in Split View, Copy Link, Edit…, Delete; a folder's → Open All in Tabs, Rename…, Delete. Edit… asks for the name and address, Rename… for the folder's name.
  Test: BookmarksPageTests.aRowsMenuOffersWhatItCanDo
- Open All in Tabs → every bookmark in the folder and its folders opens in tabs behind, in order; past 10 it asks first.
  Test: BookmarksPageTests.openAllAsksPastTen
- New Folder → a folder named New Folder at the top of the folder shown, its name ready to change.
  Test: BookmarksPageTests.newFolderGoesAtTheTopReadyToRename
- Dragging rows → they move together to the line between two rows, or into a folder when let go on its middle row or on a folder in the column; a folder never goes into itself; one ⌘Z puts them back.
  Test: BookmarkStoreTests.movingKeepsTheirOrderAndUndoes
  Test: BookmarkStoreTests.aFolderNeverGoesIntoItself
- The page in a private window → it opens in a normal window instead, as Settings does.
  Test: BookmarksPageTests.aPrivateWindowOpensThePageInANormalOne
- The page → light or dark with the window, never darkened as a web page; with no bookmarks, the wordmark over one quiet line and Import Bookmarks….
  Test: BookmarksPageTests.thePageFollowsTheWindowAndSaysWhenItsEmpty

## The bookmarks bar
- Bookmarks › Show Bookmarks Bar (⇧⌘B) or Settings › Appearance › Bookmarks bar → a row with the Bookmarks Bar's bookmarks and folders on the window's frame, over the page and across its width, under the bar above the page when that's on. Off until turned on, and the choice is kept.
  Test: BookmarksBarTests.theBarIsOffUntilTurnedOnAndSitsOverThePage
- A bookmark in the bar → its icon and name, cut short past 160pt; a click opens it in this tab, ⌘-click or a middle-click in a tab behind, ⇧⌘-click in a tab in front.
  Test: BookmarksBarTests.aClickOpensByItsModifier
- A folder in the bar → a click opens its menu: its bookmarks, its folders as submenus, then Open All in Tabs.
  Test: BookmarksBarTests.aFolderOpensItsMenu
- More bookmarks than fit → the rest go in a » menu at the bar's end, in order.
  Test: BookmarksBarTests.whatDoesntFitIsInTheChevronMenu
- Drag a bookmark along the bar → it stays faint where it was, a line marks where it goes, and let go it moves there; a link, a tab or an address dropped on the bar is bookmarked there; one ⌘Z each.
  Test: BookmarksBarTests.dropsReorderAndBookmark
- A bookmark's right-click → Open in New Tab, Open in New Window, Open in Split View, Copy Link, Edit…, Delete; a folder's → Open All in Tabs, Rename…, Delete; the bar's empty space → Bookmark This Page…, Show Bookmarks, Hide Bookmarks Bar.
  Test: BookmarksBarTests.itsMenusOfferWhatTheyCanDo
- The Bookmarks Bar with nothing in it → one quiet line saying bookmarks put there show here.
  Test: BookmarksBarTests.anEmptyBarSaysWhatItsFor
- Full screen with the page edge to edge, or a page taking The Whole Screen → no bar; it's back after.
  Test: BookmarksBarTests.theBarStaysOutOfFullScreenPages
- A change anywhere → every window's bar shows it at once.
  Test: BookmarksBarTests.everyWindowsBarFollowsAChange
- The bar → light or dark and its fills from the space's frame, as the sidebar's rows are; icons on their own glyph line, names centered by their capitals.
  Test: BookmarksShots.theBarInEveryLayout

## The command bar
- Words typed in the command bar → up to three bookmarks with every word in their name or address, after open tabs and pinned pages, each saying Bookmark; Return opens it.
  Test: BookmarkStoreTests.theCommandBarFindsBookmarks
- Bookmark This Page… and Show Bookmarks → commands in the command bar, named as in the menu bar.
  Test: BookmarkStoreTests.theCommandBarOffersTheCommands

## Importing and exporting
- Import Bookmarks… in the Bookmarks menu or on the Bookmarks page → the browsers on this Mac that have bookmarks (Chrome and its kin, Safari, Firefox, Zen, Orion, Arc), then Choose File… for an HTML bookmarks file.
  Test: BookmarkImportTests.theChoicesAreTheBrowsersThenAFile
- Importing from a browser → its bookmarks bar comes into the Bookmarks Bar and the rest into Other Bookmarks, with its folders in its order; a toast says how many came.
  Test: BookmarkImportTests.aBrowsersBarComesToTheBarAndTheRestToOther
- Importing again → only what isn't there yet comes, nothing twice.
  Test: BookmarkImportTests.importingAgainAddsNothingTwice
- From Arc → each space's pinned tabs as a folder named after the space, their folders inside, and its favorites in an Arc Favorites folder.
  Test: BookmarkImportTests.arcsSpacesComeAsFolders
- An HTML bookmarks file → read as browsers export them, its toolbar folder into the Bookmarks Bar.
  Test: BookmarkImportTests.anHTMLFilesToolbarComesToTheBar
- Ten thousand bookmarks → read and put in off the main thread, and the window keeps answering throughout.
  Test: BookmarkImportTests.tenThousandBookmarksNeverStallTheWindow
- Export Bookmarks… → an HTML bookmarks file with the Bookmarks Bar as its toolbar folder, which browsers import and Zigzag reads back as it was.
  Test: BookmarkImportTests.anExportReadsBackAsItWas
- File › Import from Another Browser… → as before: bookmarks there still come in as a space of pinned tabs in folders.
  Test: ImportTests.goesIntoASpaceOfItsOwn

## Saving
- A change → written a moment later off the main thread, the whole file at once, so a crash leaves the last good copy; quitting writes what's waiting.
  Test: BookmarkStoreTests.writesAreWholeAndOffTheMainThread
- A bookmarks file that can't be read → set aside beside it, never written over, and Zigzag starts with empty bookmarks.
  Test: BookmarkStoreTests.anUnreadableFileIsSetAside
- Opening Zigzag → bookmarks are read off the main thread; a change made before they're in waits for them, so nothing is lost.
  Test: BookmarkStoreTests.aChangeBeforeTheReadWaitsForIt
- A search, the command bar or the bar over ten thousand bookmarks → answers in a few milliseconds.
  Test: BookmarkStoreTests.tenThousandBookmarksAnswerQuickly

## Private windows
- A private window → shows the bookmarks bar and opens bookmarks in itself, but adds, moves or removes nothing: no Bookmark This Page…, no Edit, Rename or Delete in the bar's menus, and drops on the bar do nothing. Nothing about it is written.
  Test: BookmarksBarTests.aPrivateWindowOnlyOpensBookmarks

## Profiles
- Each profile → bookmarks of its own; the bar, the page, the panel and the command bar show those of the profile the window's space is in.
  Test: BookmarkStoreTests.eachProfileKeepsItsOwn

## iCloud
- Bookmarks → stay on this Mac for now; Sync with iCloud doesn't carry them.
  No test yet.
- Later: syncing them needs a new CloudKit record type, deployed to iCloud's Production schema before the release that sends it.
  No test yet.
