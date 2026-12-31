# Downloads

## Where files go
- A download → saved straight to Downloads, or the folder picked in Settings › Downloads while it's still there; Ask Each Time shows the save sheet instead.
  Test: DownloadFolderTests.aChosenFolderThatIsGoneFallsBackToDownloads
- A download that can't be saved → its row says which folder and why: on a disk that isn't connected, gone, not a folder, or read-only.
  Test: DownloadFolderTests.aDownloadIntoAReadOnlyFolderFailsAndSaysSo
  Test: DownloadFolderTests.aMissingFolderIsNamedAndSaysWhy
  Test: DownloadFolderTests.aMissingFolderOnAConnectedDiskIsNotBlamedOnTheDisk
  Test: DownloadFolderTests.aFileWhereTheFolderShouldBeSaysSo
  Test: DownloadFolderTests.aReadOnlyFolderSaysSo
  Test: DownloadFolderTests.aDownloadsLinkToAnUnmountedDiskIsNamed
- A failed download → its folder is looked at as it fails, and the folder's problem is said before WebKit's vaguer "Couldn't save it in that folder"; Try Again is still offered.
  Test: DownloadFolderTests.theFolderIsNamedBeforeWebKitsOwnReason
  Test: DownloadFolderTests.theRowSaysTheFolderAndWhy
- Two files with one name, even started together → the second gets a name of its own, like "report 2.pdf"; nothing is overwritten.
  Test: DownloadRuleTests.aDestinationIsReadAsAPlaceToSave
- Two names that differ only in case → one name on a volume that ignores case, so the second gets " 2" as any collision would; on a volume that tells case apart, both keep their names.
  Test: DownloadRuleTests.aCaseOnlyCollisionFollowsTheVolume
- A name at the file system's limit → shortened to fit with its extension whole and the counter included, never cutting a character in half.
  Test: DownloadRuleTests.aNameAtTheLimitIsShortenedToFit
- Replace in the save sheet, for a file with a name near that limit → replaces it as any other; the old file stays until the new one is done.
  Test: DownloadBesideTests.aFileWithALongNameCanBeReplaced
- A name that starts with a dot → saved without it, as other browsers do, so a site can't leave a hidden file; a name of only dots is never made.
  Test: DownloadRuleTests.aLeadingDotIsDroppedAndOnlyDotsAreNeverMade
- A download still coming in, paused or stopped partway → saved under its name with ".download" added ("report.pdf.download"), so a file cut off partway never looks finished; done, it takes its own name, marked as downloaded with where it came from. One left by a crash stays as it is, and the same download comes in beside it.
  Test: DownloadStartTests.anUnfinishedDownloadHasATemporaryName
  Test: DownloadStartTests.aFinishedDownloadTakesItsOwnNameAndMarks
  Test: DownloadStartTests.aLeftoverTemporaryFileIsLeftAlone
  Test: DownloadStartTests.aPausedDownloadFinishesUnderItsOwnName
  Test: DownloadStartTests.aTemporaryNameFitsTheLimit
- A paused download resumed on a server that can't pick up partway → starts over into its own file, also with another of the same address paused beside it. If that stops before the server answers, Try Again is a download like any other: its progress, Pause and its own name once done.
  Test: DownloadStartTests.twoPausedDownloadsOfOneAddressKeepTheirFiles
  Test: DownloadStartTests.aRestartThatStoppedLeavesTryAgainItsOwnName
- Resume right after Pause → the download goes on where it stopped; Cancel right after Pause gives it up, and Try Again starts over.
  Test: DownloadStartTests.resumeRightAfterPauseGoesOnWhereItStopped
  Test: DownloadStartTests.cancelRightAfterPauseGivesItUp
- A canceled or failed download removed, cleared or tried again → only its own part goes, never a file that has the temporary name since (a later download's, or another app's), nor one that came in whole just as it was canceled.
  Test: DownloadStartTests.aLaterDownloadKeepsThePartUnderANameAnEarlierOneHad
  Test: DownloadStartTests.removingACanceledDownloadLeavesAnotherAppsFile
  Test: DownloadStartTests.aPartOnADiskThatWentAwayGoesWithItsRow
  Test: DownloadStartTests.aFileThatCameInWholeOutlivesItsCanceledRow
- A server whose certificate you chose to trust → sends its files too, also one paused, stopped or failed and started again; any other certificate no Mac trusts still stops the download.
  Test: DownloadStartTests.aServerYouTrustSendsItsFiles
- A file that needs a name and password → asks for them as the site's page would, also when it's started again, or you chose Download Linked File on another site's page. A download another site's page starts by itself never asks, nor does an AI app's.
  Test: DownloadStartTests.aDownloadThatNeedsASignInAsks
  Test: DownloadStartTests.aResumedDownloadThatNeedsASignInAsks
  Test: DownloadStartTests.aFileOnAnotherSiteAsksOnlyWhenYouChoseIt
  Test: DownloadStartTests.anAIAppsDownloadNeverAsksToSignIn
- A download you started again, or from a page's menu → asks over its site's page when that's in front, else over the whole window: the one it was started from, or your front one of its kind (private or not), never one that's minimized or closed.
  Test: DownloadStartTests.aDownloadTriedAgainAsksInAWindowYouCanSee
- A download that doesn't get the sign-in it needs → saves nothing, never the site's error page under the file's name: canceled in the sheet it's canceled, and one that couldn't ask fails, both with Try Again.
  Test: DownloadStartTests.aDownloadCanceledAtItsSignInSavesNothing
  Test: DownloadStartTests.anAIAppsDownloadNeverAsksToSignIn
