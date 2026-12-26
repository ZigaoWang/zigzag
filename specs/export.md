# Export

## Bookmarks file
- File › Export Your Data… with Bookmarks file on → an HTML bookmarks file other browsers import: one folder per space in the sidebar's order, its pinned pages and folders nested as in the sidebar, a split's pages one after another, an empty folder at the top of its level, and favorites in a Zigzag Favorites folder, which no importer folds away.
  Test: ExportTests.theBookmarksFileNestsAsTheSidebarAndReadsBackThroughTheImporter
- Titles, folder names and addresses with `&`, `<`, `>` or `"` → escaped, and read back as they were.
  Test: ExportTests.theBookmarksFileNestsAsTheSidebarAndReadsBackThroughTheImporter
- More than one profile → a folder per profile around its own favorites and spaces; with Open tabs on, each space's open tabs in an Open Tabs folder inside it.
  Test: ExportTests.eachProfileIsAFolderWithItsOwnFavoritesAndSpaces
- The AI Apps profile → left out of the bookmarks file, and not counted as one of your profiles.
  Test: HeadlessTests.aBookmarksFileLeavesTheirSpaceOut
- Pages that aren't on the web (Zigzag's own, like Settings and History, a pinned new tab, a file) → left out of the bookmarks file, pinned, favorite or open: only http and https addresses are written, and a Favorites or Open Tabs folder left with nothing isn't either.
  Test: ExportTests.theBookmarksFileLeavesOutWhatIsntAWebPage
- Private windows' tabs → never exported.
  Test: ExportTests.privateWindowsTabsAreLeftOut
- The save panel → offers "Zigzag Bookmarks <date>.html" or "Zigzag Backup <date>.zigzagbackup"; with both chosen, a folder, and a file already there gets a number after its name.
  Test: ExportTests.defaultNamesCarryTheDate

## Zigzag backup
- A backup → reads back with its spaces, favorites, icons, history and settings as they were written.
  Test: ExportTests.aBackupReadsBackAsItWasWritten
- Settings, History, a new tab or a file pinned or in Favorites → in the backup and back from it like any page. Of several new tabs, the ones gone since come back where they were, and the ones still here aren't doubled.
  Test: ExportTests.everyPinAndFavoriteComesBack
  Test: ExportTests.theNewTabsThatAreGoneComeBack
- A backup with History on → each profile's pages, newest first, read a page at a time.
  Test: ExportTests.historyCarriesTheNewestPagesUpToTheLimit
- History read for a backup → a page at a time, so Cancel stops it between pages.
  Test: ExportTests.cancellingHistoryStopsAtThePage
- Pictures in a backup → each one that's there; a name that tries to leave the folder is left out and the rest still restore.
  Test: ExportTests.picturesAreCarriedAndNamesOutOfTheFolderAreNot
- Making a backup → the library is read on the main actor, but its pictures' and History's contents are read, and the whole file encoded, off it: a multi-year History never freezes the window.
  Test: ExportTests.aBackupIsMadeAndEncodedOffTheMainThread
- Export with History on → a notice says what's happening once it takes a moment, with Cancel; cancelling saves nothing.
  No test yet.
- A backup from a newer Zigzag, or a file that isn't one → not read; the Import window says why.
  Test: ExportTests.aNewerOrForeignFileIsNotRead
- A backup → carries each profile's Bookmarks too: folders, names, addresses, dates and order. The bookmarks file doesn't; they export from the Bookmarks menu.
  Test: ExportTests.aBackupCarriesEachProfilesBookmarks
