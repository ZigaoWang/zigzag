# Testing Sync with iCloud on two Macs

A checklist for trying sync by hand on two Macs signed in to the same iCloud account. The behavior is described in
`specs/sync.md`; this page is the short version to follow.

## Setup

1. Use a test iCloud account and the same signed Zigzag build on both Macs. The ad hoc Debug configuration omits iCloud.
2. On each Mac, Help › Report a Problem › Show Report once before you start, so you have a "before" copy.
3. On Mac A, turn on Settings › General › Sync with iCloud, then Continue. Wait for Last synced.
4. On Mac B, do the same. Its library is merged with A's.
5. On both, open Sync details under the switch. The counts by kind should match within a minute.

Sync Now in Sync details fetches and sends at once, so you don't have to wait for a push.

## Scenarios

For each, make the change, press Sync Now on both Macs, and compare.

1. **Second Mac joins.** B had its own spaces and pins before step 4. Spaces with the same name on the same profile,
   folders with the same name in the same place and pins with the same address are one. Nothing B had is gone.
   No space, folder or pin shows twice.
2. **Edit on one, see it on the other.** On A, rename a pin, move it into a folder, reorder favorites and change a
   setting (Reader size, say). All of it shows on B within seconds.
3. **Both edit different things.** On A rename a space; on B pin a new page in it. Both changes show on both.
4. **Both edit the same thing.** Rename the same pin on A, then on B a few seconds later. B's name wins on both.
5. **One offline.** Turn off Wi-Fi on B. Make a few changes on each Mac: pin, unpin, rename, move between spaces.
   Turn Wi-Fi back on. Everything from both arrives on both; nothing comes back that was unpinned.
6. **Remove on one, use it on the other.** With B offline, delete a folder on A and file a pin into that folder on
   B. Bring B online. The pin stays, at the top of its space, on both.
7. **A Mac asleep.** Close B's lid for an hour or more while you change things on A. Open it: B catches up on wake
   without you doing anything.
8. **Quit mid-sync.** Pin ten pages on A and quit Zigzag within a second. Open it again. All ten reach B.
9. **Turn sync off and on.** On B turn sync off, change a few things on both Macs, then turn it on again. B keeps
   its changes, takes A's, and nothing shows twice.
10. **Many at once.** Delete a space with its pins on A. It goes from B too. Then put an old Library.json back on B
    while Zigzag is quit (or restore an old backup) and open it: Zigzag holds the removals and asks, it doesn't
    remove them everywhere.
11. **Open tabs.** Start with open tab sync off on both Macs. Open a test page in a shared space on A.
    It stays on A. Enable Open tabs on both Macs with Spaces and pinned tabs on. Check that the tab appears
    on B, then close it on B and verify it closes on A. A private tab must never appear on B.
12. **Extensions.** Enable extension sync on both Macs. Add a store extension on A. B should offer to
    install it and wait for your approval. An extension loaded from a local folder stays on A.
13. **Remove from iCloud.** On A, Remove from iCloud… then Remove. Both Macs turn sync off and keep everything.
    Turn it on again on both: one library again, nothing twice.

Optional: sign out of iCloud on B (sync says Not signed in, nothing changes), or sign in to another account (sync
stops and says so, and nothing goes to that account until you turn sync off and on).

## What to expect

- Last synced moves within seconds of a change on the other Mac, or right away after Sync Now.
- The counts by kind in Sync details are the same on both Macs once both say Last synced.
- Couldn't sync is empty. If it lists something, it says why (too big for iCloud, iCloud full, and so on).
- Nothing you removed comes back, nothing shows twice, and nothing disappears that you didn't remove.

## If something's off

On both Macs, right away, before changing anything else:

1. Take a screenshot of Sync details.
2. Help › Report a Problem › Show Report. The report ends with the sync log: the last 200 sync events with their
   times and record kinds, never addresses or titles.
3. Send both reports with one line on what you did and what you expected, and on which Mac.