- A download paused, canceled or removed from its row while it asks for a sign-in or a certificate → its sheet goes too; a page waiting for the same answer asks for itself.
  Test: DownloadStartTests.aDownloadStoppedFromItsRowTakesItsSignInAlong
  Test: SiteSignInTests.aPageWaitingOnADownloadsSignInAsksForItself
- A download gone on with that stops before more of the file has come, canceled at its sign-in included → keeps the part it had and what it needs to go on from there; canceled at its sign-in it's paused again.
  Test: DownloadStartTests.aResumedDownloadCanceledAtItsSignInKeepsItsPart
- An extension's "overwrite" → replaces only the file that same extension saved itself, and only while that file is still the one there; a file that took the name since (its download failed, or you made one) keeps its place, and the download is saved under a new name beside it.
  Test: ExtensionDownloadOwnershipTests.onlyAFinishedDownloadsFileIsItsOwn
  Test: DownloadBesideTests.aFileThatTookTheNameMeanwhileKeepsItsPlace
- An extension's "overwrite" that can't replace what's there (a folder, a package, a link) → saved under a new name beside the file the extension chose, not in Downloads.
  Test: DownloadBesideTests.anOverwriteBlockedByAFolderSavesBesideIt

## What a page may save
- A file sent as an attachment, or one Zigzag can't show → saved; web pages and anything else it can show open as pages.
  Test: DownloadPolicyTests.anAttachmentIsSavedNotShown
- A file you went to yourself (a click, a typed or pasted address, and its redirects) → always saves.
  Test: DownloadPolicyTests.whereYouSentThePageAlwaysSaves
- A download nobody clicked for → one goes through, then more are blocked for 30 seconds unless you click or type.
  Test: DownloadPolicyTests.downloadsNobodyClickedForDontComeInAStream
- A click or key in the page since the last download nobody clicked for → the next one the page starts goes through, even after it waited on its server.
  Test: DownloadPolicyTests.aClickInThePageCountsForItsNextDownload
- A hidden frame handing over a file the page made after your click (an export) → saved under the name the server gives, like the page's own download; a burst of them is held back the same way.
  Test: DownloadPolicyTests.aFrameSavesLikeThePageItIsIn
  Test: PageDownloadsTests.aHiddenFrameHandingOverAnExportSaves
  Test: PageDownloadsTests.aHiddenFrameNobodyClickedForSavesOnceThenAfterAClick
- A download held back → a note says the page's download was blocked; a frame's says a frame in the page started it.
  Test: DownloadPolicyTests.aFramesFileAnswersToTheFramesOwnSites
- A page's own file (a blob: or data: link with a download name, revoked right after its click, or never added to the page) → saved under that name.
  Test: PageDownloadsTests.aBlobRevokedRightAfterItsClickSaves
  Test: PageDownloadsTests.aDataAddressSavesUnderItsName
  Test: PageDownloadsTests.anAnchorNeverAddedToThePageSaves
- A page's file made after it fetched something, with no click left → saved under its download name.
  Test: PageDownloadsTests.aFetchedBlobClickedAfterAnAwaitSaves
- A page's own file opened in a new window, or a form answered with an attachment → saved.
  Test: PageDownloadsTests.aBlobOpenedInANewWindowSaves
  Test: PageDownloadsTests.aFormPostAnsweredWithAnAttachmentSaves
- A download link to another origin → opens like any link; the download name only counts on the page's own origin, as in Chrome and Safari.
  Test: PageDownloadsTests.anotherOriginsDownloadLinkOpens

## Asking before a site downloads
- Out of the box → off; sites download without a question.
  Test: SitePermissionsPolicyTests.askingBeforeADownloadIsOffByDefault
- Ask before a site downloads files, in Settings › Privacy → a site's first file asks; Allow with Remember is kept, so its next one doesn't.
  Test: SitePermissionsPolicyTests.askingOnceKeepsTheAnswerForTheSite
- A Block kept for a site → its downloads stop, with asking off too.
  Test: SitePermissionsPolicyTests.aStoredBlockWinsWithTheSettingOff
- A frame's file → asks as the page's own would, naming the page's site; a Block kept for the frame's site or the page's stops it, with asking off too.
  Test: PageDownloadsTests.aHiddenFrameAsksWhenAskingIsOn
  Test: PageDownloadsTests.aBlockForTheFramesSiteOrThePagesStopsAFramesFile
  Test: DownloadPolicyTests.aFramesFileAnswersToTheFramesOwnSites

## Choosing files to upload
- A page's upload field that lists what it takes → other files are grayed out in the file picker; a group such as images or text takes every kind of it. A list with a type macOS doesn't know → any file can be chosen.
  Test: FilePickerTypesTests.aGroupOfTypesTakesEachOfThem
  Test: FilePickerTypesTests.aTypeMacOSDoesNotKnowLetsAnyFileBeChosen
  Test: FilePickerTypesTests.aListOfKnownTypesStillNarrows

## The downloads panel
- The sidebar's download button → the downloads that came in within the last hour, counted from when each was done, and any under way or paused, newest at the top, at most five, or the newest alone when none is that recent; Show All Downloads at the bottom for the earlier ones, or Open Downloads Folder when there are none.
  Test: DownloadsPanelListTests.openedYourselfItListsTheRecentOnesNewestFirst
- Show All Downloads → every download, newest at the top, as many as fit above the button (five at least, twelve at most), and Open Downloads Folder at the bottom.
  Test: DownloadsPanelListTests.showAllListsAsManyAsFitNewestFirst
- The saved list → still the list an older Zigzag reads; one from a newer Zigzag, which says its version, is left as it is and said, and one that can't be read is set aside and said, never saved over.
  Test: DownloadStoreVersionTests.aDownloadsFileFromBeforeTheVersionStillReads
  Test: DownloadStoreVersionTests.aNewerDownloadsFileIsLeftAsItIs