- Settings in a backup → preferences and site settings only (when tabs go to sleep, smooth scrolling, pinch to show all tabs, the bars above split pages, the Mini's toolbar and where the mini player goes among them), never passwords, keys, counters or what lets other apps in; a backup that names more only ever restores those.
  Test: ExportTests.settingsCarryPreferencesNeverSecretsOrCounters

## Writing the files
- Saving both files → each is written into a staging folder beside the destination and moved into place; a failure leaves neither behind, so the message that nothing was saved is true.
  Test: ExportTests.anExportThatFailsPartwayLeavesNoFilesBehind
- A failure that can't take a file back out → the message names the files left in the folder.
  Test: ExportTests.anExportNamesFilesItCouldntTakeBack
- Saving to a slow disk or a server → written off the main thread, so the windows keep answering; a notice says it's being written once it takes a moment.
  Test: ExportTests.theWindowAnswersWhileAnExportIsWritten
- The window an export was started from closed before its files are in → the front window says whether it's exported or couldn't be saved.
  Test: ExportTests.theFrontWindowSaysHowAnExportWentOnceItsOwnIsClosed
- Quitting while an export is being written → Zigzag finishes it first.
  Test: ExportTests.anExportBeingWrittenIsWaitedForWhenQuitting

## Restoring
- Choose File… in the Import window with a backup → its spaces, pinned tabs, folders, splits and favorites are added; restoring it again adds nothing.
  Test: ExportTests.restoringTwiceAddsNothingTheSecondTime
- A space that's still here → gains only the pages it doesn't have, in the folders they were in.
  Test: ExportTests.aSpaceThatsStillHereGainsOnlyWhatItLacks
- A live folder that's still here → keeps the pages its feed gave it last, and none of the backup's older ones come; one that isn't here comes back with its own. A folder of yours with a live folder's name comes back as its own folder.
  Test: ExportTests.aLiveFolderStillHereKeepsItsFeedsPages
  Test: ExportTests.aFolderNamedLikeALiveOneComesBackApart
- Pinned pages or favorites whose addresses differ only after the # → both come back.
  Test: ExportTests.pinsThatDifferOnlyAfterTheHashAreBothRestored
- Bookmarks in a backup → the missing ones are added to the same profile's, in the folders they were in; a folder you renamed or moved keeps its name and place, and nothing comes twice. A backup from before Bookmarks were in it still restores.
  Test: ExportTests.restoringBringsBookmarksBackOnce
  Test: ExportTests.aBackupsFolderGoesIntoTheOneOfItsName
  Test: ExportTests.restoredBookmarksAreTakenBackByUndoIt
  Test: ExportTests.bookmarksThatKeepChangingLetTheBackupsIn
  Test: ExportTests.aBackupWithoutSectionsIsNotReadButAMissingOneIsCounted
- A bookmark in a backup that can't be read, or whose address is neither a web page nor a file → left out and counted as skipped; the rest come.
  Test: ExportTests.aDamagedBookmarkIsLeftOutOfABackup
  Test: ExportTests.aBackupsBookmarksAreWebPagesAndFiles
- A new Mac's first space, of the same name and with nothing pinned → takes the backup's look and pages, not a second copy.
  Test: ExportTests.aNewMacsFirstSpaceTakesTheBackupsLook
- Profiles → come back with their spaces and favorites.
  Test: ExportTests.profilesComeBackWithTheirSpacesAndFavorites
- The AI Apps profile in a backup → comes back as the hidden one, into the one here if there is one, with its space and history; never as one of yours.
  Test: HeadlessTests.aBackupRestoresTheirProfileHidden
- A profile's icon → comes back with it; one that isn't text is left out.
  Test: ExportTests.aProfilesIconComesBackFromABackup
- A page whose ID is taken here → comes back under a new one.
  Test: ExportTests.pagesWhoseIDsAreTakenGetNewOnes
- Pictures in a backup → read by the sandboxed picture helper, never by Zigzag itself; one it won't read is left out, the rest restore as they were, and the Import window says some entries were skipped.
  Test: ExportTests.aPictureTheHelperCantReadIsSkippedAndCounted
- A backup with more than 5,000 icons or 500 backgrounds, an icon over 1 MB or a background over 32 MB → those are left out and counted as skipped.
  Test: ExportTests.picturesPastTheLimitsAreLeftOutAndCounted
- A backup whose settings differ from yours → the Import window asks whether to use them or keep yours.
  No test yet.
- Use Backup's Settings → the ones that differ show in every open window at once, as when you change them in Settings, and a site's permissions reach its open pages; the language and the sidebar's size wait until Zigzag reopens.
  Test: ExportTests.restoredSettingsTakeEffectAtOnce
  Test: LiveBlockTests.aRestoredBlockReachesTheOpenPage
- Double-click a backup in Finder → the Import window asks before restoring it; it never opens as a page.
  Test: ExportTests.aBackupOpenedFromFinderGoesToTheImportWindowNeverATab
- A backup opened from Finder → nothing changes until the question is answered.
  Test: ExportTests.aBackupOpenedFromFinderAsksBeforeRestoring
- A file over 2 GiB chosen or opened as a backup → never loaded; the Import window says it's too large to restore. A link to something that isn't a file is not read either.
  Test: ExportTests.aBackupTooLargeOrNotAFileIsNotRead
- Restoring a backup, or asking about one opened from Finder → the file is read and decoded off the main actor, so a large one never freezes the window; merging it into the library happens on the main actor.
  Test: ExportTests.aBackupIsReadOffTheMainThread
- A backup's History, however long → written off the main actor, so the window keeps answering meanwhile.
  Test: ExportTests.aLongHistoryIsRestoredWithoutStoppingTheWindow
- A backup with only History → create any missing profiles, but leave the sidebar alone when the profiles already exist.
  Test: ExportTests.restoringHistoryOnlyUpdatesTheLibraryForANewProfile
- A backup with thousands of folders, spaces or site rules → merged by lookups, not a scan per entry: 20,000 nested folders take moments.
  Test: ExportTests.twentyThousandFoldersMergeQuickly
- The merge → gives the same spaces, pages, folders, favorites, splits, profiles and site rules as before it was made linear.
  Test: ExportTests.theMergeGivesWhatItAlwaysHas
