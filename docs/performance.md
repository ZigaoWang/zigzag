# Performance budgets

Zigzag should stay light and quick. Like Chromium's perf bots, Firefox's Talos and WebKit's PerformanceTests, it
holds what makes it feel fast to budgets that fail the build when something gets slower or heavier (#651).

## Size

`scripts/release.sh` measures the exported app after it's built and signed, before it's notarized: the whole bundle
and each architecture's binary. It prints each size with its budget, and the change since the last release built on
this Mac (kept in the repository's git folder as `zz-release-sizes`). Anything over its budget in
`scripts/budgets.json` stops the release.

## Main-thread time

`PerformanceBudgetTests` runs in the full suite. Each test does an everyday interaction several times and takes the
median, with the first run (a cold start for that code) left out. What's measured is the main thread's own time:
its CPU time and the time it was blocked (a lock, a reply, the disk) for the action, its layout and its first frame,
plus its CPU time in the moment after, where deferred work lands. Time the main thread was ready to run but had no CPU
isn't counted, so other test processes filling the Mac don't fail it.

| Interaction | Today | Budget |
| --- | --- | --- |
| ⌘T, an address, Return, the new tab shown | 80 ms | 160 ms |
| The same until the new tab's first frame | 33 ms | 75 ms |
| Ten tab switches | 84 ms | 200 ms |
| Thirty letters typed in the command bar, with results | 175 ms | 450 ms |
| A space switch, landing included | 40 ms | 80 ms |
| The downloads panel opened and closed | 22 ms | 45 ms |
| ⌘, until Settings is drawn, and what it reads after | 126 ms | 250 ms |
| ⌘, until Settings' first frame | 88 ms | 180 ms |
| A sidebar of 300 tabs reloaded | 10 ms | 20 ms |
| One scroll step through that sidebar, drawn | 12 ms | 24 ms |
| A window of 50 restored tabs shown, until its main queue is idle | 229 ms | 480 ms |
| The app's own memory over 50 more tabs opened and closed | 0 to +4 MB, alone or under load | +25 MB |

"Today" is the median in the full suite, eight test processes at once; alone (`--only`) most are lower, by about a
third. The first-frame rows are what you wait for before anything shows; the rows above them add what the page or
Settings does in the moment after. Each budget is about twice the full suite's median, written beside it in the test,
so a real regression fails and a busy Mac doesn't. Space swipes have their own budget in
`SpaceSwipeShots.aSwipeKeepsUpWithTheFingers`. On the first swipe and each of two repeat swipes, the 95th
percentile of move times must stay under 4 ms and the landing must start within 8 ms of the fingers lifting.
Each step that draws ahead while the window is still must also take less than 8 ms.

Memory is flat: once the first 100 tabs have filled what's kept on purpose, 50 more opened and closed leave the app
where it was. The test reads the footprint only once every closed page is freed and the tab pictures being written
are on disk, after dropping what Zigzag drops when memory is short, and counts the least of three rounds. Read a
second after the last close, as it was, a busy Mac still had up to 16 closed pages tearing down and the footprint
swung 60 MB a round either way, which failed it under load. It used to grow 60 to 85 MB a round: WebKit's message
handlers hold their page's scripts controller, so a closed tab's scripts and content rules stayed, over a megabyte
each. Tabs now take the handlers out once no page uses the controller (`PageHandlers`). WebKit itself still keeps
each closed page's last back/forward item, which is small.

Pictures kept to be quick have budgets of their own: tab pictures in memory past each tab's own about twelve
screenfuls, 48 to 192 MB (`SnapshotStore.memoryBudget`), and swipe pictures 96 MB across all tabs
(`SwipeSnapshots.budget`). When macOS says memory is short, or Zigzag has been in the background for 10 minutes,
tab pictures kept only in memory go (they're on disk) and pages out of sight keep only their compressed swipe
pictures.

## Animations

`PerformanceBudgetTests.coreAnimationsNeverHoldTheMainThread` watches the main thread while the sidebar hides and
shows, the downloads panel opens, a space switch lands and a closed tab's row goes. For each animation the test
records the longest main-thread hold in each of three runs. The median of those three holds must stay under
8 ms, about half a frame at 60 Hz. The log also shows the worst hold so you can spot an isolated stall.

The sidebar keeps these cheap by using its rows again, as NSTableView does its cells: a row that leaves the list is
hidden and kept, and the next row of its kind takes it, so a scroll or a reload sets up rows that are already in the
window instead of making new ones. A space switch's landing trades lists instead: the list that slid the new space in,
already drawn, becomes the sidebar's, and the one that slid out keeps its space beside it for a swipe back. The spaces
either side are filled ahead out of sight a row a turn, once the sidebar is still. A closed page's Screen Time is
stopped after its row has gone.

## Raising a budget

A budget goes up only on purpose: in its own commit, saying what got bigger or slower and why it's worth it. Never
raise one to get a failing build through; find what got slower first (`MainThreadStack` and Instruments' Time
Profiler help).