- While something downloads, the button's circle → a progress ring that reads on every space color, light or dark: a 2pt ring over a full track as heavy, on the icon's own circle and centered on its arrow, in the space's accent where it stands out from the sidebar and its ink where it wouldn't; it eases forward, then fills, fades and shows a check when done.
  Test: DownloadsRingTests.theRingAndItsTrackLieOnTheIconsCircle
  Test: DownloadsRingTests.theProgressReadsOnEverySpaceColor
  Test: DownloadsRingTests.theTrackShowsAndTheProgressStandsApartFromIt
- The last download under way canceled, paused or failed → its ring fades where it stands and the arrow stays: the full ring and the check are for a file that has arrived. The next download's ring starts from empty.
  Test: DownloadsRingTests.onlyAFileThatArrivedShowsTheCheck
  Test: DownloadsRingTests.theNextRingStartsFromEmpty
- A download starting → as it lands in the Downloads button, the panel opens on just that one with its progress, and Show All Downloads for the rest, in the window it was clicked in, key yet or not; it closes six seconds after the file is done unless you're using it. Over the command bar or another panel it doesn't open, and a panel left open in another window or on its way out gives way to it.
  Test: DownloadStartTests.aLandingDownloadOpensThePanelOnIt
  Test: DownloadStartTests.aLandingOpensThePanelInItsOwnWindow
- Download Again, or a Try Again that starts over → flies, shows in the panel and asks where to save in the window it was clicked in, as a new download does, whichever window opened first; from the edge sidebar, in the browser window behind it.
  Test: DownloadStartTests.downloadAgainShowsInTheWindowItWasClickedIn
  Test: DownloadStartTests.tryAgainInTheEdgeSidebarAsksOnTheBrowserWindow
  Test: DownloadStartTests.tryAgainOnTheNoticeShowsInItsWindow
- A download done or failed while no panel in its window shows it → a notice says so once for each try, with Show or Try Again.
  Test: DownloadStartTests.eachTrySaysHowItEnded
- A download clicked on a site slow to answer → shown at once (with Ask Each Time, once its place is chosen), before the site sends the file, its row saying Starting…; it isn't shown a second time when its file is chosen.
  Test: DownloadStartTests.aClickedDownloadShowsBeforeTheServerAnswers
- The same download clicked again in the same tab while it's still starting → no second download; the panel shows the one already coming. In a pop-up window, no second download either.
  Test: DownloadStartTests.aSecondClickWhileStartingDoesNotDownloadTwice
- The same download clicked again once the first has its file → downloaded again, under a name of its own.
  Test: DownloadStartTests.aRepeatAfterTheFirstStartedDownloadsAgain
- Ask Each Time → nothing shows until a place is chosen; the save sheet opens on the window it was clicked in, brought to the front, and a second click while it's coming asks nothing more. Save → once the sheet has slid away, the file flies from the pointer into the Downloads button and the panel shows it, as a download without the sheet does.
  Test: DownloadStartTests.askEachTimeShowsTheDownloadOnceAPlaceIsChosenAndAsksOnItsWindow
  Test: DownloadStartTests.aSecondClickWhileTheSheetIsComingAsksOnce
  Test: DownloadStartTests.theFlightWaitsForTheSheetToGo
- Ask Each Time's sheet cancelled → no row, no panel, no flight and no file; a panel that opened only for a download that's gone closes, one you opened yourself stays.
  Test: DownloadStartTests.aCancelledSaveSheetLeavesNoTrace
  Test: DownloadStartTests.aPanelOpenedForAGoneDownloadCloses
