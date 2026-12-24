# AI apps: only tabs you give them

Settings › Automation › AI apps can use › Only Tabs You Give Them (#607), while Let AI apps use Zigzag is on. AI apps
then reach only tabs you give them and the tabs they open.

## The setting
- AI apps can use → All Your Tabs, Only Tabs You Give Them, or Their Own Window, in the Background; it replaces the Run AI apps in the background switch.
  Test: AIAppsUseTests.migratesTheSetting
- Only Tabs You Give Them → release_tab is listed, request_sign_in isn't, and no tool falls back on the tab in front.
  Test: AIAppsUseTests.eachChoiceListsItsTools
- Another choice → apps' sessions end, the key unchanged, so they start over and list that choice's tools.
  Test: MCPServerTests.endingAllSessionsKeepsTheKey

## Giving a tab
- A tab's sidebar menu → Give to AI Apps, or Take Back from AI Apps once given; the command bar has both and Take Back All Tabs from AI Apps.
  Test: GivenTabsTests.privateAndOwnPagesCantBeGiven
- A private window, Zigzag's own pages, an empty tab or any choice but this one → nothing to give.
  Test: GivenTabsTests.privateAndOwnPagesCantBeGiven
- A given tab → AI apps' pointer glyph (#631; it was sparkles) after its title in the sidebar, in the title's quieter ink, no stock tooltip; clicking it takes the tab back. On a split's row it's after the title of the page you gave; in a part too tight for that beside the ×'s place it's at the part's end, stepping aside for the × and the ⌘ number, and a part that shows its icon alone has none.
  Test: AIAppsShots.shotsOfTheSettingAndARow
  Test: AIUseStripShots.eachPageOfASplitHasItsOwnPointer
- A given tab in front → the strip at the top of its page (#631, in place of the bar over the page) says you gave it to AI apps, with Take Back; while an app uses it, Take Back sits beside Stop.
  Test: GivenTabsTests.theBarSaysSoWithTakeBack

## What apps reach
- list_tabs → only tabs you gave and tabs the app opened; nothing of your other tabs, not even their titles.
  Test: GivenTabsTests.listsOnlyGivenAndOwn
- Any tool with the id of a tab you didn't give → the same answer as for a closed tab.
  Test: GivenTabsTests.everyToolRefusesOtherTabs
- A tool with no id → the only tab there is; with none or several, refused, asking which.
  Test: GivenTabsTests.noImplicitFrontTab
- A tool with no id → counts only the tabs list_tabs shows, never a given tab now on a file or one of Zigzag's own pages.
  Test: GivenTabsTests.noIdCountsOnlyListedTabs
- activate_tab → refused; close_tab → only on tabs the app opened.
  Test: GivenTabsTests.activateRefusedAndCloseOnlyOwn
- release_tab → the tab is yours again, still open.
  Test: GivenTabsTests.releaseGivesBack
- open_tab → in your front window, in the background, counted as the app's; at most 10 of its own at once.
  Test: GivenTabsTests.openTabIsBackgroundAndGivenWithACap
- open_tab → at most 10 new tabs a minute, for all apps together.
  Test: GivenTabsTests.newTabsPerMinute
- open_tab with no window of yours open → refused, asking the person to open one; no window comes in front of them.
  Test: GivenTabsTests.openTabNeedsAWindowOfYours
- A tab an app opened → on the AI Apps profile, wherever it moves: signed in only to sites you allowed with request_sign_in, never as you; it doesn't come back after quitting or with Reopen Closed Tab. A tab you gave stays in your profile.
  Test: GivenTabsTests.appTabsAreNotSignedInAsYou
- An app's click, key or typing opens a new tab or window from a tab it opened → a tab behind the one you're on, the app's too: on the AI Apps profile and within the same limits. Past them nothing opens, and the app is told.
  Test: GivenTabsTests.anAppsClickInItsOwnTabOpensOneOfItsOwn
  Test: GivenTabsTests.anAppsClickPastTheLimitOpensNothing
- The same from a tab you gave → a tab behind the one you're on, in your profile and not given, its row sliding out while the sidebar is hidden; a site that always opens in a space opens there, and you stay where you are, with the command bar still open if it was.
  Test: GivenTabsTests.anAppsClickInATabYouGaveOpensBehindYou
  Test: GivenTabsTests.anAppsClickNeverTakesYouElsewhere
- Such a page opens its window a moment after the app's click, with Zigzag Mini kept for its pop-ups → a tab behind all the same.
  Test: GivenTabsTests.anAppsLateWindowOpensBehindWhateverIsKept
- You click a link in one of those tabs, middle-click it or press ⌘↩ on it, or answer the page's question about a new window → it opens as it does from any tab, even while an app works there.
  Test: GivenTabsTests.yourOwnClickOpensAsAlways
  Test: GivenTabsTests.everyPressOfYoursIsYours
  Test: GivenTabsTests.yourAnswerToAPagesQuestionIsYours
- A new tab that a page on the AI Apps profile asks for itself, from a tab, a pop-up or Zigzag Mini → stays on that profile in your spaces, never signed in as you.
  Test: GivenTabsTests.yourOwnClickOpensAsAlways
  Test: GivenTabsTests.aPagesTabStaysOnTheAIAppsProfile

## When a grant ends
- Take Back while a tool runs → the tool stops before it acts again, and its answer says nothing of where the tab went.
  Test: GivenTabsTests.takeBackStopsAnInFlightTool
  Test: GivenTabsTests.takenBackDuringAWaitTellsNothing
- Stop or Take Back while the page is blocked (its question up, a long script) with a click, typing, scroll or key press waiting on it → none of it is done once the page is free, and the focus stays where it was.
  Test: GivenTabsTests.takenBackWhileThePageIsBlockedDoesNothing
- Take Back on one tab → tools in the other tabs you gave go on.
  Test: GivenTabsTests.takingOneTabBackLeavesTheOthers
- Closing the tab, Stop, another choice in Settings, Reset Key or quitting → every grant ends; none is ever saved.
  Test: GivenTabsTests.grantEnds

## In every choice
- list_tabs and every tool's answer → only websites and empty tabs; never a file, a viewer showing one or Zigzag's own pages, nor their titles or addresses.
  Test: ListedTabsTests.onlyWebPagesAreListed
- A tab on Zigzag's error or certificate warning page → no tool uses what's on it; navigate, go_back, go_forward and reload still take the tab on.
  Test: GivenTabsTests.anErrorPageCanBeLeftForAnotherAddress
- go_back or go_forward on a tab that sleeps, or one restored and not opened yet → it's woken and goes there; with nowhere to go, the app is told.
  Test: GivenTabsTests.goingBackWakesASleepingTab
- A tool that takes longer than a minute → given up, the app told, and nothing is done in the page after.
  Test: GivenTabsTests.aToolGivenUpNeverActsLater

## Uploading files (#666)
In every choice but their own window, in the background.
- upload_file → listed with All Your Tabs and Only Tabs You Give Them; not in their own window, where no one is there to allow it.
  Test: AIAppsUseTests.eachChoiceListsItsTools
- upload_file on a tab you didn't give → the same answer as for a closed tab; no one is asked.
  Test: MCPUploadTests.ungivenTabRefused
- Allowed → the files are set on the page's file input, as the file panel would, with input and change; a button, label or zone next to a hidden input stands for it.
  Test: MCPUploadTests.allowedUploadSetsTheFiles
  Test: MCPUploadPageTests.setsFilesAndFiresInputAndChange
- A zone that takes dropped files, with no input → the files are dropped on it; a zone nothing takes them on → refused, saying so.
  Test: MCPUploadPageTests.dropsOnAZone
- The first upload to a site → Zigzag's question on the tab names the app, the site and each file; neither answer is the default: Return does nothing, Escape is Don't Allow, and Allow takes no click for its first second.
  Test: MCPUploadTests.theCardNamesTheAppSiteAndFiles
- Several files → the question lists every one, a name on each line, a long one cut in its middle so its ending shows.
  Test: MCPUploadTests.theCardShowsEveryFile
- Two uploads asked at once → a question for each set of files, one after the other; Allow covers only the files its own question names. The very same upload asked twice shares one question.
  Test: MCPUploadTests.eachSetOfFilesHasItsOwnQuestion
  Test: MCPUploadTests.onlyTheSameUploadSharesAQuestion
- Don't Allow, Escape, or no answer in 50 seconds → nothing is read or uploaded, and the app is told in plain words.
  Test: MCPUploadTests.deniedUploadSendsNothing
- A page that was slow to load → the question waits only what's left of the minute a call may take, and the app is told how long that was.
  Test: MCPUploadTests.theQuestionNeverOutlastsTheCall
- Stop, Take Back or AI apps off while the question waits → it goes at once, nothing is uploaded, and nothing pressed on it is kept. One not up yet never comes up.
  Test: MCPUploadTests.theQuestionGoesWithStopAndTakeBack
  Test: MCPUploadTests.noQuestionOnceTheAppLostTheTab
- Stop, Take Back or AI apps off after Allow, while the files are read or the page is blocked → nothing reaches the page.
  Test: MCPUploadTests.takenBackDuringTheReadUploadsNothing
  Test: MCPUploadTests.takenBackWhileThePageIsBlockedUploadsNothing
- Don't ask again for this site until Zigzag quits, checked → that app uploads to that site without asking until its session ends, Stop, Reset Key, AI apps off or quitting.
  Test: MCPUploadTests.allowedUploadSetsTheFiles
  Test: MCPUploadTests.dontAskAgainAnswersTheQuestionBehind
- A folder, a path that isn't whole, a file that isn't there or isn't a regular file, or one the account can't read → refused before anyone is asked, saying why.
  Test: MCPUploadFilesTests.refusedPaths
  Test: MCPUploadTests.deniedUploadSendsNothing
- Keychains, ~/.ssh, ~/.gnupg, Zigzag's own data or another browser's profiles, as given or through a link → refused, saying why, without telling whether the file is there.
  Test: MCPUploadFilesTests.refusedPaths
- More than 10 files, or more than 25 MB together → refused, saying so.
  Test: MCPUploadFilesTests.sizeLimit
- An app's click on a file input or its label → not clicked; the answer says to use upload_file with its ref. A click or key that makes the page ask for a file → no file panel; the answer says the same.
  Test: MCPUploadPageTests.aClickOnAFileInputSaysToUpload
  Test: MCPUploadTests.aClickThatAsksForAFileOpensNoPanel
- While it uploads → the strip says “*App* is uploading “file””, or uploading files for several.
  Test: MCPUploadTests.theCardNamesTheAppSiteAndFiles

## The strip on a page in use (#631)
In every choice. It replaces the bar that floated over the page.
- An app runs a tool on a tab → a strip at the top of that tab's page card, in Zigzag's surface and as tall as a file's bar: one sentence with the app's name, cut at 40, in medium weight, saying what it's doing from the tool: “*App* is opening a page”, is reading the page, is typing in “field”, is clicking “name”, is scrolling, is waiting for the page, is taking a picture of the page or is pressing a key; Stop at the right.
  Test: AIUseStripShots.actionTextPerTool
  Test: AIUseStripShots.theStripSaysWhatTheToolDoes
- An element in those words → the page's own name for it, on one line, cut at 32; never a selector or a ref.
  Test: AIUseStripShots.theStripSaysWhatTheToolDoes
- The strip → inside the card, under the bar and a split's header; the page moves down by its height and is never under it, and a toast, a notice, a site's question or the find bar sits below it.
  Test: AIUseStripShots.theStripSaysWhatTheToolDoes
- The strip coming or going → a toast, notice or question already showing moves with it, on the strip's slide.
  Test: AIUseStripShots.toastsMoveWithTheStrip
- Switching tabs → the strip comes and goes with its page at once; it slides only when an app starts or finishes on the tab in front.
  Test: AIUseStripShots.instantOnTabSwitches
- While an app works in a tab → its card's edge is a thin line in the space's accent, and its sidebar row shows AI apps' moving pointer glyph after the title in the title's quieter ink, no stock tooltip, in every sidebar; on a tab you gave, clicking it takes the tab back, and on any other it goes to that tab, pressed with VoiceOver or the keyboard too. On a split's row it's after the title of the page the app is in, placed as on a page you gave, and that page's speaker stays where it is.
  Test: AIUseStripShots.theRowShowsItWhileItWorks
  Test: AIUseStripShots.eachPageOfASplitHasItsOwnPointer
  Test: AIUseStripShots.aPressOnAPointerPicksItsPage
- No tool for 10 seconds, the app's session ending, or Stop → the strip says “*App* is done”, the edge and the row's pointer go, and a moment later the strip slides away and the page takes its room back; after the 10 seconds the tab stays in use for the five minutes, so nothing puts it away.
  Test: AIUseStripShots.doneThenGone
  Test: AIUseStripShots.stopSaysDoneThenGoes
- Stop, and Take Back on a tab you gave → on the strip whenever it shows, while it says done too.
  Test: AIUseStripShots.stopAndTakeBackFromTheStrip
- Split view → the strip is on the pane whose tab is in use; sidebar left, right or hidden, it stays on its card.
  Test: AIUseStripShots.sidebarSidesAndSplit
- A private window, Zigzag's own pages or a file → no strip.
  Test: AIUseStripShots.neverPrivateOrOwnPages
- Reduce Motion → it fades in and out instead of sliding.
  Test: AIUseStripShots.reduceMotionFades
- VoiceOver → it's said once as it appears, “*App* is using this tab”, not again for each step; Stop is one of its buttons.
  Test: AIUseStripShots.announcedOnce
