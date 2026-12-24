# Help

## Report a Problem
- Help › Report a Problem → one sheet with every way to send it: Email Report, the support address with Copy, Report on GitHub and Show Report, each on its own row, and a line saying a screenshot or a video (.mov or .mp4) can be dragged into the email or the GitHub page, as can the report. Done or Escape closes it.
  No test yet.
- Report on GitHub → a new issue from the bug report form opens in a Zigzag tab, its title and Zigzag's version, macOS's version and the Mac's model filled in, and nothing else: never a line of the report.
  Test: ReportChannelsTests.theGitHubIssueCarriesOnlyVersionsAndTheMac
  Test: ReportChannelsTests.theLiveGitHubIssueLeavesTheReportOut
- Copy beside the support address → the address is on the clipboard, to paste into any mail app, and the button says Copied for a moment; the sheet stays.
  Test: ReportChannelsTests.copyPutsTheAddressOnTheClipboard
- Show Report → the report is written where Zigzag keeps its diagnostics and shown selected in Finder, to read or drag into an email or issue; the sheet stays.
  Test: ReportChannelsTests.showReportHasAFileToDrag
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