- Ask Each Time with a link that opens Zigzag Mini only for a download (from another app) → the Mini stays while its save sheet is up and closes once you save or cancel (#726).
  Test: DownloadStartTests.zigzagMiniStaysUntilItsSaveSheetIsAnswered
- A window closed while its save sheet is up → the download is cancelled, as if Cancel were pressed; it never waits for a place.
  Test: DownloadStartTests.aWindowClosedUnderItsSaveSheetCancelsTheDownload
- A download finishing in the window you're using → the panel opens again on just that file, marked Just downloaded, with any still coming in and Show All Downloads for the rest; it closes six seconds later unless you're using it. Over the command bar or another panel it doesn't open.
  Test: DownloadsPanelListTests.aFinishedDownloadIsShownAloneWithTheRestBehindShowAll
- A second download done while the panel is still up for the first → it's the one marked Just downloaded, though it may have begun earlier, and the six seconds are its own.
  Test: DownloadsPanelLayoutTests.theLatestDownloadsTimeIsTheOneThatCounts
  Test: DownloadsPanelListTests.aLongDownloadCountsFromItsEnd
- The window made taller or shorter with Downloads or the Minis open → the panel stays just above its button.
  Test: DownloadsPanelLayoutTests.thePanelStaysAboveItsButtonAsTheWindowIsResized
- With the sidebar hidden, a download started as the button standing in for Downloads is leaving → the button stays, the file lands in it, and an update's card moves above it.
  Test: DownloadsPanelLayoutTests.theStandInButtonComesBackOnItsWayOut
- Drag a finished download out of the panel → it goes as a file from Finder does, to another app or onto a page in Zigzag.
  No test yet.
- The panel's width → wide enough for every label, at the narrowest sidebar, in English and Chinese.
  Test: DownloadsPanelLayoutTests.everyLabelFitsAtTheNarrowestSidebar
- The panel's size with downloads in it → one width whatever its rows say, a long name shortened in the middle and a long status wrapped onto up to three lines, its row taller for it; taller with each row until no more fit above the button, then the rows scroll inside it (#740).
  Test: DownloadsPanelLayoutTests.theWidthNeverFollowsTheRows
  Test: DownloadsPanelLayoutTests.manyRowsScrollInsideThePanel
  Test: DownloadsPanelLayoutTests.aLongStatusWrapsAndShowsWhole
- A download that stops arriving → within a quarter of a second, the ring and the row show the progress it last reached, not the figure from before it stopped; while it comes in, they change at most four times a second.
  Test: ProgressThrottleTests.theLastSampleOfAStallIsTheOneThatArrives
  Test: ProgressThrottleTests.aReportAfterTheWindowSendsAtOnceAndDropsTheFoldedOne
- A server that doesn't say how big the file is (no length, sent in chunks, or compressed on the way) → the row shows how much has come and keeps counting, with no total, no time left and an empty bar; Pause works as for any other. Two at once each count their own.
  Test: DownloadProgressTests.theRowCountsWhatHasCome
  Test: DownloadProgressTests.twoAtOnceEachCountTheirOwn
- A download done, paused or stopped → its last figure stays; progress still on its way never changes it.
  Test: DownloadProgressTests.nothingChangesTheRowAfterTheEnd
- A download completing → the whole ring at once, even within that quarter of a second.
  Test: ProgressThrottleTests.theFinishIsNeverHeldBack
- A row → the file's icon, name and progress or size; Pause and Cancel while coming in, Show in Finder when done, Try Again when a failed one can be, Download Again when the file was moved or deleted.
  No test yet.
- A row still coming in → its name, progress and bar sit as one block with even room above and below, the bar as thick as the update card's.
  Test: DownloadsPanelLayoutTests.aRowUnderWayHasEvenRoomAboveAndBelow
- A download canceled, or whose file was moved or deleted → its row says so in words, as solid as any other, never faded.
  Test: DownloadsPanelMissingFileTests.aCanceledOrMissingRowIsNotFaded
- A finished download's file moved or deleted while the panel is open → its row says Moved or deleted once you come back to Zigzag, without reopening the panel.
  Test: DownloadsPanelMissingFileTests.aDeletedFileIsNoticedWhileThePanelIsOpen
  Test: DownloadsPanelMissingFileTests.theOpenPanelReadsItsRowsAgainWhenTheAppComesForward
- A row still coming in → a click opens the file when it finishes, once. Hovering or tabbing to the row shows a glyph beside Pause and Cancel, which keep their places, saying the click will do that; once clicked it stays, in the space's accent, and says the file opens; a type Open refuses is never promised. Cancel and Remove forget the promise.
  Test: DownloadsOpenWhenFinishedTests.aClickWhileComingInOpensOnCompletion
  Test: DownloadsOpenWhenFinishedTests.theGlyphTakesTheAccentOnceClicked
  Test: DownloadsOpenWhenFinishedTests.aRefusedTypeIsNeverPromisedAndNeverOpens
  Test: DownloadsOpenWhenFinishedTests.aStoppedDownloadForgetsThePromise
- A handed-off row → says where its file went, in the same words the notice over the page used, rather than the size alone; a file macOS has since cleared keeps that sentence and adds that it's gone.
  Test: HandoffPanelTests.aHandedOffDownloadSaysWhereItWentInTheToastsWords
  Test: HandoffPanelTests.onlyASuccessfulHandoffSaysWhereItWent
- A File handoff's row → the rule's line, Show in Finder and a click that opens the file Zigzag downloaded, in Downloads or Temporary Files while it's there; a file macOS has cleared keeps the line, adds Moved or deleted, and offers Download Again from the web or Remove. A URL handoff's row stays a record with no file, button or gesture.
  Test: HandoffPanelTests.aHandedOffFileRowOffersItsFile
  Test: HandoffPanelTests.aHandedOffFilesButtonShowsItInFinder
  Test: HandoffPanelTests.aHandedOffFileThatIsGoneOffersWhatItCan
  Test: HandoffPanelTests.aHandedOffURLRowOffersNoFileActions
- A URL handoff → a row of its own: the download's name, a magnet link's own name, or the link's last path component (or its host when the path is empty), the rule's own line, and no file, Open or Show in Finder; it is a record, not a download.
  Test: HandoffPanelTests.aURLHandoffIsListedWithItsLineAndNoFile
  Test: HandoffPanelTests.aHandoffRecordIsNamedByWhatItCarried
  Test: HandoffPanelTests.aHandedOffURLRowOffersNoFileActions
- A handed-off link → stays in the panel after its toast and after a relaunch, saved with the newest 50; a private window's is listed only there and never saved.
  Test: HandoffPanelTests.aHandedOffURLSurvivesSaveAndReload
  Test: HandoffPanelTests.aPrivateHandoffIsListedOnlyInPrivateWindowsAndNeverSaved
- A handoff completing → the sidebar's downloads ring pulses once, unless a download under way already shows on it; the Dock bounces once only when Zigzag isn't frontmost.
  Test: DownloadsRingTests.aHandoffPulsesTheDownloadsRing
  Test: HandoffAttentionTests.aHandoffBouncesTheDockOnlyWhenZigzagIsNotFrontmost
- A URL handoff → flies to the Downloads button as it is attempted, with the link glyph, and lands there: the panel opens on its row if it is there by then, otherwise the ring pulses. A File handoff's download already flew at its start; its completion adds no second arc.
  Test: HandoffFlightTests.onlyAHandoffWithNoDownloadFliesAtTheAttempt
  Test: HandoffFlightTests.aURLHandoffFliesAsItIsAttempted
  Test: HandoffFlightTests.aFailedURLHandoffStillFlew
  Test: HandoffFlightTests.aHandoffFliesOnlyInItsOwnWindowAndKind
  Test: HandoffFlightTests.aHandoffLandsAtOnceUnderReduceMotion

## Download rules
- Rules in Settings › Downloads → the first one that matches, top to bottom, takes the download.
  Test: DownloadRuleTests.firstMatchWinsTopToBottom
- The rules file → still the list an older Zigzag reads; one from a newer Zigzag, which says its version, is left as it is and said, and one that can't be read is set aside and said.
  Test: DownloadStoreVersionTests.aRulesFileFromBeforeTheVersionStillReads
  Test: DownloadStoreVersionTests.aNewerRulesFileIsLeftAsItIs
  Test: DownloadStoreVersionTests.anUnreadableRulesFileIsSetAsideAndSaid
- Each rule in Settings › Downloads → a box headed by its name, switch, Change and Delete, its saved answers inside; dragging the box changes the order, and a rule with no answers is a box with no chevron.
  Test: SettingsLazyBuildTests.eachDownloadRuleIsABoxWithItsAnswersInside
- A rule or file type turned on or off → its switch flips where it is, and the keyboard stays on it.
  Test: SettingsLazyBuildTests.aRulesSwitchStaysPutWhenFlipped
- × on a saved answer in a rule's box → that answer alone is forgotten, and the rules stay where they are, ready for the next click.
  Test: SettingsLazyBuildTests.forgettingARulesAnswerKeepsTheListLaidOut
- Another profile chosen in Settings → each rule's box lists that profile's answers, and × forgets the one listed.
  Test: SettingsLazyBuildTests.theRulesListTheAnswersOfTheProfileChosen
- A rule that hands downloads to an app, a script or a service → asks first: Don't Allow, Save in Zigzag or Hand Off.
  No test yet.
- A download its rule couldn't hand off (the app or script is gone, the service can't be reached) → Zigzag says so and saves the file as any other, without trying the rule again for it; one copy, though its link was clicked again meanwhile.
  Test: PageDownloadsTests.aDownloadThatCouldNotBeHandedOffIsSaved
  Test: PageDownloadsTests.aDownloadClickedTwiceThatCouldNotBeHandedOffIsSavedOnce
  Test: DownloadRuleTests.aDownloadNobodyTakesIsSavedForItsLastClick
