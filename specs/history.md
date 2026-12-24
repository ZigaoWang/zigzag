# History

## Opening it
- ⌘Y or History › Show History → the History tab this space has, or a new one; one in another space stays there.
  Test: InternalPageTests.onlySettingsIsReusedFromAnotherSpace
- ⌘Y in a private window → History opens in a normal window, which keeps it; the private window gets no History tab.
  Test: InternalPageTests.aPrivateWindowSendsHistoryToANormalOne

## Its file
- History's file busy at launch → pages visited this session stay in memory while Zigzag keeps trying the file in the background, are written when it opens, and Zigzag says once if it stays busy.
  Test: HistoryStoreTests.pagesVisitedWhileTheFileIsBusyAreSavedWhenItOpens
  Test: HistoryStoreTests.whenTheFileStaysBusyTheAppIsToldOnce
- A page taken out of History while its file is only in memory → stays out when the file opens; one put back with ⌘Z is written.
  Test: HistoryStoreTests.pagesTakenOutWhileTheFileIsBusyStayOut
- History cleared, or a page, a site or a stretch of time taken out, while its file is only in memory → the pages the file already had go too when it opens, or as Zigzag quits if it's free by then; ⌘Z brings back all of it, before the file opens and after.
  Test: HistoryStoreTests.historyClearedWhileTheFileIsBusyStaysCleared
  Test: HistoryStoreTests.eachRemovalWhileTheFileIsBusyTakesItsPagesFromTheFile
  Test: HistoryStoreTests.historyPutBackWhileTheFileIsBusyIsAllThere
  Test: HistoryStoreTests.historyClearedWhileTheFileIsBusyIsClearedAtQuit
- A search while the busy file still has pages taken out of History → doesn't find them.
  Test: HistoryStoreTests.searchNeverFindsClearedPagesStillInTheFile
- History cleared, all of it or a stretch → the saved icons of sites visited then go too, and ⌘Z brings them back. A site that a pin, a favorite, a bookmark, an open tab or another page in any profile's History still names keeps its icon; a private window's tab doesn't count.
  Test: SiteIconChoiceTests.clearingTheLastHourKeepsTheIconsStillNeeded
- History cleared, or pages taken out → they go from the copies in the update backups too, in the background: History's list never waits for it, and quitting does.
  Test: HistoryStoreTests.theListNeverWaitsForTheBackupsToBeCleaned
- History's list → read off the main thread, however long its file takes to answer.
  Test: HistoryStoreTests.theListNeverHoldsUpTheMainThread
- An import while History's file is only in memory → says it failed rather than counting pages that would be dropped when the file opens.
  Test: HistoryStoreTests.anImportWhileTheFileIsBusySaysItFailed
- A history import with a page that can't be saved → nothing is imported and nothing is reported as new; one over 100,000 pages imports the newest 100,000 and says how many were left out.
  Test: HistoryStoreTests.anImportThatFailsPartwayChangesNothing
  Test: HistoryStoreTests.anImportWhoseCommitFailsChangesNothing
  Test: HistoryStoreTests.anImportOverItsCapReportsWhatItLeftOut
  Test: HistoryStoreTests.anImportOverItsCapTakesTheNewestOfEveryProfile

## The list
- History → pages newest first under one heading per part of a day ("This morning", "Yesterday evening"); a heading never shows twice in a row.
  Test: HistoryClustersTests.aBreakEndsAStackAndEachPartOfTheDayHasOneHeading
- Scrolled to its end → each page is there once, those that share a time too, and the list ends at the oldest one.
  Test: HistoryPageTests.theListEndsAtTheOldestPage
  Test: HistoryPageTests.pagesOfOneTimeAreEachListedOnce
- Three or more pages in a row on one site → one stack, with its page count and time span; a break of over 40 minutes ends a stack.
  Test: HistoryClustersTests.aBreakEndsAStackAndEachPartOfTheDayHasOneHeading
