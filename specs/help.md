# Help

## Report a Problem
- Help › Report a Problem → one sheet with every way to send it: Email Report, the support address with Copy, Report on GitHub and Show Report, each on its own row, plus Show Debug Recording in Finder when a recording is saved, and a line saying a debug recording, a screenshot or a video (.mov or .mp4) can be dragged into the email or the GitHub page, and the report the same way. Done or Escape closes it.
  Test: ReportChannelsTests.reportSheetRowShowsTheLatestRecordingSummary
- Report on GitHub → a new issue from the bug report form opens in a Zigzag tab, its title and Zigzag's version, macOS's version and the Mac's model filled in, and nothing else: never a line of the report.
  Test: ReportChannelsTests.theGitHubIssueCarriesOnlyVersionsAndTheMac
  Test: ReportChannelsTests.theLiveGitHubIssueLeavesTheReportOut
- Copy beside the support address → the address is on the clipboard, to paste into any mail app, and the button says Copied for a moment; the sheet stays.
  Test: ReportChannelsTests.copyPutsTheAddressOnTheClipboard
- Show Report → the report is written where Zigzag keeps its diagnostics and shown selected in Finder, to read or drag into an email or issue; the sheet stays.
  Test: ReportChannelsTests.showReportHasAFileToDrag
- A debug recording is saved → Report a Problem has a Debug recording line with when it started, how long it ran and how big it is, never its path, and Show Debug Recording in Finder reveals it. Email Report attaches only the report and available crash files. A recording can be dragged in by hand.
  Test: ReportChannelsTests.debugRecordingMetadataNamesOnlyTimeDurationAndSize
  Test: ReportChannelsTests.reportSheetRowShowsTheLatestRecordingSummary
  Test: ReportChannelsTests.emailIncludesOnlyTheReportAndExistingCrashFiles
- Email Report with a mail app → a new message with the report attached, and the sheet closes.
  No test yet.
- Email Report when mail links open in a web browser (webmail) → the email still opens there, the report shows in Finder to drag in, and the sheet stays, with the address to copy. Zigzag never changes which app handles mail.
  Test: ReportChannelsTests.aMailHandlerThatOpensWebPagesIsABrowser
- The Dock icon's menu → Show Problem Report in Finder writes the whole report where Show Report does and shows it selected in Finder, with no sheet to click, for when the window or the menu bar doesn't answer. Help › Report a Problem stays as it is.
  Test: InputReportTests.theDockMenuShowsTheReportInFinder
  Test: InputReportTests.savingFromTheDockWritesTheReportWithItsInputAndShowsIt
- Help › Report a Problem → says where clicks and keys went when the report was asked for, before any window came forward for it: whether Zigzag was in front, the key and main windows' kinds (browser, Zigzag Mini, app window, panel) and whether each was visible, the first responder's class, any modal window, attached sheets, shown windows ignoring the mouse, whether Zigzag Mini's link wake was holding windows, whether a finger was down or holding, and how many event monitors Zigzag had, by the file that added each. Never a title or an address.
  Test: InputReportTests.theInputSectionSaysWhereClicksAndKeysGo
  Test: InputReportTests.aClearWindowAndNothingHeldReadPlainly
  Test: InputReportTests.monitorsCountByTheirOwnerUntilRemoved
- Help › Report a Problem → says what On launch is set to and whether cookies are cleared on quit, naming the sites kept; and, for each quit and launch, how many session cookies and tabs' sessionStorage were kept and put back, how long putting them back took, how many were past the limit, when a page loaded before they were back, and how many cookies with an expiry date the quit left and the launch found. Never a cookie's or an item's name or value.
  Test: ReportChannelsTests.theReportSaysWhatQuittingKeeps
  Test: SessionCookiesTests.quitAndLaunchNotesCountLastingCookies
  Test: SessionCookiesTests.aStuckRestoreHoldsPagesOnlySoLong
- A page throws an error, fails a promise or has a request fail → the report keeps what the page said inside quotes, on one line with no control characters, at most 300 characters; a failed request only as its status and site; and only the latest 25 of each kind, so a page can't crowd out the rest.
  Test: PageErrorCountTests.aPagesWordsAreQuotedAndBounded
  Test: PageErrorCountTests.aPageCantCrowdOutTheRecord
- Anything else that keeps going wrong on one site → its latest 20 of each kind are kept.
  Test: DiagnosticsTests.theLatestOfARepeatedProblemAreKept
- Zigzag freezes and you switch to another app meanwhile → the freeze is in the report, with how long it lasted.
  Test: FreezeWatchTests.aFreezeYouLeaveDuringIsWritten
- History cleared → the last report saved on this Mac goes too, unless it's older than what was cleared.
  Test: DiagnosticsTests.clearingHistoryTakesTheReport

## Debug Recording
- Help › Start Debug Recording (10 Seconds), right after Report a Problem → starts a 10-second capture at once, with no sheet, and the item becomes Stop Debug Recording while it runs; the HUD's Stop or the menu stops it early.
  Test: ReportChannelsTests.helpHasDebugRecordingBesideReportAProblemAndNamesStopState
  Test: DebugRecordingTests.startRecordsInMemoryThenManualStopWritesAOwnerOnlyFile