- Always for the rule on that question → the answer holds on every site.
  Test: DownloadRuleTests.aRulesOwnAnswerStandsForEverySite
- A tab in the background or Zigzag behind another app → no question; the file saves in Zigzag unless an answer was kept.
  Test: DownloadRuleTests.aQuestionIsOnlyAskedWhereItCanBeSeen
- A clicked link that redirects to a sign-in → signs in in its tab, whatever Links and Downloads rule covers the sign-in's site; a redirect anywhere else is still the rule's.
  Test: ClickedLinkTests.aRedirectToASignInIsNeverTakenByALinkRule
- Hand Off kept on an Open URL rule that still asks where to open → where that question can't be seen (a tab in the background, a pop-up, Zigzag behind another app) the link opens or the file saves in Zigzag, as with no answer kept.
  Test: DownloadRuleTests.aKeptHandOffThatAsksWhereNeedsItsQuestionSeen
  Test: PageDownloadsTests.aPopupsFileIsSavedWhenItsRuleStillAsksWhere
- A file from another server than the page's → its handoff is asked about, and answered, for the page's site, through redirects too, and in the tab, window or Zigzag Mini its link opens of its own; an address you typed is asked about for the site it ends at.
  Test: PageDownloadsTests.aFileOnAnotherServerIsHandedOffForItsPage
  Test: PageDownloadsTests.aPopupsFileOnAnotherServerIsHandedOffForItsPage
  Test: PageDownloadsTests.thePagesAnswerCoversAFileOnAnotherServer
  Test: PageDownloadsTests.aLinkOpenedInATabOfItsOwnIsHandedOffForItsPage
  Test: DownloadCoordinatorTests.aLinkGoesWithItsOwnAddressOnce
- A site's cookies → go along only for the page's own site or a link you clicked.
  Test: DownloadRuleTests.cookiesGoOnlyToThePagesOwnSiteOrAClick
  Test: PageDownloadsTests.aFileOnAnotherServerIsHandedOffForItsPage
  Test: PageDownloadsTests.aLinkOpenedInATabOfItsOwnIsHandedOffForItsPage
  Test: PageDownloadsTests.aNewTabLinksFileIsHandedOffAsClicked
- A file type rule → saves those files to its folder, or saves them and opens them in the Mac's app.
  Test: DownloadRuleTests.aDestinationIsTheFirstThatMatches
- An Open rule's Keep in → the downloads folder, by the name Save downloads to shows, the first choice and what older rules read, follows Save downloads to; Temporary Files uses Zigzag's own `0o700` folder inside the system temporary folder; Other Folder saves to the rule's own folder. The note under the fields says where the file goes for what's picked.
  Test: DownloadRuleTests.theKeepInChoicesAndNoteSayWhereTheFileGoes
  Test: DownloadRuleTests.aDestinationIsReadAsAPlaceToSave
  Test: DownloadRuleTests.anOlderOpenRuleIsDefaultEvenWithAFolderStored
  Test: DownloadRuleTests.theOpenPlaceChoiceIsOnlyForOpen
- An Open rule's Other Folder that's gone (deleted, its disk ejected) → the file is saved where Save downloads to says and still opens.
  Test: DownloadRuleTests.aDestinationIsReadAsAPlaceToSave
