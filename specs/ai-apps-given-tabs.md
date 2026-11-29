# AI apps: only tabs you give them

Settings › Automation › AI apps can use › Only tabs you give them (#607), while Let AI apps use Zigzag is on. AI apps
then reach only tabs you give them and the tabs they open.

## The setting
- AI apps can use → All your tabs, Only tabs you give them, or Their own window, in the background; it replaces the Run AI apps in the background switch.
  Test: AIAppsUseTests.migratesTheSetting
- Only tabs you give them → release_tab is listed, request_sign_in isn't, and no tool falls back on the tab in front.
  Test: AIAppsUseTests.eachChoiceListsItsTools
- Another choice → apps' sessions end, the key unchanged, so they start over and list that choice's tools.
  Test: MCPServerTests.endingAllSessionsKeepsTheKey

## Giving a tab
- A tab's sidebar menu → Give to AI Apps, or Take Back from AI Apps once given; the command bar has both and Take Back All Tabs from AI Apps.
  Test: GivenTabsTests.privateAndOwnPagesCantBeGiven
- A private window, Zigzag's own pages, an empty tab or any choice but this one → nothing to give.
  Test: GivenTabsTests.privateAndOwnPagesCantBeGiven
- A given tab → AI apps' pointer glyph (#631; it was sparkles) after its title in the sidebar, in the title's quieter ink, no stock tooltip; clicking it takes the tab back.
  Test: AIAppsShots.shotsOfTheSettingAndARow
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

## When a grant ends
- Take Back while a tool runs → the tool stops before it acts again, and its answer says nothing of where the tab went.
  Test: GivenTabsTests.takeBackStopsAnInFlightTool
  Test: GivenTabsTests.takenBackDuringAWaitTellsNothing
- Closing the tab, Stop, another choice in Settings, Reset Key or quitting → every grant ends; none is ever saved.
  Test: GivenTabsTests.grantEnds

## In every choice
- list_tabs and every tool's answer → only websites and empty tabs; never a file, a viewer showing one or Zigzag's own pages, nor their titles or addresses.
  Test: ListedTabsTests.onlyWebPagesAreListed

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
- While an app works in a tab → its card's edge is a thin line in the space's accent, and its sidebar row shows AI apps' moving pointer glyph after the title in the title's quieter ink, no stock tooltip, in every sidebar; on a tab you gave, clicking it takes the tab back.
  Test: AIUseStripShots.theRowShowsItWhileItWorks
- No tool for 10 seconds, the app's session ending, or Stop → the strip says “*App* is done”, the edge and the row's pointer go, and a moment later the strip slides away and the page takes its room back; after the 10 seconds the tab stays in use for the five minutes, so nothing puts it away.
  Test: AIUseStripShots.doneThenGone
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
