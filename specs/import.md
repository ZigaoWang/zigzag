# Importing

## Stopping an import
- Stop while importing, or closing the Import window then → Stop importing?, saying what has come over so far and which browser is still at it; Cancel goes on importing, and the window stays.
  Test: ImportStopTests.theStopQuestionSaysWhatCameAndWhatIsStillComing
  Test: ImportStopTests.stopIsOfferedAndClosingAsksFirst
  Test: ImportStopShots.theStopButtonAndQuestion
- Keep What Came → the import stops and its window stays with the summary of what came over, rather than closing over it; Done closes it.
  Test: ImportStopTests.keepWhatCameShowsTheSummary
  Test: ImportStopTests.keepWhatCameHidesAnUnfinishedExtensionsRow
  Test: ImportStopShots.keepWhatCameLeavesTheSummary
- Undo It → what the import wrote is taken back where each store still has it as the import left it: spaces, favorites and pinned pages, bookmarks, passwords, history, sign-ins, extensions and the tabs it opened. What changed since stays, and the summary names it.
  Test: ImportStopTests.theLibraryComesBack
  Test: ImportStopTests.passwordsComeBack
  Test: ImportStopTests.historyUndoTakesBackOnlyTheImportsRows
  Test: ImportStopTests.arcHistoryIsRecordedForUndo
  Test: ImportStopShots.undoItShowsWhatWasTakenBack
- Bookmark undo takes back only the pages and folders the import added, where they still hold what it created: one edited, moved or deleted since, or a folder something was later put in, stays and the summary says so.
  Test: ImportStopTests.bookmarksUndoRemovesAddedPagesAndFolders
  Test: ImportStopTests.bookmarksUndoLeavesChangedMovedLaterAndDeletedAlone
- Pinned pages, favorites and bookmarks taken back → one number of bookmarks in the summary, all of them together.
  Test: ImportStopTests.pinsAndBookmarksTakenBackAreOneNumber
- Undo It after bookmarks came from another of your profiles → they are taken back the same way, and that profile keeps its own.
  Test: ImportStopTests.anotherProfilesBookmarksComeBackOut
- Undo It, with a profile the import made → the profile goes too, once its spaces and favorites are out of it. One with bookmarks the import didn't bring stays with them, and the summary says so.
  Test: ImportStopTests.aProfileWithABookmarkOfYoursStays
- A page visited again since the import, or a password changed since → it stays as it is now, not as the import left it.
  Test: ImportStopTests.historyUndoLeavesAPageVisitedAgain
- The import finishes while the question is up → the finished screen waits for the answer: Undo It still takes everything back, Keep What Came and Cancel show what came over.
  Test: ImportStopTests.anImportEndingUnderTheQuestionWaitsForItsAnswer
- Undo It with nothing come over yet → says so, and the window can still be closed with Done.
  Test: ImportStopTests.undoWithNothingToTakeBackSaysSo
- Stopping also ends what is still waiting: browsers not started yet are not run, and extensions being prepared or downloaded are discarded rather than added.
  Test: ExtensionImportQueueTests.stoppingWhilePreparingThrowsAwayReadyAndInFlightAndStopsTheRest
- Stop while a Zigzag backup is being restored → what is being written is finished and nothing more begins; its settings, which can't be taken back, come last and aren't put in.
  Test: ExportTests.aStoppedRestoreLeavesYourSettingsAlone

## History
- A browser's history, however long → written off the main thread, so the window keeps answering and Stop can be pressed meanwhile.
  Test: ImportStopTests.theWindowAnswersWhileHistoryIsWritten
- A browser with over 100,000 pages of history → the newest 100,000 come over, whichever of its profiles they're in, and its row says how many were left out.
  Test: HistoryStoreTests.anImportOverItsCapTakesTheNewestOfEveryProfile
  Test: HistoryStoreTests.aPageInTwoProfilesTakesOnePlaceInAnImportOverItsCap
  Test: ImportAgainTests.aLongHistoryIsReadToItsEnd
  Test: ImportAgainTests.aHistoryImportSaysWhatItCouldAndCouldntAdd
- Undo It on a long history → taken back off the main thread too.
  Test: ImportStopTests.theWindowAnswersWhileHistoryIsTakenBack
- Undo It with spaces or bookmarks and history → the spaces and bookmarks go first, so quitting while a long history is taken back leaves none of them behind.
  Test: ImportStopTests.spacesAreTakenBackBeforeHistory