- An Open rule on Temporary Files for a file that won't open (a private window the rule isn't allowed in, no app for it, or resumed after a quit) → it's saved where Save downloads to says instead, not left where macOS clears it.
  Test: DownloadRuleTests.aTemporaryOpenThatWontOpenIsSavedToDownloads
  Test: HandoffFolderTests.anOpenRulesFileThatWontOpenMovesToDownloads
- A handoff rule by file type → sends every download whose own name ends in one of its extensions, whatever its address says; links have no name, so they never match.
  Test: DownloadRuleTests.aFileTypeHandoffMatchesTheDownloadsNameAndNeverALink
- An Open URL rule set to Zigzag Mini → opens it for a link in a pop-up too, on the pop-up's profile, and for a magnet link kept in the sidebar, in the window's space. Where nothing can open, the link carries on as if no rule had matched.
  Test: PageDownloadsTests.aPopupsLinkOpensInZigzagMini
  Test: PageDownloadsTests.aLinkWithNoPageOpensInZigzagMini
- A rule's Hand off set to File → Zigzag saves the download in Downloads first, then hands the saved file to the action; a link still hands off its address.
  Test: DownloadRuleTests.onlyDownloadsHandOffASavedFile
- A File handoff rule's Save handoffs to → the downloads folder, by the name Save downloads to shows, which stores nothing, so a rule that predates this saves exactly as before, or Temporary Files, the system's temporary folder. A row names the place once, inside the rule's own sentence, and only Temporary Files names it; a rule that also catches links says in a sentence of its own that only the download is saved first, and where.
  Test: HandoffPlaceTests.nothingIsWrittenForDefault
  Test: HandoffPlaceTests.aRetroactiveRecordBehavesAsToday
  Test: HandoffPlaceTests.theRulesChoiceDecides
  Test: HandoffPlaceTests.aFileHandoffRowNamesThePlaceInItsOwnSentence
- Hand off switched in a rule's sheet → Save handoffs to shows for File and hides for URL, at once.
  Test: DownloadRuleTests.switchingHandOffShowsWhereHandoffsAreSaved
- A rule's sheet → says what File does right under Hand off, and what a service's parameters take right under Parameters, `{secret}` for the Token field's text included.
  Test: DownloadRuleTests.theSheetsNotesSitUnderWhatTheyExplain
- Opens in, in an Open URL rule's sheet → its tooltip says Ask lets you choose where each web address opens.
  Test: DownloadRuleTests.theOpensInTooltipNamesAsk
- A service rule whose Endpoint has no `http://` or `https://`, or whose Parameters aren't a JSON array → Add and Save stay greyed, following the typing, and their tooltip and the marked field's say what's needed; a rule already saved keeps running as it is until it's edited.
  Test: DownloadRuleTests.aServiceRuleThatCouldNeverWorkIsHeldBack
  Test: DownloadRuleTests.theParametersAreCheckedAsTheyAreTyped
- A rule's sheet taller than its window → its fields scroll, with a line over the buttons while there's more below and one under the heading while there's more above.
  Test: FormSheetTests.aTallFormShowsThereIsMoreToScroll
- A File handoff under Default → its file is saved where Save downloads to puts downloads, as before; under Temporary Files it waits in the temporary folder, which macOS clears, so there is no copy in Downloads to clean up afterwards. A handoff that fails or is declined moves its file to the downloads folder.
  Test: HandoffFolderTests.aFileNotHandedOffMovesToDownloads
  Test: HandoffPlaceTests.handoffFilesGoWhereSaveHandoffsToSays
  Test: HandoffFolderTests.theFolderIsInsideTheSystemTemporaryFolder
  Test: HandoffFolderTests.askingForTheFolderMakesNothing
  Test: HandoffFolderTests.theFolderIsMadeOwnerOnly
- A row clicked to open when it finished whose file waited in Temporary Files and wasn't handed off → it's moved to Downloads first and opens there.
  Test: HandoffFolderTests.aFileNotHandedOffOpensWhereItWasMoved
- A File handoff's templates → `{file}` is the saved file's path and `{file_url}` its file URL, while `{link}` stays the address.
  Test: DownloadRuleTests.fileTokensAreTheSavedFileAndNothingWithoutOne
- A handoff's `{filename}` → the name the server sent with the file or WebKit gave the download, or the saved file's for a File handoff; taken before any response (a clicked download link), it is only a guess from the address, which still decides whether a file type rule matches and names the handoff's row.
  Test: DownloadRuleTests.aNameIsKnownOnlyWhenTheServerOrWebKitGaveIt
  Test: DownloadRuleTests.aGuessedNameStillMatchesAFileTypeRuleAndNamesItsRow
  Test: PageDownloadsTests.aRespondedNameIsHandedOffAsKnown
  Test: PageDownloadsTests.anUnnamedResponseIsHandedOffAsAGuess
  Test: PageDownloadsTests.aClickedDownloadLinkIsHandedOffAsAGuess
  Test: PageDownloadsTests.aDownloadStartedDirectlyIsHandedOffUnderWebKitsName
- A handoff's `{mime}` → the type the server sent, for every download that has an answer from it: one the page starts itself, Download Linked File, or a File handoff answered at the click.
  Test: PageDownloadsTests.aDownloadStartedDirectlyIsHandedOffWithItsType
  Test: PageDownloadsTests.aClickedDownloadLinkHandsOffItsFileWithItsType
- A JSON-RPC or XML-RPC rule's parameter that is only `{filename}`, when the name is a guess → left out, the member with its key or the item from its list, so the service names the file itself (aria2's `out`); a known name is sent.
  Test: DownloadRuleTests.aKnownNameIsSentAndAGuessedOneIsLeftToTheService