- Two pages in a row on one site → two rows, never a stack.
  Test: HistoryClustersTests.runsOfTwoStayRows
- A page with no title → named by its file name, else its site.
  Test: HistoryStoreTests.aPDFIsListedByItsFileName
- A page, or a site's own route, left a moment after its title came → listed by that title all the same.
  Test: EverydayFlowsTests.pagesLeftQuicklyKeepTheirTitlesInHistory
- A page that changes its title while the next one loads → the title is the page's you see, never the next one's.
  Test: EverydayFlowsTests.aTitleChangedWhileTheNextPageLoadsIsThePagesShown
- A page you've been to that fails to load → still listed by its own title, not the error page's.
  Test: EverydayFlowsTests.aPageThatFailsToLoadKeepsItsTitleInHistory

## Search
- Words typed → pages with every word in the title or address, in any order, ignoring case, accents and full-width letters.
  Test: HistoryPageTests.searchMatchesEveryWordInAnyOrderInTitleOrAddress
- Words typed in ⌘T → its pages from history ignore case too, in Cyrillic and accented letters as in English.
  Test: HistoryStoreTests.capitalsOutsideASCIIAreFoundInTitles
- Chinese typed → found in titles, and in addresses, which are read decoded.
  Test: HistoryPageTests.searchFindsChineseInTitlesAndAddresses
- Matches → newest first, at most 1,000, each a row of its own: never folded in a stack.
  Test: HistoryPageTests.searchListsMatchesNewestFirst
  Test: HistoryClustersTests.searchResultsAreNeverStacked
- A search → the words typed are marked in each match, the first match is chosen, and Return opens it.
  Test: HistoryPageTests.searchNeverHidesAMatchInAStack
- Return before the search has shown → it waits for the matches and opens the first; typed on meanwhile, it opens nothing.
  Test: HistoryPageTests.returnRightAfterTypingOpensTheMatch
  Test: HistoryPageTests.typingOnAfterReturnOpensNothing
- Open a tab from the Archive, on its page or in the command bar → it's back with the name and icon you gave it, and leaves the Archive of the profile you opened it in; another profile's Archive keeps its own, and a private window takes nothing out.
  Test: ArchiveTests.aTabComesBackWithTheNameAndIconYouGaveIt
  Test: ArchiveTests.eachProfileHasItsOwnArchive
  Test: ArchiveTests.aPrivateWindowLeavesTheArchiveAlone
- ⌘F on the Archive → its search field, not the find bar, as on History.
  Test: ArchiveTests.returnRightAfterTypingRestoresTheMatch
- Return in the Archive's search → the first tab found is restored, also when it's pressed before the search has shown.
  Test: ArchiveTests.returnRightAfterTypingRestoresTheMatch
- A removal undone, or History changed elsewhere, during a search → the matches show again where the list was scrolled, with the chosen row still chosen.
  Test: HistoryPageTests.aChangeDuringASearchKeepsYourPlace
- A search over 50,000 pages → each one after the first answers in under a quarter of a second.
  Test: HistoryPageTests.searchOverFiftyThousandPagesStaysQuick

## Keyboard and pointer
- ↓ from the search field → the first row is chosen; ↑ and ↓ walk the rows, ⇧ adds to the choice, ↑ from the top goes back to the field.
  Test: HistoryPageTests.arrowsChooseExtendAndOpenStacks
- → on a stack → it opens; ← closes it, or goes from a page to its stack.
  Test: HistoryPageTests.arrowsChooseExtendAndOpenStacks
- A click on a stack → it opens or closes and has the keyboard: the arrows go on from it, and Return, Delete and Esc act on it.
  Test: HistoryPageTests.aClickedStackAnswersTheKeys
- Delete → the chosen rows (a stack: all its pages) leave History, the next row is chosen, and ⌘Z brings them back.
  Test: HistoryPageTests.deleteRemovesTheChosenAndCommandReturnOpensThem