- While a recording runs → a non-activating panel at the top of every display shows Recording Zigzag diagnostics, Don't enter passwords or sensitive data., a monospaced countdown and Stop, joins every Space and full-screen, never takes focus, and is counted as a panel among windows ignoring the mouse.
  Test: DebugRecordingHUDTests.viewShowsRecordingPrivacyCountdownAndAccessibleStop
  Test: DebugRecordingHUDTests.countdownUsesAStableMonospacedClockFormat
  Test: DebugRecordingHUDTests.panelNeverTakesFocusAndJoinsEverySpaceAndFullScreen
  Test: DebugRecordingHUDTests.hudShowsOnePanelPerDisplayAndUpdatesItsCountdown
  Test: DebugRecordingHUDTests.finishingAnEarlierSaveKeepsTheNewCountdownVisible
  Test: InputReportTests.debugRecordingHUDPanelLooksLikeAPanelToTheInputReport
- Stopping a recording → the deadline fires off the main thread at 10 seconds; early Stop or the deadline writes one atomic owner-only file into the owner-only Debug Recordings folder off the main thread, suffixes colliding names, keeps the newest three for seven days, removes temp leftovers, and cancelling leaves no file.
  Test: DebugTraceTests.deadlineSchedulerRunsOffMainAndCancelledWorkNeverFires
  Test: DebugRecordingTests.deadlineFiresOnItsOwnIDAndStaleDeadlinesAreIgnored
  Test: DebugRecordingTests.aLateTimerCannotExtendCapture
  Test: DebugRecordingTests.stopReturnsBeforeTheOffMainWriteAndCompletionRunsOnMain
  Test: DebugRecordingTests.writeIsAtomicPrivateAndSuffixesNameCollisions
  Test: DebugRecordingTests.pruneKeepsTheNewestThreeWithinSevenDaysAndRemovesTemps
  Test: DebugRecordingTests.anExpiredRecordingIsOmittedEvenWithoutAnotherSave
  Test: DebugRecordingTests.recordingCleanupAndFinderIgnoreFoldersAndLinks
  Test: DebugRecordingTests.launchRemovesAnExpiredRecordingWithoutAnotherSave
  Test: DebugRecordingTests.cancelDiscardsTheTraceWithoutWritingOrFolderAccess
- Clearing history discards a recording in progress, drops pending saves and removes recordings that overlap the cleared period, across profiles because a recording can include sites from more than one.
  Test: DebugRecordingTests.clearingHistoryRemovesOverlappingRecordingsAndCancelsCapture
  Test: DebugRecordingTests.clearingHistoryInvalidatesQueuedSavesButAllowsFreshRecordings
  Test: DebugRecordingTests.pendingHistoryClearHidesRecordingsFromReportsAndFinder
- A saved recording → a Debug recording saved toast offers Show in Finder and Report a Problem…, with a close button and no overlap.
  Test: DebugRecordingToastTests.primaryAndSecondaryActionsAndCloseButtonDoNotOverlap
  Test: DebugRecordingToastTests.secondaryActionAloneShowsACloseButtonAndClearsWhenShownAgain
- What a recording holds → timestamped allowlisted events (app, windows, tabs, spaces, loading, actions, diagnostics, extensions, input, displays, full-screen and media) with URLs reduced to scheme and host, links, emails, tokens, control and bidi characters cleaned, details capped, and private windows omitting site and page data; repeated events coalesce, category quotas and a 2 MB cap drop with visible truncation markers, and slow steps and stalls carry bounded stack summaries.
  Test: DebugTraceTests.sitesKeepOnlySchemeAndHost
  Test: DebugTraceTests.textDropsLinksEmailsTokensAndControlCharacters
  Test: DebugTraceTests.textIsCappedWithAnEllipsis
  Test: DebugTraceTests.actionNamesMIMECategoriesAndStatusesAreAllowlisted
  Test: DebugTraceTests.recorderRendersTimestampedSanitizedLines
  Test: DebugTraceTests.pageAndExtensionErrorsKeepNoMessageText
  Test: DebugTraceTests.repeatedEventsWithinTheWindowCoalesceIntoOneLine
  Test: DebugTraceTests.categoryQuotasOmitNewerEventsWithAVisibleMarker
  Test: DebugTraceTests.byteCapDropsOldestLinesAndStaysUnderTheLimit
  Test: DebugTraceTests.longDetailsAreCappedAndPrivateWindowsOmitSiteAndPageData
  Test: DebugRecordingTests.onePageStopRecordsOneTermination
  Test: FreezeReportTests.currentStackSummaryIsBounded
  Test: StallNoteTests.aStallNamesItsSlowSteps

## GitHub
- Help › Zigzag on GitHub, under Report a Problem → Zigzag's repository opens in a Zigzag tab, never Zigzag Mini.
  Test: ReportChannelsTests.helpHasZigzagOnGitHub
- About Zigzag → the Source Code row says Star on GitHub in its quiet text and opens the repository in a tab; no badge, no count, nothing that asks again.
  Test: ReportChannelsTests.aboutSaysStarOnGitHubBesideSourceCode

## What's New
- Tab with Full Keyboard Access on → goes round All Release Notes and Done; Return and Space press the one it's on. With neither, Return closes the notes and Space reads on.
  Test: WhatsNewTests.tabGoesRoundTheSheetsButtons
- Help › What's New in Zigzag on a beta after the first → the notes start with "New in beta N", the points that weren't in the beta before it, in Zigzag's language, then the version's number and all of its notes. All Release Notes opens every version's notes in a tab.
  Test: WhatsNewTests.aBetaStartsWithWhatsNewSinceTheLast
  Test: WhatsNewTests.theSheetShowsTheNewPointsFirst
- Help › What's New in Zigzag on a stable version, a first beta or a beta whose new points are missing or can't be read → the version's notes alone.
  Test: WhatsNewTests.withoutNewPointsTheNotesStandAlone