- A guessed name inside a longer value, in a script's arguments or `ZIGZAG_FILENAME`, an Open URL template or a folder → used as it is; a call's own parameters, the outermost list, are read by place, so none is left out.
  Test: DownloadRuleTests.aGuessedNameStillFillsWhereItCannotBeLeftOut
- A parameter that is only one token with no value (`{referrer}`, `{cookie_header}`, `{cookies}`, `{mime}`, `{space}`, `{file}`, `{file_url}`, `{secret}`, `{host}`, `{path}`, `{query}`) → left out the same way; written text, an empty value included, and `{file_raw}` are always sent.
  Test: DownloadRuleTests.aParameterThatIsOneEmptyTokenIsLeftOut
  Test: DownloadRuleTests.aFilesBytesAreNeverLeftOut
- The test address in Settings › Downloads → under the matching rule, what it would send for that address: a service's parameters as the handoff builds them, so a typed address, whose name is only a guess, shows no member that is only `{filename}`; a File rule tested as a download has its saved file's name.
  Test: DownloadRuleTests.theTestAddressPreviewIsWhatTheHandoffBuilds
- The same link or download clicked again in the same tab or pop-up while its rule's question is still up or its handoff is still being sent → handed off once, and both clicks get that one's answer; once it is done, a click hands it off again.
  Test: DownloadRuleTests.aSecondClickWhileHandingOffIsNotHandedOffAgain
  Test: PageDownloadsTests.aNewTabLinkClickedTwiceIsHandedOffOnce
- A link that opens a tab or Zigzag Mini of its own (its page's doing, ⌘, ⇧, a pinned page's link to another site), left in the browser at its rule's question, put off included → it opens there, and that rule isn't asked again for the file it turns out to be; another rule still may take it.
  Test: PageDownloadsTests.aNewTabLinkLeftInTheBrowserIsNotAskedAboutAgain
  Test: PageDownloadsTests.aPinnedPagesLinkLeftInTheBrowserIsNotAskedAboutAgain
  Test: PageDownloadsTests.aNewTabLinksQuestionPutOffIsAskedOnce
  Test: PageDownloadsTests.aResultsNewTabKeepsWhatWasAskedAboutItsLink
- A token in a rule's folder → one folder's name: a `/`, `:` or leading dot in the server's file name or type, the space's name or the address can't climb out of the folder or pick another.
  Test: DownloadRuleTests.aFoldersTokensCantClimbOut
- `{file_raw}` → the saved file's own bytes, base64, for a service that loads the metafile itself; an XML-RPC body sends it as `<base64>` and a JSON-RPC body as base64 text.
  Test: DownloadRuleTests.aFileTokenIsBytesInABody
  Test: DownloadRuleTests.anxmlrpcBodyCarriesTheFileAsBase64
  Test: DownloadRuleTests.aJsonBodyCarriesTheBytesAsBase64Text
- `{file_raw}` with no saved file → the handoff fails and says why, rather than sending an empty value the service refuses obscurely.
  Test: DownloadRuleTests.aRuleThatSendsBytesSaysSoWhenThereAreNone
- `{file_raw}` on a file past 16 MB → refused by size without reading it, since a rule may catch something far bigger than a metafile.
  Test: DownloadRuleTests.aFileTooLargeToSendIsRefusedRatherThanRead
- `{file_raw}` anywhere but a JSON-RPC or XML-RPC rule's parameters → empty, so a script, an Open URL template or a folder never reads the file.
  Test: DownloadRuleTests.onlyAServicesParametersReadTheFile
  Test: DownloadRuleTests.aFileTokenInsideTextStillSaysWhenThereIsNoFile
- A JSON-RPC or XML-RPC rule's username and password → kept in the Keychain with the address they were entered for and sent as `Authorization: Basic`; an address with `user:pass@` has them moved there.
  Test: DownloadRuleTests.endpointCredentialsKeepAnyPasswordAndOnlyTheirAddress
  Test: DownloadRuleTests.anEndpointHandsItsCredentialsOver
- Send to rTorrent → catches `.torrent` files and hands over the metafile itself with `load.raw_start`, so a tracker's cookie-based passkey works.
  Test: DownloadRuleTests.theRTorrentPresetSendsTheMetafileItself
- A rule saved before Hand off existed → keeps handing off its URL.
  Test: DownloadRuleTests.aFileHandoffIsOptInAndOlderRulesKeepTheURL
- A File handoff whose download fails or is cancelled → nothing is handed off. A download you cancel or remove says nothing; only a failure says the download didn't finish.
  Test: DownloadRuleTests.aCancelledFileHandoffSaysNothing
- A site that refuses the download after Hand Off → its File handoff is dropped at once.
  Test: DownloadRuleTests.aRefusedDownloadDropsItsFileHandoff
- Open for apps, scripts, installers, archives and web pages → never opens them; they're only saved.
  Test: DownloadRuleTests.anOpenNeverTakesAnAppScriptOrArchive

## Firefox add-ons
- Add to Zigzag on addons.mozilla.org → the .xpi goes to the install sheet, not to Downloads.
  Test: DownloadPolicyTests.firefoxPackagesAreInstalledNotSaved
- An .xpi from any other site, or another file than the store names → a plain download.
  Test: AddonsMozillaPageTests.onlyTheStoresOwnDownloadPathIsAPackage

## Private windows
- A private window's downloads → listed only in private windows, gone from the list when the last one closes; the files stay.
  Test: QuitDownloadsTests.closingTheLastPrivateWindowTakesItsParts
