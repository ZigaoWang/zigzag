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
| Ten tab switches | 84 ms | 200 ms |
| Thirty letters typed in the command bar, with results | 175 ms | 350 ms |
| A space switch, landing included | 59 ms | 120 ms |
| The downloads panel opened and closed | 22 ms | 45 ms |
| ⌘, until Settings is drawn | 161 ms | 320 ms |
| A sidebar of 300 tabs reloaded | 12 ms | 40 ms |
| One scroll step through that sidebar, drawn | 17 ms | 35 ms |
| A window of 50 restored tabs shown, until its main queue is idle | 229 ms | 480 ms |
| The app's own memory over 50 more tabs opened and closed | +70 MB | +150 MB |

"Today" is the median in the full suite, eight test processes at once; alone (`--only`) most are lower. Each budget
is about twice it, written beside it in the test, so a real regression fails and a busy Mac doesn't. Space swipes have
their own budget in `SpaceSwipeShots.aSwipeKeepsUpWithTheFingers`: each move under 4 ms at the 95th percentile, and
the landing moving within 8 ms of the fingers lifting.

The memory budget isn't flat yet: the app grows 60 to 85 MB for every 50 tabs opened and closed, even after the first
100 fill its caches. Once that's fixed, the budget comes down to a few MB.

## Animations

`PerformanceBudgetTests.coreAnimationsNeverHoldTheMainThread` watches the main thread while the sidebar hides and
shows, the downloads panel opens, a space switch lands and a closed tab's row goes. No single hold may pass 8 ms, half
a 60 Hz frame, so none of them misses a frame for Zigzag's sake. Two miss it today and are held to their current
cost until they're fixed: a space switch's landing (about 35 ms, budget 80 ms) and a closed tab's row (about 12 ms,
budget 35 ms).

## Raising a budget

A budget goes up only on purpose: in its own commit, saying what got bigger or slower and why it's worth it. Never
raise one to get a failing build through; find what got slower first (`MainThreadStack` and Instruments' Time
Profiler help).