- Bringing over or taking back a long history while the Mac is busy → done at the priority of something you're waiting for, not in the background.
  Test: HistoryStoreTests.workSomeoneWaitsForRunsAtTheirPriority

## Open tabs from Arc and Dia
- The first import into a new Zigzag, whose one empty space has the name of one of Arc's spaces → that space stays, with Arc's open tabs in it. An empty first space none of Arc's shares a name with still gives way to Arc's.
  Test: ArcSidebarShapesTests.aNewZigzagsFirstSpaceKeepsItsNamesakesOpenTabs
- Open tabs whose addresses differ only after the # (a web app's views) → each opens. Importing again → a page already open in that space isn't opened twice, also one that has moved on to another view since.
  Test: ArcOpenTabsTests.tabsThatDifferOnlyAfterTheHashAllOpen
  Test: ArcOpenTabsTests.tabsOfTwoSpacesInOneThatDifferOnlyAfterTheHashAllOpen

## Password files
- A login whose website has no https:// → comes over for the address the address bar would open: https for twitter.com; http for localhost, 192.168.1.1 and names only a local network knows (nas.local). One with no website, or something that isn't one, is left out and counted in the note.
  Test: CSVImportTests.aWebsiteWithoutItsSchemeComesOver
  Test: CSVImportTests.leavesOutRowsWithoutAWebsiteOrPassword
- A Bitwarden login with several websites → a login for each of them; addresses of one site, where one login fills on all, share it.
  Test: CSVImportTests.eachOfABitwardenLoginsWebsitesComesOver

## Choosing a file
- A Zigzag backup chosen or opened from Finder → until it's read the main button says Reading the Backup…, and neither it nor Choose File… can be pressed.
  Test: ImportFileTests.aBackupBeingReadHoldsTheButtons
- A file chosen while an import runs → nothing starts beside it.
  Test: ImportFileTests.aFileDuringAnImportStartsNothing

## Trying again
- Try Again on a browser's row → the title says Bringing it over… again, and Importing… and Stop take the place of Done and Show Passwords until it's done.
  Test: ImportRetryTests.tryAgainLooksLikeImporting
- Trying again brings the rest → its row, the finished screen and the welcome's import step count what came the first time too.
  Test: ImportRetryTests.aLaterRunAddsToTheFirst
  Test: ImportRetryTests.tryAgainKeepsWhatCameBefore
  Test: WelcomeStepTests.tryAgainKeepsWhatCameBefore
- A browser macOS kept private → Open System Settings, with Try Again beside it for once it's allowed, which brings all of it over.
  Test: ImportRetryTests.aPrivateBrowserCanBeTriedAgain
  Test: ImportRetryTests.whatAPrivateBrowserBringsAgain
- Tried again after a stopped import, with extensions to add → they're listed as they're got ready, with why any couldn't be added.
  Test: ImportRetryTests.tryAgainAfterAStopListsTheExtensions
- The same found by the welcome's import step → Allow Access asks for macOS's OK, and the import goes ahead once it's given.
  Test: WelcomeStepTests.allowingAccessBringsTheBrowserOver
- Allowed, or tried again, in the welcome while another browser is still coming over → it says Waiting and comes over after that one, never both at once.
  Test: WelcomeStepTests.aFixDuringAnImportWaitsItsTurn

## Passwords from Firefox and Zen
- A profile with the key Firefox 144 added beside its older one → the passwords saved under either key come over.
  Test: FirefoxDecryptionTests.bothKeysOfAnUpdatedProfileOpenTheirLogins
- A profile made before Firefox 72, without a primary password → its passwords come over, and no primary password is asked for.
  Test: FirefoxDecryptionTests.aProfileFromBeforeFirefox72OpensItsLogins
- Some passwords won't open → the others come over, and the browser's row says how many didn't and to export a CSV file from its Passwords page. When none open, it says their format can't be read, once. Ones deleted there aren't counted.
  Test: FirefoxDecryptionTests.passwordsThatWontOpenAreCountedAcrossProfiles
  Test: FirefoxDecryptionTests.noPasswordOpeningIsSaidOnce
- The primary password typed in the Import window → opens the passwords, whichever version of Firefox set it.
  Test: FirefoxDecryptionTests.aPrimaryPasswordSetInANewerFirefoxOpensItsLogins
  Test: FirefoxDecryptionTests.aPrimaryPasswordSetBeforeFirefox72IsAccepted