- A private download paused, canceled or failed when the last private window closes, or cut off after that → the part it left goes too.
  Test: QuitDownloadsTests.closingTheLastPrivateWindowTakesItsParts
  Test: DownloadStartTests.aPrivateDownloadThatFailsAfterItsWindowLeavesNoPart
  Test: QuitDownloadsTests.anotherAppsFileUnderAPartsNameStays
- A private download still coming in when the last private window closes → it goes on and its file is saved, but no later private window lists it or shows it as done.
  Test: DownloadStartTests.aPrivateDownloadThatOutlivesItsWindowIsListedNowhere
- A private download tried again, or a private link being handed off, as the last private window closes → no private window opened later lists it.
  Test: DownloadStartTests.aPrivateDownloadTriedAgainAsItsWindowClosesIsListedNowhere
  Test: HandoffPanelTests.aPrivateHandoffThatOutlivesItsWindowIsListedNowhere
- A download rule → runs in private windows only when allowed there.
  Test: DownloadRuleTests.privateWindowsRunOnlyTheRulesLetIn
- Allow with Remember on a private window's download question → holds for that page; nothing is kept for the site.
  Test: SitePermissionsPolicyTests.aDownloadDenyIsKeptForTheSiteAndAPrivateTabKeepsNothing

## Quitting
- Quit while files download → the sheet counts the ones that will be in Downloads after the next launch, pauses them where they are and writes them down before Zigzag ends; a finished download whose list save is still queued is on disk too.
  Test: QuitDownloadsTests.quittingPausesAndKeepsWhatItCanResume
  Test: QuitDownloadsTests.theListIsOnDiskBeforeZigzagEnds
- A paused download with more than 50 newer ones finished or handed off → still listed after the next launch; only those stop at the newest 50.
  Test: QuitDownloadsTests.aPausedDownloadIsKeptUnderFiftyNewerOnes
- A paused download whose disk isn't connected → still listed, its row saying which folder is on a disk that isn't connected; Resume leaves it paused until the disk is back, then it goes on where it stopped.
  Test: DownloadFolderTests.aPausedDownloadWaitsForItsDisk
- A download that can't be kept (a file the page made itself, one still waiting for its place, or a private window's) → the quit sheet says it will be cancelled instead of promising it resumes, and AI apps' downloads are never counted.
  Test: QuitDownloadsTests.theQuitSheetCountsOnlyDownloadsThatComeBack
  Test: QuitDownloadsTests.theQuitSheetSaysWhatWillBeLost
- Quit → the part of a canceled download, of one the quit sheet says it cancels, and of a private one that isn't done goes; the part of any other paused or failed download, every whole file, and a file another app has under a part's name since stay.
  Test: QuitDownloadsTests.quittingTakesThePartsOfDownloadsItGivesUp
  Test: QuitDownloadsTests.anotherAppsFileUnderAPartsNameStays
- Quit from another app, with Zigzag hidden or with its windows in the Dock, while files download → Zigzag comes to the front and a window back out of the Dock, to ask there. With no browser window in sight, a Zigzag Mini, an installed app's window or a pop-up in sight asks, but never a Mini over a page or beside the edge sidebar. With no window at all it quits.
  Test: QuitDownloadsTests.theQuitSheetFindsAWindowYouCanSee
  Test: QuitDownloadsTests.theWindowThatAsksComesOutOfTheDock
  Test: InPageMiniHostTests.quittingNeverAsksInADockedMini
- Close the window that asks before quitting → the quit is called off.
  Test: QuitDownloadsTests.theWindowThatAsksComesOutOfTheDock
- A list save that fails at quit → tried once more, so a disk busy for a moment doesn't lose the list.
  Test: QuitDownloadsTests.aFailedWriteIsTriedOnceMore

## Extensions
- An extension's download → shows in Downloads like any other, under a plain file name that stays in the folder.
  Test: ExtensionBridgeTests.downloadNamesCantClimbOut
- An extension saving a blob: → only one it made itself, read from its own page.
  Test: ExtensionBridgeTests.blobDownloadsKnowWhichExtensionMadeThem
- An extension's blob: or data: download, one or several at once → saved whole under its name, and the extension hears it's complete (onChanged, search).
  Test: ExtensionDownloadsTests.aSingleFileStyleSaveFinishesAndSaysSo
  Test: ExtensionDownloadsTests.freshBlobsOnAWarmExtensionPage
  Test: ExtensionDownloadsTests.aMissingBlobRetriesOnceOnTheSameRowUnlessCancelled
- An extension → sees only its own profile's downloads, and a private window's only when allowed there.
  Test: ExtensionBridgeTests.privateDownloadsOnlyToAnExtensionAllowedThere
- An extension's search or erase → takes only the downloads every filter it gives matches, so clearing old ones leaves today's and paused ones.
  Test: ExtensionDownloadListTests.eraseTakesOnlyWhatItsFiltersMatch
  Test: ExtensionDownloadListTests.searchGoesByEachFilterGiven
- A filter Zigzag has nothing to go by (when a download ended, its type) or can't read → the search or erase fails and names it, and nothing leaves the list.
  Test: ExtensionDownloadListTests.aFilterZigzagCantApplyErasesNothing
- An extension's resume → goes on with a paused download, or a failed one that can pick up where it stopped, in the same row; `canResume` is true only for those. The file it finishes is the extension's own to overwrite.
  Test: ExtensionDownloadsTests.resumeGoesOnWithAFailedDownload
- A download's progress, with an extension listening → only that download is looked at again; one that joined or left the list with it is told too.
  Test: ExtensionDownloadListTests.aChangeOfOneDownloadLooksOnlyAtThatOne
- An extension's removeFile → the file goes to the Trash, and the extension hears at once that it's gone (onChanged, `exists`).
  Test: ExtensionDownloadListTests.removingAFileSaysItsGone