- ⌘Return → the chosen pages open in tabs behind this one; typing on a row goes to the search field.
  Test: HistoryPageTests.deleteRemovesTheChosenAndCommandReturnOpensThem
- ⇧-click → every row from the last one chosen is chosen; ⌘-click opens the page in a tab behind, as on any page.
  No test yet.
- ⌘F → the History page's search field, not the find bar.
  No test yet.
- Right-click on a row → the link's own items, then Remove from History and Remove All Pages from the site.
  No test yet.
- Remove All Pages from a site → every page on it goes, with or without "www.", and ⌘Z brings them back.
  Test: HistoryPageTests.removingASiteTakesAllItsPagesAndComesBack
- Pages removed with another History page open → they go from it too, its search and place kept.
  Test: HistoryPageTests.aRemovalShowsOnTheOtherOpenPages

## Look
- History and the Archive → light or dark with the window, as Settings is, never with the Mac alone, and never darkened as a web page.
  Test: HistoryPageTests.ownPagesFollowTheWindow
- The window turns dark or light with History, the Archive or Bookmarks open → its icons turn with it: one in a single ink (GitHub, ChatGPT) is never dark on dark.
  Test: HistoryPageTests.iconsFollowThePagesLook
- The space's color changes, or Increase Contrast turns on, with one of these pages, a folder or a file open → the page takes it at once, one in a space you've left too.
  Test: InternalPageTests.anOpenPageTakesItsSpacesNewColor
- A count on History or the Bookmarks page (3 pages, 21 bookmarks) → in the language's own form for that number, as everywhere else in Zigzag.
  Test: LocalizationTests.aPagesOwnCountsTakeTheLanguagesForms
- A search that matches nothing, however long → says so in lines no wider than the other pages' empty line, a long address broken where it must be.
  Test: HistoryPageTests.aLongSearchWithNoMatchStaysInItsColumn

## The page itself
- History, the Archive and the Bookmarks page → read under a policy that runs only the page's own script, loads nothing from the network, and takes pictures only from Zigzag and `data:`.
  Test: HistoryPageTests.thePolicyAllowsItsOwnScriptAndNothingElse
  Test: BookmarksPageTests.thePageRunsUnderItsPolicy
  Test: ArchiveTests.thePageRunsUnderItsPolicy
- Text put in one of Zigzag's pages → escaped for where it sits: between tags, or inside an attribute's quotes, single or double.
  Test: HistoryPageTests.escapingKnowsWhereItsTextGoes

## The History menu
- History menu → Recently Closed, today's latest pages, Earlier Today, then a submenu per day of the last week, each at most 40 pages, newest first.
  Test: HistoryMenuTests.todayAndEarlierDays
  Test: HistoryMenuTests.listsAreCapped
- A page → listed once a day, at its latest visit; the same title on the same site that day is one page.
  Test: HistoryMenuTests.aPageIsListedOnceADayAtItsLatestVisit
  Test: HistoryMenuTests.theSameTitleOnTheSameSiteIsOnePageADay
- A redirect hop (google.com/url, t.co), a sign-in page (accounts.google.com, login.microsoftonline.com, OAuth) or an untitled address with a query → not in the menu.
  Test: HistoryMenuTests.redirectHopsAndSignInBouncesAreSkipped
  Test: HistoryMenuTests.untitledAddressesWithAQueryAreSkipped
- A page → its title and the site's icon; with no title, its file name, else its site and path.
  Test: HistoryMenuTests.titlesAreOneShortLine
- A day's submenu → ends with Show History.
  No test yet.
- Opening the menu → shows what it last read at once and reads History off the main thread; a day's submenu is built when it opens.
  Test: HistoryMenuTests.aDaySubmenuIsBuiltOnlyWhenItOpens
  Test: HistoryMenuTests.pagesAreReadOffTheMainThreadSinceADay
