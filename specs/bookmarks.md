# Bookmarks

The library of pages you keep for later, apart from pinned tabs and favorites, which stay as they are. Each profile
has its own, in two places as Chrome and Safari keep them: the Bookmarks Bar and Other Bookmarks, each holding
bookmarks and folders in your order.

## Bookmarking a page
- One obvious way to keep a page: the star and ⌘D pin it, as in pinning.md. Bookmarks are the quiet library beside it: "Pin" always means the sidebar and "Bookmark" the library, and where both are offered, Pin comes first.
  Test: BookmarkEditorTests.pinningAndBookmarkingStayApart
- Bookmarks › Bookmark Page…, Bookmark Page… right after Pin in a tab's or a pinned tab's right-click menu, in the bookmarks bar's right-click menu, or in the command bar → the page is bookmarked at once, and a panel at the top of the page shows its name and folder to change; Done, Return or Esc closes it, Remove takes the bookmark out again.
  Test: BookmarkEditorTests.bookmarkPageBookmarksAtOnceAndThePanelEditsIt
  Test: BookmarkEditorTests.theRowMenusOfferBookmarkPageAfterPin
- Return or Esc typed in another field while the panel is up (Find's) → that field's, and the panel stays.
  Test: BookmarkEditorTests.keysTypedInFindAreNotThePanels
- Esc typed in the panel with Find open too → the panel closes, and the next Esc closes Find.
  Test: BookmarkEditorTests.escClosesThePanelBeforeFind
- The command bar or another panel opened over the panel, or its window closed → the panel closes, what's in it kept.
  Test: BookmarkEditorTests.thePanelAndTheCommandBarTakeEachOthersPlace
  Test: BookmarkEditorTests.closingTheWindowKeepsWhatsInThePanel
- A site's permission question coming up while the panel is open → the panel stays, and the name you're typing goes on in it.
  Test: BookmarkEditorTests.aSitesQuestionLeavesThePanelAsItIs
- Bookmark Link… right after Pin Link in a page's right-click menu over a link → the link is bookmarked without opening it, named after its text, with the same panel.
  Test: PinLinkTests.bookmarkLinkIsNeverStoppedAsAPopUp
  Test: PinLinkTests.aLinkIsNamedAfterItsText
- Bookmark Page… → no keys of its own; Settings › Shortcuts can give it some. ⌘B stays the page's (Bold in Google Docs or Gmail); ⇧⌘B and ⌥⌘B go to a page that uses them first, and to the menu only when it lets them pass.
  Test: BookmarkEditorTests.theBookmarkKeysGoToThePageFirst
  Test: SettingsSearchTests.bookmarkPageCanHaveAShortcut
- Bookmark Page… on a page that's already bookmarked → the same panel for that bookmark, never a second copy.
  Test: BookmarkEditorTests.bookmarkingAgainEditsTheSameBookmark
- Bookmark Page… on a page with several bookmarks that differ after the # → the panel for the one with the page's own address, or the newest.
  Test: BookmarkEditorTests.aViewsOwnBookmarkIsTheOneShown
- A pinned page bookmarked, or a bookmarked page pinned → both work and stay apart: bookmarking never pins, pinning never bookmarks, removing one leaves the other, and the star shows only whether it's pinned.
  Test: BookmarkEditorTests.pinningAndBookmarkingStayApart
- A new bookmark → goes in the folder you last put one in; at first in the Bookmarks Bar while the bar is shown, else in Other Bookmarks.
  Test: BookmarkStoreTests.aNewBookmarkGoesWhereTheLastOneWent
- The panel's folder menu → Bookmarks Bar, Other Bookmarks and every folder in them, each named with the folders it's in ("Bookmarks Bar › Work"), then New Folder… to name one in the folder chosen.
  Test: BookmarkEditorTests.theFolderMenuListsEveryFolder
- Bookmark Page… on a Markdown, text, JSON or CSV file or an Office document from the web, which Zigzag shows in its own viewer → bookmarks the file's own web address; the same for its tab carried onto the bookmarks bar.
  Test: BookmarkEditorTests.aWebFileInAViewerIsBookmarkedAtItsOwnAddress
- Return or Esc in the open folder menu → Return picks the folder, Esc closes the menu, and the panel stays.
  Test: BookmarkEditorTests.theFolderMenuWorksFromTheKeyboard
- Bookmark Page… on Zigzag's own pages (Settings, History, Bookmarks) or a new tab with no page → off.
  Test: BookmarkEditorTests.zigzagsOwnPagesAreNeverBookmarked

## The Bookmarks page
- ⌥⌘B, Bookmarks › Show Bookmarks or Show Bookmarks in the command bar → the Bookmarks page as a tab: the one this space has, or a new one.
  Test: BookmarksPageTests.showBookmarksReusesTheSpacesTab
- The page → the folders in a column on the left (Bookmarks Bar, Other Bookmarks, the folders in them, inside ones indented), and the chosen folder's folders and bookmarks on the right, in their order, each with its icon, name and address.
  Test: BookmarksPageTests.theListIsTheChosenFolderInItsOrder
- The page too narrow for the column (640pt or less: half a split, a small window) → the name over the list is a button; its menu lists every folder, each named with the folders it's in, the one shown checked, and choosing one shows it in the list.
  Test: BookmarksPageTests.aNarrowPageKeepsItsWayBetweenFolders
- Words typed in its search → bookmarks from every folder with every word in the name or address, in any order, ignoring case, accents and full-width letters, each saying the folder it's in.
  Test: BookmarksPageTests.searchFindsEveryWordInEveryFolder
- Return in its search → the first bookmark found opens in this tab, also when it's pressed before the search has shown; ⌘Return opens it in a tab behind.
  Test: BookmarksPageTests.returnRightAfterTypingOpensTheMatch
- A click on a bookmark → it opens in this tab; ⌘-click, a middle-click or ⌘Return → in tabs behind; a click on a folder shows it in the list.
  Test: BookmarksPageTests.openingFollowsTheModifier
- ↑ and ↓ → choose the next or previous row, ⇧ and ⇧-click add the rows between, ⌘A chooses every row shown, Esc lets go.
  Test: BookmarksPageTests.theKeyboardChoosesRows
- After ⌘A has chosen the rows, from the empty search field, a button or a row → Delete and Esc act on every row chosen.
  Test: BookmarksPageTests.afterSelectAllDeleteAndEscActOnEveryRow
- Delete, or Delete in a row's menu → the chosen bookmarks and folders go, with what's in them, and a toast says how many with Undo; ⌘Z brings them back where they were.
  Test: BookmarksPageTests.deletingTakesTheChosenAndUndoPutsThemBack
- After the Delete key → the next row is chosen and has the keyboard, so Delete again, Return, ↑ and ↓ carry on from it.
  Test: BookmarksPageTests.deletingCarriesOnFromTheNextRow
- A bookmark changed while the page is open, on it or anywhere else → the list shows it and stays where it was scrolled, however long it is; the chosen rows stay chosen, and the keys carry on from the row that had the keyboard. The keyboard stays in the page beside it in a split, or in a panel, while you type there.
  Test: BookmarksPageTests.aChangeKeepsALongListsPlace
  Test: BookmarksPageTests.aChangeElsewhereLeavesTheKeyboardOnItsRow
  Test: BookmarksPageTests.aChangeLeavesTheKeyboardInThePageBeside
- A row's right-click → Open in New Tab, Open in New Window, Open in Split View, Copy Link, Edit…, Delete; a folder's → Open All in Tabs, Rename…, Delete. Edit… asks for the name and address, Rename… for the folder's name.
  Test: BookmarksPageTests.aRowsMenuOffersWhatItCanDo
- Open All in Tabs → every bookmark in the folder and its folders opens in tabs behind, in order; past 10 it asks first.
  Test: BookmarksPageTests.openAllAsksPastTen
  Test: BookmarksPageTests.openAllKeepsTheFoldersOrder
  Test: BookmarksPageTests.openAllKeepsTheOrderOfNewSitesOnTop
- Open All in Tabs from a bookmarks folder → one ⌘Z closes every tab it opened.
  Test: BookmarksPageTests.openAllIsOneUndo
- Several chosen bookmarks opened in tabs behind, from their right-click menu or with ⌘Return → in order, and one ⌘Z closes them.
  Test: BookmarksPageTests.openingSeveralChosenIsOneUndo
- New Folder → a folder named New Folder at the top of the folder shown, its name ready to change.
  Test: BookmarksPageTests.newFolderGoesAtTheTopReadyToRename
- Dragging rows → they move together to the line between two rows, or into a folder when let go on its middle row or on a folder in the column; a folder never goes into itself; one ⌘Z puts them back.
  Test: BookmarkStoreTests.movingKeepsTheirOrderAndUndoes
  Test: BookmarkStoreTests.aFolderNeverGoesIntoItself
- The page in a private window → it opens in a normal window instead, as Settings does.
  Test: BookmarksPageTests.aPrivateWindowOpensThePageInANormalOne
- The page → light or dark with the window, never darkened as a web page; with no bookmarks, the wordmark over one quiet line and Import Bookmarks….
  Test: BookmarksPageTests.thePageFollowsTheWindowAndSaysWhenItsEmpty
- The page → read under History's policy: only its own script runs and nothing loads from the network.
  Test: BookmarksPageTests.thePageRunsUnderItsPolicy

## The bookmarks bar
- Settings › Appearance › Show bookmark icons only, available with the bar on → each bookmark takes one icon’s width in every window. Tooltips, VoiceOver and the manager keep the names. Folders keep their labels. Turn it off to show names again.
  Test: BookmarksBarTests.iconsOnlyKeepsNamesInEveryWindow
- Bookmarks › Show Bookmarks Bar (⇧⌘B) or Settings › Appearance › Bookmarks bar → a row with the Bookmarks Bar's bookmarks and folders over the page and across its width, under the bar above the page when that's on. Off until turned on, and the choice is kept.
  Test: BookmarksBarTests.theBarIsOffUntilTurnedOnAndSitsOverThePage
- The Bookmarks menu or ⇧⌘B with Settings open → its Bookmarks bar switch follows at once.
  Test: BookmarksBarTests.settingsFollowsTheMenu
- A bookmark in the bar → its icon and name, cut short past 160pt; a click opens it in this tab, ⌘-click or a middle-click in a tab behind, ⇧⌘-click in a tab in front.
  Test: BookmarksBarTests.aClickOpensByItsModifier
- A folder in the bar → a click opens its menu: its bookmarks, its folders as submenus, then Open All in Tabs; past 300 the rest are on the Bookmarks page, through Show All in Bookmarks.
  Test: BookmarksBarTests.aFolderOpensItsMenu
- More bookmarks than fit → the rest go in a » menu at the bar's end, in order.
  Test: BookmarksBarTests.whatDoesntFitIsInTheChevronMenu
- A bookmark in one of those menus, in a folder inside a folder too → a click, a ⌘-click, ⇧⌘-click or a middle-click opens it as in the bar; a middle-click on a folder or on Open All in Tabs does nothing.
  Test: BookmarksBarTests.aMiddleClickInAMenuOpensATabBehind
- Drag a bookmark along the bar → it stays faint where it was, a line marks where it goes, and let go it moves there, or into a folder let go on its middle; a link or an address dropped on the bar is bookmarked there; one ⌘Z each.
  Test: BookmarksBarTests.dropsReorderAndBookmark
- Text dropped on the bar that may be words as well as an address (node:18, router/, a link with words after it) → not taken.
  Test: BookmarksBarTests.droppedTextIsTakenOnlyAsAnAddress
- A tab or pinned page carried from the sidebar onto the bar → its page is bookmarked where the line shows, and it stays where it was in the sidebar; off the bar, the drag goes on as before.
  Test: BookmarksBarTests.aRowCarriedFromTheSidebarIsBookmarked
- A bookmark's right-click → Open in New Tab, Open in New Window, Open in Split View, Copy Link, Edit…, Delete; a folder's → Open All in Tabs, Rename…, Delete; the bar's empty space → Bookmark Page…, Show Bookmarks, Hide Bookmarks Bar.
  Test: BookmarksBarTests.itsMenusOfferWhatTheyCanDo
- The sidebar shown, hidden, folded or moved to the other side with the bar on → the bookmarks glide with the page under
  them, from where they were to where they end; none jumps, and one there's room for now comes along behind the rest. An
  extension's side panel beside the page glides with them.
  Test: BookmarksBarTests.theBookmarksGlideWithThePage
- The Bookmarks Bar with nothing in it → one quiet line saying bookmarks put there show here.
  Test: BookmarksBarTests.anEmptyBarSaysWhatItsFor
- A page taking The Whole Screen → no bar; it's back after.
  Test: BookmarksBarTests.theBarStaysOutOfFullScreenPages
- A change anywhere → every window's bar shows it at once.
  Test: BookmarksBarTests.everyWindowsBarFollowsAChange
- The bar's place, in every layout (sidebar left, right or hidden, the address in the sidebar or above the page, split view, a narrow window, light and dark) → on one grid with the rows above the page: with the address in the sidebar, its chips on the sidebar's top row's line and the page starting where the sidebar's address does; with the address bar above the page, the chips fill a 26pt row directly below the bar and the page starts where the row ends. Its first icon on the column of what leads the row above (the traffic lights, as the sidebar's icons are, or Back's glyph), the same whether the address bar above the page is on or off; the » ends where that row's last button does. Chips are toolbar buttons' height with their corners, two points apart, names centered by their capitals; on the frame they take the space's ink and washes, on the page's card the page's.
  Test: BookmarksShots.theBarInEveryLayout
  Test: BookmarksBarTests.theUnderBarRowIsItsChipsHeightAndStandaloneKeepsItsLine
- An Autohide bar with the Bookmarks Bar on → the row is part of the bar's travel: both leave the window together, the page rises to the frame's top with no gap left for the row, and both come back flush with the page (#1091, #1100).
  Test: BookmarksBarTests.theBookmarksRowRidesTheBarOutAndLeavesNoGap
- With the Bookmarks Bar hidden, pulling the top bar grip past Full → past a small threshold the grip’s label reads
  “Show bookmarks bar”; letting go there turns the bar on for every window, shows its row at its own 26pt height,
  and settles the top bar at Full. Releasing before the threshold turns nothing on and snaps the top bar to the
  nearer size as usual; with the bar already shown, the drag stops at Full. Turning the bar on updates the Show
  Bookmarks Bar toggle and menu and travels with Settings in sync and backups; the row has no separate resize grip.
  Test: TopBarTests.pullingTheGripPastFullOffersAndShowsTheBookmarksBar
  Test: TopBarTests.pullingPastFullAndBackCancelsTheOffer
  Test: TopBarTests.releasingBelowTheThresholdCancelsAndSnapsToTheNearestHeight
  Test: TopBarTests.draggingPastFullWithBookmarksShownStopsAtFull
  Test: TopBarTests.pullingPastFullInSplitShowsTheSharedRow
  Test: TopBarTests.pullingPastFullShowsTheBarInEveryLayout
  Test: TopBarTests.pullingTheGripPastFullWithAutohideShowsTheBarWithoutPuttingItAway
  Test: TopBarTests.pullingTheGripPastFullWithReduceMotionShowsTheBarAtFull
  Test: BookmarksBarTests.pullingTheGripTurnsOnTheBarForEveryWindowAndSettings
- Pull past Full, then reverse just before letting go → the release point decides whether bookmarks appear. In another window with the top bar scrolled away, the page stays put and the row only appears when the bar comes back.
  Test: BookmarksBarTests.pullingOutBookmarksKeepsTheOtherWindowsBarWhereItWas

## Bookmarks without a name
- A bookmark without a name (imported so, or its name cleared) → keeps none, as in Chrome, Firefox and Zen.
  Test: BookmarkEditorTests.aBookmarkWithoutANameHasAnEmptyNameField
- In the bar → just its icon: a chip as high as the others and as wide as it's high, its icon with the same space on every side and where a named chip's icon is; its address as its tooltip and for VoiceOver.
  Test: BookmarksBarTests.aBookmarkWithoutANameIsJustItsIcon
- In a folder's menu or the » menu → its address in the secondary color; on the Bookmarks page → its host in the secondary color, its address beside it as on every row.
  Test: BookmarksBarTests.aBookmarkWithoutANameIsJustItsIcon
  Test: BookmarksPageTests.aBookmarkWithoutANameShowsItsHostQuietly
- In the command bar → named by its host, its address under it.
  Test: BookmarkStoreTests.theCommandBarNamesABookmarkWithoutANameByItsHost
- Deleted → the toast names it by its host.
  Test: BookmarksPageTests.deletingOneWithoutANameSaysItsSite
- The panel Bookmark Page… opens, and Edit… → the name field empty with the address as its placeholder; left empty, the bookmark keeps no name. Changed in 1.0: an emptied name was put back, or replaced with the address.
  Test: BookmarkEditorTests.aBookmarkWithoutANameHasAnEmptyNameField

## The command bar
- Words typed in the command bar → up to three bookmarks with every word in their name or address, after open tabs and pinned pages; the chosen one says Open Bookmark, and Return opens it.
  Test: BookmarkStoreTests.theCommandBarFindsBookmarks
- Bookmark Page… and Show Bookmarks → commands in the command bar, named as in the menu bar.
  Test: BookmarkStoreTests.theCommandBarOffersTheCommands

## Importing and exporting
- Import Bookmarks… in the Bookmarks menu or on the Bookmarks page → a sheet listing the browsers on this Mac that have bookmarks (Chrome and its kin, Safari, Firefox, Zen, Orion, Arc), then Bookmarks File… for an HTML bookmarks file.
  Test: BookmarkImportTests.theChoicesAreTheBrowsersThenAFile
- Importing from a browser → its bookmarks bar comes into the Bookmarks Bar and the rest into Other Bookmarks, with its folders in its order; a toast says how many came.
  Test: BookmarkImportTests.aBrowsersBarComesToTheBarAndTheRestToOther
  Test: OrionImportTests.itsBookmarksBarComesToTheBar
- Importing from Chrome or its kin → bookmarks saved to a Google account, which Chrome keeps in a file of their own, come too and are counted under its name. The account's come first, then the ones kept on this Mac: Chrome's own default order.
  Test: ChromeProfilesImportTests.bookmarksInAGoogleAccountComeToo
  Test: ChromeProfilesImportTests.anAccountsBookmarksThatCantBeReadAreSaid
- Importing → each folder's bookmarks and folders in the browser's or the file's exact order (Firefox's and Zen's position in each folder, Chrome's and Safari's lists, Orion's index, the file's lines), and a bookmark without a name stays without one. Changed in 1.0: a folder's folders came after its bookmarks, and a bookmark without a name was given its host.
  Test: BookmarkImportTests.firefoxKeepsItsOrderAndBookmarksWithoutAName
  Test: BookmarkImportTests.chromeKeepsItsOrderAndBookmarksWithoutAName
  Test: BookmarkImportTests.safariKeepsItsOrderAndBookmarksWithoutAName
  Test: BookmarkImportTests.orionKeepsItsOrderAndBookmarksWithoutAName
  Test: BookmarkImportTests.anHTMLFileKeepsItsOrderAndBookmarksWithoutAName
- Importing → only web addresses come in: a javascript: or file: entry in a browser's or a file's bookmarks is left out, as bookmarking a page already leaves out everything that isn't http or https.
  Test: BookmarkImportTests.onlyWebAddressesComeIn
- Importing again → only what isn't there yet comes, nothing twice.
  Test: BookmarkImportTests.importingAgainAddsNothingTwice
- Bookmarks in one folder that differ only after the # (a web app's views, a page's sections) → each comes in, from a browser, a file or another profile.
  Test: BookmarkImportTests.bookmarksThatDifferOnlyAfterTheHashAllComeIn
- From Arc → each space's pinned tabs as a folder named after the space, their folders inside, and its favorites in an Arc Favorites folder; Arc's file is read and parsed off the main thread.
  Test: BookmarkImportTests.arcsSpacesComeAsFolders
  Test: BookmarkImportTests.arcsSidebarReadsTheSameParsedElsewhere
- An HTML bookmarks file → read as browsers export them, its toolbar folder into the Bookmarks Bar.
  Test: BookmarkImportTests.anHTMLFilesToolbarComesToTheBar
- Ten thousand bookmarks → read and put in off the main thread, and the window keeps answering throughout.
  Test: BookmarkImportTests.tenThousandBookmarksNeverStallTheWindow
- While Import Bookmarks… is still reading → the profile the bookmarks go into can't be deleted yet, as with any import, and Delete Profile says so.
  Test: BookmarkImportTests.theProfileItGoesIntoCantBeDeletedMeanwhile
- Export Bookmarks… → an HTML bookmarks file with the Bookmarks Bar as its toolbar folder, which browsers import and Zigzag reads back as it was; a bookmark without a name is written without one.
  Test: BookmarkImportTests.anExportReadsBackAsItWas
  Test: BookmarkImportTests.anExportKeepsBookmarksWithoutAName
- A folder of yours, or a space in the file from Export Your Data…, named like a browser's own (Reading List, Favorites, Other Bookmarks) → reads back as that folder with its pages. Only in Safari's files are its folders known by those names: its Favorites go into the Bookmarks Bar and its Reading List stays behind.
  Test: BookmarkImportTests.foldersNamedLikeABrowsersReadBackAsFolders
  Test: ExportTests.aSpaceNamedReadingListReadsBackAsItsFolder
  Test: BookmarksHTMLTests.readsASafariExport
  Test: BookmarksHTMLTests.readsTheBookmarksInSafarisExportedData
- File › Import from Another Browser… with Bookmarks chosen → Chrome's and its kin's, Safari's, Firefox's, Zen's, Orion's and an HTML file's bookmarks come into Bookmarks, as every browser imports them: the bar into the Bookmarks Bar, the rest into Other Bookmarks, nothing twice. Changed in 1.0: they used to come in as a space of pinned tabs named after the browser. Arc's and Dia's spaces, pinned tabs and folders still come in as spaces and pins.
  Test: BookmarkImportTests.theImportWindowBringsBookmarksIntoBookmarks
- File › Import from Another Browser… with more than one of your profiles → each is listed after the browsers, as Zigzag (Work), but not the one chosen under Into; picking one brings only its bookmarks, by the same rules: its Bookmarks Bar into the Bookmarks Bar, the rest into Other Bookmarks, its folders kept, nothing twice. The profile they come from is left as it is.
  Test: BookmarkImportTests.anotherProfilesBookmarksComeOnceInTheirFolders
  Test: BookmarkImportTests.theProfileItGoesIntoIsNotListed
- With only one profile → no profile is listed, in the Import window or in Import Bookmarks…; AI Apps never is. With more, Import Bookmarks… lists the other profiles after the browsers, not the one the bookmarks go into.
  Test: BookmarkImportTests.profilesAreListedOnlyWithMoreThanOne

## Extensions
- An extension's `chrome.bookmarks` → this library, as Chrome has it: the Bookmarks Bar (id 1) and Other Bookmarks (id 2) under the root, with getTree, get, search, getRecent, create, update, move, remove and removeTree; a new bookmark without a parent goes in Other Bookmarks, and a folder with something in it goes only with removeTree. Changed in 1.0: it used to read and change pinned tabs and favorites.
  Test: BookmarksAPITests.theTreeIsTheBarThenOtherBookmarks
  Test: BookmarksAPITests.createUpdateMoveAndRemoveChangeTheLibrary
  Test: BookmarksAPITests.searchAndRecentReadTheLibrary
- A change from anywhere (a window, the page, an import, another extension) → onCreated, onRemoved, onChanged, onMoved and onChildrenReordered as Chrome sends them, and an import between onImportBegan and onImportEnded; only the extension's own profile's.
  Test: BookmarksAPITests.aChangeIsSeenAsChromeWouldTellIt
  Test: BookmarkReorderTests.aSortIsAReorder

## Saving
- A change → written a moment later off the main thread, the whole file at once, so a crash leaves the last good copy; quitting writes what's waiting.
  Test: BookmarkStoreTests.writesAreWholeAndOffTheMainThread
- A bookmarks file that can't be read → set aside beside it, never written over, and Zigzag starts with empty bookmarks, a toast saying so; one written by a newer Zigzag is left as it is and said.
  Test: BookmarkStoreTests.anUnreadableFileIsSetAside
  Test: BookmarkStoreTests.aNewerFileIsLeftAsItIs
- The backup from before an update → has a copy of the bookmarks; ones that can't be copied are left out of it, and the rest is still backed up. Restore… in Settings › General adds the ones missing from today's and never removes one; with today's file gone or unreadable, all of them come back. The sheet that asks says so. With the backup's copy unreadable, today's stay and a toast says only part came back. A removed profile's bookmarks go from the backups too, and a damaged copy, which can't be put back, goes whole.
  Test: UpdateBackupTests.aRestoreAddsBackMissingBookmarks
  Test: UpdateBackupTests.bookmarksThatCantBeReadComeBackFromTheBackup
  Test: UpdateBackupTests.aBackupWithoutBookmarksLeavesTheOnesHere
  Test: UpdateBackupTests.aBackupsDamagedBookmarksAreSaid
  Test: UpdateBackupTests.bookmarksThatCantBeCopiedDontCostTheBackup
  Test: UpdateBackupTests.aRemovedProfilesBookmarksGoFromTheBackups
  Test: UpdateBackupTests.aDamagedCopyOfTheBookmarksGoesWithTheProfile
- Opening Zigzag → bookmarks are read off the main thread; a change made before they're in waits for them, so nothing is lost.
  Test: BookmarkStoreTests.aChangeBeforeTheReadWaitsForIt
- A search, the command bar or the bar over ten thousand bookmarks → answers in a few milliseconds.
  Test: BookmarkStoreTests.tenThousandBookmarksAnswerQuickly
- A bookmarks file with folders twenty thousand deep → opens, lists and saves like any other.
  Test: BookmarkStoreTests.aFolderChainTwentyThousandDeepOpensAndSaves

## Private windows
- A private window → shows the bookmarks bar and opens bookmarks in itself, but adds, moves or removes nothing: no Bookmark Page… or Bookmark Link…, no Edit, Rename or Delete in the bar's menus, and drops on the bar do nothing. Nothing about it is written.
  Test: BookmarksBarTests.aPrivateWindowOnlyOpensBookmarks

## Profiles
- Each profile → bookmarks of its own; the bar, the page, the panel and the command bar show those of the profile the window's space is in.
  Test: BookmarkStoreTests.eachProfileKeepsItsOwn
- Delete a profile, or data from one that's no longer listed → its bookmarks are erased with the rest, for good, and the sheet that asks says so; other profiles' stay. Cut short, or while the bookmarks file can't be written, it's finished at the next start.
  Test: BookmarkStoreTests.deletingAProfileDeletesItsBookmarks
  Test: BookmarkStoreTests.forgettingAProfileWaitsForTheReadAndLeavesTheOthers
  Test: BookmarkStoreTests.aRemovalWaitsForANewerFile
  Test: BookmarkStoreTests.aDeletionIsntDoneWhileItsBookmarksAreInTheFile
  Test: BookmarkStoreTests.redoBringsBackNothingOfADeletedProfile
  Test: BookmarkStoreTests.theDeleteSheetSaysBookmarksGo
- The space you're in moved to another profile → the bar shows that profile's bookmarks at once.
  Test: BookmarksBarTests.theBarFollowsItsSpaceToAnotherProfile

## iCloud
- Bookmarks → stay on this Mac for now; Sync with iCloud doesn't carry them.
  No test yet.
- Later: syncing them needs a new CloudKit record type, deployed to iCloud's Production schema before the release that sends it.
  No test yet.
